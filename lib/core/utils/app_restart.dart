import 'dart:io';

/// Restarts the application by launching a new instance and exiting the current one.
Future<void> restartApp() async {
  final executablePath = Platform.resolvedExecutable;

  // Start a new instance of the app
  await Process.start(executablePath, [], mode: ProcessStartMode.detached);

  // Exit the current instance
  exit(0);
}
