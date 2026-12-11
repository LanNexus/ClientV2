import 'package:equatable/equatable.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/entities/game.dart';
import '../../../domain/repositories/game_repository.dart';

abstract class GameEvent extends Equatable {
  const GameEvent();

  @override
  List<Object?> get props => [];
}

class LoadGames extends GameEvent {
  final BuildContext? context;
  final bool silent;

  const LoadGames({this.context, this.silent = false});

  @override
  List<Object?> get props => [context, silent];
}

class LaunchGame extends GameEvent {
  final String gameId;
  final Game? verifiedGame;
  final String? expectedServerId;
  final GameRepository? expectedRepository;

  const LaunchGame(this.gameId, {this.verifiedGame, this.expectedServerId, this.expectedRepository});

  @override
  List<Object?> get props => [gameId, verifiedGame, expectedServerId, expectedRepository];
}

class StopGame extends GameEvent {
  final String gameId;

  const StopGame(this.gameId);

  @override
  List<Object?> get props => [gameId];
}

class AddGame extends GameEvent {
  final Game game;

  const AddGame(this.game);

  @override
  List<Object?> get props => [game];
}

class RemoveGame extends GameEvent {
  final String gameId;

  const RemoveGame(this.gameId);

  @override
  List<Object?> get props => [gameId];
}

class GameUpdatedFromWebSocket extends GameEvent {
  final Game game;

  const GameUpdatedFromWebSocket(this.game);

  @override
  List<Object?> get props => [game];
}

class GameDeletedFromWebSocket extends GameEvent {
  final String gameId;

  const GameDeletedFromWebSocket(this.gameId);

  @override
  List<Object?> get props => [gameId];
}

class ClearGames extends GameEvent {
  const ClearGames();
}

class ShowAllGames extends GameEvent {
  final BuildContext? context;

  const ShowAllGames({this.context});

  @override
  List<Object?> get props => [context];
}
