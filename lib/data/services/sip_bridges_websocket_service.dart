import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/utils/sip_client_data_codec.dart';
import '../../core/utils/dio_client.dart';
import 'voip_config_service.dart';
import 'auth_service.dart';
import '../../presentation/providers/server_provider.dart';

class SipBridgeParticipant {
  SipBridgeParticipant({
    required this.user,
    required this.channel,
    required this.talking,
    required this.extra,
    this.extraB64,
  });

  final String user;
  final String channel;
  final bool talking;
  final Map<String, dynamic>? extra;
  final String? extraB64;

  String? get machineId =>
      extra?['machineID']?.toString() ??
      extra?['machineId']?.toString() ??
      extra?['userID']?.toString() ??
      extra?['userId']?.toString();
  String? get avatar =>
      extra?['avatar']?.toString() ??
      extra?['imageURL']?.toString() ??
      extra?['imageUrl']?.toString() ??
      extra?['jpgImageURL']?.toString() ??
      extra?['svgImageURL']?.toString();

  factory SipBridgeParticipant.fromJson(Map<String, dynamic> json) {
    final extraB64 = json['extraB64']?.toString();
    final decodedExtra = SipClientDataCodec.decodeBase64JsonMap(extraB64);
    final extraFromJson = json['extra'] is Map
        ? (json['extra'] as Map).map((key, value) => MapEntry(key.toString(), value))
        : null;

    return SipBridgeParticipant(
      user: json['user']?.toString() ?? 'Unknown',
      channel: json['channel']?.toString() ?? '',
      talking: json['talking'] == true,
      extra: decodedExtra ?? extraFromJson,
      extraB64: extraB64,
    );
  }
}

class SipBridgeRoom {
  SipBridgeRoom({required this.bridge, required this.talking, required this.participants, this.displayName});

  final String bridge;
  final String? talking;
  final List<SipBridgeParticipant> participants;
  final String? displayName;

  factory SipBridgeRoom.fromJson(Map<String, dynamic> json) {
    final participantsJson = json['participants'] as List<dynamic>? ?? const <dynamic>[];
    final parsedDisplayName =
        json['displayName']?.toString() ?? json['display_name']?.toString() ?? json['name']?.toString();
    final parsedBridge = (json['bridge']?.toString() ?? json['roomId']?.toString() ?? '').trim();

    return SipBridgeRoom(
      bridge: parsedBridge,
      talking: json['talking']?.toString(),
      displayName: parsedDisplayName?.trim().isEmpty == true ? null : parsedDisplayName?.trim(),
      participants: participantsJson
          .whereType<Map>()
          .map(
            (participantJson) =>
                SipBridgeParticipant.fromJson(participantJson.map((key, value) => MapEntry(key.toString(), value))),
          )
          .toList(),
    );
  }
}

class SipRoomChatMessage {
  SipRoomChatMessage({required this.roomId, required this.machineId, required this.message, required this.timestamp});

  final String roomId;
  final String machineId;
  final String message;
  final DateTime timestamp;

  factory SipRoomChatMessage.fromJson(Map<String, dynamic> json, {String? fallbackRoomId}) {
    final resolvedRoomId =
        json['roomId']?.toString().trim() ?? json['bridge']?.toString().trim() ?? fallbackRoomId?.trim() ?? '';
    final parsedTimestamp = DateTime.tryParse(json['timestamp']?.toString() ?? '');

    return SipRoomChatMessage(
      roomId: resolvedRoomId,
      machineId: json['machineId']?.toString().trim() ?? '',
      message: json['message']?.toString() ?? '',
      timestamp: parsedTimestamp ?? DateTime.now().toUtc(),
    );
  }
}

class SipBridgesWebSocketService extends ChangeNotifier {
  SipBridgesWebSocketService._();

  static final SipBridgesWebSocketService instance = SipBridgesWebSocketService._();
  late final VoipConfigService _voipConfigService;

  SipBridgesWebSocketService() {
    final authService = AuthService();
    _voipConfigService = VoipConfigService(
      dioClient: DioClient(baseUrl: ''),
      authService: authService,
    );
  }

  // Fallback websocket URL if server config is not available
  static const String _defaultBridgeWsUrl = 'ws://localhost:3000/ws/bridges';

