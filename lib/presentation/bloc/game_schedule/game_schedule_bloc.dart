import 'package:flutter_bloc/flutter_bloc.dart';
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
    } catch (e) {
      emit(GameScheduleError(e.toString()));
    }
  }

  Future<void> _onRefreshGameSchedules(RefreshGameSchedules event, Emitter<GameScheduleState> emit) async {
    try {
      final response = await repository.getGameSchedules(page: 1, perPage: 50);
      emit(GameScheduleLoaded(schedules: response.data, meta: response.meta, links: response.links));
    } catch (e) {
      // If refresh fails, try to maintain previous state if available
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
    } catch (e) {
      emit(currentState.copyWith(isLoadingMore: false));
    }
  }
}
