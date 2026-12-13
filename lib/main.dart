import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:leak_tracker/leak_tracker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:system_theme/system_theme.dart';
import 'package:window_manager/window_manager.dart';
import 'package:path/path.dart' as path;

import 'app.dart';
import 'core/commands/command_handler.dart';
import 'core/utils/app_logger.dart';
import 'core/utils/exit_codes.dart';
import 'core/utils/game_launch_link.dart';
import 'core/utils/launch_signal.dart';
import 'core/utils/sentry_bloc_observer.dart';
import 'data/services/app_settings_service.dart';
import 'data/services/sip_backend_service.dart';
import 'data/services/umu_launcher_service.dart';

import 'package:sentry_flutter/sentry_flutter.dart';

// Global navigator key for Sentry feedback
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

const bool _sentrySdkDebugLogs = bool.fromEnvironment(
  'SENTRY_SDK_DEBUG_LOGS',
  defaultValue: false,
);

void main(List<String> args) async {
  SharedPreferences.setPrefix('ln.');
  // Check for command-line commands BEFORE any initialization or singleton checks
  if (args.isNotEmpty && args[0] == '--command') {
    try {
      final normalizedArgs = _normalizeCommandArgs(args);
      await handleCommand(normalizedArgs);
    } catch (e, stackTrace) {
      stderr.writeln('Error handling command: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Command handling',
          'args': args.toString(),
        }),
      );
      exit(ExitCode.unknownError);
    }
    exit(ExitCode.noCommandSpecified);
  }

  final launchLink = args.length == 1 && GameLaunchLink.parse(args.first) != null ? args.first : null;
  final discordLaunch = args.length == 1 &&
      Uri.tryParse(args.first)?.scheme ==
          'discord-${const String.fromEnvironment('DISCORD_APPLICATION_ID', defaultValue: '1569704982041596055')}';

  final isSingleInstance = await _checkSingleInstance();
  if (!isSingleInstance && (!kDebugMode || launchLink != null || discordLaunch)) {
    await _signalExistingInstance(launchLink);
    exit(0);
  }

  SentryWidgetsFlutterBinding.ensureInitialized();

  // Start leak tracking in debug/profile mode only
  if (!kReleaseMode) {
    LeakTracking.start();
  }

  // Set up BLoC observer for Sentry
  Bloc.observer = SentryBlocObserver();

  // Initialize SystemTheme to access accent colors
  await SystemTheme.accentColor.load();

  // Keep Flutter's in-memory image cache bounded to reduce RAM growth on long sessions.
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = 250;
  imageCache.maximumSizeBytes = 120 * 1024 * 1024;

  // Initialize window manager
  await windowManager.ensureInitialized();

  if (Platform.isLinux) {
    unawaited(
      UmuLauncherService()
          .ensureAvailable()
          .then((path) {
            AppLogger.debug('umu-launcher ready: $path');
          })
          .catchError((Object error) {
            AppLogger.debug('umu-launcher bootstrap deferred: $error');
          }),
    );
  }

  // Configure window
  final WindowOptions windowOptions = WindowOptions(
    size: const Size(1280, 720),
    minimumSize: const Size(800, 600),
    center: true,
    backgroundColor: Platform.isLinux ? Colors.black : Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: Platform.isWindows || Platform.isLinux
        ? TitleBarStyle.hidden
        : null,
  );

  if (Platform.isMacOS) {
    // On macOS, don't use waitUntilReadyToShow to avoid overriding native settings
    await windowManager.show();
    await windowManager.focus();
    await windowManager.setSize(windowOptions.size!);
    await windowManager.setMinimumSize(windowOptions.minimumSize!);
    await windowManager.center();
  } else {
    windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  // Prevent window from closing by default - we'll handle it manually
  await windowManager.setPreventClose(true);

  // Set up global error handler for platform channel errors (especially microphone access issues)
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);

    // Check if this is a UTF-8 decoding error from media device access
    if (details.exception is FormatException) {
      final formatError = details.exception as FormatException;
      if (details.stack.toString().contains('getUserMedia') ||
          details.stack.toString().contains('MediaDevice') ||
          formatError.toString().contains('Unexpected extension byte')) {
        AppLogger.debug('🎤 Microphone error detected in FlutterError.onError');
        // Route to microphone error stream
        try {
          SipBackendService.instance.emitMicrophoneError(
            'Unable to access microphone. This may be caused by special characters in your audio device name. '
            'Try renaming your audio devices to use only standard characters, or select a different default microphone in your system settings.',
          );
          AppLogger.debug('🎤 Microphone error emitted successfully');
        } catch (e) {
          AppLogger.debug('🎤 Failed to emit microphone error: $e');
        }
      }
    }

    Sentry.captureException(details.exception, stackTrace: details.stack);
  };

  // Handle async errors not caught by FlutterError.onError
  PlatformDispatcher.instance.onError = (error, stack) {
    // Check if this is a UTF-8 decoding error from media device access
    if (error is FormatException) {
      if (stack.toString().contains('getUserMedia') ||
          stack.toString().contains('MediaDevice') ||
          stack.toString().contains('mediadevices_impl') ||
          error.toString().contains('Unexpected extension byte')) {
        AppLogger.debug(
          '🎤 Microphone error detected in PlatformDispatcher.onError',
        );
        // Route to microphone error stream
        try {
          SipBackendService.instance.emitMicrophoneError(
            'Unable to access microphone. This may be caused by special characters in your audio device name. '
            'Try renaming your audio devices to use only standard characters, or select a different default microphone in your system settings.',
          );
          AppLogger.debug('🎤 Microphone error emitted successfully');
        } catch (e) {
          AppLogger.debug('🎤 Failed to emit microphone error: $e');
        }
      }
    }

    Sentry.captureException(error, stackTrace: stack);
    return true; // Prevent the error from propagating
  };

  // Check if Sentry error reporting is enabled
  final settingsService = AppSettingsService();
  final sentryEnabled = await settingsService.getSentryErrorReporting();

  if (sentryEnabled) {
    await SentryFlutter.init((options) {
      options.dsn = 'https://d1850f981731320c681f5b702a153667@o4510737410228224.ingest.de.sentry.io/4510737411539024';

      // Performance monitoring
      options.tracesSampleRate = kDebugMode
          ? 0.1
          : 0.2; // Lower volume in debug to avoid quota/rate-limit churn

      // Session Replay - capture video-like recordings of user sessions
      options.replay.sessionSampleRate = kDebugMode
          ? 0.0
          : 0.1; // Disable in debug by default to reduce noise
      options.replay.onErrorSampleRate =
          1.0; // Always capture replay when errors occur

      // Environment and release info
      options.environment = kDebugMode ? 'development' : 'production';
      options.dist = '1';

      // Error tracking enhancements
      options.attachScreenshot =
          !kDebugMode; // Keep debug payloads smaller to reduce rate limiting
      options.attachViewHierarchy =
          !kDebugMode; // Keep debug payloads smaller to reduce rate limiting
      options.enableAutoSessionTracking = true; // Track app sessions
      options.screenshotQuality =
          SentryScreenshotQuality.high; // High quality screenshots
      options.enableUserInteractionTracing =
          !kDebugMode; // Reduce debug event volume
      // Breadcrumbs - track user actions leading to errors
      options.maxBreadcrumbs = 100; // Keep more breadcrumbs
      options.enableUserInteractionBreadcrumbs =
          true; // Track taps, scrolls, etc.
      options.enableAutoPerformanceTracing =
          true; // Track route changes automatically
      // Debug information
      options.debug = _sentrySdkDebugLogs; // Opt-in via --dart-define=SENTRY_SDK_DEBUG_LOGS=true
      options.diagnosticLevel = _sentrySdkDebugLogs
          ? SentryLevel.debug
          : SentryLevel.info;

      // Source context - include surrounding code lines in stack traces
      options.attachStacktrace = true;
      options.sendDefaultPii =
          true; // Allow sending text, images, and UI data for better debugging
      options.maxAttachmentSize =
          20 * 1024 * 1024; // 20MB for screenshots and attachments

      // Platform-specific context
      options.beforeSend = (event, hint) async {
        // Add custom context directly
        event.contexts.app = SentryApp(
          name: 'LAN Nexus',
          version: '1.0.0',
          build: '1',
        );

        // Add platform tags directly
        event.tags ??= {};
        event.tags!['platform'] = Platform.operatingSystem;
        event.tags!['platform_version'] = Platform.operatingSystemVersion;
        event.tags!['locale'] = Platform.localeName;

        // Filter out sample/test exceptions in production
        if (!kDebugMode) {
          final exceptionString = event.exceptions?.firstOrNull?.value ?? '';
          if (exceptionString.contains('sample exception') ||
              exceptionString.contains('test event')) {
            return null; // Don't send test exceptions in production
          }
        }

        return event;
      };

      // Add breadcrumbs for better error context
      options.beforeBreadcrumb = (breadcrumb, hint) {
        // You can filter or modify breadcrumbs here
        return breadcrumb;
      };
    }, appRunner: () => runApp(SentryWidget(child: MyApp(initialLaunchLink: launchLink))));
  } else {
    // Run app without Sentry
    runApp(MyApp(initialLaunchLink: launchLink));
  }
}

