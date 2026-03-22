import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sip_ua/sip_ua.dart';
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
import '../../data/services/sip_backend_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/app_settings_service.dart';
import '../../data/services/user_sip_coordinator_service.dart';
import '../../data/services/avatar_sync_coordinator_service.dart';
import '../../data/services/sip_bridges_websocket_service.dart';

import '../../data/services/dicebear_avatar_service.dart';

/// Persistent navigation sidebar widget that maintains state across route changes
class _PersistentNavSidebar extends StatefulWidget {
  final String location;
  final bool isPermanent;

  const _PersistentNavSidebar({required this.location, required this.isPermanent});

  @override
  State<_PersistentNavSidebar> createState() => _PersistentNavSidebarState();
}

class _PersistentNavSidebarState extends State<_PersistentNavSidebar> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required for AutomaticKeepAliveClientMixin

    final colorScheme = Theme.of(context).colorScheme;
    final isOnDiscovery = widget.location == '/';
    final isOnDashboard = widget.location == '/dashboard';
    final isOnSchedules = widget.location == '/schedules';
    final isOnSipRooms = widget.location == '/sip-rooms';
    final isOnSettings = widget.location.startsWith('/settings');
    final isOnSettingsGeneral = widget.location == '/settings/general';
    final isOnSettingsDirectories = widget.location == '/settings/directories';
    final isOnSettingsAudio = widget.location == '/settings/audio';
    final isOnSettingsAbout = widget.location == '/settings/about';

    // Access SIP backend from the parent state
    final shellState = context.findAncestorStateOfType<_ShellLayoutState>();
    final sipBackend = shellState?._sipBackend ?? SipBackendService.instance;

    final hasSelectedServer = SelectedServer.server != null;
    final isSipRegistered = sipBackend.registrationState.state == RegistrationStateEnum.REGISTERED;
    final canShowVoiceRooms = hasSelectedServer && isSipRegistered;
    final avatarProvider = AvatarConfigProvider();
    bool isAvatarHovered = false;

    return Column(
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
                      shellState?._shouldUseWhiteLogo(colorScheme.primaryContainer) ?? false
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
                                if (!widget.isPermanent) {
                                  Navigator.pop(context);
                                }
                                context.push('/avatar-editor');
                              },
                              child: Stack(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6.0),
                                    child: Hero(
                                      tag: 'avatar-hero',
                                      child: DiceBearAvatarService.toCircularAvatar(
                                        avatarProvider.generateAvatarWithFeatures(
                                          size: 200,
                                          backgroundColor: colorScheme.primaryContainer,
                                        ),
                                        radius: 35,
                                      ),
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
              if (canShowVoiceRooms)
                ListTile(
                  leading: const Icon(Icons.meeting_room),
                  title: const Text('Voice Rooms'),
                  selected: isOnSipRooms,
                  onTap: () {
                    if (!widget.isPermanent) {
                      Navigator.pop(context);
                    }
                    if (!isOnSipRooms) {
                      context.go('/sip-rooms');
                    }
                  },
                ),
              if (hasSelectedServer)
                ListTile(
                  leading: const Icon(Icons.dashboard),
                  title: const Text('Game Library'),
                  selected: isOnDashboard,
                  onTap: () {
                    if (!widget.isPermanent) {
                      Navigator.pop(context);
                    }
                    if (!isOnDashboard) {
                      context.go('/dashboard');
                    }
                  },
                ),
              if (hasSelectedServer)
                ListTile(
                  leading: const Icon(Icons.calendar_month),
                  title: const Text('Game Schedules'),
                  selected: isOnSchedules,
                  onTap: () {
                    if (!widget.isPermanent) {
                      Navigator.pop(context);
                    }
                    if (!isOnSchedules) {
                      context.go('/schedules');
                    }
                  },
                ),
              ExpansionTile(
                leading: const Icon(Icons.settings),
                title: const Text('Settings'),
                initiallyExpanded: isOnSettings,
                children: [
                  ListTile(
                    leading: const SizedBox(width: 16),
                    title: const Text('General'),
                    selected: isOnSettingsGeneral,
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      context.go('/settings/general');
                    },
                  ),
                  ListTile(
                    leading: const SizedBox(width: 16),
                    title: const Text('Install Directories'),
                    selected: isOnSettingsDirectories,
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      context.go('/settings/directories');
                    },
                  ),
                  ListTile(
                    leading: const SizedBox(width: 16),
                    title: const Text('Audio'),
                    selected: isOnSettingsAudio,
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      context.go('/settings/audio');
                    },
                  ),
                  ListTile(
                    leading: const SizedBox(width: 16),
                    title: const Text('About'),
                    selected: isOnSettingsAbout,
                    contentPadding: const EdgeInsets.only(left: 72, right: 16),
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      context.go('/settings/about');
                    },
                  ),
                ],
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
            if (!widget.isPermanent) {
              Navigator.pop(context);
            }
            if (!isOnDiscovery) {
              // Access gameBloc from context
              final gameBloc = context.read<GameBloc>();

              if (gameBloc.repository is GameRepositoryImpl) {
                final repository = gameBloc.repository as GameRepositoryImpl;
                repository.apiDataSource?.dispose();
              }

              if (gameBloc.launcherService?.sessionTracker != null) {
                await gameBloc.launcherService!.sessionTracker!.dispose();
              }

              try {
                final authService = AuthService();
                await authService.dispose(sipBackend);

                final bridgesService = SipBridgesWebSocketService.instance;
                await bridgesService.disconnect();
              } catch (e) {
                debugPrint('Error during SIP/user cleanup: $e');
              }

              if (gameBloc.repository is GameRepositoryImpl) {
                (gameBloc.repository as GameRepositoryImpl).dispose();
              }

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
    );
  }
}

