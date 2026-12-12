class GameLaunchLink {
  final String gameId;
  final String serverId;
  final String? gameServerId;

  const GameLaunchLink(this.gameId, this.serverId, {this.gameServerId});

  String? toDiscordJoinSecret() {
    if (gameServerId == null) return null;
    final link = Uri(
      scheme: 'lannexus',
      host: 'join',
      queryParameters: {
        'game': gameId,
        'server': serverId,
        'gameServer': gameServerId!,
      },
    ).toString();
    final validated = parse(link);
    if (validated == null) return null;
    final gameHex = validated.gameId.codeUnits
        .map((unit) => unit.toRadixString(16).padLeft(2, '0'))
        .join();
    final serverNumber = validated.gameServerId!;
    final secret =
        '2${validated.serverId.replaceAll('-', '')}'
        '${serverNumber.length.toString().padLeft(2, '0')}$serverNumber$gameHex';
    return secret.length <= 128 ? secret : null;
  }

  static GameLaunchLink? fromDiscordJoinSecret(String secret) {
    if (secret.length > 128 ||
        !RegExp(r'^2[0-9a-f]{32}[0-9]{2}[0-9a-f]+$').hasMatch(secret)) {
      return null;
    }
    final serverHex = secret.substring(1, 33);
    final numberLength = int.parse(secret.substring(33, 35));
    if (numberLength < 1 ||
        numberLength > 16 ||
        secret.length < 35 + numberLength + 2)
      return null;
    final number = secret.substring(35, 35 + numberLength);
    final gameHex = secret.substring(35 + numberLength);
    if (!RegExp(r'^[0-9]+$').hasMatch(number) || gameHex.length.isOdd)
      return null;
    final game = String.fromCharCodes([
      for (var index = 0; index < gameHex.length; index += 2)
        int.parse(gameHex.substring(index, index + 2), radix: 16),
    ]);
    final server =
        '${serverHex.substring(0, 8)}-${serverHex.substring(8, 12)}-'
        '${serverHex.substring(12, 16)}-${serverHex.substring(16, 20)}-${serverHex.substring(20)}';
    return parse(
      Uri(
        scheme: 'lannexus',
        host: 'join',
        queryParameters: {'game': game, 'server': server, 'gameServer': number},
      ).toString(),
    );
  }

  String toJoinUri() => Uri(
    scheme: 'lannexus',
    host: 'join',
    queryParameters: {
      'game': gameId,
      'server': serverId,
      'gameServer': gameServerId!,
    },
  ).toString();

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
