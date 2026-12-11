import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import 'package:sip_ua/sip_ua.dart';
import '../widgets/custom_title_bar.dart';
import '../widgets/game_launch_countdown.dart';
import '../providers/game_launch_popup.dart';
import '../widgets/microphone_error_listener.dart';
import '../../domain/entities/game.dart';
import '../providers/avatar_config_provider.dart';
import '../../data/services/sip_backend_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/app_settings_service.dart';
import '../../data/services/user_sip_coordinator_service.dart';
import '../../data/services/avatar_sync_coordinator_service.dart';
import '../../data/services/dicebear_avatar_service.dart';
import '../../core/utils/app_notification_service.dart';
import '../../core/utils/windows_audio_preview_service.dart';

/// Title bar shell that wraps all pages with custom title bar and call UI
class TitleBarShell extends StatefulWidget {
  final Widget child;
  final GoRouterState state;

  const TitleBarShell({super.key, required this.child, required this.state});

  @override
  State<TitleBarShell> createState() => TitleBarShellState();
}

class TitleBarShellState extends State<TitleBarShell> with WidgetsBindingObserver {
  final SipBackendService _sipBackend = SipBackendService.instance;
  final AppSettingsService _settingsService = AppSettingsService();
  StreamSubscription<String>? _incomingCallAlertSubscription;
  bool _isAppForeground = true;
  bool _incomingSnackVisible = false;
  String? _incomingSnackCallId;
  UserSipCoordinatorService? _sipCoordinator;
  AvatarSyncCoordinatorService? _avatarSyncCoordinator;

  final AudioPlayer _ringtonePlayer = AudioPlayer();
  final WindowsAudioPreviewService _windowsAudioPreviewService = WindowsAudioPreviewService();
  Uint8List? _cachedIncomingWav;
  Uint8List? _cachedOutgoingWav;
  String? _ringingCallId;
  String? _outgoingRingingCallId;

  @override
  void initState() {
    super.initState();
    GameLaunchPopup.instance.attach(this);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_ringtonePlayer.setReleaseMode(ReleaseMode.loop));
    unawaited(_sipBackend.initialize());
    _sipBackend.addListener(_onSipBackendChanged);

    // Initialize SIP coordinator to auto-register when user data arrives
    _sipCoordinator = UserSipCoordinatorService(
      authService: AuthService(),
      settingsService: AppSettingsService(),
      sipBackend: _sipBackend,
    );
    _sipCoordinator!.startListening();

    // Initialize avatar sync coordinator to check avatar sync when user logs in
    _avatarSyncCoordinator = AvatarSyncCoordinatorService(authService: AuthService(), router: GoRouter.of(context));
    _avatarSyncCoordinator!.startListening();

