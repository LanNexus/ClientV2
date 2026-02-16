import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/utils/sip_client_data_codec.dart';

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

  String? get machineId => extra?['machineID']?.toString();
  String? get avatar => extra?['avatar']?.toString();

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
  SipBridgeRoom({required this.bridge, required this.talking, required this.participants});

  final String bridge;
  final String? talking;
  final List<SipBridgeParticipant> participants;

  factory SipBridgeRoom.fromJson(Map<String, dynamic> json) {
    final participantsJson = json['participants'] as List<dynamic>? ?? const <dynamic>[];
    return SipBridgeRoom(
      bridge: json['bridge']?.toString() ?? '',
      talking: json['talking']?.toString(),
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

class SipBridgesWebSocketService extends ChangeNotifier {
  SipBridgesWebSocketService._();

  static final SipBridgesWebSocketService instance = SipBridgesWebSocketService._();

  // TODO(terry): Replace hardcoded bridge websocket URL with server-provided endpoint.
  static const String _defaultBridgeWsUrl = 'ws://localhost:3000/ws/bridges';

  final List<SipBridgeRoom> _bridges = <SipBridgeRoom>[];

  WebSocket? _socket;
  Timer? _reconnectTimer;
  bool _isConnecting = false;
  bool _isConnected = false;
  bool _manualDisconnect = false;
  String? _error;

  List<SipBridgeRoom> get bridges => List<SipBridgeRoom>.unmodifiable(_bridges);
  bool get isConnecting => _isConnecting;
  bool get isConnected => _isConnected;
  String? get error => _error;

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
      final socketUrl = url ?? _defaultBridgeWsUrl;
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
    } catch (e) {
      _handleDisconnect('Failed to connect to bridge websocket: $e');
    }
  }

  void requestBridges() {
    debugPrint('SIP bridges websocket -> {"type":"get_bridges"}');
    _send(<String, dynamic>{'type': 'get_bridges'});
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
      _bridges[index] = SipBridgeRoom(bridge: existing.bridge, talking: null, participants: const []);
    }

    _applyBridgePatch(activeRooms);
  }

  void _applyBridgeCreated(String bridgeId) {
    final exists = _bridges.any((room) => room.bridge == bridgeId);
    if (exists) {
      return;
    }

    _bridges.add(SipBridgeRoom(bridge: bridgeId, talking: null, participants: const []));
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
