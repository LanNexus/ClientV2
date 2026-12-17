import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/utils/game_launch_link.dart';
import '../../domain/entities/game.dart';
import 'auth_service.dart';
import 'app_settings_service.dart';
import 'discord_game_presence_service.dart';
import 'game_run_tracking_service.dart';
import 'game_process_identity.dart';
import 'game_websocket_service.dart';
import 'game_server_membership_service.dart';
import 'steam_game_tracking_service.dart';

/// Represents an active game session being tracked
class GameSession {
  final String gameId;
  final String gameName;
  final String? gameIconUrl;
  final int pid;
  final DateTime startTime;
  final List<String> executableNames;
  final String runId;
  final String processStart;
  Timer? monitorTimer;
  bool hasEnded;

  GameSession({
    required this.gameId,
    required this.gameName,
    this.gameIconUrl,
    required this.pid,
    required this.startTime,
    required this.executableNames,
    required this.runId,
    required this.processStart,
    this.hasEnded = false,
  });
}

/// Service for tracking game sessions and communicating with the API
class GameSessionTrackingService {
  String baseUrl;
  GameRunTrackingService? _reporter;
  GameWebSocketService? _webSocketService;
  GameServerMembershipService? _serverMembership;
  String? _watchedGameId;
  final Set<String> _reportedRuns = {};
  int _monitorGeneration = 0;
  bool _disposed = false;
  bool _checkingProcesses = false;
  final SteamGameTrackingService _steamTracker = SteamGameTrackingService();
  final Future<void> Function(Game game)? onGameStopped;
  final DiscordGamePresenceService _discordPresence;
  final bool _ownsDiscordPresence;
  final String? Function()? _serverName;
  Future<List<int>> Function(String gameId)? _fetchGameServerIds;
  final Future<String> Function() _currentUsername;

  // Map of game ID to active sessions
  final Map<String, GameSession> _activeSessions = {};

  // List of all games to monitor
  List<Game> _gamesLibrary = [];

  // Timer for continuous process monitoring
  Timer? _processMonitorTimer;

  // Fast checking mode (used after play/stop for immediate feedback)
  bool _fastCheckMode = false;
  Timer? _fastCheckTimer;

  // Map of executable name (lowercase) to list of games (multiple games can share the same exe name)
  final Map<String, List<Game>> _executableToGameMap = {};

  // Runtime executable names detected during launch (for example, when a
  // shortcut resolves to a different target executable name).
  final Map<String, Set<String>> _runtimeExecutableNamesByGameId = {};

  // Runtime directories detected during launch (e.g. shortcut target folders).
  // These are treated as trusted roots for matching all related processes.
  final Map<String, Set<String>> _runtimeKnownDirsByGameId = {};

  GameSessionTrackingService({
    required this.baseUrl,
    GameWebSocketService? webSocketService,
    this.onGameStopped,
    DiscordGamePresenceService? discordPresence,
    String? Function()? serverName,
    Future<List<int>> Function(String gameId)? fetchGameServerIds,
    Future<String> Function()? currentUsername,
  }) : _discordPresence = discordPresence ?? DiscordGamePresenceService(),
       _ownsDiscordPresence = discordPresence == null,
       _serverName = serverName,
       _currentUsername = currentUsername ?? _readConfiguredUsername {
    updateConnection(
      baseUrl: baseUrl,
      webSocketService: webSocketService,
      fetchGameServerIds: fetchGameServerIds,
    );
  }

  static Future<String> _readConfiguredUsername() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('user_name')?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  void updateConnection({
    required String baseUrl,
    required GameWebSocketService? webSocketService,
    Future<List<int>> Function(String gameId)? fetchGameServerIds,
  }) {
    if (_disposed) throw StateError('Game session tracking has been disposed');
    _fetchGameServerIds = fetchGameServerIds;
    if (this.baseUrl == baseUrl &&
        identical(_webSocketService, webSocketService)) {
      return;
    }
    ++_monitorGeneration;
    final oldReporter = _reporter;
    if (oldReporter != null) unawaited(oldReporter.dispose());
    final oldMembership = _serverMembership;
    _serverMembership = null;
    _watchedGameId = null;
    if (oldMembership != null) unawaited(oldMembership.dispose());
    this.baseUrl = baseUrl;
    _webSocketService = webSocketService;
    _reporter = null;
    _reportedRuns.clear();
    _gamesLibrary = [];
    _executableToGameMap.clear();
    _syncDiscordPresence();
    if (webSocketService != null) {
      _serverMembership = GameServerMembershipService(
        socket: webSocketService,
        onChanged: (_) => _syncDiscordPresence(),
        fetchServerIds: _fetchGameServerIds,
      );
      final auth = AuthService();
      _reporter = GameRunTrackingService(
        socket: webSocketService,
        trackingEnabled: AppSettingsService().getStatsTracking,
        ownerId: () => auth.activeOrigin == AuthService.canonicalOrigin(baseUrl)
            ? auth.currentUser?.id
            : null,
      );
    }
  }

