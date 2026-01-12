import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import '../../domain/entities/game.dart';
import '../../data/services/game_storage_service.dart';
import '../providers/install_directories_provider.dart';
import '../providers/game_operations_provider.dart';
import '../widgets/install_location_picker_dialog.dart';
import '../widgets/install_progress_dialog.dart';

class GameDetailPage extends StatefulWidget {
  final Game game;
  final VoidCallback? onPlay;
  final VoidCallback? onInstall;

  const GameDetailPage({super.key, required this.game, this.onPlay, this.onInstall});

  @override
  State<GameDetailPage> createState() => _GameDetailPageState();
}

class _GameDetailPageState extends State<GameDetailPage> {
  late InstallDirectoriesProvider _provider;
  late GameOperationsProvider _opsProvider;
  late GameStorageService _storageService;
  bool _isInstalled = false;
  final ScrollController _scrollController = ScrollController();
  double _scrollOffset = 0.0;
  double _maxScrollExtent = 0.0;
  double _remainingScroll = 0.0;
  Future<ImageInfo>? _logoImageInfoFuture;
  bool _showActionBarInAppBar = false;

  @override
  void initState() {
    super.initState();
    _provider = InstallDirectoriesProvider();
    _opsProvider = GameOperationsProvider.create();
    _storageService = GameStorageService();
    _initializeProvider();
    _scrollController.addListener(_onScroll);
    _initializeLogoImage();
  }

  Future<void> _initializeProvider() async {
    try {
      await _provider.initialize();
      if (mounted) {
        await _checkInstallation();
      }
    } catch (e) {
      debugPrint('Error initializing provider: $e');
      // Provider initialization failed, but page can still function
    }
  }

  void _initializeLogoImage() {
    if (widget.game.logo != null) {
      final logoPath = widget.game.logo!;
      final isNetwork = logoPath.startsWith('http://') || logoPath.startsWith('https://');
      final imageProvider = isNetwork ? NetworkImage(logoPath) as ImageProvider : AssetImage(logoPath);
      _logoImageInfoFuture = _getImageInfo(imageProvider);
    }
  }

  double _calculateLogoHeight(BuildContext context, ImageInfo? imageInfo) {
    if (imageInfo == null) return 80.0; // Default height estimate

    final width = imageInfo.image.width.toDouble();
    final height = imageInfo.image.height.toDouble();
    final aspectRatio = width / height;
    final maxWidth = MediaQuery.of(context).size.width * 0.5;

    return (maxWidth / aspectRatio).clamp(60.0, 300.0);
  }

