import 'dart:async';

import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:flutter/foundation.dart';

import '../../core/utils/game_launch_link.dart';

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
  }) : _createClient = createClient ?? DiscordRPC.new,
       _available = available ?? DiscordRPC.isAvailable;

  final String applicationId;
  final DiscordRPC Function() _createClient;
  final bool _available;
  final Duration retryInterval;
  final void Function(GameLaunchLink link)? onJoinGame;
  DiscordRPC? _client;
  StreamSubscription<DiscordJoinGameEvent>? _joinSubscription;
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
    _retryTimer ??= Timer.periodic(retryInterval, (_) => _enqueueSync());
    _enqueueSync();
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
        await _errorSubscription?.cancel();
        await _client?.dispose();
        final client = _createClient();
        _client = client;
        _errorSubscription = client.onError.listen((event) {
          debugPrint('Discord RPC error code: ${event.errorCode}');
        });
        _joinSubscription = client.onJoinGame.listen((event) {
          final link = GameLaunchLink.fromDiscordJoinSecret(event.joinSecret);
          if (link != null && !_disposed) onJoinGame?.call(link);
        });
        await client.initialize(applicationId.trim());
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
        final playerCount = _playerCount;
        final maxPlayers = _maxPlayers;
        final joinable =
            secret != null &&
            GameLaunchLink.fromDiscordJoinSecret(secret) != null &&
            playerCount != null &&
            maxPlayers != null &&
            playerCount > 0 &&
            maxPlayers >= playerCount;
        await _client!.setPresence(
          DiscordPresence(
            details: String.fromCharCodes(
              ((serverName?.isNotEmpty ?? false) ? serverName! : name).runes
                  .take(128),
            ),
            state: (serverName?.isNotEmpty ?? false)
                ? String.fromCharCodes(name.runes.take(128))
                : null,
            statusDisplayType: DiscordStatusDisplayType.details,
            secrets: joinable ? DiscordSecrets(join: secret) : null,
            party: joinable
                ? DiscordParty(
                    id: secret,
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