  bool get isJoinedGameServer => _serverMembership?.joined ?? false;

  void watchJoinedGameServer(String gameId, int serverId, String username) {
    _watchedGameId = gameId;
    _serverMembership?.watch(
      gameId: gameId,
      serverId: serverId,
      username: username,
    );
  }

  void clearJoinedGameServer() {
    _watchedGameId = null;
    _serverMembership?.clear();
  }

  /// Detect which server the player joins in game (after pressing Play) by
  /// watching the player lists of every running server for the active game.
  void _maybeWatchForInGameJoin(String gameId) {
    if (_disposed ||
        _serverMembership == null ||
        _fetchGameServerIds == null ||
        _watchedGameId != null) {
      return;
    }
    unawaited(_watchForInGameJoin(gameId));
  }

  Future<void> _watchForInGameJoin(String gameId) async {
    final membership = _serverMembership;
    if (membership == null) return;
    final username = (await _currentUsername()).trim();
    if (_disposed || username.isEmpty) return;
    // An explicit Join Server watch always takes precedence.
    if (_watchedGameId != null) return;
    if (!_activeSessions.containsKey(gameId)) return;
    if (membership.autoDetecting && membership.gameId == gameId) return;
    membership.watchGame(gameId: gameId, username: username);
  }

  /// Start continuous monitoring of all games
  /// Call this with your game library to enable automatic tracking
  void startMonitoring(List<Game> games) {
    if (_disposed) throw StateError('Game session tracking has been disposed');
    _gamesLibrary = games;
    _buildExecutableMap();
    _syncDiscordPresence();
    final gameIds = games.map((game) => game.id).toSet();
    for (final session in _activeSessions.values) {
      if (gameIds.contains(session.gameId)) _reportRun(session);
    }

    // Prime runtime mappings from configured .lnk files so cold-start
    // detection (app starts after game) can still match target executables.
    unawaited(_primeRuntimePathsFromConfiguredShortcuts());

    // Cancel existing timer if any
    _processMonitorTimer?.cancel();

    // Start monitoring with normal 2-second interval
    _startNormalMonitoring();

    // Do initial check immediately
    _checkForRunningGames();
  }

  /// Start normal 2-second interval monitoring
  void _startNormalMonitoring() {
    _processMonitorTimer?.cancel();
    _processMonitorTimer = Timer.periodic(const Duration(seconds: 2), (
      timer,
    ) async {
      await _checkForRunningGames();
    });
  }

  /// Enable fast checking mode (500ms) for 10 seconds after play/stop actions
  void _enableFastCheckMode() {
    if (_fastCheckMode) return; // Already in fast mode

    _fastCheckMode = true;

    // Switch to fast checking (500ms interval)
    _processMonitorTimer?.cancel();
    _processMonitorTimer = Timer.periodic(const Duration(milliseconds: 500), (
      timer,
    ) async {
      await _checkForRunningGames();
    });

    // Return to normal speed after 10 seconds
    _fastCheckTimer?.cancel();
    _fastCheckTimer = Timer(const Duration(seconds: 10), () {
      _fastCheckMode = false;
      _startNormalMonitoring();
    });
  }

  /// Build a map of executable names to games for quick lookup
  void _buildExecutableMap() {
    _executableToGameMap.clear();

    for (final game in _gamesLibrary) {
      final executableNames = _getExecutableNames(game);
      for (final exeName in executableNames) {
        _executableToGameMap
            .putIfAbsent(exeName.toLowerCase(), () => [])
            .add(game);
      }
    }
  }

  /// Register an executable path that was actually launched at runtime.
  /// This improves process detection when the configured executable is a
  /// shortcut (.lnk) whose target process has a different name.
  void registerRuntimeExecutablePath(
    String gameId,
    String executablePath, {
    bool rebuildMap = true,
  }) {
    final exeName = _extractExecutableName(executablePath).toLowerCase();
    if (exeName.isEmpty) return;

    final normalized = exeName.endsWith('.exe')
        ? exeName
        : Platform.isWindows
        ? '$exeName.exe'
        : exeName;
    _runtimeExecutableNamesByGameId
        .putIfAbsent(gameId, () => <String>{})
        .add(normalized);

    // Also register the target directory as a trusted root so helper
    // processes under the same folder tree can be matched.
    final normalizedPath = p.normalize(executablePath).trim();
    if (normalizedPath.isNotEmpty) {
      final dir = File(normalizedPath).parent.path.toLowerCase();
      if (dir.isNotEmpty) {
        _runtimeKnownDirsByGameId
            .putIfAbsent(gameId, () => <String>{})
            .add(dir);
      }
    }

    // Rebuild so future scans include the runtime-discovered executable name.
    if (rebuildMap) {
      _buildExecutableMap();
    }
  }

