import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';

import '../../domain/entities/game.dart';
import '../../domain/entities/game_package.dart';
import '../../domain/entities/game_platform.dart';
import '../services/auth_service.dart';
import '../services/reverb_websocket_service.dart';
import '../services/game_websocket_service.dart';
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
  late final GameWebSocketService _webSocketService;
  final ReverbWebSocketService _legacyWebSocketService;
  StreamSubscription<dynamic>? _sessionSubscription;

  /// Native LAN Nexus WebSocket status for developer tooling.
  GameWebSocketService get webSocketService => _webSocketService;
  Stream<void> get scheduleSyncRequests =>
      _webSocketService.scheduleSyncRequests;

  ApiGameDataSource({required this.baseUrl, Dio? dio, AuthService? authService})
    : _dioClient = DioClient(baseUrl: baseUrl, dio: dio),
      _authService = authService ?? AuthService(),
      _legacyWebSocketService = ReverbWebSocketService(
        baseUrl: baseUrl,
        dio: dio,
      ) {
    _webSocketService = GameWebSocketService(
      baseUrl: baseUrl,
      sessionToken: () => _authService.webSocketToken(baseUrl),
    );
    _sessionSubscription = _authService.userStream.listen((user) {
      if (user == null ||
          _authService.activeOrigin != AuthService.canonicalOrigin(baseUrl)) {
        unawaited(_webSocketService.disconnect());
      }
    });
  }

  Future<void> startLiveUpdates() => _webSocketService.connect();

  /// Ensure user is authenticated - call this proactively after server connection.
  /// Returns null on success, or an error message string on failure.
  Future<String?> ensureAuthenticated({
    ConfirmServer? confirm,
    void Function(String)? onStatus,
  }) async {
    try {
      // Check if token already exists
      final existingToken = await _authService.getToken(baseUrl: baseUrl);
      if (existingToken != null) {
        print('Auth token already exists');
        return null;
      }

      await _authService.connect(baseUrl, confirm: confirm, onStatus: onStatus);
      return null;
    } catch (e) {
      final message = e is Exception
          ? e.toString().replaceFirst('Exception: ', '')
          : e.toString();
      print('Error during authentication: $message');
      return message;
    }
  }

  /// Stream of real-time game updates
  Stream<Game> get gameUpdates =>
      _webSocketService.gameUpdates.map(_gameFromJson);

  /// Stream of game deletions (emits game IDs)
  Stream<String> get gameDeletions => _webSocketService.gameDeletions;
  Stream<void> get gameSyncRequests => _webSocketService.syncRequests;

  /// Request a game server to start, or return its info if already running.
  ///
  /// Priority order (resolved server-side):
  /// 1. Any agent has it running → 200 with details (lowest player count wins)
  /// 2. Any agent has it starting → 202, client waits on WebSocket
  /// 3. Any agent has it stopped & is online → trigger start, return 202
  /// 4. No online agents → 503
  Future<GameServerInfo> getOrStartServer(String gameId) async {
    final uri = '/api/games/$gameId/get-or-start';
    final token = await _authService.getToken(baseUrl: baseUrl);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
    try {
      final response = await _dioClient.post(
        uri,
        options: Options(headers: headers),
      );
      final data = response.data as Map<String, dynamic>;

      if (response.statusCode == 200) {
        return GameServerInfo(
          ipAddress: data['ip_address'].toString(),
          serverPort: num.parse(
            (data['server_port'] ??
                    (throw FormatException('server_port is null')))
                .toString(),
          ).toInt(),
          maxPlayers: data['max_players'] != null
              ? num.parse(data['max_players'].toString()).toInt()
              : null,
          gameId: data['game_id'].toString(),
          status: data['status'].toString(),
        );
      }

      // 202 Accepted — server is booting; subscribe and wait.
      final channelName = data['channel'] as String;
      final rawEvent = data['event'] as String;
      // Strip leading dot if present (Laravel broadcast naming convention).
      final eventName = rawEvent.startsWith('.')
          ? rawEvent.substring(1)
          : rawEvent;
      return _legacyWebSocketService.waitForServerReady(channelName, eventName);
    } on DioException catch (e) {
      if (e.response?.statusCode == 503) {
        final body = e.response?.data;
        final message = body is Map
            ? (body['message'] as String? ?? 'Agent is offline')
            : 'Agent is offline';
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
    try {
      final token = await _authService.getToken(baseUrl: baseUrl);
      if (token == null) {
        throw const DesktopAuthException(
          'Connect to this server before browsing games.',
        );
      }
      final result = <Game>[];
      var page = 1;
      var totalPages = 1;
      do {
        final response = await _dioClient.get(
          '/api/v1/games',
          queryParameters: {'page': page, 'perPage': 100},
          options: Options(
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          ),
        );
        final jsonData = response.data as Map<String, dynamic>;
        final items = jsonData['items'] as List<dynamic>;
        result.addAll(
          items.map((game) => _gameFromJson(game as Map<String, dynamic>)),
        );
        totalPages =
            ((jsonData['meta'] as Map<String, dynamic>)['totalPages'] as num)
                .toInt();
        if (page < totalPages && items.isEmpty) {
          throw const FormatException('Invalid game pagination');
        }
        page++;
      } while (page <= totalPages);
      return result;
    } on DioException catch (e) {
      print('Dio error: ${e.type} - ${e.message}');

      // Reconnect once only; network failures must never recreate an account.
      if (e.response?.statusCode == 401 && !isRetry) {
        await _authService.reconnect(baseUrl);
        return await _fetchGamesWithAuth(isRetry: true);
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
  Future<AutoAssignedGameKey?> _fetchAutoAssignKeyWithAuth(
    String gameId, {
    bool isRetry = false,
  }) async {
    final uri = '/api/games/$gameId/auto-assign-key';
    print('Fetching auto-assign key from: $baseUrl$uri');
    final token = await _authService.getToken(baseUrl: baseUrl);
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
        return AutoAssignedGameKey(
          id: int.parse(gameKey['id'].toString()),
          key: gameKey['key'] as String,
        );
      }

      return null;
    } on DioException catch (e) {
      print('Dio error: ${e.type} - ${e.message}');

      // Reconnect once after a rejected session.
      if (e.response?.statusCode == 401 && !isRetry) {
        await _authService.reconnect(baseUrl);
        return await _fetchAutoAssignKeyWithAuth(gameId, isRetry: true);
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
  Future<void> _unassignGameKeyWithAuth(
    int gameKeyId, {
    bool isRetry = false,
  }) async {
    final uri = '/api/game-keys/$gameKeyId/unassign';
    print('Unassigning game key from: $baseUrl$uri');
    final token = await _authService.getToken(baseUrl: baseUrl);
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
        print(
          'Failed to unassign game key: ${response.statusCode} ${response.statusMessage}',
        );
        throw ApiHttpException(
          statusCode: response.statusCode ?? 0,
          reasonPhrase: response.statusMessage,
          message:
              'Failed to unassign game key: ${response.statusCode} ${response.statusMessage}',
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
          await _authService.reconnect(baseUrl);
          return await _unassignGameKeyWithAuth(gameKeyId, isRetry: true);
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
    final platform = resolveGamePlatform(json);
    final rawType = json['type']?.toString().trim().toLowerCase() ?? '';
    const externalTypes = {'steam', 'epic', 'gog'};
    final resolvedType =
        platform?.type ??
        (externalTypes.contains(rawType)
            ? 'custom'
            : (rawType.isEmpty ? 'custom' : rawType));
    return Game(
      id: json['id']?.toString() ?? '',
      gameID: platform?.id ?? (json['gameId'] ?? json['game_id'])?.toString(),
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
      archives: _buildImageUrl(
        (json['archive'] ?? json['archives'])?.toString(),
      ),
      archivesSizeBytes: _parseInt(
        json['archiveSizeBytes'] ?? json['archives_size_bytes'],
      ),
      type: resolvedType,
      installScript: json['install']?.toString(),
      uninstallScript: json['uninstall']?.toString(),
      playScript: json['play']?.toString(),
      joinScript: (json['join'] ?? json['joinScript'] ?? json['join_script'])
          ?.toString(),
      launchOptions: (json['launchOptions'] ?? json['launch_options'])
          ?.toString(),
      stopScript: json['stop']?.toString(),
      needKeys:
          json['needsKey'] == true ||
          json['needs_key'] == 1 ||
          json['needs_key'] == true,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)
          ?.map((e) => e.toString())
          .toList(),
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
    _sessionSubscription?.cancel();
    unawaited(_webSocketService.dispose());
    _legacyWebSocketService.dispose();
    _dioClient.dispose();
  }

  /// Fetch the servers currently available for a game.
  Future<List<GameServerInfo>> fetchGameServers(String gameId) async {
    final token = await _authService.getToken(baseUrl: baseUrl);
    if (token == null) {
      throw const DesktopAuthException(
        'Connect to this server before browsing game servers.',
      );
    }

    final response = await _dioClient.get(
      '/api/v1/games/${Uri.encodeComponent(gameId)}/servers',
      queryParameters: {'status': 'running'},
      options: Options(
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    );
    final raw = response.data;
    final List<dynamic> items;
    if (raw is List) {
      items = raw;
    } else if (raw is Map<String, dynamic>) {
      items =
          raw['items'] as List<dynamic>? ??
          raw['data'] as List<dynamic>? ??
          const [];
    } else {
      throw const FormatException('Invalid game servers response');
    }

    return items
        .whereType<Map>()
        .where(
          (item) =>
              (item['ip_address'] ?? item['ipAddress'] ?? item['host']) !=
                  null &&
              (item['server_port'] ?? item['serverPort'] ?? item['port']) !=
                  null,
        )
        .map((item) => _gameServerFromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<String?> fetchGameJoinScript(String gameId) async {
    final token = await _authService.getToken(baseUrl: baseUrl);
    if (token == null) {
      throw const DesktopAuthException(
        'Connect to this server before joining a game server.',
      );
    }

    final response = await _dioClient.get<Map<String, dynamic>>(
      '/api/v1/games/${Uri.encodeComponent(gameId)}',
      options: Options(
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
          'Cache-Control': 'no-cache',
        },
      ),
    );
    final data = response.data;
    if (data == null) {
      throw const FormatException('The game response was empty.');
    }
    final game = _gameFromJson(data);
    if (game.id != gameId) {
      throw const FormatException(
        'The game response did not match the selection.',
      );
    }
    return game.joinScript;
  }

  Future<GameServerInfo> fetchGameServerConnection(
    String gameId,
    String serverId,
  ) async {
    final token = await _authService.getToken(baseUrl: baseUrl);
    if (token == null) {
      throw const DesktopAuthException(
        'Connect to this server before joining a game server.',
      );
    }
    try {
      final response = await _dioClient.get(
        '/api/v1/games/${Uri.encodeComponent(gameId)}/servers/'
        '${Uri.encodeComponent(serverId)}/connection',
        options: Options(
          receiveTimeout: const Duration(seconds: 15),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
      final server = _gameServerFromJson(
        Map<String, dynamic>.from(response.data as Map),
      );
      if (server.joinLink?.isNotEmpty != true) {
        throw const FormatException('The server did not provide a join link.');
      }
      return server;
    } on DioException catch (error) {
      final data = error.response?.data;
      final message = data is Map ? data['message'] : null;
      throw Exception(
        message is String ? message : 'Could not get a server join link.',
      );
    }
  }

  GameServerInfo _gameServerFromJson(Map<String, dynamic> json) {
    final rawIp = json['ip_address'] ?? json['ipAddress'] ?? json['host'];
    final rawPort = json['server_port'] ?? json['serverPort'] ?? json['port'];
    if (rawIp == null || rawPort == null) {
      throw const FormatException('Server response is missing address details');
    }

    return GameServerInfo(
      id: (json['id'] ?? json['server_id'] ?? json['serverId'])?.toString(),
      name: (json['name'] ?? json['server_name'] ?? json['serverName'])
          ?.toString(),
      ipAddress: rawIp.toString(),
      serverPort: int.parse(rawPort.toString()),
      maxPlayers: (json['max_players'] ?? json['maxPlayers']) == null
          ? null
          : int.parse((json['max_players'] ?? json['maxPlayers']).toString()),
      currentPlayers:
          (json['current_players'] ??
                  json['player_count'] ??
                  json['currentPlayers']) ==
              null
          ? null
          : int.parse(
              (json['current_players'] ??
                      json['player_count'] ??
                      json['currentPlayers'])
                  .toString(),
            ),
      gameId: (json['game_id'] ?? json['gameId'])?.toString() ?? '',
      status: (json['status'] ?? 'running').toString(),
      address: json['address']?.toString(),
      requiresJoinLink: json['requiresJoinLink'] == true,
      joinLink: json['joinLink'] as String?,
    );
  }
}

class ApiHttpException implements Exception {
  final int statusCode;
  final String? reasonPhrase;
  final String message;

  ApiHttpException({
    required this.statusCode,
    this.reasonPhrase,
    required this.message,
  });

  @override
  String toString() => '$message: $statusCode ${reasonPhrase ?? ''}'.trim();
}
