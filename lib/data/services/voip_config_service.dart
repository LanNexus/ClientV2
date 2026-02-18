import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/dio_client.dart';
import '../../domain/entities/voip_server_config.dart';
import 'auth_service.dart';

/// Service for fetching and caching VoIP server configuration
class VoipConfigService {
  static const String _cachedConfigKey = 'voip_server_config';
  static const String _cachedConfigTimestampKey = 'voip_server_config_timestamp';
  static const Duration _cacheExpiration = Duration(hours: 1);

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

        // Cache the config
        await _cacheConfig(config);

        return config;
      }

      print('VoipConfigService: Failed to fetch config - ${response.statusCode}');
      return null;
    } catch (e) {
      print('VoipConfigService: Error fetching config: $e');
      return null;
    }
  }

  /// Get cached config if available and not expired
  Future<VoipServerConfig?> getCachedConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(_cachedConfigKey);
      final timestamp = prefs.getInt(_cachedConfigTimestampKey);

      if (cachedJson == null || timestamp == null) {
        return null;
      }

      final cacheTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
      final now = DateTime.now();

      if (now.difference(cacheTime) > _cacheExpiration) {
        print('VoipConfigService: Cached config expired');
        return null;
      }

      final json = jsonDecode(cachedJson) as Map<String, dynamic>;
      return VoipServerConfig.fromJson({'data': json});
    } catch (e) {
      print('VoipConfigService: Error reading cached config: $e');
      return null;
    }
  }

  /// Cache the VoIP config
  Future<void> _cacheConfig(VoipServerConfig config) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedConfigKey, jsonEncode(config.toJson()));
      await prefs.setInt(_cachedConfigTimestampKey, DateTime.now().millisecondsSinceEpoch);
    } catch (e) {
      print('VoipConfigService: Error caching config: $e');
    }
  }

  /// Clear cached config
  Future<void> clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cachedConfigKey);
      await prefs.remove(_cachedConfigTimestampKey);
    } catch (e) {
      print('VoipConfigService: Error clearing cache: $e');
    }
  }

  /// Get config from cache or fetch from server
  Future<VoipServerConfig?> getConfig(String baseUrl) async {
    // Try cache first
    final cached = await getCachedConfig();
    if (cached != null) {
      print('VoipConfigService: Using cached config');
      return cached;
    }

    // Fetch from server
    return await fetchConfig(baseUrl);
  }
}
