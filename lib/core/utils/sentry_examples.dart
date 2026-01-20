// Example: How to add Sentry tracking to existing services
// This is a reference file - DO NOT import into the app

import 'package:lan_nexus/core/utils/sentry_helper.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

// Example 1: Add error tracking to a data source method
class ExampleDataSource {
  Future<List<dynamic>> fetchData() async {
    try {
      // Add breadcrumb before making request
      SentryHelper.addBreadcrumb('Fetching data from server', category: 'network');

      final response = await makeHttpRequest();

      // Track successful network request
      SentryHelper.addNetworkBreadcrumb(method: 'GET', url: '/api/data', statusCode: response.statusCode);

      return parseResponse(response);
    } catch (e, stackTrace) {
      // Capture error with context
      await SentryHelper.captureException(
        e,
        stackTrace: stackTrace,
        context: 'Failed to fetch data',
        extras: {'endpoint': '/api/data'},
      );
      rethrow; // Re-throw to let caller handle it
    }
  }
}

// Example 2: Track performance of slow operations
class ExampleService {
  Future<void> performSlowOperation() async {
    return await SentryHelper.trackTransaction(
      operation: 'slow.operation',
      description: 'Processing large file',
      task: () async {
        // Your slow operation here
        await Future.delayed(Duration(seconds: 2));
      },
    );
  }
}

// Example 3: Add user context after server selection
void onServerSelected(Server server) {
  SentryHelper.setUser(
    id: server.id,
    username: server.name,
    extras: {'server_ip': server.ipAddress, 'server_port': server.port.toString(), 'protocol': server.protocol},
  );

  // Also set as tags for easier filtering in Sentry
  SentryHelper.setTag('server_id', server.id);
  SentryHelper.setTag('server_type', server.protocol);
}

// Example 4: Clear user context on disconnect
void onServerDisconnected() {
  SentryHelper.clearUser();
  SentryHelper.addBreadcrumb('Disconnected from server', category: 'connection');
}

// Example 5: Add custom context for debugging
void setupGameContext(Game game) {
  SentryHelper.setContext('game', {
    'id': game.id,
    'name': game.name,
    'version': game.version,
    'size_mb': (game.sizeInBytes / 1024 / 1024).toStringAsFixed(2),
  });
}

// Example 6: Track user actions in UI
void onGameCardTapped(Game game) {
  SentryHelper.addBreadcrumb(
    'User tapped game card: ${game.name}',
    category: 'ui.interaction',
    data: {'game_id': game.id, 'game_name': game.name, 'action': 'card_tap'},
  );
}

// Example 7: Capture info messages (not errors)
Future<void> downloadCompleted(Game game) async {
  await SentryHelper.captureMessage(
    'Game download completed: ${game.name}',
    level: SentryLevel.info,
    extras: {'game_id': game.id, 'game_name': game.name, 'download_size': game.sizeInBytes.toString()},
  );
}

// Example 8: Add breadcrumbs in a critical flow
Future<void> launchGameFlow(Game game) async {
  SentryHelper.addBreadcrumb('Starting game launch flow', category: 'game.launch');

  // Check if game is installed
  SentryHelper.addBreadcrumb('Checking if game is installed');
  final isInstalled = await checkInstallation(game);

  if (!isInstalled) {
    SentryHelper.addBreadcrumb('Game not installed, starting download');
    await downloadGame(game);
  }

  SentryHelper.addBreadcrumb('Executing launch script');
  await executeLaunchScript(game);

  SentryHelper.addBreadcrumb('Game launched successfully', level: SentryLevel.info);
}

// Example 9: Handle stream errors
void setupWebSocketListeners(Stream<dynamic> stream) {
  stream.listen(
    (data) {
      SentryHelper.addBreadcrumb('WebSocket message received', category: 'websocket');
      // Handle data
    },
    onError: (error, stackTrace) {
      SentryHelper.captureException(error, stackTrace: stackTrace, context: 'WebSocket stream error');
    },
  );
}

// Example 10: Manually create a transaction for custom tracking
Future<void> installGameWithTracking(Game game) async {
  final transaction = Sentry.startTransaction('game.install', 'Installing ${game.name}');

  try {
    // Create child spans for sub-operations
    final downloadSpan = transaction.startChild('download', description: 'Downloading game files');
    await downloadGameFiles(game);
    await downloadSpan.finish(status: SpanStatus.ok());

    final extractSpan = transaction.startChild('extract', description: 'Extracting archive');
    await extractArchive(game);
    await extractSpan.finish(status: SpanStatus.ok());

    final verifySpan = transaction.startChild('verify', description: 'Verifying installation');
    await verifyInstallation(game);
    await verifySpan.finish(status: SpanStatus.ok());

    // Mark transaction as successful
    transaction.status = SpanStatus.ok();
  } catch (e, stackTrace) {
    // Mark transaction as failed
    transaction.status = SpanStatus.internalError();
    transaction.throwable = e;

    await SentryHelper.captureException(
      e,
      stackTrace: stackTrace,
      context: 'Game installation failed',
      extras: {'game_id': game.id, 'game_name': game.name},
    );

    rethrow;
  } finally {
    // Always finish the transaction
    await transaction.finish();
  }
}

// Stub classes/methods for examples
class Server {
  final String id;
  final String name;
  final String ipAddress;
  final int port;
  final String protocol;

  Server({required this.id, required this.name, required this.ipAddress, required this.port, required this.protocol});
}

class Game {
  final String id;
  final String name;
  final String version;
  final int sizeInBytes;

  Game({required this.id, required this.name, required this.version, required this.sizeInBytes});
}

Future<dynamic> makeHttpRequest() async => null;
dynamic parseResponse(dynamic response) => [];
Future<bool> checkInstallation(Game game) async => false;
Future<void> downloadGame(Game game) async {}
Future<void> executeLaunchScript(Game game) async {}
Future<void> downloadGameFiles(Game game) async {}
Future<void> extractArchive(Game game) async {}
Future<void> verifyInstallation(Game game) async {}
