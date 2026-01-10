import 'dart:io';
import 'package:flutter_js/flutter_js.dart';

/// Service for executing JavaScript scripts and translating them to Dart commands
class JsScriptExecutorService {
  late JavascriptRuntime _runtime;
  bool _initialized = false;

  JsScriptExecutorService() {
    _initializeRuntime();
  }

  void _initializeRuntime() {
    try {
      _runtime = getJavascriptRuntime();
      _initialized = true;
    } catch (e) {
      print('Error initializing JS runtime: $e');
      _initialized = false;
    }
  }

  /// Execute a JavaScript script and return the result
  /// The script should return command strings that can be executed
  Future<String?> executeScript(String script) async {
    if (!_initialized) {
      throw Exception('JS Runtime not initialized');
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
    }
  }

  /// Execute an install script and run the resulting command
  Future<ProcessResult> executeInstallScript(String jsScript, {String? workingDirectory}) async {
    final command = await executeScript(jsScript);
    if (command == null || command.isEmpty) {
      throw Exception('Install script returned no command');
    }
    return _executeCommand(command, workingDirectory: workingDirectory);
  }

  /// Execute an uninstall script and run the resulting command
  Future<ProcessResult> executeUninstallScript(String jsScript, {String? workingDirectory}) async {
    final command = await executeScript(jsScript);
    if (command == null || command.isEmpty) {
      throw Exception('Uninstall script returned no command');
    }
    return _executeCommand(command, workingDirectory: workingDirectory);
  }

  /// Execute a play/start script and run the resulting command
  Future<Process> executePlayScript(String jsScript, {String? workingDirectory}) async {
    final command = await executeScript(jsScript);
    if (command == null || command.isEmpty) {
      throw Exception('Play script returned no command');
    }
    return _startProcess(command, workingDirectory: workingDirectory);
  }

  /// Execute a command string (PowerShell on Windows, bash on Unix)
  Future<ProcessResult> _executeCommand(String command, {String? workingDirectory}) async {
    if (Platform.isWindows) {
      return await Process.run('powershell.exe', ['-Command', command], workingDirectory: workingDirectory);
    } else {
      return await Process.run('sh', ['-c', command], workingDirectory: workingDirectory);
    }
  }

  /// Start a process for running a game
  Future<Process> _startProcess(String command, {String? workingDirectory}) async {
    if (Platform.isWindows) {
      return await Process.start(
        'powershell.exe',
        ['-Command', command],
        workingDirectory: workingDirectory,
        mode: ProcessStartMode.detached,
      );
    } else {
      return await Process.start(
        'sh',
        ['-c', command],
        workingDirectory: workingDirectory,
        mode: ProcessStartMode.detached,
      );
    }
  }

  /// Check if a process is running by executable name
  Future<bool> isProcessRunning(String executableName) async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run('powershell.exe', [
          '-Command',
          'Get-Process -Name "$executableName" -ErrorAction SilentlyContinue',
        ]);
        return result.exitCode == 0 && result.stdout.toString().isNotEmpty;
      } else {
        final result = await Process.run('pgrep', [executableName]);
        return result.exitCode == 0;
      }
    } catch (e) {
      return false;
    }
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

  void dispose() {
    if (_initialized) {
      // Flutter JS doesn't require explicit disposal
    }
  }
}
