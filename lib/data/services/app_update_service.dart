import 'package:desktop_updater/desktop_updater.dart';
import 'package:desktop_updater/updater_controller.dart';

import 'trusted_update_proxy_service.dart';

/// Service for managing application updates using desktop_updater
///
/// CONFIGURATION INSTRUCTIONS:
/// ---------------------------
/// Before using this service, you need to:
///
/// 1. Create app-archive.json file:
///    Host a JSON file at a public URL with your app version information.
///    Example structure:
///    ```json
///    {
///      "appName": "LAN Nexus",
///      "description": "Game launcher for LAN parties",
///      "items": [
///        {
///          "version": "1.0.1",
///          "shortVersion": 2,
///          "changes": [
///            {"type": "feat", "message": "Added new features"},
///            {"type": "fix", "message": "Bug fixes"}
///          ],
///          "date": "2026-01-20",
///          "mandatory": false,
///          "url": "https://yoursite.com/archive/lan_nexus/1.0.1+2-windows",
///          "platform": "windows"
///        }
///      ]
///    }
///    ```
///
/// 2. Build and prepare updates:
///    ```bash
///    # Update version in pubspec.yaml first
///    dart run desktop_updater:release windows
///    dart run desktop_updater:archive windows
///    # Upload the generated dist folder to your server
///    ```
///
/// 3. The URL in app-archive.json should point to the folder containing:
///    - The built application files
///    - Must be directly accessible (public URL)
///
/// For more info: https://pub.dev/packages/desktop_updater
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._internal();
  factory AppUpdateService() => _instance;
  AppUpdateService._internal();

  DesktopUpdaterController? _controller;
  TrustedUpdateProxyService? _proxyService;

  /// Stream of Ed25519 signature results emitted each time hashes.json is fetched.
  /// Null if no trusted controller is active.
  Stream<bool>? get sigStatusStream => _proxyService?.sigStatusStream;

  /// The result of the most recent signature verification. Null = not yet checked.
  bool? get latestSigResult => _proxyService?.latestSigResult;

  /// The URL of the server being used for updates (LAN or cloud).
  String? get activeSourceUrl => _proxyService?.activeSourceUrl;

  /// Creates a controller backed by a trusted localhost proxy that verifies
  /// the Ed25519 signature on hashes.json and Blake2b on every file.
  ///
  /// [lanBaseUrl] is tried first (e.g. "http://lannexus.local" or a discovered
  /// server IP). Pass null to always use [cloudManifestUrl].
  Future<DesktopUpdaterController> getTrustedController({
    String? lanBaseUrl,
    String cloudManifestUrl = 'https://deploy.lannexus.cloud/app-archive.json',
  }) async {
    await _proxyService?.stop();
    _proxyService = TrustedUpdateProxyService(cloudManifestUrl: cloudManifestUrl, lanBaseUrl: lanBaseUrl);
    final proxyManifestUrl = await _proxyService!.start();

    _controller = DesktopUpdaterController(appArchiveUrl: proxyManifestUrl, localization: _localization);
    return _controller!;
  }

  Future<void> dispose() async {
    await _proxyService?.stop();
    _proxyService = null;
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
