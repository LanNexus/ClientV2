import 'package:dio/dio.dart';
import '../../domain/entities/game.dart';
import '../../core/utils/dio_client.dart';

/// Data source for fetching games from the LAN Nexus API.
class ApiGameDataSource {
  final String baseUrl;
  final DioClient _dioClient;

  ApiGameDataSource({required this.baseUrl, Dio? dio}) : _dioClient = DioClient(baseUrl: baseUrl, dio: dio);

  /// Fetch every page from the public games endpoint.
  Future<List<Game>> fetchGames() async {
    final games = <Game>[];
    var page = 1;
    var totalPages = 1;

    do {
      try {
        final response = await _dioClient.get<Map<String, dynamic>>(
          '/api/v1/games',
          queryParameters: {'page': page, 'perPage': 100},
        );
        final body = response.data;
        final items = body?['items'];
        final meta = body?['meta'];
        if (items is! List || meta is! Map<String, dynamic>) {
          throw const FormatException('Invalid games response from server');
        }

        games.addAll(
          items.map((item) {
            if (item is! Map<String, dynamic>) {
              throw const FormatException('Invalid game resource in games response');
            }
            return _gameFromJson(item);
          }),
        );

        totalPages = _parseInt(meta['totalPages']) ?? page;
        page++;
      } on DioException catch (e) {
        throw _apiException('Failed to fetch games', e);
      }
    } while (page <= totalPages);

    return games;
  }

  /// Fetch a game by its server ID.
  Future<Game?> fetchGameById(String id) async {
    try {
      final response = await _dioClient.get<Map<String, dynamic>>('/api/v1/games/$id');
      final body = response.data;
      if (body == null) {
        throw const FormatException('Invalid game response from server');
      }
      return _gameFromJson(body);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      throw _apiException('Failed to fetch game $id', e);
    }
  }

  Game _gameFromJson(Map<String, dynamic> json) {
    final headerImage = _buildImageUrl(json['headerImage']?.toString());
    final imageCard = _buildImageUrl(json['imageCard']?.toString());
    final heroImage = _buildImageUrl(json['heroImage']?.toString());

    return Game(
      id: json['id']?.toString() ?? '',
      gameID: json['steamAppId']?.toString(),
      name: json['name']?.toString() ?? 'Unnamed Game',
      description: json['description']?.toString(),
      icon: _buildImageUrl(json['icon']?.toString()),
      logo: _buildImageUrl(json['logo']?.toString()),
      headerImage: headerImage,
      imageCard: imageCard,
      heroImage: heroImage,
      imagePath: headerImage ?? imageCard ?? heroImage,
      archives: _buildImageUrl(json['archive']?.toString()),
      type: json['type']?.toString(),
      installScript: json['install']?.toString(),
      uninstallScript: json['uninstall']?.toString(),
      playScript: json['play']?.toString(),
      stopScript: json['stop']?.toString(),
      needKeys: json['needsKey'] == true,
      executable: json['executable']?.toString(),
      executables: (json['executables'] as List<dynamic>?)?.map((e) => e.toString()).toList(),
      status: json['status']?.toString(),
    );
  }

  String? _buildImageUrl(String? path) {
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return '$baseUrl$normalizedPath';
  }

  int? _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  ApiHttpException _apiException(String message, DioException error) {
    return ApiHttpException(
      statusCode: error.response?.statusCode ?? 0,
      reasonPhrase: error.response?.statusMessage,
      message: '$message: ${error.message}',
    );
  }

  void dispose() {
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
