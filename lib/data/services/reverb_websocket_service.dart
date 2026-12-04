import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:pusher_reverb_flutter/pusher_reverb_flutter.dart';
import 'package:dio/dio.dart';

import '../../domain/entities/game.dart';
import '../../domain/entities/game_package.dart';
import '../../domain/entities/game_platform.dart';
import '../../core/utils/dio_client.dart';
import '../../presentation/providers/server_provider.dart';

/// Reverb configuration from the server
class ReverbConfig {
  final String appKey;
  final String host;
  final String port;
  final String scheme;
  final bool useTls;

  ReverbConfig({
    required this.appKey,
    required this.host,
    required this.port,
    required this.scheme,
    required this.useTls,
  });

  factory ReverbConfig.fromJson(Map<String, dynamic> json) {
    return ReverbConfig(
      appKey: json['app_key'] as String,
      host: json['host'] as String,
      port: json['port']?.toString() ?? '443',
      scheme: json['scheme'] as String,
      useTls: json['use_tls'] as bool? ?? true,
    );
  }
}

/// Service for handling WebSocket connections to Laravel Reverb
class ReverbWebSocketService {
  ReverbClient? _client;
  Channel? _gamesChannel;
  // Stream subscriptions for the games channel — cancelled before each re-subscribe.
  StreamSubscription<dynamic>? _gameUpdatedSub;
  StreamSubscription<dynamic>? _gameCreatedSub;
  StreamSubscription<dynamic>? _gameDeletedSub;
  StreamSubscription<dynamic>? _channelStreamSub;
  // Active waitForServerReady state — cancelled by disconnect().
  Completer<GameServerInfo>? _serverReadyCompleter;
  StreamSubscription<dynamic>? _serverReadySub;
  StreamSubscription<dynamic>? _serverUnavailableSub;
  late final StreamController<Game> _gameUpdateController;
  late final StreamController<String> _gameDeletionController;
  final String baseUrl;
  final DioClient _dioClient;
  bool _isInitialized = false;
  bool _isConnecting = false;
  bool _manualDisconnect = false;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  DateTime? _connectedAt;
  DateTime? _lastDisconnectedAt;
  String? _lastDisconnectReason;

  ReverbWebSocketService({required this.baseUrl, Dio? dio})
    : _dioClient = DioClient(baseUrl: baseUrl, dio: dio) {
    _gameUpdateController = StreamController<Game>.broadcast();
    _gameDeletionController = StreamController<String>.broadcast();
  }

  /// Stream of game updates from the WebSocket
  Stream<Game> get gameUpdates => _gameUpdateController.stream;

  /// Stream of game deletions (emits game IDs)
  Stream<String> get gameDeletions => _gameDeletionController.stream;

  /// Whether the Reverb WebSocket is currently connected.
  bool get isConnected => _isInitialized;

  /// Whether a connection attempt is in progress.
  bool get isConnecting => _isConnecting;

  /// When the current connection was established, or null if not connected.
  DateTime? get connectedAt => _connectedAt;

  /// When the last disconnection occurred, or null if never disconnected.
  DateTime? get lastDisconnectedAt => _lastDisconnectedAt;

  /// Short human-readable reason for the last disconnection, or null.
  String? get lastDisconnectReason => _lastDisconnectReason;

