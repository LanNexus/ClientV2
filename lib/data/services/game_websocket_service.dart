import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Native LAN Nexus /ws events; no legacy PHP broadcast configuration is required.
class GameWebSocketService {
  final String baseUrl;
  final Future<String?> Function() sessionToken;
  final Duration reconnectDelay;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final _deletions = StreamController<String>.broadcast();
  final _syncRequests = StreamController<void>.broadcast();
  final _scheduleSyncRequests = StreamController<void>.broadcast();
  final _trackingEvents = StreamController<Map<String, dynamic>>.broadcast();
  final _playerSnapshots = StreamController<Map<String, dynamic>?>.broadcast();
  final Map<int, String> _playerSubscriptions = {};
  WebSocket? _socket;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  Timer? _readyTimeout;
  int _generation = 0;
  int _attempts = 0;
  bool _stopped = true;
  bool _disposed = false;
  bool _connecting = false;
  bool _connected = false;
  DateTime? _connectedAt;
  DateTime? _lastDisconnectedAt;
  String? _lastDisconnectReason;

  GameWebSocketService({
    required this.baseUrl,
    required this.sessionToken,
    this.reconnectDelay = const Duration(seconds: 1),
  });

  Stream<Map<String, dynamic>> get gameUpdates => _updates.stream;
  Stream<String> get gameDeletions => _deletions.stream;
  Stream<void> get syncRequests => _syncRequests.stream;
  Stream<void> get scheduleSyncRequests => _scheduleSyncRequests.stream;
  Stream<Map<String, dynamic>> get trackingEvents => _trackingEvents.stream;
  Stream<Map<String, dynamic>?> get playerSnapshots => _playerSnapshots.stream;
  bool get isConnected => _connected;
  bool get isConnecting => _connecting;
  DateTime? get connectedAt => _connectedAt;
  DateTime? get lastDisconnectedAt => _lastDisconnectedAt;
  String? get lastDisconnectReason => _lastDisconnectReason;

  void subscribeServerPlayers(String gameId, int serverId) {
    if (_disposed) return;
    _playerSubscriptions[serverId] = gameId;
    debugPrint(
      'Discord join: watching game server $serverId (socket ready: $_connected)',
    );
    _sendPlayerSubscription(
      'server:players:subscribe',
      serverId,
      gameId: gameId,
    );
  }

  void unsubscribeServerPlayers(int serverId) {
    if (_playerSubscriptions.remove(serverId) == null) return;
    _sendPlayerSubscription('server:players:unsubscribe', serverId);
  }

  void _sendPlayerSubscription(String type, int serverId, {String? gameId}) {
    final socket = _socket;
    if (!_connected || socket == null || socket.readyState != WebSocket.open)
      return;
    socket.add(
      jsonEncode({
        'type': type,
        'payload': {'serverId': serverId, if (gameId != null) 'gameId': gameId},
      }),
    );
  }

  bool sendTracking(
    String operation, {
    required String runId,
    required String gameId,
  }) {
    if (!const {
      'tracking:start',
      'tracking:heartbeat',
      'tracking:stop',
    }.contains(operation)) {
      throw ArgumentError.value(
        operation,
        'operation',
        'Unknown game tracking operation',
      );
    }
    final socket = _socket;
    if (!_connected || socket == null || socket.readyState != WebSocket.open)
      return false;
    socket.add(
      jsonEncode({
        'type': operation,
        'payload': {'runId': runId, 'gameId': gameId},
      }),
    );
    return true;
  }

