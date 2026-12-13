import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:desktop_updater/src/package/release_packager.dart';
import 'package:desktop_updater/src/package/zip_release_packager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lannexus/data/services/appimage_update_service.dart';
import 'package:path/path.dart' as path;

void main() {
  late Directory temporary;
  late File appImage;
  late File artifact;
  late List<int> archiveBytes;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('appimage-update-test-');
    appImage = File(path.join(temporary.path, 'LAN Nexus.AppImage'));
    await appImage.writeAsString('old image');
    final archive = Archive()
      ..addFile(
        ArchiveFile('LANexus-1.2.3-x86_64.AppImage', 9, 'new image'.codeUnits),
      );
    archiveBytes = ZipEncoder().encode(archive);
    artifact = File(path.join(temporary.path, 'update.zip'));
    await artifact.writeAsBytes(archiveBytes);
  });

  tearDown(() async => temporary.delete(recursive: true));

  test('replaces the AppImage only after verifying the artifact', () async {
    await AppImageUpdateService.installArtifact(
      artifact: artifact,
      appImagePath: appImage.path,
      expectedLength: archiveBytes.length,
      expectedSha256: sha256.convert(archiveBytes).toString(),
    );

    expect(await appImage.readAsString(), 'new image');
    expect((await appImage.stat()).mode & 0x49, isNot(0));
  });

  test('leaves the existing AppImage intact when verification fails', () async {
    await expectLater(
      AppImageUpdateService.installArtifact(
        artifact: artifact,
        appImagePath: appImage.path,
        expectedLength: archiveBytes.length,
        expectedSha256: '0' * 64,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(await appImage.readAsString(), 'old image');
  });

  test('downloads and installs the release packager output', () async {
    final source = File(
      path.join(temporary.path, 'LANexus-1.2.3-x86_64.AppImage'),
    );
    await source.writeAsString('release image');
    final result = await const ZipReleasePackager().package(
      ReleasePackageRequest(
        input: source,
        outputDirectory: Directory(path.join(temporary.path, 'release')),
        packageId: 'online.lan-nexus',
        appName: 'LAN-Nexus',
        version: '1.2.3',
        buildNumber: 10,
        platform: 'linux',
        channel: 'stable',
        artifactUrl: Uri.parse('https://example.com/update.zip'),
        installStrategy: 'wholeDirectoryReplace',
      ),
    );
    final bytes = await result.artifact.readAsBytes();
    final client = MockClient(
      (request) async => http.Response.bytes(bytes, 200),
    );
    var progress = 0;
    await AppImageUpdateService.downloadAndInstall(
      descriptor: result.descriptor,
      appImagePath: appImage.path,
      client: client,
      onProgress: (received, total) => progress = received,
    );
    client.close();
    expect(progress, bytes.length);
    expect(await appImage.readAsString(), 'release image');

    for (final response in [
      http.Response('unavailable', 503),
      http.Response.bytes([...bytes, 0], 200),
      http.Response.bytes([bytes.first ^ 1, ...bytes.skip(1)], 200),
    ]) {
      await appImage.writeAsString('old image');
      final failingClient = MockClient((request) async => response);
      await expectLater(
        AppImageUpdateService.downloadAndInstall(
          descriptor: result.descriptor,
          appImagePath: appImage.path,
          client: failingClient,
        ),
        throwsA(anyOf(isA<HttpException>(), isA<FormatException>())),
      );
      failingClient.close();
      expect(await appImage.readAsString(), 'old image');
    }
  });

  test('rejects archives with multiple images', () async {
    final archive = Archive()
      ..addFile(ArchiveFile('one.AppImage', 3, 'one'.codeUnits))
      ..addFile(ArchiveFile('two.AppImage', 3, 'two'.codeUnits));
    final bytes = ZipEncoder().encode(archive);
    await artifact.writeAsBytes(bytes);
    await expectLater(
      AppImageUpdateService.installArtifact(
        artifact: artifact,
        appImagePath: appImage.path,
        expectedLength: bytes.length,
        expectedSha256: sha256.convert(bytes).toString(),
      ),
      throwsFormatException,
    );
    expect(await appImage.readAsString(), 'old image');
  });

  test('updates the target of an AppImage symbolic link', () async {
    final link = Link(path.join(temporary.path, 'launcher.AppImage'));
    await link.create(appImage.path);
    await AppImageUpdateService.installArtifact(
      artifact: artifact,
      appImagePath: link.path,
      expectedLength: archiveBytes.length,
      expectedSha256: sha256.convert(archiveBytes).toString(),
    );
    expect(await link.target(), appImage.path);
    expect(await appImage.readAsString(), 'new image');
  });

  test('restart waits for the old process to exit', () async {
    final oldProcess = await Process.start('/bin/sh', ['-c', 'read line']);
    final marker = File(path.join(temporary.path, 'restarted'));
    final launcher = File(path.join(temporary.path, 'new image.AppImage'));
    await launcher.writeAsString(
      '#!/bin/sh\nprintf restarted > "${marker.path}"\n',
    );
    expect((await Process.run('chmod', ['+x', launcher.path])).exitCode, 0);
    final created = temporary
        .watch(events: FileSystemEvent.create)
        .firstWhere((event) => event.path == marker.path)
        .timeout(const Duration(seconds: 5));
    try {
      await AppImageUpdateService.scheduleRestart(
        appImagePath: launcher.path,
        currentPid: oldProcess.pid,
      );
      expect(await marker.exists(), isFalse);
      await oldProcess.stdin.close();
      await oldProcess.exitCode;
      await created;
      expect(await marker.readAsString(), 'restarted');
    } finally {
      oldProcess.kill();
    }
  });
}
