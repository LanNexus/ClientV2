import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../../domain/repositories/game_schedule_repository.dart';
import 'game_schedule_event.dart';
import 'game_schedule_state.dart';

class GameScheduleBloc extends Bloc<GameScheduleEvent, GameScheduleState> {
  GameScheduleRepository repository;
  StreamSubscription<void>? _liveUpdatesSubscription;
  Timer? _liveRefreshTimer;
  int _repositoryGeneration = 0;

  GameScheduleBloc(this.repository, {Stream<void>? liveUpdates}) : super(const GameScheduleInitial()) {
    on<LoadGameSchedules>(_onLoadGameSchedules);
    on<RefreshGameSchedules>(_onRefreshGameSchedules);
    on<LoadMoreGameSchedules>(_onLoadMoreGameSchedules);
    _attachLiveUpdates(liveUpdates);
  }

  void _attachLiveUpdates(Stream<void>? liveUpdates) {
    _liveUpdatesSubscription = liveUpdates?.listen(
      (_) => _scheduleLiveRefresh(),
      onError: (Object error, StackTrace stackTrace) {
        unawaited(_reportLiveUpdateError(error, stackTrace));
        _scheduleLiveRefresh();
      },
    );
  }

  Future<void> updateRepository(GameScheduleRepository next, {Stream<void>? liveUpdates}) async {
    ++_repositoryGeneration;
    _liveRefreshTimer?.cancel();
    await _liveUpdatesSubscription?.cancel();
    _liveUpdatesSubscription = null;
    repository.dispose();
    repository = next;
    _attachLiveUpdates(liveUpdates);
    if (!isClosed) add(const LoadGameSchedules());
  }

  void _scheduleLiveRefresh() {
    _liveRefreshTimer?.cancel();
    _liveRefreshTimer = Timer(const Duration(milliseconds: 300), () {
      _liveRefreshTimer = null;
      if (!isClosed) add(const RefreshGameSchedules());
    });
  }

  Future<void> _reportLiveUpdateError(Object error, StackTrace stackTrace) async {
    await Sentry.captureException(
      error,
      stackTrace: stackTrace,
      hint: Hint.withMap({'context': 'Game schedule live updates stream error'}),
    );
  }

  @override
  Future<void> close() async {
    _liveRefreshTimer?.cancel();
    await _liveUpdatesSubscription?.cancel();
    repository.dispose();
    await super.close();
  }

  Future<void> _onLoadGameSchedules(LoadGameSchedules event, Emitter<GameScheduleState> emit) async {
    final generation = _repositoryGeneration;
    final activeRepository = repository;
    emit(const GameScheduleLoading());
    try {
      final response = await activeRepository.getGameSchedules(page: event.page, perPage: event.perPage);
      if (generation != _repositoryGeneration || emit.isDone) return;
      emit(GameScheduleLoaded(schedules: response.data, meta: response.meta, links: response.links));
    } catch (e, stackTrace) {
      if (generation != _repositoryGeneration || emit.isDone) return;
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Loading game schedules', 'page': event.page.toString()}),
      );
      emit(GameScheduleError(e.toString()));
    }
  }

  Future<void> _onRefreshGameSchedules(RefreshGameSchedules event, Emitter<GameScheduleState> emit) async {
    final generation = _repositoryGeneration;
    final activeRepository = repository;
    try {
      final response = await activeRepository.getGameSchedules(page: 1, perPage: 50);
      if (generation != _repositoryGeneration || emit.isDone) return;
      emit(GameScheduleLoaded(schedules: response.data, meta: response.meta, links: response.links));
    } catch (e, stackTrace) {
      if (generation != _repositoryGeneration || emit.isDone) return;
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

    final generation = _repositoryGeneration;
    final activeRepository = repository;
    final currentState = state as GameScheduleLoaded;
    if (currentState.meta.currentPage >= currentState.meta.lastPage) return;

    emit(currentState.copyWith(isLoadingMore: true));

    try {
      final response = await activeRepository.getGameSchedules(
        page: currentState.meta.currentPage + 1,
        perPage: currentState.meta.perPage,
      );
      if (generation != _repositoryGeneration || emit.isDone) return;

      emit(
        GameScheduleLoaded(
          schedules: [...currentState.schedules, ...response.data],
          meta: response.meta,
          links: response.links,
          isLoadingMore: false,
        ),
      );
    } catch (e, stackTrace) {
      if (generation != _repositoryGeneration || emit.isDone) return;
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
