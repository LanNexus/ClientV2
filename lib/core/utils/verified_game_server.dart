import 'dart:io';

import '../../data/services/reverb_websocket_service.dart';

GameServerInfo parseVerifiedGameServer(
  Map<String, dynamic> data,
  String gameId,
  String serverId,
) {
  final ip = data['ipAddress'];
  final port = data['serverPort'];
  final returnedId = data['serverId'];
  final joinLink = data['joinLink'];
  if (data['verified'] != true ||
      data['gameId'] != gameId ||
      returnedId is! int ||
      returnedId.toString() != serverId ||
      ip is! String ||
      InternetAddress.tryParse(ip) == null ||
      port is! int ||
      port < 1 ||
      port > 65535 ||
      (joinLink != null && (joinLink is! String || joinLink.trim().isEmpty))) {
    throw const FormatException('The selected server connection was invalid.');
  }
  return GameServerInfo(
    id: serverId,
    gameId: gameId,
    ipAddress: ip,
    serverPort: port,
    status: 'running',
    joinLink: joinLink as String?,
  );
}
