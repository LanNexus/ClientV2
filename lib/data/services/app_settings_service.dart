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

class AudioSettings {
  final String? inputDeviceId;
  final String? outputDeviceId;
  final double micGain;
  final double speakerVolume;

  const AudioSettings({
    this.inputDeviceId,
    this.outputDeviceId,
    required this.micGain,
    required this.speakerVolume,
  });

  AudioSettings copyWith({
    String? inputDeviceId,
    String? outputDeviceId,
    double? micGain,
    double? speakerVolume,
    bool clearInputDeviceId = false,
    bool clearOutputDeviceId = false,
  }) {
    return AudioSettings(
      inputDeviceId: clearInputDeviceId
          ? null
          : (inputDeviceId ?? this.inputDeviceId),
      outputDeviceId: clearOutputDeviceId
          ? null
          : (outputDeviceId ?? this.outputDeviceId),
      micGain: micGain ?? this.micGain,
      speakerVolume: speakerVolume ?? this.speakerVolume,
    );
  }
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
  static const String _dashboardLayoutModeKey = 'dashboard_layout_mode';
  static const String _dashboardLibraryFilterKey = 'dashboard_library_filter';
  static const String _umuLauncherModeKey = 'umu_launcher_mode';
  static const String _umuLauncherPathKey = 'umu_launcher_path';

  static const String _audioInputDeviceIdKey = 'audio_input_device_id';
  static const String _audioOutputDeviceIdKey = 'audio_output_device_id';
  static const String _audioMicGainKey = 'audio_mic_gain';
  static const String _audioSpeakerVolumeKey = 'audio_speaker_volume';

  Future<bool> getSetupCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_setupCompletedKey) ??
        false; // Default to false (not completed)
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
    return prefs.getBool(_statsTrackingKey) ??
        true; // Default to true (enabled)
  }

  Future<void> setStatsTracking(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_statsTrackingKey, value);
  }

  Future<bool> getShowInstalledOnly() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_showInstalledOnlyKey) ??
        false; // Default to false (show all)
  }

  Future<void> setShowInstalledOnly(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showInstalledOnlyKey, value);
  }

  Future<bool> getSentryErrorReporting() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_sentryErrorReportingKey) ??
        true; // Default to true (enabled)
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

  Future<String> getDashboardLayoutMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_dashboardLayoutModeKey) ?? 'cards';
  }

  Future<void> setDashboardLayoutMode(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dashboardLayoutModeKey, value);
  }

  Future<String> getDashboardLibraryFilter() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_dashboardLibraryFilterKey) ?? 'platform';
  }

  Future<void> setDashboardLibraryFilter(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dashboardLibraryFilterKey, value);
  }

  Future<String> getUmuLauncherMode() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString(_umuLauncherModeKey) ?? 'automatic';
    return const {'automatic', 'local', 'system', 'custom'}.contains(mode)
        ? mode
        : 'automatic';
  }

  Future<void> setUmuLauncherMode(String mode) async {
    if (!const {'automatic', 'local', 'system', 'custom'}.contains(mode)) {
      throw ArgumentError.value(mode, 'mode');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_umuLauncherModeKey, mode);
  }

  Future<String?> getUmuLauncherPath() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_umuLauncherPathKey)?.trim();
    return path == null || path.isEmpty ? null : path;
  }

  Future<void> setUmuLauncherPath(String? path) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = path?.trim();
    if (normalized == null || normalized.isEmpty) {
      await prefs.remove(_umuLauncherPathKey);
    } else {
      await prefs.setString(_umuLauncherPathKey, normalized);
    }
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

  Future<AudioSettings> getAudioSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final inputDeviceId = prefs.getString(_audioInputDeviceIdKey);
    final outputDeviceId = prefs.getString(_audioOutputDeviceIdKey);
    final micGain = prefs.getDouble(_audioMicGainKey) ?? 1.0;
    final speakerVolume = prefs.getDouble(_audioSpeakerVolumeKey) ?? 0.8;

    return AudioSettings(
      inputDeviceId: (inputDeviceId == null || inputDeviceId.trim().isEmpty)
          ? null
          : inputDeviceId,
      outputDeviceId: (outputDeviceId == null || outputDeviceId.trim().isEmpty)
          ? null
          : outputDeviceId,
      micGain: micGain.clamp(0.0, 2.0),
      speakerVolume: speakerVolume.clamp(0.0, 1.0),
    );
  }

  Future<void> setAudioSettings(AudioSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    final input = settings.inputDeviceId?.trim();
    final output = settings.outputDeviceId?.trim();

    if (input == null || input.isEmpty) {
      await prefs.remove(_audioInputDeviceIdKey);
    } else {
      await prefs.setString(_audioInputDeviceIdKey, input);
    }

    if (output == null || output.isEmpty) {
      await prefs.remove(_audioOutputDeviceIdKey);
    } else {
      await prefs.setString(_audioOutputDeviceIdKey, output);
    }

    await prefs.setDouble(_audioMicGainKey, settings.micGain.clamp(0.0, 2.0));
    await prefs.setDouble(
      _audioSpeakerVolumeKey,
      settings.speakerVolume.clamp(0.0, 1.0),
    );
  }
}
