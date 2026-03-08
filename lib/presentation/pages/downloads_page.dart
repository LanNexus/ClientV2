import 'dart:io';
import 'package:flutter/material.dart';
import '../../domain/entities/download_queue_item.dart';
import '../providers/download_queue_provider.dart';
import '../widgets/download_speed_graph.dart';
import '../widgets/cached_network_image.dart';

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  final _queue = DownloadQueueProvider();

  @override
  void initState() {
    super.initState();
    _queue.addListener(_onQueueChanged);
  }

  @override
  void dispose() {
    _queue.removeListener(_onQueueChanged);
    super.dispose();
  }

  void _onQueueChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final queue = _queue.queue;
    final activeItem = _queue.activeItem;

    // Items shown in the scrollable list (active item lives in the hero banner)
    final listItems = queue.where((i) => !i.isActive).toList();

    return Scaffold(
      backgroundColor: cs.surface,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Title bar ─────────────────────────────────────────────────
          _buildTitleBar(context, queue),

          // ── Active download hero banner (pinned, never shrinks) ────────
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              switchInCurve: Curves.easeIn,
              switchOutCurve: Curves.easeOut,
              transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
              child: activeItem != null
                  ? KeyedSubtree(key: ValueKey(activeItem.game.id), child: _buildActiveHero(context, activeItem))
                  : const SizedBox.shrink(key: ValueKey('none')),
            ),
          ),

          // ── Scrollable queue list ─────────────────────────────────────
          Expanded(
            child: queue.isEmpty
                ? _buildEmptyState(context)
                : listItems.isEmpty
                ? _buildOnlyActiveState(context)
                : _buildScrollableList(context, listItems),
          ),
        ],
      ),
    );
  }

  // ── Title bar ────────────────────────────────────────────────────────────

  Widget _buildTitleBar(BuildContext context, List<DownloadQueueItem> queue) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final activeItem = _queue.activeItem;
    final queuedCount = queue.where((i) => i.status == DownloadStatus.queued).length;

    // Build a concise status string
    String? statusText;
    if (activeItem != null) {
      String phase;
      if (activeItem.status == DownloadStatus.extracting) {
        phase = activeItem.isInstallingPackages ? 'Extracting · Packages' : 'Extracting';
      } else if (activeItem.extractedBytes > 0) {
        phase = activeItem.isInstallingPackages ? 'Downloading & Extracting · Packages' : 'Downloading & Extracting';
      } else {
        phase = activeItem.isInstallingPackages ? 'Downloading · Packages' : 'Downloading';
      }
      statusText = queuedCount > 0 ? '$phase · $queuedCount queued' : phase;
    } else if (queuedCount > 0) {
      statusText = '$queuedCount queued';
    }

    return Material(
      color: cs.surface,
      elevation: 0,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.3))),
          ),
          child: Row(
            children: [
              Icon(Icons.download_rounded, color: cs.primary),
              const SizedBox(width: 12),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Downloads', style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  if (statusText != null)
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      child: Text(
                        statusText,
                        key: ValueKey(statusText),
                        style: tt.labelSmall?.copyWith(
                          color: activeItem != null ? cs.primary : cs.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
              const Spacer(),
              if (queue.any(
                (i) =>
                    i.status == DownloadStatus.complete ||
                    i.status == DownloadStatus.stopped ||
                    i.status == DownloadStatus.error,
              ))
                TextButton.icon(
                  onPressed: () => _queue.clearFinished(),
                  icon: const Icon(Icons.clear_all),
                  label: const Text('Clear Finished'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Active download hero banner ──────────────────────────────────────────

  Widget _buildActiveHero(BuildContext context, DownloadQueueItem item) {
    final game = item.game;

    // Resolve banner image
    final networkUrl = game.heroImage?.isNotEmpty == true
        ? game.heroImage!
        : game.headerImage?.isNotEmpty == true
        ? game.headerImage!
        : game.imageCard?.isNotEmpty == true
        ? game.imageCard!
        : game.imagePath ?? '';

    final cachedPath = game.heroImage?.isNotEmpty == true
        ? game.cachedHeroImagePath
        : game.headerImage?.isNotEmpty == true
        ? game.cachedHeaderImagePath
        : game.imageCard?.isNotEmpty == true
        ? game.cachedImageCardPath
        : null;

    Widget bannerImage;
    if (networkUrl.isNotEmpty) {
      if (!networkUrl.startsWith('http')) {
        final file = File(networkUrl);
        bannerImage = file.existsSync()
            ? Image.file(file, fit: BoxFit.cover, width: double.infinity)
            : _heroPlaceholder(context);
      } else {
        bannerImage = CachedNetworkImage(
          networkUrl: networkUrl,
          cachedPath: cachedPath,
          fit: BoxFit.cover,
          errorWidget: _heroPlaceholder(context),
        );
      }
    } else {
      bannerImage = _heroPlaceholder(context);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Hero image + overlays ─────────────────────────────────────
        _buildActiveHeroImage(context, item, bannerImage),

        // ── Package progress strip (visible when packages are active) ─
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          child: item.isInstallingPackages ? _buildPackageStrip(context, item) : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildActiveHeroImage(BuildContext context, DownloadQueueItem item, Widget bannerImage) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final game = item.game;

    return Stack(
      children: [
        // ── Background image ──────────────────────────────────────────
        SizedBox(height: 240, width: double.infinity, child: bannerImage),

        // ── Full-coverage gradient ────────────────────────────────────
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withValues(alpha: 0.2), Colors.black.withValues(alpha: 0.85)],
                stops: const [0.2, 1.0],
              ),
            ),
          ),
        ),

        // ── Status badge (top-left) ───────────────────────────────────
        Positioned(top: 12, left: 14, child: _StatusBadge(status: item.status)),

        // ── Stop button (top-right) ───────────────────────────────────
        Positioned(
          top: 6,
          right: 6,
          child: Tooltip(
            message: 'Stop download',
            child: InkWell(
              onTap: () => _queue.stopActive(),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(Icons.stop_circle_outlined, color: cs.error, size: 26),
              ),
            ),
          ),
        ),

        // ── Speed graphs (both always rendered, opacity-animated) ────
        if (item.speedSamples.length >= 2)
          Positioned(
            bottom: 72,
            left: 0,
            right: 0,
            height: 56,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOut,
              opacity: item.status == DownloadStatus.downloading ? 1.0 : 0.25,
              child: DownloadSpeedGraph(samples: item.speedSamples, color: Colors.lightBlueAccent),
            ),
          ),
        if (item.extractSamples.length >= 2)
          Positioned(
            bottom: 72,
            left: 0,
            right: 0,
            height: 56,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOut,
              opacity: (item.isActive && item.extractSamples.length >= 2) ? 1.0 : 0.0,
              child: DownloadSpeedGraph(samples: item.extractSamples, color: Colors.amberAccent),
            ),
          ),
        if (item.packageSpeedSamples.length >= 2)
          Positioned(
            bottom: 72,
            left: 0,
            right: 0,
            height: 56,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOut,
              opacity: (item.isActive && item.packageSpeedSamples.length >= 2) ? 1.0 : 0.0,
              child: DownloadSpeedGraph(samples: item.packageSpeedSamples, color: Colors.greenAccent),
            ),
          ),

        // ── Graph legend (both labels shown when extracting) ──────────
        if (item.isActive)
          Positioned(
            bottom: 130,
            right: 12,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 600),
                  opacity: item.speedSamples.length >= 2 ? 1.0 : 0.0,
                  child: _GraphLabel(
                    icon: Icons.download_rounded,
                    label: 'Download',
                    color: item.status == DownloadStatus.downloading
                        ? Colors.lightBlueAccent
                        : Colors.lightBlueAccent.withValues(alpha: 0.4),
                  ),
                ),
                if (item.extractSamples.length >= 2) ...[
                  const SizedBox(width: 6),
                  _GraphLabel(
                    icon: Icons.archive_outlined,
                    label: 'Extracting',
                    color: (item.isActive && item.extractSamples.length >= 2)
                        ? Colors.amberAccent
                        : Colors.amberAccent.withValues(alpha: 0.4),
                  ),
                ],
                if (item.packageSpeedSamples.length >= 2) ...[
                  const SizedBox(width: 6),
                  _GraphLabel(
                    icon: Icons.extension_outlined,
                    label: 'Packages',
                    color: (item.isActive && item.packageSpeedSamples.length >= 2)
                        ? Colors.greenAccent
                        : Colors.greenAccent.withValues(alpha: 0.4),
                  ),
                ],
              ],
            ),
          ),

        // ── Game title + size (bottom-left) ──────────────────────────
        Positioned(
          bottom: 38,
          left: 14,
          right: 80,
          child: Text(
            game.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.titleLarge?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              shadows: const [Shadow(blurRadius: 6, color: Colors.black87)],
            ),
          ),
        ),

        // ── Speed + size label (bottom-right) ─────────────────────────
        Positioned(
          bottom: 40,
          right: 14,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.currentSpeedBps > 0) SpeedLabel(speedBps: item.currentSpeedBps),
              if (item.totalBytes > 0) Text(item.totalSizeLabel, style: tt.labelSmall?.copyWith(color: Colors.white70)),
            ],
          ),
        ),

        // ── Status message (below title) ─────────────────────────────
        Positioned(
          bottom: 22,
          left: 14,
          right: 14,
          child: Text(
            item.statusMessage,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(color: Colors.white60),
          ),
        ),

        // ── Progress bar (very bottom edge) ──────────────────────────
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: LinearProgressIndicator(
            value: item.progress > 0 ? item.progress : null,
            minHeight: 4,
            backgroundColor: Colors.white.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
          ),
        ),
      ],
    );
  }

  // ── Package progress strip ───────────────────────────────────────────────

  Widget _buildPackageStrip(BuildContext context, DownloadQueueItem item) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(top: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.3))),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Header row: spinner + label + speed ─────────────────────
          Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.greenAccent),
              ),
              const SizedBox(width: 8),
              Icon(Icons.extension_outlined, size: 14, color: Colors.greenAccent),
              const SizedBox(width: 5),
              Text(
                'Packages',
                style: tt.labelSmall?.copyWith(color: Colors.greenAccent, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.packageStatusMessage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              if (item.packageSpeedBps > 0) ...[
                const SizedBox(width: 8),
                SpeedLabel(speedBps: item.packageSpeedBps, color: Colors.greenAccent),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // ── Speed graph or indeterminate progress bar ─────────────
          if (item.packageSpeedSamples.length >= 2)
            SizedBox(
              height: 42,
              child: DownloadSpeedGraph(samples: item.packageSpeedSamples, color: Colors.greenAccent),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: item.packageProgress > 0 ? item.packageProgress : null,
                minHeight: 5,
                backgroundColor: cs.surfaceContainerHighest,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.greenAccent),
              ),
            ),
        ],
      ),
    );
  }

  Widget _heroPlaceholder(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.sports_esports_rounded, size: 80, color: cs.onSurfaceVariant.withValues(alpha: 0.2)),
      ),
    );
  }

  Widget _buildOnlyActiveState(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.downloading_rounded, size: 52, color: cs.onSurfaceVariant.withValues(alpha: 0.3)),
          const SizedBox(height: 12),
          Text('No other items in queue', style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildScrollableList(BuildContext context, List<DownloadQueueItem> listItems) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final pending = listItems
        .where((i) => i.status == DownloadStatus.queued || i.status == DownloadStatus.stopped)
        .toList();
    final finished = listItems
        .where((i) => i.status == DownloadStatus.complete || i.status == DownloadStatus.error)
        .toList();

    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Queued / stopped items (reorderable) ─────────────────
            if (pending.isNotEmpty) _buildReorderableQueue(context, pending),

            // ── Completed / errored items ─────────────────────────────
            if (finished.isNotEmpty) ...[
              if (pending.isNotEmpty) const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline, size: 16, color: cs.onSurfaceVariant.withValues(alpha: 0.6)),
                    const SizedBox(width: 8),
                    Text(
                      'Completed',
                      style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Divider(color: cs.outlineVariant.withValues(alpha: 0.5))),
                  ],
                ),
              ),
              for (int i = 0; i < finished.length; i++)
                Padding(
                  key: ValueKey(finished[i].id),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _DownloadItemCard(
                    item: finished[i],
                    isDraggable: false,
                    index: pending.length + i,
                    onStop: () => _queue.stopActive(),
                    onStart: () => _queue.restart(finished[i].id),
                    onRemove: () => _queue.remove(finished[i].id),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.download_for_offline_outlined, size: 80, color: cs.onSurfaceVariant.withValues(alpha: 0.35)),
          const SizedBox(height: 16),
          Text('No downloads', style: tt.titleLarge?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          Text(
            'Open a game and tap Install to add it to the queue.',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant.withValues(alpha: 0.7)),
          ),
        ],
      ),
    );
  }

  Widget _buildReorderableQueue(BuildContext context, List<DownloadQueueItem> queue) {
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: queue.length,
      buildDefaultDragHandles: false,
      proxyDecorator: (child, index, animation) =>
          Material(elevation: 6, shadowColor: Colors.black38, borderRadius: BorderRadius.circular(16), child: child),
      onReorder: (oldIndex, newIndex) => _queue.reorder(oldIndex, newIndex),
      itemBuilder: (context, index) {
        final item = queue[index];
        return _DownloadItemCard(
          key: ValueKey(item.id),
          item: item,
          isDraggable: item.status == DownloadStatus.queued,
          index: index,
          onStop: () => _queue.stopActive(),
          onStart: () => _queue.restart(item.id),
          onRemove: () => _queue.remove(item.id),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Individual download card
// ─────────────────────────────────────────────────────────────────────────────

class _DownloadItemCard extends StatelessWidget {
  final DownloadQueueItem item;
  final bool isDraggable;
  final int index;
  final VoidCallback? onStop;
  final VoidCallback? onStart;
  final VoidCallback? onRemove;

  const _DownloadItemCard({
    super.key,
    required this.item,
    required this.isDraggable,
    required this.index,
    this.onStop,
    this.onStart,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isActive = item.isActive;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        borderRadius: BorderRadius.circular(16),
        color: cs.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Banner / queued row ────────────────────────────────────
            if (item.status == DownloadStatus.queued)
              _buildQueuedRow(context)
            else
              SizedBox(
                height: isActive ? 220 : 100,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Banner image
                    _buildBanner(context),

                    // Dark gradient overlay (bottom)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Colors.black.withValues(alpha: 0.75)],
                            stops: const [0.3, 1.0],
                          ),
                        ),
                      ),
                    ),

                    // Status badge (top-left)
                    Positioned(top: 8, left: 10, child: _StatusBadge(status: item.status)),

                    // Drag handle (top-right, only when draggable)
                    if (isDraggable)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: ReorderableDragStartListener(
                          index: index,
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(color: Colors.black38, borderRadius: BorderRadius.circular(8)),
                            child: const Icon(Icons.drag_handle, size: 18, color: Colors.white70),
                          ),
                        ),
                      ),

                    // Game title (bottom-left)
                    Positioned(
                      bottom: 8,
                      left: 10,
                      right: 48,
                      child: Text(
                        item.game.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          shadows: const [Shadow(blurRadius: 4, color: Colors.black54)],
                        ),
                      ),
                    ),

                    // Actions (bottom-right)
                    Positioned(bottom: 4, right: 4, child: _buildActions(context)),
                  ],
                ),
              ),

            // ── Progress bar ──────────────────────────────────────────────
            if (item.status != DownloadStatus.queued)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Progress bar
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: item.status == DownloadStatus.complete
                            ? 1.0
                            : item.progress > 0
                            ? item.progress
                            : null,
                        minHeight: 6,
                        backgroundColor: cs.surfaceContainerHighest,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          item.status == DownloadStatus.error
                              ? cs.error
                              : item.status == DownloadStatus.stopped
                              ? cs.outline
                              : cs.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Status message + speed label
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.statusMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                        if (item.isActive && item.currentSpeedBps > 0) ...[SpeedLabel(speedBps: item.currentSpeedBps)],
                        if (item.totalBytes > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              item.totalSizeLabel,
                              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant.withValues(alpha: 0.7)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

            // ── Speed graph (active only) ─────────────────────────────────
            if (isActive && item.speedSamples.length >= 2) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: SizedBox(height: 56, child: DownloadSpeedGraph(samples: item.speedSamples)),
              ),
            ],

            // ── Package progress (active only) ────────────────────────────
            if (isActive && item.isInstallingPackages) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Divider + header
                    Divider(height: 8, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4)),
                    Row(
                      children: [
                        SizedBox(
                          width: 11,
                          height: 11,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.greenAccent),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.extension_outlined, size: 12, color: Colors.greenAccent),
                        const SizedBox(width: 4),
                        Text(
                          'Packages',
                          style: Theme.of(
                            context,
                          ).textTheme.labelSmall?.copyWith(color: Colors.greenAccent, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.packageStatusMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(
                              context,
                            ).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        ),
                        if (item.packageSpeedBps > 0) ...[
                          const SizedBox(width: 6),
                          SpeedLabel(speedBps: item.packageSpeedBps, color: Colors.greenAccent),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    // Graph or progress bar
                    if (item.packageSpeedSamples.length >= 2)
                      SizedBox(
                        height: 36,
                        child: DownloadSpeedGraph(samples: item.packageSpeedSamples, color: Colors.greenAccent),
                      )
                    else
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: item.packageProgress > 0 ? item.packageProgress : null,
                          minHeight: 4,
                          backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                          valueColor: const AlwaysStoppedAnimation<Color>(Colors.greenAccent),
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  // ── Queued-item compact row layout ──────────────────────────────────────

  Widget _buildQueuedRow(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final game = item.game;

    return SizedBox(
      height: 96,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Portrait card image ──────────────────────────────────────
          SizedBox(width: 72, child: _buildCardImage(context)),

          // ── Info + controls ──────────────────────────────────────────
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: queue badge + drag handle
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.queue, size: 12, color: cs.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Text(
                              '#${index + 1}',
                              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      if (isDraggable)
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.drag_handle, size: 18, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
                          ),
                        ),
                    ],
                  ),

                  const SizedBox(height: 6),

                  // Game name
                  Expanded(
                    child: Text(
                      game.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),

                  // Bottom row: actions
                  Align(alignment: Alignment.centerRight, child: _buildActions(context)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardImage(BuildContext context) {
    final game = item.game;

    // Prefer portrait-friendly: imageCard > imagePath > headerImage
    final networkUrl = game.imageCard?.isNotEmpty == true
        ? game.imageCard
        : game.imagePath?.isNotEmpty == true
        ? game.imagePath
        : game.headerImage;

    final cachedPath = game.imageCard?.isNotEmpty == true ? game.cachedImageCardPath : null;

    if (networkUrl != null && networkUrl.isNotEmpty) {
      if (!networkUrl.startsWith('http')) {
        final file = File(networkUrl);
        if (file.existsSync()) {
          return Image.file(file, fit: BoxFit.cover);
        }
      }
      return CachedNetworkImage(
        networkUrl: networkUrl,
        cachedPath: cachedPath,
        fit: BoxFit.cover,
        errorWidget: _buildPlaceholderBanner(context),
      );
    }

    return _buildPlaceholderBanner(context);
  }

  Widget _buildBanner(BuildContext context) {
    final game = item.game;

    // Determine best banner source: heroImage > headerImage > imageCard > imagePath
    final networkUrl = game.heroImage?.isNotEmpty == true
        ? game.heroImage
        : game.headerImage?.isNotEmpty == true
        ? game.headerImage
        : game.imageCard?.isNotEmpty == true
        ? game.imageCard
        : game.imagePath;

    final cachedPath = game.heroImage?.isNotEmpty == true
        ? game.cachedHeroImagePath
        : game.headerImage?.isNotEmpty == true
        ? game.cachedHeaderImagePath
        : game.imageCard?.isNotEmpty == true
        ? game.cachedImageCardPath
        : null;

    if (networkUrl != null && networkUrl.isNotEmpty) {
      // Local file path
      if (!networkUrl.startsWith('http')) {
        final file = File(networkUrl);
        if (file.existsSync()) {
          return Image.file(file, fit: BoxFit.cover);
        }
      }
      return CachedNetworkImage(
        networkUrl: networkUrl,
        cachedPath: cachedPath,
        fit: BoxFit.cover,
        errorWidget: _buildPlaceholderBanner(context),
      );
    }

    return _buildPlaceholderBanner(context);
  }

  Widget _buildPlaceholderBanner(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.videogame_asset_outlined, size: 48, color: cs.onSurfaceVariant.withValues(alpha: 0.3)),
      ),
    );
  }

  Widget _buildActions(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Stop active download
        if (item.isActive)
          _iconAction(
            context,
            icon: Icons.stop_circle_outlined,
            tooltip: 'Stop download',
            color: cs.error,
            onTap: onStop,
          ),

        // Start/restart stopped or errored
        if (item.status == DownloadStatus.stopped || item.status == DownloadStatus.error)
          _iconAction(
            context,
            icon: Icons.play_circle_outlined,
            tooltip: 'Restart download',
            color: cs.primary,
            onTap: onStart,
          ),

        // Remove (all non-active states)
        if (!item.isActive)
          _iconAction(
            context,
            icon: Icons.delete_outline,
            tooltip: 'Remove from queue',
            color: cs.onSurfaceVariant.withValues(alpha: 0.8),
            onTap: onRemove,
          ),
      ],
    );
  }

  Widget _iconAction(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required Color color,
    VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 22, color: color),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Graph legend pill
