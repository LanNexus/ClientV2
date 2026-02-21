import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import '../../presentation/providers/server_provider.dart';
import 'auth_service.dart';

/// Service for syncing user data (username, avatar) with server
class UserSyncService {
  final AuthService _authService = AuthService();

  /// Check if local username differs from server username
  /// Returns true if they differ (needs sync)
  Future<bool> checkUsernameNeedsSync() async {
    try {
      final server = SelectedServer.server;
      if (server == null) return false;

      // Get local username
      final prefs = await SharedPreferences.getInstance();
      final localUsername = prefs.getString('user_name');

      if (localUsername == null || localUsername.isEmpty) {
        return false; // No local username to sync
      }

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Fetch user data from server
      final token = await _authService.getToken();
      final response = await http.get(
        Uri.parse('$baseUrl/api/user'),
        headers: {'Accept': 'application/json', if (token != null) 'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> userData = jsonDecode(response.body);
        final serverUsername = userData['name'] as String?;

        // Check if usernames differ
        return serverUsername != localUsername;
      }

      return false;
    } catch (e, stackTrace) {
      print('Error checking username sync status: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Checking username sync'}),
      );
      return false;
    }
  }

  /// Push local username to server
  Future<bool> pushUsernameToServer() async {
    try {
      final server = SelectedServer.server;
      if (server == null) {
        print('INFO: No server connected, username not synced');
        return false;
      }

      final prefs = await SharedPreferences.getInstance();
      final localUsername = prefs.getString('user_name');

      if (localUsername == null || localUsername.isEmpty) {
        print('WARNING: No local username to push');
        return false;
      }

      print('INFO: Syncing username "$localUsername" to server ${server.ipAddress}...');
      await _updateUserOnServer({'name': localUsername});
      print('SUCCESS: Username pushed to server successfully');
      return true;
    } catch (e, stackTrace) {
      print('ERROR: Failed to push username to server: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Pushing username to server'}),
      );
      return false;
    }
  }

  /// Update user data on server (can include name, avatar_config, or both)
  Future<void> _updateUserOnServer(Map<String, dynamic> userData) async {
    try {
      final server = SelectedServer.server;
      if (server == null) {
        print('No server selected, cannot update user');
        return;
      }

      // Build base URL
      String baseUrl;
      if ((server.protocol == 'https' && server.port == 443) || (server.protocol == 'http' && server.port == 80)) {
        baseUrl = '${server.protocol}://${server.ipAddress}';
      } else {
        baseUrl = '${server.protocol}://${server.ipAddress}:${server.port}';
      }

      // Send PATCH request to update user
      final token = await _authService.getToken();
      print('DEBUG: Sending PATCH to $baseUrl/api/user with token: ${token != null ? "present" : "missing"}');

      final response = await http.patch(
        Uri.parse('$baseUrl/api/user'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode(userData),
      );

      print('DEBUG: Server response: ${response.statusCode}');
      if (response.statusCode == 200) {
        print('SUCCESS: User data synced to server successfully');
        print('DEBUG: Response body: ${response.body}');
      } else {
        print('ERROR: Failed to sync user data to server: ${response.statusCode}');
        print('ERROR: Response body: ${response.body}');
      }
    } catch (e, stackTrace) {
      print('Error syncing user data to server: $e');
      await Sentry.captureException(
        e,
        stackTrace: stackTrace,
        hint: Hint.withMap({'context': 'Syncing user data to server'}),
      );
      // Don't throw - offline mode should still work
    }
  }

  /// Update both username and avatar config on server
  Future<bool> updateUserData({String? name, Map<String, dynamic>? avatarConfig}) async {
    try {
      final Map<String, dynamic> userData = {};

      if (name != null && name.isNotEmpty) {
        userData['name'] = name;
      }

      if (avatarConfig != null) {
        userData['avatar_config'] = avatarConfig;
      }

      if (userData.isEmpty) {
        print('No user data to update');
        return false;
      }

      await _updateUserOnServer(userData);
      return true;
    } catch (e) {
      print('Error updating user data: $e');
      return false;
    }
  }
}
