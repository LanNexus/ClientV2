import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:archive/archive.dart';

/// Download progress callback (bytesReceived, totalBytes)
typedef ProgressCallback = void Function(int bytesReceived, int totalBytes);

/// Status update callback
typedef StatusUpdateCallback = void Function(String message);

/// Service for downloading and extracting game archives
class ArchiveDownloadService {
  /// Downloads a file from a URL and saves it to the specified path
  /// Returns the path to the downloaded file
  Future<String> downloadFile(String url, String destinationPath, {ProgressCallback? onProgress}) async {
    try {
      final uri = Uri.parse(url);
      final request = http.Request('GET', uri);
      final response = await request.send();

      if (response.statusCode != 200) {
        throw Exception('Failed to download file: ${response.statusCode} ${response.reasonPhrase}');
      }

      final file = File(destinationPath);
      await file.parent.create(recursive: true);

      final fileSink = file.openWrite();
      int bytesReceived = 0;
      final totalBytes = response.contentLength ?? 0;

      try {
        await for (var chunk in response.stream) {
          bytesReceived += chunk.length;
          fileSink.add(chunk);

          if (onProgress != null && totalBytes > 0) {
            onProgress(bytesReceived, totalBytes);
          }
        }
      } finally {
        await fileSink.close();
      }

      return destinationPath;
    } catch (e) {
      throw Exception('Error downloading from $url: $e');
    }
  }

  /// Extracts a zip archive to the specified destination directory
  Future<void> extractZip(String zipPath, String destinationPath) async {
    final file = File(zipPath);
    if (!await file.exists()) {
      throw Exception('Archive file not found: $zipPath');
    }

    // Read the zip file
    final bytes = await file.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    if (archive.isEmpty) {
      throw Exception('Archive is empty or corrupted');
    }

    // Create destination directory
    final destDir = Directory(destinationPath);
    if (!await destDir.exists()) {
      await destDir.create(recursive: true);
    }

    print('Extracting ${archive.length} files to: $destinationPath');

    // Extract files
    int extractedCount = 0;
    for (final file in archive) {
      final filename = path.join(destinationPath, file.name);

      if (file.isFile) {
        final outFile = File(filename);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(file.content as List<int>);
        extractedCount++;
      } else {
        final dir = Directory(filename);
        await dir.create(recursive: true);
      }
    }

    print('Successfully extracted $extractedCount files to $destinationPath');
  }

  /// Downloads and extracts an archive in one operation
  /// Returns the extraction path
  Future<String> downloadAndExtract(
    String url,
    String installDirectory,
    String gameName, {
    ProgressCallback? onDownloadProgress,
    StatusUpdateCallback? onStatusUpdate,
  }) async {
    // Create temporary download path
    final tempDir = Directory.systemTemp;
    final downloadFileName = '${gameName}_${DateTime.now().millisecondsSinceEpoch}.zip';
    final downloadPath = path.join(tempDir.path, downloadFileName);

    try {
      // Download the archive
      onStatusUpdate?.call('Starting download from server...');
      await downloadFile(url, downloadPath, onProgress: onDownloadProgress);

      // Extract to install directory
      final extractPath = path.join(installDirectory, gameName);
      onStatusUpdate?.call('Download complete! Extracting to: $extractPath');
      await extractZip(downloadPath, extractPath);

      // Clean up downloaded archive
      onStatusUpdate?.call('Cleaning up temporary files...');
      final archiveFile = File(downloadPath);
      if (await archiveFile.exists()) {
        await archiveFile.delete();
      }

      onStatusUpdate?.call('Installation complete!');
      return extractPath;
    } catch (e) {
      onStatusUpdate?.call('Error: $e');
      // Clean up on error
      final archiveFile = File(downloadPath);
      if (await archiveFile.exists()) {
        await archiveFile.delete();
      }
      rethrow;
    }
  }

  /// Gets the size of a remote file without downloading it
  Future<int?> getRemoteFileSize(String url) async {
    try {
      final response = await http.head(Uri.parse(url));
      return response.contentLength;
    } catch (e) {
      return null;
    }
  }
}
