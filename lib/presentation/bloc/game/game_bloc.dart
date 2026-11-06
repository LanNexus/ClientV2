import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../../domain/entities/game.dart';
import '../../../domain/repositories/game_repository.dart';
import '../../../data/repositories/game_repository_impl.dart';
import '../../../data/services/game_launcher_service.dart';
import '../../../data/services/app_settings_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../widgets/cached_network_image.dart';
import 'game_event.dart';
import 'game_state.dart';

class GameBloc extends Bloc<GameEvent, GameState> {
  static const int _maxPrecacheGames = 12;
  static const int _maxHeroPrecacheGames = 4;

  GameRepository repository;
  final GameLauncherService? launcherService;
  final AppSettingsService _settingsService = AppSettingsService();

  GameBloc(this.repository, {this.launcherService}) : super(const GameInitial()) {
    on<LoadGames>(_onLoadGames);
    on<LaunchGame>(_onLaunchGame);
    on<StopGame>(_onStopGame);
    on<AddGame>(_onAddGame);
    on<RemoveGame>(_onRemoveGame);
    on<ClearGames>(_onClearGames);
    on<ShowAllGames>(_onShowAllGames);
  }

  /// Update the repository (used when server changes)
  void updateRepository(GameRepository newRepository) {
    if (repository is GameRepositoryImpl) {
      final oldRepository = repository as GameRepositoryImpl;
      oldRepository.apiDataSource?.dispose();
    }

    repository = newRepository;
  }

  /// Sort games alphabetically by name (case-insensitive, handles numbers)
  List<Game> _sortGames(List<Game> games) {
    final sortedGames = List<Game>.from(games);
    sortedGames.sort((a, b) {
      final nameA = a.name.toLowerCase();
      final nameB = b.name.toLowerCase();
      return nameA.compareTo(nameB);
    });
    return sortedGames;
  }

  Future<void> _precacheGameImages(List<Game> games, BuildContext? context) async {
    if (context == null || !context.mounted) return;

    final visibleGames = games.take(_maxPrecacheGames).toList();
    for (int index = 0; index < visibleGames.length; index++) {
      if (!context.mounted) return;
      final game = visibleGames[index];
      try {
        // Cache only the most visible assets first.
        if (game.imagePath != null && game.imagePath!.startsWith('http')) {
          await precacheImage(
            CachedNetworkImageProvider(
              networkUrl: game.imagePath,
              cachedPath: game.cachedHeaderImagePath ?? game.cachedImageCardPath,
            ),
            context,
          );
        }

        if (!context.mounted) return;
        if (index < _maxHeroPrecacheGames && game.heroImage != null && game.heroImage!.startsWith('http')) {
          await precacheImage(
            CachedNetworkImageProvider(networkUrl: game.heroImage, cachedPath: game.cachedHeroImagePath),
            context,
          );
        }
      } catch (e, stackTrace) {
        // Silently ignore caching errors but log to Sentry
        await Sentry.captureException(
          e,
          stackTrace: stackTrace,
          hint: Hint.withMap({'context': 'Image precaching', 'game': game.name}),
        );
      }
    }
  }

  Future<void> _onLoadGames(LoadGames event, Emitter<GameState> emit) async {
    final shouldShowLoading = !(event.silent && state is GameLoaded);
    if (shouldShowLoading) {
      emit(const GameLoading());
    }
    try {
      // Read settings
      final showInstalledOnly = await _settingsService.getShowInstalledOnly();

      // Check if we're in offline mode (no API datasource = offline)
      final isOffline = (repository as GameRepositoryImpl).isOfflineMode;

      // Force installedOnly=true in offline mode, otherwise use user setting
      final shouldFilterInstalled = isOffline || showInstalledOnly;

      // Always fetch all games from API, then filter in memory so we can report hidden count
      final allGames = await repository.getGames(fetchFromApi: true, offlineMode: false, installedOnly: false);
      final sortedAll = _sortGames(allGames);

      List<Game> displayGames;
      int hiddenCount = 0;
      if (shouldFilterInstalled) {
        displayGames = sortedAll.where((g) => g.installPath != null && g.installPath!.isNotEmpty).toList();
        hiddenCount = sortedAll.length - displayGames.length;
      } else {
        displayGames = sortedAll;
      }

      emit(GameLoaded(displayGames, hiddenGamesCount: hiddenCount));
      // Precache images after emitting loaded state
      if (event.context != null) {
        _precacheGameImages(displayGames, event.context);
      }
    } catch (e, stackTrace) {
      await Sentry.captureException(e, stackTrace: stackTrace, hint: Hint.withMap({'context': 'Loading games'}));
      if (shouldShowLoading || state is! GameLoaded) {
        emit(GameError(e.toString()));
      }
    }
  }

  Future<void> _onShowAllGames(ShowAllGames event, Emitter<GameState> emit) async {
    await _settingsService.setShowInstalledOnly(false);
    add(LoadGames(context: event.context));
  }

  Future<void> _onClearGames(ClearGames event, Emitter<GameState> emit) async {
    emit(const GameInitial());
  }

  @override
  Future<void> close() {
    return super.close();
  }

