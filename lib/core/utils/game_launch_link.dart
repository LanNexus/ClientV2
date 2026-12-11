class GameLaunchLink {
  final String gameId;
  final String serverId;
  final String? gameServerId;

  const GameLaunchLink(this.gameId, this.serverId, {this.gameServerId});

  static GameLaunchLink? parse(String value) {
    final link = Uri.tryParse(value);
    if (link == null ||
        link.scheme != 'lannexus' ||
        (link.host != 'play' && link.host != 'join') ||
        link.path.isNotEmpty ||
        link.hasFragment ||
        link.userInfo.isNotEmpty ||
        link.hasPort ||
        link.queryParametersAll.length != (link.host == 'join' ? 3 : 2) ||
        link.queryParametersAll['game']?.length != 1 ||
        link.queryParametersAll['server']?.length != 1 ||
        (link.host == 'join' &&
            link.queryParametersAll['gameServer']?.length != 1)) {
      return null;
    }

    final gameId = link.queryParameters['game']!;
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(gameId)) return null;
    final serverId = link.queryParameters['server']!;
    if (!RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(serverId)) {
      return null;
    }
    final gameServerId = link.queryParameters['gameServer'];
    if (link.host == 'join') {
      if (gameServerId == null ||
          !RegExp(r'^[1-9][0-9]{0,15}$').hasMatch(gameServerId))
        return null;
      final parsedId = int.tryParse(gameServerId);
      if (parsedId == null || parsedId > 9007199254740991) return null;
    }
    return GameLaunchLink(
      gameId,
      serverId.toLowerCase(),
      gameServerId: gameServerId,
    );
  }
}
