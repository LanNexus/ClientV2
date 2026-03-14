import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/dio_client.dart';
import '../../core/utils/registry_utils.dart';
import '../../domain/entities/user.dart';
import 'sip_backend_service.dart';

/// Service for handling authentication with the server
class AuthService {
  static const String _tokenKey = 'auth_token';
  static const String _machineIdKey = 'machine_id';

  // Singleton pattern
  static final AuthService _instance = AuthService._internal();
  factory AuthService({Dio? dio}) {
    if (dio != null) {
      _instance._dioClient = DioClient(baseUrl: '', dio: dio);
    }
    return _instance;
  }
  AuthService._internal() : _dioClient = DioClient(baseUrl: '') {
    _cleanupOldPersistedToken();
  }

  /// Clean up any old persisted tokens from SharedPreferences (one-time migration)
  Future<void> _cleanupOldPersistedToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(_tokenKey)) {
        await prefs.remove(_tokenKey);
        print('Removed old persisted auth token from storage');
      }
    } catch (e) {
      print('Error cleaning up old token: $e');
    }
  }

  DioClient _dioClient;
  final StreamController<User?> _userController = StreamController<User?>.broadcast();
  User? _currentUser; // In-memory only, not persisted
  String? _authToken; // In-memory session token, cleared on disconnect

  /// Stream that broadcasts when user data changes
  Stream<User?> get userStream => _userController.stream;

  /// Get current user (in-memory only, not persisted)
  User? get currentUser => _currentUser;

  /// Get the auth token from memory (session-only, not persisted)
  Future<String?> getToken() async {
    return _authToken;
  }

  /// Store the auth token in memory (session-only, not persisted)
  Future<void> setToken(String token) async {
    _authToken = token;
    print('Auth token stored in session memory (not persisted)');
  }

  /// Clear the auth token from memory
  Future<void> clearToken() async {
    _authToken = null;
    print('Auth token cleared from session memory');
  }

  /// Get or generate a unique machine ID
  /// Uses platform-specific hardware identifiers:
  /// - Windows: MachineGuid from registry
  /// - macOS: Hardware UUID
  /// - Linux: machine-id
  /// Falls back to hostname-timestamp if platform ID unavailable
  Future<String> getMachineId() async {
    final prefs = await SharedPreferences.getInstance();

    // Debug: Show all stored keys
    print('DEBUG: All SharedPreferences keys: ${prefs.getKeys()}');

    String? machineId = prefs.getString(_machineIdKey);
    print('DEBUG: Current stored machine ID: $machineId');

    // Check if we need to migrate from old format (hostname-timestamp) to hardware ID
    bool needsUpgrade = false;
    if (machineId != null && machineId.isNotEmpty) {
      // Old format contains a dash and looks like "hostname-1234567890"
      // New hardware IDs are UUIDs or machine-ids (different format)
      final parts = machineId.split('-');
      if (parts.length == 2 && int.tryParse(parts[1]) != null) {
        // This is an old-style ID (hostname-timestamp), upgrade it
        needsUpgrade = true;
        print('DEBUG: Old format detected (${parts[0]}-${parts[1]}), upgrading...');
      }
    }

    if (machineId == null || machineId.isEmpty || needsUpgrade) {
      // Try to get platform-specific unique identifier
      final platformId = await getPlatformMachineId();
      print('DEBUG: Platform ID retrieved: $platformId');

      if (platformId != null && platformId.isNotEmpty) {
        machineId = platformId;
        print('DEBUG: Using platform ID (hardware-based)');
      } else {
        // Fallback: Generate a unique machine ID based on computer name and timestamp
        final computerName = Platform.localHostname;
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        machineId = '$computerName-$timestamp';
        print('DEBUG: Using fallback hostname-timestamp');
      }

      await prefs.setString(_machineIdKey, machineId);
      print('DEBUG: Saved new machine ID: $machineId');
      print(
        'DEBUG: Machine ID is stored in Windows Registry at: HKCU\\Software\\lan_nexus (with prefix: ln.$_machineIdKey)',
      );
    }

    return machineId;
  }

  /// Get the device name
  String getDeviceName() {
    return Platform.localHostname;
  }

  /// Get the user's name from SharedPreferences (defaults to computer name if not set)
  Future<String> getUserName() async {
    final prefs = await SharedPreferences.getInstance();
    final username = prefs.getString('user_name');
    return username ?? Platform.localHostname;
  }

  /// Perform machine login and return the token
  Future<String?> machineLogin(String baseUrl) async {
    try {
      final machineId = await getMachineId();
      final deviceName = getDeviceName();
      final userName = await getUserName();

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
          // Set user data in memory and broadcast to stream
          if (responseData['user'] != null) {
            final user = User.fromJson(responseData['user'] as Map<String, dynamic>);
            setUser(user);
          }
          return token;
        }
      }

      final statusCode = response.statusCode;
      final statusMessage = response.statusMessage ?? 'Unknown error';
      // Try to extract a server-provided message from the response body
      String? serverMessage;
      try {
        final body = response.data;
        if (body is Map<String, dynamic>) {
          serverMessage = (body['message'] ?? body['error'] ?? body['detail'])?.toString();
        }
      } catch (_) {}
      final detail = serverMessage != null ? '$serverMessage (HTTP $statusCode)' : 'HTTP $statusCode $statusMessage';
      print('Machine login failed: $detail');
      throw Exception(detail);
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? ((e.response!.data as Map)['message'] ??
                    (e.response!.data as Map)['error'] ??
                    (e.response!.data as Map)['detail'])
                ?.toString()
          : null;
      final detail = msg ?? e.message ?? e.type.toString();
      print('Error during machine login: $detail');
      throw Exception(detail);
    } catch (e) {
      print('Error during machine login: $e');
      rethrow;
    }
  }

  /// Set user data (in-memory only, not persisted)
  void setUser(User user) {
    _currentUser = user;
    // Broadcast the new user data
    _userController.add(user);
  }

  /// Clear the user data
  void clearUser() {
    _currentUser = null;
    // Broadcast that user is cleared
    _userController.add(null);
  }

  /// Clean up when disconnecting from server (going back to Server Discovery)
  Future<void> dispose(SipBackendService sipBackend) async {
    try {
      // Unregister SIP if user has credentials
      if (_currentUser != null && _currentUser!.hasSipCredentials) {
        await sipBackend.unregister();
      }
    } catch (e) {
      print('Error unregistering SIP during disconnect: $e');
    }

    // Clear user and token
    clearUser();
    await clearToken();

    // Note: Do NOT close StreamController - singleton needs to be reusable
  }
}