  final List<SipBridgeRoom> _bridges = <SipBridgeRoom>[];
  final Map<String, List<SipRoomChatMessage>> _chatMessagesByRoom = <String, List<SipRoomChatMessage>>{};
  final Set<String> _desiredChatSubscriptions = <String>{};
  final Set<String> _activeChatSubscriptions = <String>{};

  WebSocket? _socket;
  Timer? _reconnectTimer;
  bool _isConnecting = false;
  bool _isConnected = false;
  bool _manualDisconnect = false;
  String? _error;
  String? _activeChatRoomId;

  List<SipBridgeRoom> get bridges => List<SipBridgeRoom>.unmodifiable(_bridges);
  String? get activeChatRoomId => _activeChatRoomId;
  String? get activeChatError => _error;
  bool get isConnecting => _isConnecting;
  bool get isConnected => _isConnected;
  String? get error => _error;

  List<SipRoomChatMessage> chatMessagesForRoom(String roomId) {
    final normalized = roomId.trim();
    if (normalized.isEmpty) {
      return const <SipRoomChatMessage>[];
    }

    final messages = _chatMessagesByRoom[normalized] ?? const <SipRoomChatMessage>[];
    return List<SipRoomChatMessage>.unmodifiable(messages);
  }

  Future<void> connect({String? url}) async {
    if (_isConnected) {
      debugPrint('SIP bridges websocket already connected, requesting bridges...');
      requestBridges();
      return;
    }

    if (_isConnecting) {
      return;
    }

    _isConnecting = true;
    _error = null;
    _manualDisconnect = false;
    notifyListeners();

    try {
      String socketUrl = url ?? await _getWebSocketUrl();

      debugPrint('Connecting SIP bridges websocket: $socketUrl');
      _socket = await WebSocket.connect(socketUrl);
      _isConnected = true;
      _isConnecting = false;
      _error = null;
      notifyListeners();
      debugPrint('SIP bridges websocket connected');

      _socket!.listen(
        _handleMessage,
        onError: (Object error, StackTrace stackTrace) {
          _handleDisconnect('Bridge websocket error: $error');
        },
        onDone: () {
          _handleDisconnect('Bridge websocket disconnected');
        },
        cancelOnError: true,
      );

      requestBridges();
      _sendPendingChatSubscriptions();
    } catch (e) {
      _handleDisconnect('Failed to connect to bridge websocket: $e');
    }
  }

  void requestBridges() {
    debugPrint('SIP bridges websocket -> {"type":"get_bridges"}');
    _send(<String, dynamic>{'type': 'get_bridges'});
  }

  Future<void> subscribeChat(String roomId) async {
    final normalized = roomId.trim();
    if (normalized.isEmpty) {
      return;
    }

    _activeChatRoomId = normalized;
    _desiredChatSubscriptions.add(normalized);

    if (_isConnected) {
      _sendSubscribeChat(normalized);
      return;
    }

    await connect();
  }

  void unsubscribeChat(String roomId, {bool clearHistory = false}) {
    final normalized = roomId.trim();
    if (normalized.isEmpty) {
      return;
    }

    if (_isConnected) {
      _sendUnsubscribeChat(normalized);
    }

    _desiredChatSubscriptions.remove(normalized);
    _activeChatSubscriptions.remove(normalized);
    if (_activeChatRoomId == normalized) {
      _activeChatRoomId = null;
    }

    if (clearHistory) {
      _chatMessagesByRoom.remove(normalized);
    }

    notifyListeners();
  }

  /// Get the WebSocket URL from server config or use fallback
  Future<String> _getWebSocketUrl() async {
    try {
      final server = SelectedServer.server;
      if (server == null) {
        debugPrint('SIP bridges: No server selected, using default URL');
        return _defaultBridgeWsUrl;
      }

      final baseUrl = server.port == '80' || server.port == '443'
          ? '${server.protocol}://${server.ipAddress}'
          : '${server.protocol}://${server.ipAddress}:${server.port}';

      final voipConfig = await _voipConfigService.getConfig(baseUrl);
      if (voipConfig == null || voipConfig.websocketUrl == null) {
        // Fallback: construct WebSocket URL from server address
        final wsProtocol = server.protocol == 'https' ? 'wss' : 'ws';
        final wsPort = server.port == '80' || server.port == '443' ? '' : ':${server.port}';
        final fallbackUrl = '$wsProtocol://${server.ipAddress}$wsPort/ws/bridges';
        debugPrint('SIP bridges: No VoIP config available, using server-based fallback: $fallbackUrl');
        return fallbackUrl;
      }

      debugPrint('SIP bridges: Using server-provided websocket URL: ${voipConfig.websocketUrl}');
      return voipConfig.websocketUrl!;
    } catch (e) {
      // Last resort: try to construct from server if available
      final server = SelectedServer.server;
      if (server != null) {
        final wsProtocol = server.protocol == 'https' ? 'wss' : 'ws';
        final wsPort = server.port == '80' || server.port == '443' ? '' : ':${server.port}';
        final fallbackUrl = '$wsProtocol://${server.ipAddress}$wsPort/ws/bridges';
        debugPrint('SIP bridges: Error getting websocket URL: $e, using server-based fallback: $fallbackUrl');
        return fallbackUrl;
      }
      debugPrint('SIP bridges: Error getting websocket URL: $e, using default');
      return _defaultBridgeWsUrl;
    }
  }

