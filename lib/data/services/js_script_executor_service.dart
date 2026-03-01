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

    _runtime.onMessage('installed', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received installed message: $args');
        final callback = _registeredCallbacks['installed'];
        if (callback != null) {
          await callback(args);
        }
        return 'success';
      } catch (e) {
        print('Error handling installed: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('uninstalled', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received uninstalled message: $args');
        final callback = _registeredCallbacks['uninstalled'];
        if (callback != null) {
          await callback(args);
        }
        return 'success';
      } catch (e) {
        print('Error handling uninstalled: $e');
        return 'error:0:$e';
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

    _runtime.onMessage('removeFile', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received removeFile message: $args');

        final filePath = args['filePath'] as String?;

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
        if (!await file.exists()) {
          print('File does not exist, continuing: $normalizedPath');
          return 'success';
        }

        await file.delete();

        print('File removed successfully: $normalizedPath');
        return 'success';
      } catch (e) {
        print('Error handling message removeFile: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('removeFolder', (dynamic message) async {
      try {
        Map<String, dynamic> args;
        if (message is String) {
          args = _parseJsonMessage(message);
        } else if (message is Map) {
          args = Map<String, dynamic>.from(message);
        } else {
          throw Exception('Unexpected message type: ${message.runtimeType}');
        }

        print('Received removeFolder message: $args');

        final folderPath = args['folderPath'] as String?;

        if (folderPath == null || folderPath.trim().isEmpty) {
          throw Exception('Missing required parameter: folderPath');
        }

        final expandedPath = _expandEnvironmentVariables(folderPath.trim());
        final normalizedPath = Platform.isWindows
            ? expandedPath.replaceAll('/', '\\')
            : expandedPath.replaceAll('\\', '/');

        final directory = Directory(normalizedPath);
        if (!await directory.exists()) {
          print('Folder does not exist, continuing: $normalizedPath');
          return 'success';
        }

        await directory.delete(recursive: true);

        print('Folder removed successfully: $normalizedPath');
        return 'success';
      } catch (e) {
        print('Error handling message removeFolder: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('copyFolder', (dynamic message) async {
      try {
        final args = _parseMessageToArgs(message);
        print('Received copyFolder message: $args');

        final resolvedPaths = _resolveFolderOperationPaths(args);
        await _copyFolderInternal(resolvedPaths.sourcePath, resolvedPaths.destinationPath);

        print('Folder copied successfully: ${resolvedPaths.sourcePath} -> ${resolvedPaths.destinationPath}');
        return 'success';
      } catch (e) {
        print('Error handling message copyFolder: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('moveFolder', (dynamic message) async {
      try {
        final args = _parseMessageToArgs(message);
        print('Received moveFolder message: $args');

        final resolvedPaths = _resolveFolderOperationPaths(args);
        await _moveFolderInternal(resolvedPaths.sourcePath, resolvedPaths.destinationPath);

        print('Folder moved successfully: ${resolvedPaths.sourcePath} -> ${resolvedPaths.destinationPath}');
        return 'success';
      } catch (e) {
        print('Error handling message moveFolder: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('copyPath', (dynamic message) async {
      try {
        final args = _parseMessageToArgs(message);
        print('Received copyPath message: $args');

        final resolvedPaths = _resolveFolderOperationPaths(args);
        await _copyFolderInternal(resolvedPaths.sourcePath, resolvedPaths.destinationPath);

        print('Path copied successfully: ${resolvedPaths.sourcePath} -> ${resolvedPaths.destinationPath}');
        return 'success';
      } catch (e) {
        print('Error handling message copyPath: $e');
        return 'error:0:$e';
      }
    });

    _runtime.onMessage('movePath', (dynamic message) async {
      try {
        final args = _parseMessageToArgs(message);
        print('Received movePath message: $args');

        final resolvedPaths = _resolveFolderOperationPaths(args);
        await _moveFolderInternal(resolvedPaths.sourcePath, resolvedPaths.destinationPath);

        print('Path moved successfully: ${resolvedPaths.sourcePath} -> ${resolvedPaths.destinationPath}');
        return 'success';
      } catch (e) {
        print('Error handling message movePath: $e');
        return 'error:0:$e';
      }
    });
  }

  Map<String, dynamic> _parseMessageToArgs(dynamic message) {
    if (message is String) {
      return _parseJsonMessage(message);
    }
    if (message is Map) {
      return Map<String, dynamic>.from(message);
    }
    throw Exception('Unexpected message type: ${message.runtimeType}');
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
  /// Always returns content with Unix (LF) line endings.
  String _normalizeFileContent(dynamic value) {
    if (value == null) return '';
    final String raw;
    if (value is List) {
      raw = value.map((line) => line?.toString() ?? '').join('\n');
    } else {
      raw = value.toString();
    }
    return raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  String _normalizePath(String input) {
    final expandedPath = _expandEnvironmentVariables(input);
    return Platform.isWindows ? expandedPath.replaceAll('/', '\\') : expandedPath.replaceAll('\\', '/');
  }

  ({String sourcePath, String destinationPath}) _resolveFolderOperationPaths(Map<String, dynamic> args) {
    final directSourcePath = args['sourceFolderPath'] as String?;
    final directDestinationPath = args['destinationFolderPath'] as String?;

    if (directSourcePath != null && directSourcePath.trim().isNotEmpty) {
      if (directDestinationPath == null || directDestinationPath.trim().isEmpty) {
        throw Exception('Missing required parameter: destinationFolderPath');
      }

      return (
        sourcePath: _normalizePath(directSourcePath.trim()),
        destinationPath: _normalizePath(directDestinationPath.trim()),
      );
    }

    final fromFolderPath = args['fromFolderPath'] as String?;
    final fromFolderName = args['fromFolderName'] as String?;
    final toFolderPath = args['toFolderPath'] as String?;
    final toFolderName = args['toFolderName'] as String?;

    if (fromFolderPath == null || fromFolderPath.trim().isEmpty) {
      throw Exception('Missing required parameter: fromFolderPath');
    }
    if (fromFolderName == null || fromFolderName.trim().isEmpty) {
      throw Exception('Missing required parameter: fromFolderName');
    }
    if (toFolderPath == null || toFolderPath.trim().isEmpty) {
      throw Exception('Missing required parameter: toFolderPath');
    }
    if (toFolderName == null || toFolderName.trim().isEmpty) {
      throw Exception('Missing required parameter: toFolderName');
    }

    final sourcePath = _normalizePath('${fromFolderPath.trim()}${Platform.pathSeparator}${fromFolderName.trim()}');
    final destinationPath = _normalizePath('${toFolderPath.trim()}${Platform.pathSeparator}${toFolderName.trim()}');

    return (sourcePath: sourcePath, destinationPath: destinationPath);
  }

  Future<void> _copyFolderInternal(String sourcePath, String destinationPath) async {
    final sourceDirectory = Directory(sourcePath);
    if (!await sourceDirectory.exists()) {
      throw Exception('Source folder does not exist: $sourcePath');
    }

    final destinationDirectory = Directory(destinationPath);
    if (await destinationDirectory.exists()) {
      throw Exception('Destination folder already exists: $destinationPath');
    }

    await _copyDirectoryRecursively(sourceDirectory, destinationDirectory);
  }

  Future<void> _moveFolderInternal(String sourcePath, String destinationPath) async {
    final sourceDirectory = Directory(sourcePath);
    if (!await sourceDirectory.exists()) {
      throw Exception('Source folder does not exist: $sourcePath');
    }

    final destinationDirectory = Directory(destinationPath);
    if (await destinationDirectory.exists()) {
      throw Exception('Destination folder already exists: $destinationPath');
    }

    await destinationDirectory.parent.create(recursive: true);

    try {
      await sourceDirectory.rename(destinationPath);
    } on FileSystemException {
      await _copyDirectoryRecursively(sourceDirectory, destinationDirectory);
      await sourceDirectory.delete(recursive: true);
    }
  }

  Future<void> _copyDirectoryRecursively(Directory source, Directory destination) async {
    await destination.create(recursive: true);

    await for (final entity in source.list(recursive: false, followLinks: false)) {
      final childName = _lastPathSegment(entity.path);
      final targetPath = '${destination.path}${Platform.pathSeparator}$childName';

      if (entity is File) {
        await entity.copy(targetPath);
      } else if (entity is Directory) {
        await _copyDirectoryRecursively(entity, Directory(targetPath));
      } else if (entity is Link) {
        final target = await entity.target();
        await Link(targetPath).create(target, recursive: true);
      }
    }
  }

  String _lastPathSegment(String path) {
    final normalized = path.replaceAll('\\', '/');
    final lastSeparator = normalized.lastIndexOf('/');
    if (lastSeparator == -1) {
      return normalized;
    }
    return normalized.substring(lastSeparator + 1);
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
