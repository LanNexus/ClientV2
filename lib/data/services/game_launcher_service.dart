import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/entities/game.dart';
import '../../domain/repositories/game_repository.dart';
import 'js_script_executor_service.dart';
import 'game_session_tracking_service.dart';
import 'game_storage_service.dart';
import '../repositories/game_repository_impl.dart';
import 'umu_launcher_service.dart';
import 'reverb_websocket_service.dart';

/// Whether a configured executable must be routed through umu-launcher.
///
/// Detection is intentionally based only on the file suffix, as game entries
/// may contain either absolute paths or executable names such as `Game.exe`.
bool shouldLaunchWithUmu(String executablePath, {required bool isLinux}) {
  return isLinux && executablePath.trim().toLowerCase().endsWith('.exe');
}

Uri buildSteamLaunchUri({required String gameId, String? launchOptions}) {
  final options = Uri.encodeComponent(launchOptions?.trim() ?? '')
      .replaceAll('%2B', '+')
      .replaceAll('%3A', ':');
  print('steam://rungameid/$gameId//$options');
  return Uri.parse('steam://rungameid/$gameId//$options');
}

Uri buildSteamLaunchUriFromArguments({
  required String gameId,
  required List<String> launchArguments,
}) {
  final launchCommand = launchArguments
      .map((argument) {
        if (!argument.contains(RegExp(r'[\s"]'))) return argument;
        return '"${argument.replaceAll('"', r'\"')}"';
      })
      .join(' ');
  return buildSteamLaunchUri(gameId: gameId, launchOptions: launchCommand);
}

