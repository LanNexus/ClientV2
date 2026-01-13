import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:window_manager/window_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as path;
import 'data/datasources/game_datasource.dart';
import 'data/datasources/api_game_datasource.dart';
import 'data/repositories/game_repository_impl.dart';
import 'data/services/game_storage_service.dart';
import 'data/services/app_settings_service.dart';
import 'data/services/js_script_executor_service.dart';
import 'data/services/game_launcher_service.dart';
import 'presentation/bloc/game/game_bloc.dart';
import 'presentation/bloc/game/game_event.dart';
import 'presentation/pages/server_discovery_page.dart';
import 'presentation/pages/dashboard_page.dart';
import 'presentation/pages/settings_page.dart';
import 'presentation/pages/game_detail_page.dart';
import 'presentation/layouts/shell_layout.dart';
import 'presentation/providers/server_provider.dart';
import 'presentation/providers/download_state_provider.dart';
import 'domain/entities/game.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize window manager
  await windowManager.ensureInitialized();

  // Check for single instance - if another instance exists, focus it and exit
  final isSingleInstance = await _checkSingleInstance();
  if (!isSingleInstance) {
    // Another instance is running, signal it to show and exit this one
    await _signalExistingInstance();
    exit(0);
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

// Global navigator key for accessing context outside of build
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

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

/// Check if there's a signal to show the window
Future<bool> _checkShowSignal() async {
  try {
    final signalFile = File(path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.show'));
    if (await signalFile.exists()) {
      await signalFile.delete();
      return true;
    }
  } catch (e) {
    // Ignore errors
  }
  return false;
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WindowListener, TrayListener, WidgetsBindingObserver {
  final AppSettingsService _settingsService = AppSettingsService();
  static const platform = MethodChannel('com.lannexus.app/titlebar');
  Timer? _signalCheckTimer;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    _initSystemTray();
    _startSignalChecking();
    // Delay to ensure window is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateTitleBarColor();
    });
  }

  /// Start periodic checking for show signals from other instances
  void _startSignalChecking() {
    _signalCheckTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (await _checkShowSignal()) {
        await windowManager.show();
        await windowManager.focus();
      }
    });
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    _updateTitleBarColor();
    // Force rebuild to pick up new system colors
    setState(() {});
  }

  Future<void> _updateTitleBarColor() async {
    if (!Platform.isWindows) return;

    // Get current system brightness
    final brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;

    // Create color scheme based on current brightness
    final colorScheme = ColorScheme.fromSeed(
      contrastLevel: brightness == Brightness.dark ? 0.3 : 0.5,
      dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
      seedColor: Colors.pink,
      brightness: brightness,
    );

    // Use surface container color for title bar
    final titleBarColor = colorScheme.surface;
    final textColor = colorScheme.onSurface;

    try {
      await platform.invokeMethod('setTitleBarColor', {
        'red': (titleBarColor.r * 255.0).round().clamp(0, 255),
        'green': (titleBarColor.g * 255.0).round().clamp(0, 255),
        'blue': (titleBarColor.b * 255.0).round().clamp(0, 255),
        'textRed': (textColor.r * 255.0).round().clamp(0, 255),
        'textGreen': (textColor.g * 255.0).round().clamp(0, 255),
        'textBlue': (textColor.b * 255.0).round().clamp(0, 255),
      });
    } catch (e) {
      debugPrint('Failed to set title bar color: $e');
    }
  }

  @override
  void dispose() {
    _signalCheckTimer?.cancel();
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _initSystemTray() async {
    // Set tray icon - Windows requires .ico format
    // Get the directory where the executable is located
    String exePath = Platform.resolvedExecutable;
    String exeDir = path.dirname(exePath);

    // Try multiple icon locations
    List<String> iconPaths = [
      path.join(exeDir, 'data', 'flutter_assets', 'assets', 'icons', 'icon.ico'),
      path.join(exeDir, 'app_icon.ico'),
      path.join(exeDir, '..', 'windows', 'runner', 'resources', 'app_icon.ico'),
    ];

    String? iconPath;
    for (String tryPath in iconPaths) {
      if (await File(tryPath).exists()) {
        iconPath = tryPath;
        break;
      }
    }

    if (iconPath == null) {
      print('Warning: Could not find tray icon file');
      return;
    }

    await trayManager.setIcon(iconPath);

    // Set tray menu
    Menu menu = Menu(
      items: [
        MenuItem(key: 'show', label: 'Show Window'),
        MenuItem.separator(),
        MenuItem(key: 'exit', label: 'Exit'),
      ],
    );
    await trayManager.setContextMenu(menu);
    await trayManager.setToolTip('LAN Nexus');
  }

  @override
  Future<void> onWindowClose() async {
    // Check if there are active downloads
    final downloadState = DownloadStateProvider();

    if (downloadState.hasActiveDownloads) {
      // Show confirmation dialog for active downloads
      final shouldClose = await _showDownloadConfirmationDialog();

      if (!shouldClose) {
        return; // User cancelled, don't close
      }

      // User confirmed, clean up downloads
      downloadState.clearAll();
    }

    // Check if close to tray is enabled
    final closeToTray = await _settingsService.getCloseToTray();

    if (closeToTray) {
      // Hide window instead of closing - keep tray icon
      await windowManager.hide();
    } else {
      // Actually exit the application and destroy window
      await trayManager.destroy();
      await windowManager.destroy();
    }
  }

  /// Show confirmation dialog when closing with active downloads
  Future<bool> _showDownloadConfirmationDialog() async {
    final downloadState = DownloadStateProvider();
    final gameNames = downloadState.activeGameNames;
    final count = downloadState.activeDownloadCount;

    // Get context from the current navigation
    final context = navigatorKey.currentContext;
    if (context == null) return true; // No context, allow close

    return await showDialog<bool>(
          context: context,
          useRootNavigator: false,
          builder: (context) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.orange),
                SizedBox(width: 16),
                Text('Downloads In Progress'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$count game${count > 1 ? 's are' : ' is'} currently downloading:'),
                const SizedBox(height: 8),
                ...gameNames.map(
                  (name) => Padding(padding: const EdgeInsets.only(left: 16, top: 4), child: Text('• $name')),
                ),
                const SizedBox(height: 16),
                const Text('Are you sure you want to close? Downloads will be cancelled.'),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep Downloading')),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
                child: const Text('Close Anyway'),
              ),
            ],
          ),
        ) ??
        false; // Return false if dialog dismissed
  }

  @override
  void onTrayIconMouseDown() {
    // Show window when tray icon is clicked
    windowManager.show();
  }

  @override
  void onTrayIconRightMouseDown() {
    // Show context menu
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'show') {
      windowManager.show();
      windowManager.focus();
    } else if (menuItem.key == 'exit') {
      windowManager.destroy();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) {
        final dataSource = GameDataSource();
        final storageService = GameStorageService();

        // Initialize JS executor and launcher service
        final jsExecutor = JsScriptExecutorService();
        final launcherService = GameLauncherService(jsExecutor);

        // Create API datasource if a server is selected
        ApiGameDataSource? apiDataSource;
        if (SelectedServer.server != null) {
          final server = SelectedServer.server!;
          // Build baseUrl - omit default ports (443 for https, 80 for http)
          String baseUrl;
          if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
            baseUrl = '${server.protocol}://${server.ipAddress}';
          } else {
            baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
          }
          apiDataSource = ApiGameDataSource(baseUrl: baseUrl);
        }

        final repository = GameRepositoryImpl(dataSource, storageService, apiDataSource: apiDataSource);
        final bloc = GameBloc(repository, launcherService: launcherService)..add(LoadGames(context: context));

        // Listen to WebSocket updates if API datasource is available
        if (apiDataSource != null) {
          apiDataSource.gameUpdates.listen((game) {
            print('Received WebSocket update for game: ${game.name}');
            bloc.add(GameUpdatedFromWebSocket(game));
          });

          apiDataSource.gameDeletions.listen((gameId) {
            print('Received WebSocket deletion for game ID: $gameId');
            bloc.add(GameDeletedFromWebSocket(gameId));
          });
        }

        return bloc;
      },
      child: DynamicColorBuilder(
        key: ValueKey(MediaQuery.platformBrightnessOf(context)),
        builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
          // Use Windows accent color if available, otherwise fallback to pink
          ColorScheme lightColorScheme;
          ColorScheme darkColorScheme;

          if (lightDynamic != null && darkDynamic != null) {
            // Use system colors directly
            lightColorScheme = lightDynamic;
            darkColorScheme = darkDynamic.copyWith(
              surface: const Color(0xFF121212),
              surfaceContainerLowest: const Color(0xFF0D0D0D),
              surfaceContainerLow: const Color(0xFF1A1A1A),
              surfaceContainer: const Color(0xFF202020),
              surfaceContainerHigh: const Color(0xFF2A2A2A),
              surfaceContainerHighest: const Color(0xFF333333),
            );
          } else {
            // Fallback to pink theme
            lightColorScheme = ColorScheme.fromSeed(
              contrastLevel: 0.5,
              dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
              seedColor: Colors.pink,
              brightness: Brightness.light,
            );
            darkColorScheme =
                ColorScheme.fromSeed(
                  contrastLevel: 0.3,
                  dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
                  seedColor: Colors.pink,
                  brightness: Brightness.dark,
                ).copyWith(
                  surface: const Color(0xFF121212),
                  surfaceContainerLowest: const Color(0xFF0D0D0D),
                  surfaceContainerLow: const Color(0xFF1A1A1A),
                  surfaceContainer: const Color(0xFF202020),
                  surfaceContainerHigh: const Color(0xFF2A2A2A),
                  surfaceContainerHighest: const Color(0xFF333333),
                );
          }

          return MaterialApp.router(
            title: 'Flutter Clean Architecture Demo',
            theme: ThemeData(colorScheme: lightColorScheme, useMaterial3: true),
            darkTheme: ThemeData(colorScheme: darkColorScheme, useMaterial3: true),
            themeMode: ThemeMode.system,
            routerConfig: _router,
          );
        },
      ),
    );
  }
}

// Router configuration
final GoRouter _router = GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: '/',
  routes: [
    ShellRoute(
      builder: (context, state, child) {
        return ShellLayout(state: state, child: child);
      },
      routes: [
        GoRoute(path: '/', builder: (context, state) => const ServerDiscoveryPage()),
        GoRoute(path: '/dashboard', builder: (context, state) => const DashboardPage()),
        GoRoute(path: '/settings', builder: (context, state) => const SettingsPage()),
        GoRoute(
          path: '/game/:id',
          builder: (context, state) {
            final game = state.extra as Game;
            return GameDetailPage(game: game, onPlay: () => context.read<GameBloc>().add(LaunchGame(game.id)));
          },
        ),
      ],
    ),
  ],
);
