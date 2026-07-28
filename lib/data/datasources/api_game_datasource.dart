import 'dart:convert';
import 'package:dio/dio.dart';
import '../../domain/entities/game.dart';
import '../../domain/entities/game_package.dart';
import '../services/auth_service.dart';
import '../services/reverb_websocket_service.dart';
import '../../core/utils/dio_client.dart';

class AutoAssignedGameKey {
  final int id;
  final String key;

  const AutoAssignedGameKey({required this.id, required this.key});
}

/// Data source for fetching games from the API
class ApiGameDataSource {
  final String baseUrl;
  final DioClient _dioClient;
  final AuthService _authService;
  final ReverbWebSocketService _webSocketService;

  /// Reverb WebSocket service — exposes connection status for dev tooling.
  ReverbWebSocketService get webSocketService => _webSocketService;

  ApiGameDataSource({required this.baseUrl, Dio? dio})
    : _dioClient = DioClient(baseUrl: baseUrl, dio: dio),
      _authService = AuthService(dio: dio),
      _webSocketService = ReverbWebSocketService(baseUrl: baseUrl, dio: dio);

  /// Initialize WebSocket connection
  Future<void> _initializeWebSocket() async {
    try {
      await _webSocketService.connect();
      print('WebSocket initialized for real-time game updates');
    } catch (e) {
      print('Failed to initialize WebSocket: $e');
    }
  }

  /// Ensure user is authenticated - call this proactively after server connection.
  /// Returns null on success, or an error message string on failure.
  Future<String?> ensureAuthenticated() async {
    try {
      // Check if token already exists
      final existingToken = await _authService.getToken();
      if (existingToken != null) {
        print('Auth token already exists');
        // Initialize WebSocket after confirming auth
        await _initializeWebSocket();
        return null;
      }

      // No token exists, perform machine login
      print('No auth token found, performing machine login...');
      await _authService.machineLogin(baseUrl);

      print('Machine login successful, token acquired');
      // Initialize WebSocket after successful authentication
      await _initializeWebSocket();
      return null;
    } catch (e) {
      final message = e is Exception ? e.toString().replaceFirst('Exception: ', '') : e.toString();
      print('Error during authentication: $message');
      return message;
    }
  }

  /// Stream of real-time game updates
  Stream<Game> get gameUpdates => _webSocketService.gameUpdates;

  /// Stream of game deletions (emits game IDs)
  Stream<String> get gameDeletions => _webSocketService.gameDeletions;

