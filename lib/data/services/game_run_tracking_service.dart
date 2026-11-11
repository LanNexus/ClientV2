import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'game_websocket_service.dart';

String createGameRunId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

class _Run {
  final String gameId;
  int? ownerId;
  bool stopping = false;
  bool sent = false;
  _Run(this.gameId, this.ownerId);
}

/// Keeps run identity independent of socket lifetime and retries unacknowledged
/// stops. Unobserved offline time is deliberately not uploaded as playtime.
class GameRunTrackingService {
  final GameWebSocketService socket;
  final Future<bool> Function() trackingEnabled;
  final int? Function() ownerId;
  final _runs = <String, _Run>{};
  late final StreamSubscription<void> _readySubscription;
  late final StreamSubscription<Map<String, dynamic>> _responseSubscription;
  late final Timer _heartbeat;
  bool _disposed = false;
  Future<void>? _pendingSync;

  GameRunTrackingService({
    required this.socket,
    required this.trackingEnabled,
    required this.ownerId,
    Duration heartbeatInterval = const Duration(seconds: 30),
  }) {
    _readySubscription = socket.syncRequests.listen((_) => _requestSync());
    _responseSubscription = socket.trackingEvents.listen(_receive);
    _heartbeat = Timer.periodic(heartbeatInterval, (_) => _requestSync());
  }

  void startRun({required String runId, required String gameId}) {
    if (_disposed) throw StateError('Game run tracking has been disposed');
    if (_runs.containsKey(runId)) return;
    _runs[runId] = _Run(gameId, ownerId());
    _requestSync();
  }

  void stopRun(String runId) {
    if (_disposed) return;
    final run = _runs[runId];
    if (run == null) return;
    run.stopping = true;
    _requestSync();
  }

  void _requestSync() {
    if (_pendingSync != null || _runs.isEmpty) return;
    final pending = sync();
    _pendingSync = pending;
    unawaited(
      pending.then(
        (_) => _pendingSync = null,
        onError: (Object error, StackTrace stack) {
          _pendingSync = null;
          // Preferences and transport errors must not include credential details.
          debugPrint('Game tracking could not sync; it will retry on the next heartbeat.');
        },
      ),
    );
  }

  Future<void> sync() async {
    if (_disposed || !socket.isConnected || _runs.isEmpty) return;
    final enabled = await trackingEnabled();
    if (_disposed || !socket.isConnected) return;
    final currentOwner = ownerId();
    if (currentOwner == null) return;
    for (final entry in _runs.entries.toList()) {
      final run = entry.value;
      if (run.ownerId != null && run.ownerId != currentOwner) {
        _runs.remove(entry.key);
        debugPrint('Discarded game tracking from a previous player session.');
        continue;
      }
      if (!enabled && !run.stopping) continue;
      if (!enabled && !run.sent) {
        _runs.remove(entry.key);
        continue;
      }
      run.ownerId ??= currentOwner;
      final operation = run.stopping ? 'tracking:stop' : (run.sent ? 'tracking:heartbeat' : 'tracking:start');
      if (socket.sendTracking(operation, runId: entry.key, gameId: run.gameId)) run.sent = true;
    }
  }

  void _receive(Map<String, dynamic> event) {
    final payload = event['payload'];
    if (payload is! Map<String, dynamic>) return;
    final runId = payload['runId'];
    if (event['type'] == 'tracking:error') {
      final code = payload['code'];
      debugPrint('Server rejected a game tracking message ($code).');
      if (const {'NOT_FOUND', 'FORBIDDEN', 'CONFLICT', 'VALIDATION_ERROR'}.contains(code)) {
        _runs.remove(runId);
      }
    } else if (payload['status'] == 'ended') {
      _runs.remove(runId);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _heartbeat.cancel();
    // Disposing the desktop transport does not mean the game process exited.
    try {
      await sync();
    } finally {
      _disposed = true;
      _runs.clear();
      await _readySubscription.cancel();
      await _responseSubscription.cancel();
    }
  }
}
