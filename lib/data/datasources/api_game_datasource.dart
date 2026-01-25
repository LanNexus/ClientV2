import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../domain/entities/game.dart';
import '../services/auth_service.dart';
import '../services/reverb_websocket_service.dart';

/// Data source for fetching games from the API
class ApiGameDataSource {
  final String baseUrl;
  final http.Client? client;
  final AuthService _authService;
  final ReverbWebSocketService _webSocketService;

  ApiGameDataSource({required this.baseUrl, http.Client? client})
    : client = client ?? http.Client(),
      _authService = AuthService(client: client),
      _webSocketService = ReverbWebSocketService(baseUrl: baseUrl, client: client) {
    // Connect to WebSocket when datasource is created
    _initializeWebSocket();
  }

  /// Initialize WebSocket connection
  Future<void> _initializeWebSocket() async {
    try {
      await _webSocketService.connect();
      print('WebSocket initialized for real-time game updates');
    } catch (e) {
      print('Failed to initialize WebSocket: $e');
    }
  }

  /// Stream of real-time game updates
  Stream<Game> get gameUpdates => _webSocketService.gameUpdates;

  /// Stream of game deletions (emits game IDs)
  Stream<String> get gameDeletions => _webSocketService.gameDeletions;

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
    final uri = Uri.parse('$baseUrl/api/games');
    print('Fetching games from: $uri');
    final token = await _authService.getToken();
    print('Using token: ${token != null ? "[TOKEN EXISTS]" : "[NO TOKEN]"}');

    // Build headers with auth token if available
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    print('Making GET request to $uri');
    final response = await client!.get(uri, headers: headers);
    print('Response status: ${response.statusCode}');
    print(
      'Response body preview: ${response.body.substring(0, response.body.length > 200 ? 200 : response.body.length)}',
    );

    // Handle 401 Unauthorized - attempt machine login and retry
    if (response.statusCode == 401 && !isRetry) {
      print('Received 401, attempting machine login...');
      final newToken = await _authService.machineLogin(baseUrl);

      if (newToken != null) {
        print('Machine login successful, retrying request...');
        return await _fetchGamesWithAuth(isRetry: true);
      } else {
        throw Exception('Authentication failed: Unable to login');
      }
    }

    if (response.statusCode != 200) {
      throw ApiHttpException(
        statusCode: response.statusCode,
        reasonPhrase: response.reasonPhrase,
        message: 'Failed to fetch games',
      );
    }

    final jsonData = json.decode(response.body) as Map<String, dynamic>;
    final data = jsonData['data'] as List<dynamic>;

    return data.map((gameJson) => _gameFromJson(gameJson)).toList();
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
      type: json['type']?.toString(),
      installScript: json['install']?.toString(),
      uninstallScript: json['uninstall']?.toString(),
      playScript: json['play']?.toString(),
      needKeys: json['needKeys'] as bool? ?? false,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
      status: json['status']?.toString(),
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

  void dispose() {
    _authService.dispose();
    _webSocketService.dispose();
    client?.close();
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
