import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../providers/server_provider.dart';
import '../widgets/network_background.dart';
import '../../data/datasources/server_discovery_datasource.dart';
import '../../domain/repositories/server_repository.dart';
import '../../data/datasources/game_datasource.dart';
import '../../data/datasources/api_game_datasource.dart';
import '../../data/datasources/local_storage_datasource.dart';
import '../../data/repositories/game_repository_impl.dart';
import '../../data/datasources/game_schedule_datasource.dart';
import '../../data/repositories/game_schedule_repository_impl.dart';
import '../../data/services/game_storage_service.dart';
import '../../data/services/image_cache_service.dart';
import '../../data/services/auth_service.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import '../bloc/game_schedule/game_schedule_bloc.dart';
import '../../core/utils/app_notification_service.dart';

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
  bool _isLocalStorageInitialized = false;
  bool _showOfflineOption = false;
  Timer? _offlineTimer;
  String? _clientVersion;
  int? _clientMajorVersion;
  final FocusNode _focusNode = FocusNode();
  bool _connecting = false;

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
      final hadFilteredServers = _filteredServers.isNotEmpty;

      setState(() {
        _servers = servers;
        _applyFilter();
        _loading = false;
      });

      final hasFilteredServers = _filteredServers.isNotEmpty;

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
      } else if (hasFilteredServers) {
        // Cancel timer only on transition to "servers found" or if timer is active.
        if (!hadFilteredServers || _offlineTimer != null) {
          print('Servers found - cancelling offline timer');
        }

        if (_offlineTimer != null) {
          _offlineTimer!.cancel();
          _offlineTimer = null;
        }

        if (_showOfflineOption) {
          setState(() {
            _showOfflineOption = false;
          });
        }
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
                  context.showBanner('Please enter an IP address or hostname');
                  return;
                }

                if (protocol != 'http' && protocol != 'https') {
                  context.showBanner('Protocol must be http or https');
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
    if (_connecting) AuthService().cancelPendingLogin();
    _pulseController.dispose();
    _subscription.cancel();
    _provider.dispose();
    _offlineTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _onServerTap(DiscoveredServer server) async {
    if (_connecting) return;
    _connecting = true;
    await _provider.stop();
    await AuthService().disconnect();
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

    final status = ValueNotifier<String>('Checking server identity and sign-in policy...');
    BuildContext? waitingContext;
    if (!mounted) return;
    final waiting = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        waitingContext = dialogContext;
        return PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('Connecting'),
            content: ValueListenableBuilder<String>(
              valueListenable: status,
              builder: (_, message, child) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [const LinearProgressIndicator(), const SizedBox(height: 16), Text(message)],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  status.value = 'Cancelling sign-in...';
                  await AuthService().cancelPendingLogin();
                },
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
      },
    );
    // Ensure the modal exists even when a local server responds before the next frame.
    await WidgetsBinding.instance.endOfFrame;
    final authError = await apiDataSource.ensureAuthenticated(
      confirm: _confirmServer,
      onStatus: (message) => status.value = message,
    );
    if (waitingContext?.mounted == true) Navigator.of(waitingContext!).pop();
    await waiting;
    status.dispose();
    _connecting = false;
    if (authError != null) {
      apiDataSource.dispose();
      SelectedServer.server = null;
      await AuthService().disconnect();
      _provider.start();
      if (mounted) {
        setState(() => _scanning = true);
        final retry = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Could not connect'),
            content: Text(authError),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
              TextButton(
                onPressed: () async {
                  String message = 'Saved server sign-in removed.';
                  try {
                    await AuthService().forget(baseUrl: baseUrl);
                  } catch (error) {
                    message = error.toString();
                  }
                  if (!context.mounted) return;
                  Navigator.pop(context, false);
                  if (mounted) this.context.showBanner(message, type: AppNotificationType.warning);
                },
                child: const Text('Forget saved sign-in'),
              ),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Retry')),
            ],
          ),
        );
        if (retry == true && mounted) _onServerTap(server);
      }
      return;
    }

    // Initialize image cache service
    final imageCacheService = ImageCacheService();
    imageCacheService.initialize();

    final repository = GameRepositoryImpl(dataSource, storageService, imageCacheService, apiDataSource: apiDataSource);
    if (!mounted) return;
    await context.read<GameScheduleBloc>().updateRepository(
      GameScheduleRepositoryImpl(
        GameScheduleDataSource(baseUrl: baseUrl, authService: AuthService()),
      ),
      liveUpdates: apiDataSource.scheduleSyncRequests,
    );
    if (!mounted) return;
    context.read<GameBloc>().updateRepository(repository);

    try {
      await AuthService().syncLocalProfile();
    } catch (_) {
      if (mounted) {
        context.showBanner(
          'Profile sync failed. Your local profile is unchanged; retry in Settings.',
          type: AppNotificationType.warning,
        );
      }
    }
    if (mounted) context.go('/dashboard');
  }

  Future<bool> _confirmServer(ServerSecurityWarning warning, String origin, String serverName) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(
              warning == ServerSecurityWarning.insecureHttp
                  ? 'Unencrypted server connection'
                  : 'Server identity changed',
            ),
            content: Text(
              warning == ServerSecurityWarning.insecureHttp
                  ? '$serverName ($origin) uses HTTP. Your session and profile can be intercepted on this network. HTTPS is recommended. Connect anyway?'
                  : '$origin now identifies as a different server ($serverName). Saved credentials for the previous server will not be sent. Trust the new identity?',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Connect')),
            ],
          ),
        ) ??
        false;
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
                hasScrollBody: false,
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
    final isInMaintenance = server.maintenance;
    final isDisabled = versionStatus != null || isInMaintenance;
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
                              if (isInMaintenance) ...[
                                const SizedBox(width: 6),
                                _buildMaintenanceChip(colorScheme, textTheme),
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

  Widget _buildMaintenanceChip(ColorScheme colorScheme, TextTheme textTheme) {
    return Tooltip(
      message: 'This server is down for maintenance',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: colorScheme.secondaryContainer, borderRadius: BorderRadius.circular(6)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.build_rounded, size: 10, color: colorScheme.onSecondaryContainer),
            const SizedBox(width: 3),
            Text(
              'Maintenance',
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSecondaryContainer,
                fontWeight: FontWeight.bold,
                fontSize: 10,
              ),
            ),
          ],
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
}
