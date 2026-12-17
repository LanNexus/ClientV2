import 'package:dart_discord_presence/dart_discord_presence.dart';
import 'package:dart_discord_presence/src/ipc/discord_ipc_client.dart';
import 'package:dart_discord_presence/src/ipc/ipc_connection.dart';
import 'package:dart_discord_presence/src/ipc/ipc_frame.dart';
import 'package:flutter/foundation.dart';

class DesktopDiscordClient extends DiscordRPC {
  static String? lastActivityAcknowledgement;
  static String? lastActivityRequest;

  final _ipc = DiscordIpcClient(
    connectionFactory: () => _DesktopDiscordConnection(IpcConnection()),
  );

  @override
  bool get isConnected => _ipc.isConnected;

  @override
  Stream<DiscordJoinGameEvent> get onJoinGame => _ipc.events
      .where((event) => event is DiscordJoinGameEvent)
      .cast<DiscordJoinGameEvent>();

  @override
  Stream<DiscordErrorEvent> get onError => _ipc.events
      .where((event) => event is DiscordErrorEvent)
      .cast<DiscordErrorEvent>();

  @override
  Stream<DiscordJoinRequestEvent> get onJoinRequest => _ipc.events
      .where((event) => event is DiscordJoinRequestEvent)
      .cast<DiscordJoinRequestEvent>();

  @override
  Future<void> respondToJoinRequest(String userId, JoinRequestReply reply) =>
      _ipc.respondToJoinRequest(userId, reply);

  @override
  Future<void> initialize(String applicationId) => _ipc.connect(applicationId);

  @override
  Future<void> setPresence(DiscordPresence presence) =>
      _ipc.setPresence(presence);

  @override
  Future<void> clearPresence() => _ipc.clearPresence();

  @override
  Future<void> dispose() async {
    await _ipc.dispose();
    await super.dispose();
  }
}

class _DesktopDiscordConnection implements IpcConnection {
  _DesktopDiscordConnection(this.connection);

  final IpcConnection connection;

  @override
  bool get isOpen => connection.isOpen;

  @override
  Future<void> open() => connection.open();

  @override
  Future<void> close() => connection.close();

  @override
  Stream<IpcFrame> get frames => connection.frames.map((frame) {
    if (frame.opcode == DiscordOpcode.frame) {
      final response = frame.jsonPayload;
      if (response['evt'] == 'ERROR') {
        final error = response['data'];
        final summary =
            'Discord join: RPC command ${response['cmd']} rejected; '
            'code=${error is Map ? error['code'] : 'unknown'}; '
            'message=${error is Map ? error['message'] : 'unknown'}';
        DesktopDiscordClient.lastActivityAcknowledgement = summary;
        debugPrint(summary);
      }
      if (response['cmd'] == 'SET_ACTIVITY' && response['evt'] != 'ERROR') {
        final data = response['data'];
        final activity = data is Map && data['activity'] is Map
            ? data['activity']
            : data;
        if (activity is Map) {
          final summary =
              'Discord join: activity acknowledged; nonce=${response['nonce']}; '
              'flags=${activity['flags']}; '
              'platforms=${activity['supported_platforms']}; '
              'party=${activity['party'] != null}; '
              'response fields=${data is Map ? data.keys.join(',') : 'none'}; '
              'metadata fields=${activity['metadata'] is Map ? (activity['metadata'] as Map).keys.join(',') : 'none'}';
          DesktopDiscordClient.lastActivityAcknowledgement = summary;
          debugPrint(summary);
        }
      }
    }
    return frame;
  });

  @override
  Future<void> sendFrame(IpcFrame frame) {
    if (frame.opcode == DiscordOpcode.frame) {
      final command = frame.jsonPayload;
      final arguments = command['args'];
      final activity = arguments is Map ? arguments['activity'] : null;
      if (command['cmd'] == 'SET_ACTIVITY' && activity is Map) {
        final secrets = activity['secrets'];
        if (secrets is Map && secrets['join'] is String) {
          activity['supported_platforms'] = ['desktop'];
          DesktopDiscordClient.lastActivityRequest =
              'nonce=${command['nonce']}; party=${activity['party'] != null}; '
              'join secret=true; platforms=${activity['supported_platforms']}';
          return connection.sendFrame(IpcFrame.fromJson(frame.opcode, command));
        }
      }
    }
    return connection.sendFrame(frame);
  }
}
