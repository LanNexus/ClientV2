import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:system_theme/system_theme.dart';
import 'package:window_manager/window_manager.dart';
import 'package:path/path.dart' as path;
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize SystemTheme to access accent colors
  await SystemTheme.accentColor.load();

  // Initialize window manager
  await windowManager.ensureInitialized();

  // Check for single instance - if another instance exists, focus it and exit
  final isSingleInstance = await _checkSingleInstance();
  if (!isSingleInstance) {
    // Another instance is running, signal it to show and exit this one
    if (!kDebugMode) {
      await _signalExistingInstance();
      exit(0);
    }
  }

  // Configure window
  WindowOptions windowOptions = const WindowOptions(
    size: Size(1280, 720),
    minimumSize: Size(800, 600),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  // Prevent window from closing by default - we'll handle it manually
  await windowManager.setPreventClose(true);

  runApp(const MyApp());
}

/// Check if another instance is already running using a lock file
Future<bool> _checkSingleInstance() async {
  try {
    final lockFile = File(path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.lock'));

    // Try to create lock file exclusively
    if (await lockFile.exists()) {
      // Check if the process in the lock file is still running
      final pidStr = await lockFile.readAsString();
      final pid = int.tryParse(pidStr.trim());

      if (pid != null && await _isProcessRunning(pid)) {
        return false; // Another instance is running
      }

      // Lock file exists but process is dead, clean it up
      await lockFile.delete();
    }

    // Write our PID to the lock file
    await lockFile.writeAsString(pid.toString());
    return true; // We are the first instance
  } catch (e) {
    print('Error checking single instance: $e');
    return true; // Assume single instance on error
  }
}

/// Check if a process with the given PID is running
Future<bool> _isProcessRunning(int processId) async {
  try {
    if (Platform.isWindows) {
      final result = await Process.run('tasklist', ['/FI', 'PID eq $processId', '/NH'], runInShell: false);
      return result.exitCode == 0 &&
          !result.stdout.toString().contains('No tasks') &&
          result.stdout.toString().contains(processId.toString());
    } else {
      final result = await Process.run('ps', ['-p', processId.toString()]);
      return result.exitCode == 0;
    }
  } catch (e) {
    return false;
  }
}

/// Signal the existing instance to show and focus itself
Future<void> _signalExistingInstance() async {
  try {
    final signalFile = File(path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.show'));
    await signalFile.writeAsString(DateTime.now().millisecondsSinceEpoch.toString());
  } catch (e) {
    print('Error signaling existing instance: $e');
  }
}
