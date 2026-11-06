import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import '../../domain/entities/game.dart';
import 'auth_service.dart';
import 'app_settings_service.dart';

/// Represents an active game session being tracked
class GameSession {
  final String gameId;
  final int pid;
  final DateTime startTime;
  final List<String> executableNames;
  Timer? monitorTimer;
  Timer? pingTimer;
  bool hasEnded;

  GameSession({
    required this.gameId,
    required this.pid,
    required this.startTime,
    required this.executableNames,
    this.hasEnded = false,
  });
}

/// Service for tracking game sessions and communicating with the API
class GameSessionTrackingService {
  final String baseUrl;
  final AuthService _authService;
  final AppSettingsService _settingsService;
  final Dio dio;
  final Future<void> Function(Game game)? onGameStopped;

  /// Called when a known game session starts, with its PID. Used by the
  /// in-game overlay to inject into the (known) game process.
  final Future<void> Function(Game game, int pid)? onGameSessionStarted;

  /// Called when a known game session ends, with its PID.
  final void Function(int pid)? onGameSessionEnded;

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
    Dio? dio,
    this.onGameStopped,
    this.onGameSessionStarted,
    this.onGameSessionEnded,
  }) : dio = dio ?? Dio(),
       _authService = AuthService(),
       _settingsService = AppSettingsService();

  /// Start continuous monitoring of all games
  /// Call this with your game library to enable automatic tracking
  void startMonitoring(List<Game> games) {
    _gamesLibrary = games;
    _buildExecutableMap();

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
    _processMonitorTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      await _checkForRunningGames();
    });
  }

  /// Enable fast checking mode (500ms) for 10 seconds after play/stop actions
  void _enableFastCheckMode() {
    if (_fastCheckMode) return; // Already in fast mode

    _fastCheckMode = true;

    // Switch to fast checking (500ms interval)
    _processMonitorTimer?.cancel();
    _processMonitorTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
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
        _executableToGameMap.putIfAbsent(exeName.toLowerCase(), () => []).add(game);
      }
    }
  }

  /// Register an executable path that was actually launched at runtime.
  /// This improves process detection when the configured executable is a
  /// shortcut (.lnk) whose target process has a different name.
  void registerRuntimeExecutablePath(String gameId, String executablePath, {bool rebuildMap = true}) {
    final exeName = _extractExecutableName(executablePath).toLowerCase();
    if (exeName.isEmpty) return;

    final normalized = exeName.endsWith('.exe') ? exeName : '$exeName.exe';
    _runtimeExecutableNamesByGameId.putIfAbsent(gameId, () => <String>{}).add(normalized);

    // Also register the target directory as a trusted root so helper
    // processes under the same folder tree can be matched.
    final normalizedPath = executablePath.replaceAll('/', '\\').trim();
    if (normalizedPath.isNotEmpty) {
      final dir = File(normalizedPath).parent.path.replaceAll('/', '\\').toLowerCase();
      if (dir.isNotEmpty) {
        _runtimeKnownDirsByGameId.putIfAbsent(gameId, () => <String>{}).add(dir);
      }
    }

    // Rebuild so future scans include the runtime-discovered executable name.
    if (rebuildMap) {
      _buildExecutableMap();
    }
  }

  Future<void> _primeRuntimePathsFromConfiguredShortcuts() async {
    if (!Platform.isWindows) {
      return;
    }

    var changed = false;
    for (final game in _gamesLibrary) {
      final shortcuts = _getConfiguredShortcutPaths(game);
      for (final shortcutPath in shortcuts) {
        final target = await _resolveWindowsShortcutTarget(shortcutPath);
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

    if (game.executable != null && game.executable!.trim().toLowerCase().endsWith('.lnk')) {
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
      final n = dir.toLowerCase().replaceAll('/', '\\').trim();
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

    final proc = processPath.toLowerCase().replaceAll('/', '\\');
    var best = 0;

    for (var dir in knownDirs) {
      dir = dir.toLowerCase().replaceAll('/', '\\');
      if (!dir.endsWith('\\')) dir = '$dir\\';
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
    return normalized.contains('\\steamapps\\common\\') || normalized.contains('\\steam\\steamapps\\');
  }

  bool _matchesProcessPathForGame(Game game, String? processPath, List<String> knownDirs) {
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
    if (!Platform.isWindows) return;

    try {
      // Get all running processes
      final result = await Process.run('tasklist', ['/FO', 'CSV', '/NH'], runInShell: false);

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
            // Prefer a path-validated candidate first.
            // If none match, allow runtime-registered executable matches
            // (e.g. launches through shortcuts that target a different folder).
            Game? game;
            var enforceInstallPathCheck = true;
            var bestScore = 0;

            for (final candidate in candidates) {
              final score = _directoryMatchScore(processPath, _getKnownInstallDirs(candidate));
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
              if (enforceInstallPathCheck && !_matchesProcessPathForGame(game, processPath, knownDirs)) {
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
    }
  }

  /// Automatically start tracking a game that was detected running
  Future<void> _autoStartTracking(Game game, int pid) async {
    if (game.gameID == null) {
      print('Cannot track game ${game.name}: missing gameID');
      return;
    }

    print('Auto-detected running game: ${game.name} with PID: $pid');

    final executableNames = _getExecutableNames(game);

    // Create session
    final session = GameSession(gameId: game.id, pid: pid, startTime: DateTime.now(), executableNames: executableNames);

    _activeSessions[game.id] = session;

    // Notify the overlay so it can inject into this known game process.
    if (onGameSessionStarted != null) {
      try {
        await onGameSessionStarted!(game, pid);
      } catch (e) {
        print('Error in onGameSessionStarted callback: $e');
      }
    }

    // Call API to register session start
    await _notifySessionStart(session);

    // Start monitoring the process every 2 seconds
    _startProcessMonitoring(session);

    // Start ping timer for after 60 seconds
    _schedulePing(session);
  }

  /// Manually start tracking a game session (legacy method, prefer startMonitoring)
  /// Returns the PID of the game process, or null if not found
  Future<int?> startTrackingGame(Game game) async {
    if (game.gameID == null) {
      print('Cannot track game ${game.name}: missing gameID');
      return null;
    }

    // Get list of executable names to monitor
    final executableNames = _getExecutableNames(game);
    if (executableNames.isEmpty) {
      print('Cannot track game ${game.name}: no executables specified');
      return null;
    }

    // Find the PID of the game process
    final hasRuntimeOverrides = (_runtimeExecutableNamesByGameId[game.id]?.isNotEmpty ?? false);
    final knownDirs = _getKnownInstallDirs(game);
    final pid = await _findProcessPid(
      executableNames,
      knownDirs: knownDirs,
      allowSteamLayout: (game.type ?? '').toLowerCase() == 'steam',
      allowInstallPathMismatch: hasRuntimeOverrides,
    );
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
      if (!names.any((existing) => existing.toLowerCase() == normalized.toLowerCase())) {
        names.add(normalized);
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
    if (!Platform.isWindows) {
      print('PID tracking only supported on Windows');
      return null;
    }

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
      final result = await Process.run('tasklist', ['/FO', 'CSV', '/NH'], runInShell: false);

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
              final matchesKnownDirs = _matchesKnownDirs(processPath, knownDirs);
              final matchesSteamLayout = allowSteamLayout && _isSteamLayoutPath(processPath);
              if (!allowInstallPathMismatch && !matchesKnownDirs && !matchesSteamLayout) {
                print(
                  'Skipping $processName (PID $pid): path "$processPath" '
                  'did not match known directories: $knownDirs',
                );
                continue;
              }
              print('Found process $processName with PID: $pid (path verified against known directories)');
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
  /// Returns null if the path cannot be determined.
  Future<String?> _getProcessPath(int pid) async {
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '(Get-CimInstance Win32_Process -Filter "ProcessId=$pid").ExecutablePath',
      ], runInShell: false);
      final path = result.stdout.toString().trim();
      return path.isEmpty ? null : path;
    } catch (e) {
      print('Could not get process path for PID $pid: $e');
      return null;
    }
  }

  /// Returns true if [processPath] is located inside [installPath].
  /// When either value is unknown we allow the match (fail-open) so that
  /// games with no recorded install path are still tracked.
  bool _isFromInstallPath(String? processPath, String? installPath) {
    if (installPath == null || installPath.isEmpty) return true;
    if (processPath == null || processPath.isEmpty) return true;
    final proc = processPath.toLowerCase().replaceAll('/', '\\');
    var inst = installPath.toLowerCase().replaceAll('/', '\\');
    if (!inst.endsWith('\\')) inst = '$inst\\';
    return proc.startsWith(inst);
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

  /// Check if a process is still running by PID
  Future<bool> _isProcessRunning(int pid) async {
    if (!Platform.isWindows) {
      return false;
    }

    try {
      // Use tasklist to check if the PID exists
      final result = await Process.run('tasklist', ['/FI', 'PID eq $pid', '/NH'], runInShell: false);

      if (result.exitCode != 0) {
        return false;
      }

      // If process exists, output will contain the PID
      // If not found, output will contain "INFO: No tasks are running"
      final output = result.stdout.toString();
      return !output.contains('No tasks') && output.contains('$pid');
    } catch (e) {
      print('Error checking process status: $e');
      return false;
    }
  }

  /// Start monitoring a game session
  void _startProcessMonitoring(GameSession session) {
    session.monitorTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (session.hasEnded) {
        timer.cancel();
        return;
      }

      final isRunning = await _isProcessRunning(session.pid);
      if (!isRunning) {
        print('Game process ${session.pid} has ended');
        await _endSession(session);
      }
    });
  }

  /// Schedule ping to be sent after 60 seconds
  void _schedulePing(GameSession session) {
    session.pingTimer = Timer(const Duration(seconds: 60), () async {
      if (!session.hasEnded) {
        await _sendPing(session);

        // Continue pinging every 60 seconds
        _scheduleContinuousPing(session);
      }
    });
  }

  /// Schedule continuous pinging every 60 seconds
  void _scheduleContinuousPing(GameSession session) {
    session.pingTimer = Timer.periodic(const Duration(seconds: 60), (timer) async {
      if (session.hasEnded) {
        timer.cancel();
        return;
      }
      await _sendPing(session);
    });
  }

  /// Notify API that session has started
  Future<void> _notifySessionStart(GameSession session) async {
    // Check if stats tracking is enabled
    final isEnabled = await _settingsService.getStatsTracking();
    if (!isEnabled) {
      print('Stats tracking disabled - skipping session start notification');
      return;
    }

    try {
      final token = await _authService.getToken();
      if (token == null) {
        print('Cannot notify session start: no auth token');
        return;
      }

      final response = await dio.post(
        '$baseUrl/api/game-sessions',
        options: Options(
          headers: {'Accept': 'application/json', 'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        ),
        data: {'game_id': session.gameId, 'pid_init': session.pid},
      );

      if (response.statusCode != null && response.statusCode! >= 200 && response.statusCode! < 300) {
        print('Session start notification sent for game ${session.gameId}');
      } else {
        print('Failed to notify session start: ${response.statusCode} ${response.data}');
      }
    } catch (e) {
      print('Error notifying session start: $e');
    }
  }

  /// Send ping to API
  Future<void> _sendPing(GameSession session) async {
    // Check if stats tracking is enabled
    final isEnabled = await _settingsService.getStatsTracking();
    if (!isEnabled) {
      return; // Silently skip ping if disabled
    }

    try {
      final token = await _authService.getToken();
      if (token == null) {
        print('Cannot send ping: no auth token');
        return;
      }

      final response = await dio.post(
        '$baseUrl/api/game-sessions/ping',
        options: Options(
          headers: {'Accept': 'application/json', 'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        ),
        data: {'pid': session.pid},
      );

      if (response.statusCode != null && response.statusCode! >= 200 && response.statusCode! < 300) {
        print('Ping sent for game session ${session.pid}');
      } else {
        print('Failed to send ping: ${response.statusCode} ${response.data}');
      }
    } catch (e) {
      print('Error sending ping: $e');
    }
  }

  /// End a game session
  Future<void> _endSession(GameSession session) async {
    if (session.hasEnded) {
      return;
    }

    session.hasEnded = true;

    // Cancel timers
    session.monitorTimer?.cancel();
    session.pingTimer?.cancel();

    // Notify API (only if tracking enabled)
    final isEnabled = await _settingsService.getStatsTracking();
    if (isEnabled) {
      try {
        final token = await _authService.getToken();
        if (token == null) {
          print('Cannot notify session end: no auth token');
        } else {
          final response = await dio.post(
            '$baseUrl/api/game-sessions/end-current',
            options: Options(
              headers: {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
            ),
            data: {'pid': session.pid},
          );

          if (response.statusCode != null && response.statusCode! >= 200 && response.statusCode! < 300) {
            print('Session end notification sent for game ${session.gameId}');
          } else {
            print('Failed to notify session end: ${response.statusCode} ${response.data}');
          }
        }
      } catch (e) {
        print('Error notifying session end: $e');
      }
    }

    // Remove from active sessions
    _activeSessions.remove(session.gameId);

    // Notify the overlay so it can forget this PID.
    if (onGameSessionEnded != null) {
      try {
        onGameSessionEnded!(session.pid);
      } catch (e) {
        print('Error in onGameSessionEnded callback: $e');
      }
    }

    // Fire stop script callback if available
    if (onGameStopped != null) {
      try {
        Game? game;
        for (final g in _gamesLibrary) {
          if (g.id == session.gameId || g.gameID == session.gameId) {
            game = g;
            break;
          }
        }
        if (game != null) {
          await onGameStopped!(game);
        }
      } catch (e) {
        print('Error in onGameStopped callback: $e');
      }
    }
  }

  /// Stop tracking a specific game
  Future<void> stopTrackingGame(String gameId, {bool killProcess = false}) async {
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
          allowInstallPathMismatch: (_runtimeExecutableNamesByGameId[game.id]?.isNotEmpty ?? false),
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
    if (!Platform.isWindows) {
      return false;
    }

    try {
      // /T ensures child processes spawned by launchers are also terminated.
      final result = await Process.run('taskkill', ['/F', '/T', '/PID', '$pid'], runInShell: false);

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

  /// Stop tracking all games and clean up
  Future<void> dispose() async {
    _processMonitorTimer?.cancel();
    _fastCheckTimer?.cancel();
    final sessions = List<GameSession>.from(_activeSessions.values);
    for (final session in sessions) {
      await _endSession(session);
    }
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
}
