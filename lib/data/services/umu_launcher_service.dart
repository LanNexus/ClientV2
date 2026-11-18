import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'app_settings_service.dart';

/// Builds the ordered umu-run locations checked by the runtime service.
List<String> umuLauncherCandidates({
  String? home,
  String? appDirectory,
  required String executableDirectory,
}) {
  return <String>[
    if (home != null && home.isNotEmpty) '$home/.local/bin/umu-run',
    '/usr/bin/umu-run',
    '/usr/local/bin/umu-run',
    '/var/lib/flatpak/exports/bin/umu-run',
    if (home != null && home.isNotEmpty) '$home/.nix-profile/bin/umu-run',
    if (appDirectory != null && appDirectory.isNotEmpty)
      '$appDirectory/usr/bin/umu-run',
    p.join(executableDirectory, 'umu-run'),
    if (home != null && home.isNotEmpty)
      '$home/.local/share/lannexus/umu/umu-run',
  ];
}

class UmuLauncherResolution {
  final String mode;
  final String? path;
  final String? source;
  final String? error;

  const UmuLauncherResolution({
    required this.mode,
    this.path,
    this.source,
    this.error,
  });

  bool get isAvailable => path != null && error == null;
}

/// Locates or provisions the portable umu-run zipapp on Linux.
class UmuLauncherService {
  final AppSettingsService _settings;
  UmuLauncherService({AppSettingsService? settings})
    : _settings = settings ?? AppSettingsService();

  static Future<String>? _provisioning;
  static const _releaseVersion = '1.4.4';
  static const _archiveUrl =
      'https://github.com/Open-Wine-Components/umu-launcher/releases/download/'
      '$_releaseVersion/umu-launcher-$_releaseVersion-zipapp.tar';
  static const _archiveSha256 =
      'eb590691841f7fad3fc3ad8fd5db4ccb87849fe7948e62b28ece7a4ee48cc851';

  /// Returns a working launcher, preferring host installations over bundled
  /// copies and downloading a pinned portable release only when neither exists.
  Future<String> ensureAvailable({bool downloadIfMissing = true}) async {
    final resolution = await resolve(downloadIfMissing: downloadIfMissing);
    if (resolution.isAvailable) return resolution.path!;
    throw Exception(resolution.error ?? installationMessage());
  }

  /// Resolves the currently selected launcher policy without guessing a fallback
  /// when a local, system, or custom mode was explicitly selected.
  Future<UmuLauncherResolution> resolve({bool downloadIfMissing = true}) async {
    final mode = await _settings.getUmuLauncherMode();
    final customPath = await _settings.getUmuLauncherPath();
    final home = Platform.environment['HOME'];
    final appDir = Platform.environment['APPDIR'];
    final executableDirectory = File(Platform.resolvedExecutable).parent.path;
    final candidates = umuLauncherCandidates(
      home: home,
      appDirectory: appDir,
      executableDirectory: executableDirectory,
    );

    try {
      switch (mode) {
        case 'custom':
          if (customPath == null) {
            return const UmuLauncherResolution(
              mode: 'custom',
              error: 'Choose an executable path for custom mode.',
            );
          }
          if (await _isExecutable(customPath)) {
            return UmuLauncherResolution(
              mode: mode,
              path: customPath,
              source: 'Custom path',
            );
          }
          return UmuLauncherResolution(
            mode: mode,
            error: 'The configured umu-run path is missing or not executable.',
          );
        case 'local':
          final localPaths = candidates.where(
            (path) => path.endsWith('/.local/share/lannexus/umu/umu-run'),
          );
          for (final path in localPaths) {
            if (await _isExecutable(path)) {
              return UmuLauncherResolution(
                mode: mode,
                path: path,
                source: 'Managed local download',
              );
            }
          }
          if (downloadIfMissing) {
            final path = await _provisionPortable();
            return UmuLauncherResolution(
              mode: mode,
              path: path,
              source: 'Managed local download',
            );
          }
          return const UmuLauncherResolution(
            mode: 'local',
            error: 'The managed local umu-run is not installed.',
          );
        case 'system':
          final system = await _findSystemExecutable(candidates);
          if (system != null) {
            return UmuLauncherResolution(
              mode: mode,
              path: system,
              source: 'System installation',
            );
          }
          return const UmuLauncherResolution(
            mode: 'system',
            error: 'No executable system umu-run was found.',
          );
        default:
          for (final path in candidates) {
            if (await _isExecutable(path)) {
              return UmuLauncherResolution(
                mode: 'automatic',
                path: path,
                source: _sourceLabel(path, appDir: appDir, home: home),
              );
            }
          }
          final system = await _findPathExecutable();
          if (system != null) {
            return UmuLauncherResolution(
              mode: 'automatic',
              path: system,
              source: 'System PATH',
            );
          }
          if (downloadIfMissing) {
            final path = await _provisionPortable();
            return UmuLauncherResolution(
              mode: 'automatic',
              path: path,
              source: 'Managed local download',
            );
          }
          return const UmuLauncherResolution(
            mode: 'automatic',
            error: 'No umu-run launcher is currently available.',
          );
      }
    } catch (error) {
      return UmuLauncherResolution(mode: mode, error: error.toString());
    }
  }

