import 'package:shared_preferences/shared_preferences.dart';

class SipSettings {
  final String displayName;
  final String username;
  final String authUser;
  final String password;
  final String server;
  final String sipDomain;
  final String port;
  final bool useSecureWebSocket;

  const SipSettings({
    required this.displayName,
    required this.username,
    required this.authUser,
    required this.password,
    required this.server,
    required this.sipDomain,
    required this.port,
    required this.useSecureWebSocket,
  });
}

class AppSettingsService {
  static const String _setupCompletedKey = 'setup_completed';
  static const String _closeToTrayKey = 'close_to_tray';
  static const String _statsTrackingKey = 'stats_tracking';
  static const String _showInstalledOnlyKey = 'show_installed_only';
  static const String _sentryErrorReportingKey = 'sentry_error_reporting';
  static const String _sipDisplayNameKey = 'sip_display_name';
  static const String _sipUsernameKey = 'sip_username';
  static const String _sipAuthUserKey = 'sip_auth_user';
  static const String _sipPasswordKey = 'sip_password';
  static const String _sipServerKey = 'sip_server';
  static const String _sipDomainKey = 'sip_domain';
  static const String _sipPortKey = 'sip_port';
  static const String _sipUseSecureWebSocketKey = 'sip_use_secure_websocket';
  static const String _sidebarCollapsedKey = 'sidebar_collapsed';

  Future<bool> getSetupCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_setupCompletedKey) ?? false; // Default to false (not completed)
  }

  Future<void> setSetupCompleted(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_setupCompletedKey, value);
  }

  Future<bool> getCloseToTray() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_closeToTrayKey) ?? true; // Default to true
  }

  Future<void> setCloseToTray(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_closeToTrayKey, value);
  }

  Future<bool> getStatsTracking() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_statsTrackingKey) ?? true; // Default to true (enabled)
  }

  Future<void> setStatsTracking(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_statsTrackingKey, value);
  }

  Future<bool> getShowInstalledOnly() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_showInstalledOnlyKey) ?? false; // Default to false (show all)
  }

  Future<void> setShowInstalledOnly(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showInstalledOnlyKey, value);
  }

  Future<bool> getSentryErrorReporting() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_sentryErrorReportingKey) ?? true; // Default to true (enabled)
  }

  Future<void> setSentryErrorReporting(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_sentryErrorReportingKey, value);
  }

  Future<bool> getSidebarCollapsed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_sidebarCollapsedKey) ?? false;
  }

  Future<void> setSidebarCollapsed(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_sidebarCollapsedKey, value);
  }

  Future<SipSettings> getSipSettings() async {
    final prefs = await SharedPreferences.getInstance();
    return SipSettings(
      displayName: prefs.getString(_sipDisplayNameKey) ?? '',
      username: prefs.getString(_sipUsernameKey) ?? '',
      authUser: prefs.getString(_sipAuthUserKey) ?? '',
      password: prefs.getString(_sipPasswordKey) ?? '',
      server: prefs.getString(_sipServerKey) ?? '',
      sipDomain: prefs.getString(_sipDomainKey) ?? '',
      port: prefs.getString(_sipPortKey) ?? '',
      useSecureWebSocket: prefs.getBool(_sipUseSecureWebSocketKey) ?? false,
    );
  }

  Future<void> setSipSettings(SipSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sipDisplayNameKey, settings.displayName);
    await prefs.setString(_sipUsernameKey, settings.username);
    await prefs.setString(_sipAuthUserKey, settings.authUser);
    await prefs.setString(_sipPasswordKey, settings.password);
    await prefs.setString(_sipServerKey, settings.server);
    await prefs.setString(_sipDomainKey, settings.sipDomain);
    await prefs.setString(_sipPortKey, settings.port);
    await prefs.setBool(_sipUseSecureWebSocketKey, settings.useSecureWebSocket);
  }
}
