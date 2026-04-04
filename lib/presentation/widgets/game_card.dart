import 'dart:io';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../domain/entities/game.dart';
import 'cached_network_image.dart';

class GameCard extends StatefulWidget {
  final Game game;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final VoidCallback? onStop;
  final bool isRunning;
  final bool isLaunching;

  const GameCard({
    super.key,
    required this.game,
    required this.onTap,
    this.onPlay,
    this.onStop,
    this.isRunning = false,
    this.isLaunching = false,
  });

  @override
  State<GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<GameCard> {
  bool _isHovered = false;

  bool _isGameInstalled() {
    // Steam games are always considered "installed" since Steam handles installation
    if (widget.game.type?.toLowerCase() == 'steam') {
      return true;
    }

    // For other game types, check if the install directory exists
    if (widget.game.installPath == null || widget.game.installPath!.isEmpty) {
      return false;
    }
    final directory = Directory(widget.game.installPath!);
    return directory.existsSync();
  }

  String _formatLastPlayed(DateTime? lastPlayed) {
    if (lastPlayed == null) return 'Never played';
    final diff = DateTime.now().difference(lastPlayed);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${(diff.inDays / 7).floor()}w ago';
  }

  Widget _buildImage(String imagePath) {
    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      // Use cached image if available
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
        placeholder: const Center(child: CircularProgressIndicator()),
        errorWidget: Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Center(
            child: Icon(
              Icons.broken_image,
              size: 56,
              color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
      );
    } else {
      return Image.asset(imagePath, fit: BoxFit.cover);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: _isHovered ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          builder: (context, t, child) {
            // Moderate 3-D card lift.
            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0012) // perspective depth
              ..scale(1.0 + t * 0.07, 1.0 + t * 0.07, 1.0) // zoom
              ..rotateX(-t * 0.16) // tilt → bottom-forward illusion
              ..translate(0.0, -t * 3.0); // subtle lift

            return Transform(
              transform: matrix,
              alignment: Alignment.center,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14 + t * 0.22),
                      blurRadius: 8 + t * 20,
                      offset: Offset(0, 4 + t * 12),
                      spreadRadius: t * 2,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06 + t * 0.10),
                      blurRadius: 3 + t * 6,
                      offset: Offset(0, 2 + t * 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Background image/gradient
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              colorScheme.primaryContainer.withValues(alpha: 0.8),
                              colorScheme.surfaceContainerHighest,
                            ],
                          ),
                        ),
                        child: widget.game.imageCard != null
                            ? _buildImage(widget.game.imageCard!)
                            : Center(
                                child: Icon(
                                  Icons.sports_esports_rounded,
                                  size: 56,
                                  color: colorScheme.onPrimaryContainer.withValues(alpha: 0.3),
                                ),
                              ),
                      ),
                      // Gradient overlay for text readability
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 80,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, colorScheme.surface.withValues(alpha: 0.95)],
                            ),
                          ),
                        ),
                      ),
                      // Steam logo badge at top right
                      if (widget.game.type?.toLowerCase() == 'steam')
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.3),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const FaIcon(FontAwesomeIcons.steam, color: Colors.white, size: 22),
                          ),
                        ),
                      // Players online indicator badge at top right
                      if (widget.game.playersOnline.isNotEmpty)
                        Positioned(
                          top: widget.game.type?.toLowerCase() == 'steam' ? 52 : 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer.withValues(alpha: 0.95),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colorScheme.primary.withValues(alpha: 0.3), width: 1),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 4,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 4),
                                Icon(Icons.people_rounded, size: 14, color: colorScheme.onPrimaryContainer),
                                const SizedBox(width: 4),
                                Text(
                                  '${widget.game.playersOnline.length}',
                                  style: textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      // Game info at bottom
                      if (widget.game.imageCard == null)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.game.name,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatLastPlayed(widget.game.lastPlayed),
                                style: textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      // Play/Stop button on hover
                      if (_isHovered && _isGameInstalled())
                        Positioned.fill(
                          child: Container(
                            color: colorScheme.surface.withValues(alpha: 0.1),
                            child: Center(
                              child: GestureDetector(
                                onTap: () {
                                  // Prevent action if launching
                                  if (widget.isLaunching) return;

                                  // Stop event propagation and handle play/stop action
                                  if (widget.isRunning && widget.onStop != null) {
                                    widget.onStop!();
                                  } else if (!widget.isRunning && widget.onPlay != null) {
                                    widget.onPlay!();
                                  }
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeInOut,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: widget.isRunning ? colorScheme.error : colorScheme.primary,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: (widget.isRunning ? colorScheme.error : colorScheme.primary).withValues(
                                          alpha: 0.4,
                                        ),
                                        blurRadius: 16,
                                      ),
                                    ],
                                  ),
                                  child: widget.isLaunching
                                      ? SizedBox(
                                          width: 28,
                                          height: 28,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 3,
                                            color: colorScheme.onPrimary,
                                          ),
                                        )
                                      : AnimatedSwitcher(
                                          duration: const Duration(milliseconds: 200),
                                          switchInCurve: Curves.easeIn,
                                          switchOutCurve: Curves.easeOut,
                                          transitionBuilder: (child, animation) {
                                            return FadeTransition(opacity: animation, child: child);
                                          },
                                          child: Icon(
                                            widget.isRunning ? Icons.stop_rounded : Icons.play_arrow_rounded,
                                            key: ValueKey(widget.isRunning),
                                            color: widget.isRunning ? colorScheme.onError : colorScheme.onPrimary,
                                            size: 28,
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Bottom-edge dark strip – fakes card thickness on hover
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 6,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.0),
                                  Colors.black.withValues(alpha: t * 0.35),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Top-left radial light – clearly visible glass/shine on hover
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: const Alignment(-0.75, -0.85),
                                radius: 1.1,
                                colors: [
                                  Colors.white.withValues(alpha: 0.08 + t * 0.36),
                                  Colors.white.withValues(alpha: 0.02 + t * 0.12),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.30, 0.65],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Diagonal glassy sheen stripe that sweeps across on hover
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: const Alignment(-1.0, -1.0),
                                end: const Alignment(0.2, 0.4),
                                colors: [
                                  Colors.white.withValues(alpha: t * 0.22),
                                  Colors.white.withValues(alpha: t * 0.06),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.25, 0.55],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ], // Stack children
                  ), // Stack
                ), // ClipRRect
              ), // Container
            ); // Transform
          }, // builder
        ), // TweenAnimationBuilder
      ),
    );
  }
}
