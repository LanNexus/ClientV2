import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:quickjs_engine/quickjs_engine.dart';

import 'handlers/js_file_system_handlers.dart';
import 'handlers/js_folder_operation_handlers.dart';
import 'handlers/js_game_handlers.dart';
import 'handlers/js_package_handlers.dart';
import 'handlers/js_registry_handlers.dart';
import 'js_bridge_handler_context.dart';

export 'js_bridge_handler_context.dart' show DartCallback;

/// JavaScript helper functions asset path
const String _gameContextHelpersAssetPath =
    'assets/scripts/game_context_helpers.js';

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
    final ctx = JsBridgeHandlerContext(
      runtime: _runtime,
      callbacks: _registeredCallbacks,
    );
    registerGameHandlers(ctx);
    registerRegistryHandlers(ctx);
    registerFileSystemHandlers(ctx);
    registerFolderOperationHandlers(ctx);
    registerPackageHandlers(ctx);
  }

  /// Register a Dart callback that can be called from JS
  void registerCallback(String name, DartCallback callback) {
    _registeredCallbacks[name] = callback;
  }

  /// Unregister a callback
  void unregisterCallback(String name) {
    _registeredCallbacks.remove(name);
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

  Future<String> _loadHelperFunctions() async {
    if (_helperFunctionsCache != null) {
      return _helperFunctionsCache!;
    }

    _helperFunctionsCache = await rootBundle.loadString(
      _gameContextHelpersAssetPath,
    );
    return _helperFunctionsCache!;
  }

  /// Execute a JavaScript script with game context and helper functions
  /// This is the unified way to execute any script (play, install, uninstall)
  /// The script can call helper functions like run() which send messages back to Dart
  Future<void> executeScriptWithContext(
    String script,
    Map<String, dynamic> context,
  ) async {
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
      final result = await _runtime.evaluateAsync(
        "(async function() {$script;})()",
        sourceUrl: 'script.js',
      );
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

    // Build gameContext object — use `let` so JS scripts can update context
    // variables after the context is first set up.
    final contextEntries = context.entries
        .map((e) => 'let ${e.key} = "${jsEscape(e.value)}"')
        .join(';\n');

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
    final exeName = executableName.endsWith('.exe')
        ? executableName
        : '$executableName.exe';

    // Use tasklist which is faster than PowerShell Get-Process
    final result = await Process.run('tasklist', [
      '/FI',
      'IMAGENAME eq $exeName',
      '/NH',
    ], runInShell: false);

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
