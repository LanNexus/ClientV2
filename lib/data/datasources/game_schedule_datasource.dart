import 'dart:convert';
import 'package:dio/dio.dart';
import '../../domain/entities/game_schedule.dart';
import '../services/auth_service.dart';
import '../../core/utils/dio_client.dart';

class GameScheduleDataSource {
  final DioClient _dioClient;
  final AuthService authService;
  final String baseUrl;

  GameScheduleDataSource({required this.baseUrl, AuthService? authService, Dio? dio})
    : _dioClient = DioClient(baseUrl: baseUrl, dio: dio),
      authService = authService ?? AuthService();

  Future<GameSchedulesResponse> fetchGameSchedules({int page = 1, int perPage = 50}) async {
    try {
      final token = await authService.getToken();
      final uri = '/api/game-schedules';
      final queryParameters = {'page': page.toString(), 'per_page': perPage.toString()};

      final headers = {'Accept': 'application/json', if (token != null) 'Authorization': 'Bearer $token'};

      final response = await _dioClient.get(
        uri,
        queryParameters: queryParameters,
        options: Options(headers: headers),
      );

      if (response.statusCode == 200) {
        final jsonData = response.data as Map<String, dynamic>;
        return GameSchedulesResponse.fromJson(jsonData);
      } else {
        throw Exception('Failed to fetch game schedules: ${response.statusCode} ${response.statusMessage}');
      }
    } catch (e) {
      throw Exception('Error fetching game schedules: $e');
    }
  }

  void dispose() {
    _dioClient.dispose();
  }
}
