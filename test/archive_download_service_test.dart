import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/archive_download_service.dart';
import 'package:lannexus/data/services/auth_service.dart';
import 'package:path/path.dart' as path;

class _AnonymousAuth implements AuthService {
  @override
  Future<String?> tokenForUrl(String url) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final service = ArchiveDownloadService(_AnonymousAuth());
  final contents = Uint8List.fromList(
    List.generate(2 * 1024 * 1024 + 123, (index) => index % 251),
  );

  for (final extension in ['zip', 'tar', '']) {
    test('installs ${extension.isEmpty ? 'TAR without a URL extension' : extension.toUpperCase()} from HTTP', () async {
      final archive = Archive()
        ..addFile(ArchiveFile.directory('empty'))
        ..addFile(ArchiveFile.bytes('data/large.bin', contents))
        ..addFile(ArchiveFile.bytes('data/stored.bin', [1, 2, 3])..compression = CompressionType.none);
      final bytes = extension == 'zip' ? ZipEncoder().encodeBytes(archive) : TarEncoder().encodeBytes(archive);
      final temp = await Directory.systemTemp.createTemp('lannexus-archive-');
      addTearDown(() => temp.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.contentLength = bytes.length;
        await request.response.addStream(Stream.fromIterable([
          Uint8List.sublistView(bytes, 0, 173),
          Uint8List.sublistView(bytes, 173),
        ]));
        await request.response.close();
      });

      var downloaded = 0;
      var extracted = 0;
      final url = 'http://${server.address.address}:${server.port}/game${extension.isEmpty ? '' : '.$extension'}';
      final installed = await service.downloadAndExtract(
        url,
        temp.path,
        'Test Game',
        onDownloadProgress: (received, _) => downloaded = received,
        onExtractProgress: (processed, _) => extracted = processed,
      );

      expect(downloaded, bytes.length);
      expect(extracted, contents.length + 3);
      expect(await File(path.join(installed, 'data', 'large.bin')).readAsBytes(), contents);
      expect(await File(path.join(installed, 'data', 'stored.bin')).readAsBytes(), [1, 2, 3]);
      expect(await Directory(path.join(installed, 'empty')).exists(), isTrue);
    });
  }
}
