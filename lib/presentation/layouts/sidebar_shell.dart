import 'dart:async';
import 'dart:ui' show lerpDouble;
import 'package:desktop_updater/desktop_updater.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sip_ua/sip_ua.dart';
import '../providers/server_provider.dart';
import '../providers/avatar_config_provider.dart';
import '../../core/utils/app_restart.dart';
import '../providers/download_queue_provider.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';

import '../../data/datasources/game_datasource.dart';
import '../../data/repositories/game_repository_impl.dart';
import '../../data/services/game_storage_service.dart';
import '../../data/services/image_cache_service.dart';
import '../../data/services/sip_backend_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/sip_bridges_websocket_service.dart';
import '../../data/services/app_update_service.dart';

import '../../data/services/dicebear_avatar_service.dart';
import '../../data/services/app_settings_service.dart';
import '../../core/utils/developer_tools_state.dart';
import '../../core/utils/app_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'title_bar_shell.dart';

/// Animated wrapper for sidebar items that fade and slide in/out
class _AnimatedSidebarItem extends StatelessWidget {
  final bool show;
  final Widget child;

  const _AnimatedSidebarItem({required this.show, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      child: AnimatedOpacity(
        opacity: show ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        child: show ? child : SizedBox(height: 0, child: IgnorePointer(child: child)),
      ),
    );
  }
}

/// Persistent navigation sidebar widget that maintains state across route changes
class _PersistentNavSidebar extends StatefulWidget {
  final String location;
  final bool isPermanent;
  final bool isCollapsed;
  final VoidCallback? onToggleCollapsed;

  const _PersistentNavSidebar({
    required this.location,
    required this.isPermanent,
    this.isCollapsed = false,
    this.onToggleCollapsed,
  });

  @override
  State<_PersistentNavSidebar> createState() => _PersistentNavSidebarState();
}

