import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../domain/entities/game.dart';

class SteamGameProcess {
  final int pid;
  final String executablePath;
  const SteamGameProcess(this.pid, this.executablePath);
}

/// Resolves Steam IDs through local manifests rather than guessing executables
/// from game titles or mistaking the Steam launcher for the game process.
class SteamGameTrackingService {
  final Future<String?> Function() steamRoot;
  final Future<List<SteamGameProcess>> Function() processes;
  final Map<String, String> _installDirs = {};
  DateTime? _lastDiscovery;
  String? _catalogueKey;

  SteamGameTrackingService({
    Future<String?> Function()? steamRoot,
    Future<List<SteamGameProcess>> Function()? processes,
  }) : steamRoot = steamRoot ?? _windowsSteamRoot,
       processes = processes ?? _windowsProcesses;

  Future<Map<String, int>> runningGames(List<Game> games) async {
    final steamGames = games
        .where((game) => game.type?.toLowerCase() == 'steam' && RegExp(r'^\d+$').hasMatch(game.gameID ?? ''))
        .toList();
    if (steamGames.isEmpty) return {};
    final key = steamGames.map((game) => '${game.id}:${game.gameID}').join('|');
    final now = DateTime.now();
    if (key != _catalogueKey || _lastDiscovery == null || now.difference(_lastDiscovery!).inSeconds >= 30) {
      await _discover(steamGames);
      _catalogueKey = key;
      _lastDiscovery = now;
    }
    if (_installDirs.isEmpty) return {};
    final running = <String, int>{};
    for (final process in await processes()) {
      final executable = p.windows.normalize(process.executablePath).toLowerCase();
      for (final entry in _installDirs.entries) {
        final directory = p.windows.normalize(entry.value).toLowerCase();
        if (p.windows.isWithin(directory, executable)) {
          running.putIfAbsent(entry.key, () => process.pid);
        }
      }
    }
    return running;
  }

  Future<void> _discover(List<Game> games) async {
    _installDirs.clear();
    final root = await steamRoot();
    if (root == null) return;
    final libraries = <String>{root};
    final folders = File(p.join(root, 'steamapps', 'libraryfolders.vdf'));
    if (await folders.exists()) {
      final text = await folders.readAsString();
      for (final match in RegExp(r'"path"\s+"((?:\\.|[^"\\])*)"').allMatches(text)) {
        libraries.add(match[1]!.replaceAll(r'\\', r'\'));
      }
    }
    for (final game in games) {
      for (final library in libraries) {
        final manifest = File(p.join(library, 'steamapps', 'appmanifest_${game.gameID}.acf'));
        if (!await manifest.exists()) continue;
        try {
          final text = await manifest.readAsString();
          final appId = RegExp(r'"appid"\s+"(\d+)"').firstMatch(text)?[1];
          final installDir = RegExp(r'"installdir"\s+"([^"]+)"').firstMatch(text)?[1];
          if (appId != game.gameID || installDir == null || p.windows.isAbsolute(installDir)) continue;
          final common = p.join(library, 'steamapps', 'common');
          final directory = p.normalize(p.join(common, installDir));
          if (!p.isWithin(common, directory) || !await Directory(directory).exists()) continue;
          _installDirs[game.id] = directory;
          break;
        } on FileSystemException {
          debugPrint('Could not read the Steam install manifest for ${game.name}; discovery will retry.');
        }
      }
    }
  }

  static Future<String?> _windowsSteamRoot() async {
    if (!Platform.isWindows) return null;
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r"$ErrorActionPreference='Stop'; $steam=Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue; if ($steam) { $steam.SteamPath }",
    ]);
    if (result.exitCode != 0) throw StateError('Could not locate the Steam installation');
    final root = result.stdout.toString().trim();
    return root.isEmpty ? null : root;
  }

  static Future<List<SteamGameProcess>> _windowsProcesses() async {
    if (!Platform.isWindows) return [];
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r"$ErrorActionPreference='Stop'; ConvertTo-Json -InputObject @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath } | Select-Object ProcessId,ExecutablePath) -Compress",
    ]);
    if (result.exitCode != 0) throw StateError('Could not inspect running Steam game processes');
    final decoded = jsonDecode(result.stdout.toString());
    if (decoded is! List) throw const FormatException('Invalid Windows process snapshot');
    return decoded.map((value) {
      final row = value as Map<String, dynamic>;
      return SteamGameProcess(row['ProcessId'] as int, row['ExecutablePath'] as String);
    }).toList();
  }
}
