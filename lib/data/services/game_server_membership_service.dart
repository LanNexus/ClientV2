import 'dart:async';

import 'package:flutter/foundation.dart';

import 'game_websocket_service.dart';

class GameServerMembershipService {
  GameServerMembershipService({required this.socket, required this.onChanged}) {
    _subscription = socket.playerSnapshots.listen(_onSnapshot);
  }

  final GameWebSocketService socket;
  final void Function(bool joined) onChanged;
  late final StreamSubscription<Map<String, dynamic>?> _subscription;
  String? _gameId;
  int? _serverId;
  String? _username;
  bool _joined = false;
  int? _playerCount;
  int? _maxPlayers;

  bool get joined => _joined;
  String? get gameId => _gameId;
  int? get serverId => _serverId;
  int? get playerCount => _playerCount;
  int? get maxPlayers => _maxPlayers;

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
    socket.subscribeServerPlayers(gameId, serverId);
  }

  void _onSnapshot(Map<String, dynamic>? snapshot) {
    if (snapshot == null) {
      _playerCount = null;
      _maxPlayers = null;
      _setJoined(false);
      return;
    }
    if (snapshot['gameId'] != _gameId || snapshot['serverId'] != _serverId)
      return;
    final players = snapshot['players'];
    final oldPlayerCount = _playerCount;
    final oldMaxPlayers = _maxPlayers;
    _playerCount = snapshot['playerCount'] is int
        ? snapshot['playerCount'] as int
        : null;
    _maxPlayers = snapshot['maxPlayers'] is int
        ? snapshot['maxPlayers'] as int
        : null;
    final wasJoined = _joined;
    _setJoined(
      players is List &&
          players.any((player) => player is Map && player['name'] == _username),
    );
    debugPrint(
      'Discord join: username matched: $_joined; player count: $_playerCount; capacity: $_maxPlayers',
    );
    if (_joined &&
        wasJoined &&
        (oldPlayerCount != _playerCount || oldMaxPlayers != _maxPlayers)) {
      onChanged(true);
    }
  }

  void _setJoined(bool value) {
    if (_joined == value) return;
    _joined = value;
    onChanged(value);
  }

  void clear() {
    final serverId = _serverId;
    _gameId = null;
    _serverId = null;
    _username = null;
    _playerCount = null;
    _maxPlayers = null;
    if (serverId != null) socket.unsubscribeServerPlayers(serverId);
    _setJoined(false);
  }

  Future<void> dispose() async {
    clear();
    await _subscription.cancel();
  }
}
