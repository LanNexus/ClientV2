import '../../core/utils/dio_client.dart';
import '../services/auth_service.dart';
import '../services/app_settings_service.dart';
import '../services/sip_backend_service.dart';
import '../services/voip_config_service.dart';
import '../../presentation/providers/server_provider.dart';

/// Service for handling automatic SIP registration based on user credentials
class SipAutoRegistrationService {
  final AuthService _authService;
  final AppSettingsService _settingsService;
  final SipBackendService _sipBackend;
  late final VoipConfigService _voipConfigService;

  SipAutoRegistrationService({
    required AuthService authService,
    required AppSettingsService settingsService,
    required SipBackendService sipBackend,
  }) : _authService = authService,
       _settingsService = settingsService,
       _sipBackend = sipBackend {
    _voipConfigService = VoipConfigService(
      dioClient: DioClient(baseUrl: ''),
      authService: authService,
    );
  }

  /// Attempt to register SIP if user has valid credentials
  /// Returns true if registration was attempted, false otherwise
  Future<bool> autoRegisterIfPossible() async {
    try {
      final user = _authService.currentUser;

      if (user == null) {
        return false;
      }

      // Check if user has valid SIP credentials
      if (!user.hasSipCredentials) {
        return false;
      }

      // Build baseUrl from selected server
      final server = SelectedServer.server;
      if (server == null) {
        print('SIP auto-registration: No server selected');
        return false;
      }

      final baseUrl = server.port == '80' || server.port == '443'
          ? '${server.protocol}://${server.ipAddress}'
          : '${server.protocol}://${server.ipAddress}:${server.port}';

      // Fetch VoIP server config from API
      final voipConfig = await _voipConfigService.getConfig(baseUrl);
      if (voipConfig == null) {
        print('SIP auto-registration: Failed to fetch VoIP server config, using defaults');
        // Fall back to stored settings if API call fails
        final sipSettings = await _settingsService.getSipSettings();
        return await _registerWithSettings(user, sipSettings);
      }

      print('SIP auto-registration: Using server-provided config - ${voipConfig.host}');

      // Create registration config with server-provided settings and user credentials
      final config = SipRegisterConfig(
        displayName: user.name,
        username: user.sipUsername!,
        authUser: user.sipUsername!,
        password: user.sipPassword!,
        server: voipConfig.host,
        sipDomain: voipConfig.sipDomain,
        port: voipConfig.websocket?.port ?? '8089', // Port from websocket config or default
        useSecureWebSocket: voipConfig.wssEnabled,
        websocketUrl: voipConfig.websocketUrl, // Use full websocket URL from server
      );

      // Register with SIP
      await _sipBackend.register(config);

      // Server-provided config is used directly, no need to cache
      return true;
    } catch (e) {
      print('Error during SIP auto-registration: $e');
      return false;
    }
  }

  /// Register using stored settings as fallback
  Future<bool> _registerWithSettings(dynamic user, SipSettings sipSettings) async {
    try {
      final config = SipRegisterConfig(
        displayName: user.name,
        username: user.sipUsername!,
        authUser: user.sipUsername!,
        password: user.sipPassword!,
        server: sipSettings.server,
        sipDomain: sipSettings.sipDomain,
        port: sipSettings.port,
        useSecureWebSocket: sipSettings.useSecureWebSocket,
      );

      await _sipBackend.register(config);
      return true;
    } catch (e) {
      print('Error during SIP registration with settings: $e');
      return false;
    }
  }

  /// Unregister SIP when user logs out
  Future<void> unregister() async {
    try {
      await _sipBackend.unregister();
    } catch (e) {
      print('Error during SIP unregistration: $e');
    }
  }
}
