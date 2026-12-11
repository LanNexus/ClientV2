enum GameLaunchFailure { disconnected, changed, notFound, unavailable }

class GameLaunchCheck<T> {
  final T? game;
  final GameLaunchFailure? failure;

  const GameLaunchCheck({this.game, this.failure});
}

Future<GameLaunchCheck<T>> checkGameLaunch<T>({
  required bool Function() connected,
  required Future<T?> Function() lookup,
}) async {
  if (!connected()) {
    return const GameLaunchCheck(failure: GameLaunchFailure.disconnected);
  }
  try {
    final game = await lookup();
    if (!connected()) {
      return const GameLaunchCheck(failure: GameLaunchFailure.changed);
    }
    if (game == null) {
      return const GameLaunchCheck(failure: GameLaunchFailure.notFound);
    }
    return GameLaunchCheck(game: game);
  } catch (_) {
    return GameLaunchCheck(
      failure: connected()
          ? GameLaunchFailure.unavailable
          : GameLaunchFailure.changed,
    );
  }
}