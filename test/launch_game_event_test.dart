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
}
