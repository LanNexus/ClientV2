import 'dart:io';
import 'package:flutter_js/flutter_js.dart';

/// Callback function type for JS-to-Dart communication
typedef DartCallback = Future<dynamic> Function(Map<String, dynamic> args);

/// Service for executing JavaScript scripts and translating them to Dart commands
class JsScriptExecutorService {
  late JavascriptRuntime _runtime;
  bool _initialized = false;
  final Map<String, DartCallback> _registeredCallbacks = {};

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
    _runtime.onMessage('run', (args) {
      try {
        _registeredCallbacks['run']!(args);
      } catch (e) {
        print('Error handling message run: $e');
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

  /// Execute a JavaScript script with game context and helper functions
  /// This is the unified way to execute any script (play, install, uninstall)
  /// The script can call helper functions like run() which send messages back to Dart
  void executeScriptWithContext(String script, Map<String, dynamic> context) {
    // Re-initialize runtime for fresh execution
    if (!_initialized) {
      _initializeRuntime();
    }

    if (!_initialized) {
      throw Exception('JS Runtime failed to initialize');
    }

    try {
      // Build the context and helper functions
      final contextScript = _buildContextScript(context);

      // Execute context setup
      final contextResult = _runtime.evaluate(contextScript);
      if (contextResult.isError) {
        throw Exception('Context setup error: ${contextResult.stringResult}');
      }

      // Execute the user script directly
      final result = _runtime.evaluate('''(async function() {
          $script
        })();''');
      if (result.isError) {
        throw Exception('JS execution error: ${result.stringResult}');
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
  String _buildContextScript(Map<String, dynamic> context) {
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
    final contextEntries = context.entries.map((e) => '        ${e.key}: "${jsEscape(e.value)}"').join(',\n');

    return '''
      var gameContext = {
        $contextEntries
      };
      
      // Helper function: run() - launches the game executable
      function run(options) {
        var executable = gameContext.executable;
        var workingDir = options?.workingDir || gameContext.installPath;
        
        var message = JSON.stringify({
          executable: executable,
          workingDir: workingDir
        });
        
        sendMessage('run', message);
        return true;
      }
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
