import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as path;

/// Extracts a ZIP on a worker isolate, streaming file contents to disk.
void extractZipToDisk(
  String zipPath,
  String destinationPath, {
  bool requireEntries = false,
  void Function(int processed, int total)? onProgress,
}) {
  final input = InputFileStream(zipPath);
  try {
    final archive = ZipDecoder().decodeStream(input);
    if (requireEntries && archive.isEmpty) {
      throw const FormatException('Archive is empty or corrupted');
    }

    final total = archive.where((entry) => entry.isFile).fold<int>(0, (sum, entry) => sum + entry.size);
    var processed = 0;
    for (final entry in archive) {
      final entryPath = path.join(destinationPath, entry.name);
      if (entry.isFile) {
        File(entryPath).parent.createSync(recursive: true);
        final output = OutputFileStream(
          entryPath,
          bufferSize: entry.size.clamp(1, OutputFileStream.kDefaultBufferSize),
        );
        try {
          entry.writeContent(output);
        } finally {
          output.closeSync();
        }
        processed += entry.size;
        onProgress?.call(processed, total);
      } else {
        Directory(entryPath).createSync(recursive: true);
      }
    }
  } finally {
    input.closeSync();
  }
}
