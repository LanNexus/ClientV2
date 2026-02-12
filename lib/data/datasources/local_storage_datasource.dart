import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Internal database for persisting game and installation data using SharedPreferences.
///
/// Stores:
/// - Game install paths: Map of gameId -> installPath
/// - Game last played: Map of gameId -> lastPlayed timestamp
/// - Install directories: List of directory paths where games can be installed
/// - Default install directory: The default directory for new installations
class LocalStorageDataSource {
  static const String _gameInstallPathsKey = 'game_install_paths';
  static const String _gameLastPlayedKey = 'game_last_played';
  static const String _installDirectoriesKey = 'install_directories';
  static const String _defaultInstallDirectoryKey = 'default_install_directory';
  static const String _cachedGamesKey = 'cached_games';
  static const String _cachedServerKey = 'cached_server_key';

  final SharedPreferences _prefs;

  LocalStorageDataSource(this._prefs);

  // Game install paths
  Future<void> saveGameInstallPath(String gameId, String installPath) async {
    final paths = await getGameInstallPaths();
    paths[gameId] = installPath;
    await _prefs.setString(_gameInstallPathsKey, jsonEncode(paths));
  }

  Future<Map<String, String>> getGameInstallPaths() async {
    final jsonString = _prefs.getString(_gameInstallPathsKey);
    if (jsonString == null) return {};

    final Map<String, dynamic> decoded = jsonDecode(jsonString);
    return decoded.map((key, value) => MapEntry(key, value.toString()));
  }

  Future<String?> getGameInstallPath(String gameId) async {
    final paths = await getGameInstallPaths();
    return paths[gameId];
  }

  Future<void> removeGameInstallPath(String gameId) async {
    final paths = await getGameInstallPaths();
    paths.remove(gameId);
    await _prefs.setString(_gameInstallPathsKey, jsonEncode(paths));
  }

  // Game last played timestamps
  Future<void> saveGameLastPlayed(String gameId, DateTime lastPlayed) async {
    final timestamps = await getGameLastPlayedTimestamps();
    timestamps[gameId] = lastPlayed;
    final timestampsAsStrings = timestamps.map((k, v) => MapEntry(k, v.toIso8601String()));
    await _prefs.setString(_gameLastPlayedKey, jsonEncode(timestampsAsStrings));
  }

  Future<Map<String, DateTime>> getGameLastPlayedTimestamps() async {
    final jsonString = _prefs.getString(_gameLastPlayedKey);
    if (jsonString == null) return {};

    final Map<String, dynamic> decoded = jsonDecode(jsonString);
    return decoded.map((key, value) {
      try {
        return MapEntry(key, DateTime.parse(value.toString()));
      } catch (e) {
        // If parsing fails, return a very old date
        return MapEntry(key, DateTime(2000));
      }
    });
  }

  Future<DateTime?> getGameLastPlayed(String gameId) async {
    final timestamps = await getGameLastPlayedTimestamps();
    return timestamps[gameId];
  }

  Future<void> removeGameLastPlayed(String gameId) async {
    final timestamps = await getGameLastPlayedTimestamps();
    timestamps.remove(gameId);
    await _prefs.setString(_gameLastPlayedKey, jsonEncode(timestamps.map((k, v) => MapEntry(k, v.toIso8601String()))));
  }

  // Install directories
  Future<void> saveInstallDirectories(List<String> directories) async {
    await _prefs.setStringList(_installDirectoriesKey, directories);
  }

  Future<List<String>> getInstallDirectories() async {
    return _prefs.getStringList(_installDirectoriesKey) ?? [];
  }

  // Default install directory
  Future<void> saveDefaultInstallDirectory(String directory) async {
    await _prefs.setString(_defaultInstallDirectoryKey, directory);
  }

  Future<String?> getDefaultInstallDirectory() async {
    return _prefs.getString(_defaultInstallDirectoryKey);
  }

  // Cached games (for offline mode)
  Future<void> saveCachedGames(List<Map<String, dynamic>> games) async {
    await _prefs.setString(_cachedGamesKey, jsonEncode(games));
  }

  Future<List<Map<String, dynamic>>> getCachedGames() async {
    final jsonString = _prefs.getString(_cachedGamesKey);
    if (jsonString == null) return [];

    final List<dynamic> decoded = jsonDecode(jsonString);
    return decoded.cast<Map<String, dynamic>>();
  }

  Future<void> removeCachedGames() async {
    await _prefs.remove(_cachedGamesKey);
  }

  // Cached server key (for validating offline cache)
  Future<void> saveCachedServerKey(String serverKey) async {
    await _prefs.setString(_cachedServerKey, serverKey);
  }

  Future<String?> getCachedServerKey() async {
    return _prefs.getString(_cachedServerKey);
  }

  Future<void> removeCachedServerKey() async {
    await _prefs.remove(_cachedServerKey);
  }

  // Clear all data
  Future<void> clearAll() async {
    await _prefs.remove(_gameInstallPathsKey);
    await _prefs.remove(_gameLastPlayedKey);
    await _prefs.remove(_installDirectoriesKey);
    await _prefs.remove(_defaultInstallDirectoryKey);
    await _prefs.remove(_cachedGamesKey);
    await _prefs.remove(_cachedServerKey);
  }
}
