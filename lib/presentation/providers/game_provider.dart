import 'dart:async';
import '../../domain/entities/game.dart';
import '../../domain/repositories/game_repository.dart';

class GameProvider {
  final GameRepository _repository;
  final _gamesController = StreamController<List<Game>>.broadcast();
  List<Game> _cachedGames = [];

  GameProvider(this._repository);

  Stream<List<Game>> get games => _gamesController.stream;
  List<Game> get currentGames => _cachedGames;

  Future<void> loadGames() async {
    _cachedGames = await _repository.getGames();
    _gamesController.add(_cachedGames);
  }

  Future<void> launchGame(String id) async {
    await _repository.updateLastPlayed(id);
    await loadGames(); // Refresh the list
  }

  Future<void> removeGame(String id) async {
    await _repository.removeGame(id);
    await loadGames();
  }

  void dispose() {
    _gamesController.close();
  }
}