/// Normalize command arguments (e.g., decode base64 payloads)
List<String> _normalizeCommandArgs(List<String> args) {
  final base64Index = args.indexOf('--base64');
  if (base64Index == -1) return args;

  if (base64Index + 1 >= args.length) {
    stderr.writeln('Error: Missing base64 argument');
    exit(ExitCode.missingArguments);
  }

  try {
    final decoded = utf8.decode(base64Decode(args[base64Index + 1]));
    // Expected format: --command <commandName> --base64 <payload>
    if (base64Index == 2 && args.length >= 2) {
      return [args[0], args[1], decoded, ...args.sublist(base64Index + 2)];
    }

    // Fallback: inject decoded payload after command name
    final normalized = <String>[args[0], args[1], decoded];
    if (base64Index + 2 < args.length) {
      normalized.addAll(args.sublist(base64Index + 2));
    }
    return normalized;
  } on FormatException catch (e) {
    stderr.writeln('Error: Invalid base64 argument: $e');
    exit(ExitCode.jsonParseError);
  }
}

/// Check if another instance is already running using a lock file
Future<bool> _checkSingleInstance() async {
  try {
    final lockFile = File(
      path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.lock'),
    );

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
  } catch (e, stackTrace) {
    AppLogger.debug('Error checking single instance: $e');
    await Sentry.captureException(
      e,
      stackTrace: stackTrace,
      hint: Hint.withMap({'context': 'Single instance check'}),
    );
    return true; // Assume single instance on error
  }
}

