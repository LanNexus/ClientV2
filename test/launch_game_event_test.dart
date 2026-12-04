import 'package:lannexus/data/services/umu_launcher_service.dart';
import 'package:lannexus/data/services/game_launcher_service.dart';
import 'package:lannexus/data/services/game_storage_service.dart';
import 'package:lannexus/data/services/js_script_executor_service.dart';
import 'package:lannexus/data/services/image_cache_service.dart';
import 'package:lannexus/data/datasources/game_datasource.dart';
import 'package:lannexus/data/repositories/game_repository_impl.dart';
import 'package:lannexus/domain/entities/game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/presentation/bloc/game/game_event.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  test(
    'joining a server restores the saved install path and passes server context',
    () async {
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
      expect(scripts.context?['gameServerPort'], '27015');
    },
  );

  test(
    'joining a server passes its invite to the join script',
    () async {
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
    },
  );
}
