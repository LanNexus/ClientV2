import 'dart:convert';
import 'dart:io';

import 'package:desktop_updater/desktop_updater.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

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
  static final _recoveryStore = _FileUpdateRecoveryStore();

  static const _expectedPackageId = 'online.lan-nexus';
  static const _trustedReleasePublicKeysJson = String.fromEnvironment('UPDATE_TRUSTED_PUBLIC_KEYS_JSON');
  static const defaultCloudManifestUrl = 'https://github.com/LanNexus/ClientV2/releases/latest/download/app-archive.json';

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
    String cloudManifestUrl = defaultCloudManifestUrl,
  }) async {
    final selectedManifest = await _resolveManifestUrl(cloudManifestUrl: cloudManifestUrl, lanBaseUrl: lanBaseUrl);
    _activeManifestUrl = selectedManifest;
    _controller = _createController(selectedManifest);
    return _controller!;
  }

  Future<void> dispose() async {
    _activeManifestUrl = null;
    _controller = null;
  }

  /// Returns the controller for an explicitly selected manifest URL.
  DesktopUpdaterController getController(String appArchiveUrl) {
    _controller ??= _createController(Uri.parse(appArchiveUrl));
    return _controller!;
  }

  DesktopUpdaterController _createController(Uri appArchiveUrl) {
    if (_trustedReleasePublicKeysJson.isEmpty) {
      throw StateError(
        'Update signing keys are not configured. Provide UPDATE_TRUSTED_PUBLIC_KEYS_JSON at build time.',
      );
    }

    final decodedKeys = jsonDecode(_trustedReleasePublicKeysJson);
    if (decodedKeys is! Map<String, dynamic> || decodedKeys.values.any((value) => value is! String)) {
      throw const FormatException('UPDATE_TRUSTED_PUBLIC_KEYS_JSON must be a JSON object of key IDs to base64 keys.');
    }

    final trustedReleasePublicKeys = decodedKeys.map((key, value) => MapEntry(key, value as String));
    return DesktopUpdaterController(
      appArchiveUrl: appArchiveUrl,
      expectedPackageId: _expectedPackageId,
      recoveryStore: _recoveryStore,
      trustedReleasePublicKeys: trustedReleasePublicKeys,
      localization: _localization,
    );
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
      path: '/app-archive.json',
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

class _FileUpdateRecoveryStore implements UpdateRecoveryStore {
  @override
  Future<UpdateInstallRecoveryMarker?> readPendingInstall({required String channel}) async {
    final file = await _fileFor(channel);
    final backup = File('${file.path}.bak');
    final source = await file.exists() ? file : backup;
    if (!await source.exists()) return null;

    final decoded = jsonDecode(await source.readAsString());
    if (decoded is! Map<String, dynamic> || decoded['channel'] != channel) {
      throw const FormatException('Invalid pending update recovery marker.');
    }

    return UpdateInstallRecoveryMarker(
      createdAt: DateTime.parse(decoded['createdAt'] as String),
      packageVersion: decoded['packageVersion'] as String,
      platform: decoded['platform'] as String,
      channel: channel,
      appVersion: decoded['appVersion'] as String?,
      updateVersion: decoded['updateVersion'] as String?,
      updateBuildNumber: decoded['updateBuildNumber'] as int?,
      expectedPackageId: decoded['expectedPackageId'] as String?,
      stagingPath: decoded['stagingPath'] as String?,
      stageProvenanceSha256: decoded['stageProvenanceSha256'] as String?,
      diagnosticsText: decoded['diagnosticsText'] as String?,
      transactionId: decoded['transactionId'] as String?,
    );
  }

  @override
  Future<void> writePendingInstall(UpdateInstallRecoveryMarker marker) async {
    final file = await _fileFor(marker.channel);
    final backup = File('${file.path}.bak');
    final temporary = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    final json = jsonEncode({
      'createdAt': marker.createdAt.toUtc().toIso8601String(),
      'packageVersion': marker.packageVersion,
      'platform': marker.platform,
      'channel': marker.channel,
      'appVersion': marker.appVersion,
      'updateVersion': marker.updateVersion,
      'updateBuildNumber': marker.updateBuildNumber,
      'expectedPackageId': marker.expectedPackageId,
      'stagingPath': marker.stagingPath,
      'stageProvenanceSha256': marker.stageProvenanceSha256,
      'diagnosticsText': marker.diagnosticsText,
      'transactionId': marker.transactionId,
    });

    await temporary.writeAsString(json, flush: true);
    if (await backup.exists()) await backup.delete();
    if (await file.exists()) await file.rename(backup.path);

    try {
      await temporary.rename(file.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (!await file.exists() && await backup.exists()) await backup.rename(file.path);
      rethrow;
    }
  }

  @override
  Future<void> clearPendingInstall({required String channel}) async {
    final file = await _fileFor(channel);
    final backup = File('${file.path}.bak');
    if (await file.exists()) await file.delete();
    if (await backup.exists()) await backup.delete();
  }

  Future<File> _fileFor(String channel) async {
    final appDirectory = await getApplicationSupportDirectory();
    final encodedChannel = base64Url.encode(utf8.encode(channel)).replaceAll('=', '');
    final directory = Directory(path.join(appDirectory.path, 'update_recovery'));
    await directory.create(recursive: true);
    return File(path.join(directory.path, 'pending_$encodedChannel.json'));
  }
}
