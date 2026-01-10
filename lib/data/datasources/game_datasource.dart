import '../../domain/entities/game.dart';

class GameDataSource {
  // In-memory storage for now - can be replaced with local database or API
  final List<Game> _games = [
    Game(
      id: '1',
      name: 'Minecraft',
      imagePath: null,
      description: 'Build and explore infinite worlds',
      lastPlayed: DateTime.now().subtract(const Duration(hours: 2)),
      playersOnline: ['Alex', 'Steve', 'Herobrine'],
    ),
    Game(
      id: '2',
      name: 'Counter-Strike 2',
      imagePath: null,
      description: 'Tactical shooter',
      lastPlayed: DateTime.now().subtract(const Duration(days: 1)),
      playersOnline: ['Player1', 'Player2'],
    ),
    Game(
      id: '3',
      name: 'Terraria',
      imagePath: null,
      description: '2D sandbox adventure',
      lastPlayed: DateTime.now().subtract(const Duration(days: 3)),
      playersOnline: ['Guide'],
    ),
    Game(
      id: '4',
      name: 'Valheim',
      imagePath: null,
      description: 'Viking survival game',
      lastPlayed: null,
      playersOnline: [],
    ),
    Game(
      id: '5',
      name: 'Stardew Valley',
      imagePath: null,
      description: 'Farming simulation RPG',
      lastPlayed: DateTime.now().subtract(const Duration(days: 7)),
      playersOnline: ['Farmer Joe'],
    ),
    Game(
      id: '6',
      name: 'Left 4 Dead 2',
      imagePath: null,
      description: 'Co-op zombie shooter',
      lastPlayed: null,
      playersOnline: [],
    ),
  ];

  Future<List<Game>> getGames() async {
    // Simulate network delay
    await Future.delayed(const Duration(milliseconds: 300));
    return List.unmodifiable(_games);
  }

  Future<Game?> getGameById(String id) async {
    await Future.delayed(const Duration(milliseconds: 100));
    try {
      return _games.firstWhere((g) => g.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> addGame(Game game) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _games.add(game);
  }

  Future<void> removeGame(String id) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _games.removeWhere((g) => g.id == id);
  }

  Future<void> updateLastPlayed(String id) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final index = _games.indexWhere((g) => g.id == id);
    if (index != -1) {
      _games[index] = _games[index].copyWith(lastPlayed: DateTime.now());
    }
  }
}
