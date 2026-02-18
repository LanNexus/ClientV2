import 'dart:async';
import 'package:flutter/foundation.dart';
import 'auth_service.dart';
import 'app_settings_service.dart';
import 'sip_auto_registration_service.dart';
import 'sip_backend_service.dart';
import 'sip_bridges_websocket_service.dart';

/// Coordinates automatic SIP registration and bridges connection when user data becomes available
class UserSipCoordinatorService {
  final AuthService _authService;
  final AppSettingsService _settingsService;
  final SipBackendService _sipBackend;
  StreamSubscription<dynamic>? _userSubscription;

  UserSipCoordinatorService({
    required AuthService authService,
    required AppSettingsService settingsService,
    required SipBackendService sipBackend,
  }) : _authService = authService,
       _settingsService = settingsService,
       _sipBackend = sipBackend;

  /// Start listening to user changes and auto-register SIP when user data arrives
  void startListening() {
    // User data is not persisted, so only listen for stream updates
    _userSubscription = _authService.userStream.listen((user) async {
      if (user != null && user.hasSipCredentials) {
        debugPrint('User data received with SIP credentials, initiating SIP services...');
        await _attemptSipRegistration();
        await _connectBridgesWebSocket();
      }
    }, cancelOnError: false);
  }

  Future<void> _attemptSipRegistration() async {
    try {
      final sipAutoReg = SipAutoRegistrationService(
        authService: _authService,
        settingsService: _settingsService,
        sipBackend: _sipBackend,
      );

      final registered = await sipAutoReg.autoRegisterIfPossible();
      if (registered) {
        debugPrint('SIP auto-registration successful');
      } else {
        debugPrint('SIP auto-registration skipped (no credentials or already registered)');
      }
    } catch (e) {
      debugPrint('SIP auto-registration failed: $e');
    }
  }

  Future<void> _connectBridgesWebSocket() async {
    try {
      final bridgesService = SipBridgesWebSocketService.instance;
      debugPrint('Connecting to SIP bridges websocket...');
      await bridgesService.connect();
      bridgesService.requestBridges();
      debugPrint('SIP bridges websocket connected and bridges requested');
    } catch (e) {
      debugPrint('Failed to connect SIP bridges websocket: $e');
    }
  }

  void dispose() {
    _userSubscription?.cancel();
  }
}
