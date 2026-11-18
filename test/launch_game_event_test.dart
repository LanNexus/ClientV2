import 'package:lannexus/data/services/umu_launcher_service.dart';
import 'package:lannexus/data/services/game_launcher_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/presentation/bloc/game/game_event.dart';

void main() {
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
