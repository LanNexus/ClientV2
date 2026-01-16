import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../domain/entities/game_schedule.dart';
import '../services/auth_service.dart';

class GameScheduleDataSource {
  final http.Client client;
  final AuthService authService;
  final String baseUrl;

  GameScheduleDataSource({required this.baseUrl, AuthService? authService, http.Client? client})
    : client = client ?? http.Client(),
      authService = authService ?? AuthService();

  Future<GameSchedulesResponse> fetchGameSchedules({int page = 1, int perPage = 50}) async {
    try {
      final token = await authService.getToken();
      final uri = Uri.parse(
        '$baseUrl/api/game-schedules',
      ).replace(queryParameters: {'page': page.toString(), 'per_page': perPage.toString()});

      final headers = {'Accept': 'application/json', if (token != null) 'Authorization': 'Bearer $token'};

      final response = await client.get(uri, headers: headers);

      if (response.statusCode == 200) {
        final jsonData = json.decode(response.body) as Map<String, dynamic>;
        return GameSchedulesResponse.fromJson(jsonData);
      } else {
        throw Exception('Failed to fetch game schedules: ${response.statusCode} ${response.reasonPhrase}');
      }
    } catch (e) {
      throw Exception('Error fetching game schedules: $e');
    }
  }

  void dispose() {
    client.close();
  }
}
