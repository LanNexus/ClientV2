import '../../domain/entities/game_schedule.dart';
import '../../domain/repositories/game_schedule_repository.dart';
import '../datasources/game_schedule_datasource.dart';

class GameScheduleRepositoryImpl implements GameScheduleRepository {
  final GameScheduleDataSource dataSource;

  GameScheduleRepositoryImpl(this.dataSource);

  @override
  Future<GameSchedulesResponse> getGameSchedules({int page = 1, int perPage = 50}) async {
    return await dataSource.fetchGameSchedules(page: page, perPage: perPage);
  }

  @override
  void dispose() => dataSource.dispose();
}
