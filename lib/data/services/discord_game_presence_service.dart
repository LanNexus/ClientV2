import 'dart:async';
import 'dart:io';

import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:flutter/foundation.dart';

import '../../core/utils/game_launch_link.dart';
import 'desktop_discord_client.dart';

class DiscordGamePresenceService {
  DiscordGamePresenceService({
    this.applicationId = const String.fromEnvironment(
      'DISCORD_APPLICATION_ID',
      defaultValue: '1569704982041596055',
    ),
    DiscordRPC Function()? createClient,
    this.retryInterval = const Duration(seconds: 15),
    bool? available,
    this.onJoinGame,
  }) : _createClient = createClient ?? DesktopDiscordClient.new,
       _available = available ?? DiscordRPC.isAvailable;

  final String applicationId;
  final DiscordRPC Function() _createClient;
  final bool _available;
  final Duration retryInterval;
  final void Function(GameLaunchLink link)? onJoinGame;
  DiscordRPC? _client;
  StreamSubscription<DiscordJoinGameEvent>? _joinSubscription;
  StreamSubscription<DiscordJoinRequestEvent>? _joinRequestSubscription;
  StreamSubscription<DiscordErrorEvent>? _errorSubscription;
  Timer? _retryTimer;
  Future<void> _pending = Future.value();
  String? _gameName;
  String? _serverName;
  String? _gameIconUrl;
  DateTime? _startTime;
  String? _joinSecret;
  int? _playerCount;
  int? _maxPlayers;
  bool _listenForJoins = false;
  int _revision = 0;
  int _publishedRevision = -1;
  bool _disposed = false;

  void start() {
    if (_disposed ||
        !_available ||
        applicationId.trim().isEmpty ||
        _listenForJoins)
      return;
    _listenForJoins = true;
    unawaited(_registerLinuxLaunch());
    _retryTimer ??= Timer.periodic(retryInterval, (_) => _enqueueSync());
    _enqueueSync();
  }

  Future<void> _registerLinuxLaunch() async {
    if (!Platform.isLinux ||
        !RegExp(r'^[0-9]+$').hasMatch(applicationId.trim())) {
      return;
    }
    try {
      final environment = Platform.environment;
      final home = environment['HOME'];
      final dataHome = environment['XDG_DATA_HOME'];
      final directory = dataHome != null && dataHome.startsWith('/')
          ? dataHome
          : home == null
          ? null
          : '$home/.local/share';
      if (directory == null) {
        debugPrint(
          'Discord join: launch registration unavailable without a home directory',
        );
        return;
      }
      final executable = environment['APPIMAGE'] ?? Platform.resolvedExecutable;
      if (executable.contains('\n') || executable.contains('\r')) {
        throw const FormatException('Invalid executable path');
      }
      final escapedExecutable = executable
          .replaceAll('\\', '\\\\')
          .replaceAll('"', '\\"')
          .replaceAll('`', '\\`')
          .replaceAll('\$', '\\\$')
          .replaceAll('%', '%%');
      final scheme = 'discord-${applicationId.trim()}';
      final desktopName = '$scheme.desktop';
      final desktopFile = File('$directory/applications/$desktopName');
      await desktopFile.parent.create(recursive: true);
      await desktopFile.writeAsString(
        '[Desktop Entry]\n'
        'Type=Application\n'
        'Name=LAN Nexus (Discord)\n'
        'Exec="$escapedExecutable" %u\n'
        'Terminal=false\n'
        'NoDisplay=true\n'
        'MimeType=x-scheme-handler/$scheme;\n',
      );
      try {
        final cacheResult = await Process.run('update-desktop-database', [
          desktopFile.parent.path,
        ]);
        if (cacheResult.exitCode != 0) {
          debugPrint('Discord join: desktop application cache refresh failed');
        }
      } on ProcessException catch (error) {
        debugPrint(
          'Discord join: desktop application cache refresh unavailable: $error',
        );
      }
      final result = await Process.run('xdg-mime', [
        'default',
        desktopName,
        'x-scheme-handler/$scheme',
      ]);
      if (result.exitCode != 0) {
        throw ProcessException(
          'xdg-mime',
          const [],
          'Registration failed',
          result.exitCode,
        );
      }
      debugPrint('Discord join: Linux launch handler registered');
    } catch (error) {
      debugPrint('Discord join: launch registration failed: $error');
    }
  }

  void updateGame(
    String? name, {
    String? serverName,
    String? gameIconUrl,
    DateTime? startTime,
    String? joinSecret,
    int? playerCount,
    int? maxPlayers,
  }) {
    if (_disposed || !_available || applicationId.trim().isEmpty) return;
    if (_gameName == name &&
        _serverName == serverName &&
        _gameIconUrl == gameIconUrl &&
        _startTime == startTime &&
        _joinSecret == joinSecret &&
        _playerCount == playerCount &&
        _maxPlayers == maxPlayers) {
      return;
    }
    _gameName = name;
    _serverName = serverName;
    _gameIconUrl = gameIconUrl;
    _startTime = startTime;
    _joinSecret = joinSecret;
    _playerCount = playerCount;
    _maxPlayers = maxPlayers;
    _revision++;
    if (name == null && !_listenForJoins) {
      _retryTimer?.cancel();
      _retryTimer = null;
    } else {
      _retryTimer ??= Timer.periodic(retryInterval, (_) => _enqueueSync());
    }
    _enqueueSync();
  }

