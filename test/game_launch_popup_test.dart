import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/domain/entities/game.dart';
import 'package:lannexus/presentation/providers/game_launch_popup.dart';

void main() {
  test('launches or cancels pending requests and rejects duplicates', () async {
    final popup = GameLaunchPopup.instance;
    final owner = Object();
    final game = Game(id: 'game', name: 'Example');
    popup.attach(owner);
    addTearDown(() => popup.detach(owner));

    final first = popup.show(game);
    expect(popup.value, same(game));
    expect(await popup.show(game), isFalse);
    popup.launch();
    expect(await first, isTrue);
    expect(popup.value, isNull);

    final second = popup.show(game);
    popup.cancel();
    popup.launch();
    expect(await second, isFalse);
  });

  test('detaching the shell cancels pending launch requests', () async {
    final popup = GameLaunchPopup.instance;
    final owner = Object();
    popup.attach(owner);
    final pending = popup.show(Game(id: 'game', name: 'Example'));
    popup.detach(owner);
    expect(await pending, isFalse);
    expect(popup.value, isNull);
    expect(await popup.show(Game(id: 'game', name: 'Example')), isFalse);
  });
}
