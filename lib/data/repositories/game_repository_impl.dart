import 'dart:async';

import '../../domain/entities/game.dart';
import '../../domain/entities/game_server_info.dart';
import '../../domain/repositories/game_repository.dart';
import '../datasources/game_datasource.dart';
import '../datasources/api_game_datasource.dart';
import '../services/game_storage_service.dart';
import '../services/image_cache_service.dart';
import '../datasources/local_storage_datasource.dart';

import 'package:shared_preferences/shared_preferences.dart';

class GameRepositoryImpl implements GameRepository {
  final GameDataSource _dataSource;
  final GameStorageService _storageService;
  final ApiGameDataSource? _apiDataSource;
  final ImageCacheService _imageCacheService;

  // Cache for last successful API response
  List<Game>? _cachedGames;
  bool _isCachingImages = false;
  bool _disposed = false;
  String? _lastImageCacheSignature;
  LocalStorageDataSource? _localStorage;

  GameRepositoryImpl(
    this._dataSource,
    this._storageService,
    this._imageCacheService, {
    this._apiDataSource,
  });

  /// Check if we're in offline mode (no API datasource available)
  bool get isOfflineMode => _apiDataSource == null;

  /// Expose API datasource for WebSocket subscriptions (if available)
  ApiGameDataSource? get apiDataSource => _apiDataSource;

  Future<List<GameServerInfo>> getGameServers(String gameId) async {
    if (_apiDataSource == null) return const [];
    return _apiDataSource.fetchGameServers(gameId);
  }

  String? get _currentServerKey => _apiDataSource?.baseUrl;

  Future<bool> _isOfflineCacheValid() async {
    if (_apiDataSource == null) return true;
    await _initializeLocalStorage();
    final cachedServerKey = await _localStorage!.getCachedServerKey();
    if (cachedServerKey == null || cachedServerKey.isEmpty) {
      return false;
    }
    return cachedServerKey == _currentServerKey;
  }

  Future<void> _initializeLocalStorage() async {
    if (_localStorage == null) {
      final prefs = await SharedPreferences.getInstance();
      _localStorage = LocalStorageDataSource(prefs);
    }
  }

  @override
  Future<List<Game>> getGames({
    bool fetchFromApi = true,
    bool offlineMode = false,
    bool installedOnly = false,
  }) async {
    // Automatically use offline mode if no API datasource is configured
    final shouldUseOfflineMode = offlineMode || _apiDataSource == null;

    // In offline mode, load from local cache
    if (shouldUseOfflineMode) {
      return await _getOfflineGames(
        installedOnly: installedOnly,
        allowDifferentServer: true,
      );
    }

    // Try to fetch from API first
    try {
      if (fetchFromApi) {
        print('=== Attempting to fetch games from API ===');
        final games = await _apiDataSource.fetchGames();
        print('=== Successfully fetched ${games.length} games from API ===');

        // Load install paths and last played
        final gamesWithPaths = await _storageService.loadGamesWithInstallPaths(
          games,
        );
        if (_disposed) return gamesWithPaths;

        // Save to local storage for offline mode
        await _saveCachedGames(gamesWithPaths);

        // Cache the successful response
        _cachedGames = gamesWithPaths;

        // Cache images in background so UI loading is not blocked.
        final imageSignature = _buildImageCacheSignature(gamesWithPaths);
        if (!_isCachingImages && imageSignature != _lastImageCacheSignature) {
          _isCachingImages = true;
          _lastImageCacheSignature = imageSignature;
          unawaited(
            _cacheGameImages(gamesWithPaths)
                .then((gamesWithCachedImages) async {
                  if (_disposed || !identical(_cachedGames, gamesWithPaths))
                    return;
                  _cachedGames = gamesWithCachedImages;
                  await _saveCachedGames(gamesWithCachedImages);
                })
                .catchError((error) {
                  print('=== Background image caching failed ===');
                  print('Error: $error');
                })
                .whenComplete(() {
                  _isCachingImages = false;
                }),
          );
        }

        // Filter by installed if needed
        if (installedOnly) {
          return gamesWithPaths
              .where(
                (game) =>
                    game.installPath != null && game.installPath!.isNotEmpty,
              )
              .toList();
        }

        return gamesWithPaths;
      }
    } catch (e) {
      if (e is ApiHttpException && e.statusCode == 404) {
        print('=== API returned 404 (no games found) ===');
        return [];
      }

      print('=== Failed to fetch games from API ===');
      print('Error: $e');

      // If we have in-memory cached games, return those
      if (_cachedGames != null && _cachedGames!.isNotEmpty) {
        print(
          '=== Using in-memory cached games from previous successful API call ===',
        );
        if (installedOnly) {
          return _cachedGames!
              .where(
                (game) =>
                    game.installPath != null && game.installPath!.isNotEmpty,
              )
              .toList();
        }
        return _cachedGames!;
      }

      // Try to load from local storage
      final offlineGames = await _getOfflineGames(installedOnly: installedOnly);
      if (offlineGames.isNotEmpty) {
        print('=== Using offline cached games ===');
        return offlineGames;
      }

      // No cached games available - throw error to show to user
      print('=== No cached games available ===');
      throw Exception(
        'Unable to reach server. Please check your internet connection.',
      );
    }

    // If fetchFromApi is false, return cached games or throw error
    if (_cachedGames != null && _cachedGames!.isNotEmpty) {
      if (installedOnly) {
        return _cachedGames!
            .where(
              (game) =>
                  game.installPath != null && game.installPath!.isNotEmpty,
            )
            .toList();
      }
      return _cachedGames!;
    }

    throw Exception('No games available. Please connect to the server.');
  }

