import '../../data/services/sip_backend_service.dart';
import '../entities/user.dart';
import '../entities/voip_server_config.dart';

/// SIP configuration singleton that holds all details needed for SIP registration
class SipConfiguration {
  static final SipConfiguration _instance = SipConfiguration._internal();

  factory SipConfiguration() => _instance;

  SipConfiguration._internal();

  String displayName = '';
  String username = '';
  String authUser = '';
  String password = '';
  String server = '';
  String sipDomain = '';
  String port = '';
  bool isWss = false;
  String? websocketUrl;

  /// Update fields
  void update({
    String? displayName,
    String? username,
    String? authUser,
    String? password,
    String? server,
    String? sipDomain,
    String? port,
    bool? isWss,
    String? websocketUrl,
  }) {
    if (displayName != null) this.displayName = displayName;
    if (username != null) this.username = username;
    if (authUser != null) this.authUser = authUser;
    if (password != null) this.password = password;
    if (server != null) this.server = server;
    if (sipDomain != null) this.sipDomain = sipDomain;
    if (port != null) this.port = port;
    if (isWss != null) this.isWss = isWss;
    if (websocketUrl != null) this.websocketUrl = websocketUrl;
  }

  /// Update with user credentials
  void updateFromUser(User user) {
    displayName = user.name;
    username = user.sipUsername ?? '';
    password = user.sipPassword ?? '';
  }

  /// Update with VoIP server config
  void updateFromVoipConfig(VoipServerConfig voipConfig) {
    server = voipConfig.host;
    sipDomain = voipConfig.sipDomain;
    port = voipConfig.websocket?.port ?? voipConfig.sipPort;
    isWss = voipConfig.websocket?.isSecure ?? voipConfig.wssEnabled;
    websocketUrl = voipConfig.websocketUrl;
  }

  /// Update from both user and VoIP config
  void updateFromUserAndVoipConfig({required User user, required VoipServerConfig voipConfig}) {
    displayName = user.name;
    username = user.sipUsername ?? '';
    authUser = ''; // Usually same as username, can be set later if needed
    password = user.sipPassword ?? '';
    server = voipConfig.host;
    sipDomain = voipConfig.sipDomain;
    port = voipConfig.websocket?.port ?? voipConfig.sipPort;
    isWss = voipConfig.websocket?.isSecure ?? voipConfig.wssEnabled;
    websocketUrl = voipConfig.websocketUrl;
  }

  /// Clear all configuration
  void clear() {
    displayName = '';
    username = '';
    authUser = '';
    password = '';
    server = '';
    sipDomain = '';
    port = '';
    isWss = false;
    websocketUrl = null;
  }

  /// Create a copy with modified fields (for backward compatibility)
  SipConfiguration copyWith({
    String? displayName,
    String? username,
    String? authUser,
    String? password,
    String? server,
    String? sipDomain,
    String? port,
    bool? isWss,
    String? websocketUrl,
  }) {
    update(
      displayName: displayName,
      username: username,
      authUser: authUser,
      password: password,
      server: server,
      sipDomain: sipDomain,
      port: port,
      isWss: isWss,
      websocketUrl: websocketUrl,
    );
    return this;
  }

  /// Convert to SipRegisterConfig for registration
  SipRegisterConfig toRegisterConfig() {
    return SipRegisterConfig(
      displayName: displayName,
      username: username,
      authUser: authUser.isNotEmpty ? authUser : username, // Default to username if authUser is empty
      password: password,
      server: server,
      sipDomain: sipDomain.isNotEmpty ? sipDomain : server, // Default to server if sipDomain is empty
      port: port,
      useSecureWebSocket: isWss,
      websocketUrl: websocketUrl,
    );
  }

  /// Check if configuration is valid (has required fields)
  bool get isValid {
    return username.isNotEmpty && password.isNotEmpty && server.isNotEmpty && port.isNotEmpty;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is SipConfiguration &&
        other.displayName == displayName &&
        other.username == username &&
        other.authUser == authUser &&
        other.password == password &&
        other.server == server &&
        other.sipDomain == sipDomain &&
        other.port == port &&
        other.isWss == isWss &&
        other.websocketUrl == websocketUrl;
  }

  @override
  int get hashCode {
    return displayName.hashCode ^
        username.hashCode ^
        authUser.hashCode ^
        password.hashCode ^
        server.hashCode ^
        sipDomain.hashCode ^
        port.hashCode ^
        isWss.hashCode ^
        websocketUrl.hashCode;
  }

  @override
  String toString() {
    return 'SipConfiguration(displayName: $displayName, username: $username, server: $server, port: $port, isWss: $isWss, sipDomain: $sipDomain)';
  }
}
