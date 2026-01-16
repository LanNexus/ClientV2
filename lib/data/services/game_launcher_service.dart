import 'dart:io';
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
  /// If no play script exists, falls back to direct exe launch
  Future<void> launchGame(Game game) async {
    // If game has a play script, execute it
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

  /// Execute the game's JS play script
  Future<void> _executePlayScript(Game game) async {
    try {
      print('=== Executing play script for ${game.name} ===');

      // Build context map for the script
      final context = _buildGameContextMap(game);
      print('Game context: $context');

      // Execute using unified script execution
      print('Play script: ${game.playScript}');
      _jsExecutor.executeScriptWithContext(game.playScript!, context);
      print('Play script executed successfully for ${game.name}');
    } catch (e) {
      print('Error executing play script for ${game.name}: $e');
      print('Play script:');
      print(game.playScript);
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
    } catch (e) {
      print('Error launching game: $e');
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
    _sessionTracker?.dispose();
  }
}
