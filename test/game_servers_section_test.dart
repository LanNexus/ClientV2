import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/reverb_websocket_service.dart';
import 'package:lannexus/presentation/widgets/game_servers_section.dart';
import 'package:material_ui/material_ui.dart';

const _server = GameServerInfo(
  id: 'server-1',
  name: 'Test server',
  ipAddress: '192.168.1.10',
  serverPort: 7777,
  gameId: 'game-1',
  status: 'running',
);

Future<void> _pump(
  WidgetTester tester, {
  required bool hasJoinScript,
  required bool isInstalled,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GameServersSection(
            servers: const [_server],
            isLoading: false,
            hasJoinScript: hasJoinScript,
            isInstalled: isInstalled,
            onRefresh: () {},
            onJoin: (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

FilledButton _joinButton(WidgetTester tester) {
  return tester.widget<FilledButton>(
    find.ancestor(of: find.text('Join'), matching: find.byType(FilledButton)),
  );
}

void main() {
  testWidgets('Join is enabled when game is installed and has a join script', (
    tester,
  ) async {
    await _pump(tester, hasJoinScript: true, isInstalled: true);

    expect(_joinButton(tester).onPressed, isNotNull);
    expect(find.text('Install this game to join a server.'), findsNothing);
  });

  testWidgets('Join is disabled when the game is not installed', (
    tester,
  ) async {
    await _pump(tester, hasJoinScript: true, isInstalled: false);

    expect(_joinButton(tester).onPressed, isNull);
    expect(find.text('Install this game to join a server.'), findsOneWidget);
  });

  testWidgets('Join is disabled when no join script is configured', (
    tester,
  ) async {
    await _pump(tester, hasJoinScript: false, isInstalled: true);

    expect(_joinButton(tester).onPressed, isNull);
    expect(
      find.text('This game does not have a join script configured.'),
      findsOneWidget,
    );
  });
}