  /// Get games from offline cache
  Future<List<Game>> _getOfflineGames({
    bool installedOnly = false,
    bool allowDifferentServer = false,
  }) async {
    await _initializeLocalStorage();

    if (!allowDifferentServer && _apiDataSource != null) {
      final cacheValid = await _isOfflineCacheValid();
      if (!cacheValid) {
        print(
          '=== Skipping offline cache (server mismatch or missing key) ===',
        );
        return [];
      }
    }

    final cachedGameMaps = await _localStorage!.getCachedGames();
    if (cachedGameMaps.isEmpty) {
      return [];
    }

    final games = cachedGameMaps.map((json) => _gameFromJson(json)).toList();

    // Filter by installed if needed
    if (installedOnly) {
      return games
          .where(
            (game) => game.installPath != null && game.installPath!.isNotEmpty,
          )
          .toList();
    }

    return games;
  }

  /// Save games to local storage cache
  Future<void> _saveCachedGames(List<Game> games) async {
    await _initializeLocalStorage();

    final gameMaps = games.map((game) => _gameToJson(game)).toList();
    await _localStorage!.saveCachedGames(gameMaps);
    if (_currentServerKey != null) {
      await _localStorage!.saveCachedServerKey(_currentServerKey!);
    }
  }

  /// Cache all images for a list of games
  Future<List<Game>> _cacheGameImages(List<Game> games) async {
    final updatedGames = <Game>[];

    for (final game in games) {
      final imageUrls = <String>[];

      // Collect all image URLs
      if (game.icon != null) imageUrls.add(game.icon!);
      if (game.logo != null) imageUrls.add(game.logo!);
      if (game.headerImage != null) imageUrls.add(game.headerImage!);
      if (game.imageCard != null) imageUrls.add(game.imageCard!);
      if (game.heroImage != null) imageUrls.add(game.heroImage!);

      // Cache images and get local paths
      final cachedPaths = await _imageCacheService.cacheImages(imageUrls);

      // Update game with cached paths
      updatedGames.add(
        game.copyWith(
          cachedIconPath: game.icon != null ? cachedPaths[game.icon] : null,
          cachedLogoPath: game.logo != null ? cachedPaths[game.logo] : null,
          cachedHeaderImagePath: game.headerImage != null
              ? cachedPaths[game.headerImage]
              : null,
          cachedImageCardPath: game.imageCard != null
              ? cachedPaths[game.imageCard]
              : null,
          cachedHeroImagePath: game.heroImage != null
              ? cachedPaths[game.heroImage]
              : null,
        ),
      );
    }

    return updatedGames;
  }

  String _buildImageCacheSignature(List<Game> games) {
    final entries = <String>[];
    for (final game in games) {
      entries.add(game.id);
      if (game.icon != null) entries.add(game.icon!);
      if (game.logo != null) entries.add(game.logo!);
      if (game.headerImage != null) entries.add(game.headerImage!);
      if (game.imageCard != null) entries.add(game.imageCard!);
      if (game.heroImage != null) entries.add(game.heroImage!);
    }
    return entries.join('|');
  }