class _PersistentNavSidebarState extends State<_PersistentNavSidebar>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;

  late final SipBackendService _sipBackend;
  late final DeveloperToolsState _devToolsState;
  final AppSettingsService _settingsService = AppSettingsService();
  final DownloadQueueProvider _downloadQueue = DownloadQueueProvider();
  bool _showInstalledOnly = false;
  bool _isAvatarHovered = false;
  final GlobalKey _settingsButtonKey = GlobalKey();

  // Animation: 0.0 = fully expanded, 1.0 = fully collapsed
  late final AnimationController _sidebarController;
  late final Animation<double> _widthAnim;
  late final Animation<double> _curvedAnim;

  static const double _expandedWidth = 280.0;
  static const double _collapsedWidth = 68.0;
  static const Duration _animDuration = Duration(milliseconds: 280);

  @override
  void initState() {
    super.initState();
    _sidebarController = AnimationController(
      vsync: this,
      duration: _animDuration,
      value: widget.isCollapsed ? 1.0 : 0.0,
    );
    _widthAnim = Tween<double>(
      begin: _expandedWidth,
      end: _collapsedWidth,
    ).animate(CurvedAnimation(parent: _sidebarController, curve: Curves.easeInOut));
    _curvedAnim = CurvedAnimation(parent: _sidebarController, curve: Curves.easeInOut);
    _sipBackend = SipBackendService.instance;
    _sipBackend.addListener(_onSipBackendChanged);
    _devToolsState = DeveloperToolsState();
    _devToolsState.addListener(_onDevToolsStateChanged);
    _downloadQueue.addListener(_onDownloadQueueChanged);
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final showInstalledOnly = await _settingsService.getShowInstalledOnly();
    if (mounted) {
      setState(() {
        _showInstalledOnly = showInstalledOnly;
      });
    }
  }

  @override
  void didUpdateWidget(_PersistentNavSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _loadSettings();
    }
    if (oldWidget.isCollapsed != widget.isCollapsed) {
      if (widget.isCollapsed) {
        _sidebarController.forward();
      } else {
        _sidebarController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _sidebarController.dispose();
    _sipBackend.removeListener(_onSipBackendChanged);
    _devToolsState.removeListener(_onDevToolsStateChanged);
    _downloadQueue.removeListener(_onDownloadQueueChanged);
    super.dispose();
  }

  void _onDevToolsStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onDownloadQueueChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onSipBackendChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Widget _buildCollapsedItem({
    required IconData icon,
    required String tooltip,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      preferBelow: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 2.0),
        child: Material(
          color: isSelected ? colorScheme.primaryContainer.withValues(alpha: 0.6) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              height: 44,
              child: Center(child: Icon(icon, color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedItemWithBadge({
    required IconData icon,
    required String tooltip,
    required bool isSelected,
    required int badgeCount,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      preferBelow: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 2.0),
        child: Material(
          color: isSelected ? colorScheme.primaryContainer.withValues(alpha: 0.6) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              height: 44,
              child: Center(
                child: badgeCount > 0
                    ? Badge(
                        label: Text('$badgeCount'),
                        backgroundColor: colorScheme.primary,
                        textColor: colorScheme.onPrimary,
                        child: Icon(icon, color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant),
                      )
                    : Icon(icon, color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedSettingsItem(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final location = widget.location;
    final isDevSubRoute =
        location == '/sip-test' ||
        location == '/debug-ui-kit' ||
        location == '/debug-shared-prefs' ||
        location == '/debug-avatar-config';
    final isOnSettings = location.startsWith('/settings') || isDevSubRoute;
    final isOnSettingsGeneral = location == '/settings/general';
    final isOnSettingsDirectories = location == '/settings/directories';
    final isOnSettingsAudio = location == '/settings/audio';
    final isOnSettingsAbout = location == '/settings/about';
    final isOnSettingsDeveloper = location == '/settings/developer' || isDevSubRoute;

    return Tooltip(
      message: 'Settings',
      preferBelow: false,
      child: Padding(
        key: _settingsButtonKey,
        padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 2.0),
        child: Material(
          color: isOnSettings ? colorScheme.primaryContainer.withValues(alpha: 0.6) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () async {
              final renderBox = _settingsButtonKey.currentContext?.findRenderObject() as RenderBox?;
              if (renderBox == null) return;
              final offset = renderBox.localToGlobal(Offset.zero);
              final size = renderBox.size;

              // Position the menu to the right of the button
              final position = RelativeRect.fromLTRB(
                offset.dx + size.width,
                offset.dy,
                offset.dx + size.width + 1,
                offset.dy + size.height,
              );

              // Capture router before the async gap to avoid stale context
              final router = GoRouter.of(context);

              final selected = await showMenu<String>(
                context: context,
                position: position,
                items: [
                  PopupMenuItem<String>(
                    value: '/settings/general',
                    child: ListTile(
                      leading: Icon(
                        Icons.tune_rounded,
                        color: isOnSettingsGeneral ? colorScheme.primary : null,
                        size: 20,
                      ),
                      title: Text(
                        'General',
                        style: isOnSettingsGeneral
                            ? TextStyle(color: colorScheme.primary, fontWeight: FontWeight.bold)
                            : null,
                      ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: '/settings/directories',
                    child: ListTile(
                      leading: Icon(
                        Icons.folder,
                        color: isOnSettingsDirectories ? colorScheme.primary : null,
                        size: 20,
                      ),
                      title: Text(
                        'Install Directories',
                        style: isOnSettingsDirectories
                            ? TextStyle(color: colorScheme.primary, fontWeight: FontWeight.bold)
                            : null,
                      ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: '/settings/audio',
                    child: ListTile(
                      leading: Icon(
                        Icons.headset_mic_rounded,
                        color: isOnSettingsAudio ? colorScheme.primary : null,
                        size: 20,
                      ),
                      title: Text(
                        'Audio',
                        style: isOnSettingsAudio
                            ? TextStyle(color: colorScheme.primary, fontWeight: FontWeight.bold)
                            : null,
                      ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem<String>(
                    value: '/settings/about',
                    child: ListTile(
                      leading: Icon(Icons.info, color: isOnSettingsAbout ? colorScheme.primary : null, size: 20),
                      title: Text(
                        'About',
                        style: isOnSettingsAbout
                            ? TextStyle(color: colorScheme.primary, fontWeight: FontWeight.bold)
                            : null,
                      ),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  if (_devToolsState.isUnlocked || kDebugMode)
                    PopupMenuItem<String>(
                      value: '/settings/developer',
                      child: ListTile(
                        leading: Icon(
                          Icons.developer_board,
                          color: isOnSettingsDeveloper ? colorScheme.primary : null,
                          size: 20,
                        ),
                        title: Text(
                          'Developer',
                          style: isOnSettingsDeveloper
                              ? TextStyle(color: colorScheme.primary, fontWeight: FontWeight.bold)
                              : null,
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                ],
              );

              if (selected != null && mounted) {
                router.go(selected);
              }
            },
            child: SizedBox(
              height: 44,
              child: Center(
                child: Icon(Icons.settings, color: isOnSettings ? colorScheme.primary : colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsedNav(BuildContext context) {
    final location = widget.location;

    final isOnDiscovery = location == '/';
    final isOnDashboard = location == '/dashboard';
    final isOnDownloads = location == '/downloads';
    final isOnSchedules = location == '/schedules';
    final isOnSipRooms = location == '/sip-rooms';

    final hasSelectedServer = SelectedServer.server != null;
    final canShowDashboard = hasSelectedServer || _showInstalledOnly;
    final isSipRegistered = _sipBackend.registrationState.state == RegistrationStateEnum.REGISTERED;
    final canShowVoiceRooms = hasSelectedServer && isSipRegistered;
    final downloadBadge = _downloadQueue.badgeCount;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              if (canShowDashboard)
                _buildCollapsedItem(
                  icon: Icons.dashboard,
                  tooltip: 'Game Library',
                  isSelected: isOnDashboard,
                  onTap: () {
                    if (!isOnDashboard) context.go('/dashboard');
                  },
                ),
              if (canShowDashboard)
                _buildCollapsedItemWithBadge(
                  icon: Icons.download_rounded,
                  tooltip: 'Downloads',
                  isSelected: isOnDownloads,
                  badgeCount: downloadBadge,
                  onTap: () {
                    if (!isOnDownloads) context.go('/downloads');
                  },
                ),
              if (canShowVoiceRooms)
                _buildCollapsedItem(
                  icon: Icons.call,
                  tooltip: 'Voice Rooms',
                  isSelected: isOnSipRooms,
                  onTap: () {
                    if (!isOnSipRooms) context.go('/sip-rooms');
                  },
                ),
              if (hasSelectedServer)
                _buildCollapsedItem(
                  icon: Icons.calendar_month,
                  tooltip: 'Game Schedules',
                  isSelected: isOnSchedules,
                  onTap: () {
                    if (!isOnSchedules) context.go('/schedules');
                  },
                ),
              _buildCollapsedSettingsItem(context),
            ],
          ),
        ),
        const Divider(height: 1),
        _buildCollapsedItem(
          icon: Icons.router,
          tooltip: 'Server Discovery',
          isSelected: isOnDiscovery,
          onTap: () async {
            if (!isOnDiscovery) {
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
                await authService.dispose(_sipBackend);
                final bridgesService = SipBridgesWebSocketService.instance;
                await bridgesService.disconnect();
              } catch (e) {
                debugPrint('Error during SIP/user cleanup: \$e');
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
        const SizedBox(height: 4),
      ],
    );
  }

  Widget _buildAnimatedHeader(BuildContext context, double t) {
    final colorScheme = Theme.of(context).colorScheme;
    final useWhite = _shouldUseWhiteLogo(colorScheme.primaryContainer);
    final avatarProvider = AvatarConfigProvider();

    const expandedH = 160.0;
    const collapsedH = 137.0;
    final hh = lerpDouble(expandedH, collapsedH, t)!;

    // Icon: always visible, moves from bottom-left (expanded) to top-center (collapsed), scales 48→32
    const iconExpandedSize = 48.0;
    const iconCollapsedSize = 32.0;
    const iconBottom = 16.0;
    final iconSize = lerpDouble(iconExpandedSize, iconCollapsedSize, t)!;
    final iconLeft = lerpDouble(16.0, 18.0, t)!;
    final iconTop = lerpDouble(expandedH - iconBottom - iconExpandedSize, 12.0, t)!;

    // Logo text: sits right of the icon at expanded, fades out during collapse
    const logoTextLeft = 10.0 + iconExpandedSize + 8.0; // icon left + icon size + gap

    // Avatar: bottom-right, radius lerps 35→18, position lerps accordingly
    final avatarRadius = lerpDouble(35.0, 18.0, t)!;
    final avatarDiameter = avatarRadius * 2;
    final avatarLeft = lerpDouble(_expandedWidth - 8 - 70, 16.0, t)!;
    final avatarTop = lerpDouble(expandedH - 8 - 76, 54.0, t)!;
    final editPad = lerpDouble(4.0, 2.0, t)!;
    final editBorder = lerpDouble(2.0, 1.5, t)!;
    final editIconSize = lerpDouble(16.0, 10.0, t)!;

    return SizedBox(
      height: hh,
      width: double.infinity,
      child: ColoredBox(
        color: colorScheme.primary,
        child: Stack(
          children: [
            // Logo text — fades out during the first half of collapse
            Positioned(
              left: logoTextLeft,
              top: expandedH - iconBottom - iconExpandedSize - 8,
              height: iconExpandedSize + 16,
              right: 48, // leave room for collapse button
              child: Opacity(
                opacity: (1.0 - t * 2).clamp(0.0, 1.0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Image.asset(
                    useWhite ? 'assets/logo-text-white.png' : 'assets/logo-text.png',
                    height: iconExpandedSize + 16,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            // Icon — always visible, moves and scales
            Positioned(
              left: iconLeft,
              top: iconTop,
              child: Image.asset(
                useWhite ? 'assets/icons/icon-white.png' : 'assets/icons/icon.png',
                width: iconSize,
                height: iconSize,
                fit: BoxFit.contain,
              ),
            ),
            // Avatar — moves and scales between expanded and collapsed positions
            Positioned(
              left: avatarLeft,
              top: avatarTop,
              child: SizedBox(
                width: avatarDiameter,
                height: avatarDiameter,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  onEnter: (_) => WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _isAvatarHovered = true);
                  }),
                  onExit: (_) => WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _isAvatarHovered = false);
                  }),
                  child: GestureDetector(
                    onTap: () {
                      if (!widget.isPermanent) Navigator.pop(context);
                      context.push('/avatar-editor');
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Hero(
                          tag: 'avatar-hero',
                          child: DiceBearAvatarService.toCircularAvatar(
                            avatarProvider.generateAvatarWithFeatures(backgroundColor: colorScheme.primaryContainer),
                            radius: avatarRadius,
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: AnimatedOpacity(
                            opacity: _isAvatarHovered ? 1.0 : 0.0,
                            duration: const Duration(milliseconds: 200),
                            child: Container(
                              padding: EdgeInsets.all(editPad),
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                shape: BoxShape.circle,
                                border: Border.all(color: colorScheme.primary, width: editBorder),
                              ),
                              child: Icon(Icons.edit, size: editIconSize, color: colorScheme.onPrimaryContainer),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Collapse button
            if (widget.isPermanent)
              Positioned(
                top: 0,
                right: 0,
                child: Opacity(
                  opacity: (1.0 - t * 2).clamp(0.0, 1.0),
                  child: Tooltip(
                    message: 'Collapse sidebar',
                    child: IconButton(
                      icon: const Icon(Icons.chevron_left),
                      iconSize: 20,
                      color: colorScheme.onPrimary.withValues(alpha: 0.8),
                      onPressed: widget.onToggleCollapsed,
                    ),
                  ),
                ),
              ),
            // Expand button — fades in (collapsed state)
            Positioned(
              left: 0,
              right: 0,
              bottom: 6,
              child: Opacity(
                opacity: (t * 2 - 1).clamp(0.0, 1.0),
                child: Center(
                  child: Tooltip(
                    message: 'Expand sidebar',
                    child: Material(
                      color: colorScheme.primaryContainer.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: widget.onToggleCollapsed,
                        child: SizedBox(
                          height: 25,
                          width: 25,
                          child: Center(child: Icon(Icons.chevron_right, size: 18, color: colorScheme.onPrimary)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _shouldUseWhiteLogo(Color backgroundColor) {
    final HSLColor hsl = HSLColor.fromColor(backgroundColor);
    final isHotPink = hsl.hue >= 250 && hsl.hue <= 360 || hsl.hue <= 40 && hsl.saturation >= 0.5;
    return isHotPink;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // Required for AutomaticKeepAliveClientMixin

    return AnimatedBuilder(
      animation: _sidebarController,
      builder: (context, _) {
        final t = _curvedAnim.value; // 0 = expanded, 1 = collapsed (eased)
        return SizedBox(
          width: _widthAnim.value,
          height: double.infinity,
          child: ClipRect(
            child: Column(
              children: [
                _buildAnimatedHeader(context, t),
                Expanded(
                  child: Stack(
                    children: [
                      // Expanded nav: rendered at 280px, fades out
                      Positioned.fill(
                        child: Opacity(
                          opacity: (1.0 - t).clamp(0.0, 1.0),
                          child: IgnorePointer(
                            ignoring: t > 0.5,
                            child: OverflowBox(
                              minWidth: _expandedWidth,
                              maxWidth: _expandedWidth,
                              alignment: Alignment.topLeft,
                              child: _buildExpandedNav(context),
                            ),
                          ),
                        ),
                      ),
                      // Collapsed nav: fades in
                      Positioned.fill(
                        child: Opacity(
                          opacity: t.clamp(0.0, 1.0),
                          child: IgnorePointer(ignoring: t <= 0.5, child: _buildCollapsedNav(context)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildExpandedNav(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final selectedTileColor = colorScheme.primaryContainer.withValues(alpha: 0.6);
    final selectedTileShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

    Widget withTopHighlight({required bool isSelected, required Widget child}) {
      return Padding(
        padding: const EdgeInsets.only(left: 4.0, right: 4.0, top: 4.0, bottom: 4.0),
        child: Material(
          color: isSelected ? selectedTileColor : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
    }

    final isOnDiscovery = widget.location == '/';
    final isOnDashboard = widget.location == '/dashboard';
    final isOnDownloads = widget.location == '/downloads';
    final isOnSchedules = widget.location == '/schedules';
    final isOnSipRooms = widget.location == '/sip-rooms';
    final isDevSubRoute =
        widget.location == '/sip-test' ||
        widget.location == '/debug-ui-kit' ||
        widget.location == '/debug-shared-prefs' ||
        widget.location == '/debug-avatar-config';
    final isOnSettings = widget.location.startsWith('/settings') || isDevSubRoute;
    final isOnSettingsGeneral = widget.location == '/settings/general';
    final isOnSettingsDirectories = widget.location == '/settings/directories';
    final isOnSettingsAudio = widget.location == '/settings/audio';
    final isOnSettingsAbout = widget.location == '/settings/about';
    final isOnSettingsDeveloper = widget.location == '/settings/developer' || isDevSubRoute;

    final hasSelectedServer = SelectedServer.server != null;
    final canShowDashboard = hasSelectedServer || _showInstalledOnly;
    final isSipRegistered = _sipBackend.registrationState.state == RegistrationStateEnum.REGISTERED;
    final canShowVoiceRooms = hasSelectedServer && isSipRegistered;
    final downloadBadge = _downloadQueue.badgeCount;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _AnimatedSidebarItem(
                show: canShowDashboard,
                child: withTopHighlight(
                  isSelected: isOnDashboard,
                  child: ListTile(
                    leading: const Icon(Icons.dashboard),
                    title: const Text('Game Library'),
                    selected: isOnDashboard,
                    shape: selectedTileShape,
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      if (!isOnDashboard) {
                        context.go('/dashboard');
                      }
                    },
                  ),
                ),
              ),
              _AnimatedSidebarItem(
                show: canShowDashboard,
                child: withTopHighlight(
                  isSelected: isOnDownloads,
                  child: ListTile(
                    leading: downloadBadge > 0
                        ? Badge(label: Text('$downloadBadge'), child: const Icon(Icons.download_rounded))
                        : const Icon(Icons.download_rounded),
                    title: const Text('Downloads'),
                    selected: isOnDownloads,
                    shape: selectedTileShape,
                    onTap: () {
                      if (!widget.isPermanent) Navigator.pop(context);
                      if (!isOnDownloads) context.go('/downloads');
                    },
                  ),
                ),
              ),
              _AnimatedSidebarItem(
                show: canShowVoiceRooms,
                child: withTopHighlight(
                  isSelected: isOnSipRooms,
                  child: ListTile(
                    leading: const Icon(Icons.call),
                    title: const Text('Voice Rooms'),
                    selected: isOnSipRooms,
                    shape: selectedTileShape,
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      if (!isOnSipRooms) {
                        context.go('/sip-rooms');
                      }
                    },
                  ),
                ),
              ),
              _AnimatedSidebarItem(
                show: hasSelectedServer,
                child: withTopHighlight(
                  isSelected: isOnSchedules,
                  child: ListTile(
                    leading: const Icon(Icons.calendar_month),
                    title: const Text('Game Schedules'),
                    selected: isOnSchedules,
                    shape: selectedTileShape,
                    onTap: () {
                      if (!widget.isPermanent) {
                        Navigator.pop(context);
                      }
                      if (!isOnSchedules) {
                        context.go('/schedules');
                      }
                    },
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: ExpansionTile(
                  leading: const Icon(Icons.settings),
                  title: const Text('Settings'),
                  initiallyExpanded: isOnSettings,
                  children: [
                    withTopHighlight(
                      isSelected: isOnSettingsGeneral,
                      child: ListTile(
                        leading: const Icon(Icons.tune_rounded),
                        title: const Text('General'),
                        selected: isOnSettingsGeneral,
                        shape: selectedTileShape,
                        contentPadding: const EdgeInsets.only(left: 52, right: 16),
                        onTap: () {
                          if (!widget.isPermanent) {
                            Navigator.pop(context);
                          }
                          context.go('/settings/general');
                        },
                      ),
                    ),
                    withTopHighlight(
                      isSelected: isOnSettingsDirectories,
                      child: ListTile(
                        leading: const Icon(Icons.folder),
                        title: const Text('Install Directories'),
                        selected: isOnSettingsDirectories,
                        shape: selectedTileShape,
                        contentPadding: const EdgeInsets.only(left: 52, right: 16),
                        onTap: () {
                          if (!widget.isPermanent) {
                            Navigator.pop(context);
                          }
                          context.go('/settings/directories');
                        },
                      ),
                    ),
                    withTopHighlight(
                      isSelected: isOnSettingsAudio,
                      child: ListTile(
                        leading: const Icon(Icons.headset_mic_rounded),
                        title: const Text('Audio'),
                        selected: isOnSettingsAudio,
                        shape: selectedTileShape,
                        contentPadding: const EdgeInsets.only(left: 52, right: 16),
                        onTap: () {
                          if (!widget.isPermanent) {
                            Navigator.pop(context);
                          }
                          context.go('/settings/audio');
                        },
                      ),
                    ),
                    withTopHighlight(
                      isSelected: isOnSettingsAbout,
                      child: ListTile(
                        leading: const Icon(Icons.info),
                        title: const Text('About'),
                        selected: isOnSettingsAbout,
                        shape: selectedTileShape,
                        contentPadding: const EdgeInsets.only(left: 52, right: 16),
                        onTap: () {
                          if (!widget.isPermanent) {
                            Navigator.pop(context);
                          }
                          context.go('/settings/about');
                        },
                      ),
                    ),
                    if (_devToolsState.isUnlocked || kDebugMode)
                      withTopHighlight(
                        isSelected: isOnSettingsDeveloper,
                        child: ListTile(
                          leading: const Icon(Icons.developer_board),
                          title: const Text('Developer'),
                          selected: isOnSettingsDeveloper,
                          shape: selectedTileShape,
                          contentPadding: const EdgeInsets.only(left: 52, right: 16),
                          onTap: () {
                            if (!widget.isPermanent) {
                              Navigator.pop(context);
                            }
                            context.go('/settings/developer');
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        withTopHighlight(
          isSelected: isOnDiscovery,
          child: ListTile(
            leading: const Icon(Icons.router),
            title: const Text('Server Discovery'),
            selected: isOnDiscovery,
            shape: selectedTileShape,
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
                  await authService.dispose(_sipBackend);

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
        ),
      ],
    );
  }
}

/// Sidebar shell that wraps pages with navigation sidebar
class SidebarShell extends StatefulWidget {
  final Widget child;
  final GoRouterState state;

  const SidebarShell({super.key, required this.child, required this.state});

  @override
  State<SidebarShell> createState() => SidebarShellState();
}

class SidebarShellState extends State<SidebarShell> with SingleTickerProviderStateMixin {
  bool drawerOpen = false;
  bool _sidebarCollapsed = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final AppSettingsService _settingsService = AppSettingsService();
  late AnimationController _animationController;
  String _previousLocation = '';

  // Update checker
  DesktopUpdaterController? _updateController;
  bool _mandatoryUpdatePending = false;
  bool _updateSigVerified = false;
  bool _updateSnackbarShown = false;
  StreamSubscription<bool>? _sigStatusSub;
  VoidCallback? _controllerListener;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _previousLocation = widget.state.uri.path;
    _settingsService.getSidebarCollapsed().then((collapsed) {
      if (mounted) setState(() => _sidebarCollapsed = collapsed);
    });
    AppNotificationService().addListener(_onNotificationChanged);
    _initUpdateChecker();

    // Set initial state without animation for detail pages (back button pages)
    final isDetailPage =
        _previousLocation == '/avatar-editor' ||
        _previousLocation == '/avatar-sync' ||
        _previousLocation == '/sip-test' ||
        _previousLocation == '/sip-call' ||
        _previousLocation == '/licenses' ||
        _previousLocation == '/debug-ui-kit' ||
        _previousLocation == '/debug-shared-prefs' ||
        _previousLocation == '/debug-avatar-config' ||
        _previousLocation.startsWith('/game/');
    if (isDetailPage) {
      _animationController.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(SidebarShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newLocation = widget.state.uri.path;
    final oldLocation = oldWidget.state.uri.path;

    if (oldLocation != newLocation) {
      _previousLocation = newLocation;

      // Top-level pages: Server Discovery, Game Library, Downloads, Schedules, Settings, Voice Rooms
      final oldIsMenu =
          oldLocation == '/' ||
          oldLocation == '/dashboard' ||
          oldLocation == '/downloads' ||
          oldLocation == '/schedules' ||
          oldLocation.startsWith('/settings') ||
          oldLocation == '/sip-rooms';
      final newIsMenu =
          newLocation == '/' ||
          newLocation == '/dashboard' ||
          newLocation == '/downloads' ||
          newLocation == '/schedules' ||
          newLocation.startsWith('/settings') ||
          newLocation == '/sip-rooms';
      // Detail pages: Everything else
      final oldIsBack =
          oldLocation == '/avatar-editor' ||
          oldLocation == '/avatar-sync' ||
          oldLocation == '/sip-test' ||
          oldLocation == '/sip-call' ||
          oldLocation == '/licenses' ||
          oldLocation == '/debug-ui-kit' ||
          oldLocation == '/debug-shared-prefs' ||
          oldLocation == '/debug-avatar-config' ||
          oldLocation.startsWith('/game/');
      final newIsBack =
          newLocation == '/avatar-editor' ||
          newLocation == '/avatar-sync' ||
          newLocation == '/sip-test' ||
          newLocation == '/sip-call' ||
          newLocation == '/licenses' ||
          newLocation == '/debug-ui-kit' ||
          newLocation == '/debug-shared-prefs' ||
          newLocation == '/debug-avatar-config' ||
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
    print('SidebarShell.dispose: DISPOSING sidebar shell!');
    AppNotificationService().removeListener(_onNotificationChanged);
    _animationController.dispose();
    _sigStatusSub?.cancel();
    if (_controllerListener != null) {
      _updateController?.removeListener(_controllerListener!);
    }
    AppUpdateService().dispose();
    super.dispose();
    print('SidebarShell.dispose: Sidebar shell disposed');
  }

  void _onNotificationChanged() {
    if (mounted) setState(() {});
  }

  bool _stateHasPendingUpdate(UpdateState state) {
    return state is UpdateAvailable ||
        state is UpdateFreshInstallRequired ||
        state is UpdateBlockedBySupportPolicy ||
        state is UpdateDownloading ||
        state is UpdateReadyToInstall ||
        state is UpdateInstalling;
  }

  bool _stateIsMandatory(UpdateState state, {required bool previousMandatory}) {
    return switch (state) {
      UpdateAvailable(:final mandatory) => mandatory,
      UpdateFreshInstallRequired(:final mandatory) => mandatory,
      UpdateBlockedBySupportPolicy() => true,
      UpdateReadyToInstall(:final mandatory) => mandatory,
      UpdateDownloading() || UpdateInstalling() => previousMandatory,
      _ => false,
    };
  }

  void _initUpdateChecker() {
    Future.microtask(() async {
      try {
        final lanBase = SelectedServer.ipAddress != null
            ? 'http://${SelectedServer.ipAddress}'
            : 'http://lannexus.local';
        final service = AppUpdateService();
        final controller = await service.getTrustedController(
          lanBaseUrl: lanBase,
          cloudManifestUrl: 'https://deploy.lannexus.cloud/app-archive.json',
        );

        // Signature must be verified before mandatory block is allowed.
        // This prevents a rogue server from using mandatory:true to lock the app.
        _sigStatusSub = service.sigStatusStream?.listen((sigVerified) {
          if (!mounted) return;
          setState(() {
            final state = controller.state;
            _updateSigVerified = sigVerified;
            _mandatoryUpdatePending =
                sigVerified && _stateIsMandatory(state, previousMandatory: _mandatoryUpdatePending);
          });
        });

        await Future.delayed(const Duration(seconds: 3));
        if (!mounted) return;
        final sigVerified = service.latestSigResult ?? false;
        setState(() {
          final state = controller.state;
          _updateController = controller;
          _updateSigVerified = sigVerified;
          _mandatoryUpdatePending = sigVerified && _stateIsMandatory(state, previousMandatory: _mandatoryUpdatePending);
        });

        // Show a banner for non-mandatory updates (once per session),
        // but only if the user hasn't already skipped this version.
        final state = controller.state;
        final hasUpdate = _stateHasPendingUpdate(state);
        final isMandatory = _stateIsMandatory(state, previousMandatory: _mandatoryUpdatePending);
        if (!_updateSnackbarShown && hasUpdate && !isMandatory) {
          final prefs = await SharedPreferences.getInstance();
          final skippedVersion = prefs.getString('update_skipped_version');
          final alreadySkipped = skippedVersion != null && skippedVersion == controller.appVersion;
          if (!alreadySkipped) {
            _updateSnackbarShown = true;
            AppNotificationService().show(
              AppNotification(
                message: controller.appVersion != null
                    ? 'Version ${controller.appVersion} is available'
                    : 'A new update is available',
                actionLabel: 'View',
                onAction: () {
                  if (mounted) context.go('/settings/about');
                },
              ),
            );
          }
        }

        _controllerListener = () {
          if (!mounted) return;
          setState(() {
            _mandatoryUpdatePending =
                _updateSigVerified && _stateIsMandatory(controller.state, previousMandatory: _mandatoryUpdatePending);
          });
        };
        controller.addListener(_controllerListener!);
      } catch (e) {
        debugPrint('Failed to initialize update checker: $e');
      }
    });
  }

  Widget? _getLeadingForRoute(BuildContext context, String location, bool isLargeScreen) {
    // Top-level pages with drawer navigation
    final isTopLevel =
        location == '/' ||
        location == '/dashboard' ||
        location == '/downloads' ||
        location == '/schedules' ||
        location.startsWith('/settings') ||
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
        location == '/licenses' ||
        location == '/debug-ui-kit' ||
        location == '/debug-shared-prefs' ||
        location == '/debug-avatar-config' ||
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

          if (location == '/avatar-editor' || location == '/licenses') {
            context.go('/settings');
            return;
          }

          if (location == '/sip-test' ||
              location == '/debug-ui-kit' ||
              location == '/debug-shared-prefs' ||
              location == '/debug-avatar-config') {
            context.go('/settings/developer');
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
        location == '/downloads' ||
        location == '/schedules' ||
        location.startsWith('/settings') ||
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

    return LayoutBuilder(
      builder: (context, constraints) {
        // Check if screen is large enough for permanent sidebar
        final isLargeScreen = constraints.maxWidth >= 768;

        // Update title bar with the leading widget
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final titleBarState = context.findAncestorStateOfType<TitleBarShellState>();
          if (titleBarState != null) {
            final leading = _getLeadingForRoute(context, location, isLargeScreen);
            titleBarState.updateLeading(leading);
          }
        });

        // Always show permanent sidebar on large screens
        final showPermanentSidebar = isLargeScreen;

        final mainLayout = showPermanentSidebar
            ? Row(
                children: [
                  // Permanent sidebar on large screens
                  RepaintBoundary(
                    key: const ValueKey('permanent_sidebar'),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        border: Border(right: BorderSide(color: colorScheme.outlineVariant, width: 1)),
                      ),
                      child: _PersistentNavSidebar(
                        location: location,
                        isPermanent: true,
                        isCollapsed: _sidebarCollapsed,
                        onToggleCollapsed: () {
                          setState(() => _sidebarCollapsed = !_sidebarCollapsed);
                          _settingsService.setSidebarCollapsed(_sidebarCollapsed);
                        },
                      ),
                    ),
                  ),
                  // Main content area
                  Expanded(child: _wrapWithUpdateBanner(widget.child)),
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
                body: _wrapWithUpdateBanner(widget.child),
              );

        // Overlay covers the full area (sidebar + content) but NOT the title bar,
        // since SidebarShell sits inside TitleBarShell.
        if (_mandatoryUpdatePending && _updateController != null && !kDebugMode) {
          return Stack(
            children: [
              mainLayout,
              _MandatoryUpdateOverlay(controller: _updateController!),
            ],
          );
        }

        return mainLayout;
      },
    );
  }

  Widget _wrapWithUpdateBanner(Widget child) {
    final notification = AppNotificationService().current;
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: Stack(
        children: [
          child,
          if (notification != null)
            Positioned(left: 16, right: 16, bottom: 16, child: _UpdateBanner(notification: notification)),
        ],
      ),
    );
  }
}

// Extension to access sidebar shell state
extension SidebarShellContext on BuildContext {
  SidebarShellState? get sidebarShellState => findAncestorStateOfType<SidebarShellState>();
}

/// Small in-content-area banner for in-app notifications. Sits inside the
/// content area, never overlapping the sidebar or title bar.
class _UpdateBanner extends StatelessWidget {
  final AppNotification notification;

  const _UpdateBanner({required this.notification});

  void _trigger(VoidCallback? action) {
    AppNotificationService().dismiss();
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final (Color bg, Color fg, Color actionFg, IconData icon) = switch (notification.type) {
      AppNotificationType.error => (
        colorScheme.errorContainer,
        colorScheme.onErrorContainer,
        colorScheme.error,
        Icons.error_outline_rounded,
      ),
      AppNotificationType.success => (
        colorScheme.primaryContainer,
        colorScheme.onPrimaryContainer,
        colorScheme.primary,
        Icons.check_circle_outline_rounded,
      ),
      AppNotificationType.warning => (
        colorScheme.tertiaryContainer,
        colorScheme.onTertiaryContainer,
        colorScheme.tertiary,
        Icons.warning_amber_rounded,
      ),
      AppNotificationType.info => (
        colorScheme.inverseSurface,
        colorScheme.onInverseSurface,
        colorScheme.inversePrimary,
        Icons.info_outline_rounded,
      ),
    };

    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      color: bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(notification.message, style: textTheme.bodySmall?.copyWith(color: fg)),
            ),
            if (notification.secondaryActionLabel != null) ...[
              const SizedBox(width: 4),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: fg.withValues(alpha: 0.8),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _trigger(notification.onSecondaryAction),
                child: Text(notification.secondaryActionLabel!),
              ),
            ],
            if (notification.actionLabel != null) ...[
              const SizedBox(width: 4),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: actionFg,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: () => _trigger(notification.onAction),
                child: Text(notification.actionLabel!),
              ),
            ],
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => AppNotificationService().dismiss(),
              child: Icon(Icons.close, size: 16, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

/// Blocking overlay shown inside the content area (below the title bar) when a
/// mandatory, signature-verified update is available.
class _MandatoryUpdateOverlay extends StatelessWidget {
  final DesktopUpdaterController controller;
  const _MandatoryUpdateOverlay({required this.controller});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: colorScheme.surface.withValues(alpha: 0.96),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.system_update_alt_rounded, size: 64, color: colorScheme.primary),
                const SizedBox(height: 24),
                Text(
                  'Update Required',
                  style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'A mandatory update is available for LAN Nexus. '
                  'You must install it before continuing.',
                  style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) {
                    final state = controller.state;

                    if (state is UpdateDownloading) {
                      final total = state.totalBytes;
                      final progress = total > 0 ? state.receivedBytes / total : null;
                      final receivedKb = state.receivedBytes / 1024;
                      final totalKb = total / 1024;
                      return Column(
                        children: [
                          LinearProgressIndicator(value: progress),
                          const SizedBox(height: 12),
                          Text(
                            '${((progress ?? 0) * 100).toStringAsFixed(0)}%  '
                            '(${receivedKb.toStringAsFixed(1)} / '
                            '${totalKb.toStringAsFixed(1)} KB)',
                            style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      );
                    }

                    if (state is UpdateReadyToInstall) {
                      return Column(
                        children: [
                          Icon(Icons.check_circle_outline, color: colorScheme.primary, size: 40),
                          const SizedBox(height: 12),
                          Text('Update downloaded. Restart to apply.', style: textTheme.bodyMedium),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: () => restartApp(controller: controller),
                            icon: const Icon(Icons.restart_alt_rounded),
                            label: const Text('Restart Now'),
                          ),
                        ],
                      );
                    }

                    if (state is UpdateInstalling) {
                      return Column(
                        children: [
                          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(height: 12),
                          Text('Installing update…', style: textTheme.bodyMedium),
                        ],
                      );
                    }

                    if (state is UpdateFreshInstallRequired) {
                      return FilledButton.icon(
                        onPressed: () => controller.openFreshInstallDownload(),
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('Open Download Page'),
                      );
                    }

                    final sizeKb = controller.activeDescriptor != null
                        ? controller.activeDescriptor!.artifact.length / 1024
                        : null;

                    return FilledButton.icon(
                      onPressed: () => controller.downloadUpdate(),
                      icon: const Icon(Icons.download_rounded),
                      label: Text(
                        sizeKb != null ? 'Install Update  (${sizeKb.toStringAsFixed(1)} KB)' : 'Install Update',
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