  Future<void> connect() async {
    if (_disposed || _connecting || _socket != null) return;
    _stopped = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connecting = true;
    final generation = ++_generation;
    HttpClient? client;
    try {
      final token = await sessionToken();
      if (_disposed || _stopped || generation != _generation) return;
      if (token == null) {
        _lost(
          generation,
          'Reconnect to the LAN server to restore live updates.',
          retry: false,
        );
        return;
      }
      final origin = Uri.parse(baseUrl);
      if ((origin.scheme != 'http' && origin.scheme != 'https') ||
          origin.userInfo.isNotEmpty) {
        throw const FormatException('Invalid LAN server origin');
      }
      client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      final socket = await _upgrade(client, origin.resolve('/ws'), token);
      if (_disposed || _stopped || generation != _generation) {
        await socket.close();
        return;
      }
      _socket = socket;
      // The server pings too; a local heartbeat also detects a vanished LAN.
      socket.pingInterval = const Duration(seconds: 20);
      _subscription = socket.listen(
        (message) => _receive(generation, message),
        onError: (Object error, StackTrace stack) {
          _lost(generation, 'Live game connection interrupted; retrying.');
        },
        onDone: () {
          final rejected = socket.closeCode == 4001;
          _lost(
            generation,
            rejected
                ? 'Server sign-in expired or was revoked. Reconnect to restore live updates.'
                : 'Live game connection closed; retrying.',
            retry: !rejected,
          );
        },
        cancelOnError: true,
      );
      _readyTimeout = Timer(const Duration(seconds: 10), () {
        _lost(
          generation,
          'Server did not confirm the live game connection; retrying.',
        );
      });
    } catch (error) {
      // Transport errors may contain credential-bearing headers. Never log them.
      _lost(
        generation,
        'Could not connect live game updates securely; retrying.',
      );
    } finally {
      client?.close(force: true);
      if (generation == _generation && _socket == null) _connecting = false;
    }
  }

  Future<WebSocket> _upgrade(HttpClient client, Uri url, String token) async {
    // WebSocket.connect follows HTTP redirects. Build the upgrade explicitly so
    // a LAN server can never redirect a credential-bearing request elsewhere.
    final request = await client
        .getUrl(url)
        .timeout(const Duration(seconds: 12));
    request.followRedirects = false;
    final random = Random.secure();
    final nonce = base64Encode(
      List<int>.generate(16, (_) => random.nextInt(256)),
    );
    request.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
      ..set(HttpHeaders.connectionHeader, 'Upgrade')
      ..set(HttpHeaders.upgradeHeader, 'websocket')
      ..set('Sec-WebSocket-Key', nonce)
      ..set('Sec-WebSocket-Version', '13');
    final response = await request.close().timeout(const Duration(seconds: 12));
    final expected = base64Encode(
      sha1
          .convert(utf8.encode('${nonce}258EAFA5-E914-47DA-95CA-C5AB0DC85B11'))
          .bytes,
    );
    final connection = response.headers[HttpHeaders.connectionHeader]
        ?.join(',')
        .toLowerCase()
        .split(',');
    if (response.statusCode != HttpStatus.switchingProtocols ||
        response.headers.value(HttpHeaders.upgradeHeader)?.toLowerCase() !=
            'websocket' ||
        connection == null ||
        !connection.any((value) => value.trim() == 'upgrade') ||
        response.headers.value('Sec-WebSocket-Accept') != expected ||
        response.headers.value('Sec-WebSocket-Protocol') != null ||
        response.headers.value('Sec-WebSocket-Extensions') != null) {
      throw const WebSocketException(
        'Server rejected the live game WebSocket upgrade',
      );
    }
    return WebSocket.fromUpgradedSocket(
      await response.detachSocket(),
      serverSide: false,
      compression: CompressionOptions.compressionOff,
    );
  }