  void _enqueueSync() {
    if (_disposed) return;
    _pending = _pending.then((_) => _sync());
  }

  Future<void> _sync() async {
    if (_disposed) return;
    try {
      if (!(_client?.isConnected ?? false)) {
        if (_gameName == null && !_listenForJoins) return;
        await _joinSubscription?.cancel();
        await _joinRequestSubscription?.cancel();
        await _errorSubscription?.cancel();
        await _client?.dispose();
        final client = _createClient();
        _client = client;
        _errorSubscription = client.onError.listen((event) {
          debugPrint('Discord RPC error ${event.errorCode}: ${event.message}');
        });
        _joinSubscription = client.onJoinGame.listen((event) {
          debugPrint('Discord join: event received');
          final link = GameLaunchLink.fromDiscordJoinSecret(event.joinSecret);
          if (link == null) {
            debugPrint('Discord join: ignored invalid join secret');
            return;
          }
          if (_disposed || onJoinGame == null) {
            debugPrint(
              'Discord join: ignored because the join handler is unavailable',
            );
            return;
          }
          debugPrint(
            'Discord join: forwarding game ${link.gameId}, '
            'game server ${link.gameServerId} to the launcher',
          );
          onJoinGame!(link);
        });
        _joinRequestSubscription = client.onJoinRequest.listen((event) async {
          final secret = _joinSecret;
          final joinable =
              secret != null &&
              GameLaunchLink.fromDiscordJoinSecret(secret) != null;
          if (_disposed || !joinable) {
            debugPrint(
              'Discord join: ignored join request from '
              '${event.user.username}; no joinable game',
            );
            return;
          }
          try {
            await client.acceptJoinRequest(event.user.userId);
            debugPrint(
              'Discord join: accepted join request from '
              '${event.user.username}',
            );
          } catch (error) {
            debugPrint('Discord join: failed to accept join request: $error');
          }
        });
        await client.initialize(applicationId.trim());
        debugPrint('Discord join: RPC initialized; listening for join events');
        _publishedRevision = -1;
      }
      if (_disposed) return;
      if (_gameName == null) {
        if (_publishedRevision != _revision) await _client!.clearPresence();
        _publishedRevision = _revision;
        return;
      }
      if (_publishedRevision != _revision) {
        final revision = _revision;
        final name = _gameName!;
        final serverName = _serverName?.trim();
        final iconUrl = Uri.tryParse(_gameIconUrl?.trim() ?? '');
        final hasIcon =
            iconUrl != null &&
            (iconUrl.scheme == 'https' || iconUrl.scheme == 'http') &&
            iconUrl.host.isNotEmpty &&
            iconUrl.userInfo.isEmpty;
        final secret = _joinSecret;
        final joinLink = secret == null
            ? null
            : GameLaunchLink.fromDiscordJoinSecret(secret);
        final playerCount = _playerCount;
        final maxPlayers = _maxPlayers;
        final joinable =
            joinLink != null &&
            playerCount != null &&
            maxPlayers != null &&
            playerCount > 0 &&
            maxPlayers >= playerCount;
        debugPrint(
          'Discord join: publishing game $name; joinable=$joinable; '
          'valid secret=${secret != null && GameLaunchLink.fromDiscordJoinSecret(secret) != null}; '
          'player count=$playerCount; capacity=$maxPlayers',
        );
        await _client!.setPresence(
          DiscordPresence(
            details: String.fromCharCodes(name.runes.take(128)),
            state: (serverName?.isNotEmpty ?? false)
                ? String.fromCharCodes(serverName!.runes.take(128))
                : null,
            statusDisplayType: DiscordStatusDisplayType.details,
            instance: joinable,
            secrets: joinable ? DiscordSecrets(join: secret) : null,
            party: joinable
                ? DiscordParty(
                    id: 'lannexus:${joinLink.serverId}:${joinLink.gameServerId}',
                    currentSize: playerCount,
                    maxSize: maxPlayers,
                    privacy: DiscordPartyPrivacy.public_,
                  )
                : null,
            largeAsset: hasIcon
                ? DiscordAsset(
                    url: iconUrl.toString(),
                    text: String.fromCharCodes(name.runes.take(128)),
                  )
                : const DiscordAsset(key: 'lan_nexus', text: 'LAN Nexus'),
            timestamps: _startTime == null
                ? null
                : DiscordTimestamps.started(_startTime!),
          ),
        );
        _publishedRevision = revision;
      }
    } catch (error) {
      debugPrint('Discord presence unavailable: $error');
      final client = _client;
      _client = null;
      try {
        await _joinSubscription?.cancel();
        _joinSubscription = null;
        await _joinRequestSubscription?.cancel();
        _joinRequestSubscription = null;
        await _errorSubscription?.cancel();
        _errorSubscription = null;
        await client?.dispose();
      } catch (error) {
        debugPrint('Discord presence cleanup failed: $error');
      }
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _retryTimer?.cancel();
    await _pending;
    final client = _client;
    _client = null;
    await _joinSubscription?.cancel();
    _joinSubscription = null;
    await _joinRequestSubscription?.cancel();
    _joinRequestSubscription = null;
    await _errorSubscription?.cancel();
    _errorSubscription = null;
    try {
      if (client?.isConnected ?? false) await client!.clearPresence();
    } catch (error) {
      debugPrint('Discord presence cleanup failed: $error');
    }
    try {
      await client?.dispose();
    } catch (error) {
      debugPrint('Discord presence cleanup failed: $error');
    }
  }
}
