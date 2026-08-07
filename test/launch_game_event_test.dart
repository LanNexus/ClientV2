import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/presentation/bloc/game/game_event.dart';

void main() {
  group('LaunchGame', () {
    test('defaults to waiting for a server', () {
      const event = LaunchGame('game-1');
      expect(event.waitForServer, isTrue);
    });

    test('allows skipping the wait path', () {
      const event = LaunchGame('game-1', waitForServer: false);
      expect(event.waitForServer, isFalse);
    });
  });
}
