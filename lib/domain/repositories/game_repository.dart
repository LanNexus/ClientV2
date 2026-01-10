import '../entities/game.dart';

abstract class GameRepository {
  Future<List<Game>> getGames();
  Future<Game?> getGameById(String id);
  Future<void> addGame(Game game);
  Future<void> removeGame(String id);
  Future<void> updateLastPlayed(String id);
}
