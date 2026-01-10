import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:window_manager/window_manager.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:path/path.dart' as path;
import 'data/datasources/game_datasource.dart';
import 'data/datasources/api_game_datasource.dart';
import 'data/repositories/game_repository_impl.dart';
import 'data/services/game_storage_service.dart';
import 'data/services/app_settings_service.dart';
import 'presentation/bloc/game/game_bloc.dart';
import 'presentation/bloc/game/game_event.dart';
import 'presentation/pages/server_discovery_page.dart';
import 'presentation/pages/dashboard_page.dart';
import 'presentation/pages/settings_page.dart';
import 'presentation/providers/server_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize window manager
  await windowManager.ensureInitialized();

  // Configure window
  WindowOptions windowOptions = const WindowOptions(
    size: Size(1280, 720),
    minimumSize: Size(800, 600),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.normal,
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  // Prevent window from closing by default - we'll handle it manually
  await windowManager.setPreventClose(true);

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WindowListener, TrayListener, WidgetsBindingObserver {
  final AppSettingsService _settingsService = AppSettingsService();
  static const platform = MethodChannel('com.lannexus.app/titlebar');

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    trayManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    _initSystemTray();
    // Delay to ensure window is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateTitleBarColor();
    });
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    _updateTitleBarColor();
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
    String iconPath = path.join(exeDir, 'app_icon.ico');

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
        final bloc = GameBloc(repository)..add(LoadGames(context: context));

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
      child: MaterialApp(
        title: 'Flutter Clean Architecture Demo',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            contrastLevel: 0.5,
            dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
            seedColor: Colors.pink,
            brightness: Brightness.light,
          ),
          useMaterial3: true,
        ),
        darkTheme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            contrastLevel: 0.3,
            dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
            seedColor: Colors.pink,
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        themeMode: ThemeMode.system, // Follows system setting, or use ThemeMode.dark to force dark
        initialRoute: '/',
        routes: {
          '/': (context) => const ServerDiscoveryPage(),
          '/dashboard': (context) => const DashboardPage(),
          '/settings': (context) => const SettingsPage(),
        },
      ),
    );
  }
}

// Presentation Layer: Pages
// ...existing code...

// ...existing code...