  Future<void> _primeRuntimePathsFromConfiguredShortcuts() async {
    final generation = _monitorGeneration;
    if (!Platform.isWindows) {
      return;
    }

    var changed = false;
    for (final game in _gamesLibrary) {
      final shortcuts = _getConfiguredShortcutPaths(game);
      for (final shortcutPath in shortcuts) {
        final target = await _resolveWindowsShortcutTarget(shortcutPath);
        if (generation != _monitorGeneration) return;
        if (target != null && target.isNotEmpty) {
          registerRuntimeExecutablePath(game.id, target, rebuildMap: false);
          changed = true;
        }
      }
    }

    if (changed) {
      _buildExecutableMap();
      // Re-run detection once primed so already-running games are picked up.
      await _checkForRunningGames();
    }
  }

  List<String> _getConfiguredShortcutPaths(Game game) {
    final rawPaths = <String>[];

    if (game.executable != null &&
        game.executable!.trim().toLowerCase().endsWith('.lnk')) {
      rawPaths.add(game.executable!.trim());
    }

    if (game.executables != null && game.executables!.isNotEmpty) {
      for (final exe in game.executables!) {
        if (exe.trim().toLowerCase().endsWith('.lnk')) {
          rawPaths.add(exe.trim());
        }
      }
    }

    final seen = <String>{};
    final resolved = <String>[];
    for (final path in rawPaths) {
      final absolutePath = p.isAbsolute(path)
          ? path
          : (game.installPath != null && game.installPath!.trim().isNotEmpty)
          ? p.join(game.installPath!, path)
          : path;
      final normalized = absolutePath.replaceAll('/', '\\').toLowerCase();
      if (seen.add(normalized)) {
        resolved.add(absolutePath);
      }
    }

    return resolved;
  }

