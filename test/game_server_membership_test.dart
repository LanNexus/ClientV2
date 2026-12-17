import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/game_server_membership_service.dart';
import 'package:lannexus/data/services/game_websocket_service.dart';

class FakePlayerSocket extends GameWebSocketService {
  FakePlayerSocket()
    : super(baseUrl: 'http://localhost', sessionToken: () async => null);
  final controller = StreamController<Map<String, dynamic>?>.broadcast(
    sync: true,
  );
  final messages = <String>[];

  @override
  Stream<Map<String, dynamic>?> get playerSnapshots => controller.stream;
  @override
  void subscribeServerPlayers(String gameId, int serverId) =>
      messages.add('subscribe:$gameId:$serverId');
  @override
  void unsubscribeServerPlayers(int serverId) =>
      messages.add('unsubscribe:$serverId');
}

void main() {
  test(
    'matches only the selected server and exact nonempty username',
    () async {
      final socket = FakePlayerSocket();
      final changes = <bool>[];
      final membership = GameServerMembershipService(
        socket: socket,
        onChanged: changes.add,
      );
      membership.watch(gameId: 'game', serverId: 12, username: 'PlayerOne');
      socket.controller.add({
        'gameId': 'other',
        'serverId': 12,
        'players': [
          {'name': 'PlayerOne'},
        ],
      });
      expect(membership.joined, isFalse);
      socket.controller.add({
        'gameId': 'game',
        'serverId': 12,
        'players': [
          {'name': 'playerone'},
        ],
      });
      expect(membership.joined, isFalse);
      socket.controller.add({
        'gameId': 'game',
        'serverId': 12,
        'players': [
          {'name': 'PlayerOne'},
        ],
      });
      expect(membership.joined, isTrue);
      socket.controller.add(null);
      expect(membership.joined, isFalse);
      socket.controller.add({
        'gameId': 'game',
        'serverId': 12,
        'players': [
          {'name': 'PlayerOne'},
        ],
      });
      socket.controller.add({'gameId': 'game', 'serverId': 12, 'players': []});
      expect(changes, [true, false, true, false]);
      membership.watch(gameId: 'game', serverId: 13, username: '');
      expect(socket.messages, ['subscribe:game:12', 'unsubscribe:12']);
      await membership.dispose();
      await socket.controller.close();
      await socket.dispose();
    },
  );

  test('auto-detects the server the player joins in game', () async {
    final socket = FakePlayerSocket();
    final changes = <bool>[];
    var servers = [12, 13];
    final membership = GameServerMembershipService(
      socket: socket,
      onChanged: changes.add,
      fetchServerIds: (gameId) async => servers,
      serverRefreshInterval: const Duration(milliseconds: 20),
    );
    membership.watchGame(gameId: 'game', username: 'PlayerOne');
    await Future<void>.delayed(Duration.zero);
    expect(membership.autoDetecting, isTrue);
    expect(socket.messages, ['subscribe:game:12', 'subscribe:game:13']);

    // A snapshot without the player does not report a join.
    socket.controller.add({
      'gameId': 'game',
      'serverId': 12,
      'players': [
        {'name': 'SomeoneElse'},
      ],
      'playerCount': 1,
      'maxPlayers': 8,
    });
    expect(membership.joined, isFalse);

    // The player joins server 13 in game.
    socket.controller.add({
      'gameId': 'game',
      'serverId': 13,
      'players': [
        {'name': 'PlayerOne'},
      ],
      'playerCount': 2,
      'maxPlayers': 8,
    });
    expect(membership.joined, isTrue);
    expect(membership.serverId, 13);
    expect(membership.playerCount, 2);
    expect(membership.maxPlayers, 8);

    // Snapshots from other servers must not clear the detected join.
    socket.controller.add({
      'gameId': 'game',
      'serverId': 12,
      'players': [
        {'name': 'SomeoneElse'},
      ],
      'playerCount': 1,
      'maxPlayers': 8,
    });
    expect(membership.joined, isTrue);
    expect(membership.serverId, 13);

    // Player count changes on the joined server still notify.
    socket.controller.add({
      'gameId': 'game',
      'serverId': 13,
      'players': [
        {'name': 'PlayerOne'},
        {'name': 'SomeoneElse'},
      ],
      'playerCount': 3,
      'maxPlayers': 8,
    });
    expect(changes, [true, true]);

    // Leaving the joined server clears the join.
    socket.controller.add({
      'gameId': 'game',
      'serverId': 13,
      'players': <Map<String, String>>[],
      'playerCount': 0,
      'maxPlayers': 8,
    });
    expect(membership.joined, isFalse);
    expect(membership.serverId, isNull);
    expect(changes, [true, true, false]);

    // New servers are picked up by the periodic refresh; gone ones dropped.
    servers = [13, 14];
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(socket.messages, contains('subscribe:game:14'));
    expect(socket.messages, contains('unsubscribe:12'));

    // An explicit Join Server watch takes over and unsubscribes candidates.
    membership.watch(gameId: 'game', serverId: 13, username: 'PlayerOne');
    expect(membership.autoDetecting, isFalse);
    expect(socket.messages, contains('unsubscribe:14'));

    await membership.dispose();
    expect(socket.messages, contains('unsubscribe:13'));
    await socket.controller.close();
    await socket.dispose();
  });

  test('auto-detect requires a server list fetcher and username', () async {
    final socket = FakePlayerSocket();
    final membership = GameServerMembershipService(
      socket: socket,
      onChanged: (_) {},
    );
    membership.watchGame(gameId: 'game', username: 'PlayerOne');
    expect(membership.autoDetecting, isFalse);
    expect(socket.messages, isEmpty);
    await membership.dispose();
    await socket.controller.close();
    await socket.dispose();
  });
}
