import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../domain/entities/game.dart';
import '../widgets/cached_network_image.dart';
import '../../data/services/game_storage_service.dart';
import '../../data/services/game_session_tracking_service.dart';
import '../providers/install_directories_provider.dart';
import '../providers/game_operations_provider.dart';
import '../../domain/entities/download_queue_item.dart';
import '../providers/download_queue_provider.dart';
import '../widgets/install_location_picker_dialog.dart';
import '../bloc/game/game_bloc.dart';
import '../bloc/game/game_event.dart';
import '../bloc/game/game_state.dart';
import '../../core/utils/app_notification_service.dart';
import '../widgets/server_booting_dialog.dart';

class GameDetailPage extends StatefulWidget {
  final Game game;
  final VoidCallback? onPlay;
  final VoidCallback? onInstall;

  const GameDetailPage({
    super.key,
    required this.game,
    this.onPlay,
    this.onInstall,
  });

  @override
  State<GameDetailPage> createState() => _GameDetailPageState();
}

class _GameDetailPageState extends State<GameDetailPage>
    with WidgetsBindingObserver {
  late InstallDirectoriesProvider _provider;
  late GameOperationsProvider _opsProvider;
  late GameStorageService _storageService;
  final _downloadQueue = DownloadQueueProvider();
  GameSessionTrackingService? _sessionTracker;
  bool _isInstalled = false;
  bool _isGameRunning = false;
  String? _currentInstallPath;
  final ScrollController _scrollController = ScrollController();
  double _scrollOffset = 0.0;
  double _maxScrollExtent = 0.0;
  double _remainingScroll = 0.0;
  Future<ImageInfo>? _logoImageInfoFuture;
  bool _showActionBarInAppBar = false;
  bool _isBarFullyCollapsed = false;
  static const double _heroExpandedHeight = 350.0;
  Timer? _runningCheckTimer;
  Timer? _lastPlayedUpdateTimer;
  DateTime? _lastButtonPress;
  bool _isLaunching = false;
  bool _isStopping = false;
  static const _buttonCooldown = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _provider = InstallDirectoriesProvider();
    _opsProvider = GameOperationsProvider.create();
    _storageService = GameStorageService();
    // Synchronous initial check using the path already on the game object —
    // same approach as GameCard, avoids any loading state on open.
    _isInstalled = _provider.isGameInstalled(widget.game.installPath);
    _downloadQueue.addListener(_onDownloadQueueChanged);
    _initializeProvider();
    _scrollController.addListener(_onScroll);
    _initializeLogoImage();
    WidgetsBinding.instance.addObserver(this);
    _initializeSessionTracker();
    _startRunningCheck();
    _startLastPlayedUpdateTimer();
  }

  void _initializeSessionTracker() {
    // Try to get session tracker from the GameBloc's launcher service
    try {
      final gameBloc = context.read<GameBloc>();
      _sessionTracker = gameBloc.launcherService?.sessionTracker;
    } catch (e, stackTrace) {
      // Session tracker not available
      Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Session tracker initialization'}),
      );
    }
  }

  void _startRunningCheck() {
    // Check game running status every 2 seconds
    _runningCheckTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      _checkGameRunning();
    });
    // Initial check
    _checkGameRunning();
  }

  void _startLastPlayedUpdateTimer() {
    _updateLastPlayedTimer();
  }

  void _updateLastPlayedTimer() {
    // Cancel existing timer
    _lastPlayedUpdateTimer?.cancel();

    // Don't update timer while game is running - keep showing "Just now"
    if (_isGameRunning) {
      return;
    }

    // Calculate appropriate refresh interval based on time since last played
    Duration refreshInterval;
    final lastPlayed = widget.game.lastPlayed;

    if (lastPlayed == null) {
      // No need to refresh if never played
      return;
    }

    final diff = DateTime.now().difference(lastPlayed);

    if (diff.inMinutes < 60) {
      // Refresh every 30 seconds when showing minutes
      refreshInterval = const Duration(seconds: 30);
    } else if (diff.inHours < 24) {
      // Refresh every 30 minutes when showing hours
      refreshInterval = const Duration(minutes: 30);
    } else {
      // Refresh every 12 hours when showing days/weeks
      refreshInterval = const Duration(hours: 12);
    }

    _lastPlayedUpdateTimer = Timer.periodic(refreshInterval, (timer) {
      if (mounted) {
        setState(() {
          // Trigger rebuild to update the time display
        });
        // Recalculate timer interval in case we've crossed a threshold
        _updateLastPlayedTimer();
      }
    });
  }

  void _checkGameRunning() {
    if (_sessionTracker != null && mounted) {
      final isRunning = _sessionTracker!.isTracking(widget.game.id);
      if (isRunning != _isGameRunning) {
        // Store previous state before updating
        final wasRunning = _isGameRunning;

        setState(() {
          _isGameRunning = isRunning;
          // Clear launching state when game starts running
          if (isRunning) {
            _isLaunching = false;
          }
        });

        // When game stops (was running, now not), update lastPlayed to NOW and restart timer
        if (wasRunning && !isRunning) {
          final now = DateTime.now();
          // Save to storage
          _storageService.saveGameLastPlayed(widget.game.id, now);

          // Update the BLoC state immediately to avoid flash
          final gameBloc = context.read<GameBloc>();
          if (gameBloc.state is GameLoaded) {
            final currentGames = (gameBloc.state as GameLoaded).games;
            final updatedGames = currentGames.map((g) {
              if (g.id == widget.game.id || g.gameID == widget.game.id) {
                return g.copyWith(lastPlayed: now);
              }
              return g;
            }).toList();
            // Update the repository and reload games
            gameBloc.add(LoadGames());
          }

          // Restart the update timer now that game has stopped
          _updateLastPlayedTimer();
        }
      }
    }
  }

  bool _canPressButton() {
    final now = DateTime.now();
    if (_lastButtonPress == null ||
        now.difference(_lastButtonPress!) >= _buttonCooldown) {
      _lastButtonPress = now;
      return true;
    }
    return false;
  }

  Future<void> _initializeProvider() async {
    try {
      await _provider.initialize();
      if (mounted) {
        await _checkInstallation();
      }
    } catch (e, stackTrace) {
      debugPrint('Error initializing provider: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Provider initialization',
          'game': widget.game.name,
        }),
      );
      // Provider initialization failed, but page can still function
    }
  }

  void _initializeLogoImage() {
    if (widget.game.logo != null) {
      final logoPath = widget.game.logo!;
      final isNetwork =
          logoPath.startsWith('http://') || logoPath.startsWith('https://');
      final imageProvider = isNetwork
          ? CachedNetworkImageProvider(
              networkUrl: logoPath,
              cachedPath: widget.game.cachedLogoPath,
            ) as ImageProvider
          : AssetImage(logoPath);
      _logoImageInfoFuture = _getImageInfo(imageProvider);
    }
  }

  double _calculateLogoHeight(
    BuildContext context,
    ImageInfo? imageInfo, {
    required double expandedHeight,
  }) {
    if (imageInfo == null) return 80.0; // Default height estimate

    final width = imageInfo.image.width.toDouble();
    final height = imageInfo.image.height.toDouble();
    final aspectRatio = width / height;
    late final double maxWidth;

    if (aspectRatio > 1.2) {
      maxWidth = (expandedHeight * 0.85);
    } else {
      maxWidth = (expandedHeight * 0.55);
    }

    return (maxWidth / aspectRatio).clamp(60.0, 300.0);
  }

  @override
  void dispose() {
    _runningCheckTimer?.cancel();
    _lastPlayedUpdateTimer?.cancel();
    _downloadQueue.removeListener(_onDownloadQueueChanged);
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _provider.dispose();
    _opsProvider.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    // Window was resized, update scroll-dependent state after the frame is built
    // to ensure MediaQuery has the new dimensions
    if (mounted && _scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _onScroll();
        }
      });
    }
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      setState(() {
        _scrollOffset = _scrollController.offset;
        _maxScrollExtent = _scrollController.position.maxScrollExtent;
        _remainingScroll = _maxScrollExtent - _scrollOffset;

        // Both thresholds use the actual SliverAppBar expandedHeight so they
        // stay in sync — no image bleed-through during the transition.
        const collapseThreshold = _heroExpandedHeight - 56.0; // 294px
        _isBarFullyCollapsed = _scrollOffset >= collapseThreshold;
        _showActionBarInAppBar = _scrollOffset >= collapseThreshold;
      });
    }
  }

  // Calculate opacity for the main action bar (fades out as we approach the
  // collapse threshold)
  double _getActionBarOpacity() {
    if (!_scrollController.hasClients) return 1.0;
    const collapseThreshold = _heroExpandedHeight - 56.0;
    final fadeStartOffset = collapseThreshold - 80;

    if (_scrollOffset < fadeStartOffset) {
      return 1.0;
    } else if (_scrollOffset >= collapseThreshold) {
      return 0.0;
    } else {
      return 1.0 - ((_scrollOffset - fadeStartOffset) / 80);
    }
  }

  void _onDownloadQueueChanged() {
    if (!mounted) return;
    // Re-check installation whenever this game's download transitions to complete.
    final completed = _downloadQueue.queue.any(
      (i) => i.game.id == widget.game.id && i.status == DownloadStatus.complete,
    );
    if (completed) {
      _checkInstallation();
    }
    setState(() {});
  }

  bool get _isGameQueued => _downloadQueue.queue.any(
    (i) =>
        i.game.id == widget.game.id &&
        (i.status == DownloadStatus.queued ||
            i.status == DownloadStatus.downloading ||
            i.status == DownloadStatus.extracting),
  );

  bool _shouldShowPlayButton() {
    // External platform launch requires an effective platform ID. Otherwise
    // the game follows the downloadable/installable flow.
    if (!widget.game.isDownloadable) {
      return true; // Steam, Epic, GOG, etc.
    }
    return _isInstalled;
  }

  bool get _shouldShowPlaySplitButton {
    return !_isGameRunning && _shouldShowPlayButton() && !_isGameQueued;
  }

  Future<void> _handleStopGame() async {
    if (_sessionTracker != null && !_isStopping) {
      setState(() => _isStopping = true);
      try {
        await _sessionTracker!.stopTrackingGame(
          widget.game.id,
          killProcess: true,
        );
        if (mounted) {
          setState(() {
            _isGameRunning = false;
          });
          context.showBanner(
            '${widget.game.name} stopped',
            autoDismiss: const Duration(seconds: 2),
          );
        }
      } finally {
        if (mounted) setState(() => _isStopping = false);
      }
    }
  }

  Future<void> _checkInstallation() async {
    // Check if game has an install path saved in storage
    final savedPath = await _storageService.getGameInstallPath(widget.game.id);
    final pathToCheck = savedPath ?? widget.game.installPath;

    if (mounted) {
      setState(() {
        _currentInstallPath = savedPath; // Store the saved path
        _isInstalled = _provider.isGameInstalled(pathToCheck);
      });
    }
  }

  Future<void> _handleInstall() async {
    if (!_canPressButton()) return;

    if (widget.onInstall != null) {
      widget.onInstall!();
      return;
    }

    // Check if game is downloadable - only downloadable games need installation
    if (!widget.game.isDownloadable) {
      // Handle platform games by launching them directly
      _launchGame();
      return;
    }

    // Ask user to select install location
    final selectedPath = await InstallLocationPickerDialog.show(
      context,
      _provider,
      widget.game.name,
    );

    if (selectedPath == null || !mounted) {
      return; // User cancelled
    }

    // Enqueue the download instead of launching a blocking dialog
    DownloadQueueProvider().enqueue(widget.game, selectedPath);

    if (!mounted) return;

    // Brief confirmation banner
    context.showBanner(
      '${widget.game.name} added to download queue',
      actionLabel: 'View',
      onAction: () {
        if (mounted) context.go('/downloads');
      },
      autoDismiss: const Duration(seconds: 3),
    );
  }

  void _handlePlay() {
    if (!_canPressButton()) return;
    _launchGame();
  }

  void _handleQuickStart() {
    if (!_canPressButton()) return;
    _launchGame(waitForServer: false);
  }

  Future<void> _launchGame({bool waitForServer = true}) async {
    // Prevent launching if already in progress
    if (_isLaunching) return;

    setState(() {
      _isLaunching = true;
    });

    final launcher = context.read<GameBloc>().launcherService;
    if (waitForServer &&
        widget.game.playScript?.contains('getOrStartServer') == true) {
      launcher?.setBootingDialogCallback((future, gameName) {
        if (!mounted) return Future.value(null);
        return ServerBootingDialog.show(
          context,
          serverFuture: future,
          gameName: gameName,
        );
      });
    } else {
      launcher?.setBootingDialogCallback(null);
    }

    // Show launching message
    context.showBanner(
      waitForServer
          ? 'Launching ${widget.game.name}…'
          : 'Starting ${widget.game.name} without waiting…',
      autoDismiss: const Duration(seconds: 2),
    );

    // Use BLoC to launch game (handles all game types: Steam, custom, etc.)
    context.read<GameBloc>().add(
      LaunchGame(widget.game.id, waitForServer: waitForServer),
    );

    // Reset launching flag after a delay
    Future.delayed(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _isLaunching = false;
        });
      }
    });
  }

  Widget _buildImage(String imagePath) {
    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      // Determine which cached path to use
      String? cachedPath;
      if (widget.game.headerImage == imagePath) {
        cachedPath = widget.game.cachedHeaderImagePath;
      } else if (widget.game.imageCard == imagePath) {
        cachedPath = widget.game.cachedImageCardPath;
      } else if (widget.game.heroImage == imagePath) {
        cachedPath = widget.game.cachedHeroImagePath;
      }

      return CachedNetworkImage(
        networkUrl: imagePath,
        cachedPath: cachedPath,
        fit: BoxFit.cover,
        errorWidget: Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Center(
            child: Icon(
              Icons.broken_image,
              size: 120,
              color: Theme.of(context).colorScheme.onSurfaceVariant
                  .withValues(alpha: 0.3),
            ),
          ),
        ),
      );
    } else {
      return Image.asset(imagePath, fit: BoxFit.cover);
    }
  }

  Widget _buildLogoImage(String logoPath) {
    final isNetwork =
        logoPath.startsWith('http://') || logoPath.startsWith('https://');

    return FutureBuilder<ImageInfo>(
      future: _logoImageInfoFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text(
            widget.game.name,
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          );
        }

        // Get aspect ratio if available, otherwise use default
        double aspectRatio = 2.0; // Default wide logo
        if (snapshot.hasData) {
          final imageInfo = snapshot.data!;
          final width = imageInfo.image.width.toDouble();
          final height = imageInfo.image.height.toDouble();
          aspectRatio = width / height;
        }

        // Build the image widget - it will display immediately if precached
        Widget imageWidget;
        if (isNetwork) {
          imageWidget = CachedNetworkImage(
            networkUrl: logoPath,
            cachedPath: widget.game.cachedLogoPath,
            fit: BoxFit.contain,
            errorWidget: Text(
              widget.game.name,
              style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          );
        } else {
          imageWidget = Image.asset(
            logoPath,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          );
        }

        // If wider than tall, constrain by width
        if (aspectRatio > 1.2) {
          return ClipRRect(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 320),
              child: imageWidget,
            ),
          );
        }
        // If taller than wide, constrain by width
        else if (aspectRatio < 0.8) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 150),
              child: Padding(
                padding: const EdgeInsets.only(top: 70),
                child: imageWidget,
              ),
            ),
          );
        }
        // If roughly square, constrain by width
        else {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: (MediaQuery.of(context).size.width * 0.5).clamp(
                  100,
                  200,
                ),
              ),
              child: imageWidget,
            ),
          );
        }
      },
    );
  }

  Future<ImageInfo> _getImageInfo(ImageProvider imageProvider) async {
    final completer = Completer<ImageInfo>();
    final stream = imageProvider.resolve(const ImageConfiguration());
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        if (!completer.isCompleted) {
          completer.complete(info);
        }
        stream.removeListener(listener);
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final screenHeight = MediaQuery.of(context).size.height;
    final expandedHeight = 350.0;
    final kToolbarHeight = 56.0;

    return BlocListener<GameBloc, GameState>(
      listener: (context, state) {
        // Show error banner when game launch fails
        if (state is GameError) {
          context.showBanner(state.message, type: AppNotificationType.error);
        }

        // Navigate back if the game has been removed from the list
        if (state is GameLoaded) {
          final gameStillExists = state.games.any(
            (g) => g.id == widget.game.id || g.gameID == widget.game.id,
          );
          if (!gameStillExists && context.mounted) {
            context.showBanner(
              'This game is no longer available.',
              autoDismiss: const Duration(seconds: 3),
            );
            context.pop();
          }
        }
      },
      child: BlocBuilder<GameBloc, GameState>(
        builder: (context, state) {
          // Get updated game from state if available
          Game currentGame = widget.game;
          if (state is GameLoaded) {
            final updatedGame = state.games.firstWhere(
              (g) => g.id == widget.game.id || g.gameID == widget.game.id,
              orElse: () => widget.game,
            );
            currentGame = updatedGame;
          }

          return _buildScaffold(
            context,
            colorScheme,
            textTheme,
            screenHeight,
            expandedHeight,
            kToolbarHeight,
            currentGame,
          );
        },
      ),
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
    double screenHeight,
    double expandedHeight,
    double kToolbarHeight,
    Game game,
  ) {
    return Stack(
      children: [
        Container(
          color: colorScheme.surface,
          child: CustomScrollView(
            controller: _scrollController,
            slivers: [
              // Parallax Hero Image
              SliverAppBar(
                expandedHeight: 350,
                pinned: true,
                stretch: true,
                backgroundColor: colorScheme.surface,
                surfaceTintColor: Colors.transparent,
                elevation: 0.0,
                scrolledUnderElevation: 0,
                forceMaterialTransparency: !_isBarFullyCollapsed,
                bottom: _isBarFullyCollapsed
                    ? PreferredSize(
                        preferredSize: const Size.fromHeight(2),
                        child: Container(
                          height: 2,
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                      )
                    : null,
                automaticallyImplyLeading: false,
                title: AnimatedOpacity(
                  opacity: _showActionBarInAppBar ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeIn,
                  child: Text(
                    game.name,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onPrimaryContainer,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                actions: [
                  AnimatedOpacity(
                    opacity: _showActionBarInAppBar ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeIn,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          switchInCurve: Curves.easeIn,
                          switchOutCurve: Curves.easeOut,
                          transitionBuilder: (child, animation) {
                            return FadeTransition(
                              opacity: animation,
                              child: child,
                            );
                          },
                          layoutBuilder: (currentChild, previousChildren) {
                            return Stack(
                              alignment: Alignment.center,
                              children: [...previousChildren, ?currentChild],
                            );
                          },
                          child: _isGameRunning
                              ? FilledButton.icon(
                                  key: const ValueKey('stop-appbar'),
                                  onPressed: _isStopping ? null : _handleStopGame,
                                  icon: _isStopping
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.stop_rounded, size: 20),
                                  label: Text(_isStopping ? 'Stopping…' : 'Stop'),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 60,
                                      vertical: 12,
                                    ),
                                    textStyle: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                    backgroundColor: colorScheme.error,
                                    foregroundColor: colorScheme.onError,
                                  ),
                                )
                              : _shouldShowPlayButton()
                              ? SizedBox(
                                  height: 48,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: SizedBox.expand(
                                          child: FilledButton.icon(
                                            key: const ValueKey('play-appbar'),
                                            onPressed: _isLaunching
                                                ? null
                                                : _handlePlay,
                                            icon: _isLaunching
                                                ? const SizedBox(
                                                    width: 20,
                                                    height: 20,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: Colors.white,
                                                        ),
                                                  )
                                                : const Icon(
                                                    Icons.play_arrow_rounded,
                                                    size: 20,
                                                  ),
                                            label: Text(
                                              _isLaunching
                                                  ? 'Launching...'
                                                  : 'Play',
                                            ),
                                            style: FilledButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 24,
                                                    vertical: 12,
                                                  ),
                                              minimumSize: const Size(0, 48),
                                              maximumSize: const Size(
                                                double.infinity,
                                                48,
                                              ),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              shape:
                                                  const RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.horizontal(
                                                          left: Radius.circular(
                                                            12,
                                                          ),
                                                        ),
                                                  ),
                                              textStyle: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 0),
                                      PopupMenuButton<String>(
                                        tooltip: 'Launch options',
                                        enabled: !_isLaunching,
                                        position: PopupMenuPosition.under,
                                        offset: const Offset(0, 6),
                                        padding: EdgeInsets.zero,
                                        onSelected: (value) {
                                          if (value == 'play') {
                                            _handlePlay();
                                          } else if (value == 'quickStart') {
                                            _handleQuickStart();
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          const PopupMenuItem(
                                            value: 'play',
                                            child: Row(
                                              children: [
                                                Icon(Icons.play_arrow_rounded),
                                                SizedBox(width: 8),
                                                Text('Play'),
                                              ],
                                            ),
                                          ),
                                          const PopupMenuItem(
                                            value: 'quickStart',
                                            child: Row(
                                              children: [
                                                Icon(Icons.flash_on_rounded),
                                                SizedBox(width: 8),
                                                Text('Offline mode'),
                                              ],
                                            ),
                                          ),
                                        ],
                                        child: SizedBox(
                                          width: 50,
                                          height: double.infinity,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: colorScheme.primary,
                                              borderRadius:
                                                  const BorderRadius.horizontal(
                                                    right: Radius.circular(12),
                                                  ),
                                              border: Border(
                                                left: BorderSide(
                                                  color: colorScheme.onPrimary
                                                      .withValues(alpha: 0.16),
                                                  width: 1,
                                                ),
                                              ),
                                            ),
                                            child: const Center(
                                              child: Icon(
                                                Icons.arrow_drop_down_rounded,
                                                size: 24,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : FilledButton.icon(
                                  key: ValueKey(
                                    _isGameQueued
                                        ? 'queued-appbar'
                                        : 'install-appbar',
                                  ),
                                  onPressed: _isGameQueued
                                      ? () => context.go('/downloads')
                                      : _handleInstall,
                                  icon: Icon(
                                    _isGameQueued
                                        ? Icons.queue_rounded
                                        : Icons.download_rounded,
                                    size: 20,
                                  ),
                                  label: Text(
                                    _isGameQueued ? 'In Queue' : 'Install',
                                  ),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 60,
                                      vertical: 12,
                                    ),
                                    textStyle: textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                    backgroundColor: colorScheme.secondary,
                                    foregroundColor: colorScheme.onSecondary,
                                  ),
                                ),
                        ),
                        if (game.type?.toLowerCase() == 'custom')
                          Builder(
                            builder: (context) => IconButton(
                              onPressed: () => _showMoreMenu(context),
                              icon: const Icon(Icons.more_vert_rounded),
                              tooltip: 'More options',
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                flexibleSpace: LayoutBuilder(
                  builder: (context, constraints) {
                    final currentHeight = constraints.maxHeight;
                    final expandedRange = expandedHeight - kToolbarHeight;
                    final shrinkRatio =
                        ((currentHeight - kToolbarHeight) / expandedRange)
                            .clamp(0.0, 1.0);

                    // Background parallax: image drifts up at 40% of the collapse rate
                    final parallaxOffset =
                        (1.0 - shrinkRatio) * expandedRange * 0.4;
                    // Logo fades in between shrinkRatio 0.25–0.65 to hide before full collapse
                    final logoOpacity = ((shrinkRatio - 0.25) / 0.4).clamp(
                      0.0,
                      1.0,
                    );
                    // Logo bottom position — stays near the lower 1/3 of the header
                    final logoBottom = shrinkRatio * 32.0 + 16.0;

                    return ClipRect(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Background image — sits taller than the frame so parallax
                          // reveals the correct region as the bar collapses
                          Positioned(
                            top: -parallaxOffset,
                            left: 0,
                            right: 0,
                            height: expandedHeight,
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    colorScheme.primaryContainer,
                                    colorScheme.surfaceContainerHighest,
                                  ],
                                ),
                              ),
                              child: game.heroImage != null
                                  ? _buildImage(game.heroImage!)
                                  : game.headerImage != null
                                  ? _buildImage(game.headerImage!)
                                  : game.imagePath != null
                                  ? _buildImage(game.imagePath!)
                                  : Center(
                                      child: Icon(
                                        Icons.sports_esports_rounded,
                                        size: 120,
                                        color: colorScheme.onPrimaryContainer
                                            .withValues(alpha: 0.2),
                                      ),
                                    ),
                            ),
                          ),
                          // Solid surface overlay — fades in as bar collapses so the
                          // collapsed toolbar is fully opaque (no image bleed-through)
                          if (shrinkRatio < 1.0)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Container(
                                  color: colorScheme.primaryContainer
                                      .withValues(
                                        alpha: (1.0 - shrinkRatio).clamp(
                                          0.0,
                                          1.0,
                                        ),
                                      ),
                                ),
                              ),
                            ),
                          // Shadow gradient — always anchored to the bottom of the
                          // visible bar, regardless of how far scrolled.
                          // Extend 2px past the edge to eliminate pixel-rounding seam.
                          if (shrinkRatio > 0 && !_isBarFullyCollapsed)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: -2,
                              height: 85,
                              child: IgnorePointer(
                                child: Opacity(
                                  opacity: _getActionBarOpacity(),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        stops: const [0.0, 0.85, 1.0],
                                        colors: [
                                          Colors.transparent,
                                          colorScheme.surface,
                                          colorScheme.surface,
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          // Game logo / title — parallaxes with the bar and fades
                          // out before the bar fully collapses
                          if (logoOpacity > 0)
                            Positioned(
                              left: 24,
                              right: 24,
                              bottom: logoBottom,
                              child: RepaintBoundary(
                                child: Opacity(
                                  opacity: logoOpacity,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      game.logo != null
                                          ? _buildLogoImage(game.logo!)
                                          : Text(
                                              game.name,
                                              style: textTheme.headlineLarge
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        colorScheme.onSurface,
                                                  ),
                                            ),
                                      const SizedBox(height: 32),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          // Steam badge — top-right corner of hero image
                          if (game.type?.toLowerCase() == 'steam')
                            Positioned(
                              top: 16,
                              right: 16,
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.3,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: const FaIcon(
                                  FontAwesomeIcons.steam,
                                  color: Colors.white,
                                  size: 32,
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Action bar with glass effect overlapping hero image
              SliverToBoxAdapter(
                child: AnimatedOpacity(
                  opacity: _getActionBarOpacity(),
                  duration: const Duration(milliseconds: 150),
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        color: colorScheme.surface,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 16,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 250),
                                switchInCurve: Curves.easeIn,
                                switchOutCurve: Curves.easeOut,
                                transitionBuilder: (child, animation) {
                                  return FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  );
                                },
                                layoutBuilder:
                                    (currentChild, previousChildren) {
                                      return SizedBox(
                                        width: double.infinity,
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            ...previousChildren,
                                            ?currentChild,
                                          ],
                                        ),
                                      );
                                    },
                                child: Row(
                                  children: [
                                    if (_shouldShowPlaySplitButton)
                                      Expanded(
                                        child: SizedBox(
                                          height: 48,
                                          child: FilledButton.icon(
                                            key: ValueKey(
                                              _isGameRunning
                                                  ? 'stop'
                                                  : _shouldShowPlayButton()
                                                  ? 'play'
                                                  : _isGameQueued
                                                  ? 'queued'
                                                  : 'install',
                                            ),
                                            onPressed: _isGameRunning
                                                ? (_isStopping ? null : _handleStopGame)
                                                : _shouldShowPlayButton()
                                                ? (_isLaunching
                                                      ? null
                                                      : _handlePlay)
                                                : _isGameQueued
                                                ? () => context.go('/downloads')
                                                : _handleInstall,
                                            icon:
                                                _isStopping || _isLaunching &&
                                                     _shouldShowPlayButton()
                                                ? const SizedBox(
                                                    width: 24,
                                                    height: 24,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2.5,
                                                          color: Colors.white,
                                                        ),
                                                  )
                                                : Icon(
                                                    _isGameRunning
                                                        ? Icons.stop_rounded
                                                        : _shouldShowPlayButton()
                                                        ? Icons
                                                              .play_arrow_rounded
                                                        : _isGameQueued
                                                        ? Icons.queue_rounded
                                                        : Icons
                                                              .download_rounded,
                                                  ),
                                            label: Text(
                                              _isGameRunning
                                                  ? (_isStopping ? 'Stopping…' : 'Stop')
                                                  : _shouldShowPlayButton()
                                                  ? (_isLaunching
                                                        ? 'Launching...'
                                                        : 'Play')
                                                  : _isGameQueued
                                                  ? 'In Queue'
                                                  : 'Install',
                                            ),
                                            style: FilledButton.styleFrom(
                                              minimumSize: const Size(
                                                double.infinity,
                                                48,
                                              ),
                                              maximumSize: const Size(
                                                double.infinity,
                                                48,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    vertical: 12,
                                                  ),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              shape:
                                                  const RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.horizontal(
                                                          left: Radius.circular(
                                                            12,
                                                          ),
                                                        ),
                                                  ),
                                              textStyle: textTheme.titleMedium
                                                 ?.copyWith(
                                                   fontWeight: FontWeight.bold,
                                                 ),
                                              backgroundColor: _isGameRunning
                                                  ? colorScheme.error
                                                  : _shouldShowPlayButton()
                                                  ? null
                                                  : _isGameQueued
                                                  ? colorScheme.secondary
                                                  : colorScheme.primary,
                                              foregroundColor: _isGameRunning
                                                  ? colorScheme.onError
                                                  : _shouldShowPlayButton()
                                                  ? null
                                                  : _isGameQueued
                                                  ? colorScheme.onSecondary
                                                  : colorScheme.onPrimary,
                                            ),
                                          ),
                                        ),
                                      )
                                    else
                                      Expanded(
                                        child: FilledButton.icon(
                                          key: ValueKey(
                                            _isGameRunning
                                                ? 'stop'
                                                : _shouldShowPlayButton()
                                                ? 'play'
                                                : _isGameQueued
                                                ? 'queued'
                                                : 'install',
                                          ),
                                          onPressed: _isGameRunning
                                              ? (_isStopping ? null : _handleStopGame)
                                              : _shouldShowPlayButton()
                                              ? (_isLaunching
                                                    ? null
                                                    : _handlePlay)
                                              : _isGameQueued
                                              ? () => context.go('/downloads')
                                              : _handleInstall,
                                          icon: _isStopping
                                              ? const SizedBox(
                                                  width: 24,
                                                  height: 24,
                                                  child: CircularProgressIndicator(strokeWidth: 2.5),
                                                )
                                              : Icon(
                                            _isGameRunning
                                                ? Icons.stop_rounded
                                                : _shouldShowPlayButton()
                                                ? Icons.play_arrow_rounded
                                                : _isGameQueued
                                                ? Icons.queue_rounded
                                                : Icons.download_rounded,
                                          ),
                                          label: Text(
                                            _isGameRunning
                                                ? (_isStopping ? 'Stopping…' : 'Stop')
                                                : _shouldShowPlayButton()
                                                ? (_isLaunching
                                                      ? 'Launching...'
                                                      : 'Play')
                                                : _isGameQueued
                                                ? 'In Queue'
                                                : 'Install',
                                          ),
                                          style: FilledButton.styleFrom(
                                            minimumSize: const Size(
                                              double.infinity,
                                              48,
                                            ),
                                            maximumSize: const Size(
                                              double.infinity,
                                              48,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 12,
                                            ),
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                            shape: const RoundedRectangleBorder(
                                              borderRadius: BorderRadius.all(
                                                Radius.circular(12),
                                              ),
                                            ),
                                            textStyle: textTheme.titleMedium
                                                 ?.copyWith(
                                                   fontWeight: FontWeight.bold,
                                                 ),
                                            backgroundColor: _isGameRunning
                                                ? colorScheme.error
                                                : _shouldShowPlayButton()
                                                ? null
                                                : _isGameQueued
                                                ? colorScheme.secondary
                                                : colorScheme.primary,
                                            foregroundColor: _isGameRunning
                                                ? colorScheme.onError
                                                : _shouldShowPlayButton()
                                                ? null
                                                : _isGameQueued
                                                ? colorScheme.onSecondary
                                                : colorScheme.onPrimary,
                                          ),
                                        ),
                                      ),
                                    if (_shouldShowPlaySplitButton)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 0),
                                        child: PopupMenuButton<String>(
                                          tooltip: 'Launch options',
                                          enabled: !_isLaunching,
                                          position: PopupMenuPosition.under,
                                          offset: const Offset(0, 6),
                                          padding: EdgeInsets.zero,
                                          onSelected: (value) {
                                            if (value == 'play') {
                                              _handlePlay();
                                            } else if (value == 'quickStart') {
                                              _handleQuickStart();
                                            }
                                          },
                                          itemBuilder: (context) => [
                                            const PopupMenuItem(
                                              value: 'play',
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.play_arrow_rounded,
                                                  ),
                                                  SizedBox(width: 8),
                                                  Text('Play'),
                                                ],
                                              ),
                                            ),
                                            const PopupMenuItem(
                                              value: 'quickStart',
                                              child: Row(
                                                children: [
                                                  Icon(Icons.flash_on_rounded),
                                                  SizedBox(width: 8),
                                                  Text('Offline mode'),
                                                ],
                                              ),
                                            ),
                                          ],
                                          child: SizedBox(
                                            width: 50,
                                            height: 48,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: colorScheme.primary,
                                                borderRadius:
                                                    const BorderRadius.horizontal(
                                                      right: Radius.circular(
                                                        12,
                                                      ),
                                                    ),
                                                border: Border(
                                                  left: BorderSide(
                                                    color: colorScheme.onPrimary
                                                        .withValues(
                                                          alpha: 0.16,
                                                        ),
                                                    width: 1,
                                                  ),
                                                ),
                                              ),
                                              child: const Center(
                                                child: Icon(
                                                  Icons.arrow_drop_down_rounded,
                                                  size: 24,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),

                            // IconButton.filled(
                            //   onPressed: () {},
                            //   icon: const Icon(Icons.favorite_border_rounded),
                            //   style: IconButton.styleFrom(
                            //     backgroundColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
                            //     foregroundColor: colorScheme.onSurface,
                            //   ),
                            // ),
                            if (widget.game.type?.toLowerCase() == 'custom')
                              Builder(
                                builder: (context) => IconButton.filled(
                                  onPressed: () => _showMoreMenu(context),
                                  icon: const Icon(Icons.more_horiz_rounded),
                                  style: IconButton.styleFrom(
                                    backgroundColor: colorScheme
                                        .surfaceContainerHighest
                                        .withValues(alpha: 0.7),
                                    foregroundColor: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Description section
              SliverToBoxAdapter(
                child: Transform.translate(
                  offset: const Offset(0, -20),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'About',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Html(
                          data:
                              game.description ??
                              '<p>No description available.</p>',
                          style: {
                            'body': Style(
                              margin: Margins.zero,
                              padding: HtmlPaddings.zero,
                              fontSize: FontSize(
                                textTheme.bodyLarge?.fontSize ?? 16,
                              ),
                              color: colorScheme.onSurfaceVariant,
                              lineHeight: const LineHeight(1.6),
                            ),
                            'p': Style(margin: Margins.only(bottom: 12)),
                            'a': Style(
                              color: colorScheme.primary,
                              textDecoration: TextDecoration.underline,
                            ),
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Additional info cards
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Details',
                        style: textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Players online card
                      if (game.playersOnline.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.people_rounded,
                                    color: colorScheme.primary,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 16),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Players Online',
                                        style: textTheme.labelMedium?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${game.playersOnline.length} ${game.playersOnline.length == 1 ? 'player' : 'players'}',
                                        style: textTheme.bodyLarge?.copyWith(
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Divider(
                                color: colorScheme.outlineVariant.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: game.playersOnline.map((player) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.primaryContainer
                                          .withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: colorScheme.primary.withValues(
                                          alpha: 0.3,
                                        ),
                                        width: 1,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const SizedBox(width: 8),
                                        Text(
                                          player,
                                          style: textTheme.bodySmall?.copyWith(
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (game.type?.toLowerCase() == 'custom') ...[
                        _DetailRow(
                          icon: Icons.folder_open_rounded,
                          label: 'Installation Status',
                          value: _isInstalled ? 'Installed' : 'Not Installed',
                          valueColor: _isInstalled
                              ? Colors.green
                              : colorScheme.error,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_currentInstallPath != null ||
                          game.installPath != null) ...[
                        _DetailRow(
                          icon: Icons.folder_rounded,
                          label: 'Install Path',
                          value: _currentInstallPath ?? game.installPath!,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                        ),
                        const SizedBox(height: 12),
                      ],
                      _DetailRow(
                        icon: Icons.schedule_rounded,
                        label: 'Last Played',
                        value: _formatLastPlayed(game.lastPlayed),
                        colorScheme: colorScheme,
                        textTheme: textTheme,
                      ),
                      const SizedBox(height: 12),
                      _DetailRow(
                        icon: Icons.tag_rounded,
                        label: 'Game ID',
                        value: game.id,
                        colorScheme: colorScheme,
                        textTheme: textTheme,
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom padding
              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          ),
        ),
      ],
    );
  }

  String _formatLastPlayed(DateTime? lastPlayed) {
    if (lastPlayed == null) return 'Never played';
    final diff = DateTime.now().difference(lastPlayed);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) {
      final minutes = diff.inMinutes;
      return '$minutes ${minutes == 1 ? "minute" : "minutes"} ago';
    }
    if (diff.inHours < 24) {
      final hours = diff.inHours;
      return '$hours ${hours == 1 ? "hour" : "hours"} ago';
    }
    if (diff.inDays < 7) {
      final days = diff.inDays;
      return '$days ${days == 1 ? "day" : "days"} ago';
    }
    final weeks = (diff.inDays / 7).floor();
    return '$weeks ${weeks == 1 ? "week" : "weeks"} ago';
  }

  Future<void> _showMoreMenu(BuildContext context) async {
    final colorScheme = Theme.of(context).colorScheme;
    final RenderBox button = context.findRenderObject() as RenderBox;
    final RenderBox overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    final result = await showMenu<String>(
      context: context,
      position: position,
      items: [
        if (_isInstalled) ...[
          PopupMenuItem<String>(
            value: 'open_folder',
            child: Row(
              children: [
                Icon(Icons.folder_open_rounded, color: colorScheme.onSurface),
                const SizedBox(width: 12),
                const Text('Open Install Location'),
              ],
            ),
          ),
          PopupMenuItem<String>(
            value: 'uninstall',
            child: Row(
              children: [
                Icon(Icons.delete_outline_rounded, color: colorScheme.error),
                const SizedBox(width: 12),
                Text('Uninstall', style: TextStyle(color: colorScheme.error)),
              ],
            ),
          ),
        ] else ...[
          PopupMenuItem<String>(
            enabled: false,
            child: Text(
              'Game not installed',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ],
    );

    if (result == 'open_folder') {
      await _openInstallLocation();
    } else if (result == 'uninstall') {
      await _handleUninstall();
    }
  }

  Future<void> _openInstallLocation() async {
    try {
      final installPath = _currentInstallPath ?? widget.game.installPath;

      if (installPath == null) {
        if (mounted) {
          context.showBanner('Install location not found');
        }
        return;
      }

      // Open folder in Windows Explorer
      await Process.run('explorer', [installPath]);
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Opening install folder',
          'game': widget.game.name,
        }),
      );
      if (mounted) {
        context.showBanner(
          'Failed to open folder: $e',
          type: AppNotificationType.error,
        );
      }
    }
  }

  Future<void> _handleUninstall() async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Uninstall Game'),
        content: Text(
          'Are you sure you want to uninstall ${widget.game.name}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Uninstall'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      // Get install path
      final installPath = _currentInstallPath ?? widget.game.installPath;

      if (installPath != null) {
        final hasUninstallScript =
            widget.game.uninstallScript != null &&
            widget.game.uninstallScript!.isNotEmpty;
        if (hasUninstallScript) {
          final uninstallResult = await _opsProvider.uninstallGame(
            widget.game,
            installPath,
          );
          if (!uninstallResult.success) {
            throw Exception(uninstallResult.message);
          }
        }

        String? directoryToDelete;

        // Check if it's a file or directory
        final fileEntity = FileSystemEntity.typeSync(installPath);

        if (fileEntity == FileSystemEntityType.directory) {
          directoryToDelete = installPath;
        } else if (fileEntity == FileSystemEntityType.file) {
          directoryToDelete = File(installPath).parent.path;
        }

        // Try to delete the directory
        bool deleted = false;
        if (directoryToDelete != null) {
          try {
            await Directory(directoryToDelete).delete(recursive: true);
            deleted = true;
          } catch (e) {
            // Deletion failed, will open Finder instead
            print('Delete failed: $e');
          }
        }

        // Remove from app tracking regardless
        await _storageService.removeGameInstallPath(widget.game.id);
        setState(() {
          _currentInstallPath = null;
        });

        if (mounted) {
          if (deleted) {
            context.showBanner(
              '${widget.game.name} uninstalled successfully',
              type: AppNotificationType.success,
            );
          } else {
            // Failed - open Finder and show instructions
            if (directoryToDelete != null) {
              try {
                // Try -R flag first to reveal and select
                var result = await Process.run('open', [
                  '-R',
                  directoryToDelete,
                ]);
                if (result.exitCode != 0) {
                  // If that fails, try standard open
                  result = await Process.run('open', [directoryToDelete]);
                  if (result.exitCode != 0) {
                    // Last resort: open parent directory
                    await Process.run('open', [
                      Directory(directoryToDelete).parent.path,
                    ]);
                  }
                }
              } catch (e) {
                print('Failed to open Finder: $e');
              }
            }
            context.showBanner(
              'Please delete the folder manually in Finder. The game is marked as uninstalled in the app.',
              autoDismiss: const Duration(seconds: 8),
            );
          }

          // Re-check installation status
          await _checkInstallation();
        }
      }
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Uninstalling game',
          'game': widget.game.name,
        }),
      );
      if (mounted) {
        context.showBanner(
          'Failed to uninstall: $e',
          type: AppNotificationType.error,
        );
      }
    }
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final Color? valueColor;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.colorScheme,
    required this.textTheme,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: colorScheme.primary, size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: valueColor,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