  void _receive(int generation, dynamic message) {
    if (_disposed || _stopped || generation != _generation) return;
    try {
      if (message is! String)
        throw const FormatException('Expected text WebSocket event');
      final event = jsonDecode(message);
      if (event is! Map<String, dynamic> || event['type'] is! String) {
        throw const FormatException('Invalid WebSocket event envelope');
      }
      final type = event['type'] as String;
      if (type == 'connection:ready') {
        if (_connected) return;
        _readyTimeout?.cancel();
        _connecting = false;
        _connected = true;
        _attempts = 0;
        _connectedAt = DateTime.now();
        _lastDisconnectReason = null;
        for (final entry in _playerSubscriptions.entries) {
          _sendPlayerSubscription(
            'server:players:subscribe',
            entry.key,
            gameId: entry.value,
          );
        }
        // A fresh snapshot covers events missed before auth or while disconnected.
        _syncRequests.add(null);
        _scheduleSyncRequests.add(null);
      } else if (type == 'server:players:snapshot') {
        final payload = event['payload'];
        if (!_connected ||
            payload is! Map<String, dynamic> ||
            payload['serverId'] is! int ||
            payload['gameId'] is! String ||
            payload['players'] is! List ||
            (payload['players'] as List).any(
              (player) => player is! Map || player['name'] is! String,
            )) {
          _playerSnapshots.add(null);
          debugPrint('Discord join: invalid player snapshot received');
          throw const FormatException('Invalid server players snapshot');
        }
        if (_playerSubscriptions[payload['serverId']] == payload['gameId']) {
          debugPrint(
            'Discord join: player snapshot received for server ${payload['serverId']}',
          );
          _playerSnapshots.add(payload);
        } else {
          debugPrint(
            'Discord join: ignored player snapshot for an unwatched server',
          );
        }
      } else if (type.startsWith('server:players:')) {
        debugPrint('Discord join: server player event $type');
      } else if (type == 'tracking:ack' || type == 'tracking:error') {
        final payload = event['payload'];
        if (!_connected ||
            payload is! Map<String, dynamic> ||
            (type == 'tracking:error' && payload['code'] is! String) ||
            (type == 'tracking:ack' &&
                (payload['runId'] is! String ||
                    payload['gameId'] is! String ||
                    !const {'active', 'ended'}.contains(payload['status'])))) {
          throw const FormatException('Invalid game tracking response');
        }
        _trackingEvents.add({'type': type, 'payload': payload});
      } else if (type == 'game:created' ||
          type == 'game:updated' ||
          type == 'game:deleted') {
        final payload = event['payload'];
        if (!_connected ||
            payload is! Map<String, dynamic> ||
            payload['id'] is! String ||
            (payload['id'] as String).isEmpty) {
          throw const FormatException('Invalid game WebSocket event');
        }
        if (type == 'game:deleted') {
          _deletions.add(payload['id'] as String);
        } else {
          _updates.add(payload);
        }
      } else if (const {
        'event:created',
        'event:updated',
        'event:deleted',
        'activity:created',
        'activity:updated',
        'activity:deleted',
      }.contains(type)) {
        final payload = event['payload'];
        if (!_connected ||
            payload is! Map<String, dynamic> ||
            payload['id'] is! String ||
            (payload['id'] as String).isEmpty) {
          throw const FormatException('Invalid schedule WebSocket event');
        }
        _scheduleSyncRequests.add(null);
      }
    } on FormatException {
      debugPrint('Invalid live event received; refreshing server data.');
      _syncRequests.add(null);
      _scheduleSyncRequests.add(null);
    }
  }

  void _lost(int generation, String reason, {bool retry = true}) {
    if (_disposed || _stopped || generation != _generation) return;
    ++_generation;
    _readyTimeout?.cancel();
    _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close());
    _connecting = false;
    _connected = false;
    _playerSnapshots.add(null);
    _connectedAt = null;
    _lastDisconnectedAt = DateTime.now();
    _lastDisconnectReason = reason;
    debugPrint(reason);
    if (!retry) {
      _stopped = true;
      return;
    }
    final milliseconds = min(
      30000,
      reconnectDelay.inMilliseconds * (1 << min(_attempts++, 5)),
    );
    _reconnectTimer = Timer(Duration(milliseconds: milliseconds), () {
      _reconnectTimer = null;
      if (!_stopped && !_disposed) unawaited(connect());
    });
  }

  Future<void> disconnect() async {
    _stopped = true;
    ++_generation;
    _reconnectTimer?.cancel();
    _readyTimeout?.cancel();
    _reconnectTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    final socket = _socket;
    _socket = null;
    _connecting = false;
    _connected = false;
    if (!_playerSnapshots.isClosed) _playerSnapshots.add(null);
    _connectedAt = null;
    _lastDisconnectedAt = DateTime.now();
    _lastDisconnectReason = 'Disconnected';
    await socket?.close();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect();
    await Future.wait([
      _updates.close(),
      _deletions.close(),
      _syncRequests.close(),
      _scheduleSyncRequests.close(),
      _trackingEvents.close(),
      _playerSnapshots.close(),
    ]);
  }
}