    _incomingCallAlertSubscription = _sipBackend.incomingCallAlerts.listen((callId) {
      unawaited(_startIncomingRingtone(callId));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showIncomingCallSnackCard(callId);
      });
    });
  }

  @override
  void dispose() {
    GameLaunchPopup.instance.detach(this);
    print('TitleBarShell.dispose: DISPOSING title bar shell!');
    WidgetsBinding.instance.removeObserver(this);
    _incomingCallAlertSubscription?.cancel();
    _sipBackend.removeListener(_onSipBackendChanged);
    unawaited(_stopIncomingRingtone());
    unawaited(_stopOutgoingRingtone());
    unawaited(_ringtonePlayer.dispose());
    print('TitleBarShell.dispose: Disposing coordinator...');
    _sipCoordinator?.dispose();
    _avatarSyncCoordinator?.dispose();
    super.dispose();
    print('TitleBarShell.dispose: Title bar shell disposed');
  }

  void _onSipBackendChanged() {
    if (!mounted) return;

    final currentPath = widget.state.uri.path;
    final isSipRegistered = _sipBackend.registrationState.state == RegistrationStateEnum.REGISTERED;
    if (currentPath == '/sip-rooms' && !isSipRegistered) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.go('/dashboard');
      });
    }

    final activeIncomingId = _sipBackend.incomingCall?.id;
    if (_incomingSnackCallId != null && activeIncomingId != _incomingSnackCallId) {
      _dismissIncomingSnackIfVisible();
    }

    // Stop ringtone once the call is no longer considered "incoming".
    if (_ringingCallId != null && activeIncomingId != _ringingCallId) {
      unawaited(_stopIncomingRingtone());
    }

    final activeCall = _sipBackend.activeCall;
    final activeOutgoingId = (activeCall != null && activeCall.direction == Direction.outgoing) ? activeCall.id : null;
    final shouldPlayOutgoing = _shouldPlayOutgoingTone(activeCall);
    if (shouldPlayOutgoing && activeOutgoingId != null) {
      unawaited(_startOutgoingRingtone(activeOutgoingId));
    } else if (_outgoingRingingCallId != null) {
      // Stop outgoing tone once the outbound call is connected/ended or no longer active.
      if (activeOutgoingId != _outgoingRingingCallId) {
        unawaited(_stopOutgoingRingtone());
      } else if (!shouldPlayOutgoing) {
        unawaited(_stopOutgoingRingtone());
      }
    }

    setState(() {});
  }

  bool _shouldPlayOutgoingTone(Call? call) {
    if (call == null) return false;
    if (_sipBackend.incomingCallId != null) return false;
    if (call.direction != Direction.outgoing) return false;
    // Bridge/group-room calls should not play a ringback tone.
    // (We also suppress during the join window to avoid race conditions.)
    if (_sipBackend.isInGroupRoom || _sipBackend.isJoiningGroupRoom) return false;
    final state = call.state;
    // Only play a ringback tone while the call is establishing/ringing.
    switch (state) {
      case CallStateEnum.CALL_INITIATION:
      case CallStateEnum.PROGRESS:
      case CallStateEnum.CONNECTING:
        return true;
      default:
        return false;
    }
  }

  Future<Uint8List> _loadIncomingWavBytes() async {
    if (_cachedIncomingWav != null) return _cachedIncomingWav!;
    final data = await rootBundle.load('assets/sounds/incoming.wav');
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    _cachedIncomingWav = bytes;
    return bytes;
  }

  Future<Uint8List> _loadOutgoingWavBytes() async {
    if (_cachedOutgoingWav != null) return _cachedOutgoingWav!;
    final data = await rootBundle.load('assets/sounds/outgoing.wav');
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    _cachedOutgoingWav = bytes;
    return bytes;
  }

  Future<void> _startIncomingRingtone(String callId) async {
    if (!mounted) return;
    if (_sipBackend.incomingCallId != callId) return;
    if (_ringingCallId == callId) return;

    // Incoming calls should take priority over any outgoing ringback.
    await _stopOutgoingRingtone(clearId: false);

    _ringingCallId = callId;

    // Ensure only one ringtone source is playing.
    await _stopIncomingRingtone(clearId: false);

    final audioSettings = await _settingsService.getAudioSettings();
    final volume = audioSettings.speakerVolume.clamp(0.0, 1.0);

    if (Platform.isWindows) {
      bool appVolumeApplied = false;
      try {
        appVolumeApplied = await _windowsAudioPreviewService.setAppVolume(volume);
      } catch (_) {
        appVolumeApplied = false;
      }

      final wavBytes = await _loadIncomingWavBytes();
      await _windowsAudioPreviewService.startLoop(
        wavBytes: wavBytes,
        deviceId: audioSettings.outputDeviceId,
        deviceLabel: null,
        volume: appVolumeApplied ? 1.0 : volume,
      );
      return;
    }

    await _ringtonePlayer.stop();
    await _ringtonePlayer.setVolume(volume);
    await _ringtonePlayer.play(AssetSource('sounds/incoming.wav'));
  }

  Future<void> _startOutgoingRingtone(String callId) async {
    if (!mounted) return;
    final activeCall = _sipBackend.activeCall;
    if (activeCall == null) return;
    if (activeCall.id != callId) return;
    if (!_shouldPlayOutgoingTone(activeCall)) return;
    if (_outgoingRingingCallId == callId) return;

    // Avoid overlapping tones.
    await _stopIncomingRingtone();

    _outgoingRingingCallId = callId;

    // Ensure only one ringtone source is playing.
    await _stopOutgoingRingtone(clearId: false);

    final audioSettings = await _settingsService.getAudioSettings();
    final volume = audioSettings.speakerVolume.clamp(0.0, 1.0);

    if (Platform.isWindows) {
      bool appVolumeApplied = false;
      try {
        appVolumeApplied = await _windowsAudioPreviewService.setAppVolume(volume);
      } catch (_) {
        appVolumeApplied = false;
      }

      final wavBytes = await _loadOutgoingWavBytes();
      await _windowsAudioPreviewService.startLoop(
        wavBytes: wavBytes,
        deviceId: audioSettings.outputDeviceId,
        deviceLabel: null,
        volume: appVolumeApplied ? 1.0 : volume,
      );
      return;
    }

    await _ringtonePlayer.stop();
    await _ringtonePlayer.setVolume(volume);
    await _ringtonePlayer.play(AssetSource('sounds/outgoing.wav'));
  }

  Future<void> _stopIncomingRingtone({bool clearId = true}) async {
    try {
      await _windowsAudioPreviewService.stop();
    } catch (_) {
      // Ignore.
    }

    try {
      await _ringtonePlayer.stop();
    } catch (_) {
      // Ignore.
    }

    if (clearId) {
      _ringingCallId = null;
    }
  }

  Future<void> _stopOutgoingRingtone({bool clearId = true}) async {
    try {
      await _windowsAudioPreviewService.stop();
    } catch (_) {
      // Ignore.
    }

    try {
      await _ringtonePlayer.stop();
    } catch (_) {
      // Ignore.
    }

    if (clearId) {
      _outgoingRingingCallId = null;
    }
  }

  void _dismissIncomingSnackIfVisible() {
    if (!_incomingSnackVisible || !mounted) return;
    AppNotificationService().dismiss();
    _incomingSnackVisible = false;
    _incomingSnackCallId = null;
  }

  Future<void> _answerIncomingCall(String callId) async {
    await _stopIncomingRingtone();
    await _sipBackend.answerCallById(callId);
    _sipBackend.expandCallUi();
    _dismissIncomingSnackIfVisible();
  }

  Future<void> _rejectIncomingCall(String callId) async {
    await _stopIncomingRingtone();
    await _sipBackend.rejectCallById(callId);
    _dismissIncomingSnackIfVisible();
  }

  void _expandCallWindow() {
    if (_sipBackend.isInGroupRoom && _sipBackend.activeGroupRoomId != null) {
      final roomId = Uri.encodeQueryComponent(_sipBackend.activeGroupRoomId!);
      context.go('/sip-rooms?room=$roomId');
      return;
    }
    _sipBackend.expandCallUi();
  }

  void _minimizeCallWindow() {
    _sipBackend.minimizeCallUi();
  }

  Future<void> _hangUpFromHoverWindow() async {
    await _sipBackend.hangUp();
  }

  String _resolveCallStatus(Call? call) {
    final callState = call?.state;
    if (callState == null) {
      return 'Connecting...';
    }

    switch (callState) {
      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
      case CallStateEnum.UNHOLD:
      case CallStateEnum.STREAM:
        return _sipBackend.isMuted ? 'Connected • Muted' : 'Connected';
      case CallStateEnum.HOLD:
        return 'On Hold';
      case CallStateEnum.PROGRESS:
      case CallStateEnum.CONNECTING:
        return 'Connecting...';
      default:
        return 'In Call';
    }
  }

  Widget _buildFullCallOverlay(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarProvider = AvatarConfigProvider();
    final call = _sipBackend.activeCall ?? _sipBackend.incomingCall;
    final isOutgoing = call?.direction == Direction.outgoing;
    final phonebookContact = _sipBackend.resolvePhonebookContact(call);
    final callerName = _sipBackend.resolveCallerName(call);
    final remoteAvatarUrl = _sipBackend.resolveRemoteAvatarUrl(call);
    final callStatus = _resolveCallStatus(call);

    final shouldShowAvatar = !isOutgoing || phonebookContact != null || remoteAvatarUrl != null;

    return Material(
      color: colorScheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (shouldShowAvatar && remoteAvatarUrl != null)
                  SizedBox(
                    width: 144,
                    height: 144,
                    child: ClipOval(
                      child: Image.network(
                        remoteAvatarUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          if (callerName.isEmpty || callerName == 'Unknown Caller') {
                            return Icon(Icons.person, size: 72, color: colorScheme.onSurfaceVariant);
                          }
                          return DiceBearAvatarService.toCircularAvatar(
                            avatarProvider.generateAvatar(
                              seed: callerName,
                              size: 300,
                              backgroundColor: colorScheme.primary,
                            ),
                            radius: 72,
                          );
                        },
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(color: colorScheme.primary),
                            ),
                          );
                        },
                      ),
                    ),
                  )
                else if (shouldShowAvatar && callerName.isNotEmpty && callerName != 'Unknown Caller')
                  DiceBearAvatarService.toCircularAvatar(
                    avatarProvider.generateAvatar(seed: callerName, size: 300, backgroundColor: colorScheme.primary),
                    radius: 72,
                  ),
                const SizedBox(height: 24),
                Text(
                  callerName,
                  style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(callStatus, style: textTheme.titleMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _minimizeCallWindow,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Minimize to Hover Window'),
                ),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _sipBackend.toggleMute,
                      icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                      label: Text(_sipBackend.isMuted ? 'Unmute' : 'Mute'),
                    ),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      onPressed: _hangUpFromHoverWindow,
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.error,
                        foregroundColor: colorScheme.onError,
                      ),
                      icon: const Icon(Icons.call_end),
                      label: const Text('Hang Up'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCallHoverWindow(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final call = _sipBackend.activeCall ?? _sipBackend.incomingCall;
    final activeRoomId = _sipBackend.activeGroupRoomId;
    final callerName = activeRoomId == null ? _sipBackend.resolveCallerName(call) : 'Room $activeRoomId';
    final compactStatus = activeRoomId == null
        ? (_sipBackend.isMuted ? 'In call • Muted' : 'In call')
        : (_sipBackend.isMuted ? 'In room • Muted' : 'In room');

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.call, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    callerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _expandCallWindow,
                  tooltip: activeRoomId == null ? 'Open call screen' : 'Open room screen',
                  icon: const Icon(Icons.open_in_full),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(compactStatus, style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _sipBackend.toggleMute,
                  icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                  label: Text(_sipBackend.isMuted ? 'Unmute' : 'Mute'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _hangUpFromHoverWindow,
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  icon: const Icon(Icons.call_end),
                  label: const Text('Hang Up'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showIncomingCallSnackCard(String callId) {
    if (!mounted) return;
    if (_sipBackend.incomingCallId != callId) return;
    if (_incomingSnackVisible || _incomingSnackCallId == callId) return;

    _incomingSnackVisible = true;
    _incomingSnackCallId = callId;

    final incomingCall = _sipBackend.callsById[callId] ?? _sipBackend.incomingCall;
    final callerName = _sipBackend.resolveCallerName(incomingCall, fallback: callId);

    AppNotificationService().show(
      AppNotification(
        message: 'Incoming call from $callerName',
        actionLabel: 'Answer',
        onAction: () => _answerIncomingCall(callId),
        secondaryActionLabel: 'Reject',
        onSecondaryAction: () => _rejectIncomingCall(callId),
        autoDismiss: const Duration(minutes: 5),
        onDismissed: () {
          if (mounted && _incomingSnackCallId == callId) {
            _incomingSnackVisible = false;
            _incomingSnackCallId = null;
          }
        },
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppForeground = state == AppLifecycleState.resumed;
  }

  String _getTitleForRoute(String location) {
    if (location == '/') {
      return 'LAN Nexus - Server Discovery';
    } else if (location == '/dashboard') {
      return 'LAN Nexus - Game Library';
    } else if (location == '/schedules') {
      return 'LAN Nexus - Events';
    } else if (location == '/settings') {
      return 'LAN Nexus - Settings';
    } else if (location == '/sip-test') {
      return 'LAN Nexus - SIP UA Test';
    } else if (location == '/sip-call') {
      return 'LAN Nexus - Active Call';
    } else if (location == '/sip-rooms') {
      return 'LAN Nexus - Voice Rooms';
    } else if (location == '/avatar-editor') {
      return 'LAN Nexus - Avatar Editor';
    } else if (location == '/licenses') {
      return 'LAN Nexus - Open Source Licenses';
    } else if (location == '/avatar-sync') {
      return 'LAN Nexus - Avatar Sync';
    } else if (location.startsWith('/game/')) {
      // Try to get game from extra
      final game = widget.state.extra as Game?;
      if (game != null) {
        return 'LAN Nexus - ${game.name}';
      }
      return 'LAN Nexus - Game Details';
    }
    return 'LAN Nexus';
  }

  Widget? _leadingWidget;

  void updateLeading(Widget? leading) {
    if (!mounted) return;
    setState(() {
      _leadingWidget = leading;
    });
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.state.uri.path;
    final colorScheme = Theme.of(context).colorScheme;
    final hasActiveCall = _sipBackend.activeCall != null;
    final isOnSipRooms = location == '/sip-rooms';
    final showCallHoverWindow =
        !isOnSipRooms && hasActiveCall && (_sipBackend.isCallUiMinimized || _sipBackend.isInGroupRoom);
    final showFullCallOverlay = hasActiveCall && !_sipBackend.isCallUiMinimized && !_sipBackend.isInGroupRoom;
    const overlayAnimationDuration = Duration(milliseconds: 240);

    // Add back button for detail pages if _leadingWidget is null
    final leading =
        _leadingWidget ??
        (location == '/avatar-editor' || location == '/licenses'
            ? IconButton(
                padding: const EdgeInsets.all(0),
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/settings');
                  }
                },
              )
            : null);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Column(
        children: [
          CustomTitleBar(title: _getTitleForRoute(location), leading: leading),
          Expanded(
            child: MicrophoneErrorListener(
              child: Stack(
                children: [
                  Positioned.fill(child: widget.child),
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: !showFullCallOverlay,
                      child: AnimatedOpacity(
                        opacity: showFullCallOverlay ? 1 : 0,
                        duration: overlayAnimationDuration,
                        curve: Curves.easeInOut,
                        child: AnimatedScale(
                          scale: showFullCallOverlay ? 1 : 0.96,
                          duration: overlayAnimationDuration,
                          curve: Curves.easeInOut,
                          child: _buildFullCallOverlay(context),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: IgnorePointer(
                      ignoring: !showCallHoverWindow,
                      child: AnimatedOpacity(
                        opacity: showCallHoverWindow ? 1 : 0,
                        duration: overlayAnimationDuration,
                        curve: Curves.easeInOut,
                        child: AnimatedScale(
                          scale: showCallHoverWindow ? 1 : 0.92,
                          duration: overlayAnimationDuration,
                          curve: Curves.easeInOut,
                          child: _buildCallHoverWindow(context),
                        ),
                      ),
                    ),
                  ),
                  const GameLaunchPopupLayer(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
