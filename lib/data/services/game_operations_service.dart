import '../../domain/entities/game.dart';
import '../services/js_script_executor_service.dart';

/// Service for managing game lifecycle operations (install, uninstall, play)
class GameOperationsService {
  final JsScriptExecutorService _scriptExecutor;

  GameOperationsService(this._scriptExecutor);

  /// Install a game using its install script
  Future<GameOperationResult> installGame(Game game, String installDirectory) async {
    if (game.installScript == null || game.installScript!.isEmpty) {
      return GameOperationResult(success: false, message: 'No install script available for ${game.name}');
    }

    try {
      // For archive type games, we need to download and extract first
      if (game.type == 'archive' && game.archives != null) {
        // TODO: Download archive from game.archives URL
        // TODO: Extract to installDirectory
      }

      final result = await _scriptExecutor.executeInstallScript(
        game.installScript!,
        workingDirectory: installDirectory,
      );

      if (result.exitCode == 0) {
        return GameOperationResult(
          success: true,
          message: 'Successfully installed ${game.name}',
          output: result.stdout.toString(),
        );
      } else {
        return GameOperationResult(
          success: false,
          message: 'Failed to install ${game.name}',
          output: result.stderr.toString(),
        );
      }
    } catch (e) {
      return GameOperationResult(success: false, message: 'Error installing ${game.name}: $e');
    }
  }

  /// Uninstall a game using its uninstall script
  Future<GameOperationResult> uninstallGame(Game game, String installDirectory) async {
    if (game.uninstallScript == null || game.uninstallScript!.isEmpty) {
      return GameOperationResult(success: false, message: 'No uninstall script available for ${game.name}');
    }

    try {
      final result = await _scriptExecutor.executeUninstallScript(
        game.uninstallScript!,
        workingDirectory: installDirectory,
      );

      if (result.exitCode == 0) {
        return GameOperationResult(
          success: true,
          message: 'Successfully uninstalled ${game.name}',
          output: result.stdout.toString(),
        );
      } else {
        return GameOperationResult(
          success: false,
          message: 'Failed to uninstall ${game.name}',
          output: result.stderr.toString(),
        );
      }
    } catch (e) {
      return GameOperationResult(success: false, message: 'Error uninstalling ${game.name}: $e');
    }
  }

  /// Launch a game using its play script
  Future<GameOperationResult> playGame(Game game, String installDirectory) async {
    if (game.playScript == null || game.playScript!.isEmpty) {
      return GameOperationResult(success: false, message: 'No play script available for ${game.name}');
    }

    try {
      final process = await _scriptExecutor.executePlayScript(game.playScript!, workingDirectory: installDirectory);

      return GameOperationResult(success: true, message: 'Successfully launched ${game.name}', processId: process.pid);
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
}

/// Result of a game operation (install, uninstall, play)
class GameOperationResult {
  final bool success;
  final String message;
  final String? output;
  final int? processId;

  GameOperationResult({required this.success, required this.message, this.output, this.processId});
}
