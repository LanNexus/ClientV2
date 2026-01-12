import 'dart:async';
import 'dart:convert';
import 'package:pusher_reverb_flutter/pusher_reverb_flutter.dart';
import 'package:http/http.dart' as http;
import '../../domain/entities/game.dart';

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
  late final StreamController<Game> _gameUpdateController;
  late final StreamController<String> _gameDeletionController;
  final String baseUrl;
  final http.Client client;
  bool _isInitialized = false;

  ReverbWebSocketService({required this.baseUrl, http.Client? client})
    : client = client ?? http.Client() {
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
      final uri = Uri.parse('$baseUrl/api/server/reverb');
      print('Fetching Reverb config from: $uri');

      final response = await client.get(
        uri,
        headers: {'Accept': 'application/json'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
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
    if (_isInitialized) {
      print('Reverb already initialized');
      return;
    }

    try {
      // Fetch Reverb configuration from the server
      final config = await _fetchReverbConfig();
      if (config == null) {
        print('Cannot connect: Failed to fetch Reverb config');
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
      );

      await _client!.connect();
      _isInitialized = true;

      print('Reverb connected successfully');

      // Subscribe to games channel
      await subscribe('games');
    } catch (e) {
      print('Failed to initialize Reverb: $e');
      _isInitialized = false;
    }
  }

  /// Subscribe to the games channel
  Future<void> subscribe(String channelName) async {
    if (!_isInitialized || _client == null) {
      print('Cannot subscribe: Reverb not initialized');
      return;
    }

    try {
      print('Subscribing to channel: $channelName');
      _gamesChannel = _client!.subscribeToChannel(channelName);
      _gamesChannel!.stream.listen((event) {
        print('Received event: ${event.eventName} with data: ${event.data}');
        if (event.eventName == 'games.created' ||
            event.eventName == 'games.updated') {
          print('Received event: ${event.eventName} with data: ${event.data}');
        }

        print('Event on channel $channelName: ${event.eventName}');
      });
      // Listen to events on this channel
      _gamesChannel!.on('game.updated').listen((event) {
        print('Game updated event received: ${event.data}');
        _handleGameEvent(event.data, 'updated');
      });

      _gamesChannel!.on('game.created').listen((event) {
        _handleGameEvent(event.data, 'created');
      });

      _gamesChannel!.on('game.deleted').listen((event) {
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
      imagePath:
          json['headerImage']?.toString() ??
          json['imageCard']?.toString() ??
          json['heroImage']?.toString(),
      archives: json['archives']?.toString(),
      type: json['type']?.toString(),
      installScript: json['install']?.toString(),
      uninstallScript: json['uninstall']?.toString(),
      playScript: json['play']?.toString(),
      needKeys: json['needKeys'] as bool? ?? false,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
      status: json['status']?.toString(),
    );
  }

  /// Disconnect from WebSocket
  Future<void> disconnect() async {
    try {
      _client?.disconnect();
      _isInitialized = false;
    } catch (e) {
      print('Error disconnecting Reverb: $e');
    }
  }

  /// Dispose of resources
  void dispose() {
    disconnect();
    _gameUpdateController.close();
    _gameDeletionController.close();
    client.close();
  }
}
