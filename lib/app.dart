import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:system_theme/system_theme.dart';
import 'package:window_manager/window_manager.dart';
import 'package:tray_manager/tray_manager.dart' as tray;
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as path;
import 'package:sentry_flutter/sentry_flutter.dart';

import 'main.dart' show navigatorKey;
import 'data/datasources/game_datasource.dart';
import 'data/datasources/api_game_datasource.dart';
import 'data/repositories/game_repository_impl.dart';
import 'data/services/game_storage_service.dart';
import 'data/services/image_cache_service.dart';
import 'data/services/app_settings_service.dart';
import 'data/services/js_script_executor_service.dart';
import 'data/services/game_launcher_service.dart';
import 'data/services/game_session_tracking_service.dart';
import 'data/services/discord_game_presence_service.dart';
import 'presentation/bloc/game/game_bloc.dart';
import 'presentation/bloc/game/game_event.dart';
import 'presentation/bloc/game/game_state.dart';
import 'presentation/bloc/game_schedule/game_schedule_bloc.dart';
import 'presentation/bloc/game_schedule/game_schedule_event.dart';
import 'presentation/pages/server_discovery_page.dart';
import 'presentation/providers/avatar_config_provider.dart';
import 'presentation/pages/dashboard_page.dart';
import 'presentation/pages/settings_page.dart';
import 'presentation/pages/game_detail_page.dart';
import 'presentation/pages/game_schedules_page.dart';
import 'presentation/pages/avatar_editor_page.dart';
import 'presentation/pages/avatar_sync_page.dart';
import 'presentation/pages/welcome_setup_page.dart';
import 'presentation/pages/sip_call_page.dart';
import 'presentation/pages/sip_rooms_page.dart';
import 'presentation/pages/sip_test_page.dart';
import 'presentation/pages/debug_ui_kit_page.dart';
import 'presentation/pages/debug_shared_prefs_page.dart';
import 'presentation/pages/debug_avatar_config_page.dart';
import 'presentation/pages/debug_leak_tracker_page.dart';
import 'presentation/pages/licenses_page.dart';
import 'presentation/pages/downloads_page.dart';
import 'data/datasources/game_schedule_datasource.dart';
import 'data/repositories/game_schedule_repository_impl.dart';
import 'presentation/layouts/title_bar_shell.dart';
import 'presentation/layouts/sidebar_shell.dart';
import 'presentation/providers/server_provider.dart';
import 'core/utils/developer_tools_state.dart';
import 'core/utils/app_logger.dart';
import 'core/utils/game_launch_link.dart';
import 'core/utils/game_launch_check.dart';
import 'core/utils/launch_signal.dart';
import 'core/utils/tray_window_behavior.dart';
import 'core/utils/kde_window_activation.dart';
import 'core/utils/refresh_restored_window.dart';
import 'data/services/auth_service.dart';
import 'presentation/providers/download_state_provider.dart';
import 'presentation/providers/game_launch_popup.dart';
import 'domain/entities/game.dart';

/// Check if there's a signal to show the window
Future<String?> checkShowSignal() async {
  try {
    final signalFile = File(
      path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.show'),
    );
    if (await signalFile.exists()) {
      final contents = await signalFile.readAsString();
      await signalFile.delete();
      return contents;
    }
  } catch (e) {
    // Ignore errors
  }
  return null;
}

