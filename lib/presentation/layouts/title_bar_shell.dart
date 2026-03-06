import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sip_ua/sip_ua.dart';
import '../widgets/custom_title_bar.dart';
import '../widgets/microphone_error_listener.dart';
import '../../domain/entities/game.dart';
import '../providers/avatar_config_provider.dart';
import '../../data/services/sip_backend_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/app_settings_service.dart';
import '../../data/services/user_sip_coordinator_service.dart';
import '../../data/services/avatar_sync_coordinator_service.dart';
import '../../data/services/dicebear_avatar_service.dart';

/// Title bar shell that wraps all pages with custom title bar and call UI
class TitleBarShell extends StatefulWidget {
  final Widget child;
  final GoRouterState state;

  const TitleBarShell({super.key, required this.child, required this.state});

  @override
  State<TitleBarShell> createState() => TitleBarShellState();
}

class TitleBarShellState extends State<TitleBarShell> with WidgetsBindingObserver {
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
  }

  @override
  void dispose() {
    print('TitleBarShell.dispose: DISPOSING title bar shell!');
    WidgetsBinding.instance.removeObserver(this);
    _incomingCallAlertSubscription?.cancel();
    _sipBackend.removeListener(_onSipBackendChanged);
    print('TitleBarShell.dispose: Disposing coordinator...');
    _sipCoordinator?.dispose();
    _avatarSyncCoordinator?.dispose();
    super.dispose();
    print('TitleBarShell.dispose: Title bar shell disposed');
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
    } else if (location == '/licenses') {
      return 'LAN Nexus - Open Source Licenses';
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

  Widget? _leadingWidget;

  void updateLeading(Widget? leading) {
    if (!mounted) return;
    setState(() {
      _leadingWidget = leading;
    });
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

    // Add back button for detail pages if _leadingWidget is null
    final leading =
        _leadingWidget ??
        (location == '/avatar-editor' || location == '/licenses'
            ? IconButton(
                padding: const EdgeInsets.all(0),
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/settings');
                  }
                },
              )
            : null);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Column(
        children: [
          CustomTitleBar(title: _getTitleForRoute(location), leading: leading),
          Expanded(
            child: MicrophoneErrorListener(
              child: Stack(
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
