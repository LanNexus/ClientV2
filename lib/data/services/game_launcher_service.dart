import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../domain/entities/game.dart';
import 'js_script_executor_service.dart';
import 'game_session_tracking_service.dart';

/// Service for launching games with JS play script support
class GameLauncherService {
  final JsScriptExecutorService _jsExecutor;
  final GameSessionTrackingService? _sessionTracker;

  GameLauncherService(this._jsExecutor, {GameSessionTrackingService? sessionTracker})
    : _sessionTracker = sessionTracker {
    _setupCallbacks();
  }

  /// Get the session tracker (null if not available)
  GameSessionTrackingService? get sessionTracker => _sessionTracker;

  /// Set up JS-to-Dart callbacks
  void _setupCallbacks() {
    // Register the 'run' callback that JS scripts can call
    _jsExecutor.registerCallback('run', _handleRunCommand);

    // Register error notification callback
    _jsExecutor.registerCallback('notifyError', _handleErrorNotification);
  }

  /// Handle error notifications from JavaScript
  Future<void> _handleErrorNotification(Map<String, dynamic> args) async {
    final message = args['message'] as String?;
    final details = args['details'] as String?;

    print('=== JavaScript Error Notification ===');
    print('Message: $message');
    if (details != null) {
      print('Details: $details');
    }
    print('=====================================');

    // Store the last error for retrieval by UI
    _lastError = message ?? 'Unknown error occurred';
  }

  String? _lastError;

  /// Get the last error that occurred during game launch
  String? getLastError() {
    final error = _lastError;
    _lastError = null; // Clear after reading
    return error;
  }

  /// Handle the 'run' command called from JS
  /// Expected args: { exePath: string, workingDir: string }
  Future<void> _handleRunCommand(Map<String, dynamic> args) async {
    print('=== JS called run() with args: $args ===');

    final executable = args['executable'] as String?;
    final workingDir = args['workingDir'] as String?;

    if (executable == null || executable.isEmpty) {
      throw Exception('executable is required for run command');
    }

    if (workingDir == null || workingDir.isEmpty) {
      throw Exception('workingDir is required for run command');
    }

    print('Launching executable: $executable');
    print('Working directory: $workingDir');

    await _runGameExecutable(exePath: executable, workingDirectory: workingDir);
  }

  /// Launch a game using its play script (JS)
  /// If no play script exists, falls back to direct exe launch or platform URL
  Future<void> launchGame(Game game) async {
    final gameType = game.type?.toLowerCase();

    // For non-custom games (Steam, Epic, etc.), launch via platform URL
    if (gameType != null && gameType != 'custom') {
      await _launchGameUrl(game);
      return;
    }

    // For custom games: If game has a play script, execute it
    if (game.playScript != null && game.playScript!.isNotEmpty) {
      await _executePlayScript(game);
    }
    // Fallback to direct exe launch if available
    else if (game.executable != null && game.installPath != null) {
      await _runGameExecutable(exePath: game.executable!, workingDirectory: game.installPath);
    } else {
      throw Exception('Game ${game.name} has no play script or executable configured');
    }

    // Session tracker will automatically detect the running process
    // No need to manually start tracking - it happens in the background
  }

  /// Launch a game via platform-specific URL (Steam, Epic, GOG, etc.)
  Future<void> _launchGameUrl(Game game) async {
    final gameType = game.type?.toLowerCase() ?? '';
    String? gameUrl;

    // Build launch URL based on game type
    switch (gameType) {
      case 'steam':
        if (game.gameID != null) {
          gameUrl = 'steam://launch/${game.gameID}';
        }
        break;
      // Add more platform types as needed:
      // case 'epic':
      //   gameUrl = 'com.epicgames.launcher://apps/${game.gameID}';
      //   break;
      // case 'gog':
      //   gameUrl = 'goggalaxy://openGameView/${game.gameID}';
      //   break;
      default:
        throw Exception('Unknown game type: ${game.type}');
    }

    if (gameUrl == null) {
      throw Exception('Missing game ID for ${game.type} game');
    }

    // Try to launch the URL
    final uri = Uri.parse(gameUrl);
    final canLaunch = await canLaunchUrl(uri);
    if (canLaunch) {
      await launchUrl(uri);
    } else {
      throw Exception('${game.type} is not installed or cannot handle this link');
    }
  }

  /// Execute the game's JS play script
  Future<void> _executePlayScript(Game game) async {
    try {
      print('=== Executing play script for ${game.name} ===');

      // Build context map for the script
      final context = _buildGameContextMap(game);
      print('Game context: $context');

      // Execute using unified script execution
      print('Play script: ${game.playScript}');
      await _jsExecutor.executeScriptWithContext(game.playScript!, context);
      print('Play script executed successfully for ${game.name}');
    } catch (e, stackTrace) {
      print('Error executing play script for ${game.name}: $e');
      print('Play script:');
      print(game.playScript);
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Executing play script', 'game': game.name, 'script': game.playScript ?? ''}),
      );
      rethrow;
    }
  }

  /// Build game context map for JS execution
  Map<String, dynamic> _buildGameContextMap(Game game) {
    return {
      'id': game.id,
      'name': game.name,
      'installPath': game.installPath ?? '',
      'executable': game.executable ?? '',
      'type': game.type ?? '',
    };
  }

  /// Run a game executable directly
  Future<void> _runGameExecutable({required String exePath, String? workingDirectory}) async {
    try {
      // Resolve the full path to the executable
      final exeFile = File(exePath);
      final fullExePath = workingDirectory != null
          ? '$workingDirectory${Platform.pathSeparator}$exePath'
          : exeFile.absolute.path;

      // Use exe directory as working directory if not specified
      final finalWorkingDir = workingDirectory ?? exeFile.parent.path;

      print('Running: $fullExePath');
      print('Working directory: $finalWorkingDir');

      await Process.start(
        fullExePath,
        [],
        workingDirectory: finalWorkingDir,
        mode: ProcessStartMode.detached,
      ).catchError((e) {
        throw Exception('Failed to start process: $e');
      });

      print('Game launched successfully');
    } catch (e, stackTrace) {
      print('Error launching game: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Running game executable',
          'exePath': exePath,
          'workingDir': workingDirectory ?? '',
        }),
      );
      rethrow;
    }
  }

  /// Check if a game is currently running
  Future<bool> isGameRunning(Game game) async {
    if (game.executables != null && game.executables!.isNotEmpty) {
      return await _jsExecutor.areAnyProcessesRunning(game.executables!);
    } else if (game.executable != null) {
      // Extract just the exe name without path or extension
      final exeName = game.executable!.split(Platform.pathSeparator).last;
      final nameWithoutExt = exeName.replaceAll('.exe', '');
      return await _jsExecutor.isProcessRunning(nameWithoutExt);
    }
    return false;
  }

  void dispose() {
    _jsExecutor.unregisterCallback('run');
    _jsExecutor.unregisterCallback('notifyError');
    _sessionTracker?.dispose();
  }
}
