import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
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

  GameSessionTrackingService({required this.baseUrl, Dio? dio, this.onGameStopped})
    : dio = dio ?? Dio(),
      _authService = AuthService(),
      _settingsService = AppSettingsService();

  /// Start continuous monitoring of all games
  /// Call this with your game library to enable automatic tracking
  void startMonitoring(List<Game> games) {
    _gamesLibrary = games;
    _buildExecutableMap();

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
            // Find the candidate whose install path contains this process
            final game = candidates.firstWhere(
              (g) => _isFromInstallPath(processPath, g.installPath),
              orElse: () => candidates.first,
            );
            if (!_activeSessions.containsKey(game.id)) {
              if (!_isFromInstallPath(processPath, game.installPath)) {
                print(
                  'Skipping $processName (PID $pid): path "$processPath" '
                  'did not match any installed game location',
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
    final pid = await _findProcessPid(executableNames, installPath: game.installPath);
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

    // Add executables list if available
    if (game.executables != null && game.executables!.isNotEmpty) {
      for (final exe in game.executables!) {
        names.add(_extractExecutableName(exe));
      }
    }

    // Add main executable if available and not already in list
    if (game.executable != null && game.executable!.isNotEmpty) {
      final exeName = _extractExecutableName(game.executable!);
      if (!names.contains(exeName)) {
        names.add(exeName);
      }
    }

    // Normalize names to include .exe extension
    return names.map((name) {
      return name.endsWith('.exe') ? name : '$name.exe';
    }).toList();
  }

  /// Extract just the executable name from a path (handles both / and \)
  String _extractExecutableName(String path) {
    // Handle both forward and back slashes
    var name = path.replaceAll('\\', '/').split('/').last;
    return name;
  }

  /// Find the PID of a process by executable name using win32 API
  Future<int?> _findProcessPid(List<String> executableNames, {String? installPath}) async {
    if (!Platform.isWindows) {
      print('PID tracking only supported on Windows');
      return null;
    }

    return await _findProcessPidWin32(executableNames, installPath: installPath);
  }

  /// Use tasklist command to find process PID
  Future<int?> _findProcessPidWin32(List<String> executableNames, {String? installPath}) async {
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
              if (!_isFromInstallPath(processPath, installPath)) {
                print(
                  'Skipping $processName (PID $pid): path "$processPath" '
                  'is not under install path "$installPath"',
                );
                continue;
              }
              print('Found process $processName with PID: $pid (path verified)');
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
    final session = _activeSessions[gameId];
    if (session != null) {
      if (killProcess) {
        await _killProcess(session.pid);
      }
      await _endSession(session);

      // Enable fast checking for immediate UI update
      _enableFastCheckMode();
    }
  }

  /// Kill a process by PID
  Future<bool> _killProcess(int pid) async {
    if (!Platform.isWindows) {
      return false;
    }

    try {
      // Use taskkill to forcefully terminate the process
      final result = await Process.run('taskkill', ['/F', '/PID', '$pid'], runInShell: false);

      if (result.exitCode == 0) {
        print('Successfully killed process $pid');
        return true;
      } else {
        print('Failed to kill process $pid: ${result.stderr}');
        return false;
      }
    } catch (e) {
      print('Error killing process $pid: $e');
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
