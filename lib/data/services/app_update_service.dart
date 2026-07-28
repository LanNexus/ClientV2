import 'dart:convert';

import 'package:desktop_updater/desktop_updater.dart';
import 'package:desktop_updater/updater_controller.dart';
import 'package:http/http.dart' as http;

/// Service for managing application updates using desktop_updater
///
/// CONFIGURATION INSTRUCTIONS:
/// ---------------------------
/// Before using this service, you need to:
///
/// 1. Create and host app-archive.json:
///    Host a JSON file at a public URL with release descriptors.
///    Example structure:
///    ```json
///    {
///      "schemaVersion": 3,
///      "appName": "LAN Nexus",
///      "items": [
///        {
///          "version": "2.1.0",
///          "buildNumber": 17,
///          "channel": "stable",
///          "mandatory": false,
///          "release": "https://deploy.lannexus.cloud/releases/2.1.0/windows/release.json",
///          "platform": "windows"
///        }
///      ]
///    }
///    ```
///
/// 2. Build and prepare updates:
///    ```bash
///    dart run desktop_updater:release publish --platform windows
///    ```
///
/// For more info: https://pub.dev/packages/desktop_updater
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._internal();
  factory AppUpdateService() => _instance;
  AppUpdateService._internal();

  DesktopUpdaterController? _controller;
  final _httpClient = http.Client();

  Uri? _activeManifestUrl;

  /// The URL of the server being used for updates (LAN or cloud).
  String? get activeSourceUrl => _activeManifestUrl?.toString();

  /// Creates a controller that prefers LAN-hosted `app-archive.json` and
  /// falls back to cloud when LAN is unavailable.
  ///
  /// [lanBaseUrl] is tried first (e.g. "http://lannexus.local" or a discovered
  /// server IP). Pass null to always use [cloudManifestUrl].
  Future<DesktopUpdaterController> getTrustedController({
    String? lanBaseUrl,
    String cloudManifestUrl = 'https://deploy.lannexus.cloud/app-archive.json',
  }) async {
    final selectedManifest = await _resolveManifestUrl(cloudManifestUrl: cloudManifestUrl, lanBaseUrl: lanBaseUrl);
    _activeManifestUrl = selectedManifest;
    _controller = DesktopUpdaterController(appArchiveUrl: selectedManifest, localization: _localization);
    return _controller!;
  }

  Future<void> dispose() async {
    _activeManifestUrl = null;
    _controller = null;
  }

  /// Returns the controller directly (no signature verification).
  /// Prefer [getTrustedController] for production use.
  DesktopUpdaterController getController(String appArchiveUrl) {
    _controller ??= DesktopUpdaterController(appArchiveUrl: Uri.parse(appArchiveUrl), localization: _localization);
    return _controller!;
  }

  /// Check if controller is initialized
  bool get isInitialized => _controller != null;

  Future<Uri> _resolveManifestUrl({required String cloudManifestUrl, String? lanBaseUrl}) async {
    final cloudUri = Uri.parse(cloudManifestUrl);
    final lanBase = lanBaseUrl?.trim();
    if (lanBase == null || lanBase.isEmpty) {
      return cloudUri;
    }

    final lanUri = Uri.parse(lanBase);
    final localManifestUri = Uri(
      scheme: lanUri.scheme,
      userInfo: lanUri.userInfo,
      host: lanUri.host,
      port: lanUri.hasPort ? lanUri.port : null,
      path: cloudUri.path,
    );

    final usable = await _isManifestUsable(localManifestUri);
    return usable ? localManifestUri : cloudUri;
  }

  Future<bool> _isManifestUsable(Uri manifestUri) async {
    try {
      final response = await _httpClient.get(manifestUri).timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) return false;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return false;
      if (decoded['schemaVersion'] != 3) return false;

      final items = decoded['items'];
      if (items is! List || items.isEmpty) return false;

      // Require at least one v3-style item with a release descriptor URL.
      for (final item in items) {
        if (item is Map<String, dynamic>) {
          final release = item['release']?.toString();
          if (release != null && release.isNotEmpty) return true;
        }
      }

      return false;
    } catch (_) {
      return false;
    }
  }

  static const _localization = DesktopUpdateLocalization(
    updateAvailableText: "Update Available",
    newVersionAvailableText: "{} {} is available",
    newVersionLongText:
        "New version is ready to download. Click the button below to start downloading. This will download {} MB of data.",
    restartText: "Restart to Update",
    warningTitleText: "Restart Required",
    restartWarningText:
        "A restart is required to complete the update installation.\nAny unsaved changes will be lost. Would you like to restart now?",
    warningCancelText: "Not Now",
    warningConfirmText: "Restart",
  );
}
