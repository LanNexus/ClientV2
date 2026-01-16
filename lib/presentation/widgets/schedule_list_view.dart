
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../domain/entities/game_schedule.dart';

class ScheduleListView extends StatelessWidget {
  final List<GameSchedule> schedules;
  final VoidCallback? onLoadMore;
  final bool isLoadingMore;

  const ScheduleListView({super.key, required this.schedules, this.onLoadMore, this.isLoadingMore = false});

  @override
  Widget build(BuildContext context) {
    if (schedules.isEmpty) {
      return SliverFillRemaining(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.event_busy, size: 64, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Text(
                'No schedules found',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.all(16),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          if (index == schedules.length) {
            return const Center(
              child: Padding(padding: EdgeInsets.all(16.0), child: CircularProgressIndicator()),
            );
          }

          final schedule = schedules[index];
          return _ScheduleCard(schedule: schedule);
        }, childCount: schedules.length + (isLoadingMore ? 1 : 0)),
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  final GameSchedule schedule;

  const _ScheduleCard({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final dateFormat = DateFormat('MMM dd, yyyy');
    final timeFormat = DateFormat('h:mm a');

    final isHappeningNow = schedule.isHappeningNow();
    final isPast = schedule.isPast;

    Color cardColor;
    Color onCardColor;
    Color accentColor;
    Color iconColor;
    Color dividerColor;
    IconData statusIcon;

    if (isHappeningNow) {
      cardColor = colorScheme.primaryContainer;
      onCardColor = colorScheme.surfaceContainerHigh;
      accentColor = colorScheme.primary;
      iconColor = colorScheme.onPrimary;
      statusIcon = Icons.play_circle_filled;
      dividerColor = colorScheme.onPrimary.withValues(alpha: 0.5);
    } else if (isPast) {
      cardColor = colorScheme.surfaceContainerHigh;
      onCardColor = colorScheme.surfaceContainerLowest;
      accentColor = colorScheme.onSurfaceVariant;
      iconColor = colorScheme.onSurface;
      statusIcon = Icons.check_circle;
      dividerColor = colorScheme.onSurface.withValues(alpha: 0.5);
    } else {
      cardColor = colorScheme.secondaryContainer;
      onCardColor = colorScheme.surfaceContainerHigh;
      accentColor = colorScheme.secondary;
      iconColor = colorScheme.onSecondary;
      statusIcon = Icons.schedule;
      dividerColor = colorScheme.onSecondary.withValues(alpha: 0.5);
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      color: cardColor,
      elevation: isHappeningNow ? 4 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isHappeningNow ? BorderSide(color: accentColor, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          // TODO: Navigate to schedule details
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: onCardColor, borderRadius: BorderRadius.circular(8)),
                    child: Icon(statusIcon, color: accentColor, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          schedule.displayTitle,
                          style: textTheme.titleLarge?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (schedule.game != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(Icons.videogame_asset, size: 16, color: colorScheme.onSurfaceVariant),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  schedule.game!.name,
                                  style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isHappeningNow)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: onCardColor, borderRadius: BorderRadius.circular(12)),
                      child: Text(
                        'LIVE',
                        style: textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                ],
              ),
              if (schedule.description != null && schedule.description!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  schedule.description!,
                  style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 12),
              Divider(color: dividerColor),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.calendar_today, size: 16, color: iconColor),
                  const SizedBox(width: 4),
                  Text(dateFormat.format(schedule.scheduledAt), style: textTheme.bodySmall?.copyWith(color: iconColor)),
                  const SizedBox(width: 16),
                  Icon(Icons.access_time, size: 16, color: iconColor),
                  const SizedBox(width: 4),
                  Text(
                    '${timeFormat.format(schedule.scheduledAt)} - ${timeFormat.format(schedule.effectiveEndAt)}',
                    style: textTheme.bodySmall?.copyWith(color: iconColor),
                  ),
                  const SizedBox(width: 16),
                  Icon(Icons.timer, size: 16, color: iconColor),
                  const SizedBox(width: 4),
                  Text('${schedule.durationMinutes} min', style: textTheme.bodySmall?.copyWith(color: iconColor)),
                ],
              ),
              if (schedule.isRecurring) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.repeat, size: 16, color: colorScheme.tertiary),
                    const SizedBox(width: 4),
                    Text(
                      'Recurring',
                      style: textTheme.bodySmall?.copyWith(color: colorScheme.tertiary, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ],
              if (schedule.user != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.person, size: 16, color: iconColor),
                    const SizedBox(width: 4),
                    Text('Organized by ${schedule.user!.name}', style: textTheme.bodySmall?.copyWith(color: iconColor)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
