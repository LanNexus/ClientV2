/// Result of attempting to remove a game's local installation.
class GameInstallRemovalResult {
  const GameInstallRemovalResult({
    required this.removed,
    required this.directoryPath,
  });

  final bool removed;
  final String directoryPath;
}

/// Platform-independent contract for local game installation file operations.
abstract interface class GameInstallLocationService {
  /// Opens the operating system's file manager for [installPath].
  Future<void> reveal(String installPath);

  /// Removes the directory containing [installPath], or the directory itself
  /// when [installPath] names a directory.
  Future<GameInstallRemovalResult> remove(String installPath);
}