class MyApp extends StatefulWidget {
  final String? initialLaunchLink;
  const MyApp({super.key, this.initialLaunchLink});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp>
    with WindowListener, WidgetsBindingObserver {
  final AppSettingsService _settingsService = AppSettingsService();
  late final DiscordGamePresenceService _discordPresence;
  final TrayWindowController _trayWindow = TrayWindowController(
    hide: windowManager.hide,
    show: () => windowManager.show(),
    refreshAfterShow:
        isLinuxWaylandSession(
          isLinux: Platform.isLinux,
          sessionType: Platform.environment['XDG_SESSION_TYPE'],
          gdkBackend: Platform.environment['GDK_BACKEND'],
        )
        ? () => refreshRestoredWindow(
            isMaximized: windowManager.isMaximized,
            getSize: windowManager.getSize,
            setSize: (size) => windowManager.setSize(size),
          )
        : null,
    activateDesktop:
        isLinuxWaylandSession(
              isLinux: Platform.isLinux,
              sessionType: Platform.environment['XDG_SESSION_TYPE'],
              gdkBackend: Platform.environment['GDK_BACKEND'],
            ) &&
            (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '')
                .split(':')
                .any((desktop) => desktop.toUpperCase() == 'KDE')
        ? () async {
            await activateKdeWindow(pid);
          }
        : null,
  );
  static const platform = MethodChannel('com.lannexus.app/titlebar');
  Timer? _signalCheckTimer;
  bool _checkingSignal = false;
  bool _handlingLaunch = false;
  bool _isMaximizedOrFullScreen = false;
  StreamSubscription? _systemThemeSubscription;
  tray.TrayIcon? _trayIcon;
  tray.Image? _trayImage;
  tray.Menu? _trayMenu;
  tray.MenuItem? _showTrayMenuItem;
  tray.MenuItem? _exitTrayMenuItem;

  // The Linux window is frameless (TitleBarStyle.hidden), so edge resizing is
  // provided by DragToResizeArea. Disable it while maximized/fullscreen.
  void _updateResizeEdges({required bool maximizedOrFullScreen}) {
    if (!mounted || _isMaximizedOrFullScreen == maximizedOrFullScreen) return;
    setState(() => _isMaximizedOrFullScreen = maximizedOrFullScreen);
  }

  @override
  void onWindowMaximize() => _updateResizeEdges(maximizedOrFullScreen: true);

  @override
  void onWindowEnterFullScreen() =>
      _updateResizeEdges(maximizedOrFullScreen: true);

  @override
  void onWindowUnmaximize() => _updateResizeEdges(maximizedOrFullScreen: false);

  @override
  void onWindowLeaveFullScreen() =>
      _updateResizeEdges(maximizedOrFullScreen: false);

  @override
  void initState() {
    super.initState();
    _discordPresence = DiscordGamePresenceService(
      onJoinGame: (link) => unawaited(_handleLaunchLink(link.toJoinUri())),
    )..start();
    windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    _initSystemTray();
    _startSignalChecking();

    // Listen for system theme/accent color changes with error handling
    _systemThemeSubscription = SystemTheme.onChange.listen(
      (_) async {
        try {
          await SystemTheme.accentColor.load(); // Reload accent color
          setState(() {}); // Rebuild to pick up new accent color
        } catch (e, stackTrace) {
          Sentry.captureException(
            e,
            stackTrace: stackTrace,
            hint: Hint.withMap({'context': 'System theme change'}),
          );
        }
      },
      onError: (error, stackTrace) {
        Sentry.captureException(
          error,
          stackTrace: stackTrace,
          hint: Hint.withMap({'context': 'System theme stream error'}),
        );
      },
    );

    // Delay to ensure window is ready
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateTitleBarColor();
      if (widget.initialLaunchLink != null) {
        unawaited(_handleLaunchLink(widget.initialLaunchLink!));
      }
    });
  }

  /// Start periodic checking for show signals from other instances
  void _startSignalChecking() {
    _signalCheckTimer = Timer.periodic(const Duration(milliseconds: 500), (
      _,
    ) async {
      if (_checkingSignal) return;
      _checkingSignal = true;
      try {
        final signal = await checkShowSignal();
        if (signal != null) {
          final request = LaunchSignal.decode(signal);
          final activationToken = request.activationToken;
          await _trayWindow.showFromTray();
          var activated = false;
          if (Platform.isLinux) {
            try {
              await const MethodChannel('com.lannexus.app/activation')
                  .invokeMethod<void>('activate', {'token': activationToken});
              activated = true;
            } on MissingPluginException catch (_) {}
          }
          if (!activated) await windowManager.focus();
          for (final renderView in WidgetsBinding.instance.renderViews) {
            renderView.markNeedsPaint();
          }
          WidgetsBinding.instance.scheduleForcedFrame();
          final link = request.link;
          if (link != null && GameLaunchLink.parse(link) != null)
            await _handleLaunchLink(link);
        }
      } finally {
        _checkingSignal = false;
      }
    });
  }

  Future<void> _handleLaunchLink(String value) async {
    final link = GameLaunchLink.parse(value);
    final context = navigatorKey.currentContext;
    if (link == null || context == null || _handlingLaunch) return;
    _handlingLaunch = true;
    try {
      await _trayWindow.showFromTray();
      await windowManager.focus();
      if (!context.mounted) return;
      final auth = AuthService();
      final bloc = context.read<GameBloc>();
      final repository = bloc.repository;
      bool connected() =>
          context.mounted &&
          !bloc.isClosed &&
          SelectedServer.server != null &&
          auth.activeServerId == link.serverId &&
          repository is GameRepositoryImpl &&
          repository.apiDataSource != null &&
          auth.activeOrigin ==
              AuthService.canonicalOrigin(repository.apiDataSource!.baseUrl) &&
          identical(bloc.repository, repository);

      final check = await checkGameLaunch<Game>(
        connected: connected,
        lookup: () async {
          final games = await (repository as GameRepositoryImpl).apiDataSource!
              .fetchGames();
          for (final candidate in games) {
            if (candidate.id == link.gameId)
              return GameStorageService().loadGameWithInstallPath(candidate);
          }
          return null;
        },
      );
      final game = check.game;
      final failure = switch (check.failure) {
        GameLaunchFailure.disconnected =>
          'Connect to the server that sent this request and try again.',
        GameLaunchFailure.changed =>
          'The server connection changed. Try again.',
        GameLaunchFailure.notFound =>
          'This game is not available on the connected server.',
        GameLaunchFailure.unavailable =>
          'Could not verify the game on the connected server.',
        null => null,
      };
      if (!context.mounted) return;
      if (failure != null) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Cannot launch game'),
            content: Text(failure),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
        );
        return;
      }
      final confirmed = await GameLaunchPopup.instance.show(game!);
      if (confirmed == true) {
        if (connected() && !bloc.isClosed) {
          if (link.gameServerId == null) {
            bloc.add(
              LaunchGame(
                link.gameId,
                verifiedGame: game,
                expectedServerId: link.serverId,
                expectedRepository: repository,
              ),
            );
          } else {
            try {
              final launcher = bloc.launcherService;
              if (launcher == null)
                throw Exception('Game launcher is unavailable.');
              await launcher.joinSelectedServer(
                game,
                link.gameServerId!,
                isCurrent: connected,
              );
            } catch (error) {
              if (context.mounted) {
                await showDialog<void>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Cannot join server'),
                    content: Text(
                      error.toString().replaceFirst('Exception: ', ''),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              }
            }
          }
        } else if (context.mounted) {
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Cannot launch game'),
              content: const Text('The server connection changed. Try again.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        }
      }
    } finally {
      _handlingLaunch = false;
    }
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
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;

    // Use system accent color
    final accentColor = SystemTheme.accentColor.accent;
    final seedColor = accentColor != Colors.transparent
        ? accentColor
        : Colors.pink;

    // Create color scheme based on current brightness and system accent color
    final colorScheme = ColorScheme.fromSeed(
      contrastLevel: brightness == Brightness.dark ? 0.3 : 0.5,
      dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
      seedColor: seedColor,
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
      AppLogger.debug('Failed to set title bar color: $e');
    }
  }

  @override
  void dispose() {
    _signalCheckTimer?.cancel();
    _systemThemeSubscription?.cancel();
    unawaited(_discordPresence.dispose());
    windowManager.removeListener(this);
    _disposeSystemTray();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _disposeSystemTray() {
    final trayIcon = _trayIcon;
    _trayIcon = null;
    trayIcon?.dispose();

    _trayMenu?.dispose();
    _trayMenu = null;
    _showTrayMenuItem?.dispose();
    _showTrayMenuItem = null;
    _exitTrayMenuItem?.dispose();
    _exitTrayMenuItem = null;
    _trayImage?.dispose();
    _trayImage = null;
  }

  Future<void> _initSystemTray() async {
    // Set tray icon based on platform
    String exePath = Platform.resolvedExecutable;
    String exeDir = path.dirname(exePath);

    // Platform-specific icon paths
    List<String> iconPaths;
    if (Platform.isMacOS) {
      // macOS uses PNG for tray icons
      iconPaths = [
        path.join(
          exeDir,
          '..',
          'Frameworks',
          'App.framework',
          'Resources',
          'flutter_assets',
          'assets',
          'icons',
          'icon.png',
        ),
        path.join(
          exeDir,
          '..',
          'Frameworks',
          'App.framework',
          'Resources',
          'flutter_assets',
          'assets',
          'icons',
          '48x48.png',
        ),
        path.join(
          exeDir,
          'data',
          'flutter_assets',
          'assets',
          'icons',
          'icon.png',
        ),
        path.join(
          exeDir,
          'data',
          'flutter_assets',
          'assets',
          'icons',
          '48x48.png',
        ),
        'assets/icons/icon.png',
        'assets/icons/48x48.png',
      ];
    } else if (Platform.isWindows) {
      // Windows uses ICO format
      iconPaths = [
        path.join(
          exeDir,
          'data',
          'flutter_assets',
          'assets',
          'icons',
          'icon.ico',
        ),
        path.join(exeDir, 'app_icon.ico'),
        path.join(
          exeDir,
          '..',
          'windows',
          'runner',
          'resources',
          'app_icon.ico',
        ),
      ];
    } else {
      // Linux uses PNG
      iconPaths = [
        path.join(
          exeDir,
          'data',
          'flutter_assets',
          'assets',
          'icons',
          'icon.png',
        ),
        'assets/icons/icon.png',
      ];
    }

    String? iconPath;
    for (String tryPath in iconPaths) {
      if (await File(tryPath).exists()) {
        iconPath = tryPath;
        AppLogger.debug('Found tray icon at: $iconPath');
        break;
      }
    }

    if (iconPath == null) {
      AppLogger.debug('Warning: Could not find tray icon file. Tried paths:');
      for (String tryPath in iconPaths) {
        AppLogger.debug('  - $tryPath');
      }
      return;
    }

    final trayIcon = tray.TrayIcon.create();
    final trayImage = tray.Image.fromFile(iconPath);
    final menu = tray.Menu.create();
    final showItem = tray.MenuItem.createWithLabelAndType(
      'Show Window',
      tray.MenuItemType.normal,
    );
    final exitItem = tray.MenuItem.createWithLabelAndType(
      'Exit',
      tray.MenuItemType.normal,
    );

    if (trayIcon == null ||
        trayImage == null ||
        menu == null ||
        showItem == null ||
        exitItem == null) {
      trayIcon?.dispose();
      trayImage?.dispose();
      menu?.dispose();
      showItem?.dispose();
      exitItem?.dispose();
      AppLogger.debug('Failed to create system tray resources');
      return;
    }

    menu.addItem(showItem);
    menu.addSeparator();
    menu.addItem(exitItem);
    trayIcon.icon = trayImage;
    trayIcon.setTooltip('LAN Nexus');
    trayIcon.setContextMenu(menu);
    trayIcon.setContextMenuTrigger(tray.ContextMenuTrigger.rightClicked);
    trayIcon.setVisible(true);

    showItem.addListener((event) async {
      if (event is tray.MenuItemClickedEvent) {
        await _trayWindow.showFromTray();
        await windowManager.focus();
      }
    });
    exitItem.addListener((event) async {
      if (event is tray.MenuItemClickedEvent) {
        _disposeSystemTray();
        await windowManager.destroy();
        exit(0);
      }
    });
    trayIcon.addListener((event) async {
      if (event is tray.TrayIconClickedEvent ||
          event is tray.TrayIconDoubleClickedEvent) {
        await _trayWindow.showFromTray();
        await windowManager.focus();
      }
    });

    _trayIcon = trayIcon;
    _trayImage = trayImage;
    _trayMenu = menu;
    _showTrayMenuItem = showItem;
    _exitTrayMenuItem = exitItem;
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

    // If the Inno Setup installer is running it writes this sentinel file
    // before sending WM_CLOSE so we know to fully exit instead of hiding.
    if (Platform.isWindows) {
      final tempDir = Platform.environment['TEMP'] ?? '';
      final flagFile = File('$tempDir\\lan_nexus_force_quit');
      if (flagFile.existsSync()) {
        _disposeSystemTray();
        await windowManager.destroy();
        exit(0);
      }
    }

    // Check if close to tray is enabled
    final closeToTray = await _settingsService.getCloseToTray();

    if (closeToTray) {
      await _trayWindow.closeToTray();
    } else {
      // Actually exit the application
      _disposeSystemTray();
      await windowManager.destroy();
      exit(0);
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
                Text(
                  '$count game${count > 1 ? 's are' : ' is'} currently downloading:',
                ),
                const SizedBox(height: 8),
                ...gameNames.map(
                  (name) => Padding(
                    padding: const EdgeInsets.only(left: 16, top: 4),
                    child: Text('• $name'),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Are you sure you want to close? Downloads will be cancelled.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Keep Downloading'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                child: const Text('Close Anyway'),
              ),
            ],
          ),
        ) ??
        false; // Return false if dialog dismissed
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) {
            final dataSource = GameDataSource();
            final storageService = GameStorageService();

            // Initialize JS executor and launcher service
            final jsExecutor = JsScriptExecutorService();

            // Create API datasource if a server is selected
            ApiGameDataSource? apiDataSource;
            if (SelectedServer.server != null) {
              final server = SelectedServer.server!;
              // Build baseUrl - omit default ports (443 for https, 80 for http)
              String baseUrl;
              if ((server.protocol == 'https' && server.port == 443) ||
                  (server.protocol == 'http' && server.port == 80)) {
                baseUrl = '${server.protocol}://${server.ipAddress}';
              } else {
                baseUrl =
                    '${server.protocol}://${server.ipAddress}:${server.port}';
              }
              apiDataSource = ApiGameDataSource(baseUrl: baseUrl);
            }

            // Initialize image cache service
            final imageCacheService = ImageCacheService();
            // Initialize in background - images will load lazily
            imageCacheService.initialize();

            final repository = GameRepositoryImpl(
              dataSource,
              storageService,
              imageCacheService,
              apiDataSource: apiDataSource,
            );

            // Create session tracker - works in both online and offline mode
            // In offline mode, it still tracks PIDs locally but won't send server updates
            GameSessionTrackingService sessionTracker;
            GameLauncherService? launcherService;
            if (SelectedServer.server != null) {
              final server = SelectedServer.server!;
              // Build baseUrl - omit default ports (443 for https, 80 for http)
              String baseUrl;
              if ((server.protocol == 'https' && server.port == 443) ||
                  (server.protocol == 'http' && server.port == 80)) {
                baseUrl = '${server.protocol}://${server.ipAddress}';
              } else {
                baseUrl =
                    '${server.protocol}://${server.ipAddress}:${server.port}';
              }
              sessionTracker = GameSessionTrackingService(
                baseUrl: baseUrl,
                webSocketService: apiDataSource?.webSocketService,
                discordPresence: _discordPresence,
                serverName: () => SelectedServer.server?.serverName,
                fetchGameServerIds: apiDataSource?.fetchGameServerIds,
                onGameStopped: (game) async {
                  await launcherService?.executeStopScript(game);
                  await launcherService?.unassignGameKeyIfNeeded(game.id);
                },
              );
            } else {
              // Offline mode - use dummy URL, tracker will still work for local PID monitoring
              sessionTracker = GameSessionTrackingService(
                baseUrl: 'http://offline',
                discordPresence: _discordPresence,
                serverName: () => SelectedServer.server?.serverName,
                onGameStopped: (game) async {
                  await launcherService?.executeStopScript(game);
                  await launcherService?.unassignGameKeyIfNeeded(game.id);
                },
              );
            }

            launcherService = GameLauncherService(
              jsExecutor,
              sessionTracker: sessionTracker,
              repository: repository,
            );
            final bloc = GameBloc(repository, launcherService: launcherService)
              ..add(LoadGames(context: context));

            return bloc;
          },
        ),
        BlocProvider(
          create: (context) {
            // Create game schedule BLoC if server is selected
            if (SelectedServer.server != null) {
              final server = SelectedServer.server!;
              String baseUrl;
              if ((server.protocol == 'https' && server.port == 443) ||
                  (server.protocol == 'http' && server.port == 80)) {
                baseUrl = '${server.protocol}://${server.ipAddress}';
              } else {
                baseUrl =
                    '${server.protocol}://${server.ipAddress}:${server.port}';
              }
              final dataSource = GameScheduleDataSource(baseUrl: baseUrl);
              final repository = GameScheduleRepositoryImpl(dataSource);
              final gameRepository = context.read<GameBloc>().repository;
              final liveUpdates = gameRepository is GameRepositoryImpl
                  ? gameRepository.apiDataSource?.scheduleSyncRequests
                  : null;
              return GameScheduleBloc(repository, liveUpdates: liveUpdates)
                ..add(const LoadGameSchedules());
            }
            // Return a BLoC with no server (will show error state)
            throw Exception('No server selected for GameScheduleBloc');
          },
        ),
      ],
      child: Builder(
        key: ValueKey(SystemTheme.accentColor.accent.toARGB32()),
        builder: (context) {
          // Use Windows accent color if available, otherwise fallback to pink
          final accentColor = SystemTheme.accentColor.accent;
          final seedColor = accentColor != Colors.transparent
              ? accentColor
              : Colors.pink;

          final lightColorScheme = ColorScheme.fromSeed(
            dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
            contrastLevel: -0.5,
            seedColor: seedColor,
            brightness: Brightness.light,
          ).copyWith(primary: seedColor);

          final darkColorScheme = ColorScheme.fromSeed(
            contrastLevel: -1,
            dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
            seedColor: seedColor,
            brightness: Brightness.dark,
          ).copyWith(primary: seedColor);

          return MaterialApp.router(
            title: 'LAN Nexus',
            theme: _expressiveTheme(lightColorScheme),
            darkTheme: _expressiveTheme(darkColorScheme),
            themeMode: ThemeMode.system,
            debugShowCheckedModeBanner: false,
            routerConfig: router,
            builder: (context, child) {
              // Keep avatar background colour in sync with the current theme so
              // the server-side URL always reflects the user's primaryContainer.
              AvatarConfigProvider().notifyThemeChanged(
                Theme.of(context).colorScheme.primaryContainer,
              );
              final content = child ?? const SizedBox();
              // On Linux the hidden title bar removes the native resize borders,
              // so simulate them with DragToResizeArea (Windows keeps native
              // edge resizing even with a hidden title bar).
              if (Platform.isLinux) {
                return DragToResizeArea(
                  enableResizeEdges: _isMaximizedOrFullScreen ? const [] : null,
                  child: content,
                );
              }
              return content;
            },
          );
        },
      ),
    );
  }
}

