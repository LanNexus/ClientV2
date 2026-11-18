import 'package:material_ui/material_ui.dart';

class GameDetailActionButton extends StatelessWidget {
  const GameDetailActionButton({
    super.key,
    required this.isRunning,
    required this.isStopping,
    required this.isLaunching,
    required this.showPlay,
    required this.isQueued,
    required this.onStop,
    required this.onPlay,
    required this.onQuickStart,
    required this.onQueue,
    required this.onInstall,
    this.compact = false,
  });

  final bool isRunning;
  final bool isStopping;
  final bool isLaunching;
  final bool showPlay;
  final bool isQueued;
  final VoidCallback onStop;
  final VoidCallback onPlay;
  final VoidCallback onQuickStart;
  final VoidCallback onQueue;
  final VoidCallback onInstall;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final useSplitButton = !isRunning && showPlay && !isQueued;

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: isRunning
                  ? (isStopping ? null : onStop)
                  : showPlay
                  ? (isLaunching ? null : onPlay)
                  : isQueued
                  ? onQueue
                  : onInstall,
              icon: isStopping || isLaunching && showPlay
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Icon(
                      isRunning
                          ? Icons.stop_rounded
                          : showPlay
                          ? Icons.play_arrow_rounded
                          : isQueued
                          ? Icons.queue_rounded
                          : Icons.download_rounded,
                    ),
              label: Text(
                isRunning
                    ? (isStopping ? 'Stopping…' : 'Stop')
                    : showPlay
                    ? (isLaunching ? 'Launching...' : 'Play')
                    : isQueued
                    ? 'In Queue'
                    : 'Install',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                maximumSize: const Size(double.infinity, 48),
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 24 : 0,
                  vertical: 12,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: useSplitButton
                      ? const BorderRadius.horizontal(left: Radius.circular(12))
                      : BorderRadius.circular(12),
                ),
                textStyle: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                backgroundColor: isRunning
                    ? colorScheme.error
                    : !showPlay
                    ? (isQueued ? colorScheme.secondary : colorScheme.primary)
                    : null,
                foregroundColor: isRunning
                    ? colorScheme.onError
                    : !showPlay
                    ? (isQueued
                          ? colorScheme.onSecondary
                          : colorScheme.onPrimary)
                    : null,
              ),
            ),
          ),
        ),
        if (useSplitButton)
          PopupMenuButton<String>(
            tooltip: 'Launch options',
            enabled: !isLaunching,
            position: PopupMenuPosition.under,
            offset: const Offset(0, 6),
            padding: EdgeInsets.zero,
            onSelected: (value) =>
                value == 'quickStart' ? onQuickStart() : onPlay(),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'play',
                child: Row(
                  children: [
                    Icon(Icons.play_arrow_rounded),
                    SizedBox(width: 8),
                    Text('Play'),
                  ],
                ),
              ),
              PopupMenuItem(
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
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(12),
                  ),
                  border: Border(
                    left: BorderSide(
                      color: colorScheme.onPrimary.withValues(alpha: 0.16),
                    ),
                  ),
                ),
                child: const Icon(Icons.arrow_drop_down_rounded),
              ),
            ),
          ),
      ],
    );
  }
}
