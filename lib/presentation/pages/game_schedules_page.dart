import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/game_schedule/game_schedule_bloc.dart';
import '../bloc/game_schedule/game_schedule_event.dart';
import '../bloc/game_schedule/game_schedule_state.dart';
import '../widgets/schedule_countdown_widget.dart';
import '../widgets/schedule_list_view.dart';
import '../widgets/schedule_calendar_view.dart';

enum ScheduleViewMode { list, calendar }

class GameSchedulesPage extends StatefulWidget {
  const GameSchedulesPage({super.key});

  @override
  State<GameSchedulesPage> createState() => _GameSchedulesPageState();
}

class _GameSchedulesPageState extends State<GameSchedulesPage> {
  ScheduleViewMode _viewMode = ScheduleViewMode.list;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Game Schedules'),
        actions: [
          IconButton(
            icon: Icon(_viewMode == ScheduleViewMode.list ? Icons.calendar_month : Icons.list),
            tooltip: _viewMode == ScheduleViewMode.list ? 'Calendar View' : 'List View',
            onPressed: () {
              setState(() {
                _viewMode = _viewMode == ScheduleViewMode.list ? ScheduleViewMode.calendar : ScheduleViewMode.list;
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: () {
              context.read<GameScheduleBloc>().add(const RefreshGameSchedules());
            },
          ),
        ],
      ),
      body: BlocBuilder<GameScheduleBloc, GameScheduleState>(
        builder: (context, state) {
          if (state is GameScheduleLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (state is GameScheduleError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.error_outline, size: 64, color: colorScheme.error),
                    const SizedBox(height: 16),
                    Text('Error Loading Schedules', style: textTheme.titleLarge?.copyWith(color: colorScheme.error)),
                    const SizedBox(height: 8),
                    Text(
                      state.message,
                      style: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: () {
                        context.read<GameScheduleBloc>().add(const LoadGameSchedules());
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          if (state is GameScheduleLoaded) {
            return RefreshIndicator(
              onRefresh: () async {
                context.read<GameScheduleBloc>().add(const RefreshGameSchedules());
                // Wait a bit for the refresh to complete
                await Future.delayed(const Duration(milliseconds: 500));
              },
              child: CustomScrollView(
                slivers: [
                  // Countdown widget at the top
                  if (state.schedules.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        child: ScheduleCountdownWidget(schedules: state.schedules),
                      ),
                    ),

                  // View mode content
                  if (_viewMode == ScheduleViewMode.list)
                    ScheduleListView(
                      schedules: state.schedules,
                      isLoadingMore: state.isLoadingMore,
                      onLoadMore: () {
                        if (!state.isLoadingMore && state.meta.currentPage < state.meta.lastPage) {
                          context.read<GameScheduleBloc>().add(const LoadMoreGameSchedules());
                        }
                      },
                    )
                  else
                    SliverFillRemaining(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: ScheduleCalendarView(schedules: state.schedules),
                      ),
                    ),
                ],
              ),
            );
          }

          return const Center(child: Text('No schedules available'));
        },
      ),
    );
  }
}
