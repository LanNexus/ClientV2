import 'dart:async';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/utils/registry_utils.dart';
import '../../domain/entities/user.dart';
import 'sip_backend_service.dart';

/// Service for handling authentication with the server
class AuthService {
  static const String _machineIdKey = 'machine_id';

  // Singleton pattern
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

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
