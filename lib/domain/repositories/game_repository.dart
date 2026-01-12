import '../entities/game.dart';

abstract class GameRepository {
  Future<List<Game>> getGames({bool fetchFromApi = true});
  Future<Game?> getGameById(String id, {bool fetchFromApi = true});
  Future<void> addGame(Game game);
  Future<void> removeGame(String id);
  Future<void> updateLastPlayed(String id);
}