  void sendChatMessage({required String roomId, required String machineId, required String message}) {
    final normalizedRoomId = roomId.trim();
    final normalizedMachineId = machineId.trim();
    final normalizedMessage = message.trim();

    if (normalizedRoomId.isEmpty || normalizedMachineId.isEmpty || normalizedMessage.isEmpty) {
      return;
    }

    _send(<String, dynamic>{
      'type': 'chat_send',
      'roomId': normalizedRoomId,
      'machineId': normalizedMachineId,
      'message': normalizedMessage,
    });
  }

  void _sendSubscribeChat(String roomId) {
    debugPrint('SIP bridges websocket -> {"type":"subscribe_chat","roomId":"$roomId"}');
    _send(<String, dynamic>{'type': 'subscribe_chat', 'roomId': roomId});
  }

  void _sendUnsubscribeChat(String roomId) {
    debugPrint('SIP bridges websocket -> {"type":"unsubscribe_chat","roomId":"$roomId"}');
    _send(<String, dynamic>{'type': 'unsubscribe_chat', 'roomId': roomId});
  }

  void _sendPendingChatSubscriptions() {
    for (final roomId in _desiredChatSubscriptions) {
      _sendSubscribeChat(roomId);
    }
  }

  void _send(Map<String, dynamic> payload) {
    if (_socket == null || !_isConnected) {
      return;
    }

    try {
      _socket!.add(jsonEncode(payload));
    } catch (e) {
      _handleDisconnect('Failed to send bridge websocket message: $e');
    }
  }

  void _handleMessage(dynamic data) {
    try {
      final decoded = jsonDecode(data.toString());
      if (decoded is! Map) {
        return;
      }

      final map = decoded.map((key, value) => MapEntry(key.toString(), value));
      final messageType = map['type']?.toString();

      if (messageType == 'chat_subscribed') {
        _handleChatSubscribed(map);
        return;
      }

      if (messageType == 'chat_message') {
        _handleChatMessage(map);
        return;
      }

      if (messageType == 'bridge_removed') {
        final bridgeId = map['bridge']?.toString().trim();
        if (bridgeId != null && bridgeId.isNotEmpty) {
          final removed = _applyBridgeRemoved(bridgeId);
          debugPrint(
            'SIP bridges websocket <- bridge_removed '
            '($bridgeId, removed=$removed, ${_bridges.length} total)',
          );
          if (removed) {
            notifyListeners();
          }
        }
        return;
      }

      if (messageType == 'bridge_created') {
        final bridgeId = map['bridge']?.toString().trim();
        if (bridgeId != null && bridgeId.isNotEmpty) {
          _applyBridgeCreated(bridgeId);
          debugPrint('SIP bridges websocket <- bridge_created ($bridgeId, ${_bridges.length} total)');
          notifyListeners();
        }
        return;
      }

      if (messageType == 'bridge_talking') {
        final room = SipBridgeRoom.fromJson(map);
        if (room.bridge.isEmpty) {
          return;
        }

        _applyBridgePatch(<SipBridgeRoom>[room]);
        debugPrint('SIP bridges websocket <- bridge_talking (${room.bridge})');
        notifyListeners();
        return;
      }

      final hasBridges = map['bridges'] is List;
      final isBridgePayload = messageType == 'bridge_state' || messageType == 'bridges_snapshot';

      if (!isBridgePayload && !hasBridges) {
        debugPrint('Ignoring non-bridge websocket message: $messageType');
        return;
      }

      final bridgesJson = map['bridges'] as List<dynamic>? ?? const <dynamic>[];
      final parsedRooms = bridgesJson
          .whereType<Map>()
          .map((bridgeJson) => SipBridgeRoom.fromJson(bridgeJson.map((key, value) => MapEntry(key.toString(), value))))
          .where((room) => room.bridge.isNotEmpty)
          .toList();

      if (messageType == 'bridges_snapshot') {
        _applyFullBridgeState(parsedRooms);
      } else {
        _applyBridgeOccupancyState(parsedRooms);
      }

      debugPrint('SIP bridges websocket <- $messageType (${parsedRooms.length} updated, ${_bridges.length} total)');

      notifyListeners();
    } catch (e) {
      _error = 'Bridge websocket parse error: $e';
      notifyListeners();
    }
  }

