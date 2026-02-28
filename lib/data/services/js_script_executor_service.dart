import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';
import '../../core/utils/registry_utils.dart';
import '../../core/utils/windows_elevation.dart';

/// Callback function type for JS-to-Dart communication
typedef DartCallback = Future<dynamic> Function(Map<String, dynamic> args);

/// JavaScript helper functions asset path
const String _gameContextHelpersAssetPath = 'assets/scripts/game_context_helpers.js';

/// Service for executing JavaScript scripts and translating them to Dart commands
class JsScriptExecutorService {
  late JavascriptRuntime _runtime;
  bool _initialized = false;
  final Map<String, DartCallback> _registeredCallbacks = {};
  String? _helperFunctionsCache;

  JsScriptExecutorService() {
    _initializeRuntime();
  }

  void _initializeRuntime() {
    try {
      _runtime = getJavascriptRuntime();
      _initialized = true;
      _setupDartBridge();
    } catch (e) {
      print('Error initializing JS runtime: $e');
      _initialized = false;
    }
  }

  /// Set up the bridge between JS and Dart using sendMessage/onMessage
  void _setupDartBridge() {
    if (!_initialized) return;

    // Set up message listeners for each callback type
    // Note: flutter_js onMessage receives a String (JSON), not a Map
    _runtime.onMessage('run', (dynamic message) {
      print('Received run message: $message');
      try {
        // Parse JSON string to Map if it's a String
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        _registeredCallbacks['run']!(args);
      } catch (e) {
        print('Error handling message run: $e');
      }
    });

    // Error notification callback
    _runtime.onMessage('notifyError', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received error notification: $args');
        final callback = _registeredCallbacks['notifyError'];
        if (callback != null) {
          await callback(args);
        }
        return 'success';
      } catch (e) {
        print('Error handling notifyError: $e');
        return 'error';
      }
    });

    _runtime.onMessage('updateRegistry', (dynamic message) async {
      try {
        // Parse JSON string to Map if it's a String
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received updateRegistry message: $args');

        final hive = args['hive'] as String?;
        final key = args['key'] as String?;
        final nameVar = args['nameVar'] as String?;
        final subkey = args['subkey'] as String?;
        final value = args['value'] as String?;

        if (hive == null || key == null || nameVar == null || value == null) {
          throw Exception('Missing required parameters (hive, key, nameVar, or value)');
        }

        // Build the full registry path
        final fullKey = subkey != null && subkey.isNotEmpty ? '$key\\$subkey' : key;

        if (requiresAdminForHive(hive)) {
          // Execute the registry update with admin elevation
          final result = await elevateAndExecuteCommand('updateRegistry', args);

          if (!result.success) {
            final errorDesc = result.getErrorDescription();
            print('Failed to update registry: $errorDesc (Exit code: ${result.exitCode})');
            return 'error:${result.exitCode}:$errorDesc';
          }

          print('Registry update command executed successfully');
          return 'success';
        }

        // Non-admin path: update in-process
        await updateWindowsRegistry(hive, fullKey, nameVar, value);
        print('Registry updated successfully');
        return 'success';
      } catch (e) {
        print('Error handling message updateRegistry: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('deleteRegistry', (dynamic message) async {
      try {
        // Parse JSON string to Map if it's a String
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received deleteRegistry message: $args');

        final hive = args['hive'] as String?;
        final key = args['key'] as String?;
        final nameVar = args['nameVar'] as String?;
        final subkey = args['subkey'] as String?;

        if (hive == null || key == null || nameVar == null) {
          throw Exception('Missing required parameters (hive, key, or nameVar)');
        }

        // Build the full registry path
        final fullKey = subkey != null && subkey.isNotEmpty ? '$key\\$subkey' : key;

        if (requiresAdminForHive(hive)) {
          // Execute the registry delete with admin elevation
          final result = await elevateAndExecuteCommand('deleteRegistry', args);

          if (!result.success) {
            final errorDesc = result.getErrorDescription();
            print('Failed to delete registry: $errorDesc (Exit code: ${result.exitCode})');
            return 'error:${result.exitCode}:$errorDesc';
          }

          print('Registry delete command executed successfully');
          return 'success';
        }

        // Non-admin path: delete in-process
        await deleteWindowsRegistryValue(hive, fullKey, nameVar);
        print('Registry value deleted successfully');
        return 'success';
      } catch (e) {
        print('Error handling message deleteRegistry: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('createFile', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received createFile message: $args');

        final filePath = args['filePath'] as String?;
        final content = _normalizeFileContent(args['content']);

        if (filePath == null || filePath.trim().isEmpty) {
          throw Exception('Missing required parameter: filePath');
        }

        final expandedPath = _expandEnvironmentVariables(filePath.trim());
        final normalizedPath = Platform.isWindows
            ? expandedPath.replaceAll('/', '\\')
            : expandedPath.replaceAll('\\', '/');

        if (normalizedPath.endsWith('\\') || normalizedPath.endsWith('/')) {
          throw Exception(
            'Invalid filePath: expected a file path including filename, got directory path "$normalizedPath"',
          );
        }

        final file = File(normalizedPath);
        await file.parent.create(recursive: true);
        if (await file.exists()) {
          print('File exists, overwriting: $normalizedPath');
        }
        await file.writeAsString(content, mode: FileMode.write);

        print('File created successfully: $normalizedPath');
        return 'success';
      } catch (e) {
        print('Error handling message createFile: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('createFolder', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received createFolder message: $args');

        final folderPath = args['folderPath'] as String?;

        if (folderPath == null || folderPath.trim().isEmpty) {
          throw Exception('Missing required parameter: folderPath');
        }

        final expandedPath = _expandEnvironmentVariables(folderPath.trim());
        final normalizedPath = Platform.isWindows
            ? expandedPath.replaceAll('/', '\\')
            : expandedPath.replaceAll('\\', '/');

        final directory = Directory(normalizedPath);
        if (await directory.exists()) {
          print('Folder already exists, continuing: $normalizedPath');
          return 'success';
        }
        await directory.create(recursive: true);

        print('Folder created successfully: $normalizedPath');
        return 'success';
      } catch (e) {
        print('Error handling message createFolder: $e');
        return 'error:0:$e';
      }
    });
  }

  /// Register a Dart callback that can be called from JS
  void registerCallback(String name, DartCallback callback) {
    _registeredCallbacks[name] = callback;
  }

  /// Unregister a callback
  void unregisterCallback(String name) {
    _registeredCallbacks.remove(name);
  }

  /// Parse JSON message string to Map
  Map<String, dynamic> _parseJsonMessage(String message) {
    try {
      final decoded = jsonDecode(message);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      throw Exception('Parsed JSON is not a Map: ${decoded.runtimeType}');
    } catch (e) {
      throw Exception('Failed to parse JSON message: $e');
    }
  }

  /// Extract clean error message from JavaScript error string
  String _extractErrorMessage(String jsError) {
    // JavaScript errors typically come as "Error: actual message" with stack trace
    // Example: "Error: Registry update failed (Exit code 9): ...\n    at updateRegistry (<eval>:43)"

    // First, remove stack trace (everything after newline)
    final errorWithoutStack = jsError.split('\n').first.trim();

    // Then remove technical prefixes for cleaner user-facing messages
    final errorPattern = RegExp(
      r'^(?:Uncaught )?(?:Error|TypeError|ReferenceError|SyntaxError):\s*(.+)',
      caseSensitive: false,
    );
    final match = errorPattern.firstMatch(errorWithoutStack);

    if (match != null && match.group(1) != null) {
      return match.group(1)!;
    }

    // If no pattern match, return the version without stack trace
    return errorWithoutStack;
  }

  /// Expand environment variables in path strings.
  /// Supports Windows style: %USERPROFILE%
  String _expandEnvironmentVariables(String input) {
    if (!Platform.isWindows) return input;

    return input.replaceAllMapped(RegExp(r'%([^%]+)%'), (match) {
      final variableName = match.group(1);
      if (variableName == null || variableName.isEmpty) {
        return match.group(0) ?? '';
      }
      return Platform.environment[variableName] ?? (match.group(0) ?? '');
    });
  }

  /// Normalize supported createFile payload formats into file text.
  /// Supports String, null, and List values (joined by newlines).
  String _normalizeFileContent(dynamic value) {
    if (value == null) return '';
    if (value is List) {
      return value.map((line) => line?.toString() ?? '').join('\n');
    }
    return value.toString();
  }

  Future<String> _loadHelperFunctions() async {
    if (_helperFunctionsCache != null) {
      return _helperFunctionsCache!;
    }

    _helperFunctionsCache = await rootBundle.loadString(_gameContextHelpersAssetPath);
    return _helperFunctionsCache!;
  }

  /// Execute a JavaScript script with game context and helper functions
  /// This is the unified way to execute any script (play, install, uninstall)
  /// The script can call helper functions like run() which send messages back to Dart
  Future<void> executeScriptWithContext(String script, Map<String, dynamic> context) async {
    // Re-initialize runtime for fresh execution
    if (!_initialized) {
      _initializeRuntime();
    }

    if (!_initialized) {
      throw Exception('JS Runtime failed to initialize');
    }

    try {
      // Build the context and helper functions
      final contextScript = await _buildContextScript(context);

      // Execute context setup
      final contextResult = _runtime.evaluate(contextScript);
      if (contextResult.isError) {
        throw Exception('Context setup error: ${contextResult.stringResult}');
      }

      // Execute the user script directly
      final result = await _runtime.evaluateAsync("(async function() {$script;})()", sourceUrl: 'script.js');
      _runtime.executePendingJob();
      JsEvalResult asyncResult = await _runtime.handlePromise(result);
      if (asyncResult.isError) {
        // Extract clean error message from JavaScript error
        final errorMsg = _extractErrorMessage(asyncResult.stringResult);
        throw Exception(errorMsg);
      }
    } catch (e) {
      print('Error executing JS script: $e');
      rethrow;
    } finally {
      // Always dispose runtime after execution to prevent memory leaks
      _disposeRuntime();
    }
  }

  /// Build JS context with game information and helper functions
  Future<String> _buildContextScript(Map<String, dynamic> context) async {
    // Safely escape strings for JavaScript
    String jsEscape(dynamic value) {
      if (value == null) return '';
      final str = value.toString();
      return str
          .replaceAll('\\', '\\\\') // Escape backslashes first
          .replaceAll('\n', '\\n') // Escape newlines
          .replaceAll('\r', '\\r') // Escape carriage returns
          .replaceAll('\t', '\\t'); // Escape tabs
    }

    // Build gameContext object
    final contextEntries = context.entries.map((e) => 'const ${e.key} = "${jsEscape(e.value)}"').join(';\n');

    final helperFunctions = await _loadHelperFunctions();

    return '''
      $contextEntries
      
      $helperFunctions
    ''';
  }

  /// Execute a JavaScript script
  /// The script can call sendMessage() to communicate back to Dart
  Future<String?> executeScript(String script) async {
    // Re-initialize runtime for fresh execution
    if (!_initialized) {
      _initializeRuntime();
    }

    if (!_initialized) {
      throw Exception('JS Runtime failed to initialize');
    }

    try {
      final result = _runtime.evaluate(script);
      if (result.isError) {
        throw Exception('JS execution error: ${result.stringResult}');
      }

      return result.stringResult;
    } catch (e) {
      print('Error executing JS script: $e');
      rethrow;
    } finally {
      // Always dispose runtime after execution to prevent memory leaks
      _disposeRuntime();
    }
  }

  /// Check if a process is running by executable name
  Future<bool> isProcessRunning(String executableName) async {
    try {
      if (Platform.isWindows) {
        return await _isProcessRunningWindows(executableName);
      } else {
        final result = await Process.run('pgrep', [executableName]);
        return result.exitCode == 0;
      }
    } catch (e) {
      print('Error checking process: $e');
      return false;
    }
  }

  /// Optimized Windows process check using tasklist
  /// Much faster than Get-Process as it's a native command
  Future<bool> _isProcessRunningWindows(String executableName) async {
    // Normalize the executable name
    final exeName = executableName.endsWith('.exe') ? executableName : '$executableName.exe';

    // Use tasklist which is faster than PowerShell Get-Process
    final result = await Process.run('tasklist', ['/FI', 'IMAGENAME eq $exeName', '/NH'], runInShell: false);

    // If process exists, tasklist will include it in the output
    // If not found, output will contain "INFO: No tasks are running"
    return result.exitCode == 0 &&
        !result.stdout.toString().contains('No tasks') &&
        result.stdout.toString().contains(exeName);
  }

  /// Check if any of multiple processes are running
  Future<bool> areAnyProcessesRunning(List<String> executables) async {
    for (final executable in executables) {
      if (await isProcessRunning(executable)) {
        return true;
      }
    }
    return false;
  }

  void _disposeRuntime() {
    if (_initialized) {
      try {
        _runtime.dispose();
        _initialized = false;
      } catch (e) {
        print('Error disposing JS runtime: $e');
      }
    }
  }

  void dispose() {
    _disposeRuntime();
  }
}
