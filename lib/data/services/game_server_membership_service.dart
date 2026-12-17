import 'dart:async';

import 'package:flutter/foundation.dart';

import 'game_websocket_service.dart';

class GameServerMembershipService {
  GameServerMembershipService({
    required this.socket,
    required this.onChanged,
    this.fetchServerIds,
    this.serverRefreshInterval = const Duration(seconds: 15),
  }) {
    _subscription = socket.playerSnapshots.listen(_onSnapshot);
  }

  final GameWebSocketService socket;
  final void Function(bool joined) onChanged;

  /// Lists the running server IDs for a game. When provided, [watchGame] can
  /// subscribe to every server and detect which one the player joined in game.
  final Future<List<int>> Function(String gameId)? fetchServerIds;
  final Duration serverRefreshInterval;
  late final StreamSubscription<Map<String, dynamic>?> _subscription;
  String? _gameId;
  int? _serverId;
  String? _username;
  bool _joined = false;
  int? _playerCount;
  int? _maxPlayers;
  bool _autoDetect = false;
  final Set<int> _candidateServerIds = {};
  Timer? _serverRefreshTimer;
  int _refreshGeneration = 0;

  bool get joined => _joined;
  String? get gameId => _gameId;
  int? get serverId => _serverId;
  int? get playerCount => _playerCount;
  int? get maxPlayers => _maxPlayers;

  /// Whether the joined server is being detected automatically from the
  /// player snapshots of all running servers for the watched game.
  bool get autoDetecting => _autoDetect;

  void watch({
    required String gameId,
    required int serverId,
    required String username,
  }) {
    clear();
    if (gameId.isEmpty || serverId <= 0 || username.trim().isEmpty) return;
    _gameId = gameId;
    _serverId = serverId;
    _username = username.trim();
    _candidateServerIds.add(serverId);
    socket.subscribeServerPlayers(gameId, serverId);
  }

  /// Watch every running server for a game and detect which one the player
  /// joins in game (for example after pressing Play instead of Join Server).
  void watchGame({required String gameId, required String username}) {
    clear();
    if (gameId.isEmpty || username.trim().isEmpty || fetchServerIds == null) {
      return;
    }
    _gameId = gameId;
    _username = username.trim();
    _autoDetect = true;
    unawaited(_refreshCandidateServers());
    _serverRefreshTimer = Timer.periodic(
      serverRefreshInterval,
      (_) => _refreshCandidateServers(),
    );
  }

  Future<void> _refreshCandidateServers() async {
    final fetch = fetchServerIds;
    final gameId = _gameId;
    if (!_autoDetect || fetch == null || gameId == null) return;
    final generation = ++_refreshGeneration;
    try {
      final ids = await fetch(gameId);
      if (!_autoDetect ||
          _gameId != gameId ||
          generation != _refreshGeneration) {
        return;
      }
      final candidates = ids.where((id) => id > 0).toSet();
      // Keep the joined server subscribed even if it briefly disappears from
      // the listing; its snapshots still report when the player leaves.
      final joinedId = _serverId;
      if (_joined && joinedId != null) candidates.add(joinedId);
      for (final id in _candidateServerIds.toList()) {
        if (!candidates.contains(id)) {
          _candidateServerIds.remove(id);
          socket.unsubscribeServerPlayers(id);
        }
      }
      for (final id in candidates) {
        if (_candidateServerIds.add(id)) {
          socket.subscribeServerPlayers(gameId, id);
        }
      }
    } catch (error) {
      debugPrint('Discord join: could not refresh game servers: $error');
    }
  }

  /// Whether [entries] is a player/bot list containing the watched username.
  bool _containsUsername(dynamic entries) =>
      entries is List &&
      entries.any((entry) => entry is Map && entry['name'] == _username);

  /// Queries may report counts as numeric strings (e.g. Quake's
  /// `sv_maxclients`), so accept both ints and numeric strings.
  int? _asCount(dynamic value) {
    if (value is int) return value;
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  void _onSnapshot(Map<String, dynamic>? snapshot) {
    if (snapshot == null) {
      _playerCount = null;
      _maxPlayers = null;
      if (_autoDetect) _serverId = null;
      _setJoined(false);
      return;
    }
    if (snapshot['gameId'] != _gameId) return;
    final snapshotServerId = snapshot['serverId'];
    // GameDig classifies ping-0 players (common on LAN, e.g. Quake III) as
    // bots, so match the username against both lists — like the web page.
    final containsUser =
        _containsUsername(snapshot['players']) ||
        _containsUsername(snapshot['bots']);
    if (_autoDetect) {
      if (!_candidateServerIds.contains(snapshotServerId)) return;
      // A snapshot from another server without the player must not clear the
      // join detected on the current server.
      if (!containsUser && snapshotServerId != _serverId) return;
    } else if (snapshotServerId != _serverId) {
      return;
    }
    final oldPlayerCount = _playerCount;
    final oldMaxPlayers = _maxPlayers;
    final oldServerId = _serverId;
    final wasJoined = _joined;
    final reportCounts = !_autoDetect || containsUser;
    _playerCount = reportCounts ? _asCount(snapshot['playerCount']) : null;
    _maxPlayers = reportCounts ? _asCount(snapshot['maxPlayers']) : null;
    if (_autoDetect) {
      _serverId = containsUser ? snapshotServerId as int : null;
    }
    _setJoined(containsUser);
    debugPrint(
      'Discord join: username matched: $_joined; server: $_serverId; player count: $_playerCount; capacity: $_maxPlayers',
    );
    if (_joined &&
        wasJoined &&
        (oldServerId != _serverId ||
            oldPlayerCount != _playerCount ||
            oldMaxPlayers != _maxPlayers)) {
      onChanged(true);
    }
  }

  void _setJoined(bool value) {
    if (_joined == value) return;
    _joined = value;
    onChanged(value);
  }

  void clear() {
    ++_refreshGeneration;
    _serverRefreshTimer?.cancel();
    _serverRefreshTimer = null;
    final serverIds = _candidateServerIds.toList();
    _candidateServerIds.clear();
    _autoDetect = false;
    _gameId = null;
    _serverId = null;
    _username = null;
    _playerCount = null;
    _maxPlayers = null;
    for (final id in serverIds) {
      socket.unsubscribeServerPlayers(id);
    }
    _setJoined(false);
  }

  Future<void> dispose() async {
    clear();
    await _subscription.cancel();
  }
}