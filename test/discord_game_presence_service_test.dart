import 'dart:async';

import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/core/utils/game_launch_link.dart';
import 'package:lannexus/data/services/discord_game_presence_service.dart';

class FakeDiscordClient extends DiscordRPC {
  FakeDiscordClient({this.failConnection = false, this.connectionGate});

  final bool failConnection;
  final Completer<void>? connectionGate;
  bool connected = false;
  bool disposed = false;
  int clears = 0;
  String? initializedApplicationId;
  final List<DiscordPresence> presences = [];
  final joins = StreamController<DiscordJoinGameEvent>.broadcast();
  final joinRequests = StreamController<DiscordJoinRequestEvent>.broadcast();
  final joinRequestReplies = <String, JoinRequestReply>{};

  @override
  Stream<DiscordJoinGameEvent> get onJoinGame => joins.stream;

  @override
  Stream<DiscordJoinRequestEvent> get onJoinRequest => joinRequests.stream;

  @override
  Future<void> respondToJoinRequest(
    String userId,
    JoinRequestReply reply,
  ) async {
    joinRequestReplies[userId] = reply;
  }

  @override
  bool get isConnected => connected;

  @override
  Future<void> initialize(String applicationId) async {
    initializedApplicationId = applicationId;
    await connectionGate?.future;
    if (failConnection) throw StateError('Discord unavailable');
    connected = true;
  }

  @override
  Future<void> setPresence(DiscordPresence presence) async {
    presences.add(presence);
  }

  @override
  Future<void> clearPresence() async {
    clears++;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    connected = false;
    await joins.close();
    await joinRequests.close();
  }
}

