import 'package:dio/dio.dart';
import '../../core/utils/dio_client.dart';
import '../../domain/entities/voip_server_config.dart';
import 'auth_service.dart';

/// Service for fetching VoIP server configuration
class VoipConfigService {
  final DioClient _dioClient;
  final AuthService _authService;

  VoipConfigService({required DioClient dioClient, required AuthService authService})
    : _dioClient = dioClient,
      _authService = authService;

  /// Fetch VoIP server configuration from the API
  Future<VoipServerConfig?> fetchConfig(String baseUrl) async {
    try {
      final token = await _authService.getToken();
      if (token == null) {
        print('VoipConfigService: No auth token available');
        return null;
      }

      final uri = '$baseUrl/api/voip/server-connection';
      print('VoipConfigService: Fetching config from $uri');

      final response = await _dioClient.getWithBaseUrl(
        uri,
        options: Options(headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'}),
      );

      if (response.statusCode == 200) {
        final config = VoipServerConfig.fromJson(response.data as Map<String, dynamic>);
        print('VoipConfigService: Config received - host: ${config.host}, port: ${config.sipPort}');
        return config;
      }

      print('VoipConfigService: Failed to fetch config - ${response.statusCode}');
      return null;
    } catch (e) {
      print('VoipConfigService: Error fetching config: $e');
      return null;
    }
  }
}
