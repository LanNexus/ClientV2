import 'package:flutter/foundation.dart';
import '../../data/services/game_session_tracking_service.dart';
import '../../data/services/game_websocket_service.dart';
import '../../domain/entities/game.dart';

/// Pass a game from the server catalogue and its authenticated datasource socket.
/// The caller owns the returned tracker and must dispose it when finished.
Future<GameSessionTrackingService> trackGameExample(Game game, GameWebSocketService socket) async {
  final tracker = GameSessionTrackingService(baseUrl: socket.baseUrl, webSocketService: socket);
  await socket.connect();
  final pid = await tracker.startTrackingGame(game);
  if (pid == null) {
    await tracker.dispose();
    throw StateError('Could not find the game process');
  }

  final session = tracker.getSession(game.id)!;
  debugPrint('Tracking ${game.name}: PID $pid, run ${session.runId}');
  debugPrint('The process is checked every 2 seconds and reported every 30 seconds.');
  debugPrint('Socket reconnects retain the run ID; process exit queues a stop.');
  return tracker;
}