  void _handleChatSubscribed(Map<String, dynamic> map) {
    final roomId = map['roomId']?.toString().trim() ?? map['bridge']?.toString().trim() ?? '';
    if (roomId.isEmpty) {
      return;
    }

    final historyJson = map['history'] as List<dynamic>? ?? const <dynamic>[];
    final history =
        historyJson
            .whereType<Map>()
            .map(
              (entry) => SipRoomChatMessage.fromJson(
                entry.map((key, value) => MapEntry(key.toString(), value)),
                fallbackRoomId: roomId,
              ),
            )
            .where((message) => message.machineId.isNotEmpty && message.message.trim().isNotEmpty)
            .toList()
          ..sort((left, right) => left.timestamp.compareTo(right.timestamp));

    _chatMessagesByRoom[roomId] = history;
    _activeChatSubscriptions.add(roomId);
    _activeChatRoomId = roomId;

    debugPrint('SIP bridges websocket <- chat_subscribed ($roomId, ${history.length} history messages)');
    notifyListeners();
  }

  void _handleChatMessage(Map<String, dynamic> map) {
    final roomId = map['roomId']?.toString().trim() ?? map['bridge']?.toString().trim() ?? '';
    if (roomId.isEmpty) {
      return;
    }

    final message = SipRoomChatMessage.fromJson(map, fallbackRoomId: roomId);
    if (message.machineId.isEmpty || message.message.trim().isEmpty) {
      return;
    }

    final roomMessages = _chatMessagesByRoom.putIfAbsent(roomId, () => <SipRoomChatMessage>[]);
    roomMessages.add(message);
    roomMessages.sort((left, right) => left.timestamp.compareTo(right.timestamp));

    _activeChatSubscriptions.add(roomId);

    debugPrint('SIP bridges websocket <- chat_message ($roomId)');
    notifyListeners();
  }

  void _applyFullBridgeState(List<SipBridgeRoom> rooms) {
    _bridges
      ..clear()
      ..addAll(rooms);
  }

  void _applyBridgePatch(List<SipBridgeRoom> patchRooms) {
    for (final patchRoom in patchRooms) {
      final existingIndex = _bridges.indexWhere((room) => room.bridge == patchRoom.bridge);
      if (existingIndex == -1) {
        _bridges.add(patchRoom);
        continue;
      }

      _bridges[existingIndex] = patchRoom;
    }
  }

  void _applyBridgeOccupancyState(List<SipBridgeRoom> activeRooms) {
    for (var index = 0; index < _bridges.length; index++) {
      final existing = _bridges[index];
      _bridges[index] = SipBridgeRoom(
        bridge: existing.bridge,
        talking: null,
        participants: const [],
        displayName: existing.displayName,
      );
    }

    _applyBridgePatch(activeRooms);
  }

  void _applyBridgeCreated(String bridgeId) {
    final exists = _bridges.any((room) => room.bridge == bridgeId);
    if (exists) {
      return;
    }

    _bridges.add(SipBridgeRoom(bridge: bridgeId, talking: null, participants: const [], displayName: null));
  }

  bool _applyBridgeRemoved(String bridgeId) {
    final before = _bridges.length;
    _bridges.removeWhere((room) => room.bridge == bridgeId);
    return _bridges.length != before;
  }

  void _handleDisconnect(String reason) {
    _socket = null;
    _isConnected = false;
    _isConnecting = false;
    _error = reason;
    notifyListeners();

    if (_manualDisconnect) {
      return;
    }

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      connect();
    });
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    await _socket?.close();
    _socket = null;
    _isConnected = false;
    _isConnecting = false;
    _activeChatSubscriptions.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _socket?.close();
    super.dispose();
  }
}
