import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../domain/entities/game.dart';
import '../app_settings_service.dart';
import '../sip_backend_service.dart';
import 'overlay_injector.dart';
import 'overlay_ipc_server.dart';

/// Coordinates the LAN Nexus in-game overlay.
///
/// Responsibilities:
///  * Extract the bundled overlay DLL to disk.
///  * Inject it into *known* game processes as they start.
///  * Run the loopback IPC server and relay call state to each overlay.
///  * Translate overlay button actions into SIP calls (join / end / mute).
///
/// Only PIDs supplied by `GameSessionTrackingService` are ever injected, so the
/// overlay never draws over games LAN Nexus does not manage.
class OverlayService {
  OverlayService._();
  static final OverlayService instance = OverlayService._();

  static const String _dllAssetX86 = 'assets/native/lannexus_overlay_x86.dll';
  static const String _dllAssetX64 = 'assets/native/lannexus_overlay_x64.dll';
  static const String _injectorAssetX86 =
      'assets/native/lannexus_injector_x86.exe';
  static const String _injectorAssetX64 =
      'assets/native/lannexus_injector_x64.exe';

  final OverlayInjector _injector = OverlayInjector();
  OverlayIpcServer? _ipcServer;
  final AppSettingsService _settings = AppSettingsService();

  // Extracted artifact paths, keyed by architecture.
  String? _dllX86;
  String? _dllX64;
  String? _injectorX86;
  String? _injectorX64;
  bool _initialised = false;
  bool _enabled = true;

  // PIDs we have already injected into (avoid double injection).
  final Set<int> _injectedPids = {};
  // Currently running known games by PID, used to pick the "now playing" label.
  final Map<int, String> _runningGames = {};

  /// Initialise the overlay subsystem. Safe to call multiple times.
  Future<void> initialize() async {
    if (_initialised || !Platform.isWindows) return;
    _initialised = true;

    _enabled = await _settings.getGameOverlayEnabled();

    try {
      _dllX86 = await _extractAsset(_dllAssetX86, 'lannexus_overlay_x86.dll');
      _dllX64 = await _extractAsset(_dllAssetX64, 'lannexus_overlay_x64.dll');
      _injectorX86 = await _extractAsset(
        _injectorAssetX86,
        'lannexus_injector_x86.exe',
      );
      _injectorX64 = await _extractAsset(
        _injectorAssetX64,
        'lannexus_injector_x64.exe',
      );
    } catch (e) {
      debugPrint('OverlayService: failed to extract overlay artifacts: $e');
    }

    _ipcServer = OverlayIpcServer(onAction: _handleAction);
    try {
      await _ipcServer!.start();
    } catch (e) {
      debugPrint('OverlayService: failed to start IPC server: $e');
    }

    // Reflect live call state to the overlay.
    SipBackendService.instance.addListener(_pushState);
    _pushState();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    await _settings.setGameOverlayEnabled(value);
  }

  bool get isEnabled => _enabled;

  /// Called by the session tracker when a known game starts.
  Future<void> onGameStarted(Game game, int pid) async {
    if (!Platform.isWindows) return;
    _runningGames[pid] = game.name;
    _pushState();

    if (!_enabled) return;
    if (_injectedPids.contains(pid)) return;

    // Pick the DLL + injector matching the game's architecture. Old games such
    // as Battlefield 2 / Portal 2 are 32-bit (x86); newer titles are x64.
    final arch = _injector.detectArch(pid);
    final String? dll;
    final String? injectorExe;
    switch (arch) {
      case ProcessArch.x86:
        dll = _dllX86;
        injectorExe = _injectorX86;
        break;
      case ProcessArch.x64:
        dll = _dllX64;
        injectorExe = _injectorX64;
        break;
      case ProcessArch.unknown:
        debugPrint(
          'OverlayService: could not detect arch for ${game.name} (pid $pid)',
        );
        return;
    }
    if (dll == null || injectorExe == null) return;

    // Give the game a moment to create its graphics device before injecting.
    await Future.delayed(const Duration(seconds: 2));

    final ok = await _injector.inject(
      pid: pid,
      injectorExe: injectorExe,
      dllPath: dll,
    );
    if (ok) {
      _injectedPids.add(pid);
      debugPrint(
        'OverlayService: injected ${arch.name} overlay into ${game.name} '
        '(pid $pid)',
      );
    } else {
      debugPrint(
        'OverlayService: injection failed for ${game.name} (pid $pid)',
      );
    }
  }

  /// Called by the session tracker when a known game stops.
  void onGameStopped(int pid) {
    _runningGames.remove(pid);
    _injectedPids.remove(pid);
    _pushState();
  }

  // -------------------------------------------------------------------------

  void _handleAction(String action) {
    final sip = SipBackendService.instance;
    switch (action) {
      case 'join':
        unawaited(sip.answerIncomingCall());
        break;
      case 'end':
        unawaited(sip.hangUp());
        break;
      case 'mute':
        unawaited(sip.toggleMute());
        break;
      default:
        debugPrint('OverlayService: unknown action "$action"');
    }
  }

  void _pushState() {
    final server = _ipcServer;
    if (server == null) return;

    final sip = SipBackendService.instance;
    final active = sip.activeCall;
    final incoming = sip.incomingCall;

    server.pushState(
      game: _currentGameName(),
      inCall: active != null,
      muted: sip.isMuted,
      incoming: incoming != null,
      peer: _peerLabel(active?.remote_identity ?? incoming?.remote_identity),
    );
  }

  String _currentGameName() {
    if (_runningGames.isEmpty) return '';
    // Most-recently started game wins.
    return _runningGames.values.last;
  }

  String _peerLabel(String? raw) {
    if (raw == null) return '';
    return raw.trim();
  }

  Future<String> _extractAsset(String assetKey, String fileName) async {
    final dir = await getApplicationSupportDirectory();
    final overlayDir = Directory(p.join(dir.path, 'overlay'));
    if (!overlayDir.existsSync()) overlayDir.createSync(recursive: true);
    final target = File(p.join(overlayDir.path, fileName));

    final data = await rootBundle.load(assetKey);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );

    // Rewrite only if missing or changed (e.g. after an update).
    if (!await target.exists() ||
        !listEquals(await target.readAsBytes(), bytes)) {
      await target.writeAsBytes(bytes, flush: true);
    }
    return target.path;
  }

  Future<void> dispose() async {
    SipBackendService.instance.removeListener(_pushState);
    await _ipcServer?.dispose();
    _ipcServer = null;
    _initialised = false;
  }
}