  @override
  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _provider.dispose();
    _opsProvider.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      setState(() {
        _scrollOffset = _scrollController.offset;
        _maxScrollExtent = _scrollController.position.maxScrollExtent;
        _remainingScroll = _maxScrollExtent - _scrollOffset;

        // Show action bar in app bar when scrolled past the hero image
        final screenHeight = MediaQuery.of(context).size.height;
        final expandedHeight = screenHeight * 0.5;
        final threshold = expandedHeight - 56;
        _showActionBarInAppBar = _scrollOffset > threshold;
      });
    }
  }

  // Calculate opacity for the main action bar (fades out as we approach threshold)
  double _getActionBarOpacity() {
    if (!_scrollController.hasClients) return 1.0;
    final screenHeight = MediaQuery.of(context).size.height;
    final expandedHeight = screenHeight * 0.5;
    final threshold = expandedHeight - 56;
    final fadeStartOffset = threshold - 80; // Start fading 80px before threshold

    if (_scrollOffset < fadeStartOffset) {
      return 1.0;
    } else if (_scrollOffset >= threshold) {
      return 0.0;
    } else {
      // Linear fade between fadeStartOffset and threshold
      return 1.0 - ((_scrollOffset - fadeStartOffset) / 80);
    }
  }

  Future<void> _checkInstallation() async {
    // Check if game has an install path saved in storage
    final savedPath = await _storageService.getGameInstallPath(widget.game.id);
    final pathToCheck = savedPath ?? widget.game.installPath;

    if (mounted) {
      setState(() {
        _isInstalled = _provider.isGameInstalled(pathToCheck);
      });
    }
  }

  Future<void> _handleInstall() async {
    if (widget.onInstall != null) {
      widget.onInstall!();
      return;
    }

    // Step 1: Ask user to select install location
    final selectedPath = await InstallLocationPickerDialog.show(context, _provider, widget.game.name);

    if (selectedPath == null || !mounted) {
      return; // User cancelled
    }

    // Step 2: Show progress dialog and start installation
    final progressController = StreamController<InstallProgress>.broadcast();

    // Start the installation in the background
    final installFuture = _opsProvider.installGameWithProgress(widget.game, selectedPath, progressController);

    // Show progress dialog
    final success = await InstallProgressDialog.show(context, widget.game.name, progressController.stream);

    // Wait for installation to complete
    final result = await installFuture;

    if (mounted) {
      if (result.success) {
        // Save install path to persistent storage
        if (result.installPath != null) {
          await _storageService.saveGameInstallPath(widget.game.id, result.installPath!);
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${widget.game.name} installed successfully!'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
          ),
        );

        // Re-check installation status
        await _checkInstallation();
      } else if (success == false) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to install ${widget.game.name}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _handlePlay() {
    if (widget.onPlay != null) {
      widget.onPlay!();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Launching ${widget.game.name}...'), behavior: SnackBarBehavior.floating));
    }
  }

  Widget _buildImage(String imagePath) {
    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      return Image.network(
        imagePath,
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded) return child;
          return AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            child: child,
          );
        },
        errorBuilder: (context, error, stackTrace) {
          return Container(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Center(
              child: Icon(
                Icons.broken_image,
                size: 120,
                color: Theme.of(context).colorScheme.onSurfaceVariant.withOpacity(0.3),
              ),
            ),
          );
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return Center(
            child: CircularProgressIndicator(
              value: loadingProgress.expectedTotalBytes != null
                  ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                  : null,
            ),
          );
        },
      );
    } else {
      return Image.asset(imagePath, fit: BoxFit.cover);
    }
  }

  Widget _buildLogoImage(String logoPath) {
    final isNetwork = logoPath.startsWith('http://') || logoPath.startsWith('https://');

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
          imageWidget = Image.network(
            logoPath,
            fit: BoxFit.contain,
            gaplessPlayback: true, // Smooth transition when image loads
            errorBuilder: (context, error, stackTrace) {
              return Text(
                widget.game.name,
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              );
            },
          );
        } else {
          imageWidget = Image.asset(logoPath, fit: BoxFit.contain, gaplessPlayback: true);
        }

        // If wider than tall, constrain by width
        if (aspectRatio > 1.2) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.5),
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
              child: Padding(padding: const EdgeInsets.only(top: 70), child: imageWidget),
            ),
          );
        }
        // If roughly square, constrain by width
        else {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.5),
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
    stream.addListener(
      ImageStreamListener((ImageInfo info, bool _) {
        if (!completer.isCompleted) {
          completer.complete(info);
        }
      }),
    );
    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final screenHeight = MediaQuery.of(context).size.height;
    final expandedHeight = screenHeight * 0.5;
    final kToolbarHeight = 56.0;

    return FutureBuilder<ImageInfo?>(
      future: _logoImageInfoFuture,
      builder: (context, snapshot) {
        final imageInfo = snapshot.data;
        final logoHeight = _calculateLogoHeight(context, imageInfo);

        // Calculate logo position: flexible space minus scroll amount
        final flexibleSpaceHeight = expandedHeight - kToolbarHeight;
        final scrollOffset = _scrollController.hasClients ? _scrollController.offset : 0.0;
        final logoTopPosition = (expandedHeight - scrollOffset + (scrollOffset / 4)).clamp(
          24.0,
          flexibleSpaceHeight - 25,
        );

        return _buildScaffold(
          context,
          colorScheme,
          textTheme,
          screenHeight,
          expandedHeight,
          kToolbarHeight,
          logoTopPosition,
          logoHeight,
        );
      },
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
    double screenHeight,
    double expandedHeight,
    double kToolbarHeight,
    double logoTopPosition,
    double logoHeight,
  ) {
    return Scaffold(
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          // Parallax Hero Image
          SliverAppBar(
            expandedHeight: screenHeight * 0.5,
            pinned: true,
            stretch: true,
            backgroundColor: colorScheme.surface,
            leading: _showActionBarInAppBar
                ? IconButton(
                    icon: Icon(Icons.arrow_back, color: colorScheme.onSurface),
                    onPressed: () => Navigator.pop(context),
                  )
                : Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: CircleAvatar(
                      backgroundColor: colorScheme.surface.withOpacity(0.8),
                      child: IconButton(
                        icon: Icon(Icons.arrow_back, color: colorScheme.onSurface),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ),
                  ),
            title: _showActionBarInAppBar
                ? Text(
                    widget.game.name,
                    style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : null,
            actions: _showActionBarInAppBar
                ? [
                    _isInstalled
                        ? FilledButton.icon(
                            onPressed: _handlePlay,
                            icon: const Icon(Icons.play_arrow_rounded, size: 20),
                            label: const Text('Play'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 60, vertical: 12),
                              textStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          )
                        : FilledButton.icon(
                            onPressed: _handleInstall,
                            icon: const Icon(Icons.download_rounded, size: 20),
                            label: const Text('Install'),
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 60, vertical: 12),
                              textStyle: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                              backgroundColor: colorScheme.secondary,
                              foregroundColor: colorScheme.onSecondary,
                            ),
                          ),
                    IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.favorite_border_rounded),
                      tooltip: 'Add to favorites',
                    ),
                    IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert_rounded), tooltip: 'More options'),
                  ]
                : null,
            flexibleSpace: FlexibleSpaceBar(
              stretchModes: const [StretchMode.zoomBackground, StretchMode.blurBackground],
              background: Stack(
                fit: StackFit.expand,
                children: [
                  // Background image
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [colorScheme.primaryContainer, colorScheme.surfaceContainerHighest],
                      ),
                    ),
                    child: widget.game.heroImage != null
                        ? _buildImage(widget.game.heroImage!)
                        : widget.game.headerImage != null
                        ? _buildImage(widget.game.headerImage!)
                        : widget.game.imagePath != null
                        ? _buildImage(widget.game.imagePath!)
                        : Center(
                            child: Icon(
                              Icons.sports_esports_rounded,
                              size: 120,
                              color: colorScheme.onPrimaryContainer.withOpacity(0.2),
                            ),
                          ),
                  ),
                  // Gradient fade at bottom
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 50,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, colorScheme.surface],
                        ),
                      ),
                    ),
                  ),
                  // Game logo/title at bottom left
                  Positioned(
                    top: logoTopPosition - logoHeight,
                    left: 24,
                    right: 24,
                    child: RepaintBoundary(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          widget.game.logo != null
                              ? _buildLogoImage(widget.game.logo!)
                              : Text(
                                  widget.game.name,
                                  style: textTheme.headlineLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.onSurface,
                                  ),
                                ),

                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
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
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: _isInstalled
                              ? FilledButton.icon(
                                  onPressed: _handlePlay,
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Play'),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                    textStyle: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                )
                              : FilledButton.icon(
                                  onPressed: _handleInstall,
                                  icon: const Icon(Icons.download_rounded),
                                  label: const Text('Install'),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                    textStyle: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                    backgroundColor: colorScheme.secondary,
                                    foregroundColor: colorScheme.onSecondary,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        IconButton.filled(
                          onPressed: () {},
                          icon: const Icon(Icons.favorite_border_rounded),
                          style: IconButton.styleFrom(
                            backgroundColor: colorScheme.surfaceContainerHighest.withOpacity(0.7),
                            foregroundColor: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: () {},
                          icon: const Icon(Icons.more_horiz_rounded),
                          style: IconButton.styleFrom(
                            backgroundColor: colorScheme.surfaceContainerHighest.withOpacity(0.7),
                            foregroundColor: colorScheme.onSurface,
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
                    Text('About', style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    Html(
                      data: widget.game.description ?? '<p>No description available.</p>',
                      style: {
                        'body': Style(
                          margin: Margins.zero,
                          padding: HtmlPaddings.zero,
                          fontSize: FontSize(textTheme.bodyLarge?.fontSize ?? 16),
                          color: colorScheme.onSurfaceVariant,
                          lineHeight: const LineHeight(1.6),
                        ),
                        'p': Style(margin: Margins.only(bottom: 12)),
                        'a': Style(color: colorScheme.primary, textDecoration: TextDecoration.underline),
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
                  Text('Details', style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  // Players online card
                  if (widget.game.playersOnline.isNotEmpty) ...[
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
                              Icon(Icons.people_rounded, color: colorScheme.primary, size: 24),
                              const SizedBox(width: 16),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Players Online',
                                    style: textTheme.labelMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${widget.game.playersOnline.length} ${widget.game.playersOnline.length == 1 ? 'player' : 'players'}',
                                    style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(color: colorScheme.outlineVariant.withOpacity(0.5)),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: widget.game.playersOnline.map((player) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: colorScheme.primaryContainer.withOpacity(0.5),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: colorScheme.primary.withOpacity(0.3), width: 1),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(color: Colors.green, shape: BoxShape.circle),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(player, style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500)),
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
                  _DetailRow(
                    icon: Icons.folder_open_rounded,
                    label: 'Installation Status',
                    value: _isInstalled ? 'Installed' : 'Not Installed',
                    valueColor: _isInstalled ? Colors.green : colorScheme.error,
                    colorScheme: colorScheme,
                    textTheme: textTheme,
                  ),
                  const SizedBox(height: 12),
                  if (widget.game.installPath != null) ...[
                    _DetailRow(
                      icon: Icons.folder_rounded,
                      label: 'Install Path',
                      value: widget.game.installPath!,
                      colorScheme: colorScheme,
                      textTheme: textTheme,
                    ),
                    const SizedBox(height: 12),
                  ],
                  _DetailRow(
                    icon: Icons.schedule_rounded,
                    label: 'Last Played',
                    value: _formatLastPlayed(widget.game.lastPlayed),
                    colorScheme: colorScheme,
                    textTheme: textTheme,
                  ),
                  const SizedBox(height: 12),
                  _DetailRow(
                    icon: Icons.tag_rounded,
                    label: 'Game ID',
                    value: widget.game.id,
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
    );
  }

  String _formatLastPlayed(DateTime? lastPlayed) {
    if (lastPlayed == null) return 'Never played';
    final diff = DateTime.now().difference(lastPlayed);
    if (diff.inMinutes < 60) return '${diff.inMinutes} minutes ago';
    if (diff.inHours < 24) return '${diff.inHours} hours ago';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return '${(diff.inDays / 7).floor()} weeks ago';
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
      decoration: BoxDecoration(color: colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(icon, color: colorScheme.primary, size: 24),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: textTheme.labelMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: valueColor),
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
