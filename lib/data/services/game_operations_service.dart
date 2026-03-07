import 'dart:async';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../../domain/entities/game.dart';
import '../services/js_script_executor_service.dart';
import '../services/archive_download_service.dart';
import '../services/auth_service.dart';
import '../services/package_install_service.dart';

/// Service for managing game lifecycle operations (install, uninstall, play)
class GameOperationsService {
  final JsScriptExecutorService _scriptExecutor;
  final ArchiveDownloadService _archiveDownloader;
  final PackageInstallService _packageInstaller;

  GameOperationsService(
    this._scriptExecutor, {
    ArchiveDownloadService? archiveDownloader,
    PackageInstallService? packageInstaller,
    AuthService? authService,
  }) : _archiveDownloader = archiveDownloader ?? ArchiveDownloadService(authService ?? AuthService()),
       _packageInstaller = packageInstaller ?? PackageInstallService(authService: authService);

  /// Install a game using its install script.
  /// For archive type games, downloads and extracts the archive first.
  /// For Steam games, this is a no-op (games are handled via Steam protocol).
  /// [isCancelled] is polled during download; throws [DownloadCancelledException] to cancel.
  Future<GameOperationResult> installGame(
    Game game,
    String installDirectory, {
    void Function(int, int)? onDownloadProgress,
    void Function(int, int)? onExtractProgress,
    void Function(String)? onStatusUpdate,
    bool Function()? isCancelled,
    void Function(int received, int total, String packageName, int packageIndex, int totalPackages)? onPackageProgress,
  }) async {
    // Handle Steam games differently
    if (game.type == 'steam') {
      return GameOperationResult(success: true, message: 'Steam games are managed through Steam. Use Play to launch.');
    }

    // For archive type games, download and extract first
    if (game.type == 'Custom' && game.archives != null && game.archives!.isNotEmpty) {
      // Shared cancellation flag so a failure in either concurrent task
      // signals the other to stop as soon as it next checks.
      // Declared outside try so the catch block can inspect it.
      var parallelCancelled = false;

      try {
        onStatusUpdate?.call('Connecting to server...');

        // Packages (if any) are downloaded and installed concurrently with the
        // main archive download so total installation time stays minimal.
        final hasPackages = game.packages != null && game.packages!.isNotEmpty;
        if (hasPackages) {
          onStatusUpdate?.call('Downloading packages and game archive in parallel...');
          print('[INSTALL] Installing ${game.packages!.length} package(s) in parallel with archive download');
        }

        bool combinedIsCancelled() => parallelCancelled || (isCancelled?.call() ?? false);

        final archiveFuture = _archiveDownloader
            .downloadAndExtract(
              game.archives!,
              installDirectory,
              game.name,
              onDownloadProgress: onDownloadProgress,
              onExtractProgress: onExtractProgress,
              onStatusUpdate: onStatusUpdate,
              isCancelled: combinedIsCancelled,
            )
            .catchError((Object e) {
              parallelCancelled = true; // cancel packages if archive fails
              throw e;
            });

        final packageFuture = hasPackages
            ? _packageInstaller
                  .installPackages(game.packages!, onStatusUpdate: onStatusUpdate, onPackageProgress: onPackageProgress)
                  .catchError((Object e) {
                    parallelCancelled = true; // cancel archive if packages fail
                    throw e;
                  })
            : Future<void>.value();

        // Run archive download and package installs concurrently.  If either
        // side fails it sets parallelCancelled so the other side aborts at its
        // next cancellation-check point rather than running to completion.
        final results = await Future.wait<dynamic>([archiveFuture, packageFuture]);
        final extractPath = results[0] as String;

        // Execute custom install script if provided
        if (game.installScript != null && game.installScript!.isNotEmpty) {
          onStatusUpdate?.call('Running install script...');

          final context = await _buildScriptContext(game, extractPath);

          await _scriptExecutor.executeScriptWithContext(game.installScript!, context);
        }

        return GameOperationResult(
          success: true,
          message: 'Successfully installed ${game.name}',
          installPath: extractPath,
        );
      } on DownloadCancelledException {
        // Only propagate as a user cancellation when the user actually cancelled.
        // If parallelCancelled is set it means a package install error caused the
        // abort — report it as a regular install failure instead.
        if (!parallelCancelled && (isCancelled?.call() ?? false)) rethrow;
        return GameOperationResult(
          success: false,
          message: 'Package install failed, aborting ${game.name} installation',
        );
      } catch (e) {
        return GameOperationResult(success: false, message: 'Error installing ${game.name}: $e');
      }
    }

    // For games with install scripts but no archives
    if (game.installScript != null && game.installScript!.isNotEmpty) {
      try {
        final context = await _buildScriptContext(game, installDirectory);

        await _scriptExecutor.executeScriptWithContext(game.installScript!, context);

        return GameOperationResult(
          success: true,
          message: 'Successfully installed ${game.name}',
          installPath: installDirectory,
        );
      } catch (e) {
        return GameOperationResult(success: false, message: 'Error installing ${game.name}: $e');
      }
    }

    // No installation method available
    return GameOperationResult(
      success: false,
      message:
          'No installation method available for ${game.name}. Game must have either archives or an install script.',
    );
  }

