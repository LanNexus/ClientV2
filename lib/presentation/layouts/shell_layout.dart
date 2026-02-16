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

import '../../data/services/dicebear_avatar_service.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_sipBackend.initialize());
    _sipBackend.addListener(_onSipBackendChanged);
    _incomingCallAlertSubscription = _sipBackend.incomingCallAlerts.listen((callId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showIncomingCallSnackCard(callId);
      });
    });
    _animationController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _previousLocation = widget.state.uri.path;

    // Set initial state without animation
    if (_previousLocation == '/settings' ||
        _previousLocation == '/sip-test' ||
        _previousLocation == '/sip-call' ||
        _previousLocation == '/sip-rooms' ||
        _previousLocation.startsWith('/game/')) {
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

      final oldIsMenu = oldLocation == '/' || oldLocation == '/dashboard';
      final newIsMenu = newLocation == '/' || newLocation == '/dashboard';
      final oldIsBack =
          oldLocation == '/settings' ||
          oldLocation == '/avatar-editor' ||
          oldLocation == '/sip-test' ||
          oldLocation == '/sip-call' ||
          oldLocation == '/sip-rooms' ||
          oldLocation.startsWith('/game/');
      final newIsBack =
          newLocation == '/settings' ||
          newLocation == '/avatar-editor' ||
          newLocation == '/sip-test' ||
          newLocation == '/sip-call' ||
          newLocation == '/sip-rooms' ||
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
    WidgetsBinding.instance.removeObserver(this);
    _incomingCallAlertSubscription?.cancel();
    _sipBackend.removeListener(_onSipBackendChanged);
    _animationController.dispose();
    super.dispose();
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
    final tags = _sipBackend.resolveClientDataMap(call);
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
                if (callerName.isNotEmpty && callerName != 'Unknown Caller')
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
    } else if (location == '/settings' ||
        location == '/avatar-editor' ||
        location == '/sip-test' ||
        location == '/sip-call' ||
        location == '/sip-rooms' ||
        location.startsWith('/game/')) {
      return IconButton(
        padding: const EdgeInsets.all(0),
        icon: AnimatedIcon(icon: AnimatedIcons.menu_arrow, progress: _animationController),
        onPressed: () {
          if (context.canPop()) {
            context.pop();
            return;
          }

          if (location == '/sip-call' || location == '/sip-rooms') {
            context.go('/dashboard');
            return;
          }

          if (location == '/sip-test' || location == '/avatar-editor' || location == '/sip-call') {
            context.go('/settings');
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
    if (location == '/' || location == '/dashboard' || location == '/schedules') {
      final colorScheme = Theme.of(context).colorScheme;
      final isOnDiscovery = location == '/';
      final isOnDashboard = location == '/dashboard';
      final isOnSchedules = location == '/schedules';
      final isOnSipRooms = location == '/sip-rooms';
      final hasSelectedServer = SelectedServer.server != null;
      final isSipRegistered = _sipBackend.registrationState.state == RegistrationStateEnum.REGISTERED;
      final canShowVoiceRooms = hasSelectedServer && isSipRegistered;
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
                                                avatarProvider.generateAvatarWithFeatures(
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
                  if (canShowVoiceRooms)
                    ListTile(
                      leading: const Icon(Icons.meeting_room),
                      title: const Text('Voice Rooms'),
                      selected: isOnSipRooms,
                      onTap: () {
                        Navigator.pop(context);
                        if (!isOnSipRooms) {
                          context.push('/sip-rooms');
                        }
                      },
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
    final location = widget.state.uri.path;
    final colorScheme = Theme.of(context).colorScheme;
    final hasActiveCall = _sipBackend.activeCall != null;
    final isOnSipRooms = location == '/sip-rooms';
    final showCallHoverWindow =
        !isOnSipRooms && hasActiveCall && (_sipBackend.isCallUiMinimized || _sipBackend.isInGroupRoom);
    final showFullCallOverlay = hasActiveCall && !_sipBackend.isCallUiMinimized && !_sipBackend.isInGroupRoom;
    const overlayAnimationDuration = Duration(milliseconds: 240);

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
      ),
    );
  }
}
