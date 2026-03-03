import 'package:equatable/equatable.dart';
import '../../../domain/entities/game.dart';

abstract class GameState extends Equatable {
  const GameState();

  @override
  List<Object?> get props => [];
}

class GameInitial extends GameState {
  const GameInitial();
}

class GameLoading extends GameState {
  const GameLoading();
}

class GameLoaded extends GameState {
  final List<Game> games;
  final int hiddenGamesCount;

  const GameLoaded(this.games, {this.hiddenGamesCount = 0});

  @override
  List<Object?> get props => [games, hiddenGamesCount];
}

class GameError extends GameState {
  final String message;

  const GameError(this.message);

  @override
  List<Object?> get props => [message];
}

class GameLaunching extends GameState {
  final String gameId;

  const GameLaunching(this.gameId);

  @override
  List<Object?> get props => [gameId];
}