  /// Convert Game to JSON
  Map<String, dynamic> _gameToJson(Game game) {
    return {
      'id': game.id,
      'game_id': game.gameID,
      'name': game.name,
      'imagePath': game.imagePath,
      'description': game.description,
      'lastPlayed': game.lastPlayed?.toIso8601String(),
      'playersOnline': game.playersOnline,
      'installPath': game.installPath,
      'icon': game.icon,
      'logo': game.logo,
      'headerImage': game.headerImage,
      'imageCard': game.imageCard,
      'heroImage': game.heroImage,
      'archives': game.archives,
      'type': game.type,
      'installScript': game.installScript,
      'uninstallScript': game.uninstallScript,
      'playScript': game.playScript,
      'joinScript': game.joinScript,
      'launchOptions': game.launchOptions,
      'stopScript': game.stopScript,
      'needKeys': game.needKeys,
      'executable': game.executable,
      'executables': game.executables,
      'status': game.status,
      'cachedIconPath': game.cachedIconPath,
      'cachedLogoPath': game.cachedLogoPath,
      'cachedHeaderImagePath': game.cachedHeaderImagePath,
      'cachedImageCardPath': game.cachedImageCardPath,
      'cachedHeroImagePath': game.cachedHeroImagePath,
    };
  }

  /// Convert JSON to Game
  Game _gameFromJson(Map<String, dynamic> json) {
    return Game(
      id: json['id']?.toString() ?? '',
      gameID: json['game_id']?.toString(),
      name: json['name']?.toString() ?? 'Unnamed Game',
      imagePath: json['imagePath']?.toString(),
      description: json['description']?.toString(),
      lastPlayed: json['lastPlayed'] != null
          ? DateTime.tryParse(json['lastPlayed'])
          : null,
      playersOnline:
          (json['playersOnline'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      installPath: json['installPath']?.toString(),
      icon: json['icon']?.toString(),
      logo: json['logo']?.toString(),
      headerImage: json['headerImage']?.toString(),
      imageCard: json['imageCard']?.toString(),
      heroImage: json['heroImage']?.toString(),
      archives: json['archives']?.toString(),
      type: json['type']?.toString(),
      installScript: json['installScript']?.toString(),
      uninstallScript: json['uninstallScript']?.toString(),
      playScript: json['playScript']?.toString(),
      joinScript: json['joinScript']?.toString(),
      launchOptions: json['launchOptions']?.toString(),
      stopScript: json['stopScript']?.toString(),
      needKeys: json['needKeys'] as bool?,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      status: json['status']?.toString(),
      cachedIconPath: json['cachedIconPath']?.toString(),
      cachedLogoPath: json['cachedLogoPath']?.toString(),
      cachedHeaderImagePath: json['cachedHeaderImagePath']?.toString(),
      cachedImageCardPath: json['cachedImageCardPath']?.toString(),
      cachedHeroImagePath: json['cachedHeroImagePath']?.toString(),
    );
  }

  @override
  Future<Game?> getGameById(String id, {bool fetchFromApi = true}) async {
    // Try to fetch from API first (if available)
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

    // Fallback to in-memory cached games
    if (_cachedGames != null) {
      try {
        game = _cachedGames!.firstWhere((g) => g.id == id || g.gameID == id);
        // Load install path from storage even when returning from cache
        return await _storageService.loadGameWithInstallPath(game);
      } catch (_) {
        // Game not found in in-memory cache, try local storage
      }
    }

    // Last resort: Check local storage cache (for offline mode)
    try {
      if (_apiDataSource != null) {
        final cacheValid = await _isOfflineCacheValid();
        if (!cacheValid) {
          return null;
        }
      }
      await _initializeLocalStorage();
      final cachedGameMaps = await _localStorage!.getCachedGames();
      for (final gameMap in cachedGameMaps) {
        final cachedGame = _gameFromJson(gameMap);
        if (cachedGame.id == id || cachedGame.gameID == id) {
          // Load install path from storage
          return await _storageService.loadGameWithInstallPath(cachedGame);
        }
      }
    } catch (e) {
      print('Failed to fetch game from local storage: $e');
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

  /// Dispose of resources (clean up API datasource and WebSocket)
  void dispose() {
    _disposed = true;
    _apiDataSource?.dispose();
  }
}
