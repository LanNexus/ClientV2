import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import '../../data/datasources/local_storage_datasource.dart';

class InstallDirectory {
  final String path;
  final bool isDefault;

  InstallDirectory({required this.path, required this.isDefault});

  InstallDirectory copyWith({String? path, bool? isDefault}) {
    return InstallDirectory(
      path: path ?? this.path,
      isDefault: isDefault ?? this.isDefault,
    );
  }
}

class InstallDirectoriesProvider {
  final StreamController<List<InstallDirectory>> _controller =
      StreamController<List<InstallDirectory>>.broadcast();
  List<InstallDirectory> _directories = [];
  LocalStorageDataSource? _storage;

  Stream<List<InstallDirectory>> get directories => _controller.stream;
  List<InstallDirectory> get currentDirectories =>
      List.unmodifiable(_directories);

  Future<void> initialize() async {
    // Initialize storage
    final prefs = await SharedPreferences.getInstance();
    _storage = LocalStorageDataSource(prefs);

    // Load saved directories
    await _loadDirectories();

    // Create default directory if no directories exist
    if (_directories.isEmpty) {
      final defaultDir = await _createDefaultDirectory();
      _directories.add(InstallDirectory(path: defaultDir, isDefault: true));
      await _saveDirectories();
      _controller.add(_directories);
    }
  }

  Future<void> _loadDirectories() async {
    if (_storage == null) return;

    final savedDirs = await _storage!.getInstallDirectories();
    final defaultDir = await _storage!.getDefaultInstallDirectory();

    _directories = savedDirs
        .map((dir) => InstallDirectory(path: dir, isDefault: dir == defaultDir))
        .toList();

    if (_directories.isNotEmpty) {
      _controller.add(_directories);
    }
  }

  Future<void> _saveDirectories() async {
    if (_storage == null) return;

    final dirPaths = _directories.map((dir) => dir.path).toList();
    await _storage!.saveInstallDirectories(dirPaths);

    final defaultDir = _directories.firstWhere(
      (dir) => dir.isDefault,
      orElse: () => _directories.first,
    );
    await _storage!.saveDefaultInstallDirectory(defaultDir.path);
  }

  Future<String> _createDefaultDirectory() async {
    // Get the executable directory
    String exePath = Platform.resolvedExecutable;
    String exeDir = path.dirname(exePath);

    // Create a 'games' subdirectory
    String gamesDir = path.join(exeDir, 'games');

    // Create the directory if it doesn't exist
    final dir = Directory(gamesDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    return gamesDir;
  }

  String? getDefaultDirectory() {
    try {
      return _directories.firstWhere((dir) => dir.isDefault).path;
    } catch (e) {
      return null;
    }
  }

  void addDirectory(String directoryPath) {
    // Check if directory already exists
    if (_directories.any((dir) => dir.path == directoryPath)) {
      return;
    }

    // If this is the first directory, make it default
    bool isDefault = _directories.isEmpty;

    _directories.add(
      InstallDirectory(path: directoryPath, isDefault: isDefault),
    );
    _saveDirectories();
    _controller.add(_directories);
  }

  void removeDirectory(String directoryPath) {
    final index = _directories.indexWhere((dir) => dir.path == directoryPath);
    if (index == -1) return;

    final wasDefault = _directories[index].isDefault;
    _directories.removeAt(index);

    // If we removed the default and there are still directories, make the first one default
    if (wasDefault && _directories.isNotEmpty) {
      _directories[0] = _directories[0].copyWith(isDefault: true);
    }

    _saveDirectories();
    _controller.add(_directories);
  }

  void setDefaultDirectory(String directoryPath) {
    _directories = _directories.map((dir) {
      return dir.copyWith(isDefault: dir.path == directoryPath);
    }).toList();

    _saveDirectories();
    _controller.add(_directories);
  }

  bool isGameInstalled(String? installPath) {
    if (installPath == null || installPath.isEmpty) {
      return false;
    }

    // Check if it's a directory or file
    final directory = Directory(installPath);
    if (directory.existsSync()) {
      return true;
    }

    // Fallback to checking as a file (for legacy data)
    final file = File(installPath);
    return file.existsSync();
  }

  void dispose() {
    _controller.close();
  }
}
