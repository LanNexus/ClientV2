import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import '../../domain/entities/game_package.dart';
import 'auth_service.dart';
import 'js_script_executor_service.dart';

/// Downloads prerequisite packages and runs their JS install scripts.
///
/// Each package is downloaded to a temp directory, then its [installScript]
/// is executed with two context variables:
///   packageFile     - full path to the downloaded file
///   packageLocation - directory that contains the downloaded file
///
/// Scripts can call `extractArchive` and `runInstaller` via the JS bridge.
class PackageInstallService {
  final AuthService _authService;
  final JsScriptExecutorService _scriptExecutor;

  PackageInstallService({AuthService? authService, JsScriptExecutorService? scriptExecutor})
    : _authService = authService ?? AuthService(),
      _scriptExecutor = scriptExecutor ?? JsScriptExecutorService();

  // ---------------------------------------------------------------------------
  // Public API
  // ---------------------------------------------------------------------------

  /// Downloads and installs each package sequentially.
  /// Packages are run in order since later ones may depend on earlier ones.
  ///
  /// [onPackageProgress] is called repeatedly during each package download:
  ///   (received, total, packageName, packageIndex, totalPackages)
  /// [onStatusUpdate] receives plain-text status messages.
  Future<void> installPackages(
    List<GamePackage> packages, {
    void Function(String)? onStatusUpdate,
    void Function(int received, int total, String packageName, int packageIndex, int totalPackages)? onPackageProgress,
  }) async {
    for (int i = 0; i < packages.length; i++) {
      await _downloadAndInstall(
        packages[i],
        packageIndex: i,
        totalPackages: packages.length,
        onStatusUpdate: onStatusUpdate,
        onPackageProgress: onPackageProgress,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<void> _downloadAndInstall(
    GamePackage package, {
    required int packageIndex,
    required int totalPackages,
    void Function(String)? onStatusUpdate,
    void Function(int received, int total, String packageName, int packageIndex, int totalPackages)? onPackageProgress,
  }) async {
    if (package.installScript == null || package.installScript!.trim().isEmpty) {
      print('[PACKAGE] Skipping "${package.name}": no install_script defined');
      return;
    }

    final tempDir = Directory.systemTemp;
    final downloadPath = path.join(tempDir.path, package.filename);

    print('[PACKAGE] ════════════════════════════════════════');
    print('[PACKAGE] Installing: ${package.name}${package.version != null ? " v${package.version}" : ""}');
    print('[PACKAGE] URL: ${package.url}');
    print('[PACKAGE] Download path: $downloadPath');
    print('[PACKAGE] ════════════════════════════════════════');

    try {
      // --- Download --------------------------------------------------------
      onStatusUpdate?.call('Downloading package: ${package.name}...');

      final token = await _authService.tokenForUrl(package.url);
      final request = http.Request('GET', Uri.parse(package.url));
      request.followRedirects = false;
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
        print('[PACKAGE] Added Authorization header');
      }

      final response = await request.send();

      if (response.statusCode != 200) {
        throw Exception(
          'Failed to download package "${package.name}": HTTP ${response.statusCode} ${response.reasonPhrase}',
        );
      }

      final file = File(downloadPath);
      await file.parent.create(recursive: true);

      // Stream the download so we can report byte-level progress.
      final totalBytes = response.contentLength ?? 0;
      int receivedBytes = 0;
      final sink = file.openWrite();
      try {
        final download = response.stream.map((chunk) {
          receivedBytes += chunk.length;
          onPackageProgress?.call(receivedBytes, totalBytes, package.name, packageIndex, totalPackages);
          return chunk;
        });
        await sink.addStream(download);
      } finally {
        await sink.close();
      }

      final sizeKb = (await file.length()) / 1024;
      print('[PACKAGE] ✓ Download complete: ${sizeKb.toStringAsFixed(1)} KB → $downloadPath');

      // --- Execute install script ------------------------------------------
      onStatusUpdate?.call('Installing package: ${package.name}...');

      final context = {'packageFile': downloadPath, 'packageLocation': path.dirname(downloadPath)};

      await _scriptExecutor.executeScriptWithContext(package.installScript!, context);

      print('[PACKAGE] ✓ Package installed: ${package.name}');
      onStatusUpdate?.call('Package installed: ${package.name}');
    } finally {
      // Best-effort cleanup of the downloaded package file
      final downloaded = File(downloadPath);
      if (await downloaded.exists()) {
        try {
          await downloaded.delete();
          print('[PACKAGE] Cleaned up: $downloadPath');
        } catch (e) {
          print('[PACKAGE] Warning: could not delete package file: $e');
        }
      }
    }
  }
}
