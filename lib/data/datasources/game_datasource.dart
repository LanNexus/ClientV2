import '../../domain/entities/game.dart';

class GameDataSource {
  // In-memory storage - empty by default, only used as fallback when API is unavailable
  final List<Game> _games = [];

  Future<List<Game>> getGames() async {
    return List.unmodifiable(_games);
  }

  Future<Game?> getGameById(String id) async {
    try {
      return _games.firstWhere((g) => g.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> addGame(Game game) async {
    _games.add(game);
  }

  Future<void> removeGame(String id) async {
    _games.removeWhere((g) => g.id == id);
  }

  Future<void> updateLastPlayed(String id) async {
    final index = _games.indexWhere((g) => g.id == id);
    if (index != -1) {
      _games[index] = _games[index].copyWith(lastPlayed: DateTime.now());
    }
  }
}
