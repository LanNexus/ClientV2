import 'dart:async';

import 'package:lannexus/data/datasources/api_game_datasource.dart';
import 'package:lannexus/data/services/umu_launcher_service.dart';
import 'package:lannexus/data/services/game_launcher_service.dart';
import 'package:lannexus/data/services/game_storage_service.dart';
import 'package:lannexus/data/services/js_script_executor_service.dart';
import 'package:lannexus/data/services/image_cache_service.dart';
import 'package:lannexus/data/datasources/game_datasource.dart';
import 'package:lannexus/data/repositories/game_repository_impl.dart';
import 'package:lannexus/domain/entities/game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lannexus/data/services/reverb_websocket_service.dart';

class _RecordingScripts extends JsScriptExecutorService {
  Map<String, dynamic>? context;
  String? script;

  @override
  Future<void> executeScriptWithContext(
    String script,
    Map<String, dynamic> context,
  ) async {
    this.script = script;
    this.context = context;
  }
}

class _SelectedServerApi extends ApiGameDataSource {
  _SelectedServerApi() : super(baseUrl: 'https://example.test');
  String? script = 'verifiedJoin();';
  final requests = <String>[];
  final connectionRequested = Completer<void>();
  Completer<GameServerInfo>? pending;

  @override
  Future<String?> fetchGameJoinScript(String gameId) async {
    requests.add('script:$gameId');
    return script;
  }

  @override
  Future<GameServerInfo> fetchGameServerConnection(
    String gameId,
    String serverId, {
    bool verifiedSelection = false,
  }) async {
    requests.add('connection:$gameId:$serverId:$verifiedSelection');
    if (!connectionRequested.isCompleted) connectionRequested.complete();
    if (pending != null) return pending!.future;
    return GameServerInfo(
      id: serverId,
      gameId: gameId,
      ipAddress: '10.0.0.42',
      serverPort: 2302,
      status: 'running',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected server port is a JavaScript number', () {
    expect(
      buildScriptContextDeclarations({
        'gameServerIp': '10.0.0.42',
        'gameServerPort': 2302,
      }),
      'let gameServerIp = "10.0.0.42";\nlet gameServerPort = 2302',
    );
    expect(
      buildScriptContextDeclarations({'gameServerPort': ''}),
      'let gameServerPort = ""',
    );
  });

  test(
    'selected server join verifies and injects its fresh endpoint',
    () async {
      SharedPreferences.setMockInitialValues({});
      final api = _SelectedServerApi();
      final scripts = _RecordingScripts();
      final launcher = GameLauncherService(
        scripts,
        repository: GameRepositoryImpl(
          GameDataSource(),
          GameStorageService(),
          ImageCacheService(),
          apiDataSource: api,
        ),
      );
      addTearDown(() {
        launcher.dispose();
        api.dispose();
      });
      await launcher.joinSelectedServer(
        Game(id: 'game', name: 'Example', installPath: '/games/example'),
        '12',
        isCurrent: () => true,
      );
      expect(api.requests, ['script:game', 'connection:game:12:true']);
      expect(scripts.script, 'verifiedJoin();');
      expect(scripts.context?['gameServerIp'], '10.0.0.42');
      expect(scripts.context?['gameServerPort'], 2302);
    },
  );

