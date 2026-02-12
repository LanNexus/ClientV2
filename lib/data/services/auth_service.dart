import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/dio_client.dart';

/// Service for handling authentication with the server
class AuthService {
  static const String _tokenKey = 'auth_token';
  static const String _machineIdKey = 'machine_id';
  static const String _userKey = 'auth_user';

  final DioClient _dioClient;

  AuthService({Dio? dio}) : _dioClient = DioClient(baseUrl: '', dio: dio);

  /// Get the stored auth token
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  /// Store the auth token
  Future<void> setToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  /// Clear the auth token
  Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
  }

  /// Get or generate a unique machine ID
  Future<String> getMachineId() async {
    final prefs = await SharedPreferences.getInstance();
    String? machineId = prefs.getString(_machineIdKey);

    if (machineId == null || machineId.isEmpty) {
      // Generate a unique machine ID based on computer name and timestamp
      final computerName = Platform.localHostname;
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      machineId = '$computerName-$timestamp';
      await prefs.setString(_machineIdKey, machineId);
    }

    return machineId;
  }

  /// Get the device name
  String getDeviceName() {
    return Platform.localHostname;
  }

  /// Get the user's name (defaults to computer name)
  String getUserName() {
    return Platform.localHostname;
  }

  /// Perform machine login and return the token
  Future<String?> machineLogin(String baseUrl) async {
    try {
      final machineId = await getMachineId();
      final deviceName = getDeviceName();
      final userName = getUserName();

      final uri = '$baseUrl/api/auth/machine-login';
      final data = json.encode({'machine_id': machineId, 'device_name': deviceName, 'name': userName});

      final response = await _dioClient.postWithBaseUrl(
        uri,
        data: data,
        options: Options(headers: {'Content-Type': 'application/json'}),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final responseData = response.data as Map<String, dynamic>;
        final token = responseData['token'] as String?;

        if (token != null) {
          await setToken(token);
          // Optionally store user data
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_userKey, json.encode(responseData['user']));
          return token;
        }
      }

      print('Machine login failed: ${response.statusCode} ${response.statusMessage}');
      return null;
    } catch (e) {
      print('Error during machine login: $e');
      return null;
    }
  }

  /// Get the stored user data
  Future<Map<String, dynamic>?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    final userJson = prefs.getString(_userKey);
    if (userJson != null) {
      return json.decode(userJson) as Map<String, dynamic>;
    }
    return null;
  }

  void dispose() {
    _dioClient.dispose();
  }
}
