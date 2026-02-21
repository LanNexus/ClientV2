import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../providers/server_provider.dart';
import '../providers/avatar_config_provider.dart';
import '../widgets/network_background.dart';
import '../../data/datasources/server_discovery_datasource.dart';
import '../../domain/repositories/server_repository.dart';
import '../../data/datasources/game_datasource.dart';
import '../../data/datasources/api_game_datasource.dart';
import '../../data/datasources/local_storage_datasource.dart';
import '../../data/repositories/game_repository_impl.dart';
import '../../data/services/game_storage_service.dart';
import '../../data/services/image_cache_service.dart';
import '../../data/services/user_sync_service.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';

enum _VersionStatus { outdated, tooNew }

class ServerDiscoveryPage extends StatefulWidget {
  const ServerDiscoveryPage({super.key});

  @override
  State<ServerDiscoveryPage> createState() => _ServerDiscoveryPageState();
}

class _ServerDiscoveryPageState extends State<ServerDiscoveryPage> with SingleTickerProviderStateMixin {
  late final ServerProvider _provider;
  late final ServerRepository _repository;
  late final ServerDiscoveryDataSource _dataSource;
  List<DiscoveredServer> _servers = [];
  List<DiscoveredServer> _filteredServers = [];
  bool _loading = true;
  bool _scanning = true;
  bool _hideOnlineServers = true; // Start with cloud mode off
  late final StreamSubscription<List<DiscoveredServer>> _subscription;
  late final AnimationController _pulseController;
  LocalStorageDataSource? _localStorage;
  bool _hasCheckedForCachedGames = false;
  bool _isLocalStorageInitialized = false;
  bool _showOfflineOption = false;
  Timer? _offlineTimer;
  String? _clientVersion;
  int? _clientMajorVersion;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _initializeLocalStorage();
    _loadClientVersion();
    _pulseController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat();
    _dataSource = ServerDiscoveryDataSource();
    _repository = ServerRepositoryImpl(_dataSource);
    _provider = ServerProvider(_repository);
    _provider.start();
    _subscription = _provider.servers.listen((servers) {
      setState(() {
        _servers = servers;
        _applyFilter();
        _loading = false;
      });

      // Start timer if no filtered servers found and timer not already running
      if (_filteredServers.isEmpty && _offlineTimer == null && !_loading) {
        print('Starting 10-second offline timer...');
        _offlineTimer = Timer(const Duration(seconds: 10), () async {
          try {
            print('10 seconds elapsed - showing offline option');
            if (mounted && _filteredServers.isEmpty) {
              setState(() {
                _showOfflineOption = true;
              });
            }
          } catch (e, stackTrace) {
            print('Error in offline timer callback: $e');
            await Sentry.captureException(
              e,
              stackTrace: stackTrace,
              hint: Hint.withMap({'context': 'Offline timer callback'}),
            );
          }
        });
      } else if (_filteredServers.isNotEmpty) {
        // Cancel timer if filtered servers found
        print('Servers found - cancelling offline timer');
        _offlineTimer?.cancel();
        _offlineTimer = null;
        setState(() {
          _showOfflineOption = false;
        });
      }
    });
  }

  Future<void> _initializeLocalStorage() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _localStorage = LocalStorageDataSource(prefs);
      _isLocalStorageInitialized = true;
    });
  }

  Future<void> _loadClientVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _clientVersion = info.version;
        _clientMajorVersion = _parseMajorVersion(info.version);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _clientVersion = null;
        _clientMajorVersion = null;
      });
    }
  }

  int? _parseMajorVersion(String? version) {
    if (version == null || version.isEmpty) return null;
    final match = RegExp(r'^(\d+)').firstMatch(version.trim());
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  _VersionStatus? _getVersionStatus(DiscoveredServer server) {
    final serverMajor = _parseMajorVersion(server.version);
    if (serverMajor == null || _clientMajorVersion == null) return null;
    if (serverMajor < _clientMajorVersion!) {
      return _VersionStatus.outdated;
    }
    if (serverMajor > _clientMajorVersion!) {
      return _VersionStatus.tooNew;
    }
    return null;
  }

  Future<void> _checkForOfflineGames() async {
    // Check if we have cached games (for UI display purposes)
    if (_localStorage == null) return;

    final cachedGames = await _localStorage!.getCachedGames();
    return; // Just return, don't auto-navigate
  }

  Future<void> _goToOfflineMode() async {
    // Setup offline repository (no API datasource = offline mode)
    final dataSource = GameDataSource();
    final storageService = GameStorageService();
    final imageCacheService = ImageCacheService();
    imageCacheService.initialize();

    final repository = GameRepositoryImpl(dataSource, storageService, imageCacheService);

    if (!mounted) return;

    context.read<GameBloc>().updateRepository(repository);

    if (!mounted) return;

    // Load games in offline mode with automatic installed-only filter
    context.read<GameBloc>().add(const LoadGames());

    context.go('/dashboard');
  }

  void _applyFilter() {
    if (_hideOnlineServers) {
      _filteredServers = _servers.where((server) => server.isLan).toList();
    } else {
      _filteredServers = _servers;
    }
  }

  void _showManualServerEntryDialog() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final ipController = TextEditingController();
    final portController = TextEditingController(text: '80');
    final protocolController = TextEditingController(text: 'http');

    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.edit_location_outlined, color: colorScheme.primary),
              const SizedBox(width: 12),
              Text('Manual Server Entry', style: textTheme.titleLarge),
            ],
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Enter server details manually',
                  style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: ipController,
                  decoration: InputDecoration(
                    labelText: 'IP Address or Hostname',
                    hintText: '192.168.1.100 or server.local',
                    prefixIcon: const Icon(Icons.dns),
                    border: const OutlineInputBorder(),
                  ),
                  autofocus: true,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      flex: 1,
                      child: TextField(
                        controller: protocolController,
                        decoration: const InputDecoration(
                          labelText: 'Protocol',
                          hintText: 'http or https',
                          prefixIcon: Icon(Icons.security),
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 1,
                      child: TextField(
                        controller: portController,
                        decoration: const InputDecoration(
                          labelText: 'Port',
                          hintText: '80',
                          prefixIcon: Icon(Icons.numbers),
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: () {
                final ip = ipController.text.trim();
                final port = int.tryParse(portController.text.trim()) ?? 80;
                final protocol = protocolController.text.trim().toLowerCase();

                if (ip.isEmpty) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Please enter an IP address or hostname')));
                  return;
                }

                if (protocol != 'http' && protocol != 'https') {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Protocol must be http or https')));
                  return;
                }

                // Create a manual server entry
                final manualServer = DiscoveredServer(
                  protocol: protocol,
                  port: port,
                  serverName: 'Manual Entry',
                  version: '0.0',
                  lastSeen: DateTime.now(),
                  ipAddress: ip,
                  isLan: true,
                  resolvedIp: ip,
                );

                // Try to connect to this server
                Navigator.of(dialogContext).pop();
                _onServerTap(manualServer);
              },
              icon: const Icon(Icons.check),
              label: const Text('Connect'),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _subscription.cancel();
    _provider.dispose();
    _offlineTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _onServerTap(DiscoveredServer server) async {
    await _provider.stop();
    SelectedServer.server = server;
    setState(() {
      _scanning = false;
    });

    // Update GameBloc repository with new server
    if (!mounted) return;

    final dataSource = GameDataSource();
    final storageService = GameStorageService();

    // Build baseUrl - omit default ports (443 for https, 80 for http)
    String baseUrl;
    if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
      baseUrl = '${server.protocol}://${server.ipAddress}';
    } else {
      baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
    }
    final apiDataSource = ApiGameDataSource(baseUrl: baseUrl);

    // Step 1: Proactive authentication - login and get token
    print('Step 1: Authenticating with server...');
    final authenticated = await apiDataSource.ensureAuthenticated();
    if (!authenticated) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Authentication failed. Please try again.')));
      }
      return;
    }

    // Step 2: Get user details (handled automatically by machineLogin)
    print('Step 2: User details retrieved');

    // Initialize image cache service
    final imageCacheService = ImageCacheService();
    imageCacheService.initialize();

    final repository = GameRepositoryImpl(dataSource, storageService, imageCacheService, apiDataSource: apiDataSource);
    if (!mounted) return;
    context.read<GameBloc>().updateRepository(repository);

    // Step 3: Sync username if different from server
    print('Step 3: Checking username sync status...');
    final userSyncService = UserSyncService();
    final usernameNeedsSync = await userSyncService.checkUsernameNeedsSync();
    if (usernameNeedsSync) {
      print('Username differs from server, pushing local username...');
      await userSyncService.pushUsernameToServer();
    }

    // Step 4: Check if local avatar is same/different from server
    print('Step 4: Checking avatar sync status...');
    final avatarProvider = AvatarConfigProvider();
    final syncResult = await avatarProvider.checkAvatarSync();

    if (!mounted) return;

    // Step 5: Handle avatar sync decision
    if (syncResult == null) {
      print('Avatar sync check failed, proceeding to dashboard');
      context.go('/dashboard');
      return;
    }

    switch (syncResult.status) {
      case AvatarSyncStatus.synced:
        print('Step 5: Avatars synced, navigating to dashboard');
        context.go('/dashboard');
        break;

      case AvatarSyncStatus.push:
        print('Step 5: Pushing local avatar to server...');
        final success = await avatarProvider.pushAvatarToServer();
        if (success) {
          print('Avatar pushed successfully');
        } else {
          print('Failed to push avatar');
        }
        context.go('/dashboard');
        break;

      case AvatarSyncStatus.conflict:
        print('Step 5: Avatar conflict detected, showing sync screen');
        // Navigate to avatar sync page with server and local configs
        context.go(
          '/avatar-sync',
          extra: {'serverConfig': syncResult.serverConfig, 'localConfig': syncResult.localConfig},
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (node, event) {
        // Check for Shift+ESC
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            HardwareKeyboard.instance.isShiftPressed) {
          _showManualServerEntryDialog();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: NetworkBackground(
        child: CustomScrollView(
          slivers: [
            // Expressive App Bar with large title
            SliverAppBar.large(
              expandedHeight: 140,
              pinned: true,
              automaticallyImplyLeading: false,
              backgroundColor: colorScheme.surface.withValues(alpha: 0.85),
              flexibleSpace: FlexibleSpaceBar(
                title: Text(
                  'Discover',
                  style: textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.onSurface),
                ),
                titlePadding: const EdgeInsets.only(left: 24, bottom: 16),
              ),
              actions: [
                // Show offline games button after 10 seconds when no servers found but cached games exist
                if (_isLocalStorageInitialized && _localStorage != null && _showOfflineOption)
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _localStorage!.getCachedGames(),
                    builder: (context, snapshot) {
                      final hasCachedGames = (snapshot.data ?? []).isNotEmpty;
                      if (hasCachedGames) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilledButton.icon(
                            onPressed: _goToOfflineMode,
                            icon: const Icon(Icons.offline_bolt),
                            label: const Text('Offline Mode'),
                            style: FilledButton.styleFrom(
                              backgroundColor: colorScheme.primaryContainer,
                              foregroundColor: colorScheme.onPrimaryContainer,
                            ),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: IconButton(
                    icon: Icon(
                      _hideOnlineServers ? Icons.cloud_off : Icons.cloud_queue,
                      color: _hideOnlineServers ? colorScheme.primary : colorScheme.onSurfaceVariant,
                    ),
                    tooltip: _hideOnlineServers ? 'Show online servers' : 'Hide online servers',
                    onPressed: () {
                      setState(() {
                        _hideOnlineServers = !_hideOnlineServers;
                        _applyFilter();
                      });
                    },
                  ),
                ),
                if (_scanning)
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, child) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2, color: colorScheme.primary),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Scanning',
                                style: textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onPrimaryContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),

            // Content
            if (_loading)
              SliverFillRemaining(child: _buildLoadingState(context, colorScheme, textTheme))
            else if (_filteredServers.isEmpty)
              // Show loading/empty state or offline option
              SliverFillRemaining(
                child: _isLocalStorageInitialized && _localStorage != null
                    ? FutureBuilder<List<Map<String, dynamic>>>(
                        future: _localStorage!.getCachedGames(),
                        builder: (context, snapshot) {
                          final hasCachedGames = (snapshot.data ?? []).isNotEmpty;

                          // Show offline option if timer expired and cached games exist
                          if (_showOfflineOption && hasCachedGames) {
                            return _buildOfflineOptionState(context, colorScheme, textTheme);
                          }

                          // Show loading state if timer hasn't expired yet
                          if (!_showOfflineOption) {
                            return _buildLoadingState(context, colorScheme, textTheme);
                          }

                          // Show empty state only if no cached games and timer expired
                          return _buildEmptyState(context, colorScheme, textTheme);
                        },
                      )
                    : _buildLoadingState(context, colorScheme, textTheme),
              )
            else ...[
              // Server count header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${_filteredServers.length} server${_filteredServers.length != 1 ? 's' : ''} found',
                          style: textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSecondaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Server list
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final server = _filteredServers[index];
                    final isSelected = SelectedServer.server == server;
                    return _buildServerCard(context, server, isSelected, colorScheme, textTheme);
                  }, childCount: _filteredServers.length),
                ),
              ),

              // Security notice
              // SliverToBoxAdapter(child: _buildSecurityNotice(context, colorScheme, textTheme)),

              // Bottom spacing
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState(BuildContext context, ColorScheme colorScheme, TextTheme textTheme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return Transform.scale(
                scale: 1.0 + (_pulseController.value * 0.1),
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(color: colorScheme.primaryContainer, shape: BoxShape.circle),
                  child: Icon(Icons.wifi_find_rounded, size: 56, color: colorScheme.primary),
                ),
              );
            },
          ),
          const SizedBox(height: 32),
          Text(
            'Looking for servers',
            style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.onSurface),
          ),
          const SizedBox(height: 8),
          Text(
            'Scanning your local network...',
            style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: 200,
            child: LinearProgressIndicator(
              borderRadius: BorderRadius.circular(4),
              backgroundColor: colorScheme.surfaceContainerHighest,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, ColorScheme colorScheme, TextTheme textTheme) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(color: colorScheme.errorContainer, shape: BoxShape.circle),
            child: Icon(Icons.cloud_off_rounded, size: 56, color: colorScheme.error),
          ),
          const SizedBox(height: 32),
          Text(
            'No servers found',
            style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.onSurface),
          ),
          const SizedBox(height: 12),
          Text(
            'Make sure servers are running\non your local network',
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineOptionState(BuildContext context, ColorScheme colorScheme, TextTheme textTheme) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(color: colorScheme.primaryContainer, shape: BoxShape.circle),
            child: Icon(Icons.offline_bolt, size: 56, color: colorScheme.primary),
          ),
          const SizedBox(height: 32),
          Text(
            'No servers found',
            style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold, color: colorScheme.onSurface),
          ),
          const SizedBox(height: 12),
          Text(
            'You can still access your\ninstalled games offline',
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 32),
          FilledButton.icon(
            onPressed: _goToOfflineMode,
            icon: const Icon(Icons.offline_bolt),
            label: const Text('View Offline Games'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              textStyle: textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerCard(
    BuildContext context,
    DiscoveredServer server,
    bool isSelected,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final versionStatus = _getVersionStatus(server);
    final isDisabled = versionStatus != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  colors: [colorScheme.primaryContainer, colorScheme.primaryContainer.withValues(alpha: 0.8)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                )
              : null,
          color: isSelected ? null : colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          border: isSelected
              ? Border.all(color: colorScheme.primary, width: 2)
              : Border.all(color: colorScheme.outlineVariant, width: 1),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: colorScheme.primary.withValues(alpha: 0.2),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
          child: Opacity(
            opacity: isDisabled ? 0.6 : 1.0,
            child: InkWell(
              onTap: isDisabled ? null : () => _onServerTap(server),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    // Compact icon
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isSelected ? colorScheme.primary : colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.dns_rounded,
                        color: isSelected ? colorScheme.onPrimary : colorScheme.onPrimaryContainer,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  server.serverName,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: isSelected ? colorScheme.onSecondaryContainer : colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: server.isLan ? colorScheme.tertiary : colorScheme.secondary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  server.isLan ? 'LAN' : 'WAN',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: server.isLan ? colorScheme.onTertiary : colorScheme.onSecondary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                              if (versionStatus != null) ...[
                                const SizedBox(width: 6),
                                _buildVersionStatusChip(context, server, colorScheme, textTheme, versionStatus),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${server.ipAddress} · ${server.protocol} · Port ${server.port}',
                            style: textTheme.bodySmall?.copyWith(
                              color: isSelected ? colorScheme.onSecondaryContainer : colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (server.version.isNotEmpty)
                            Text(
                              'Version ${server.version}',
                              style: textTheme.bodySmall?.copyWith(
                                color: isSelected ? colorScheme.onSecondaryContainer : colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (isSelected) Icon(Icons.check_circle_rounded, color: colorScheme.primary, size: 24),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVersionStatusChip(
    BuildContext context,
    DiscoveredServer server,
    ColorScheme colorScheme,
    TextTheme textTheme,
    _VersionStatus status,
  ) {
    final isOutdated = status == _VersionStatus.outdated;
    final backgroundColor = isOutdated ? colorScheme.errorContainer : colorScheme.tertiaryContainer;
    final foregroundColor = isOutdated ? colorScheme.onErrorContainer : colorScheme.onTertiaryContainer;
    final label = isOutdated ? 'Outdated' : 'Too new';
    final tooltip = _clientVersion == null ? label : '$label · Client $_clientVersion · Server ${server.version}';

    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: backgroundColor, borderRadius: BorderRadius.circular(6)),
        child: Text(
          label,
          style: textTheme.labelSmall?.copyWith(color: foregroundColor, fontWeight: FontWeight.bold, fontSize: 10),
        ),
      ),
    );
  }

  Widget _buildExpressiveChip(BuildContext context, String label, bool isSelected) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isSelected ? colorScheme.primary.withValues(alpha: 0.2) : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: textTheme.labelMedium?.copyWith(
          color: isSelected ? colorScheme.primary : colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildSecurityNotice(BuildContext context, ColorScheme colorScheme, TextTheme textTheme) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: colorScheme.tertiary),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: colorScheme.onErrorContainer, borderRadius: BorderRadius.circular(14)),
              child: Icon(Icons.shield_rounded, color: colorScheme.errorContainer, size: 28),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Security Notice',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Only connect to servers you trust. Updates and data will be pulled from the selected server.',
                    style: textTheme.bodyMedium?.copyWith(color: colorScheme.onErrorContainer, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, ColorScheme colorScheme, TextTheme textTheme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5))),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: FilledButton.tonal(
                onPressed: () => Navigator.pushNamed(context, '/dashboard'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                child: Text('Dashboard', style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.pushNamed(context, '/settings'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
                child: Text(
                  'Settings',
                  style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: colorScheme.onPrimary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
