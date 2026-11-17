import 'package:equatable/equatable.dart';
import 'package:material_ui/material_ui.dart';
import '../../../domain/entities/game.dart';
import '../../../data/services/reverb_websocket_service.dart';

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
  final GameServerInfo? serverInfo;
  final bool waitForServer;

  const LaunchGame(this.gameId, {this.serverInfo, this.waitForServer = true});

  @override
  List<Object?> get props => [gameId, serverInfo, waitForServer];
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
