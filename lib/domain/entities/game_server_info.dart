/// Information about a running (or freshly started) game server.
class GameServerInfo {
  final String? id;
  final String? name;
  final String ipAddress;
  final int serverPort;
  final int? maxPlayers;
  final int? currentPlayers;
  final String gameId;
  final String status;
  final String? address;
  final bool requiresJoinLink;
  final String? joinLink;

  const GameServerInfo({
    this.id,
    this.name,
    required this.ipAddress,
    required this.serverPort,
    this.maxPlayers,
    this.currentPlayers,
    required this.gameId,
    required this.status,
    this.address,
    this.requiresJoinLink = false,
    this.joinLink,
  });

  @override
  String toString() =>
      'GameServerInfo(ip: $ipAddress, port: $serverPort, maxPlayers: $maxPlayers, gameId: $gameId, status: $status)';
}
