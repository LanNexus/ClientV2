import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import '../../../domain/entities/game_schedule.dart';

class ScheduleCalendarView extends StatefulWidget {
  final List<GameSchedule> schedules;

  const ScheduleCalendarView({super.key, required this.schedules});

  @override
  State<ScheduleCalendarView> createState() => _ScheduleCalendarViewState();
}

class _ScheduleCalendarViewState extends State<ScheduleCalendarView> {
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay;
  late Map<DateTime, List<GameSchedule>> _events;

  @override
  void initState() {
    super.initState();
    _selectedDay = _focusedDay;
    _events = _groupSchedulesByDate(widget.schedules);
  }

  @override
  void didUpdateWidget(ScheduleCalendarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schedules != widget.schedules) {
      _events = _groupSchedulesByDate(widget.schedules);
    }
  }

  Map<DateTime, List<GameSchedule>> _groupSchedulesByDate(List<GameSchedule> schedules) {
    final Map<DateTime, List<GameSchedule>> events = {};
    for (final schedule in schedules) {
      final date = DateTime(schedule.scheduledAt.year, schedule.scheduledAt.month, schedule.scheduledAt.day);
      if (events[date] == null) {
        events[date] = [];
      }
      events[date]!.add(schedule);
    }
    return events;
  }

  List<GameSchedule> _getEventsForDay(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    return _events[date] ?? [];
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        TableCalendar<GameSchedule>(
          firstDay: DateTime.now().subtract(const Duration(days: 365)),
          lastDay: DateTime.now().add(const Duration(days: 365)),
          focusedDay: _focusedDay,
          selectedDayPredicate: (day) => isSameDay(_selectedDay, day),
          eventLoader: _getEventsForDay,
          calendarStyle: CalendarStyle(
            markersMaxCount: 3,
            markerDecoration: BoxDecoration(color: colorScheme.primary, shape: BoxShape.circle),
            todayDecoration: BoxDecoration(color: colorScheme.primaryContainer, shape: BoxShape.circle),
            selectedDecoration: BoxDecoration(color: colorScheme.primary, shape: BoxShape.circle),
            weekendTextStyle: TextStyle(color: colorScheme.error),
            outsideDaysVisible: false,
          ),
          headerStyle: HeaderStyle(
            formatButtonVisible: false,
            titleCentered: true,
            titleTextStyle: Theme.of(
              context,
            ).textTheme.titleLarge!.copyWith(color: colorScheme.onSurface, fontWeight: FontWeight.bold),
            leftChevronIcon: Icon(Icons.chevron_left, color: colorScheme.onSurface),
            rightChevronIcon: Icon(Icons.chevron_right, color: colorScheme.onSurface),
          ),
          onDaySelected: (selectedDay, focusedDay) {
            setState(() {
              _selectedDay = selectedDay;
              _focusedDay = focusedDay;
            });
          },
          onPageChanged: (focusedDay) {
            _focusedDay = focusedDay;
          },
        ),
        const SizedBox(height: 16),
        Expanded(child: _buildEventsList()),
      ],
    );
  }

  Widget _buildEventsList() {
    final selectedEvents = _getEventsForDay(_selectedDay ?? _focusedDay);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (selectedEvents.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.event_busy, size: 64, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text('No events on this day', style: textTheme.titleLarge?.copyWith(color: colorScheme.onSurfaceVariant)),
          ],
        ),
      );
    }

    // Sort events by time
    final sortedEvents = List<GameSchedule>.from(selectedEvents)
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: sortedEvents.length,
      itemBuilder: (context, index) {
        final schedule = sortedEvents[index];
        return _buildEventCard(schedule);
      },
    );
  }

  Widget _buildEventCard(GameSchedule schedule) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final timeFormat = DateFormat('h:mm a');

    final isHappeningNow = schedule.isHappeningNow();
    final isPast = schedule.isPast;

    Color cardColor;
    Color accentColor;

    if (isHappeningNow) {
      cardColor = colorScheme.surfaceContainerLow;
      accentColor = colorScheme.primary;
    } else if (isPast) {
      cardColor = colorScheme.surfaceContainerHighest;
      accentColor = colorScheme.onSurfaceVariant;
    } else {
      cardColor = colorScheme.secondaryContainer;
      accentColor = colorScheme.secondary;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          // TODO: Navigate to schedule details
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 4,
                height: 60,
                decoration: BoxDecoration(color: accentColor, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            schedule.displayTitle,
                            style: textTheme.titleMedium?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (isHappeningNow)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'LIVE',
                              style: textTheme.labelSmall?.copyWith(
                                color: colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.access_time, size: 14, color: colorScheme.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '${timeFormat.format(schedule.scheduledAt)} - ${timeFormat.format(schedule.effectiveEndAt)}',
                                style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.timer, size: 14, color: colorScheme.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Text(
                              '${schedule.durationMinutes} min',
                              style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (schedule.activityCount > 0) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.event_note, size: 14, color: colorScheme.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Text(
                            '${schedule.activityCount} ${schedule.activityCount == 1 ? 'activity' : 'activities'}',
                            style: textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
