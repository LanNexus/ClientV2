import '../../domain/entities/game.dart';
import '../../domain/repositories/game_repository.dart';
import '../datasources/game_datasource.dart';
import '../datasources/api_game_datasource.dart';
import '../services/game_storage_service.dart';

class GameRepositoryImpl implements GameRepository {
  final GameDataSource _dataSource;
  final GameStorageService _storageService;
  final ApiGameDataSource? _apiDataSource;

  // Cache for last successful API response
  List<Game>? _cachedGames;

  GameRepositoryImpl(this._dataSource, this._storageService, {ApiGameDataSource? apiDataSource})
    : _apiDataSource = apiDataSource;

  @override
  Future<List<Game>> getGames({bool fetchFromApi = true}) async {
    // Try to fetch from API first
    try {
      if (_apiDataSource != null && fetchFromApi) {
        print('=== Attempting to fetch games from API ===');
        final games = await _apiDataSource.fetchGames();
        print('=== Successfully fetched ${games.length} games from API ===');
        final gamesWithPaths = await _storageService.loadGamesWithInstallPaths(games);
        // Cache the successful response
        _cachedGames = gamesWithPaths;
        return gamesWithPaths;
      }
    } catch (e) {
      print('=== Failed to fetch games from API ===');
      print('Error: $e');

      // If we have cached games, return those
      if (_cachedGames != null && _cachedGames!.isNotEmpty) {
        print('=== Using cached games from previous successful API call ===');
        return _cachedGames!;
      }

      // No cached games available - throw error to show to user
      print('=== No cached games available ===');
      throw Exception('Unable to reach server. Please check your internet connection.');
    }

    // If fetchFromApi is false, return cached games or throw error
    if (_cachedGames != null && _cachedGames!.isNotEmpty) {
      return _cachedGames!;
    }

    throw Exception('No games available. Please connect to the server.');
  }

  @override
  Future<Game?> getGameById(String id, {bool fetchFromApi = true}) async {
    // Try to fetch from API first
    Game? game;
    try {
      if (_apiDataSource != null && fetchFromApi) {
        game = await _apiDataSource.fetchGameById(id);
        if (game != null) {
          return await _storageService.loadGameWithInstallPath(game);
        }
      }
    } catch (e) {
      print('Failed to fetch game from API: $e');
    }

    // Fallback to cached games
    if (_cachedGames != null) {
      try {
        game = _cachedGames!.firstWhere((g) => g.id == id || g.gameID == id);
        // Load install path from storage even when returning from cache
        return await _storageService.loadGameWithInstallPath(game);
      } catch (_) {
        // Game not found in cache
      }
    }

    return null;
  }

  @override
  Future<void> addGame(Game game) => _dataSource.addGame(game);

  @override
  Future<void> removeGame(String id) => _dataSource.removeGame(id);

  @override
  Future<void> updateLastPlayed(String id) async {
    // Save to local storage
    await _storageService.saveGameLastPlayed(id, DateTime.now());

    // Also update via data source (API) if available
    try {
      await _dataSource.updateLastPlayed(id);
    } catch (e) {
      print('Failed to update lastPlayed via API: $e');
      // Continue even if API update fails - local storage was updated
    }
  }

  Future<void> saveGameInstallPath(String gameId, String installPath) async {
    await _storageService.saveGameInstallPath(gameId, installPath);
  }

  Future<void> removeGameInstallPath(String gameId) async {
    await _storageService.removeGameInstallPath(gameId);
  }
}
