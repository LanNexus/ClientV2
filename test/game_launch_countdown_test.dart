import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lannexus/domain/entities/game.dart';
import 'package:lannexus/presentation/providers/game_launch_popup.dart';
import 'package:lannexus/presentation/widgets/game_launch_countdown.dart';

void main() {
  testWidgets('popup layer preserves page layout and title-bar access', (
    tester,
  ) async {
    final popup = GameLaunchPopup.instance;
    final owner = Object();
    popup.attach(owner);
    addTearDown(() => popup.detach(owner));
    var titleBarClicks = 0;
    const pageKey = ValueKey('page');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextButton(
                onPressed: () => titleBarClicks++,
                child: const Text('Title bar'),
              ),
              Expanded(
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: ColoredBox(key: pageKey, color: Colors.blue),
                    ),
                    const GameLaunchPopupLayer(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byKey(pageKey)).height, greaterThan(100));
    final pending = popup.show(Game(id: 'game', name: 'Example'));
    await tester.pump();
    expect(find.text('Launching Example'), findsOneWidget);
    await tester.tap(find.text('Title bar'));
    expect(titleBarClicks, 1);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(await pending, isFalse);
    expect(tester.getSize(find.byKey(pageKey)).height, greaterThan(100));
  });

  testWidgets('launches only after two seconds', (tester) async {
    var launches = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: GameLaunchCountdown(
          game: Game(id: 'game', name: 'Example'),
          onLaunch: () => launches++,
          onCancel: () {},
        ),
      ),
    );
    expect(find.text('Launching Example'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(launches, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(launches, 1);
  });

  testWidgets('cancel and disposal prevent a later launch', (tester) async {
    var launches = 0;
    var cancelled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: GameLaunchCountdown(
          game: Game(id: 'game', name: 'Example'),
          onLaunch: () => launches++,
          onCancel: () => cancelled = true,
        ),
      ),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(seconds: 3));
    expect(launches, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    expect(cancelled, isTrue);
    expect(launches, 0);
  });
}
