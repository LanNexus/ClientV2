import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lannexus/data/datasources/api_game_datasource.dart';
import 'package:lannexus/data/datasources/game_datasource.dart';
import 'package:lannexus/data/repositories/game_repository_impl.dart';
import 'package:lannexus/data/services/app_settings_service.dart';
import 'package:lannexus/data/services/auth_service.dart';
import 'package:lannexus/data/services/credential_vault.dart';
import 'package:lannexus/data/services/game_storage_service.dart';
import 'package:lannexus/data/services/game_websocket_service.dart';
import 'package:lannexus/data/services/game_run_tracking_service.dart';
import 'package:lannexus/data/services/game_process_identity.dart';
import 'package:lannexus/data/services/game_session_tracking_service.dart';
import 'package:lannexus/data/services/game_launcher_service.dart';
import 'package:lannexus/data/services/js_script_executor_service.dart';
import 'package:lannexus/data/services/image_cache_service.dart';
import 'package:lannexus/domain/entities/game.dart';
import 'package:lannexus/presentation/bloc/game/game_bloc.dart';
import 'package:lannexus/presentation/bloc/game/game_event.dart';
import 'package:lannexus/presentation/bloc/game/game_state.dart';

class _Scripts implements JsScriptExecutorService {
  @override
  void registerCallback(String name, DartCallback callback) {}
  @override
  void unregisterCallback(String name) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Vault implements CredentialVault {
  final _values = <String, String>{};
  @override
  Future<String?> read(String scope) async => _values[scope];
  @override
  Future<void> write(String scope, String value) async =>
      _values[scope] = value;
  @override
  Future<void> delete(String scope) async => _values.remove(scope);
}

class _SlowImages extends ImageCacheService {
  final pending = Completer<Map<String, String>>();
  @override
  Future<Map<String, String>> cacheImages(List<String> imageUrls) =>
      pending.future;
}

class _LanServer {
  final HttpServer http;
  final sockets = <WebSocket>[];
  final upgrades = <String?>[];
  String serverId = 'c92b6d84-4b6a-4e31-b6c1-8c19bedebf12';
  List<Map<String, dynamic>> games = [];
  int? rejectCode;
  bool sendReady = true;
  bool acknowledgeTracking = true;
  final trackingMessages = <Map<String, dynamic>>[];
  String? redirect;
  int gameRequests = 0;
  Completer<void>? holdGames;
  final _handlers = <Future<void>>[];
  String get origin => 'http://127.0.0.1:${http.port}';

  _LanServer(this.http) {
    http.listen((request) => _handlers.add(_handle(request)));
  }