List<String> _tokenizeLaunchCommand(String command) {
  final tokens = <String>[];
  final matches = RegExp(r'''"([^"\\]|\\.)*"|'([^'\\]|\\.)*'|\S+''')
      .allMatches(command);

  for (final match in matches) {
    var token = match.group(0) ?? '';
    if (token.length >= 2 &&
        ((token.startsWith('"') && token.endsWith('"')) ||
            (token.startsWith("'") && token.endsWith("'")))) {
      token = token.substring(1, token.length - 1);
    }

    token = token
        .replaceAll(r'\"', '"')
        .replaceAll(r"\'", "'")
        .replaceAll(r'\\', r'\');

    if (token.isNotEmpty) {
      tokens.add(token);
    }
  }
  return tokens;
}

/// Service for launching games with JS play script support
class GameLauncherService {
  final JsScriptExecutorService _jsExecutor;
  final GameSessionTrackingService? _sessionTracker;
  GameRepository _repository;

  /// Track assigned game keys for cleanup when games stop
  final Map<String, int> _assignedGameKeys = <String, int>{};

  /// Server info resolved before the play script runs (fast-path cache).
  GameServerInfo? _pendingServerInfo;

  /// The game's API id for the currently-executing play script.
  String? _pendingGameId;

  String? _pendingSteamAppId;
  bool _pendingSteamLaunchInvoked = false;

  /// The game name for the currently-executing play script (used in dialog).
  String? _pendingGameName;

  /// Whether the current play script should wait for a server before continuing.
  bool? _pendingWaitForServer;

  /// Optional UI callback set by the presentation layer to show a booting
  /// dialog when getOrStartServer() is called from a JS play script.
  /// Receives the server future and game name; returns null if cancelled.
  Future<GameServerInfo?> Function(
    Future<GameServerInfo> future,
    String gameName,
  )?
  _bootingDialogCallback;
  final UmuLauncherService _umuLauncherService = UmuLauncherService();

  GameLauncherService(
    this._jsExecutor, {
    this._sessionTracker,
    GameRepository? repository,
  }) : _repository = repository ?? _createDummyRepository() {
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
    final api = newRepository is GameRepositoryImpl
        ? newRepository.apiDataSource
        : null;
    _sessionTracker?.updateConnection(
      baseUrl: api?.baseUrl ?? 'http://offline',
      webSocketService: api?.webSocketService,
    );
  }

  /// Get the session tracker (null if not available)
  GameSessionTrackingService? get sessionTracker => _sessionTracker;

  /// Register (or clear) the UI callback that shows the server booting dialog.
  /// Call with null to deregister.
  void setBootingDialogCallback(
    Future<GameServerInfo?> Function(
      Future<GameServerInfo> future,
      String gameName,
    )?
    callback,
  ) {
    _bootingDialogCallback = callback;
  }

  /// Set up JS-to-Dart callbacks
  void _setupCallbacks() {
    // Register the 'run' callback that JS scripts can call
    _jsExecutor.registerCallback('run', _handleRunCommand);

    // Register error notification callback
    _jsExecutor.registerCallback('notifyError', _handleErrorNotification);

    // Register getOrStartServer — JS play scripts can call this to start a
    // dedicated game server before connecting.  Returns JSON with server info.
    _jsExecutor.registerCallback('getOrStartServer', _handleGetOrStartServer);
  }

  /// Handle getOrStartServer calls from JS play scripts.
  /// Returns a JSON string: { ipAddress, serverPort, maxPlayers, gameId, status }
  Future<String> _handleGetOrStartServer(Map<String, dynamic> args) async {
    final shouldWaitForServer = args['waitForServer'] == true;
    if (!shouldWaitForServer) {
      return json.encode({
        'ipAddress': '',
        'serverPort': 0,
        'maxPlayers': 0,
        'gameId': _pendingGameId ?? '',
        'status': 'skip_wait',
      });
    }

    // If the dialog-first path already resolved the server before the script
    // ran, return the cached result immediately — no network call needed.
    if (_pendingServerInfo != null) {
      final info = _pendingServerInfo!;
      return json.encode({
        'ipAddress': info.ipAddress,
        'serverPort': info.serverPort,
        'maxPlayers': info.maxPlayers,
        'gameId': info.gameId,
        'status': info.status,
      });
    }

    // No pre-resolved info — ask the API. Use the game ID stored by Dart
    // when the play script started; never depend on JS passing it back.
    if (_pendingGameId == null) {
      throw Exception('No gameId available — cannot start server.');
    }

    final apiDataSource = _repository is GameRepositoryImpl
        ? (_repository as GameRepositoryImpl).apiDataSource
        : null;
    if (apiDataSource == null) {
      // No agent connected — return an offline indicator so the play script
      // can detect the absence of a dedicated server and handle it gracefully
      // (e.g. skip multiplayer setup and launch in single-player / LAN mode).
      return json.encode({
        'ipAddress': '',
        'serverPort': 0,
        'maxPlayers': 0,
        'gameId': _pendingGameId ?? '',
        'status': 'no_agent',
      });
    }

    final apiFuture = apiDataSource.getOrStartServer(_pendingGameId!);

    // If the UI registered a dialog callback, show the booting animation.
    // Otherwise just await the future directly (e.g. headless / test contexts).
    final GameServerInfo info;
    final cb = _bootingDialogCallback;
    try {
      if (cb != null && _pendingGameName != null) {
        // Track the real error from apiFuture so we can surface it instead of
        // the generic "Server start cancelled." when the dialog closes with null.
        Object? serverError;
        final trackedFuture = apiFuture.catchError((Object e) {
          serverError = e;
          throw e;
        });

        final result = await cb(trackedFuture, _pendingGameName!);
        if (result == null) {
          if (serverError != null) throw serverError!;
          throw Exception('Server start cancelled.');
        }
        info = result;
      } else {
        info = await apiFuture;
      }
    } on GameServerOfflineException {
      // No agent is running for this game — return an offline indicator so the
      // play script can skip server-dependent steps and launch locally.
      return json.encode({
        'ipAddress': '',
        'serverPort': 0,
        'maxPlayers': 0,
        'gameId': _pendingGameId ?? '',
        'status': 'no_agent',
      });
    }

    return json.encode({
      'ipAddress': info.ipAddress,
      'serverPort': info.serverPort,
      'maxPlayers': info.maxPlayers,
      'gameId': info.gameId,
      'status': info.status,
    });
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
    print('=== JS called run() ===');

    final executable = args['executable'] as String?;
    final workingDir = args['workingDir'] as String?;
    final launchArgs = _extractLaunchArgs(args);

    final steamAppId = _pendingSteamAppId;
    if (steamAppId != null) {
      final uri = buildSteamLaunchUriFromArguments(
        gameId: steamAppId,
        launchArguments: launchArgs,
      );
      final launched = await launchUrl(uri);
      if (!launched) {
        throw Exception('Steam is not installed or cannot handle this link');
      }
      _pendingSteamLaunchInvoked = true;
      _sessionTracker?.refreshProcessTracking();
      return;
    }

    if (executable == null || executable.isEmpty) {
      throw Exception('executable is required for run command');
    }

    if (workingDir == null || workingDir.isEmpty) {
      throw Exception('workingDir is required for run command');
    }

    print('Launching executable: $executable');
    print('Working directory: $workingDir');
    if (launchArgs.isNotEmpty) {
      print('Launching with ${launchArgs.length} arguments');
    }

    await _runGameExecutable(
      exePath: executable,
      workingDirectory: workingDir,
      launchArguments: launchArgs,
      trackingGameId: _pendingGameId,
    );
  }

  List<String> _extractLaunchArgs(Map<String, dynamic> args) {
    final rawLaunchArgs = args['launchArgs'];
    if (rawLaunchArgs is List) {
      // Array is structured as [key, value, key, value, ...] where
      // 0-based even indices are keys/flags and odd indices are values.
      // Keys like "+set name" containing a space need tokenizing into separate
      // args, but values must be kept as-is so Process.start can quote them
      // correctly (e.g. a name with a space stays one argument).
      final items = rawLaunchArgs
          .where((item) => item != null)
          .map((item) => item.toString())
          .toList();
      if (args['literalLaunchArgs'] == true) return items;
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
  /// [serverInfo] carries resolved game-server connection details when the
  /// caller has already called `getOrStartServer` before dispatching this.
  Future<void> launchGame(
    Game game, {
    GameServerInfo? serverInfo,
    bool waitForServer = true,
  }) async {
    // External platform games are launched by their platform client.
    if (!game.isDownloadable) {
      if (game.platformType == 'steam') {
        if (game.playScript != null && game.playScript!.isNotEmpty) {
          await _executePlayScript(
            game,
            serverInfo: serverInfo,
            waitForServer: waitForServer,
          );
        } else {
          await _launchSteamGame(game);
        }
      } else {
        await _launchGameUrl(game);
      }
      return;
    }

    game = await _restoreInstallPath(game);

    // Downloadable games use scripts/direct executables. For custom games:
    // If game has a play script, execute it
    if (game.playScript != null && game.playScript!.isNotEmpty) {
      await _executePlayScript(
        game,
        serverInfo: serverInfo,
        waitForServer: waitForServer,
      );
    }
    // Fallback to direct exe launch if available
    else if (game.executable != null && game.installPath != null) {
      await _runGameExecutable(
        exePath: game.executable!,
        workingDirectory: game.installPath,
        trackingGameId: game.id,
      );
    } else {
      throw Exception(
        'Game ${game.name} has no play script or executable configured',
      );
    }

    // Session tracker will automatically detect the running process
    // No need to manually start tracking - it happens in the background
  }

  Future<Game> _restoreInstallPath(Game game) async {
    if (game.installPath?.isNotEmpty == true) return game;

    final installPath = await GameStorageService().getGameInstallPath(game.id);
    if (installPath == null || installPath.isEmpty) return game;
    return game.copyWith(installPath: installPath);
  }

  /// Join an already-running server using the game's dedicated join script.
  Future<void> joinServer(Game game, GameServerInfo serverInfo) async {
    final repository = _repository;
    final api = repository is GameRepositoryImpl
        ? repository.apiDataSource
        : null;
    final script = (api == null
        ? game.joinScript
        : await api.fetchGameJoinScript(game.id))?.trim();
    if (script == null || script.isEmpty) {
      throw Exception('No join script is configured for ${game.name}.');
    }
    if (game.isDownloadable) {
      game = await _restoreInstallPath(game);
      if (game.installPath?.isNotEmpty != true) {
        throw Exception('Install ${game.name} before joining a server.');
      }
    }
    if (serverInfo.requiresJoinLink) {
      final serverId = serverInfo.id;
      if (api == null || serverId == null) {
        throw Exception('Could not resolve the selected server’s join link.');
      }
      serverInfo = await api.fetchGameServerConnection(game.id, serverId);
    }

    await _executePlayScript(
      game.copyWith(playScript: script),
      serverInfo: serverInfo,
      waitForServer: false,
    );
  }

  /// Execute the game's stop script (JS) after the game has stopped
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

  /// Launch Steam with its AppID and optional game launch parameters.
  Future<void> _launchSteamGame(Game game) async {
    final gameId = game.gameID?.trim();
    if (gameId == null || gameId.isEmpty) {
      throw Exception('Missing game ID for ${game.type} game');
    }

    final uri = buildSteamLaunchUri(
      gameId: gameId,
      launchOptions: game.launchOptions,
    );
    final launched = await launchUrl(uri);
    if (!launched) {
      throw Exception('Steam is not installed or cannot handle this link');
    }
    _sessionTracker?.refreshProcessTracking();
  }

  /// Reject unsupported external platform types.
  Future<void> _launchGameUrl(Game game) async {
    throw Exception('Unknown game type: ${game.type}');
  }

  /// Execute the game's JS play script
  Future<void> _executePlayScript(
    Game game, {
    GameServerInfo? serverInfo,
    bool waitForServer = true,
  }) async {
    try {
      print('=== Executing play script for ${game.name} ===');

      // Cache server info and game ID so the JS getOrStartServer()
      // call is answered by Dart without any round-trip or JS-side validation.
      _pendingServerInfo = serverInfo;
      _pendingGameId = game.id;
      _pendingGameName = game.name;
      _pendingWaitForServer = waitForServer;
      _pendingSteamAppId = game.platformType == 'steam'
          ? game.gameID?.trim()
          : null;
      _pendingSteamLaunchInvoked = false;

      // Build context map for the script
      final context = await _buildGameContextMap(
        game,
        assignKeys: true,
        serverInfo: serverInfo,
      );
      print('Game context prepared for ${game.name}');

      // Execute using unified script execution
      print('Play script: ${game.playScript}');
      await _jsExecutor.executeScriptWithContext(game.playScript!, context);
      if (_pendingSteamAppId != null && !_pendingSteamLaunchInvoked) {
        await _launchSteamGame(game);
      }
      print('Play script executed successfully for ${game.name}');
    } catch (e, stackTrace) {
      print('Error executing play script for ${game.name}: $e');
      print('Play script:');
      print(game.playScript);
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Executing play script',
          'game': game.name,
          'script': game.playScript ?? '',
        }),
      );
      rethrow;
    } finally {
      _pendingServerInfo = null;
      _pendingGameId = null;
      _pendingGameName = null;
      _pendingWaitForServer = null;
      _pendingSteamAppId = null;
      _pendingSteamLaunchInvoked = false;
      _bootingDialogCallback = null;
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
        hint: Hint.withMap({
          'context': 'Executing stop script',
          'game': game.name,
          'script': game.stopScript ?? '',
        }),
      );
      rethrow;
    }
  }

  /// Build game context map for JS execution
  Future<Map<String, dynamic>> _buildGameContextMap(
    Game game, {
    bool assignKeys = true,
    GameServerInfo? serverInfo,
  }) async {
    final username = await _getCurrentUsername();

    final context = <String, dynamic>{
      'id': game.id,
      'name': game.name,
      'username': username,
      'installPath': game.installPath ?? '',
      'executable': game.executable ?? '',
      'type': game.type ?? '',
    };

    // Always declare server variables so the JS script can reference them freely.
    // They are populated here when Dart has already resolved them (path-1 dialog
    // flow), or left empty for the script to fill via await getOrStartServer().
    context['gameServerIp'] = serverInfo?.ipAddress ?? '';
    context['gameServerPort'] = serverInfo != null
        ? serverInfo.serverPort.toString()
        : '';
    context['gameServerMaxPlayers'] = serverInfo?.maxPlayers?.toString() ?? '';
    context['gameServerJoinLink'] = serverInfo?.joinLink ?? '';
    if (serverInfo != null) {
      print(
        '=== Injecting server info: ${serverInfo.ipAddress}:${serverInfo.serverPort} ===',
      );
    }

    // Always declare gameKey so the JS context variable is never undefined.
    // It will be overwritten below when a real key can be fetched.
    context['gameKey'] = '';

    // If game requires keys and we're in a launch context, fetch auto-assign key
    final apiDataSource = _repository is GameRepositoryImpl
        ? (_repository as GameRepositoryImpl).apiDataSource
        : null;
    if (game.needKeys == true && assignKeys && apiDataSource != null) {
      print(
        '=== Game ${game.name} requires key (needKeys: ${game.needKeys}), fetching auto-assign key ===',
      );
      try {
        final assignedGameKey = await apiDataSource.fetchAutoAssignKey(game.id);
        if (assignedGameKey != null) {
          context['gameKey'] = assignedGameKey.key;
          // Store the assigned key id for later cleanup
          _assignedGameKeys[game.id] = assignedGameKey.id;
          print(
            '=== Auto-assigned key for ${game.name}: ${assignedGameKey.key} (id: ${assignedGameKey.id}) ===',
          );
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
    String? trackingGameId,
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

      // .lnk files are resolved to their target executable first so we launch
      // and track the actual process, not the shortcut itself.
      final isShortcut = fullExePath.toLowerCase().endsWith('.lnk');
      var command = fullExePath;
      var args = List<String>.from(launchArguments);
      var workingDirForLaunch = finalWorkingDir;
      String? trackingExecutablePath;

      if (Platform.isWindows && isShortcut) {
        final shortcutInfo = await _resolveWindowsShortcut(fullExePath);
        if (shortcutInfo != null && shortcutInfo.targetPath.isNotEmpty) {
          trackingExecutablePath = shortcutInfo.targetPath;
          print('Resolved shortcut target: $trackingExecutablePath');
        } else {
          // Tracking may be less precise if target cannot be resolved.
          print('Could not resolve shortcut target, using explorer fallback.');
        }

        // Use shell launch for .lnk files. This preserves Windows shortcut
        // behavior (working directory, verbs, indirection) while tracking uses
        // the resolved target executable path above when available.
        command = 'explorer.exe';
        args = <String>[fullExePath];
        workingDirForLaunch = finalWorkingDir;
      } else {
        trackingExecutablePath = fullExePath;
      }

      // On Linux, wrap Windows executables with umu-run to launch via Proton.
      if (shouldLaunchWithUmu(command, isLinux: Platform.isLinux)) {
        final umuRun = await _umuLauncherService.ensureAvailable();
        args = [command, ...args];
        command = umuRun;
      }

      if (trackingGameId != null &&
          trackingGameId.isNotEmpty &&
          _sessionTracker != null &&
          trackingExecutablePath != null &&
          !trackingExecutablePath.toLowerCase().endsWith('.lnk')) {
        _sessionTracker.registerRuntimeExecutablePath(
          trackingGameId,
          trackingExecutablePath,
        );
      }

      await Process.start(
        command,
        args,
        workingDirectory: workingDirForLaunch,
        mode: command.toLowerCase() == 'explorer.exe'
            ? ProcessStartMode.normal
            : ProcessStartMode.detached,
      ).catchError((e) {
        throw Exception('Failed to start process: $e');
      });

      _sessionTracker?.refreshProcessTracking();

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

  /// Resolve a Windows .lnk file to target executable metadata.
  Future<_WindowsShortcutInfo?> _resolveWindowsShortcut(
    String shortcutPath,
  ) async {
    try {
      final normalizedShortcutPath = _normalizeShortcutPath(shortcutPath);
      if (normalizedShortcutPath.isEmpty) {
        return null;
      }
      final result = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'$s=New-Object -ComObject WScript.Shell; '
              r'$p=$env:LAN_NEXUS_SHORTCUT_PATH; if ([string]::IsNullOrWhiteSpace($p)) { throw "Missing shortcut path" }; '
              r'$p=$p.Trim(); if ($p.Length -ge 2 -and [int][char]$p[0] -eq 34 -and [int][char]$p[$p.Length-1] -eq 34) { $p = $p.Substring(1, $p.Length - 2) }; '
              r'$sc=$s.CreateShortcut($p); '
              r'[pscustomobject]@{targetPath=$sc.TargetPath;arguments=$sc.Arguments;workingDirectory=$sc.WorkingDirectory} '
              r'| ConvertTo-Json -Compress',
        ],
        runInShell: false,
        environment: {'LAN_NEXUS_SHORTCUT_PATH': normalizedShortcutPath},
      );

      if (result.exitCode != 0) {
        return null;
      }

      final raw = result.stdout.toString().trim();
      if (raw.isEmpty) {
        return null;
      }

      final decoded = json.decode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      final targetPath = (decoded['targetPath'] as String? ?? '').trim();
      if (targetPath.isEmpty) {
        return null;
      }

      final arguments = (decoded['arguments'] as String? ?? '').trim();
      final workingDirectory = (decoded['workingDirectory'] as String?)?.trim();

      return _WindowsShortcutInfo(
        targetPath: targetPath,
        arguments: arguments,
        workingDirectory: (workingDirectory == null || workingDirectory.isEmpty)
            ? null
            : workingDirectory,
      );
    } catch (_) {
      return null;
    }
  }

  String _normalizeShortcutPath(String shortcutPath) {
    var path = shortcutPath.trim();
    if (path.length >= 2 && path.startsWith('"') && path.endsWith('"')) {
      path = path.substring(1, path.length - 1);
    }
    return path;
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
    _jsExecutor.unregisterCallback('getOrStartServer');
    _sessionTracker?.dispose();
  }
}

/// Dummy repository implementation for cases where no repository is provided
class _DummyGameRepository implements GameRepository {
  @override
  Future<List<Game>> getGames({
    bool fetchFromApi = true,
    bool offlineMode = false,
    bool installedOnly = false,
  }) async => [];

  @override
  Future<Game?> getGameById(String id, {bool fetchFromApi = true}) async =>
      null;

  @override
  Future<void> addGame(Game game) async {}

  @override
  Future<void> removeGame(String id) async {}

  @override
  Future<void> updateLastPlayed(String id) async {}
}

class _WindowsShortcutInfo {
  final String targetPath;
  final String arguments;
  final String? workingDirectory;

  const _WindowsShortcutInfo({
    required this.targetPath,
    required this.arguments,
    this.workingDirectory,
  });
}
