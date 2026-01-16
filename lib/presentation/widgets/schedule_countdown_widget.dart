import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flip_panel_plus/flip_panel_plus.dart';
import '../../../domain/entities/game_schedule.dart';

class ScheduleCountdownWidget extends StatefulWidget {
  final List<GameSchedule> schedules;

  const ScheduleCountdownWidget({super.key, required this.schedules});

  @override
  State<ScheduleCountdownWidget> createState() => _ScheduleCountdownWidgetState();
}

class _ScheduleCountdownWidgetState extends State<ScheduleCountdownWidget> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  GameSchedule? _getCurrentEvent() {
    for (final schedule in widget.schedules) {
      if (schedule.isHappeningNow()) {
        return schedule;
      }
    }
    return null;
  }

  GameSchedule? _getNextEvent() {
    final now = DateTime.now();
    GameSchedule? nextEvent;
    Duration? shortestDuration;

    for (final schedule in widget.schedules) {
      if (now.isBefore(schedule.scheduledAt)) {
        final duration = schedule.scheduledAt.difference(now);
        if (shortestDuration == null || duration < shortestDuration) {
          shortestDuration = duration;
          nextEvent = schedule;
        }
      }
    }
    return nextEvent;
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '${hours}h ${minutes}m ${seconds}s';
    } else if (minutes > 0) {
      return '${minutes}m ${seconds}s';
    } else {
      return '${seconds}s';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final currentEvent = _getCurrentEvent();
    final nextEvent = currentEvent == null ? _getNextEvent() : null;

    if (currentEvent == null && nextEvent == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 24),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              colorScheme.surfaceContainer.withValues(alpha: 0.5),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Icon(Icons.event_busy, color: colorScheme.onSurfaceVariant, size: 32),
            const SizedBox(height: 8),
            Text(
              'NO EVENTS SCHEDULED',
              style: textTheme.labelLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'No upcoming game sessions',
              style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7)),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: currentEvent != null
              ? [colorScheme.primary.withValues(alpha: 0.2), colorScheme.tertiary.withValues(alpha: 0.2)]
              : [
                  colorScheme.secondaryContainer.withValues(alpha: 0.3),
                  colorScheme.primaryContainer.withValues(alpha: 0.3),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: currentEvent != null
          ? _buildCurrentEventWidget(currentEvent, colorScheme, textTheme)
          : _buildNextEventWidget(nextEvent!, colorScheme, textTheme),
    );
  }

  Widget _buildCurrentEventWidget(GameSchedule event, ColorScheme colorScheme, TextTheme textTheme) {
    final elapsed = event.getTimeElapsed()!;
    final remaining = event.getTimeRemaining()!;
    final totalDuration = elapsed + remaining;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(shape: BoxShape.circle, color: colorScheme.primary.withValues(alpha: 0.1)),
          child: Icon(Icons.event_available, color: colorScheme.primary, size: 32),
        ),
        const SizedBox(height: 8),
        Text(
          'HAPPENING NOW',
          style: textTheme.labelLarge?.copyWith(
            color: colorScheme.primary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          event.displayTitle,
          style: textTheme.headlineSmall?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        if (event.game != null) ...[
          const SizedBox(height: 4),
          Text(
            event.game!.name,
            style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _AnimatedTimeDisplay(
              label: 'Elapsed',
              duration: elapsed,
              color: colorScheme.primary,
              labelColor: colorScheme.onSurfaceVariant,
              textTheme: textTheme,
              isCountUp: true,
            ),
            Container(height: 40, width: 1, color: colorScheme.outlineVariant),
            _AnimatedTimeDisplay(
              label: 'Remaining',
              duration: remaining,
              color: colorScheme.secondary,
              labelColor: colorScheme.onSurfaceVariant,
              textTheme: textTheme,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNextEventWidget(GameSchedule event, ColorScheme colorScheme, TextTheme textTheme) {
    final timeUntil = event.getTimeUntilStart()!;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(shape: BoxShape.circle, color: colorScheme.secondary.withValues(alpha: 0.1)),
          child: Icon(Icons.schedule, color: colorScheme.secondary, size: 32),
        ),
        const SizedBox(height: 8),
        Text(
          'NEXT EVENT',
          style: textTheme.labelLarge?.copyWith(
            color: colorScheme.secondary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          event.displayTitle,
          style: textTheme.headlineSmall?.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        if (event.game != null) ...[
          const SizedBox(height: 4),
          Text(
            event.game!.name,
            style: textTheme.bodyLarge?.copyWith(color: colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 16),
        Column(
          children: [
            Text('Starts in', style: textTheme.labelMedium?.copyWith(color: colorScheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            _AnimatedTimeDisplay(
              duration: timeUntil,
              color: colorScheme.secondary,
              labelColor: colorScheme.onSurfaceVariant,
              textTheme: textTheme,
              isLarge: true,
            ),
          ],
        ),
      ],
    );
  }
}

class _AnimatedTimeDisplay extends StatefulWidget {
  final String? label;
  final Duration duration;
  final Color color;
  final Color labelColor;
  final TextTheme textTheme;
  final bool isLarge;
  final bool isCountUp;

  const _AnimatedTimeDisplay({
    this.label,
    required this.duration,
    required this.color,
    required this.labelColor,
    required this.textTheme,
    this.isLarge = false,
    this.isCountUp = false,
  });

  @override
  State<_AnimatedTimeDisplay> createState() => _AnimatedTimeDisplayState();
}

class _AnimatedTimeDisplayState extends State<_AnimatedTimeDisplay> {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final digitSize = widget.isLarge ? 36.0 : 24.0;

    return Column(
      children: [
        if (widget.label != null) ...[
          Text(widget.label!, style: widget.textTheme.labelMedium?.copyWith(color: widget.labelColor)),
          const SizedBox(height: 8),
        ],
        widget.isCountUp
            ? FlipClockPlus.simple(
                startTime: DateTime.now()
                    .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0)
                    .add(widget.duration),
                digitColor: widget.color,
                backgroundColor: colorScheme.surfaceContainerHighest,
                digitSize: digitSize,
                borderRadius: const BorderRadius.all(Radius.circular(8.0)),
              )
            : FlipClockPlus.countdown(
                duration: widget.duration,
                digitColor: widget.color,
                backgroundColor: colorScheme.surfaceContainerHighest,
                digitSize: digitSize,
                borderRadius: const BorderRadius.all(Radius.circular(8.0)),
              ),
      ],
    );
  }
}