// Material 3 Expressive-leaning theme: larger rounded shapes, bolder type, springy motion.
ThemeData _expressiveTheme(ColorScheme colorScheme) {
  final base = ThemeData(colorScheme: colorScheme, useMaterial3: true);
  final text = base.textTheme;
  RoundedRectangleBorder rounded(double r) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));

  return base.copyWith(
    textTheme: text.copyWith(
      displayLarge: text.displayLarge?.copyWith(fontWeight: FontWeight.w700),
      displayMedium: text.displayMedium?.copyWith(fontWeight: FontWeight.w700),
      displaySmall: text.displaySmall?.copyWith(fontWeight: FontWeight.w700),
      headlineLarge: text.headlineLarge?.copyWith(fontWeight: FontWeight.w700),
      headlineMedium: text.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    cardTheme: CardThemeData(shape: rounded(24), clipBehavior: Clip.antiAlias),
    dialogTheme: DialogThemeData(shape: rounded(28)),
    bottomSheetTheme: const BottomSheetThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 48),
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 48),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size(64, 48),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: const StadiumBorder()),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: rounded(20),
    ),
    chipTheme: ChipThemeData(shape: rounded(12)),
    navigationBarTheme: NavigationBarThemeData(
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStatePropertyAll(
        text.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      indicatorShape: StadiumBorder(),
    ),
    switchTheme: SwitchThemeData(
      thumbIcon: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Icon(Icons.check_rounded)
            : null,
      ),
    ),
    sliderTheme: const SliderThemeData(
      // ignore: deprecated_member_use
      year2023: false,
      trackHeight: 16,
      showValueIndicator: ShowValueIndicator.onDrag,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: rounded(16),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

// Router configuration
final GoRouter router = GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: '/',
  observers: [
    SentryNavigatorObserver(), // Track navigation events in Sentry
  ],
  redirect: (context, state) async {
    final settingsService = AppSettingsService();
    final setupCompleted = await settingsService.getSetupCompleted();
    final isOnSetupPage = state.matchedLocation == '/welcome-setup';

    // If setup not completed and not on setup page, redirect to setup
    if (!setupCompleted && !isOnSetupPage) {
      return '/welcome-setup';
    }

    // If setup completed and on setup page, redirect to home
    if (setupCompleted && isOnSetupPage) {
      return '/';
    }

    return null; // No redirect needed
  },
  errorBuilder: (context, state) {
    // Report navigation errors to Sentry
    Sentry.captureMessage(
      'Navigation error: ${state.error}',
      level: SentryLevel.warning,
    );
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            Text('Navigation Error: ${state.error}'),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/'),
              child: const Text('Go Home'),
            ),
          ],
        ),
      ),
    );
  },
  routes: [
    ShellRoute(
      builder: (context, state, child) {
        return TitleBarShell(state: state, child: child);
      },
      routes: [
        GoRoute(
          path: '/avatar-editor',
          pageBuilder: (context, state) => CustomTransitionPage(
            key: state.pageKey,
            child: const AvatarEditorPage(),
            transitionDuration: const Duration(milliseconds: 600),
            reverseTransitionDuration: const Duration(milliseconds: 600),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  return FadeTransition(
                    opacity: CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeInOutCubic,
                    ),
                    child: child,
                  );
                },
          ),
        ),
        GoRoute(
          path: '/avatar-sync',
          pageBuilder: (context, state) {
            final extra = state.extra as Map<String, dynamic>?;
            return CustomTransitionPage(
              key: state.pageKey,
              child: AvatarSyncPage(
                localAvatarUrl: extra?['localAvatarUrl'] as String?,
                serverAvatarUrl: extra?['serverAvatarUrl'] as String?,
              ),
              transitionDuration: const Duration(milliseconds: 600),
              reverseTransitionDuration: const Duration(milliseconds: 600),
              transitionsBuilder:
                  (context, animation, secondaryAnimation, child) {
                    return FadeTransition(
                      opacity: CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeInOutCubic,
                      ),
                      child: child,
                    );
                  },
            );
          },
        ),
        ShellRoute(
          pageBuilder: (context, state, child) {
            // Check if we want slow transition via query parameter
            final slowTransition =
                state.uri.queryParameters['transition'] == 'slow';

            if (slowTransition) {
              // Use slow transition when coming from avatar-sync
              return CustomTransitionPage(
                key: state.pageKey,
                child: SidebarShell(state: state, child: child),
                transitionDuration: const Duration(milliseconds: 600),
                reverseTransitionDuration: const Duration(milliseconds: 600),
                transitionsBuilder:
                    (context, animation, secondaryAnimation, child) {
                      return FadeTransition(
                        opacity: CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeInOutCubic,
                        ),
                        child: child,
                      );
                    },
              );
            } else {
              // Default: no transition for shell (only child pages transition)
              return NoTransitionPage(
                child: SidebarShell(state: state, child: child),
              );
            }
          },
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => const ServerDiscoveryPage(),
            ),
            GoRoute(
              path: '/dashboard',
              builder: (context, state) => const DashboardPage(),
            ),
            GoRoute(
              path: '/downloads',
              builder: (context, state) => const DownloadsPage(),
            ),
            GoRoute(
              path: '/schedules',
              builder: (context, state) => const GameSchedulesPage(),
            ),
            GoRoute(
              path: '/settings',
              redirect: (context, state) => '/settings/general',
            ),
            GoRoute(
              path: '/settings/:section',
              builder: (context, state) {
                final section = state.pathParameters['section'] ?? 'general';
                return SettingsPage(key: ValueKey(section), section: section);
              },
            ),
            GoRoute(
              path: '/licenses',
              builder: (context, state) => const LicensesPage(),
            ),
            GoRoute(
              path: '/sip-call',
              builder: (context, state) => const SipCallPage(),
            ),
            GoRoute(
              path: '/sip-rooms',
              builder: (context, state) => SipRoomsPage(
                initialRoomId: state.uri.queryParameters['room'],
              ),
            ),
            GoRoute(
              path: '/sip-test',
              builder: (context, state) => const SipTestPage(),
            ),
            GoRoute(
              path: '/debug-ui-kit',
              redirect: (context, state) {
                if (kDebugMode || DeveloperToolsState().isUnlocked) return null;
                return '/settings/developer';
              },
              builder: (context, state) => const DebugUiKitPage(),
            ),
            GoRoute(
              path: '/debug-shared-prefs',
              redirect: (context, state) {
                if (kDebugMode || DeveloperToolsState().isUnlocked) return null;
                return '/settings/developer';
              },
              builder: (context, state) => const DebugSharedPrefsPage(),
            ),
            GoRoute(
              path: '/debug-avatar-config',
              redirect: (context, state) {
                if (kDebugMode || DeveloperToolsState().isUnlocked) return null;
                return '/settings/developer';
              },
              builder: (context, state) => const DebugAvatarConfigPage(),
            ),
            GoRoute(
              path: '/debug-leak-tracker',
              redirect: (context, state) {
                if (kDebugMode || DeveloperToolsState().isUnlocked) return null;
                return '/settings/developer';
              },
              builder: (context, state) => const DebugLeakTrackerPage(),
            ),
            GoRoute(
              path: '/game/:id',
              builder: (context, state) {
                try {
                  final game = state.extra as Game?;
                  if (game != null) {
                    return GameDetailPage(
                      game: game,
                      onPlay: () =>
                          context.read<GameBloc>().add(LaunchGame(game.id)),
                    );
                  }

                  // Load game from BLoC state by id
                  final gameId = state.pathParameters['id'];
                  if (gameId == null) {
                    return const Scaffold(
                      body: Center(child: Text('Invalid game ID')),
                    );
                  }

                  return BlocBuilder<GameBloc, GameState>(
                    builder: (context, blocState) {
                      if (blocState is GameLoaded) {
                        try {
                          final foundGame = blocState.games.firstWhere(
                            (g) => g.id == gameId,
                            orElse: () => throw StateError('Game not found'),
                          );
                          return GameDetailPage(
                            game: foundGame,
                            onPlay: () => context.read<GameBloc>().add(
                              LaunchGame(foundGame.id),
                            ),
                          );
                        } catch (e, stackTrace) {
                          Sentry.captureException(
                            e,
                            stackTrace: stackTrace,
                            hint: Hint.withMap({
                              'gameId': gameId,
                              'context': 'Game lookup in BLoC',
                            }),
                          );
                          return Scaffold(
                            body: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.error_outline, size: 64),
                                  const SizedBox(height: 16),
                                  Text('Game not found: $gameId'),
                                  const SizedBox(height: 16),
                                  FilledButton(
                                    onPressed: () => context.go('/dashboard'),
                                    child: const Text('Back to Dashboard'),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                      }
                      return const Scaffold(
                        body: Center(child: CircularProgressIndicator()),
                      );
                    },
                  );
                } catch (e, stackTrace) {
                  Sentry.captureException(
                    e,
                    stackTrace: stackTrace,
                    hint: Hint.withMap({
                      'route': '/game/:id',
                      'context': 'Game detail route builder',
                    }),
                  );
                  return Scaffold(
                    body: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            size: 64,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 16),
                          Text('Error loading game: ${e.toString()}'),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => context.go('/dashboard'),
                            child: const Text('Back to Dashboard'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ],
    ),
    // Welcome setup route (outside ShellRoute so it doesn't show navigation)
    GoRoute(
      path: '/welcome-setup',
      pageBuilder: (context, state) => CustomTransitionPage(
        key: state.pageKey,
        child: const WelcomeSetupPage(),
        transitionDuration: const Duration(milliseconds: 600),
        reverseTransitionDuration: const Duration(milliseconds: 600),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeInOutCubic,
            ),
            child: child,
          );
        },
      ),
    ),
  ],
);
