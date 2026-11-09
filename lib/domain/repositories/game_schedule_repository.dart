import '../entities/game_schedule.dart';

abstract class GameScheduleRepository {
  Future<GameSchedulesResponse> getGameSchedules({int page = 1, int perPage = 50});
  void dispose();
}