  /// Fetch Reverb configuration from the server
  Future<ReverbConfig?> _fetchReverbConfig() async {
    try {
      final uri = '/api/server/reverb';
      print('Fetching Reverb config from: $baseUrl$uri');

      final response = await _dioClient.get(
        uri,
        options: Options(headers: {'Accept': 'application/json'}),
      );

      if (response.statusCode == 200) {
        final data = response.data as Map<String, dynamic>;
        print(
          'Reverb config received: ${data['app_key']} at ${data['host']}:${data['port']}',
        );
        return ReverbConfig.fromJson(data);
      } else {
        print('Failed to fetch Reverb config: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      print('Error fetching Reverb config: $e');
      return null;
    }
  }

  /// Connect to the Laravel Reverb WebSocket server
  Future<void> connect() async {
    if (_isInitialized || _isConnecting) {
      print('Reverb already initialized or connecting');
      return;
    }

    try {
      _isConnecting = true;
      _manualDisconnect = false;

      // Fetch Reverb configuration from the server
      final config = await _fetchReverbConfig();
      if (config == null) {
        print('Cannot connect: Failed to fetch Reverb config');
        _isConnecting = false;
        // Server may still be starting up — schedule a retry.
        _scheduleReconnect();
        return;
      }

      print(
        'Initializing Reverb with key: ${config.appKey}, host: ${config.host}, port: ${config.port}, useTls: ${config.useTls}',
      );

      _client = ReverbClient.instance(
        host: config.host,
        port: int.tryParse(config.port) ?? 443,
        appKey: config.appKey,
        useTLS: config.useTls,
        onConnected: (socketId) {
          _isInitialized = true;
          _isConnecting = false;
          _reconnectAttempts = 0;
          _reconnectTimer?.cancel();
          _connectedAt = DateTime.now();
          _lastDisconnectedAt = null;
          print(
            'Reverb connected (socketId: $socketId), subscribing to channels',
          );
          // Re-subscribe on every connect — covers both initial connection and
          // automatic reconnect after a server reboot.
          subscribe('games');
        },
        onReconnecting: () {
          // Package internal reconnect — we manage reconnect ourselves so
          // this should not fire, but log it if it does.
          print('Reverb: package internal reconnect fired (unexpected)');
        },
        onDisconnected: () {
          _isInitialized = false;
          _isConnecting = false;
          _cancelChannelSubscriptions();
          _gamesChannel = null;
          _lastDisconnectedAt = DateTime.now();
          _lastDisconnectReason = 'Server closed the connection';
          _connectedAt = null;
          print('Reverb disconnected — scheduling reconnect');
          // Take ownership of the reconnect loop. The package only auto-
          // reconnects from onDone (clean close), not from onError (TCP drop /
          // server reboot). Owning the loop here covers both cases and also
          // re-fetches the Reverb config from the server on every attempt.
          _scheduleReconnect();
        },
        onError: (error) {
          print('Reverb connection error: $error');
          _isInitialized = false;
          _isConnecting = false;
          _cancelChannelSubscriptions();
          _gamesChannel = null;
          _lastDisconnectedAt = DateTime.now();
          _lastDisconnectReason = 'Connection error: $error';
          _connectedAt = null;
          print('Reverb error — scheduling reconnect');
          _scheduleReconnect();
        },
      );

      await _client!.connect();
      _isConnecting = false;
    } catch (e) {
      print('Failed to initialize Reverb: $e');
      _isInitialized = false;
      _isConnecting = false;
      _lastDisconnectedAt = DateTime.now();
      _lastDisconnectReason = 'Failed to connect: $e';
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_manualDisconnect) return;
    if (_reconnectTimer?.isActive ?? false) return;

    final delaySeconds = min(30, 2 * (1 << _reconnectAttempts));
    _reconnectAttempts = min(_reconnectAttempts + 1, 5);
    final delay = Duration(seconds: delaySeconds);

    print('Scheduling Reverb reconnect in ${delay.inSeconds}s');
    _reconnectTimer = Timer(delay, () {
      if (_manualDisconnect) return;
      // Don't reconnect if server was removed via server discovery
      if (SelectedServer.server == null) {
        print('Server was removed, cancelling reconnect');
        return;
      }
      // Clear connecting flag in case it got stuck so connect()'s guard passes.
      _isConnecting = false;
      connect();
    });
  }

  /// Cancel any existing channel stream subscriptions before re-subscribing.
  void _cancelChannelSubscriptions() {
    _channelStreamSub?.cancel();
    _gameUpdatedSub?.cancel();
    _gameCreatedSub?.cancel();
    _gameDeletedSub?.cancel();
    _channelStreamSub = null;
    _gameUpdatedSub = null;
    _gameCreatedSub = null;
    _gameDeletedSub = null;
  }

  /// Subscribe to the games channel
  Future<void> subscribe(String channelName) async {
    if (!_isInitialized || _client == null) {
      print('Cannot subscribe: Reverb not initialized');
      return;
    }

    try {
      // Cancel stale Dart stream listeners.
      _cancelChannelSubscriptions();

      // Evict the old Channel from the package's internal _channels map.
      // subscribeToChannel() short-circuits and returns a stale (dead) channel
      // if the name is already in the map — which it is after a server reboot
      // reconnect because the package's auto-reconnect loop doesn't clear
      // _channels.  Calling unsubscribeFromChannel first forces creation of a
      // fresh Channel that sends a new pusher:subscribe to the server.
      _client!.unsubscribeFromChannel(channelName);

      print('Subscribing to channel: $channelName');
      _gamesChannel = _client!.subscribeToChannel(channelName);

      _channelStreamSub = _gamesChannel!.stream.listen((event) {
        print('Event on channel $channelName: ${event.eventName}');
      });

      // Listen to events on this channel
      _gameUpdatedSub = _gamesChannel!.on('game.updated').listen((event) {
        print('Game updated event received: ${event.data}');
        _handleGameEvent(event.data, 'updated');
      });

      _gameCreatedSub = _gamesChannel!.on('game.created').listen((event) {
        _handleGameEvent(event.data, 'created');
      });

      _gameDeletedSub = _gamesChannel!.on('game.deleted').listen((event) {
        print('Game deleted event received: ${event.data}');
        _handleGameDeletion(event.data);
      });

      print('Successfully subscribed to channel: $channelName');
    } catch (e) {
      print('Error subscribing to channel: $e');
    }
  }

  void _handleGameEvent(dynamic data, String eventType) {
    try {
      print('Received game.$eventType event');
      final gameData = _unwrapGamePayload(data);
      if (gameData == null) {
        print('Unknown data format: ${data.runtimeType}');
        return;
      }

      final game = _gameFromJson(gameData);
      if (!_gameUpdateController.isClosed) {
        _gameUpdateController.add(game);
      }
      print('Game $eventType processed: ${game.name}');
    } catch (e) {
      print('Error handling game event: $e');
    }
  }

  void _handleGameDeletion(dynamic data) {
    try {
      print('Processing game deletion');
      final deletionData = _unwrapGamePayload(data);
      if (deletionData == null) {
        print('Unknown deletion data format: ${data.runtimeType}');
        return;
      }

      final gameId = _readString(deletionData, const [
        'id',
        'gameID',
        'game_id',
        'gameId',
      ]);

      if (gameId.isNotEmpty && !_gameDeletionController.isClosed) {
        _gameDeletionController.add(gameId);
        print('Game deletion processed: $gameId');
      } else {
        print('Invalid game ID for deletion');
      }
    } catch (e) {
      print('Error handling game deletion: $e');
    }
  }

  Map<String, dynamic>? _unwrapGamePayload(dynamic data) {
    dynamic payload = data;

    if (payload is String) {
      payload = json.decode(payload);
    }

    if (payload is! Map<String, dynamic>) {
      return null;
    }

    final lifecyclePayload = payload['payload'];
    if (lifecyclePayload is Map<String, dynamic>) {
      final normalized = _normalizeLifecyclePayload(payload, lifecyclePayload);
      if (normalized != null) {
        return normalized;
      }
    }

    if (payload['game'] is Map<String, dynamic>) {
      return payload['game'] as Map<String, dynamic>;
    }

    if (payload['data'] is Map<String, dynamic>) {
      final dataMap = payload['data'] as Map<String, dynamic>;
      if (dataMap['game'] is Map<String, dynamic>) {
        return dataMap['game'] as Map<String, dynamic>;
      }
      return dataMap;
    }

    return payload;
  }

  Map<String, dynamic>? _normalizeLifecyclePayload(
    Map<String, dynamic> envelope,
    Map<String, dynamic> payload,
  ) {
    final game = payload['game'];
    if (game is! Map<String, dynamic>) {
      return null;
    }

    final core = game['core'] is Map<String, dynamic>
        ? game['core'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final profile = game['profile'] is Map<String, dynamic>
        ? game['profile'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final security = game['security'] is Map<String, dynamic>
        ? game['security'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final presentation = envelope['presentation'] is Map<String, dynamic>
        ? envelope['presentation'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final visualIdentity =
        presentation['visual_identity'] is Map<String, dynamic>
        ? presentation['visual_identity'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final primaryAssets =
        visualIdentity['primary_assets'] is Map<String, dynamic>
        ? visualIdentity['primary_assets'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final gallery = visualIdentity['gallery'] is Map<String, dynamic>
        ? visualIdentity['gallery'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final changes = payload['changes'] is Map<String, dynamic>
        ? payload['changes'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final modifiedFields = changes['modified_fields'] is Map<String, dynamic>
        ? changes['modified_fields'] as Map<String, dynamic>
        : const <String, dynamic>{};

    final normalized = <String, dynamic>{
      'id': core['id'] ?? core['game_id'] ?? core['gameId'],
      'gameID': core['game_id'] ?? core['gameId'] ?? core['id'],
      'game_id': core['game_id'] ?? core['gameId'],
      'gameId': core['gameId'] ?? core['game_id'],
      'steamAppId':
          core['steamAppId'] ??
          core['steam_app_id'] ??
          game['steamAppId'] ??
          game['steam_app_id'],
      'name': profile['title'] ?? profile['name'] ?? core['slug'],
      'title': profile['title'],
      'description': profile['subtitle'],
      'type': profile['category'],
      'status': modifiedFields['status'] ?? profile['lifecycle_status'],
      'needKeys': security['requires_authentication'],
      'needs_key': security['requires_authentication'],
      'icon': primaryAssets['icon_url'],
      'logo': primaryAssets['logo_url'],
      'headerImage': gallery['header_artwork'],
      'header_image': gallery['header_artwork'],
      'imageCard': gallery['card_preview'],
      'image_card': gallery['card_preview'],
      'heroImage': gallery['hero_banner'] ?? gallery['header_artwork'],
      'hero_image': gallery['hero_banner'] ?? gallery['header_artwork'],
      'imagePath':
          gallery['header_artwork'] ??
          gallery['card_preview'] ??
          gallery['hero_banner'],
      'image_path':
          gallery['header_artwork'] ??
          gallery['card_preview'] ??
          gallery['hero_banner'],
      'changes': changes,
      'metadata': envelope['metadata'],
      'event': envelope['event'],
      'presentation': presentation,
    };

    return normalized;
  }

  String _readString(Map<String, dynamic> json, List<String> keys) {
    for (final key in keys) {
      final value = json[key];
      if (value != null) {
        final text = value.toString().trim();
        if (text.isNotEmpty) {
          return text;
        }
      }
    }
    return '';
  }

  bool _readBool(Map<String, dynamic> json, List<String> keys) {
    for (final key in keys) {
      final value = json[key];
      if (value == null) continue;
      if (value is bool) return value;
      if (value is num) return value != 0;
      final text = value.toString().trim().toLowerCase();
      if (text.isEmpty) continue;
      if (text == 'true' || text == '1' || text == 'yes') return true;
      if (text == 'false' || text == '0' || text == 'no') return false;
    }
    return false;
  }

  /// Convert JSON to Game entity
  Game _gameFromJson(Map<String, dynamic> json) {
    final platform = resolveGamePlatform(json);
    final rawType = _readString(json, const ['type']).toLowerCase();
    const externalTypes = {'steam', 'epic', 'gog'};
    final resolvedType =
        platform?.type ??
        (externalTypes.contains(rawType)
            ? 'custom'
            : (rawType.isEmpty ? 'custom' : rawType));
    final fallbackGameId = _readString(json, const [
      'gameID',
      'game_id',
      'gameId',
    ]);
    return Game(
      id: _readString(json, const ['id', 'gameID', 'game_id', 'gameId']),
      gameID: platform?.id ?? (fallbackGameId.isEmpty ? null : fallbackGameId),
      name: _readString(json, const ['name', 'title']).isNotEmpty
          ? _readString(json, const ['name', 'title'])
          : 'Unnamed Game',
      description: _readString(json, const ['description', 'desc']).isNotEmpty
          ? _readString(json, const ['description', 'desc'])
          : null,
      icon: _readString(json, const ['icon']).isNotEmpty
          ? _readString(json, const ['icon'])
          : null,
      logo: _readString(json, const ['logo']).isNotEmpty
          ? _readString(json, const ['logo'])
          : null,
      headerImage:
          _readString(json, const ['headerImage', 'header_image']).isNotEmpty
          ? _readString(json, const ['headerImage', 'header_image'])
          : null,
      imageCard: _readString(json, const ['imageCard', 'image_card']).isNotEmpty
          ? _readString(json, const ['imageCard', 'image_card'])
          : null,
      heroImage: _readString(json, const ['heroImage', 'hero_image']).isNotEmpty
          ? _readString(json, const ['heroImage', 'hero_image'])
          : null,
      imagePath:
          _readString(json, const [
            'imagePath',
            'image_path',
            'headerImage',
            'header_image',
            'imageCard',
            'image_card',
            'heroImage',
            'hero_image',
          ]).isNotEmpty
          ? _readString(json, const [
              'imagePath',
              'image_path',
              'headerImage',
              'header_image',
              'imageCard',
              'image_card',
              'heroImage',
              'hero_image',
            ])
          : null,
      archives: _readString(json, const ['archives']).isNotEmpty
          ? _readString(json, const ['archives'])
          : null,
      type: resolvedType,
      installScript:
          _readString(json, const [
            'install',
            'installScript',
            'install_script',
          ]).isNotEmpty
          ? _readString(json, const [
              'install',
              'installScript',
              'install_script',
            ])
          : null,
      uninstallScript:
          _readString(json, const [
            'uninstall',
            'uninstallScript',
            'uninstall_script',
          ]).isNotEmpty
          ? _readString(json, const [
              'uninstall',
              'uninstallScript',
              'uninstall_script',
            ])
          : null,
      playScript:
          _readString(json, const [
            'play',
            'playScript',
            'play_script',
          ]).isNotEmpty
          ? _readString(json, const ['play', 'playScript', 'play_script'])
          : null,
      joinScript:
          _readString(json, const [
            'join',
            'joinScript',
            'join_script',
          ]).isNotEmpty
          ? _readString(json, const ['join', 'joinScript', 'join_script'])
          : null,
      launchOptions:
          _readString(json, const [
            'launchOptions',
            'launch_options',
          ]).isNotEmpty
          ? _readString(json, const ['launchOptions', 'launch_options'])
          : null,
      needKeys: _readBool(json, const ['needs_key', 'needKeys', 'need_keys']),
      executable: _readString(json, const ['executable']).isNotEmpty
          ? _readString(json, const ['executable'])
          : null,
      executables: (json['executables'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      status: _readString(json, const ['status']).isNotEmpty
          ? _readString(json, const ['status'])
          : null,
      packages: (json['packages'] as List<dynamic>?)
          ?.map((p) => GamePackage.fromJson(p as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Subscribes to [channelName] on the already-connected Reverb client and
  /// completes when [eventName] fires, returning the parsed [GameServerInfo].
  /// Also listens for [unavailableEventName] (defaults to the ready event with
  /// "ready" replaced by "unavailable") and completes with a
  /// [GameServerUnavailableException] if that fires first.
  Future<GameServerInfo> waitForServerReady(
    String channelName,
    String eventName, {
    String? unavailableEventName,
  }) async {
    if (!_isInitialized || _client == null) {
      throw StateError(
        'Reverb not connected — cannot wait for server-ready event.',
      );
    }

    final unavailableEvent =
        unavailableEventName ?? eventName.replaceAll('ready', 'unavailable');

    final completer = Completer<GameServerInfo>();
    _serverReadyCompleter = completer;

    // Force a fresh subscription (clears any stale entry in the package map).
    _client!.unsubscribeFromChannel(channelName);
    final channel = _client!.subscribeToChannel(channelName);

    StreamSubscription<dynamic>? readySub;
    StreamSubscription<dynamic>? unavailableSub;

    void cleanup() {
      readySub?.cancel();
      unavailableSub?.cancel();
      _serverReadySub = null;
      _serverUnavailableSub = null;
      _serverReadyCompleter = null;
      _client?.unsubscribeFromChannel(channelName);
    }

    readySub = channel.on(eventName).listen((event) {
      if (completer.isCompleted) return;
      try {
        final Map<String, dynamic> payload;
        if (event.data is String) {
          payload = json.decode(event.data as String) as Map<String, dynamic>;
        } else {
          payload = event.data as Map<String, dynamic>;
        }
        completer.complete(
          GameServerInfo(
            ipAddress: payload['ip_address'].toString(),
            serverPort: num.parse(
              (payload['server_port'] ??
                      (throw FormatException('server_port is null')))
                  .toString(),
            ).toInt(),
            maxPlayers: payload['max_players'] != null
                ? num.parse(payload['max_players'].toString()).toInt()
                : null,
            gameId: payload['game_id'].toString(),
            status: payload['status'].toString(),
          ),
        );
      } catch (e) {
        completer.completeError(e);
      } finally {
        cleanup();
      }
    });

    unavailableSub = channel.on(unavailableEvent).listen((event) {
      if (completer.isCompleted) return;
      String message = 'Unable to start the server.';
      try {
        final Map<String, dynamic> payload;
        if (event.data is String) {
          payload = json.decode(event.data as String) as Map<String, dynamic>;
        } else {
          payload = (event.data as Map<String, dynamic>?) ?? {};
        }
        final serverMessage = (payload['message'] ?? payload['error'])
            ?.toString();
        if (serverMessage != null && serverMessage.isNotEmpty) {
          message = serverMessage;
        }
      } catch (_) {
        // Use default message
      }
      completer.completeError(GameServerUnavailableException(message));
      cleanup();
    });

    _serverReadySub = readySub;
    _serverUnavailableSub = unavailableSub;

    return completer.future;
  }

  /// Disconnect from WebSocket
  Future<void> disconnect() async {
    try {
      _manualDisconnect = true;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _reconnectAttempts = 0;
      // Abort any in-flight waitForServerReady call.
      if (_serverReadyCompleter != null &&
          !_serverReadyCompleter!.isCompleted) {
        _serverReadyCompleter!.completeError(
          StateError(
            'Reverb disconnected while waiting for server-ready event.',
          ),
        );
      }
      _serverReadySub?.cancel();
      _serverUnavailableSub?.cancel();
      _serverReadyCompleter = null;
      _serverReadySub = null;
      _serverUnavailableSub = null;
      _cancelChannelSubscriptions();
      _gamesChannel = null;
      _client?.disconnect();
      _client = null;
      _isInitialized = false;
      _isConnecting = false;
      _connectedAt = null;
      _lastDisconnectedAt = DateTime.now();
      _lastDisconnectReason = 'Manually disconnected';
    } catch (e) {
      print('Error disconnecting Reverb: $e');
    }
  }

  /// Dispose of resources
  void dispose() {
    disconnect();
    _gameUpdateController.close();
    _gameDeletionController.close();
    _dioClient.dispose();
  }
}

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

/// Thrown when the remote agent is offline and cannot start the game server.
class GameServerOfflineException implements Exception {
  final String message;
  const GameServerOfflineException(this.message);

  @override
  String toString() => 'GameServerOfflineException: $message';
}

/// Thrown when the server explicitly reports it is unable to start
/// (i.e. a `game.server.unavailable` WebSocket event is received).
class GameServerUnavailableException implements Exception {
  final String message;
  const GameServerUnavailableException(this.message);

  @override
  String toString() => 'GameServerUnavailableException: $message';
}