  /// Request a game server to start, or return its info if already running.
  ///
  /// Priority order (resolved server-side):
  /// 1. Any agent has it running → 200 with details (lowest player count wins)
  /// 2. Any agent has it starting → 202, client waits on WebSocket
  /// 3. Any agent has it stopped & is online → trigger start, return 202
  /// 4. No online agents → 503
  Future<GameServerInfo> getOrStartServer(String gameId) async {
    final uri = '/api/games/$gameId/get-or-start';
    final token = await _authService.getToken();
    final headers = <String, String>{'Accept': 'application/json', if (token != null) 'Authorization': 'Bearer $token'};
    try {
      final response = await _dioClient.post(uri, options: Options(headers: headers));
      final data = response.data as Map<String, dynamic>;

      if (response.statusCode == 200) {
        return GameServerInfo(
          ipAddress: data['ip_address'].toString(),
          serverPort: num.parse(
            (data['server_port'] ?? (throw FormatException('server_port is null'))).toString(),
          ).toInt(),
          maxPlayers: data['max_players'] != null ? num.parse(data['max_players'].toString()).toInt() : null,
          gameId: data['game_id'].toString(),
          status: data['status'].toString(),
        );
      }

      // 202 Accepted — server is booting; subscribe and wait.
      final channelName = data['channel'] as String;
      final rawEvent = data['event'] as String;
      // Strip leading dot if present (Laravel broadcast naming convention).
      final eventName = rawEvent.startsWith('.') ? rawEvent.substring(1) : rawEvent;
      return _webSocketService.waitForServerReady(channelName, eventName);
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) {
        final body = e.response?.data;
        final message = body is Map ? (body['message'] as String? ?? 'Agent is offline') : 'Agent is offline';
        throw GameServerOfflineException(message);
      }
      rethrow;
    }
  }

  /// Fetch all games from the /api/games endpoint
  Future<List<Game>> fetchGames() async {
    try {
      return await _fetchGamesWithAuth();
    } catch (e) {
      print('Error fetching games from API: $e');
      rethrow;
    }
  }

  /// Internal method to fetch games with authentication handling
  Future<List<Game>> _fetchGamesWithAuth({bool isRetry = false}) async {
    final uri = '/api/games';
    print('Fetching games from: $baseUrl$uri');
    final token = await _authService.getToken();
    print('Using token: ${token != null ? "[TOKEN EXISTS]" : "[NO TOKEN]"}');

    // Build headers with auth token if available
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    try {
      print('Making GET request to $uri');
      final response = await _dioClient.get(uri, options: Options(headers: headers));
      print('Response status: ${response.statusCode}');
      print(
        'Response body preview: ${response.data.toString().substring(0, response.data.toString().length > 200 ? 200 : response.data.toString().length)}',
      );

      final jsonData = response.data as Map<String, dynamic>;
      final data = jsonData['data'] as List<dynamic>;

      return data.map((gameJson) => _gameFromJson(gameJson)).toList();
    } on DioException catch (e) {
      print('Dio error: ${e.type} - ${e.message}');

      // Handle 401 Unauthorized - attempt machine login and retry
      if (e.response?.statusCode == 401 && !isRetry) {
        print('Received 401, attempting machine login...');
        final newToken = await _authService.machineLogin(baseUrl);

        if (newToken != null) {
          print('Machine login successful, retrying request...');
          return await _fetchGamesWithAuth(isRetry: true);
        } else {
          throw Exception('Authentication failed: Unable to login');
        }
      }

      throw ApiHttpException(
        statusCode: e.response?.statusCode ?? 0,
        reasonPhrase: e.response?.statusMessage,
        message: 'Failed to fetch games: ${e.message}',
      );
    } catch (e) {
      print('Unexpected error: $e');
      throw Exception('Failed to fetch games: $e');
    }
  }

  /// Fetch a single game by ID
  Future<Game?> fetchGameById(String id) async {
    try {
      final games = await fetchGames();
      return games.firstWhere(
        (game) => game.id == id || game.gameID == id,
        orElse: () => throw Exception('Game not found'),
      );
    } catch (e) {
      print('Error fetching game by ID: $e');
      return null;
    }
  }

  /// Auto-assign a game key for a game that requires keys
  Future<AutoAssignedGameKey?> fetchAutoAssignKey(String gameId) async {
    try {
      return await _fetchAutoAssignKeyWithAuth(gameId);
    } catch (e) {
      print('Error fetching auto-assign key for game $gameId: $e');
      rethrow;
    }
  }

  /// Internal method to fetch auto-assign key with authentication handling
  Future<AutoAssignedGameKey?> _fetchAutoAssignKeyWithAuth(String gameId, {bool isRetry = false}) async {
    final uri = '/api/games/$gameId/auto-assign-key';
    print('Fetching auto-assign key from: $baseUrl$uri');
    final token = await _authService.getToken();
    final machineId = await _authService.getMachineId();
    print('Using token: ${token != null ? "[TOKEN EXISTS]" : "[NO TOKEN]"}');
    print('Using machine_id: $machineId');

    // Build headers with auth token if available
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    // Build request body with machine_id
    final body = json.encode({'machine_id': machineId});

    try {
      print('Making POST request to $uri with body: $body');
      final response = await _dioClient.post(
        uri,
        data: body,
        options: Options(headers: headers),
      );
      print('Response status: ${response.statusCode}');
      print(
        'Response body preview: ${response.data.toString().substring(0, response.data.toString().length > 200 ? 200 : response.data.toString().length)}',
      );

      final jsonData = response.data as Map<String, dynamic>;
      final gameKey = jsonData['game_key'] as Map<String, dynamic>?;
      if (gameKey != null && gameKey['id'] != null && gameKey['key'] != null) {
        return AutoAssignedGameKey(id: int.parse(gameKey['id'].toString()), key: gameKey['key'] as String);
      }

      return null;
    } on DioException catch (e) {
      print('Dio error: ${e.type} - ${e.message}');

      // Handle 401 Unauthorized - attempt machine login and retry
      if (e.response?.statusCode == 401 && !isRetry) {
        print('Received 401, attempting machine login...');
        final newToken = await _authService.machineLogin(baseUrl);

        if (newToken != null) {
          print('Machine login successful, retrying request...');
          return await _fetchAutoAssignKeyWithAuth(gameId, isRetry: true);
        } else {
          throw Exception('Authentication failed: Unable to login');
        }
      }

      throw ApiHttpException(
        statusCode: e.response?.statusCode ?? 0,
        reasonPhrase: e.response?.statusMessage,
        message: 'Failed to fetch auto-assign key: ${e.message}',
      );
    } catch (e) {
      print('Unexpected error: $e');
      throw Exception('Failed to fetch auto-assign key: $e');
    }
  }

  /// Unassign a game key after the game has stopped
  Future<void> unassignGameKey(int gameKeyId) async {
    try {
      return await _unassignGameKeyWithAuth(gameKeyId);
    } catch (e) {
      print('Error unassigning game key $gameKeyId: $e');
      rethrow;
    }
  }

  /// Internal method to unassign game key with authentication handling
  Future<void> _unassignGameKeyWithAuth(int gameKeyId, {bool isRetry = false}) async {
    final uri = '/api/game-keys/$gameKeyId/unassign';
    print('Unassigning game key from: $baseUrl$uri');
    final token = await _authService.getToken();
    final machineId = await _authService.getMachineId();
    print('Using token: ${token != null ? "[TOKEN EXISTS]" : "[NO TOKEN]"}');
    print('Using machine_id: $machineId');

    // Build headers with auth token if available
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    // Build request body with machine_id
    final body = json.encode({'machine_id': machineId});

    try {
      print('Making POST request to $uri with body: $body');
      final response = await _dioClient.post(
        uri,
        data: body,
        options: Options(headers: headers),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        print('Successfully unassigned game key: $gameKeyId');
      } else {
        print('Failed to unassign game key: ${response.statusCode} ${response.statusMessage}');
        throw ApiHttpException(
          statusCode: response.statusCode ?? 0,
          reasonPhrase: response.statusMessage,
          message: 'Failed to unassign game key: ${response.statusCode} ${response.statusMessage}',
        );
      }
    } on DioException catch (e) {
      print('DioException during unassign: ${e.message}');
      print('Response data: ${e.response?.data}');
      print('Response status: ${e.response?.statusCode}');

      // Handle authentication errors
      if (e.response?.statusCode == 401 && !isRetry) {
        print('Authentication failed, attempting to refresh token...');
        try {
          final newToken = await _authService.machineLogin(baseUrl);
          if (newToken != null) {
            print('Token refreshed, retrying unassign for game key $gameKeyId...');
            return await _unassignGameKeyWithAuth(gameKeyId, isRetry: true);
          }
        } catch (refreshError) {
          print('Failed to refresh token: $refreshError');
        }
      }

      throw ApiHttpException(
        statusCode: e.response?.statusCode ?? 0,
        reasonPhrase: e.response?.statusMessage,
        message: 'Failed to unassign game key: ${e.message}',
      );
    } catch (e) {
      print('Unexpected error: $e');
      throw Exception('Failed to unassign game key: $e');
    }
  }

  /// Convert JSON to Game entity
  Game _gameFromJson(Map<String, dynamic> json) {
    return Game(
      id: json['id']?.toString() ?? '',
      gameID: json['game_id']?.toString(),
      name: json['name']?.toString() ?? 'Unnamed Game',
      description: json['description']?.toString(),
      icon: _buildImageUrl(json['icon']?.toString()),
      logo: _buildImageUrl(json['logo']?.toString()),
      headerImage: _buildImageUrl(json['headerImage']?.toString()),
      imageCard: _buildImageUrl(json['imageCard']?.toString()),
      heroImage: _buildImageUrl(json['heroImage']?.toString()),
      imagePath:
          _buildImageUrl(json['headerImage']?.toString()) ??
          _buildImageUrl(json['imageCard']?.toString()) ??
          _buildImageUrl(json['heroImage']?.toString()),
      archives: _buildImageUrl(json['archives']?.toString()),
      archivesSizeBytes: _parseInt(json['archives_size_bytes']),
      type: json['type']?.toString(),
      installScript: json['install']?.toString(),
      uninstallScript: json['uninstall']?.toString(),
      playScript: json['play']?.toString(),
      stopScript: json['stop']?.toString(),
      needKeys: (json['needs_key'] as int?) == 1,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
      status: json['status']?.toString(),
      packages: (json['packages'] as List<dynamic>?)
          ?.map((p) => GamePackage.fromJson(p as Map<String, dynamic>))
          .toList(),
    );
  }

  /// Build full image URL by prepending baseUrl if needed
  String? _buildImageUrl(String? path) {
    if (path == null || path.isEmpty) return null;

    // If already an absolute URL, return as-is
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }

    // Ensure path starts with /
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return '$baseUrl$normalizedPath';
  }

  int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  void dispose() {
    // Don't dispose AuthService - it's a singleton
    _webSocketService.dispose();
    _dioClient.dispose();
  }
}

class ApiHttpException implements Exception {
  final int statusCode;
  final String? reasonPhrase;
  final String message;

  ApiHttpException({required this.statusCode, this.reasonPhrase, required this.message});

  @override
  String toString() => '$message: $statusCode ${reasonPhrase ?? ''}'.trim();
}