  Future<String> _provisionPortable() {
    return _provisioning ??= _downloadPortableLauncher().whenComplete(() {
      _provisioning = null;
    });
  }

  /// Finds a host-provided or AppImage-bundled umu-run executable.
  Future<String?> findAvailable() async {
    final resolution = await resolve(downloadIfMissing: false);
    return resolution.path;
  }

  Future<String> _downloadPortableLauncher() async {
    final home = Platform.environment['HOME'];
    if (home == null || home.isEmpty) {
      throw Exception('Cannot determine the home directory for umu-launcher.');
    }

    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 20);
    final installDirectory = Directory(
      p.join(home, '.local', 'share', 'lannexus', 'umu'),
    );
    final partialFile = File(
      p.join(installDirectory.path, 'umu.zipapp.tar.part'),
    );

    try {
      await installDirectory.create(recursive: true);
      final request = await client.getUrl(Uri.parse(_archiveUrl));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw Exception(
          'umu-launcher download failed (HTTP ${response.statusCode}).',
        );
      }

      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }

      final checksum = sha256.convert(bytes).toString();
      if (checksum != _archiveSha256) {
        throw Exception('Downloaded umu-launcher failed its integrity check.');
      }

      final archive = TarDecoder().decodeBytes(bytes);
      final entry = archive.files
          .where((file) => file.name == 'umu/umu-run' && file.isFile)
          .firstOrNull;
      if (entry == null) {
        throw Exception('The umu-launcher archive does not contain umu-run.');
      }

      await partialFile.writeAsBytes(entry.content as List<int>, flush: true);
      final target = File(p.join(installDirectory.path, 'umu-run'));
      if (await target.exists()) await target.delete();
      await partialFile.rename(target.path);

      final chmod = await Process.run('chmod', ['0755', target.path]);
      if (chmod.exitCode != 0) {
        throw Exception('Failed to make the downloaded umu-run executable.');
      }

      return target.path;
    } finally {
      client.close(force: true);
      if (await partialFile.exists()) await partialFile.delete();
    }
  }

  Future<String?> _findSystemExecutable(List<String> candidates) async {
    final systemPaths = candidates.where(
      (path) =>
          path == '/usr/bin/umu-run' ||
          path == '/usr/local/bin/umu-run' ||
          path == '/var/lib/flatpak/exports/bin/umu-run',
    );
    for (final path in systemPaths) {
      if (await _isExecutable(path)) return path;
    }
    return _findPathExecutable();
  }

  Future<String?> _findPathExecutable() async {
    final pathCheck = await Process.run('which', ['umu-run']);
    if (pathCheck.exitCode != 0) return null;
    final path = (pathCheck.stdout is String)
        ? (pathCheck.stdout as String).trim()
        : utf8
              .decode(pathCheck.stdout as List<int>, allowMalformed: true)
              .trim();
    return await _isExecutable(path) ? path : null;
  }

  String _sourceLabel(String path, {String? appDir, String? home}) {
    if (appDir != null && path.startsWith('$appDir/')) {
      return 'Bundled AppImage';
    }
    if (path.startsWith('/usr/') || path.startsWith('/var/lib/flatpak/')) {
      return 'System installation';
    }
    if (home != null && path.startsWith('$home/.local/share/lannexus/')) {
      return 'Managed local download';
    }
    if (home != null && path.startsWith('$home/.local/bin/')) {
      return 'User-local installation';
    }
    return 'Local installation';
  }

  Future<bool> _isExecutable(String path) async {
    if (path.trim().isEmpty || !await File(path).exists()) return false;
    final result = await Process.run('test', ['-x', path]);
    return result.exitCode == 0;
  }

  static String installationMessage() =>
      'Cannot launch this Windows game because umu-launcher is unavailable. '
      'LAN Nexus tried system, AppImage, and managed portable locations. '
      'Check your network connection or install the umu-launcher package for your distribution.';
}
