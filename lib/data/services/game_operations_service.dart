import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/game.dart';
import '../../domain/repositories/game_repository.dart';
import '../services/js_script_executor_service.dart';
import '../services/archive_download_service.dart';
import '../services/auth_service.dart';
import '../services/package_install_service.dart';
import 'game_launcher_service.dart';
import 'game_session_tracking_service.dart';

/// Service for managing game lifecycle operations (install, uninstall, play)
class GameOperationsService {
  final JsScriptExecutorService _scriptExecutor;
  final ArchiveDownloadService _archiveDownloader;
  final PackageInstallService _packageInstaller;
  final GameLauncherService _launcherService;

  GameOperationsService(
    JsScriptExecutorService scriptExecutor, {
    ArchiveDownloadService? archiveDownloader,
    PackageInstallService? packageInstaller,
    AuthService? authService,
    GameLauncherService? launcherService,
    GameSessionTrackingService? sessionTracker,
    GameRepository? repository,
  }) : _scriptExecutor = scriptExecutor,
       _archiveDownloader =
           archiveDownloader ??
           ArchiveDownloadService(authService ?? AuthService()),
       _packageInstaller =
           packageInstaller ?? PackageInstallService(authService: authService),
       _launcherService =
           launcherService ??
           GameLauncherService(
             scriptExecutor,
             sessionTracker: sessionTracker,
             repository: repository,
           );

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
    void Function(
      int received,
      int total,
      String packageName,
      int packageIndex,
      int totalPackages,
    )?
    onPackageProgress,
  }) async {
    // Handle external platform games differently
    if (!game.isDownloadable) {
      return GameOperationResult(
        success: true,
        message:
            '${game.platformType} games are managed through their platform. Use Play to launch.',
      );
    }

    // For downloadable games with archives, download and extract first
    if (game.archives != null && game.archives!.isNotEmpty) {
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
          onStatusUpdate?.call(
            'Downloading packages and game archive in parallel...',
          );
          print(
            '[INSTALL] Installing ${game.packages!.length} package(s) in parallel with archive download',
          );
        }

        bool combinedIsCancelled() =>
            parallelCancelled || (isCancelled?.call() ?? false);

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
                  .installPackages(
                    game.packages!,
                    onStatusUpdate: onStatusUpdate,
                    onPackageProgress: onPackageProgress,
                  )
                  .catchError((Object e) {
                    parallelCancelled = true; // cancel archive if packages fail
                    throw e;
                  })
            : Future<void>.value();

        // Run archive download and package installs concurrently.  If either
        // side fails it sets parallelCancelled so the other side aborts at its
        // next cancellation-check point rather than running to completion.
        final results = await Future.wait<dynamic>([
          archiveFuture,
          packageFuture,
        ]);
        final extractPath = results[0] as String;

        // Execute custom install script if provided
        if (game.installScript != null && game.installScript!.isNotEmpty) {
          onStatusUpdate?.call('Running install script...');

          final context = await _buildScriptContext(game, extractPath);

          await _scriptExecutor.executeScriptWithContext(
            game.installScript!,
            context,
          );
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
        return GameOperationResult(
          success: false,
          message: 'Error installing ${game.name}: $e',
        );
      }
    }

    // For games with install scripts but no archives
    if (game.installScript != null && game.installScript!.isNotEmpty) {
      try {
        final context = await _buildScriptContext(game, installDirectory);

        await _scriptExecutor.executeScriptWithContext(
          game.installScript!,
          context,
        );

        return GameOperationResult(
          success: true,
          message: 'Successfully installed ${game.name}',
          installPath: installDirectory,
        );
      } catch (e) {
        return GameOperationResult(
          success: false,
          message: 'Error installing ${game.name}: $e',
        );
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
  Future<GameOperationResult> uninstallGame(
    Game game,
    String installDirectory,
  ) async {
    if (game.uninstallScript == null || game.uninstallScript!.isEmpty) {
      return GameOperationResult(
        success: false,
        message: 'No uninstall script available for ${game.name}',
      );
    }

    try {
      final context = await _buildScriptContext(game, installDirectory);

      await _scriptExecutor.executeScriptWithContext(
        game.uninstallScript!,
        context,
      );

      return GameOperationResult(
        success: true,
        message: 'Successfully uninstalled ${game.name}',
      );
    } catch (e) {
      return GameOperationResult(
        success: false,
        message: 'Error uninstalling ${game.name}: $e',
      );
    }
  }

  /// Launch a game using its play script
  /// Delegates to GameLauncherService so all launch behavior uses one path.
  Future<GameOperationResult> playGame(
    Game game,
    String? installDirectory,
  ) async {
    try {
      await _launcherService.launchGame(game);
      return GameOperationResult(
        success: true,
        message: 'Successfully launched ${game.name}',
      );
    } catch (e) {
      return GameOperationResult(
        success: false,
        message: 'Error launching ${game.name}: $e',
      );
    }
  }

  /// Check if a game is currently running
  Future<bool> isGameRunning(Game game) async {
    return _launcherService.isGameRunning(game);
  }

  void dispose() {
    _launcherService.dispose();
    _scriptExecutor.dispose();
  }

  Future<Map<String, dynamic>> _buildScriptContext(
    Game game,
    String installPath,
  ) async {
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

  GameOperationResult({
    required this.success,
    required this.message,
    this.output,
    this.processId,
    this.installPath,
  });
}