  Future<String?> _resolveWindowsShortcutTarget(String shortcutPath) async {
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
              r'[pscustomobject]@{targetPath=$sc.TargetPath} | ConvertTo-Json -Compress',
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
      return targetPath.isEmpty ? null : targetPath;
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

  bool _isRuntimeExecutableMatch(String gameId, String processName) {
    final names = _runtimeExecutableNamesByGameId[gameId];
    if (names == null || names.isEmpty) {
      return false;
    }

    final normalized = processName.toLowerCase();
    return names.any((name) => name.toLowerCase() == normalized);
  }

  List<String> _getKnownInstallDirs(Game game) {
    final dirs = <String>[];

    if (game.installPath != null && game.installPath!.trim().isNotEmpty) {
      dirs.add(game.installPath!.trim());
    }

    final runtimeDirs = _runtimeKnownDirsByGameId[game.id];
    if (runtimeDirs != null) {
      dirs.addAll(runtimeDirs);
    }

    // Normalize + dedupe while preserving insertion order.
    final seen = <String>{};
    final normalized = <String>[];
    for (final dir in dirs) {
      final n = dir
          .toLowerCase()
          .replaceAll('/', Platform.isWindows ? '\\' : '/')
          .trim();
      if (n.isNotEmpty && seen.add(n)) {
        normalized.add(n);
      }
    }

    return normalized;
  }

  int _directoryMatchScore(String? processPath, List<String> knownDirs) {
    if (processPath == null || processPath.isEmpty || knownDirs.isEmpty) {
      return 0;
    }

    final proc = processPath.toLowerCase().replaceAll(
      Platform.isWindows ? '/' : '\\',
      Platform.isWindows ? '\\' : '/',
    );
    var best = 0;

    for (var dir in knownDirs) {
      dir = dir.toLowerCase().replaceAll(
        Platform.isWindows ? '/' : '\\',
        Platform.isWindows ? '\\' : '/',
      );
      if (!dir.endsWith(Platform.pathSeparator)) {
        dir = '$dir${Platform.pathSeparator}';
      }
      if (proc.startsWith(dir) && dir.length > best) {
        best = dir.length;
      }
    }

    return best;
  }

  bool _matchesKnownDirs(String? processPath, List<String> knownDirs) {
    if (knownDirs.isEmpty) return true;
    if (processPath == null || processPath.isEmpty) return true;
    return _directoryMatchScore(processPath, knownDirs) > 0;
  }

  bool _isSteamLayoutPath(String? processPath) {
    if (processPath == null || processPath.isEmpty) {
      return false;
    }

    final normalized = processPath.toLowerCase().replaceAll('/', '\\');
    return normalized.contains('\\steamapps\\common\\') ||
        normalized.contains('\\steam\\steamapps\\');
  }

  bool _matchesProcessPathForGame(
    Game game,
    String? processPath,
    List<String> knownDirs,
  ) {
    if (_matchesKnownDirs(processPath, knownDirs)) {
      return true;
    }

    // Steam games often live outside our managed install paths. If no known
    // directories matched, allow Steam-standard library layouts.
    if ((game.type ?? '').toLowerCase() == 'steam') {
      return _isSteamLayoutPath(processPath);
    }

    return false;
  }

  /// Check all running processes and start tracking if we find a match
  Future<void> _checkForRunningGames() async {
    if (_disposed ||
        _checkingProcesses ||
        !Platform.isWindows && !Platform.isLinux) {
      return;
    }
    _checkingProcesses = true;
    final generation = _monitorGeneration;

    try {
      try {
        final steamRuns = await _steamTracker.runningGames(_gamesLibrary);
        if (generation != _monitorGeneration) return;
        for (final game in _gamesLibrary) {
          final pid = steamRuns[game.id];
          if (pid != null) await _autoStartTracking(game, pid);
        }
      } catch (error) {
        debugPrint(
          'Steam process discovery failed; configured executable monitoring will continue: $error',
        );
      }
      if (generation != _monitorGeneration) return;
      // Get all running processes
      if (Platform.isLinux) {
        final processes = await _linuxProcessSnapshot();
        if (generation != _monitorGeneration) return;
        for (final game in _gamesLibrary) {
          if (_activeSessions.containsKey(game.id)) continue;
          final pid = await _findProcessPidLinux(
            _getExecutableNames(game),
            knownDirs: _getKnownInstallDirs(game),
            allowSteamLayout: (game.type ?? '').toLowerCase() == 'steam',
            allowInstallPathMismatch:
                (_runtimeExecutableNamesByGameId[game.id]?.isNotEmpty ?? false),
            processes: processes,
          );
          if (generation != _monitorGeneration) return;
          if (pid != null) await _autoStartTracking(game, pid);
        }
        return;
      }

      final result = await Process.run('tasklist', [
        '/FO',
        'CSV',
        '/NH',
      ], runInShell: false);
      if (generation != _monitorGeneration) return;

      if (result.exitCode != 0) return;

      final output = result.stdout.toString();
      final lines = output.split('\n');

      for (final line in lines) {
        if (line.trim().isEmpty) continue;

        final parts = _parseCSVLine(line);
        if (parts.length < 2) continue;

        final processName = parts[0].toLowerCase();
        final pidString = parts[1];

        // Check if this process matches any game
        final candidates = _executableToGameMap[processName];
        if (candidates != null && candidates.isNotEmpty) {
          try {
            final pid = int.parse(pidString);
            final processPath = await _getProcessPath(pid);
            if (generation != _monitorGeneration) return;
            // Prefer a path-validated candidate first.
            // If none match, allow runtime-registered executable matches
            // (e.g. launches through shortcuts that target a different folder).
            Game? game;
            var enforceInstallPathCheck = true;
            var bestScore = 0;

            for (final candidate in candidates) {
              final score = _directoryMatchScore(
                processPath,
                _getKnownInstallDirs(candidate),
              );
              if (score > bestScore) {
                bestScore = score;
                game = candidate;
              }
            }

            if (game == null) {
              for (final candidate in candidates) {
                if (_isRuntimeExecutableMatch(candidate.id, processName)) {
                  game = candidate;
                  enforceInstallPathCheck = false;
                  break;
                }
              }
            }

            game ??= candidates.first;

            if (!_activeSessions.containsKey(game.id)) {
              final knownDirs = _getKnownInstallDirs(game);
              if (enforceInstallPathCheck &&
                  !_matchesProcessPathForGame(game, processPath, knownDirs)) {
                print(
                  'Skipping $processName (PID $pid): path "$processPath" '
                  'did not match known game directories: $knownDirs',
                );
                continue;
              }
              await _autoStartTracking(game, pid);
            }
          } catch (e) {
            print('Failed to parse PID: $pidString');
          }
        }
      }
    } catch (e) {
      print('Error checking for running games: $e');
    } finally {
      _checkingProcesses = false;
    }
  }

  /// Automatically start tracking a game that was detected running
  Future<void> _autoStartTracking(Game game, int pid) async {
    if (_disposed || _activeSessions.containsKey(game.id)) return;
    final generation = _monitorGeneration;
    final processStart = await readGameProcessStart(pid);
    if (processStart == null) return;
    final runId = await GameProcessIdentity.runId(
      pid: pid,
      processStart: processStart,
      gameId: game.id,
      serverOrigin: AuthService.canonicalOrigin(baseUrl),
      ownerId: AuthService().currentUser?.id,
    );
    if (_disposed ||
        generation != _monitorGeneration ||
        _activeSessions.containsKey(game.id)) {
      return;
    }

    print('Auto-detected running game: ${game.name} with PID: $pid');

    final executableNames = _getExecutableNames(game);

    // Create session
    final session = GameSession(
      gameId: game.id,
      gameName: game.name,
      gameIconUrl: game.icon,
      pid: pid,
      startTime: DateTime.now(),
      executableNames: executableNames,
      runId: runId,
      processStart: processStart,
    );

    _activeSessions[game.id] = session;
    _syncDiscordPresence();
    _maybeWatchForInGameJoin(session.gameId);

    _reportRun(session);

    // Start monitoring the process every 2 seconds
    _startProcessMonitoring(session);
  }

  void _reportRun(GameSession session) {
    if (_reporter != null &&
        !session.hasEnded &&
        _reportedRuns.add(session.runId)) {
      _reporter!.startRun(runId: session.runId, gameId: session.gameId);
    }
  }

  /// Manually start tracking a game session (legacy method, prefer startMonitoring)
  /// Returns the PID of the game process, or null if not found
  Future<int?> startTrackingGame(Game game) async {
    if (_disposed) throw StateError('Game session tracking has been disposed');
    final generation = _monitorGeneration;
    // Get list of executable names to monitor
    final executableNames = _getExecutableNames(game);
    if (executableNames.isEmpty) {
      print('Cannot track game ${game.name}: no executables specified');
      return null;
    }

    // Find the PID of the game process
    final hasRuntimeOverrides =
        (_runtimeExecutableNamesByGameId[game.id]?.isNotEmpty ?? false);
    final knownDirs = _getKnownInstallDirs(game);
    final pid = await _findProcessPid(
      executableNames,
      knownDirs: knownDirs,
      allowSteamLayout: (game.type ?? '').toLowerCase() == 'steam',
      allowInstallPathMismatch: hasRuntimeOverrides,
    );
    if (generation != _monitorGeneration) return null;
    if (pid == null) {
      print('Cannot find process for game ${game.name}');
      return null;
    }

    print('Found process for ${game.name} with PID: $pid');

    // Use auto-start tracking which handles everything
    await _autoStartTracking(game, pid);

    // Enable fast checking for immediate UI update
    _enableFastCheckMode();

    return pid;
  }

  /// Get list of executable names from the game
  List<String> _getExecutableNames(Game game) {
    final names = <String>[];

    void addProcessName(String rawPath) {
      final exeName = _extractExecutableName(rawPath).trim();
      if (exeName.isEmpty) {
        return;
      }

      final lower = exeName.toLowerCase();
      // Shortcuts are not process image names; they are resolved separately
      // and their real target executables are registered at runtime.
      if (lower.endsWith('.lnk')) {
        return;
      }

      final normalized = lower.endsWith('.exe') ? exeName : '$exeName.exe';
      final platformName = Platform.isWindows ? normalized : exeName;
      if (!names.any(
        (existing) => existing.toLowerCase() == platformName.toLowerCase(),
      )) {
        names.add(platformName);
      }
    }

    // Add executables list if available
    if (game.executables != null && game.executables!.isNotEmpty) {
      for (final exe in game.executables!) {
        addProcessName(exe);
      }
    }

    // Add main executable if available and not already in list
    if (game.executable != null && game.executable!.isNotEmpty) {
      addProcessName(game.executable!);
    }

    // Include runtime-discovered executable names for this game.
    final runtimeNames = _runtimeExecutableNamesByGameId[game.id];
    if (runtimeNames != null) {
      for (final runtimeName in runtimeNames) {
        addProcessName(runtimeName);
      }
    }

    return names;
  }

  /// Extract just the executable name from a path (handles both / and \)
  String _extractExecutableName(String path) {
    // Handle both forward and back slashes
    var name = path.replaceAll('\\', '/').split('/').last;
    return name;
  }

  /// Find the PID of a process by executable name using win32 API
  Future<int?> _findProcessPid(
    List<String> executableNames, {
    List<String> knownDirs = const [],
    bool allowSteamLayout = false,
    bool allowInstallPathMismatch = false,
  }) async {
    if (Platform.isLinux) {
      return _findProcessPidLinux(
        executableNames,
        knownDirs: knownDirs,
        allowSteamLayout: allowSteamLayout,
        allowInstallPathMismatch: allowInstallPathMismatch,
      );
    }

    if (!Platform.isWindows) return null;

    return await _findProcessPidWin32(
      executableNames,
      knownDirs: knownDirs,
      allowSteamLayout: allowSteamLayout,
      allowInstallPathMismatch: allowInstallPathMismatch,
    );
  }

  /// Use tasklist command to find process PID
  Future<int?> _findProcessPidWin32(
    List<String> executableNames, {
    List<String> knownDirs = const [],
    bool allowSteamLayout = false,
    bool allowInstallPathMismatch = false,
  }) async {
    try {
      // Use tasklist with CSV format for easier parsing
      final result = await Process.run('tasklist', [
        '/FO',
        'CSV',
        '/NH',
      ], runInShell: false);

      if (result.exitCode != 0) {
        print('Failed to run tasklist command');
        return null;
      }

      // Parse CSV output
      final output = result.stdout.toString();
      final lines = output.split('\n');

      for (final line in lines) {
        if (line.trim().isEmpty) continue;

        // CSV format: "imagename","pid","sessionname","session#","memusage"
        // Parse CSV - simple approach for quoted values
        final parts = _parseCSVLine(line);
        if (parts.length < 2) continue;

        final processName = parts[0].toLowerCase();
        final pidString = parts[1];

        // Check if this process matches any of our executables
        for (final targetName in executableNames) {
          if (processName == targetName.toLowerCase()) {
            try {
              final pid = int.parse(pidString);
              // Verify the process is from the installed game location
              final processPath = await _getProcessPath(pid);
              final matchesKnownDirs = _matchesKnownDirs(
                processPath,
                knownDirs,
              );
              final matchesSteamLayout =
                  allowSteamLayout && _isSteamLayoutPath(processPath);
              if (!allowInstallPathMismatch &&
                  !matchesKnownDirs &&
                  !matchesSteamLayout) {
                print(
                  'Skipping $processName (PID $pid): path "$processPath" '
                  'did not match known directories: $knownDirs',
                );
                continue;
              }
              print(
                'Found process $processName with PID: $pid (path verified against known directories)',
              );
              return pid;
            } catch (e) {
              print('Failed to parse PID: $pidString');
            }
          }
        }
      }

      print('Process not found for executables: $executableNames');
      return null;
    } catch (e) {
      print('Error finding process PID: $e');
      return null;
    }
  }

  /// Get the full executable path of a process by PID using PowerShell/WMI.
  Future<int?> _findProcessPidLinux(
    List<String> executableNames, {
    List<String> knownDirs = const [],
    bool allowSteamLayout = false,
    bool allowInstallPathMismatch = false,
    List<_LinuxProcessSnapshot>? processes,
  }) async {
    final targets = executableNames.map((name) => name.toLowerCase()).toSet();
    if (targets.isEmpty) return null;

    try {
      for (final process in processes ?? await _linuxProcessSnapshot()) {
        final pid = process.pid;
        try {
          final arguments = process.arguments;
          final executableCandidates = arguments
              .map(
                (argument) => argument
                    .replaceAll('\\', '/')
                    .split('/')
                    .last
                    .toLowerCase(),
              )
              .toList();
          final processPath = await _getProcessPath(pid);
          final processName = processPath == null
              ? ''
              : processPath.replaceAll('\\', '/').split('/').last.toLowerCase();
          if (!executableCandidates.any(targets.contains) &&
              !targets.contains(processName)) {
            continue;
          }

          final launchPath = arguments.firstWhere(
            (argument) => targets.contains(
              argument.replaceAll('\\', '/').split('/').last.toLowerCase(),
            ),
            orElse: () => processPath ?? '',
          );
          final matchesKnownDirs =
              _matchesKnownDirs(launchPath, knownDirs) ||
              _matchesKnownDirs(processPath, knownDirs);
          final steamPath =
              _isSteamLayoutPath(launchPath) || _isSteamLayoutPath(processPath);
          if (!allowInstallPathMismatch &&
              !matchesKnownDirs &&
              !(allowSteamLayout && steamPath)) {
            continue;
          }
          return pid;
        } on FileSystemException {
          // Processes can exit while /proc is being inspected.
        }
      }
    } catch (error) {
      debugPrint('Error finding game PID on Linux: $error');
    }
    return null;
  }

  Future<List<_LinuxProcessSnapshot>> _linuxProcessSnapshot() async {
    final processes = <_LinuxProcessSnapshot>[];
    try {
      for (final entry in Directory('/proc').listSync()) {
        if (entry is! Directory) continue;
        final pid = int.tryParse(p.basename(entry.path));
        if (pid == null) continue;
        try {
          final commandLine = await File('${entry.path}/cmdline').readAsBytes();
          if (commandLine.isEmpty) continue;
          final arguments = utf8
              .decode(commandLine, allowMalformed: true)
              .split('\u0000')
              .where((argument) => argument.isNotEmpty)
              .toList();
          if (arguments.isNotEmpty) {
            processes.add(_LinuxProcessSnapshot(pid, arguments));
          }
        } on FileSystemException {
          // The process exited while its command line was read.
        }
      }
    } catch (error) {
      debugPrint('Could not take Linux process snapshot: $error');
    }
    return processes;
  }

  /// Get the full executable path of a process by PID using OS process APIs.
  /// Returns null if the path cannot be determined.
  Future<String?> _getProcessPath(int pid) async {
    try {
      if (Platform.isLinux) {
        return await Link('/proc/$pid/exe').resolveSymbolicLinks();
      }
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '(Get-CimInstance Win32_Process -Filter "ProcessId=$pid").ExecutablePath',
      ], runInShell: false);
      final path = result.stdout.toString().trim();
      return path.isEmpty ? null : path;
    } on FileSystemException catch (error) {
      if (!Platform.isLinux) {
        print('Could not get process path for PID $pid: $error');
      }
      return null;
    } catch (e) {
      print('Could not get process path for PID $pid: $e');
      return null;
    }
  }

  /// Parse a CSV line with quoted values
  List<String> _parseCSVLine(String line) {
    final parts = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final char = line[i];

      if (char == '"') {
        inQuotes = !inQuotes;
      } else if (char == ',' && !inQuotes) {
        parts.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }

    // Add last part
    if (buffer.isNotEmpty) {
      parts.add(buffer.toString().trim());
    }

    return parts;
  }

  /// Start monitoring a game session
  void _startProcessMonitoring(GameSession session) {
    session.monitorTimer = Timer.periodic(const Duration(seconds: 2), (
      timer,
    ) async {
      if (session.hasEnded) {
        timer.cancel();
        return;
      }

      try {
        final processStart = await readGameProcessStart(session.pid);
        if (_disposed || session.hasEnded) return;
        if (processStart != session.processStart) {
          print('Game process ${session.pid} has ended');
          await _endSession(session);
        }
      } catch (error) {
        debugPrint(
          'Could not verify game process ${session.pid}; monitoring will retry: $error',
        );
      }
    });
  }

  /// End a game session
  Future<void> _endSession(GameSession session) async {
    if (session.hasEnded) {
      return;
    }

    session.hasEnded = true;

    // Cancel timers
    session.monitorTimer?.cancel();
    _reporter?.stopRun(session.runId);
    _reportedRuns.remove(session.runId);

    // Remove from active sessions
    _activeSessions.remove(session.gameId);
    if (_watchedGameId == session.gameId ||
        ((_serverMembership?.autoDetecting ?? false) &&
            _serverMembership?.gameId == session.gameId)) {
      clearJoinedGameServer();
    }
    final remaining = _activeSessions.values.lastOrNull;
    if (remaining != null && _watchedGameId == null) {
      _maybeWatchForInGameJoin(remaining.gameId);
    }
    _syncDiscordPresence();

    // Fire the stop script asynchronously so a slow script cannot delay the
    // stop button or keep the UI showing the game as running.
    if (onGameStopped != null) {
      Game? game;
      for (final g in _gamesLibrary) {
        if (g.id == session.gameId || g.gameID == session.gameId) {
          game = g;
          break;
        }
      }
      if (game != null) unawaited(_runStoppedCallback(game));
    }
  }

  void _syncDiscordPresence() {
    final remaining = _activeSessions.values.lastOrNull;
    final game = remaining == null
        ? null
        : _findGameBySessionId(remaining.gameId);
    final membership = _serverMembership;
    final auth = AuthService();
    final serverId = auth.activeOrigin == AuthService.canonicalOrigin(baseUrl)
        ? auth.activeServerId
        : null;
    final joinSecret =
        remaining != null &&
            membership?.joined == true &&
            membership?.gameId == remaining.gameId &&
            serverId != null &&
            membership?.serverId != null
        ? GameLaunchLink(
            remaining.gameId,
            serverId,
            gameServerId: membership!.serverId.toString(),
          ).toDiscordJoinSecret()
        : null;
    _discordPresence.updateGame(
      game?.name ?? remaining?.gameName,
      serverName: remaining == null ? null : _serverName?.call(),
      gameIconUrl: game?.icon ?? remaining?.gameIconUrl,
      startTime: remaining?.startTime,
      joinSecret: joinSecret,
      playerCount: membership?.playerCount,
      maxPlayers: membership?.maxPlayers,
    );
  }

  Future<void> _runStoppedCallback(Game game) async {
    try {
      await onGameStopped!(game);
    } catch (error) {
      debugPrint('Error in onGameStopped callback: $error');
    }
  }

  /// Stop tracking a specific game
  Future<void> stopTrackingGame(
    String gameId, {
    bool killProcess = false,
  }) async {
    final session =
        _activeSessions[gameId] ??
        _activeSessions.values.where((s) {
          final g = _findGameBySessionId(s.gameId);
          return g != null && (g.id == gameId || g.gameID == gameId);
        }).firstOrNull;

    if (session != null) {
      if (killProcess) {
        await _killProcessTree(session.pid);
      }
      await _endSession(session);

      // Enable fast checking for immediate UI update
      _enableFastCheckMode();
      return;
    }

    // Fallback: if session state was lost but a matching process exists,
    // find and terminate it so Stop still behaves as expected.
    if (killProcess) {
      final game = _findGameBySessionId(gameId);
      if (game != null) {
        final executableNames = _getExecutableNames(game);
        final knownDirs = _getKnownInstallDirs(game);
        final pid = await _findProcessPid(
          executableNames,
          knownDirs: knownDirs,
          allowSteamLayout: (game.type ?? '').toLowerCase() == 'steam',
          allowInstallPathMismatch:
              (_runtimeExecutableNamesByGameId[game.id]?.isNotEmpty ?? false),
        );
        if (pid != null) {
          await _killProcessTree(pid);
        }
      }
    }

    _enableFastCheckMode();
  }

  Game? _findGameBySessionId(String gameId) {
    for (final g in _gamesLibrary) {
      if (g.id == gameId || g.gameID == gameId) {
        return g;
      }
    }
    return null;
  }

  /// Kill a process tree by PID.
  Future<bool> _killProcessTree(int pid) async {
    if (Platform.isLinux) {
      try {
        final descendants = <int>{};
        var parents = <int>{pid};
        for (var depth = 0; depth < 20 && parents.isNotEmpty; depth++) {
          final next = <int>{};
          for (final entry in Directory('/proc').listSync()) {
            if (entry is! Directory) continue;
            final childPid = int.tryParse(p.basename(entry.path));
            if (childPid == null || descendants.contains(childPid)) continue;
            try {
              final stat = await File('${entry.path}/stat').readAsString();
              final commandEnd = stat.lastIndexOf(')');
              if (commandEnd < 0) continue;
              final fields = stat
                  .substring(commandEnd + 1)
                  .trim()
                  .split(RegExp(r'\s+'));
              final parentPid = fields.length > 1
                  ? int.tryParse(fields[1])
                  : null;
              if (parentPid != null && parents.contains(parentPid)) {
                next.add(childPid);
              }
            } on FileSystemException {
              // The process exited while its process table entry was read.
            }
          }
          descendants.addAll(next);
          parents = next;
        }
        descendants.add(pid);
        var killed = false;
        final orderedPids = descendants.toList();
        for (final processPid in orderedPids.reversed) {
          if (Process.killPid(processPid, ProcessSignal.sigterm)) killed = true;
        }

        // Give normal processes a short grace period, then force Proton/UMU
        // helpers that ignore SIGTERM to exit. This call blocks only briefly
        // and confirms termination before the UI reports success.
        final deadline = DateTime.now().add(const Duration(milliseconds: 400));
        while (DateTime.now().isBefore(deadline)) {
          if (!orderedPids.any(_linuxProcessExists)) break;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        for (final processPid in orderedPids.reversed) {
          if (_linuxProcessExists(processPid)) {
            if (Process.killPid(processPid, ProcessSignal.sigkill))
              killed = true;
          }
        }
        return killed;
      } catch (error) {
        debugPrint('Error killing process tree for PID $pid: $error');
        return false;
      }
    }
    if (!Platform.isWindows) return false;

    try {
      // /T ensures child processes spawned by launchers are also terminated.
      final result = await Process.run('taskkill', [
        '/F',
        '/T',
        '/PID',
        '$pid',
      ], runInShell: false);

      if (result.exitCode == 0) {
        print('Successfully killed process tree for PID $pid');
        return true;
      } else {
        print('Failed to kill process tree for PID $pid: ${result.stderr}');
        return false;
      }
    } catch (e) {
      print('Error killing process tree for PID $pid: $e');
      return false;
    }
  }

  bool _linuxProcessExists(int pid) {
    try {
      return Directory('/proc/$pid').existsSync();
    } on FileSystemException {
      return false;
    }
  }

  /// Stop tracking all games and clean up
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    ++_monitorGeneration;
    _processMonitorTimer?.cancel();
    _fastCheckTimer?.cancel();
    await _serverMembership?.dispose();
    if (_ownsDiscordPresence) {
      await _discordPresence.dispose();
    } else {
      _discordPresence.updateGame(null);
    }
    for (final session in _activeSessions.values) {
      session.monitorTimer?.cancel();
    }
    await _reporter?.dispose();
    _activeSessions.clear();
    _executableToGameMap.clear();
    _runtimeExecutableNamesByGameId.clear();
    _runtimeKnownDirsByGameId.clear();
    _gamesLibrary.clear();
  }

  /// Get active session for a game
  GameSession? getSession(String gameId) {
    return _activeSessions[gameId];
  }

  /// Check if a game is being tracked
  bool isTracking(String gameId) {
    return _activeSessions.containsKey(gameId);
  }

  /// Trigger an immediate process check and temporarily poll quickly.
  /// Used after launching a game so tracking does not wait for normal polling.
  void refreshProcessTracking() {
    if (_disposed) return;
    _enableFastCheckMode();
    unawaited(_checkForRunningGames());
  }
}

class _LinuxProcessSnapshot {
  final int pid;
  final List<String> arguments;

  const _LinuxProcessSnapshot(this.pid, this.arguments);
}
