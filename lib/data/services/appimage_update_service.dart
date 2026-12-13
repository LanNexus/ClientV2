import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:desktop_updater/desktop_updater.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

class AppImageUpdateService {
  static bool _installInProgress = false;

  static String? get runningAppImage {
    final value = Platform.environment['APPIMAGE'];
    return Platform.isLinux && value != null && value.isNotEmpty ? value : null;
  }

  static Future<void> downloadAndInstall({
    required ReleaseDescriptor descriptor,
    required String appImagePath,
    void Function(int received, int total)? onProgress,
    http.Client? client,
  }) async {
    final artifactInfo = descriptor.artifact;
    if (descriptor.platform != 'linux' ||
        artifactInfo.kind != 'zip' ||
        artifactInfo.length <= 0 ||
        !{'http', 'https'}.contains(artifactInfo.url.scheme)) {
      throw const FormatException('Unsupported AppImage update artifact.');
    }
    if (_installInProgress)
      throw StateError('An AppImage update is already in progress.');
    _installInProgress = true;
    try {
      final temporary = await Directory.systemTemp.createTemp(
        'lannexus-update-',
      );
      final httpClient = client ?? http.Client();
      try {
        final response = await httpClient
            .send(http.Request('GET', artifactInfo.url))
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          throw HttpException(
            'Update download failed (HTTP ${response.statusCode}).',
            uri: artifactInfo.url,
          );
        }
        final artifact = File(path.join(temporary.path, 'update.zip'));
        final output = artifact.openWrite();
        var received = 0;
        try {
          await for (final chunk in response.stream.timeout(
            const Duration(seconds: 30),
          )) {
            received += chunk.length;
            if (received > artifactInfo.length) {
              throw const FormatException(
                'Update artifact is larger than expected.',
              );
            }
            output.add(chunk);
            await output.flush();
            onProgress?.call(received, artifactInfo.length);
          }
        } finally {
          await output.close();
        }
        final artifactPath = artifact.path;
        final expectedLength = artifactInfo.length;
        final expectedSha256 = artifactInfo.sha256;
        await Isolate.run(
          () => installArtifact(
            artifact: File(artifactPath),
            appImagePath: appImagePath,
            expectedLength: expectedLength,
            expectedSha256: expectedSha256,
          ),
        );
      } finally {
        if (client == null) httpClient.close();
        await temporary.delete(recursive: true);
      }
    } finally {
      _installInProgress = false;
    }
  }

  static Future<void> restart(String appImagePath) async {
    await scheduleRestart(appImagePath: appImagePath, currentPid: pid);
    exit(0);
  }

  static Future<void> scheduleRestart({
    required String appImagePath,
    required int currentPid,
  }) async {
    final environment = Map<String, String>.of(Platform.environment)
      ..remove('APPIMAGE')
      ..remove('APPDIR')
      ..remove('ARGV0')
      ..remove('LD_LIBRARY_PATH')
      ..remove('LD_PRELOAD');
    await Process.start(
      '/bin/sh',
      [
        '-c',
        'while kill -0 "\$1" 2>/dev/null; do sleep 0.2; done; exec "\$2"',
        'lannexus-restart',
        '$currentPid',
        appImagePath,
      ],
      environment: environment,
      includeParentEnvironment: false,
      mode: ProcessStartMode.detached,
    );
  }

  static Future<void> installArtifact({
    required File artifact,
    required String appImagePath,
    required int expectedLength,
    required String expectedSha256,
  }) async {
    if (await artifact.length() != expectedLength ||
        (await sha256.bind(artifact.openRead()).first).toString() !=
            expectedSha256.toLowerCase()) {
      throw const FormatException(
        'Update artifact failed integrity verification.',
      );
    }

    final target = File(await File(appImagePath).resolveSymbolicLinks());
    final targetMode = (await target.stat()).mode & 0x1ff;
    final temporary = await target.parent.createTemp('.lannexus-update-');
    try {
      final input = InputFileStream(artifact.path);
      try {
        final archive = ZipDecoder().decodeStream(input, verify: true);
        final images = archive.files
            .where(
              (entry) =>
                  entry.isFile &&
                  entry.symbolicLink == null &&
                  entry.name.endsWith('.AppImage'),
            )
            .toList();
        if (images.length != 1) {
          throw const FormatException(
            'Update archive must contain exactly one AppImage.',
          );
        }
        final staged = File(path.join(temporary.path, 'update.AppImage'));
        final output = OutputFileStream(staged.path);
        try {
          images.single.writeContent(output);
        } finally {
          await output.close();
        }
        final chmod = await Process.run('chmod', [
          (targetMode | 0x49).toRadixString(8),
          staged.path,
        ]);
        if (chmod.exitCode != 0) {
          throw FileSystemException(
            'Could not make the updated AppImage executable.',
            staged.path,
          );
        }
        await staged.rename(target.path);
      } finally {
        await input.close();
      }
    } finally {
      await temporary.delete(recursive: true);
    }
  }
}
