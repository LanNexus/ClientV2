import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/domain/entities/game_schedule.dart';
import 'package:lannexus/domain/repositories/game_schedule_repository.dart';
import 'package:lannexus/presentation/bloc/game_schedule/game_schedule_bloc.dart';
import 'package:lannexus/presentation/bloc/game_schedule/game_schedule_event.dart';
import 'package:lannexus/presentation/bloc/game_schedule/game_schedule_state.dart';

class _ScheduleRepository implements GameScheduleRepository {
  int requests = 0;

  @override
  Future<GameSchedulesResponse> getGameSchedules({int page = 1, int perPage = 50}) async {
    requests++;
    return GameSchedulesResponse(
      data: const [],
      links: const PaginationLinks(),
      meta: PaginationMeta(currentPage: page, lastPage: page, perPage: perPage, total: 0),
    );
  }

  @override
  void dispose() {}
}

Future<void> _until(bool Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting for schedule refresh');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('refreshes schedules from REST after a live WebSocket update', () async {
    final updates = StreamController<void>.broadcast();
    final repository = _ScheduleRepository();
    final bloc = GameScheduleBloc(repository, liveUpdates: updates.stream);
    var loadedStates = 0;
    final subscription = bloc.stream.listen((state) {
      if (state is GameScheduleLoaded) loadedStates++;
    });
    addTearDown(() async {
      await subscription.cancel();
      await bloc.close();
      await updates.close();
    });

    bloc.add(const LoadGameSchedules());
    await _until(() => repository.requests == 1 && loadedStates == 1);
    updates.add(null);
    await _until(() => repository.requests == 2 && loadedStates == 2);
    expect(repository.requests, 2);
  });
}
