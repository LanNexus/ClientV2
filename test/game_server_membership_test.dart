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
}