// ─────────────────────────────────────────────────────────────────────────────

class _GraphLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _GraphLabel({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Status badge chip
// ─────────────────────────────────────────────────────────────────────────────

class _StatusBadge extends StatelessWidget {
  final DownloadStatus status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    String label;
    Color bg;
    Color fg;
    IconData icon;

    switch (status) {
      case DownloadStatus.queued:
        return const SizedBox.shrink(); // replaced by queue-number badge
      case DownloadStatus.downloading:
        label = 'Downloading';
        bg = cs.primaryContainer;
        fg = cs.onPrimaryContainer;
        icon = Icons.download_rounded;
      case DownloadStatus.extracting:
        label = 'Extracting';
        bg = cs.secondaryContainer;
        fg = cs.onSecondaryContainer;
        icon = Icons.archive_outlined;
      case DownloadStatus.complete:
        label = 'Complete';
        bg = Colors.green.withValues(alpha: 0.85);
        fg = Colors.white;
        icon = Icons.check_circle_outline;
      case DownloadStatus.error:
        label = 'Error';
        bg = cs.errorContainer;
        fg = cs.onErrorContainer;
        icon = Icons.error_outline;
      case DownloadStatus.stopped:
        label = 'Stopped';
        bg = cs.surfaceContainerHighest.withValues(alpha: 0.85);
        fg = cs.onSurfaceVariant;
        icon = Icons.stop_circle_outlined;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