void main() {
  testWidgets('receives Discord joins while no game is running', (
    tester,
  ) async {
    final client = FakeDiscordClient();
    final received = <GameLaunchLink>[];
    final service = DiscordGamePresenceService(
      available: true,
      createClient: () => client,
      onJoinGame: received.add,
    )..start();
    await tester.pump();
    expect(client.connected, isTrue);
    expect(client.presences, isEmpty);

    const link = GameLaunchLink(
      'portal',
      '12345678-1234-1234-1234-123456789abc',
      gameServerId: '42',
    );
    client.joins.add(
      DiscordJoinGameEvent(joinSecret: link.toDiscordJoinSecret()!),
    );
    await tester.pump();

    expect(received.single.toJoinUri(), link.toJoinUri());
    await service.dispose();
  });

  testWidgets('ignores malformed Discord join secrets', (tester) async {
    final client = FakeDiscordClient();
    final received = <GameLaunchLink>[];
    final service = DiscordGamePresenceService(
      available: true,
      createClient: () => client,
      onJoinGame: received.add,
    )..start();
    await tester.pump();
    client.joins.add(const DiscordJoinGameEvent(joinSecret: 'invalid'));
    await tester.pump();

    expect(received, isEmpty);
    await service.dispose();
  });

  testWidgets('uses the LAN Nexus Discord application ID by default', (
    tester,
  ) async {
    final client = FakeDiscordClient();
    final service = DiscordGamePresenceService(
      available: true,
      createClient: () => client,
    );
    service.updateGame('Portal');
    await tester.pump();
    expect(client.initializedApplicationId, '1569704982041596055');
    await service.dispose();
  });

  testWidgets('does not connect without an application ID', (tester) async {
    var creations = 0;
    final service = DiscordGamePresenceService(
      applicationId: '',
      available: true,
      createClient: () {
        creations++;
        return FakeDiscordClient();
      },
    );
    service.updateGame('Portal');
    await tester.pump();
    expect(creations, 0);
    await service.dispose();
  });

  testWidgets('publishes the latest game and clears when it ends', (
    tester,
  ) async {
    final client = FakeDiscordClient();
    final service = DiscordGamePresenceService(
      applicationId: '123',
      available: true,
      createClient: () => client,
    );
    final start = DateTime.utc(2026, 1, 1);
    service.updateGame(
      'Portal',
      serverName: 'LAN Party',
      gameIconUrl: 'https://example.com/portal.png',
      startTime: start,
    );
    await tester.pump();
    expect(client.presences.single.details, 'Portal');
    expect(client.presences.single.state, 'LAN Party');
    expect(
      client.presences.single.largeAsset?.effectiveKey,
      'https://example.com/portal.png',
    );
    expect(client.presences.single.largeAsset?.text, 'Portal');
    expect(
      client.presences.single.timestamps?.start,
      start.millisecondsSinceEpoch ~/ 1000,
    );
    service.updateGame('Half-Life', startTime: start);
    await tester.pump();
    expect(client.presences.last.details, 'Half-Life');
    service.updateGame(null);
    await tester.pump();
    expect(client.clears, 1);
    await service.dispose();
    expect(client.disposed, isTrue);
  });

  testWidgets(
    'retries failed connections and restores presence after disconnect',
    (tester) async {
      final clients = [
        FakeDiscordClient(failConnection: true),
        FakeDiscordClient(),
        FakeDiscordClient(),
      ];
      var attempts = 0;
      final service = DiscordGamePresenceService(
        applicationId: '123',
        available: true,
        retryInterval: const Duration(seconds: 1),
        createClient: () => clients[attempts++],
      );
      service.updateGame('Portal');
      await tester.pump();
      expect(clients.first.disposed, isTrue);
      await tester.pump(const Duration(seconds: 1));
      expect(clients[1].presences.single.details, 'Portal');
      clients[1].connected = false;
      await tester.pump(const Duration(seconds: 1));
      expect(clients[1].disposed, isTrue);
      expect(clients[2].presences.single.details, 'Portal');
      await service.dispose();
    },
  );

  testWidgets('updates the server and falls back when artwork is not a URL', (
    tester,
  ) async {
    final client = FakeDiscordClient();
    final service = DiscordGamePresenceService(
      applicationId: '123',
      available: true,
      createClient: () => client,
    );
    service.updateGame(
      'Portal',
      serverName: 'First',
      gameIconUrl: '/local/icon.png',
    );
    await tester.pump();
    expect(client.presences.single.details, 'Portal');
    expect(client.presences.single.state, 'First');
    expect(client.presences.single.largeAsset?.effectiveKey, 'lan_nexus');

    service.updateGame(
      'Portal',
      serverName: 'Second',
      gameIconUrl: 'https://example.com/icon.png',
    );
    await tester.pump();
    expect(client.presences.last.details, 'Portal');
    expect(client.presences.last.state, 'Second');
    expect(
      client.presences.last.largeAsset?.effectiveKey,
      'https://example.com/icon.png',
    );

    service.updateGame('Portal');
    await tester.pump();
    expect(client.presences.last.details, 'Portal');
    expect(client.presences.last.state, isNull);
    await service.dispose();
  });

  testWidgets('accepts Discord join requests while a joinable game runs', (
    tester,
  ) async {
    final client = FakeDiscordClient();
    final service = DiscordGamePresenceService(
      applicationId: '123',
      available: true,
      createClient: () => client,
    );
    const link = GameLaunchLink(
      'portal',
      '12345678-1234-1234-1234-123456789abc',
      gameServerId: '42',
    );
    service.updateGame(
      'Portal',
      joinSecret: link.toDiscordJoinSecret(),
      playerCount: 2,
      maxPlayers: 8,
    );
    await tester.pump();
    expect(client.presences.single.secrets?.join, link.toDiscordJoinSecret());

    client.joinRequests.add(
      const DiscordJoinRequestEvent(
        user: DiscordUser(userId: '999', username: 'friend'),
      ),
    );
    await tester.pump();

    expect(client.joinRequestReplies, {'999': JoinRequestReply.yes});
    await service.dispose();
  });

  testWidgets('ignores Discord join requests without a joinable game', (
    tester,
  ) async {
    final client = FakeDiscordClient();
    final service = DiscordGamePresenceService(
      applicationId: '123',
      available: true,
      createClient: () => client,
    )..start();
    await tester.pump();

    client.joinRequests.add(
      const DiscordJoinRequestEvent(
        user: DiscordUser(userId: '999', username: 'friend'),
      ),
    );
    await tester.pump();

    expect(client.joinRequestReplies, isEmpty);
    await service.dispose();
  });

  testWidgets('does not publish a game that ended during connection', (
    tester,
  ) async {
    final gate = Completer<void>();
    final client = FakeDiscordClient(connectionGate: gate);
    final service = DiscordGamePresenceService(
      applicationId: '123',
      available: true,
      createClient: () => client,
    );
    service.updateGame('Portal');
    await tester.pump();
    service.updateGame(null);
    gate.complete();
    await tester.pump();
    expect(client.presences, isEmpty);
    expect(client.clears, 1);
    await service.dispose();
  });
}
