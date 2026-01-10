import '../../domain/entities/game.dart';
import '../../domain/repositories/game_repository.dart';
import '../datasources/game_datasource.dart';
import '../datasources/api_game_datasource.dart';
import '../services/game_storage_service.dart';

class GameRepositoryImpl implements GameRepository {
  final GameDataSource _dataSource;
  final GameStorageService _storageService;
  final ApiGameDataSource? _apiDataSource;

  GameRepositoryImpl(this._dataSource, this._storageService, {ApiGameDataSource? apiDataSource})
    : _apiDataSource = apiDataSource;

  @override
  Future<List<Game>> getGames() async {
    // Try to fetch from API first, fall back to local datasource
    try {
      if (_apiDataSource != null) {
        print('=== Attempting to fetch games from API ===');
        final games = await _apiDataSource.fetchGames();
        print('=== Successfully fetched ${games.length} games from API ===');
        return await _storageService.loadGamesWithInstallPaths(games);
      } else {
        print('=== No API datasource configured, using local dummy data ===');
      }
    } catch (e, stackTrace) {
      print('=== Failed to fetch games from API, using local data ===');
      print('Error: $e');
      print('StackTrace: $stackTrace');
    }

    // Fallback to local datasource
    print('=== Using local dummy data ===');
    final games = await _dataSource.getGames();
    return await _storageService.loadGamesWithInstallPaths(games);
  }

  @override
  Future<Game?> getGameById(String id) async {
    // Try to fetch from API first, fall back to local datasource
    Game? game;
    try {
      if (_apiDataSource != null) {
        game = await _apiDataSource.fetchGameById(id);
      }
    } catch (e) {
      print('Failed to fetch game from API, using local data: $e');
    }

    game ??= await _dataSource.getGameById(id);
    if (game == null) return null;
    return await _storageService.loadGameWithInstallPath(game);
  }

  @override
  Future<void> addGame(Game game) => _dataSource.addGame(game);

  @override
  Future<void> removeGame(String id) => _dataSource.removeGame(id);

  @override
  Future<void> updateLastPlayed(String id) => _dataSource.updateLastPlayed(id);

  Future<void> saveGameInstallPath(String gameId, String installPath) async {
    await _storageService.saveGameInstallPath(gameId, installPath);
  }

  Future<void> removeGameInstallPath(String gameId) async {
    await _storageService.removeGameInstallPath(gameId);
  }
}
