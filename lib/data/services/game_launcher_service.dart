import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../domain/entities/game.dart';
import '../../domain/repositories/game_repository.dart';
import 'js_script_executor_service.dart';
import 'game_session_tracking_service.dart';
import '../repositories/game_repository_impl.dart';

/// Service for launching games with JS play script support
class GameLauncherService {
  final JsScriptExecutorService _jsExecutor;
  final GameSessionTrackingService? _sessionTracker;
  GameRepository _repository;

  /// Track assigned game keys for cleanup when games stop
  final Map<String, int> _assignedGameKeys = <String, int>{};

  GameLauncherService(this._jsExecutor, {GameSessionTrackingService? sessionTracker, GameRepository? repository})
    : _sessionTracker = sessionTracker,
      _repository = repository ?? _createDummyRepository() {
    _setupCallbacks();
  }

  /// Create a dummy repository for cases where no repository is provided
  static GameRepository _createDummyRepository() {
    // This is a dummy implementation that doesn't support API operations
    return _DummyGameRepository();
  }

  /// Update the repository (used when server changes)
  void updateRepository(GameRepository newRepository) {
    // Dispose old repository's apiDataSource if it exists
    if (_repository is GameRepositoryImpl) {
      (_repository as GameRepositoryImpl).apiDataSource?.dispose();
    }
    _repository = newRepository;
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
    final launchArgs = _extractLaunchArgs(args);

    if (executable == null || executable.isEmpty) {
      throw Exception('executable is required for run command');
    }

    if (workingDir == null || workingDir.isEmpty) {
      throw Exception('workingDir is required for run command');
    }

    print('Launching executable: $executable');
    print('Working directory: $workingDir');
    if (launchArgs.isNotEmpty) {
      print('Launch args: $launchArgs');
    }

    await _runGameExecutable(exePath: executable, workingDirectory: workingDir, launchArguments: launchArgs);
  }

  List<String> _extractLaunchArgs(Map<String, dynamic> args) {
    final rawLaunchArgs = args['launchArgs'];
    if (rawLaunchArgs is List) {
      // Array is structured as [key, value, key, value, ...] where
      // 0-based even indices are keys/flags and odd indices are values.
      // Keys like "+set name" containing a space need tokenizing into separate
      // args, but values must be kept as-is so Process.start can quote them
      // correctly (e.g. a name with a space stays one argument).
      final items = rawLaunchArgs.where((item) => item != null).map((item) => item.toString()).toList();
      final result = <String>[];
      for (int i = 0; i < items.length; i++) {
        final s = items[i];
        final isKey = i.isEven;
        if (isKey && s.contains(' ')) {
          result.addAll(_tokenizeLaunchCommand(s));
        } else {
          result.add(s);
        }
      }
      return result;
    }

    final rawLaunchParams = args['launchParams'];
    if (rawLaunchParams is Map) {
      return _mapLaunchParamsToArgs(rawLaunchParams);
    }

    final rawLaunchCommand = args['launchCommand'];
    if (rawLaunchCommand is String && rawLaunchCommand.trim().isNotEmpty) {
      return _tokenizeLaunchCommand(rawLaunchCommand);
    }

    return const [];
  }

