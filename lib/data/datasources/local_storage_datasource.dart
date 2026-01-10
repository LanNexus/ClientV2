import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Internal database for persisting game and installation data using SharedPreferences.
///
/// Stores:
/// - Game install paths: Map of gameId -> installPath
/// - Install directories: List of directory paths where games can be installed
/// - Default install directory: The default directory for new installations
class LocalStorageDataSource {
  static const String _gameInstallPathsKey = 'game_install_paths';
  static const String _installDirectoriesKey = 'install_directories';
  static const String _defaultInstallDirectoryKey = 'default_install_directory';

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

  // Clear all data
  Future<void> clearAll() async {
    await _prefs.remove(_gameInstallPathsKey);
    await _prefs.remove(_installDirectoriesKey);
    await _prefs.remove(_defaultInstallDirectoryKey);
  }
}