  /// Uninstall a game using its uninstall script
  Future<GameOperationResult> uninstallGame(Game game, String installDirectory) async {
    if (game.uninstallScript == null || game.uninstallScript!.isEmpty) {
      return GameOperationResult(success: false, message: 'No uninstall script available for ${game.name}');
    }

    try {
      final context = await _buildScriptContext(game, installDirectory);

      await _scriptExecutor.executeScriptWithContext(game.uninstallScript!, context);

      return GameOperationResult(success: true, message: 'Successfully uninstalled ${game.name}');
    } catch (e) {
      return GameOperationResult(success: false, message: 'Error uninstalling ${game.name}: $e');
    }
  }

  /// Launch a game using its play script
  /// For Steam games, uses the steam:// protocol with the game ID
  Future<GameOperationResult> playGame(Game game, String? installDirectory) async {
    // Handle Steam games via Steam protocol
    if (game.type == 'steam') {
      if (game.gameID == null || game.gameID!.isEmpty) {
        return GameOperationResult(success: false, message: 'No Steam game ID available for ${game.name}');
      }

      try {
        // Use Steam URL protocol: steam://rungameid/<gameID>
        final steamUrl = 'steam://rungameid/${game.gameID}';

        // Launch Steam URL based on platform
        if (Platform.isWindows) {
          await Process.start('cmd', ['/c', 'start', steamUrl], runInShell: true);
        } else if (Platform.isLinux) {
          await Process.start('xdg-open', [steamUrl]);
        } else if (Platform.isMacOS) {
          await Process.start('open', [steamUrl]);
        }

        return GameOperationResult(success: true, message: 'Launched ${game.name} via Steam');
      } catch (e) {
        return GameOperationResult(success: false, message: 'Error launching Steam game ${game.name}: $e');
      }
    }

    // For non-Steam games, use the play script
    if (game.playScript == null || game.playScript!.isEmpty) {
      return GameOperationResult(success: false, message: 'No play script available for ${game.name}');
    }

    if (installDirectory == null || installDirectory.isEmpty) {
      return GameOperationResult(success: false, message: 'No install directory specified for ${game.name}');
    }

    try {
      final context = await _buildScriptContext(game, installDirectory);

      await _scriptExecutor.executeScriptWithContext(game.playScript!, context);

      return GameOperationResult(success: true, message: 'Successfully launched ${game.name}');
    } catch (e) {
      return GameOperationResult(success: false, message: 'Error launching ${game.name}: $e');
    }
  }

  /// Check if a game is currently running
  Future<bool> isGameRunning(Game game) async {
    if (game.executable != null && game.executable!.isNotEmpty) {
      return await _scriptExecutor.isProcessRunning(game.executable!);
    }

    if (game.executables != null && game.executables!.isNotEmpty) {
      return await _scriptExecutor.areAnyProcessesRunning(game.executables!);
    }

    return false;
  }

  void dispose() {
    _scriptExecutor.dispose();
  }

  Future<Map<String, dynamic>> _buildScriptContext(Game game, String installPath) async {
    final username = await _getCurrentUsername();
    return {
      'id': game.id,
      'name': game.name,
      'username': username,
      'installPath': installPath,
      'executable': game.executable ?? '',
      'type': game.type ?? '',
    };
  }

  Future<String> _getCurrentUsername() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('user_name')?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }
}

/// Result of a game operation (install, uninstall, play)
class GameOperationResult {
  final bool success;
  final String message;
  final String? output;
  final int? processId;
  final String? installPath;

  GameOperationResult({required this.success, required this.message, this.output, this.processId, this.installPath});
}
