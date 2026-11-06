import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/presentation/bloc/game/game_event.dart';

void main() {
  group('LaunchGame', () {
    test('stores the game ID', () {
      const event = LaunchGame('game-1');
      expect(event.gameId, 'game-1');
    });
  });
}
