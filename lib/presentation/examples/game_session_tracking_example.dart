import 'package:lan_nexus/data/services/game_session_tracking_service.dart';
import 'package:lan_nexus/domain/entities/game.dart';

/// Example demonstrating how to use GameSessionTrackingService
///
/// This service automatically:
/// 1. Finds the game process PID after launch
/// 2. Registers the session with the API (POST /api/game-sessions)
/// 3. Monitors the process every 2 seconds
/// 4. Sends ping after 60 seconds and continues every 60s (POST /api/game-sessions/ping)
/// 5. Ends the session when process closes (POST /api/game-sessions/end-current)
void main() async {
  // Example 1: Automatic tracking via GameLauncherService
  // When you launch a game using GameLauncherService, it automatically
  // starts tracking if a session tracker was provided during initialization

  print('=== Example: Session Tracking ===');
  print('The GameLauncherService now automatically tracks game sessions.');
  print('');

  // Example 2: Manual tracking (if needed)
  final tracker = GameSessionTrackingService(baseUrl: 'https://example.com');

  // Create a test game
  final game = Game(
    id: 'game-123',
    gameID: '456', // Integer ID from API
    name: 'Test Game',
    executable: 'game.exe', // Can be just filename or full path
    executables: ['game.exe', 'launcher.exe'], // Optional: multiple executables to monitor
  );

  // Start tracking after launching the game
  print('Starting game session tracking...');
  final pid = await tracker.startTrackingGame(game);

  if (pid != null) {
    print('✓ Game process found with PID: $pid');
    print('✓ Session registered with API');
    print('✓ Monitoring started (checks every 2 seconds)');
    print('✓ Ping scheduled (will ping after 60 seconds, then every 60s)');
    print('');
    print('The tracker will automatically:');
    print('  - Monitor the process every 2 seconds');
    print('  - Send pings to the server every 60 seconds');
    print('  - End the session when the game closes');
  } else {
    print('✗ Could not find game process');
  }

  // Check if tracking a game
  if (tracker.isTracking(game.id)) {
    print('\nCurrently tracking: ${game.name}');
  }

  // Get session info
  final session = tracker.getSession(game.id);
  if (session != null) {
    print('Session started at: ${session.startTime}');
    print('Process ID: ${session.pid}');
  }

  // Manual cleanup (optional - normally happens automatically)
  // await tracker.stopTrackingGame(game.id);
  // await tracker.dispose(); // Stops all tracking
}