  List<String> _tokenizeLaunchCommand(String command) {
    final tokens = <String>[];
    final matches = RegExp(r'''"([^"\\]|\\.)*"|'([^'\\]|\\.)*'|\S+''').allMatches(command);

    for (final match in matches) {
      var token = match.group(0) ?? '';
      if (token.length >= 2 &&
          ((token.startsWith('"') && token.endsWith('"')) || (token.startsWith("'") && token.endsWith("'")))) {
        token = token.substring(1, token.length - 1);
      }

      token = token.replaceAll(r'\"', '"').replaceAll(r"\'", "'").replaceAll(r'\\', r'\');

      if (token.isNotEmpty) {
        tokens.add(token);
      }
    }

    return tokens;
  }

  List<String> _mapLaunchParamsToArgs(Map rawLaunchParams) {
    final launchArgs = <String>[];

    rawLaunchParams.forEach((dynamic key, dynamic value) {
      final normalizedKey = key?.toString().trim() ?? '';
      if (normalizedKey.isEmpty) return;

      // A key like "+set name" should be two tokens, not one quoted arg.
      if (normalizedKey.contains(' ')) {
        launchArgs.addAll(_tokenizeLaunchCommand(normalizedKey));
      } else {
        launchArgs.add(normalizedKey);
      }

      if (value != null) {
        final normalizedValue = value.toString();
        if (normalizedValue.isNotEmpty) {
          launchArgs.add(normalizedValue);
        }
      }
    });

    return launchArgs;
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

  /// Execute a game's stop script (JS) after the game has stopped
  Future<void> executeStopScript(Game game) async {
    if (game.stopScript == null || game.stopScript!.isEmpty) {
      return;
    }

    await _executeStopScript(game);
  }

  /// Unassign game key when a game stops (called after game process ends)
  Future<void> unassignGameKeyIfNeeded(String gameId) async {
    final assignedKeyId = _assignedGameKeys[gameId];
    final apiDataSource = (_repository as GameRepositoryImpl?)?.apiDataSource;
    if (assignedKeyId != null && apiDataSource != null) {
      try {
        print('=== Unassigning game key for game $gameId: $assignedKeyId ===');
        await apiDataSource.unassignGameKey(assignedKeyId);
        print('=== Successfully unassigned game key for game $gameId ===');
      } catch (e) {
        print('=== Error unassigning game key for game $gameId: $e ===');
        // Don't rethrow - key unassignment failure shouldn't prevent other cleanup
      } finally {
        // Always remove from tracking map
        _assignedGameKeys.remove(gameId);
      }
    }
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
      final context = await _buildGameContextMap(game, assignKeys: true);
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

  /// Execute the game's JS stop script
  Future<void> _executeStopScript(Game game) async {
    try {
      print('=== Executing stop script for ${game.name} ===');

      // Build context map for the script (don't assign keys for stop scripts)
      final context = await _buildGameContextMap(game, assignKeys: false);
      print('Game context: $context');

      // Execute using unified script execution
      print('Stop script: ${game.stopScript}');
      await _jsExecutor.executeScriptWithContext(game.stopScript!, context);
      print('Stop script executed successfully for ${game.name}');
    } catch (e, stackTrace) {
      print('Error executing stop script for ${game.name}: $e');
      print('Stop script:');
      print(game.stopScript);
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Executing stop script', 'game': game.name, 'script': game.stopScript ?? ''}),
      );
      rethrow;
    }
  }

  /// Build game context map for JS execution
  Future<Map<String, dynamic>> _buildGameContextMap(Game game, {bool assignKeys = true}) async {
    final username = await _getCurrentUsername();

    final context = {
      'id': game.id,
      'name': game.name,
      'username': username,
      'installPath': game.installPath ?? '',
      'executable': game.executable ?? '',
      'type': game.type ?? '',
    };

    // If game requires keys and we're in a launch context, fetch auto-assign key
    final apiDataSource = (_repository as GameRepositoryImpl?)?.apiDataSource;
    if (game.needKeys == true && assignKeys && apiDataSource != null) {
      print('=== Game ${game.name} requires key (needKeys: ${game.needKeys}), fetching auto-assign key ===');
      try {
        final assignedGameKey = await apiDataSource.fetchAutoAssignKey(game.id);
        if (assignedGameKey != null) {
          context['gameKey'] = assignedGameKey.key;
          // Store the assigned key id for later cleanup
          _assignedGameKeys[game.id] = assignedGameKey.id;
          print('=== Auto-assigned key for ${game.name}: ${assignedGameKey.key} (id: ${assignedGameKey.id}) ===');
        } else {
          throw Exception('Failed to fetch auto-assign key for ${game.name}');
        }
      } catch (e) {
        throw Exception('Failed to fetch auto-assign key for ${game.name}: $e');
      }
    } else {
      print(
        '=== Game ${game.name} does not require key (needKeys: ${game.needKeys}, assignKeys: $assignKeys, apiDataSource: ${apiDataSource != null}) ===',
      );
    }

    return context;
  }

  Future<String> _getCurrentUsername() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('user_name')?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Run a game executable directly
  Future<void> _runGameExecutable({
    required String exePath,
    String? workingDirectory,
    List<String> launchArguments = const [],
  }) async {
    try {
      // Resolve the full path to the executable.
      // If exePath is already absolute, use it as-is to avoid path doubling.
      // If relative, join with workingDirectory.
      final String fullExePath;
      if (p.isAbsolute(exePath)) {
        fullExePath = exePath;
      } else if (workingDirectory != null) {
        fullExePath = p.join(workingDirectory, exePath);
      } else {
        fullExePath = File(exePath).absolute.path;
      }

      // Use exe directory as working directory if not specified
      final finalWorkingDir = workingDirectory ?? File(fullExePath).parent.path;

      print('Running: $fullExePath');
      print('Working directory: $finalWorkingDir');

      await Process.start(
        fullExePath,
        launchArguments,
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

/// Dummy repository implementation for cases where no repository is provided
class _DummyGameRepository implements GameRepository {
  @override
  Future<List<Game>> getGames({bool fetchFromApi = true, bool offlineMode = false, bool installedOnly = false}) async =>
      [];

  @override
  Future<Game?> getGameById(String id, {bool fetchFromApi = true}) async => null;

  @override
  Future<void> addGame(Game game) async {}

  @override
  Future<void> removeGame(String id) async {}

  @override
  Future<void> updateLastPlayed(String id) async {}
}
