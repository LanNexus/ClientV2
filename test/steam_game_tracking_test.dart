import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:lannexus/data/services/steam_game_tracking_service.dart';
import 'package:lannexus/domain/entities/game.dart';

void main() {
  test('discovers Portal 2 without executable metadata from a secondary Steam library', () async {
    final root = await Directory.systemTemp.createTemp('steam-tracking-test-');
    try {
      final steam = Directory(p.join(root.path, 'Steam'));
      final library = Directory(p.join(root.path, 'Other Library'));
      final gameDir = Directory(p.join(library.path, 'steamapps', 'common', 'Portal 2'));
      await Directory(p.join(steam.path, 'steamapps')).create(recursive: true);
      await gameDir.create(recursive: true);
      await File(
        p.join(steam.path, 'steamapps', 'libraryfolders.vdf'),
      ).writeAsString('"libraryfolders" { "0" { "path" "${library.path.replaceAll(r'\', r'\\')}" } }');
      final manifest = File(p.join(library.path, 'steamapps', 'appmanifest_620.acf'));
      await manifest.writeAsString('"AppState" { "appid" "620" "installdir" "Portal 2" }');
      var processList = [
        SteamGameProcess(123, p.join(gameDir.path, 'portal2.exe')),
        SteamGameProcess(124, p.join('${gameDir.path} Fake', 'portal2.exe')),
      ];
      final service = SteamGameTrackingService(steamRoot: () async => steam.path, processes: () async => processList);
      final games = [Game(id: 'portal-uuid', gameID: '620', name: 'Portal 2', type: 'steam')];
      expect(await service.runningGames(games), {'portal-uuid': 123});
      processList = [SteamGameProcess(124, p.join('${gameDir.path} Fake', 'portal2.exe'))];
      expect(await service.runningGames(games), isEmpty);
      processList = [SteamGameProcess(125, p.join(gameDir.path, 'portal2.exe'))];
      expect(await service.runningGames(games), {'portal-uuid': 125});
      expect(await service.runningGames([Game(id: 'custom', name: 'Custom', gameID: '620', type: 'custom')]), isEmpty);
    } finally {
      await root.delete(recursive: true);
    }
  });

  test('rejects mismatched app IDs and install directories escaping the Steam library', () async {
    final root = await Directory.systemTemp.createTemp('steam-tracking-invalid-');
    try {
      final steamapps = Directory(p.join(root.path, 'steamapps'));
      await steamapps.create();
      await Directory(p.join(steamapps.path, 'common', 'Portal 2')).create(recursive: true);
      final manifest = File(p.join(steamapps.path, 'appmanifest_620.acf'));
      final games = [Game(id: 'portal', gameID: '620', name: 'Portal 2', type: 'steam')];
      Future<Map<String, int>> scan() => SteamGameTrackingService(
        steamRoot: () async => root.path,
        processes: () async => [SteamGameProcess(123, p.join(steamapps.path, 'other.exe'))],
      ).runningGames(games);
      await manifest.writeAsString('"appid" "400" "installdir" "Portal 2"');
      expect(await scan(), isEmpty);
      await manifest.writeAsString('"appid" "620" "installdir" ".."');
      expect(await scan(), isEmpty);
    } finally {
      await root.delete(recursive: true);
    }
  });
}
