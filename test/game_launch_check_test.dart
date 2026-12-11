import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/game_launch_check.dart';

void main() {
  test(
    'rejects a disconnected or different server without looking up a game',
    () async {
      var lookedUp = false;
      final result = await checkGameLaunch<String>(
        connected: () => false,
        lookup: () async {
          lookedUp = true;
          return 'game';
        },
      );
      expect(result.failure, GameLaunchFailure.disconnected);
      expect(lookedUp, isFalse);
    },
  );

  test('rejects missing games and lookup failures', () async {
    final missing = await checkGameLaunch<String>(
      connected: () => true,
      lookup: () async => null,
    );
    final unavailable = await checkGameLaunch<String>(
      connected: () => true,
      lookup: () async => throw StateError('offline'),
    );
    expect(missing.failure, GameLaunchFailure.notFound);
    expect(unavailable.failure, GameLaunchFailure.unavailable);
  });

  test('rejects a connection changed during lookup', () async {
    var connected = true;
    final pending = Completer<String?>();
    final result = checkGameLaunch<String>(
      connected: () => connected,
      lookup: () => pending.future,
    );
    connected = false;
    pending.complete('game');
    expect((await result).failure, GameLaunchFailure.changed);
  });

  test('returns a game verified on the connected server', () async {
    final result = await checkGameLaunch<String>(
      connected: () => true,
      lookup: () async => 'game',
    );
    expect(result.game, 'game');
    expect(result.failure, isNull);
  });
}
