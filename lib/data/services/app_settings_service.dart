import 'package:shared_preferences/shared_preferences.dart';

class AppSettingsService {
  static const String _closeToTrayKey = 'close_to_tray';
  static const String _statsTrackingKey = 'stats_tracking';
  static const String _showInstalledOnlyKey = 'show_installed_only';
  static const String _sentryErrorReportingKey = 'sentry_error_reporting';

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
}
