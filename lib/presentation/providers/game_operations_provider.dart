import 'package:flutter/material.dart';
import '../../domain/entities/game.dart';
import '../../data/services/js_script_executor_service.dart';
import '../../data/services/game_operations_service.dart';

/// Provider for game operations (install, uninstall, play)
/// This can be used in the widget tree to manage game lifecycle
class GameOperationsProvider extends ChangeNotifier {
  final GameOperationsService _operationsService;

  // Track ongoing operations
  final Map<String, bool> _installing = {};
  final Map<String, bool> _uninstalling = {};
  final Map<String, bool> _running = {};

  GameOperationsProvider(this._operationsService);

  factory GameOperationsProvider.create() {
    final scriptExecutor = JsScriptExecutorService();
    final operationsService = GameOperationsService(scriptExecutor);
    return GameOperationsProvider(operationsService);
  }

  /// Check if a game is currently being installed
  bool isInstalling(String gameId) => _installing[gameId] ?? false;

  /// Check if a game is currently being uninstalled
  bool isUninstalling(String gameId) => _uninstalling[gameId] ?? false;

  /// Check if a game is currently running
  bool isRunning(String gameId) => _running[gameId] ?? false;

  /// Install a game
  Future<GameOperationResult> installGame(Game game, String installDirectory) async {
    _installing[game.id] = true;
    notifyListeners();

    try {
      final result = await _operationsService.installGame(game, installDirectory);
      return result;
    } finally {
      _installing[game.id] = false;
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
  Future<GameOperationResult> playGame(Game game, String installDirectory) async {
    final result = await _operationsService.playGame(game, installDirectory);

    if (result.success) {
      _running[game.id] = true;
      notifyListeners();

      // Start monitoring the game process
      _monitorGameProcess(game);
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
