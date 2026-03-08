import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:pusher_reverb_flutter/pusher_reverb_flutter.dart';
import 'package:dio/dio.dart';
import '../../domain/entities/game.dart';
import '../../domain/entities/game_package.dart';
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
  late final StreamController<Game> _gameUpdateController;
  late final StreamController<String> _gameDeletionController;
  final String baseUrl;
  final DioClient _dioClient;
  bool _isInitialized = false;
  bool _isConnecting = false;
  bool _manualDisconnect = false;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;

  ReverbWebSocketService({required this.baseUrl, Dio? dio}) : _dioClient = DioClient(baseUrl: baseUrl, dio: dio) {
    _gameUpdateController = StreamController<Game>.broadcast();
    _gameDeletionController = StreamController<String>.broadcast();
  }

  /// Stream of game updates from the WebSocket
  Stream<Game> get gameUpdates => _gameUpdateController.stream;

  /// Stream of game deletions (emits game IDs)
  Stream<String> get gameDeletions => _gameDeletionController.stream;

  /// Fetch Reverb configuration from the server
  Future<ReverbConfig?> _fetchReverbConfig() async {
    try {
      final uri = '/api/server/reverb';
      print('Fetching Reverb config from: $baseUrl$uri');

      final response = await _dioClient.get(uri, options: Options(headers: {'Accept': 'application/json'}));

      if (response.statusCode == 200) {
        final data = response.data as Map<String, dynamic>;
        print('Reverb config received: ${data['app_key']} at ${data['host']}:${data['port']}');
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
      print('Reverb already initialized');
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

      // Initialize ReverbClient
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
          print('Reverb connected successfully');
          subscribe('games');
        },
        onReconnecting: () {
          if (!_manualDisconnect) {
            print('Reverb reconnecting...');
          }
        },
        onDisconnected: () {
          _isInitialized = false;
          _isConnecting = false;
          _cancelChannelSubscriptions();
          _gamesChannel = null;
          // Null the client so .instance() creates a fresh one on the next
          // connect() call with the correct callbacks registered.
          _client = null;
          print('Reverb disconnected');
          _scheduleReconnect();
        },
        onError: (error) {
          print('Reverb connection error: $error');
          _isInitialized = false;
          _isConnecting = false;
          _cancelChannelSubscriptions();
          _gamesChannel = null;
          _client = null;
          _scheduleReconnect();
        },
      );

      // onConnected callback handles _isInitialized and subscribe('games').
      await _client!.connect();
      _isConnecting = false;
    } catch (e) {
      print('Failed to initialize Reverb: $e');
      _isInitialized = false;
      _isConnecting = false;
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
      // Cancel stale listeners before creating new ones so reconnects don't
      // pile up duplicate event handlers.
      _cancelChannelSubscriptions();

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
      Map<String, dynamic> gameData;

      if (data is String) {
        gameData = json.decode(data) as Map<String, dynamic>;
      } else if (data is Map<String, dynamic>) {
        gameData = data;
      } else {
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
      String gameId;

      if (data is String) {
        final parsedData = json.decode(data);
        if (parsedData is Map<String, dynamic>) {
          gameId = parsedData['game']['id']?.toString() ?? '';
        } else {
          gameId = data;
        }
      } else if (data is Map<String, dynamic>) {
        gameId = data['id']?.toString() ?? data['gameID']?.toString() ?? '';
      } else {
        print('Unknown deletion data format: ${data.runtimeType}');
        return;
      }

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

  /// Convert JSON to Game entity
  Game _gameFromJson(Map<String, dynamic> json) {
    return Game(
      id: json['id']?.toString() ?? '',
      gameID: json['gameID']?.toString(),
      name: json['name']?.toString() ?? 'Unnamed Game',
      description: json['description']?.toString(),
      icon: json['icon']?.toString(),
      logo: json['logo']?.toString(),
      headerImage: json['headerImage']?.toString(),
      imageCard: json['imageCard']?.toString(),
      heroImage: json['heroImage']?.toString(),
      imagePath: json['headerImage']?.toString() ?? json['imageCard']?.toString() ?? json['heroImage']?.toString(),
      archives: json['archives']?.toString(),
      type: json['type']?.toString(),
      installScript: json['install']?.toString(),
      uninstallScript: json['uninstall']?.toString(),
      playScript: json['play']?.toString(),
      needKeys: (json['needs_key'] as int?) == 1,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
      status: json['status']?.toString(),
      packages: (json['packages'] as List<dynamic>?)
          ?.map((p) => GamePackage.fromJson(p as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Disconnect from WebSocket
  Future<void> disconnect() async {
    try {
      _manualDisconnect = true;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _reconnectAttempts = 0;
      _cancelChannelSubscriptions();
      _gamesChannel = null;
      _client?.disconnect();
      _isInitialized = false;
      _isConnecting = false;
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