/// Check if a process with the given PID is running
Future<bool> _isProcessRunning(int processId) async {
  try {
    if (Platform.isWindows) {
      final result = await Process.run('tasklist', [
        '/FI',
        'PID eq $processId',
        '/NH',
      ], runInShell: false);
      return result.exitCode == 0 &&
          !result.stdout.toString().contains('No tasks') &&
          result.stdout.toString().contains(processId.toString());
    } else {
      final result = await Process.run('ps', ['-p', processId.toString()]);
      return result.exitCode == 0;
    }
  } catch (e, stackTrace) {
    await Sentry.captureException(
      e,
      stackTrace: stackTrace,
      hint: Hint.withMap({
        'context': 'Process running check',
        'pid': processId.toString(),
      }),
    );
    return false;
  }
}

/// Signal the existing instance to show and focus itself
Future<void> _signalExistingInstance(String? launchLink) async {
  try {
    final signalFile = File(
      path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.show'),
    );
    await signalFile.writeAsString(
      LaunchSignal(
        link: launchLink,
        activationToken: Platform.isLinux
            ? Platform.environment['LAN_NEXUS_ACTIVATION_TOKEN']
            : null,
      ).encode(),
    );
  } catch (e, stackTrace) {
    AppLogger.debug('Error signaling existing instance: $e');
    await Sentry.captureException(
      e,
      stackTrace: stackTrace,
      hint: Hint.withMap({'context': 'Signaling existing instance'}),
    );
  }
}
