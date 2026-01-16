import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../../domain/entities/game.dart';
import '../datasources/local_storage_datasource.dart';

class GameStorageService {
  LocalStorageDataSource? _storage;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _storage = LocalStorageDataSource(prefs);
  }

  Future<void> saveGameInstallPath(String gameId, String installPath) async {
    if (_storage == null) await initialize();
    await _storage!.saveGameInstallPath(gameId, installPath);
  }

  Future<String?> getGameInstallPath(String gameId) async {
    if (_storage == null) await initialize();
    return await _storage!.getGameInstallPath(gameId);
  }

  Future<Map<String, String>> getAllGameInstallPaths() async {
    if (_storage == null) await initialize();
    return await _storage!.getGameInstallPaths();
  }

  Future<void> removeGameInstallPath(String gameId) async {
    if (_storage == null) await initialize();
    await _storage!.removeGameInstallPath(gameId);
  }

  Future<void> saveGameLastPlayed(String gameId, DateTime lastPlayed) async {
    if (_storage == null) await initialize();
    await _storage!.saveGameLastPlayed(gameId, lastPlayed);
  }

  Future<DateTime?> getGameLastPlayed(String gameId) async {
    if (_storage == null) await initialize();
    return await _storage!.getGameLastPlayed(gameId);
  }

  Future<Map<String, DateTime>> getAllGameLastPlayedTimestamps() async {
    if (_storage == null) await initialize();
    return await _storage!.getGameLastPlayedTimestamps();
  }

  Future<Game> loadGameWithInstallPath(Game game) async {
    final installPath = await getGameInstallPath(game.id);
    final lastPlayed = await getGameLastPlayed(game.id);
    return game.copyWith(installPath: installPath, lastPlayed: lastPlayed);
  }

  Future<List<Game>> loadGamesWithInstallPaths(List<Game> games) async {
    final installPaths = await getAllGameInstallPaths();
    final lastPlayedTimestamps = await getAllGameLastPlayedTimestamps();
    return games.map((game) {
      final installPath = installPaths[game.id];
      final lastPlayed = lastPlayedTimestamps[game.id];
      return game.copyWith(installPath: installPath, lastPlayed: lastPlayed);
    }).toList();
  }

  bool isGameInstalled(String? installPath) {
    if (installPath == null || installPath.isEmpty) {
      return false;
    }
    final file = File(installPath);
    return file.existsSync();
  }
}