/// Shell layout that wraps all pages with a persistent custom title bar
class ShellLayout extends StatefulWidget {
  final Widget child;
  final GoRouterState state;

  const ShellLayout({super.key, required this.child, required this.state});

  @override
  State<ShellLayout> createState() => _ShellLayoutState();
}

class _ShellLayoutState extends State<ShellLayout> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool drawerOpen = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late AnimationController _animationController;
  String _previousLocation = '';
  final SipBackendService _sipBackend = SipBackendService.instance;
  StreamSubscription<String>? _incomingCallAlertSubscription;
  bool _isAppForeground = true;
  bool _incomingSnackVisible = false;
  String? _incomingSnackCallId;
  UserSipCoordinatorService? _sipCoordinator;
  AvatarSyncCoordinatorService? _avatarSyncCoordinator;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_sipBackend.initialize());
    _sipBackend.addListener(_onSipBackendChanged);

    // Initialize SIP coordinator to auto-register when user data arrives
    _sipCoordinator = UserSipCoordinatorService(
      authService: AuthService(),
      settingsService: AppSettingsService(),
      sipBackend: _sipBackend,
    );
    _sipCoordinator!.startListening();

    // Initialize avatar sync coordinator to check avatar sync when user logs in
    _avatarSyncCoordinator = AvatarSyncCoordinatorService(authService: AuthService(), router: GoRouter.of(context));
    _avatarSyncCoordinator!.startListening();

    _incomingCallAlertSubscription = _sipBackend.incomingCallAlerts.listen((callId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showIncomingCallSnackCard(callId);
      });
    });
    _animationController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _previousLocation = widget.state.uri.path;

    // Set initial state without animation for detail pages (back button pages)
    final isDetailPage =
        _previousLocation == '/avatar-editor' ||
        _previousLocation == '/avatar-sync' ||
        _previousLocation == '/sip-test' ||
        _previousLocation == '/sip-call' ||
        _previousLocation.startsWith('/game/');
    if (isDetailPage) {
      _animationController.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(ShellLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newLocation = widget.state.uri.path;
    final oldLocation = oldWidget.state.uri.path;

    if (oldLocation != newLocation) {
      _previousLocation = newLocation;

      // Top-level pages: Server Discovery, Game Library, Schedules, Settings, Voice Rooms
      final oldIsMenu =
          oldLocation == '/' ||
          oldLocation == '/dashboard' ||
          oldLocation == '/schedules' ||
          oldLocation == '/settings' ||
          oldLocation == '/sip-rooms';
      final newIsMenu =
          newLocation == '/' ||
          newLocation == '/dashboard' ||
          newLocation == '/schedules' ||
          newLocation == '/settings' ||
          newLocation == '/sip-rooms';
      // Detail pages: Everything else
      final oldIsBack =
          oldLocation == '/avatar-editor' ||
          oldLocation == '/avatar-sync' ||
          oldLocation == '/sip-test' ||
          oldLocation == '/sip-call' ||
          oldLocation.startsWith('/game/');
      final newIsBack =
          newLocation == '/avatar-editor' ||
          newLocation == '/avatar-sync' ||
          newLocation == '/sip-test' ||
          newLocation == '/sip-call' ||
          newLocation.startsWith('/game/');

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
    print('ShellLayout.dispose: DISPOSING shell layout!');
    WidgetsBinding.instance.removeObserver(this);
    _incomingCallAlertSubscription?.cancel();
    _sipBackend.removeListener(_onSipBackendChanged);
    print('ShellLayout.dispose: Disposing coordinator...');
    _sipCoordinator?.dispose();
    _avatarSyncCoordinator?.dispose();
    _animationController.dispose();
    super.dispose();
    print('ShellLayout.dispose: Shell layout disposed');
  }

  void _onSipBackendChanged() {
    if (!mounted) return;

    final currentPath = widget.state.uri.path;
    final isSipRegistered = _sipBackend.registrationState.state == RegistrationStateEnum.REGISTERED;
    if (currentPath == '/sip-rooms' && !isSipRegistered) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.go('/dashboard');
      });
    }

    final activeIncomingId = _sipBackend.incomingCall?.id;
    if (_incomingSnackCallId != null && activeIncomingId != _incomingSnackCallId) {
      _dismissIncomingSnackIfVisible();
    }

    setState(() {});
  }

  void _dismissIncomingSnackIfVisible() {
    if (!_incomingSnackVisible || !mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    _incomingSnackVisible = false;
    _incomingSnackCallId = null;
  }

  Future<void> _answerIncomingCall(String callId) async {
    await _sipBackend.answerCallById(callId);
    _sipBackend.expandCallUi();
    _dismissIncomingSnackIfVisible();
  }

  Future<void> _rejectIncomingCall(String callId) async {
    await _sipBackend.rejectCallById(callId);
    _dismissIncomingSnackIfVisible();
  }

  void _expandCallWindow() {
    if (_sipBackend.isInGroupRoom && _sipBackend.activeGroupRoomId != null) {
      final roomId = Uri.encodeQueryComponent(_sipBackend.activeGroupRoomId!);
      context.go('/sip-rooms?room=$roomId');
      return;
    }
    _sipBackend.expandCallUi();
  }

  void _minimizeCallWindow() {
    _sipBackend.minimizeCallUi();
  }

  Future<void> _hangUpFromHoverWindow() async {
    await _sipBackend.hangUp();
  }

  String _resolveCallStatus(Call? call) {
    final callState = call?.state;
    if (callState == null) {
      return 'Connecting...';
    }

    switch (callState) {
      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
      case CallStateEnum.UNHOLD:
      case CallStateEnum.STREAM:
        return _sipBackend.isMuted ? 'Connected • Muted' : 'Connected';
      case CallStateEnum.HOLD:
        return 'On Hold';
      case CallStateEnum.PROGRESS:
      case CallStateEnum.CONNECTING:
        return 'Connecting...';
      default:
        return 'In Call';
    }
  }

  Widget _buildFullCallOverlay(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final avatarProvider = AvatarConfigProvider();
    final call = _sipBackend.activeCall ?? _sipBackend.incomingCall;
    final callerName = _sipBackend.resolveCallerName(call);
    final remoteAvatarUrl = _sipBackend.resolveRemoteAvatarUrl(call);
    final callStatus = _resolveCallStatus(call);

    return Material(
      color: colorScheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (remoteAvatarUrl != null)
                  SizedBox(
                    width: 144,
                    height: 144,
                    child: ClipOval(
                      child: Image.network(
                        remoteAvatarUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          if (callerName.isEmpty || callerName == 'Unknown Caller') {
                            return Icon(Icons.person, size: 72, color: colorScheme.onSurfaceVariant);
                          }
                          return DiceBearAvatarService.toCircularAvatar(
                            avatarProvider.generateAvatar(
                              seed: callerName,
                              size: 300,
                              backgroundColor: colorScheme.primary,
                            ),
                            radius: 72,
                          );
                        },
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return Center(
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(color: colorScheme.primary),
                            ),
                          );
                        },
                      ),
                    ),
                  )
                else if (callerName.isNotEmpty && callerName != 'Unknown Caller')
                  DiceBearAvatarService.toCircularAvatar(
                    avatarProvider.generateAvatar(seed: callerName, size: 300, backgroundColor: colorScheme.primary),
                    radius: 72,
                  ),
                const SizedBox(height: 24),
                Text(
                  callerName,
                  style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(callStatus, style: textTheme.titleMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _minimizeCallWindow,
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Minimize to Hover Window'),
                ),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _sipBackend.toggleMute,
                      icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                      label: Text(_sipBackend.isMuted ? 'Unmute' : 'Mute'),
                    ),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      onPressed: _hangUpFromHoverWindow,
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.error,
                        foregroundColor: colorScheme.onError,
                      ),
                      icon: const Icon(Icons.call_end),
                      label: const Text('Hang Up'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCallHoverWindow(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final call = _sipBackend.activeCall ?? _sipBackend.incomingCall;
    final activeRoomId = _sipBackend.activeGroupRoomId;
    final callerName = activeRoomId == null ? _sipBackend.resolveCallerName(call) : 'Room $activeRoomId';
    final compactStatus = activeRoomId == null
        ? (_sipBackend.isMuted ? 'In call • Muted' : 'In call')
        : (_sipBackend.isMuted ? 'In room • Muted' : 'In room');

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 320,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.call, size: 18, color: colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    callerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _expandCallWindow,
                  tooltip: activeRoomId == null ? 'Open call screen' : 'Open room screen',
                  icon: const Icon(Icons.open_in_full),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(compactStatus, style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _sipBackend.toggleMute,
                  icon: Icon(_sipBackend.isMuted ? Icons.mic_off : Icons.mic),
                  label: Text(_sipBackend.isMuted ? 'Unmute' : 'Mute'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _hangUpFromHoverWindow,
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  icon: const Icon(Icons.call_end),
                  label: const Text('Hang Up'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showIncomingCallSnackCard(String callId) {
    if (!mounted) return;
    if (_sipBackend.incomingCallId != callId) return;
    if (_incomingSnackVisible || _incomingSnackCallId == callId) return;

    _incomingSnackVisible = true;
    _incomingSnackCallId = callId;

    final colorScheme = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    final incomingCall = _sipBackend.callsById[callId] ?? _sipBackend.incomingCall;
    final callerName = _sipBackend.resolveCallerName(incomingCall, fallback: callId);

    final snackBar = SnackBar(
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      duration: const Duration(minutes: 5),
      backgroundColor: colorScheme.surfaceContainerHigh,
      content: Row(
        children: [
          Expanded(
            child: Text('Incoming call from $callerName', style: TextStyle(color: colorScheme.onSurface)),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () {
              _rejectIncomingCall(callId);
            },
            child: const Text('Reject'),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: () {
              _answerIncomingCall(callId);
            },
            child: const Text('Answer'),
          ),
        ],
      ),
    );

    messenger.showSnackBar(snackBar).closed.then((_) {
      if (!mounted) return;
      if (_incomingSnackCallId == callId) {
        _incomingSnackVisible = false;
        _incomingSnackCallId = null;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppForeground = state == AppLifecycleState.resumed;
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
    } else if (location == '/sip-test') {
      return 'LAN Nexus - SIP UA Test';
    } else if (location == '/sip-call') {
      return 'LAN Nexus - Active Call';
    } else if (location == '/sip-rooms') {
      return 'LAN Nexus - Voice Rooms';
    } else if (location == '/avatar-editor') {
      return 'LAN Nexus - Avatar Editor';
    } else if (location == '/avatar-sync') {
      return 'LAN Nexus - Avatar Sync';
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

  Widget? _getLeadingForRoute(BuildContext context, String location, bool isLargeScreen) {
    // Top-level pages with drawer navigation
    final isTopLevel =
        location == '/' ||
        location == '/dashboard' ||
        location == '/schedules' ||
        location == '/settings' ||
        location == '/sip-rooms';

    if (isTopLevel) {
      // Don't show hamburger menu on large screens (permanent sidebar is shown)
      if (isLargeScreen) {
        return null;
      }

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
    } else if (location == '/avatar-editor' ||
        location == '/avatar-sync' ||
        location == '/sip-test' ||
        location == '/sip-call' ||
        location.startsWith('/game/')) {
      return IconButton(
        padding: const EdgeInsets.all(0),
        icon: AnimatedIcon(icon: AnimatedIcons.menu_arrow, progress: _animationController),
        onPressed: () {
          if (context.canPop()) {
            context.pop();
            return;
          }

          // Detail page back button logic
          if (location == '/sip-call') {
            context.go('/dashboard');
            return;
          }

          if (location == '/sip-test' || location == '/avatar-editor') {
            context.go('/settings');
            return;
          }

          if (location == '/avatar-sync') {
            context.go('/dashboard');
            return;
          }

          if (location.startsWith('/game/')) {
            context.go('/dashboard');
            return;
          }

          context.go('/dashboard');
        },
      );
    }
    return null;
  }

  Widget? _getDrawerForRoute(BuildContext context, String location) {
    // Show drawer for all top-level pages
    final isTopLevel =
        location == '/' ||
        location == '/dashboard' ||
        location == '/schedules' ||
        location == '/settings' ||
        location == '/sip-rooms';

    if (isTopLevel) {
      return Drawer(child: _PersistentNavSidebar(location: location, isPermanent: false));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.state.uri.path;
    final colorScheme = Theme.of(context).colorScheme;
    final hasActiveCall = _sipBackend.activeCall != null;
    final isOnSipRooms = location == '/sip-rooms';
    final showCallHoverWindow =
        !isOnSipRooms && hasActiveCall && (_sipBackend.isCallUiMinimized || _sipBackend.isInGroupRoom);
    final showFullCallOverlay = hasActiveCall && !_sipBackend.isCallUiMinimized && !_sipBackend.isInGroupRoom;
    const overlayAnimationDuration = Duration(milliseconds: 240);

    // Determine if current route should show sidebar
    final isTopLevel =
        location == '/' ||
        location == '/dashboard' ||
        location == '/schedules' ||
        location == '/settings' ||
        location == '/sip-rooms';

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          // Check if screen is large enough for permanent sidebar
          final isLargeScreen = constraints.maxWidth >= 768;

          return Column(
            children: [
              CustomTitleBar(
                title: _getTitleForRoute(location),
                leading: _getLeadingForRoute(context, location, isLargeScreen),
              ),
              Expanded(
                child: Builder(
                  builder: (context) {
                    // Always show permanent sidebar on large screens (not just top-level pages)
                    final showPermanentSidebar = isLargeScreen;

                    return showPermanentSidebar
                        ? Row(
                            children: [
                              // Permanent sidebar on large screens - use RepaintBoundary with key to prevent unnecessary rebuilds
                              RepaintBoundary(
                                key: const ValueKey('permanent_sidebar'),
                                child: Container(
                                  width: 280,
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerLow,
                                    border: Border(right: BorderSide(color: colorScheme.outlineVariant, width: 1)),
                                  ),
                                  child: _PersistentNavSidebar(location: location, isPermanent: true),
                                ),
                              ),
                              // Main content area
                              Expanded(
                                child: Scaffold(
                                  key: _scaffoldKey,
                                  backgroundColor: colorScheme.surface,
                                  body: Stack(
                                    children: [
                                      Positioned.fill(child: widget.child),
                                      Positioned.fill(
                                        child: IgnorePointer(
                                          ignoring: !showFullCallOverlay,
                                          child: AnimatedOpacity(
                                            opacity: showFullCallOverlay ? 1 : 0,
                                            duration: overlayAnimationDuration,
                                            curve: Curves.easeInOut,
                                            child: AnimatedScale(
                                              scale: showFullCallOverlay ? 1 : 0.96,
                                              duration: overlayAnimationDuration,
                                              curve: Curves.easeInOut,
                                              child: _buildFullCallOverlay(context),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        right: 16,
                                        bottom: 16,
                                        child: IgnorePointer(
                                          ignoring: !showCallHoverWindow,
                                          child: AnimatedOpacity(
                                            opacity: showCallHoverWindow ? 1 : 0,
                                            duration: overlayAnimationDuration,
                                            curve: Curves.easeInOut,
                                            child: AnimatedScale(
                                              scale: showCallHoverWindow ? 1 : 0.92,
                                              duration: overlayAnimationDuration,
                                              curve: Curves.easeInOut,
                                              child: _buildCallHoverWindow(context),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Scaffold(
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
                            body: Stack(
                              children: [
                                Positioned.fill(child: widget.child),
                                Positioned.fill(
                                  child: IgnorePointer(
                                    ignoring: !showFullCallOverlay,
                                    child: AnimatedOpacity(
                                      opacity: showFullCallOverlay ? 1 : 0,
                                      duration: overlayAnimationDuration,
                                      curve: Curves.easeInOut,
                                      child: AnimatedScale(
                                        scale: showFullCallOverlay ? 1 : 0.96,
                                        duration: overlayAnimationDuration,
                                        curve: Curves.easeInOut,
                                        child: _buildFullCallOverlay(context),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 16,
                                  bottom: 16,
                                  child: IgnorePointer(
                                    ignoring: !showCallHoverWindow,
                                    child: AnimatedOpacity(
                                      opacity: showCallHoverWindow ? 1 : 0,
                                      duration: overlayAnimationDuration,
                                      curve: Curves.easeInOut,
                                      child: AnimatedScale(
                                        scale: showCallHoverWindow ? 1 : 0.92,
                                        duration: overlayAnimationDuration,
                                        curve: Curves.easeInOut,
                                        child: _buildCallHoverWindow(context),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