  Future<void> _onLaunchGame(LaunchGame event, Emitter<GameState> emit) async {
    // Preserve current game list for restoring after error
    List<Game>? currentGames;
    if (state is GameLoaded) {
      currentGames = (state as GameLoaded).games;
    }

    try {
      // Prefer the game already in the current state — it came straight from
      // the API response and has all fields (including gameServerId) intact.
      // Only fall back to repository.getGameById when the game isn't in state,
      // so we still pick up the locally-stored installPath via the service.
      Game? game;
      if (state is GameLoaded) {
        try {
          game = (state as GameLoaded).games.firstWhere((g) => g.id == event.gameId || g.gameID == event.gameId);
        } catch (_) {
          game = null;
        }
      }
      game ??= await repository.getGameById(event.gameId, fetchFromApi: false);

      if (game == null) {
        emit(GameError('Game not found: ${event.gameId}'));
        // Restore previous state after brief delay to allow listener to trigger
        if (currentGames != null) {
          await Future.delayed(const Duration(milliseconds: 100));
          emit(GameLoaded(currentGames));
        }
        return;
      }

      // Launch the game using the launcher service if available
      if (launcherService != null) {
        try {
          await launcherService!.launchGame(game);
          AppLogger.debug('Successfully launched game: ${game.name}');

          // Check if there was an error during launch (from JavaScript)
          final error = launcherService!.getLastError();
          if (error != null) {
            emit(GameError('Failed to launch ${game.name}: $error'));
            // Restore previous state after brief delay to allow listener to trigger
            if (currentGames != null) {
              await Future.delayed(const Duration(milliseconds: 100));
              emit(GameLoaded(currentGames));
            }
            return;
          }
        } catch (e, stackTrace) {
          // Extract clean error message
          final errorMsg = e.toString().replaceFirst('Exception: ', '');
          await Sentry.captureException(
            e,
            stackTrace: stackTrace,
            hint: Hint.withMap({'context': 'Launching game', 'game': game.name}),
          );
          emit(GameError('Failed to launch ${game.name}: $errorMsg'));
          // Restore previous state after brief delay to allow listener to trigger
          if (currentGames != null) {
            await Future.delayed(const Duration(milliseconds: 100));
            emit(GameLoaded(currentGames));
          }
          return;
        }
      } else {
        AppLogger.debug('Warning: No launcher service available, cannot launch game');
        emit(GameError('Launcher service not available'));
        // Restore previous state after brief delay to allow listener to trigger
        if (currentGames != null) {
          await Future.delayed(const Duration(milliseconds: 100));
          emit(GameLoaded(currentGames));
        }
        return;
      }

      // Update last played
      await repository.updateLastPlayed(event.gameId);

      // Reload games from state, only updating lastPlayed locally
      if (state is GameLoaded) {
        final currentGames = (state as GameLoaded).games;
        final updatedGames = currentGames.map((g) {
          if (g.id == event.gameId || g.gameID == event.gameId) {
            return g.copyWith(lastPlayed: DateTime.now());
          }
          return g;
        }).toList();
        final sortedGames = _sortGames(updatedGames);
        emit(GameLoaded(sortedGames));
      }
    } catch (e, stackTrace) {
      AppLogger.debug('Error launching game: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'General game launch error', 'gameId': event.gameId}),
      );
      emit(GameError('Failed to launch game: $e'));
      // Restore previous state after brief delay to allow listener to trigger
      if (currentGames != null) {
        await Future.delayed(const Duration(milliseconds: 100));
        emit(GameLoaded(currentGames));
      }
    }
  }

  Future<void> _onStopGame(StopGame event, Emitter<GameState> emit) async {
    try {
      Game? game;
      if (state is GameLoaded) {
        final currentGames = (state as GameLoaded).games;
        for (final g in currentGames) {
          if (g.id == event.gameId || g.gameID == event.gameId) {
            game = g;
            break;
          }
        }
      }

      if (game == null) {
        try {
          game = await repository.getGameById(event.gameId, fetchFromApi: false);
        } catch (_) {
          game = null;
        }
      }

      if (game == null) {
        try {
          game = await repository.getGameById(event.gameId, fetchFromApi: true);
        } catch (_) {
          game = null;
        }
      }

      // Stop the game using the session tracker if available
      if (launcherService?.sessionTracker != null) {
        await launcherService!.sessionTracker!.stopTrackingGame(event.gameId, killProcess: true);
        AppLogger.debug('Successfully stopped game: ${event.gameId}');
      } else {
        AppLogger.debug('Warning: No session tracker available, cannot stop game');
      }

      // Stop script is executed by session tracker when the process ends.
    } catch (e, stackTrace) {
      AppLogger.debug('Error stopping game: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Stopping game', 'gameId': event.gameId}),
      );
      emit(GameError('Failed to stop game: $e'));
    }
  }

  Future<void> _onAddGame(AddGame event, Emitter<GameState> emit) async {
    try {
      await repository.addGame(event.game);
      final games = await repository.getGames();
      final sortedGames = _sortGames(games);
      emit(GameLoaded(sortedGames));
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Adding game', 'game': event.game.name}),
      );
      emit(GameError(e.toString()));
    }
  }

  Future<void> _onRemoveGame(RemoveGame event, Emitter<GameState> emit) async {
    try {
      await repository.removeGame(event.gameId);
      final games = await repository.getGames();
      final sortedGames = _sortGames(games);
      emit(GameLoaded(sortedGames));
    } catch (e, stackTrace) {
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Removing game', 'gameId': event.gameId}),
      );
      emit(GameError(e.toString()));
    }
  }
}