  static Future<_LanServer> start() async =>
      _LanServer(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  Future<void> _handle(HttpRequest request) async {
    if (request.uri.path == '/ws') {
      upgrades.add(request.headers.value(HttpHeaders.authorizationHeader));
      expect(request.uri.query, isEmpty);
      if (redirect != null) {
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(HttpHeaders.locationHeader, redirect!);
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((raw) {
        final message = jsonDecode(raw as String) as Map<String, dynamic>;
        trackingMessages.add(message);
        if (acknowledgeTracking && (message['type'] as String).startsWith('tracking:')) {
          final payload = message['payload'] as Map<String, dynamic>;
          socket.add(
            jsonEncode({
              'type': 'tracking:ack',
              'payload': {
                ...payload,
                'operation': message['type'],
                'sessionId': 1,
                'status': message['type'] == 'tracking:stop'
                    ? 'ended'
                    : 'active',
              },
            }),
          );
        }
      }, onError: (Object error) {});
      if (rejectCode != null) {
        await socket.close(rejectCode);
      } else if (sendReady) {
        socket.add(jsonEncode({'type': 'connection:ready', 'payload': {}}));
      }
      return;
    }
    Object body;
    switch (request.uri.path) {
      case '/api/v1/auth/config':
        body = {
          'serverId': serverId,
          'serverName': 'Test LAN',
          'mode': 'basic',
          'protocolVersion': 1,
        };
      case '/api/v1/auth/desktop/basic':
        await request.drain<void>();
        body = {'token': 'desktop-session', 'user': _user};
      case '/api/v1/auth/me':
        body = _user;
      case '/api/v1/games':
        ++gameRequests;
        final snapshot = List<Map<String, dynamic>>.from(games);
        await holdGames?.future;
        body = {
          'items': snapshot,
          'meta': {
            'page': 1,
            'perPage': 100,
            'total': snapshot.length,
            'totalPages': 1,
          },
        };
      default:
        request.response.statusCode = HttpStatus.notFound;
        body = {'message': 'Not found'};
    }
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
    await request.response.close();
  }

  static const _user = {
    'id': 42,
    'displayName': 'Player',
    'email': null,
    'role': 'user',
    'themeMode': 'dark',
  };

  void event(String type, Map<String, dynamic> payload) {
    for (final socket in sockets.where(
      (socket) => socket.readyState == WebSocket.open,
    )) {
      socket.add(jsonEncode({'type': type, 'payload': payload}));
    }
  }

  Future<void> dispose() async {
    holdGames?.complete();
    holdGames = null;
    for (final socket in sockets) {
      await socket.close();
    }
    await http.close(force: true);
    await Future.wait(_handlers);
  }
}

Future<void> _until(bool Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for live game updates');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final httpOverrides = HttpOverrides.current;
  late _LanServer server;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'user_name': 'Player'});
    server = await _LanServer.start();
  });
  tearDown(() async {
    await server.dispose();
    HttpOverrides.global = httpOverrides;
  });

  GameWebSocketService service({Future<String?> Function()? token}) =>
      GameWebSocketService(
        baseUrl: server.origin,
        sessionToken: token ?? () async => 'desktop-session',
        reconnectDelay: const Duration(milliseconds: 20),
      );

  test('player subscriptions follow readiness, reconnect and unsubscribe', () async {
    final socket = service();
    addTearDown(socket.dispose);
    final snapshots = <Map<String, dynamic>?>[];
    final subscription = socket.playerSnapshots.listen(snapshots.add);
    addTearDown(subscription.cancel);
    socket.subscribeServerPlayers('game-id', 12);
    await socket.connect();
    await _until(() => server.trackingMessages.isNotEmpty);
    expect(server.trackingMessages.first, {
      'type': 'server:players:subscribe',
      'payload': {'gameId': 'game-id', 'serverId': 12},
    });
    server.event('server:players:snapshot', {
      'gameId': 'game-id', 'serverId': 12,
      'players': [{'name': 'Player', 'score': null}],
    });
    await _until(() => snapshots.isNotEmpty);
    expect(snapshots.last?['serverId'], 12);
    await server.sockets.last.close();
    await _until(() => snapshots.contains(null));
    await _until(() => server.trackingMessages.where((message) => message['type'] == 'server:players:subscribe').length == 2);
    socket.unsubscribeServerPlayers(12);
    await _until(() => server.trackingMessages.last['type'] == 'server:players:unsubscribe');
  });

  test('process run identity survives reload but distinguishes PID reuse, machines, players and games', () {
    String identity({
      String installationId = 'c2d0cfc1-d374-4f34-9513-d2e5ad6a8878',
      int pid = 123,
      String start = '638983000000000000',
      String gameId = 'published',
      String server = 'http://localhost:3000',
      int owner = 42,
    }) => GameProcessIdentity.deriveRunId(
      installationId: installationId,
      pid: pid,
      processStart: start,
      gameId: gameId,
      serverOrigin: server,
      ownerId: owner,
    );
    final first = identity();
    expect(
      first,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(identity(), first);
    for (final other in [
      identity(start: '638983000000000001'),
      identity(pid: 124),
      identity(installationId: 'c2d0cfc1-d374-4f34-9513-d2e5ad6a8879'),
      identity(gameId: 'other'),
      identity(server: 'http://other:3000'),
      identity(owner: 43),
    ]) {
      expect(other, isNot(first));
    }
  });

  test('installation identity is saved and process metadata is stable across observations', () async {
    final start = await readGameProcessStart(pid);
    expect(start, isNotNull);
    expect(await readGameProcessStart(pid), start);
    final first = await GameProcessIdentity.runId(
      pid: pid,
      processStart: start!,
      gameId: 'published',
      serverOrigin: server.origin,
      ownerId: 42,
    );
    final prefs = await SharedPreferences.getInstance();
    final installationId = prefs.getString('game_tracking_installation_id');
    expect(installationId, isNotNull);
    expect(
      GameProcessIdentity.deriveRunId(
        installationId: installationId!,
        pid: pid,
        processStart: start,
        gameId: 'published',
        serverOrigin: server.origin,
        ownerId: 42,
      ),
      first,
    );
  });

  test('disposing and recreating a desktop reporter resumes the run without sending a stop', () async {
    final socket = service();
    addTearDown(socket.dispose);
    await socket.connect();
    await _until(() => socket.isConnected);
    final runId = GameProcessIdentity.deriveRunId(
      installationId: 'c2d0cfc1-d374-4f34-9513-d2e5ad6a8878',
      pid: 123,
      processStart: '638983000000000000',
      gameId: 'published',
      serverOrigin: server.origin,
      ownerId: 42,
    );
    final first = GameRunTrackingService(
      socket: socket,
      trackingEnabled: () async => true,
      ownerId: () => 42,
    );
    first.startRun(runId: runId, gameId: 'published');
    await _until(() => server.trackingMessages.isNotEmpty);
    await first.dispose();
    final second = GameRunTrackingService(
      socket: socket,
      trackingEnabled: () async => true,
      ownerId: () => 42,
    );
    addTearDown(second.dispose);
    second.startRun(runId: runId, gameId: 'published');
    await _until(
      () =>
          server.trackingMessages
              .where((message) => message['type'] == 'tracking:start')
              .length ==
          2,
    );
    expect(
      server.trackingMessages.any(
        (message) => message['type'] == 'tracking:stop',
      ),
      isFalse,
    );
    for (final message in server.trackingMessages) {
      expect(message['payload']['runId'], runId);
    }
    second.stopRun(runId);
    await _until(() => server.trackingMessages.last['type'] == 'tracking:stop');
  });

  test('tracking sends heartbeats on the existing authenticated socket and resyncs the same run after reconnect', () async {
    final socket = service();
    final reporter = GameRunTrackingService(
      socket: socket,
      trackingEnabled: () async => true,
      ownerId: () => 42,
      heartbeatInterval: const Duration(milliseconds: 40),
    );
    addTearDown(() async {
      await reporter.dispose();
      await socket.dispose();
    });
    await socket.connect();
    await _until(() => socket.isConnected);
    final runId = createGameRunId();
    reporter.startRun(runId: runId, gameId: 'published');
    await _until(
      () => server.trackingMessages.any(
        (message) => message['type'] == 'tracking:heartbeat',
      ),
    );
    expect(server.trackingMessages.first['type'], 'tracking:start');
    final before = server.trackingMessages.length;
    await server.sockets.single.close();
    await _until(
      () =>
          server.sockets.length == 2 &&
          socket.isConnected &&
          server.trackingMessages.length > before,
    );
    for (final message in server.trackingMessages) {
      expect(message['payload'], {'runId': runId, 'gameId': 'published'});
    }
    expect(server.upgrades.length, 2);
    reporter.stopRun(runId);
    await _until(() => server.trackingMessages.last['type'] == 'tracking:stop');
  });

  test('a stop while disconnected is retried until its terminal acknowledgement arrives', () async {
    server.acknowledgeTracking = false;
    final socket = service();
    final reporter = GameRunTrackingService(
      socket: socket,
      trackingEnabled: () async => true,
      ownerId: () => 42,
    );
    addTearDown(() async {
      await reporter.dispose();
      await socket.dispose();
    });
    await socket.connect();
    await _until(() => socket.isConnected);
    final runId = createGameRunId();
    reporter.startRun(runId: runId, gameId: 'published');
    await _until(() => server.trackingMessages.isNotEmpty);
    await socket.disconnect();
    reporter.stopRun(runId);
    await reporter.sync();
    expect(server.trackingMessages.length, 1);
    await socket.connect();
    await _until(() => server.trackingMessages.length == 2);
    expect(server.trackingMessages.last['type'], 'tracking:stop');
    // An old start acknowledgement cannot remove a pending stop.
    server.event('tracking:ack', {
      'runId': runId,
      'gameId': 'published',
      'status': 'active',
    });
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await reporter.sync();
    await _until(() => server.trackingMessages.length == 3);
    expect(server.trackingMessages.last['type'], 'tracking:stop');
    server.event('tracking:ack', {
      'runId': runId,
      'gameId': 'published',
      'status': 'ended',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await reporter.sync();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.trackingMessages.length, 3);
  });

  test(
    'tracking respects opt-out and never replays another player runs',
    () async {
      final socket = service();
      var enabled = false;
      int? owner = 42;
      final reporter = GameRunTrackingService(
        socket: socket,
        trackingEnabled: () async => enabled,
        ownerId: () => owner,
      );
      addTearDown(() async {
        await reporter.dispose();
        await socket.dispose();
      });
      await socket.connect();
      await _until(() => socket.isConnected);
      final runId = createGameRunId();
      reporter.startRun(runId: runId, gameId: 'published');
      await reporter.sync();
      expect(server.trackingMessages, isEmpty);
      enabled = true;
      await reporter.sync();
      await _until(() => server.trackingMessages.isNotEmpty);
      final count = server.trackingMessages.length;
      enabled = false;
      await reporter.sync();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.trackingMessages.length, count);
      owner = 99;
      enabled = true;
      await reporter.sync();
      reporter.stopRun(runId);
      await reporter.sync();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(server.trackingMessages.length, count);
    },
  );

  test('a terminal tracking error stops retries but leaves live game updates connected', () async {
    final socket = service();
    final reporter = GameRunTrackingService(
      socket: socket,
      trackingEnabled: () async => true,
      ownerId: () => 42,
    );
    addTearDown(() async {
      await reporter.dispose();
      await socket.dispose();
    });
    await socket.connect();
    await _until(() => socket.isConnected);
    final runId = createGameRunId();
    reporter.startRun(runId: runId, gameId: 'unknown');
    await _until(() => server.trackingMessages.isNotEmpty);
    server.event('tracking:error', {
      'runId': runId,
      'code': 'NOT_FOUND',
      'message': 'Game not found',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final count = server.trackingMessages.length;
    await reporter.sync();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.trackingMessages.length, count);
    expect(socket.isConnected, true);
  });

  test('native /ws delivers created, updated and deleted payloads after auth ready', () async {
    final socket = service();
    addTearDown(socket.dispose);
    final updates = <Map<String, dynamic>>[];
    final deletions = <String>[];
    var gameSyncs = 0;
    var scheduleSyncs = 0;
    final updateSubscription = socket.gameUpdates.listen(updates.add);
    final deletionSubscription = socket.gameDeletions.listen(deletions.add);
    final gameSyncSubscription = socket.syncRequests.listen((_) => ++gameSyncs);
    final scheduleSyncSubscription = socket.scheduleSyncRequests.listen(
      (_) => ++scheduleSyncs,
    );
    addTearDown(() async {
      await updateSubscription.cancel();
      await deletionSubscription.cancel();
      await gameSyncSubscription.cancel();
      await scheduleSyncSubscription.cancel();
    });
    final ready = socket.syncRequests.first;
    await socket.connect();
    await ready;
    expect(socket.isConnected, true);
    expect(server.upgrades, ['Bearer desktop-session']);
    server.event('game:created', {
      'id': 'one',
      'name': 'New game',
      'needsKey': true,
    });
    server.event('game:updated', {
      'id': 'one',
      'name': 'Renamed',
      'description': null,
    });
    server.event('game:deleted', {'id': 'one'});
    server.event('event:created', {'id': 'event-one'});
    server.event('event:updated', {'id': 'event-one'});
    server.event('event:deleted', {'id': 'event-one'});
    server.event('activity:created', {'id': 'activity-one'});
    server.event('activity:updated', {'id': 'activity-one'});
    server.event('activity:deleted', {'id': 'activity-one'});
    await _until(() => updates.length == 2 && deletions.length == 1);
    await _until(() => scheduleSyncs == 7);
    expect(updates.last['name'], 'Renamed');
    expect(updates.last.containsKey('description'), true);
    expect(deletions, ['one']);
    expect(gameSyncs, 1);
  });

  test(
    'reconnect takes a new scoped token and requests a snapshot again',
    () async {
      var token = 'first';
      final socket = service(token: () async => token);
      addTearDown(socket.dispose);
      var snapshots = 0;
      final sub = socket.syncRequests.listen((_) => ++snapshots);
      addTearDown(sub.cancel);
      await socket.connect();
      await _until(() => snapshots == 1);
      token = 'second';
      await server.sockets.single.close();
      await _until(() => snapshots == 2);
      expect(server.upgrades, ['Bearer first', 'Bearer second']);
      await socket.disconnect();
      final count = server.upgrades.length;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.upgrades.length, count);
      expect(socket.isConnected, false);
    },
  );

  test(
    'revoked sign-in stops automatic reconnect instead of opening the browser',
    () async {
      server.rejectCode = 4001;
      final socket = service();
      addTearDown(socket.dispose);
      await socket.connect();
      await _until(
        () => socket.lastDisconnectReason?.contains('revoked') == true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(server.upgrades.length, 1);
      expect(socket.isConnected, false);
    },
  );

  test(
    'disposal during credential lookup never opens a stale server socket',
    () async {
      final token = Completer<String?>();
      final socket = service(token: () => token.future);
      final connection = socket.connect();
      await socket.dispose();
      token.complete('stale-token');
      await connection;
      expect(server.upgrades, isEmpty);
    },
  );

  test('missing credentials require explicit reconnect; malformed events request resync', () async {
    String? token;
    final socket = service(token: () async => token);
    addTearDown(socket.dispose);
    await socket.connect();
    expect(server.upgrades, isEmpty);
    token = 'available';
    var snapshots = 0;
    final sub = socket.syncRequests.listen((_) => ++snapshots);
    addTearDown(sub.cancel);
    await socket.connect();
    await _until(() => snapshots == 1);
    server.sockets.single.add('invalid JSON');
    server.event('game:deleted', {'id': 5});
    await _until(() => snapshots == 3);
    expect(socket.isConnected, true);
  });

  test(
    'WebSocket redirects never forward the session to another origin',
    () async {
      final other = await _LanServer.start();
      addTearDown(other.dispose);
      server.redirect = '${other.origin}/ws';
      final socket = service();
      addTearDown(socket.dispose);
      await socket.connect();
      await socket.disconnect();
      expect(server.upgrades.length, 1);
      expect(other.upgrades, isEmpty);
    },
  );

  Future<
    ({AuthService auth, ApiGameDataSource api, GameRepositoryImpl repository})
  >
  repository(_LanServer lan, {ImageCacheService? images}) async {
    final auth = AuthService.testing(
      dio: Dio(),
      vault: _Vault(),
      openBrowser: (_) async => false,
    );
    await auth.connect(lan.origin, confirm: (_, origin, name) async => true);
    final api = ApiGameDataSource(baseUrl: lan.origin, authService: auth);
    final repository = GameRepositoryImpl(
      GameDataSource(),
      GameStorageService(),
      images ?? ImageCacheService(),
      apiDataSource: api,
    );
    return (auth: auth, api: api, repository: repository);
  }

  test('Steam app IDs determine platform and launch ID for snapshots and live updates', () async {
    server.games = [
      {
        'id': 'steam',
        'name': 'Steam FPS',
        'type': 'FPS',
        'steamAppId': ' 440 ',
        'gameId': 'old-id',
      },
      {
        'id': 'numeric',
        'name': 'Numeric Steam ID',
        'type': 'Other',
        'steamAppId': 570,
      },
      {
        'id': 'local',
        'name': 'Local game',
        'type': 'custom',
        'gameId': 'local-id',
      },
      {
        'id': 'empty',
        'name': 'Empty Steam ID',
        'type': 'archive',
        'steamAppId': '  ',
        'game_id': 'legacy-id',
      },
      {
        'id': 'null',
        'name': 'Null Steam ID',
        'type': 'custom',
        'steamAppId': null,
      },
      {'id': 'missing-steam', 'name': 'Missing Steam ID', 'type': 'steam'},
      {
        'id': 'epic',
        'name': 'Epic game',
        'type': 'other',
        'epicAppId': 'epic-slug',
      },
      {
        'id': 'future-store',
        'name': 'Future store game',
        'platform': 'itchio',
        'platformId': 'future-id',
      },
    ];
    final source = await repository(server);
    addTearDown(source.repository.dispose);
    final games = await source.api.fetchGames();
    expect(games[0].type, 'steam');
    expect(games[0].gameID, '440');
    expect(games[1].type, 'steam');
    expect(games[1].gameID, '570');
    expect(games[2].type, 'custom');
    expect(games[2].gameID, 'local-id');
    expect(games[3].type, 'archive');
    expect(games[3].gameID, 'legacy-id');
    expect(games[4].type, 'custom');
    expect(games[4].gameID, isNull);
    expect(games[5].platformType, 'custom');
    expect(games[5].isDownloadable, isTrue);
    expect(games[6].type, 'epic');
    expect(games[6].gameID, 'epic-slug');
    expect(games[7].type, 'itchio');
    expect(games[7].gameID, 'future-id');
    expect(games[7].isDownloadable, isTrue);
    expect(
      Game(
        id: 'unknown',
        name: 'Unknown type',
        type: 'other',
        gameID: '123',
      ).isDownloadable,
      isTrue,
    );
  });

  test('catalogue CRUD preserves install/history, clears nullable fields and persists deletions', () async {
    final storage = GameStorageService();
    await storage.saveGameInstallPath('one', r'C:\Games\One');
    final played = DateTime(2026, 1, 1);
    await storage.saveGameLastPlayed('one', played);
    await AppSettingsService().setShowInstalledOnly(false);
    server.games = [
      {
        'id': 'one',
        'name': 'Original',
        'type': 'archive',
        'play': 'old-script',
      },
    ];
    final source = await repository(server);
    final bloc = GameBloc(source.repository)..add(const LoadGames());
    addTearDown(bloc.close);
    await _until(
      () => bloc.state is GameLoaded && source.api.webSocketService.isConnected,
    );
    server.games = [
      {'id': 'one', 'name': 'Renamed', 'type': 'archive', 'play': null},
      {'id': 'two', 'name': 'New game', 'type': 'steam'},
    ];
    server.event('game:created', server.games.last);
    server.event('game:updated', server.games.first);
    await _until(
      () =>
          bloc.state is GameLoaded &&
          (bloc.state as GameLoaded).games.length == 2,
    );
    final updated = (bloc.state as GameLoaded).games.singleWhere(
      (game) => game.id == 'one',
    );
    expect(updated.name, 'Renamed');
    expect(updated.playScript, isNull);
    expect(updated.installPath, r'C:\Games\One');
    expect(updated.lastPlayed, played);
    await AppSettingsService().setShowInstalledOnly(true);
    server.event('game:updated', server.games.last);
    await _until(
      () =>
          bloc.state is GameLoaded &&
          (bloc.state as GameLoaded).hiddenGamesCount == 1,
    );
    expect((bloc.state as GameLoaded).games.single.id, 'one');
    server.games = [server.games.last];
    server.event('game:deleted', {'id': 'one'});
    await _until(
      () =>
          bloc.state is GameLoaded && (bloc.state as GameLoaded).games.isEmpty,
    );
    expect((bloc.state as GameLoaded).hiddenGamesCount, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(
      (jsonDecode(prefs.getString('cached_games')!) as List).single['id'],
      'two',
    );
    // Transport loss can miss a deletion; readiness must fetch a new snapshot.
    server.games = [];
    await server.sockets.single.close();
    await _until(
      () =>
          bloc.state is GameLoaded &&
          (bloc.state as GameLoaded).hiddenGamesCount == 0,
    );
    expect(jsonDecode(prefs.getString('cached_games')!), isEmpty);
    await source.auth.disconnect();
    await _until(() => !source.api.webSocketService.isConnected);
  });

  test('returning to discovery clears games and detaches the server without disposing the reusable tracker', () async {
    await AppSettingsService().setShowInstalledOnly(false);
    server.games = [
      {'id': 'old', 'name': 'Old LAN', 'type': 'custom'},
    ];
    final first = await repository(server);
    final tracker = GameSessionTrackingService(
      baseUrl: first.api.baseUrl,
      webSocketService: first.api.webSocketService,
    );
    final launcher = GameLauncherService(
      _Scripts(),
      sessionTracker: tracker,
      repository: first.repository,
    );
    final bloc = GameBloc(first.repository, launcherService: launcher)
      ..add(const LoadGames());
    addTearDown(() async {
      await bloc.close();
      await tracker.dispose();
      launcher.dispose();
    });
    await _until(
      () => bloc.state is GameLoaded && first.api.webSocketService.isConnected,
    );
    bloc.updateRepository(
      GameRepositoryImpl(
        GameDataSource(),
        GameStorageService(),
        ImageCacheService(),
      ),
    );
    bloc.add(const ClearGames());
    await first.auth.disconnect();
    await _until(
      () =>
          bloc.state is GameInitial && !first.api.webSocketService.isConnected,
    );
    expect(tracker.baseUrl, 'http://offline');
    expect(() => tracker.startMonitoring([]), returnsNormally);

    final next = await repository(server);
    bloc.updateRepository(next.repository);
    bloc.add(const LoadGames());
    await _until(
      () => bloc.state is GameLoaded && next.api.webSocketService.isConnected,
    );
    expect((bloc.state as GameLoaded).games.single.id, 'old');
    expect(tracker.baseUrl, next.api.baseUrl);
  });

  test('server switching discards an in-flight old catalogue and closes the old socket', () async {
    await AppSettingsService().setShowInstalledOnly(false);
    server.games = [
      {'id': 'old', 'name': 'Old LAN', 'type': 'steam'},
    ];
    server.holdGames = Completer<void>();
    final first = await repository(server);
    final bloc = GameBloc(first.repository)..add(const LoadGames());
    addTearDown(bloc.close);
    await _until(
      () => server.gameRequests > 0 && first.api.webSocketService.isConnected,
    );
    final other = await _LanServer.start();
    addTearDown(other.dispose);
    other.games = [
      {'id': 'new', 'name': 'New LAN', 'type': 'steam'},
    ];
    final second = await repository(other);
    bloc.updateRepository(second.repository);
    bloc.add(const LoadGames());
    server.holdGames!.complete();
    server.holdGames = null;
    await _until(
      () =>
          bloc.state is GameLoaded &&
          (bloc.state as GameLoaded).games.single.id == 'new',
    );
    expect(first.api.webSocketService.isConnected, false);
    server.event('game:created', {'id': 'stale', 'name': 'Stale game'});
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect((bloc.state as GameLoaded).games.single.id, 'new');
    expect(other.upgrades, ['Bearer desktop-session']);
  });

  test('an event during initial fetch invalidates that snapshot and fetches again in order', () async {
    await AppSettingsService().setShowInstalledOnly(false);
    server.games = [
      {'id': 'one', 'name': 'Outdated', 'type': 'steam'},
    ];
    server.holdGames = Completer<void>();
    final source = await repository(server);
    final bloc = GameBloc(source.repository)..add(const LoadGames());
    addTearDown(bloc.close);
    final names = <String>[];
    final sub = bloc.stream.listen((state) {
      if (state is GameLoaded) {
        names.addAll(state.games.map((game) => game.name));
      }
    });
    addTearDown(sub.cancel);
    await _until(
      () => server.gameRequests == 1 && source.api.webSocketService.isConnected,
    );
    server.games = [
      {'id': 'one', 'name': 'Current', 'type': 'steam'},
    ];
    server.event('game:updated', server.games.single);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(server.gameRequests, 1);
    server.holdGames!.complete();
    server.holdGames = null;
    await _until(
      () =>
          bloc.state is GameLoaded &&
          (bloc.state as GameLoaded).games.single.name == 'Current',
    );
    expect(names, isNot(contains('Outdated')));
    expect(server.gameRequests, 2);
  });

  test(
    'late image caching cannot restore a game deleted by a live refresh',
    () async {
      await AppSettingsService().setShowInstalledOnly(false);
      final images = _SlowImages();
      server.games = [
        {'id': 'one', 'name': 'Removed', 'type': 'steam'},
      ];
      final source = await repository(server, images: images);
      final bloc = GameBloc(source.repository)..add(const LoadGames());
      addTearDown(bloc.close);
      await _until(
        () =>
            bloc.state is GameLoaded && source.api.webSocketService.isConnected,
      );
      server.games = [];
      server.event('game:deleted', {'id': 'one'});
      await _until(
        () =>
            bloc.state is GameLoaded &&
            (bloc.state as GameLoaded).games.isEmpty,
      );
      images.pending.complete({});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('cached_games')!), isEmpty);
    },
  );

  test(
    'server identity is checked before a reconnect sends the saved session',
    () async {
      final source = await repository(server);
      addTearDown(source.api.dispose);
      final ready = source.api.gameSyncRequests.first;
      await source.api.startLiveUpdates();
      await ready;
      expect(server.upgrades.length, 1);
      server.serverId = 'b92b6d84-4b6a-4e31-b6c1-8c19bedebf12';
      await server.sockets.single.close();
      await _until(() => source.auth.currentUser == null);
      expect(await source.auth.getToken(baseUrl: server.origin), isNull);
      expect(server.upgrades.length, 1);
      expect(source.api.webSocketService.isConnected, false);
    },
  );

  test(
    'old server image downloads cannot overwrite the new server offline cache',
    () async {
      await AppSettingsService().setShowInstalledOnly(false);
      final images = _SlowImages();
      server.games = [
        {'id': 'old', 'name': 'Old LAN', 'type': 'steam'},
      ];
      final first = await repository(server, images: images);
      final bloc = GameBloc(first.repository)..add(const LoadGames());
      addTearDown(bloc.close);
      await _until(
        () =>
            bloc.state is GameLoaded && first.api.webSocketService.isConnected,
      );
      final other = await _LanServer.start();
      addTearDown(other.dispose);
      other.games = [
        {'id': 'new', 'name': 'New LAN', 'type': 'steam'},
      ];
      final second = await repository(other);
      bloc.updateRepository(second.repository);
      bloc.add(const LoadGames());
      await _until(
        () =>
            bloc.state is GameLoaded &&
            (bloc.state as GameLoaded).games.single.id == 'new',
      );
      images.pending.complete({});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final prefs = await SharedPreferences.getInstance();
      expect(
        (jsonDecode(prefs.getString('cached_games')!) as List).single['id'],
        'new',
      );
      expect(prefs.getString('cached_server_key'), other.origin);
    },
  );
}