  test('selected Steam join never falls back to Play', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _SelectedServerApi();
    final scripts = _RecordingScripts();
    final launcher = GameLauncherService(
      scripts,
      repository: GameRepositoryImpl(
        GameDataSource(),
        GameStorageService(),
        ImageCacheService(),
        apiDataSource: api,
      ),
    );
    addTearDown(() {
      launcher.dispose();
      api.dispose();
    });
    await launcher.joinSelectedServer(
      Game(id: 'game', name: 'Example', type: 'steam', gameID: '123'),
      '12',
      isCurrent: () => true,
    );
    expect(scripts.script, 'verifiedJoin();');
  });

  test('missing Join script prevents selected-server launch', () async {
    SharedPreferences.setMockInitialValues({});
    final api = _SelectedServerApi()..script = null;
    final scripts = _RecordingScripts();
    final launcher = GameLauncherService(
      scripts,
      repository: GameRepositoryImpl(
        GameDataSource(),
        GameStorageService(),
        ImageCacheService(),
        apiDataSource: api,
      ),
    );
    addTearDown(() {
      launcher.dispose();
      api.dispose();
    });
    await expectLater(
      launcher.joinSelectedServer(
        Game(id: 'game', name: 'Example'),
        '12',
        isCurrent: () => true,
      ),
      throwsA(isA<Exception>()),
    );
    expect(api.requests, ['script:game']);
    expect(scripts.script, isNull);
  });

  test(
    'selected server join rejects a changed connection before executing',
    () async {
      SharedPreferences.setMockInitialValues({});
      final api = _SelectedServerApi()..pending = Completer<GameServerInfo>();
      final scripts = _RecordingScripts();
      final launcher = GameLauncherService(
        scripts,
        repository: GameRepositoryImpl(
          GameDataSource(),
          GameStorageService(),
          ImageCacheService(),
          apiDataSource: api,
        ),
      );
      addTearDown(() {
        launcher.dispose();
        api.dispose();
      });
      var current = true;
      final result = launcher.joinSelectedServer(
        Game(id: 'game', name: 'Example', installPath: '/games/example'),
        '12',
        isCurrent: () => current,
      );
      await api.connectionRequested.future;
      current = false;
      api.pending!.complete(
        const GameServerInfo(
          id: '12',
          gameId: 'game',
          ipAddress: '10.0.0.42',
          serverPort: 2302,
          status: 'running',
        ),
      );
      await expectLater(result, throwsA(isA<Exception>()));
      expect(scripts.script, isNull);
    },
  );

  test('builds Steam rungameid URI with encoded launch options', () {
    expect(
      buildSteamLaunchUri(
        gameId: '620',
        launchOptions: '-novid +connect "server name"',
      ).toString(),
      'steam://rungameid/620//-novid%20+connect%20%22server%20name%22',
    );
  });

  test('builds Steam rungameid URI from play-script run arguments', () {
    expect(
      buildSteamLaunchUriFromArguments(
        gameId: '730',
        launchArguments: ['+connect', '10.10.10.146:27015'],
      ).toString(),
      'steam://rungameid/730//+connect%2010.10.10.146:27015',
    );
  });

  test(
    'launcher restores a missing install path without replacing the script',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = GameStorageService();
      await storage.saveGameInstallPath('halo', '/games/halo');
      final scripts = _RecordingScripts();
      final launcher = GameLauncherService(
        scripts,
        repository: GameRepositoryImpl(
          GameDataSource(),
          storage,
          ImageCacheService(),
        ),
      );
      addTearDown(launcher.dispose);

      await launcher.launchGame(
        Game(
          id: 'halo',
          name: 'Halo',
          installPath: '',
          playScript: 'current script',
        ),
      );
      expect(scripts.context?['installPath'], '/games/halo');
      expect(scripts.script, 'current script');

      await launcher.launchGame(
        Game(
          id: 'halo',
          name: 'Halo',
          installPath: '/other/halo',
          playScript: 'current script',
        ),
      );
      expect(scripts.context?['installPath'], '/other/halo');
    },
  );

  group('Linux umu launch detection', () {
    test('routes .exe paths through umu on Linux', () {
      expect(
        shouldLaunchWithUmu('/games/Demo/Game.EXE', isLinux: true),
        isTrue,
      );
      expect(shouldLaunchWithUmu('Game.exe', isLinux: true), isTrue);
    });

    test(
      'does not route native executables or Windows launches through umu',
      () {
        expect(shouldLaunchWithUmu('/games/demo/game', isLinux: true), isFalse);
        expect(shouldLaunchWithUmu('Game.exe', isLinux: false), isFalse);
      },
    );
  });

  group('umu launcher discovery', () {
    test('includes AppImage and managed portable locations', () {
      final candidates = umuLauncherCandidates(
        home: '/home/player',
        appDirectory: '/tmp/appimage',
        executableDirectory: '/tmp/appimage/usr/bin',
      );

      expect(candidates, contains('/tmp/appimage/usr/bin/umu-run'));
      expect(candidates, contains('/home/player/.local/bin/umu-run'));
      expect(
        candidates,
        contains('/home/player/.local/share/lannexus/umu/umu-run'),
      );
    });
  });

  test('joining a server restores the saved install path and passes server context', () async {
    SharedPreferences.setMockInitialValues({});
    await GameStorageService().saveGameInstallPath('quake', '/games/quake');
    final scripts = _RecordingScripts();
    final launcher = GameLauncherService(scripts);
    addTearDown(launcher.dispose);

    await launcher.joinServer(
      Game(
        id: 'quake',
        name: 'Quake III Arena',
        joinScript: 'join server script',
      ),
      const GameServerInfo(
        id: 'server-1',
        name: 'Alpha',
        ipAddress: '10.0.0.20',
        serverPort: 27015,
        gameId: 'quake',
        status: 'running',
      ),
    );

    expect(scripts.script, 'join server script');
    expect(scripts.context?['installPath'], '/games/quake');
    expect(scripts.context?['gameServerIp'], '10.0.0.20');
    expect(scripts.context?['gameServerPort'], 27015);
  });

  test('joining a server passes its invite to the join script', () async {
    SharedPreferences.setMockInitialValues({});
    final scripts = _RecordingScripts();
    final launcher = GameLauncherService(scripts);
    addTearDown(launcher.dispose);
    const invite = 'example-game://join/test-invite';

    await launcher.joinServer(
      Game(
        id: 'example-game',
        name: 'Example Game',
        installPath: '/games/example-game',
        joinScript: 'join script',
      ),
      const GameServerInfo(
        ipAddress: '10.0.0.20',
        serverPort: 2302,
        gameId: 'example-game',
        status: 'running',
        joinLink: invite,
      ),
    );

    expect(scripts.context?['gameServerJoinLink'], invite);
  });
}
