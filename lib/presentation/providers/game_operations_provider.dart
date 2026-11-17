import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../domain/entities/game.dart';
import '../../data/services/js_script_executor_service.dart';
import '../../data/services/game_operations_service.dart';
import '../../data/services/auth_service.dart';
import '../widgets/install_progress_dialog.dart';
import 'download_state_provider.dart';

/// Provider for game operations (install, uninstall, play)
/// This can be used in the widget tree to manage game lifecycle
class GameOperationsProvider extends ChangeNotifier {
  final GameOperationsService _operationsService;
  final DownloadStateProvider _downloadState = DownloadStateProvider();

  // Track ongoing operations
  final Map<String, bool> _installing = {};
  final Map<String, bool> _uninstalling = {};
  final Map<String, bool> _running = {};

  // Throttle taskbar updates to avoid overwhelming the UI
  DateTime? _lastTaskbarUpdate;
  static const _taskbarUpdateInterval = Duration(milliseconds: 200);

  GameOperationsProvider(this._operationsService);

  factory GameOperationsProvider.create() {
    final scriptExecutor = JsScriptExecutorService();
    final authService = AuthService();
    final operationsService = GameOperationsService(scriptExecutor, authService: authService);
    return GameOperationsProvider(operationsService);
  }

  /// Check if a game is currently being installed
  bool isInstalling(String gameId) => _installing[gameId] ?? false;

  /// Check if a game is currently being uninstalled
  bool isUninstalling(String gameId) => _uninstalling[gameId] ?? false;

  /// Check if a game is currently running
  bool isRunning(String gameId) => _running[gameId] ?? false;

  /// Install a game with progress tracking
  Future<GameOperationResult> installGameWithProgress(
    Game game,
    String installDirectory,
    StreamController<InstallProgress> progressController,
  ) async {
    _installing[game.id] = true;
    _downloadState.startDownload(game.id, game.name);
    notifyListeners();

    try {
      progressController.add(
        InstallProgress(status: 'Starting installation...', downloadProgress: 0.0, isComplete: false),
      );

      final result = await _operationsService.installGame(
        game,
        installDirectory,
        onDownloadProgress: (bytesReceived, totalBytes) async {
          if (totalBytes > 0) {
            final progress = bytesReceived / totalBytes;
            final uiProgress = progress * 0.8;
            final mbReceived = bytesReceived / (1024 * 1024);
            final mbTotal = totalBytes / (1024 * 1024);

            // Update taskbar progress (throttled to avoid overwhelming the taskbar)
            final now = DateTime.now();
            if (_lastTaskbarUpdate == null || now.difference(_lastTaskbarUpdate!) >= _taskbarUpdateInterval) {
              _lastTaskbarUpdate = now;
              await windowManager.setProgressBar(uiProgress);
            }

            progressController.add(
              InstallProgress(
                status: 'Downloading: ${mbReceived.toStringAsFixed(1)} MB / ${mbTotal.toStringAsFixed(1)} MB',
                downloadProgress: uiProgress,
                isComplete: false,
              ),
            );
          }
        },
        onExtractProgress: (processedBytes, totalBytes) async {
          if (totalBytes > 0) {
            final extractProgress = processedBytes / totalBytes;
            final uiProgress = 0.8 + (extractProgress * 0.18); // Reserve 80-98% for extraction
            final mbProcessed = processedBytes / (1024 * 1024);
            final mbTotal = totalBytes / (1024 * 1024);

            final now = DateTime.now();
            if (_lastTaskbarUpdate == null || now.difference(_lastTaskbarUpdate!) >= _taskbarUpdateInterval) {
              _lastTaskbarUpdate = now;
              await windowManager.setProgressBar(uiProgress);
            }

            progressController.add(
              InstallProgress(
                status: 'Extracting files: ${mbProcessed.toStringAsFixed(1)} MB / ${mbTotal.toStringAsFixed(1)} MB',
                downloadProgress: uiProgress,
                isComplete: false,
              ),
            );
          }
        },
        onStatusUpdate: (status) {
          final lowerStatus = status.toLowerCase();
          double progress = 0.0;

          if (lowerStatus.contains('extract')) {
            progress = 0.8;
          } else if (lowerStatus.contains('running install script')) {
            progress = 0.98;
          } else if (lowerStatus.contains('cleaning up')) {
            progress = 0.99;
          } else if (lowerStatus.contains('install complete') || lowerStatus.contains('installation complete')) {
            progress = 1.0;
          }

          progressController.add(InstallProgress(status: status, downloadProgress: progress, isComplete: false));
        },
      );

      // Send completion status
      // Add a small delay to ensure the dialog is ready to receive updates
      await Future.delayed(const Duration(milliseconds: 100));

      progressController.add(
        InstallProgress(
          status: result.success ? 'Installation complete!' : result.message,
          downloadProgress: 1.0,
          isComplete: true,
          hasError: !result.success,
        ),
      );

      return result;
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Game installation', 'game': game.name}),
      );
      progressController.add(
        InstallProgress(status: 'Error: $e', downloadProgress: 0.0, isComplete: true, hasError: true),
      );

      return GameOperationResult(success: false, message: 'Error during installation: $e');
    } finally {
      _installing[game.id] = false;
      _downloadState.completeDownload(game.id);

      // Clear taskbar progress bar (-1 removes it)
      windowManager.setProgressBar(-1);

      notifyListeners();

      // Don't close immediately to allow the dialog to read the final state
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!progressController.isClosed) {
          progressController.close();
        }
      });
    }
  }

  /// Install a game (without progress tracking)
  Future<GameOperationResult> installGame(Game game, String installDirectory) async {
    _installing[game.id] = true;
    _downloadState.startDownload(game.id, game.name);
    notifyListeners();

    try {
      final result = await _operationsService.installGame(game, installDirectory);
      return result;
    } finally {
      _installing[game.id] = false;
      _downloadState.completeDownload(game.id);

      // Clear taskbar progress bar
      windowManager.setProgressBar(-1);

      notifyListeners();
    }
  }

  /// Uninstall a game
  Future<GameOperationResult> uninstallGame(Game game, String installDirectory) async {
    _uninstalling[game.id] = true;
    notifyListeners();

    try {
      final result = await _operationsService.uninstallGame(game, installDirectory);
      return result;
    } finally {
      _uninstalling[game.id] = false;
      notifyListeners();
    }
  }

  /// Launch a game
  Future<GameOperationResult> playGame(Game game, String? installDirectory) async {
    final result = await _operationsService.playGame(game, installDirectory);

    if (result.success) {
      _running[game.id] = true;
      notifyListeners();

      // Start monitoring the game process (not for Steam games as they're handled by Steam)
      if (game.type != 'steam') {
        _monitorGameProcess(game);
      }
    }

    return result;
  }

  /// Monitor if a game is still running
  void _monitorGameProcess(Game game) async {
    while (_running[game.id] == true) {
      await Future.delayed(const Duration(seconds: 5));
      final isRunning = await _operationsService.isGameRunning(game);

      if (!isRunning && _running[game.id] == true) {
        _running[game.id] = false;
        notifyListeners();
        break;
      }
    }
  }

  /// Manually refresh the running state of a game
  Future<void> refreshGameState(Game game) async {
    final isRunning = await _operationsService.isGameRunning(game);
    _running[game.id] = isRunning;
    notifyListeners();
  }

  @override
  void dispose() {
    _operationsService.dispose();
    super.dispose();
  }
}
