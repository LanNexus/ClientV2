import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../../domain/repositories/game_schedule_repository.dart';
import 'game_schedule_event.dart';
import 'game_schedule_state.dart';

class GameScheduleBloc extends Bloc<GameScheduleEvent, GameScheduleState> {
  final GameScheduleRepository repository;

  GameScheduleBloc(this.repository) : super(const GameScheduleInitial()) {
    on<LoadGameSchedules>(_onLoadGameSchedules);
    on<RefreshGameSchedules>(_onRefreshGameSchedules);
    on<LoadMoreGameSchedules>(_onLoadMoreGameSchedules);
  }

  Future<void> _onLoadGameSchedules(LoadGameSchedules event, Emitter<GameScheduleState> emit) async {
    emit(const GameScheduleLoading());
    try {
      final response = await repository.getGameSchedules(page: event.page, perPage: event.perPage);
      emit(GameScheduleLoaded(schedules: response.data, meta: response.meta, links: response.links));
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Loading game schedules', 'page': event.page.toString()}),
      );
      emit(GameScheduleError(e.toString()));
    }
  }

  Future<void> _onRefreshGameSchedules(RefreshGameSchedules event, Emitter<GameScheduleState> emit) async {
    try {
      final response = await repository.getGameSchedules(page: 1, perPage: 50);
      emit(GameScheduleLoaded(schedules: response.data, meta: response.meta, links: response.links));
    } catch (e, stackTrace) {
      // If refresh fails, try to maintain previous state if available
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Refreshing game schedules'}),
      );
      if (state is GameScheduleLoaded) {
        // Just log the error but keep the current state
        print('Refresh failed: $e');
      } else {
        emit(GameScheduleError(e.toString()));
      }
    }
  }

  Future<void> _onLoadMoreGameSchedules(LoadMoreGameSchedules event, Emitter<GameScheduleState> emit) async {
    if (state is! GameScheduleLoaded) return;

    final currentState = state as GameScheduleLoaded;
    if (currentState.meta.currentPage >= currentState.meta.lastPage) return;

    emit(currentState.copyWith(isLoadingMore: true));

    try {
      final response = await repository.getGameSchedules(
        page: currentState.meta.currentPage + 1,
        perPage: currentState.meta.perPage,
      );

      emit(
        GameScheduleLoaded(
          schedules: [...currentState.schedules, ...response.data],
          meta: response.meta,
          links: response.links,
          isLoadingMore: false,
        ),
      );
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({
          'context': 'Loading more game schedules',
          'page': (currentState.meta.currentPage + 1).toString(),
        }),
      );
      emit(currentState.copyWith(isLoadingMore: false));
    }
  }
}
