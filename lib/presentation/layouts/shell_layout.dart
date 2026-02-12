import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../widgets/custom_title_bar.dart';
import '../../domain/entities/game.dart';
import '../providers/server_provider.dart';
import '../providers/avatar_config_provider.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';

import '../../data/datasources/game_datasource.dart';
import '../../data/repositories/game_repository_impl.dart';
import '../../data/services/game_storage_service.dart';
import '../../data/services/image_cache_service.dart';

import '../../data/services/dicebear_avatar_service.dart';

/// Shell layout that wraps all pages with a persistent custom title bar
class ShellLayout extends StatefulWidget {
  final Widget child;
  final GoRouterState state;

  const ShellLayout({super.key, required this.child, required this.state});

  @override
  State<ShellLayout> createState() => _ShellLayoutState();
}

class _ShellLayoutState extends State<ShellLayout> with SingleTickerProviderStateMixin {
  bool drawerOpen = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late AnimationController _animationController;
  String _previousLocation = '';

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _previousLocation = widget.state.uri.toString();

    // Set initial state without animation
    if (_previousLocation == '/settings' || _previousLocation.startsWith('/game/')) {
      _animationController.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(ShellLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newLocation = widget.state.uri.toString();
    final oldLocation = oldWidget.state.uri.toString();

    if (oldLocation != newLocation) {
      _previousLocation = newLocation;

      final oldIsMenu = oldLocation == '/' || oldLocation == '/dashboard';
      final newIsMenu = newLocation == '/' || newLocation == '/dashboard';
      final oldIsBack =
          oldLocation == '/settings' || oldLocation == '/avatar-editor' || oldLocation.startsWith('/game/');
      final newIsBack =
          newLocation == '/settings' || newLocation == '/avatar-editor' || newLocation.startsWith('/game/');

      // Animate forward when going from menu page to back page
      if (oldIsMenu && newIsBack) {
        _animationController.forward();
      }
      // Animate reverse when going from back page to menu page
      else if (oldIsBack && newIsMenu) {
        _animationController.reverse();
      }
      // Set state without animation for other cases
      else if (newIsMenu && _animationController.value > 0) {
        _animationController.value = 0;
      } else if (newIsBack && _animationController.value < 1.0) {
        _animationController.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  bool _shouldUseWhiteLogo(Color backgroundColor) {
    // Use white logo if background is dark or near hot pink
    final HSLColor hsl = HSLColor.fromColor(backgroundColor);

    // Check if color is in pink/magenta hue range (300-360 degrees) with high saturation
    final isHotPink = hsl.hue >= 250 && hsl.hue <= 360 || hsl.hue <= 40 && hsl.saturation >= 0.5;

    // Use white logo if dark background or if already hot pink
    return isHotPink;
  }

  String _getTitleForRoute(String location) {
    if (location == '/') {
      return 'LAN Nexus - Server Discovery';
    } else if (location == '/dashboard') {
      return 'LAN Nexus - Game Library';
    } else if (location == '/schedules') {
      return 'LAN Nexus - Game Schedules';
    } else if (location == '/settings') {
      return 'LAN Nexus - Settings';
    } else if (location == '/avatar-editor') {
      return 'LAN Nexus - Avatar Editor';
    } else if (location.startsWith('/game/')) {
      // Try to get game from extra
      final game = widget.state.extra as Game?;
      if (game != null) {
        return 'LAN Nexus - ${game.name}';
      }
      return 'LAN Nexus - Game Details';
    }
    return 'LAN Nexus';
  }

  Widget? _getLeadingForRoute(BuildContext context, String location) {
    if (location == '/' || location == '/dashboard' || location == '/schedules') {
      return IconButton(
        padding: const EdgeInsets.only(right: 0),
        icon: AnimatedIcon(icon: AnimatedIcons.menu_arrow, progress: _animationController),
        onPressed: () {
          if (drawerOpen) {
            Navigator.pop(context);
          } else {
            _scaffoldKey.currentState?.openDrawer();
          }
        },
      );
    } else if (location == '/settings' || location == '/avatar-editor' || location.startsWith('/game/')) {
      return IconButton(
        padding: const EdgeInsets.all(0),
        icon: AnimatedIcon(icon: AnimatedIcons.menu_arrow, progress: _animationController),
        onPressed: () {
          context.pop();
        },
      );
    }
    return null;
  }

  Widget? _getDrawerForRoute(BuildContext context, String location) {
    if (location == '/' || location == '/dashboard' || location == '/schedules') {
      final colorScheme = Theme.of(context).colorScheme;
      final isOnDiscovery = location == '/';
      final isOnDashboard = location == '/dashboard';
      final isOnSchedules = location == '/schedules';
      final hasSelectedServer = SelectedServer.server != null;
      final avatarProvider = AvatarConfigProvider();
      bool isAvatarHovered = false;

      return Drawer(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  DrawerHeader(
                    decoration: BoxDecoration(color: colorScheme.primaryContainer),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Image.asset(
                          _shouldUseWhiteLogo(colorScheme.primaryContainer)
                              ? 'assets/logo-white.png'
                              : 'assets/logo.png',
                          width: 150,
                          fit: BoxFit.contain,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: StatefulBuilder(
                            builder: (context, setState) {
                              return MouseRegion(
                                cursor: SystemMouseCursors.click,
                                onEnter: (_) => setState(() => isAvatarHovered = true),
                                onExit: (_) => setState(() => isAvatarHovered = false),
                                child: GestureDetector(
                                  onTap: () {
                                    Navigator.pop(context); // Close drawer first
                                    context.push('/avatar-editor');
                                  },
                                  child: Stack(
                                    children: [
                                      Hero(
                                        tag: 'avatar-hero',
                                        child: AnimatedBuilder(
                                          animation: avatarProvider,
                                          builder: (context, child) {
                                            return Container(
                                              child: DiceBearAvatarService.toCircularAvatar(
                                                avatarProvider.createAvatar(
                                                  size: 200,
                                                  backgroundColor: colorScheme.primary,
                                                ),
                                                radius: 35,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      Positioned(
                                        bottom: 0,
                                        right: 0,
                                        child: AnimatedOpacity(
                                          opacity: isAvatarHovered ? 1.0 : 0.0,
                                          duration: const Duration(milliseconds: 200),
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: BoxDecoration(
                                              color: colorScheme.primaryContainer,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: colorScheme.primary, width: 2),
                                            ),
                                            child: Icon(Icons.edit, size: 16, color: colorScheme.onPrimaryContainer),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasSelectedServer)
                    ListTile(
                      leading: const Icon(Icons.dashboard),
                      title: const Text('Game Library'),
                      selected: isOnDashboard,
                      onTap: () {
                        Navigator.pop(context);
                        if (!isOnDashboard) {
                          context.push('/dashboard');
                        }
                      },
                    ),
                  if (hasSelectedServer)
                    ListTile(
                      leading: const Icon(Icons.calendar_month),
                      title: const Text('Game Schedules'),
                      selected: isOnSchedules,
                      onTap: () {
                        Navigator.pop(context);
                        if (!isOnSchedules) {
                          context.push('/schedules');
                        }
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.settings),
                    title: const Text('Settings'),
                    onTap: () {
                      Navigator.pop(context);
                      context.push('/settings');
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.router),
              title: const Text('Server Discovery'),
              selected: isOnDiscovery,
              onTap: () async {
                Navigator.pop(context);
                if (!isOnDiscovery) {
                  // Clear selected server and game data when going to discovery
                  final gameBloc = context.read<GameBloc>();

                  if (gameBloc.repository is GameRepositoryImpl) {
                    final repository = gameBloc.repository as GameRepositoryImpl;
                    repository.apiDataSource?.dispose();
                  }

                  if (gameBloc.launcherService?.sessionTracker != null) {
                    await gameBloc.launcherService!.sessionTracker!.dispose();
                  }

                  // Reset to offline repository to clear baseUrl usage
                  final dataSource = GameDataSource();
                  final storageService = GameStorageService();
                  final imageCacheService = ImageCacheService();
                  imageCacheService.initialize();

                  final offlineRepository = GameRepositoryImpl(dataSource, storageService, imageCacheService);
                  gameBloc.updateRepository(offlineRepository);

                  SelectedServer.server = null;
                  gameBloc.add(const ClearGames());
                  context.go('/');
                }
              },
            ),
          ],
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.state.uri.toString();
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Column(
        children: [
          CustomTitleBar(title: _getTitleForRoute(location), leading: _getLeadingForRoute(context, location)),
          Expanded(
            child: Scaffold(
              key: _scaffoldKey,
              backgroundColor: colorScheme.surface,
              drawer: _getDrawerForRoute(context, location),
              onDrawerChanged: (isOpen) {
                setState(() {
                  drawerOpen = isOpen;
                  if (isOpen) {
                    _animationController.forward();
                  } else {
                    _animationController.reverse();
                  }
                });
              },
              body: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}
