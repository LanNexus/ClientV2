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
  final VoidCallback onQueue;
  final VoidCallback onInstall;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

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
                  borderRadius: BorderRadius.circular(12),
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
      ],
    );
  }
}
