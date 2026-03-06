import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:archive/archive.dart';
import 'auth_service.dart';

/// Download progress callback (bytesReceived, totalBytes)
typedef ProgressCallback = void Function(int bytesReceived, int totalBytes);

/// Extraction progress callback (processedBytes, totalBytes)
typedef ExtractProgressCallback = void Function(int processedBytes, int totalBytes);

/// Status update callback
typedef StatusUpdateCallback = void Function(String message);

/// Service for downloading and extracting game archives
class ArchiveDownloadService {
  final AuthService _authService;

  ArchiveDownloadService([AuthService? authService]) : _authService = authService ?? AuthService();

  /// Downloads a file from a URL and saves it to the specified path
  /// Returns the path to the downloaded file
  Future<String> downloadFile(String url, String destinationPath, {ProgressCallback? onProgress}) async {
    try {
      print('[DOWNLOAD] Starting download from: $url');
      print('[DOWNLOAD] Destination: $destinationPath');

      // Get auth token
      final token = await _authService.getToken();
      print('[DOWNLOAD] Auth token: ${token != null ? "[PRESENT]" : "[MISSING]"}');

      final uri = Uri.parse(url);
      final request = http.Request('GET', uri);

      // Add authorization header if token exists
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
        print('[DOWNLOAD] Added Authorization header');
      }

      final response = await request.send();

      if (response.statusCode != 200) {
        print('[DOWNLOAD] ❌ Failed with status code: ${response.statusCode}');
        throw Exception('Failed to download file: ${response.statusCode} ${response.reasonPhrase}');
      }

      print('[DOWNLOAD] ✓ Response received, status: ${response.statusCode}');
      print('[DOWNLOAD] Content-Length: ${response.contentLength ?? "unknown"} bytes');

      final file = File(destinationPath);
      await file.parent.create(recursive: true);

      final fileSink = file.openWrite();
      int bytesReceived = 0;
      final totalBytes = response.contentLength ?? 0;

      try {
        // Use addStream to properly handle backpressure and ensure all data is written
        final stream = response.stream.map((chunk) {
          bytesReceived += chunk.length;
          if (onProgress != null && totalBytes > 0) {
            onProgress(bytesReceived, totalBytes);
          }
          return chunk;
        });

        await fileSink.addStream(stream);
      } finally {
        await fileSink.close();
      }

      // Verify the download
      final downloadedSize = await file.length();
      print('[DOWNLOAD] ✓ Download complete: $bytesReceived bytes received');
      print('[DOWNLOAD] File size on disk: $downloadedSize bytes');

      if (totalBytes > 0 && downloadedSize != totalBytes) {
        print('[DOWNLOAD] ⚠️ WARNING: Size mismatch! Expected: $totalBytes, Got: $downloadedSize');
      }

      return destinationPath;
    } catch (e) {
      throw Exception('Error downloading from $url: $e');
    }
  }

  /// Extracts a zip archive to the specified destination directory
  Future<void> extractZip(
    String zipPath,
    String destinationPath, {
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
  }) async {
    print('[EXTRACT] Starting extraction...');
    print('[EXTRACT] Archive path: $zipPath');

    final file = File(zipPath);
    if (!await file.exists()) {
      print('[EXTRACT] ❌ Archive file not found!');
      throw Exception('Archive file not found: $zipPath');
    }

    final fileSize = await file.length();
    print('[EXTRACT] Archive file size: $fileSize bytes');

    // Read the zip file
    print('[EXTRACT] Reading archive bytes...');
    final bytes = await file.readAsBytes();
    print('[EXTRACT] Read ${bytes.length} bytes from file');

    print('[EXTRACT] Decoding archive...');

    // Check if the file might be HTML instead of a zip
    if (bytes.length < 100) {
      print('[EXTRACT] ⚠️ File is suspiciously small (${bytes.length} bytes)');
    }

    final fileHeader = bytes.take(100).toList();
    final headerString = String.fromCharCodes(fileHeader.where((b) => b >= 32 && b < 127));
    print('[EXTRACT] File header preview: $headerString');

    // Check for zip signature (PK\x03\x04)
    if (bytes.length >= 4) {
      final isZip = bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04;
      print('[EXTRACT] Has valid ZIP signature: $isZip');
      if (!isZip) {
        print(
          '[EXTRACT] ❌ File does not have ZIP signature! First 4 bytes: [${bytes[0]}, ${bytes[1]}, ${bytes[2]}, ${bytes[3]}]',
        );
      }
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
      print('[EXTRACT] ✓ Archive decoded successfully');
    } catch (e) {
      print('[EXTRACT] ❌ Failed to decode archive: $e');
      print(
        '[EXTRACT] Full content (first 500 chars): ${String.fromCharCodes(bytes.take(500).where((b) => b >= 32 && b < 127))}',
      );
      rethrow;
    }

    if (archive.isEmpty) {
      print('[EXTRACT] ❌ Archive is empty (0 files found)');
      print('[EXTRACT] Full file content: ${String.fromCharCodes(bytes.where((b) => b >= 32 && b < 127))}');
      throw Exception('Archive is empty or corrupted');
    }

    print('[EXTRACT] Archive contains ${archive.length} entries');
    onStatusUpdate?.call('Preparing extraction...');

    // Create destination directory
    final destDir = Directory(destinationPath);
    if (!await destDir.exists()) {
      await destDir.create(recursive: true);
    }

    print('[EXTRACT] Extracting ${archive.length} files to: $destinationPath');

    final totalExtractBytes = archive.where((entry) => entry.isFile).fold<int>(0, (sum, entry) => sum + entry.size);

    // Extract files
    int extractedCount = 0;
    int dirCount = 0;
    int processedEntries = 0;
    int processedBytes = 0;
    final totalEntries = archive.length;

    for (final file in archive) {
      final filename = path.join(destinationPath, file.name);

      if (file.isFile) {
        final outFile = File(filename);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(file.content as List<int>);
        extractedCount++;
        processedBytes += file.size;
        if (extractedCount <= 5) {
          print('[EXTRACT]   File: ${file.name} (${file.size} bytes)');
        }
      } else {
        final dir = Directory(filename);
        await dir.create(recursive: true);
        dirCount++;
      }

      processedEntries++;
      onExtractProgress?.call(processedBytes, totalExtractBytes);

      if (processedEntries % 25 == 0 || processedEntries == totalEntries) {
        if (totalExtractBytes > 0) {
          final extractedMb = processedBytes / (1024 * 1024);
          final totalMb = totalExtractBytes / (1024 * 1024);
          onStatusUpdate?.call(
            'Extracting files... (${extractedMb.toStringAsFixed(1)} MB / ${totalMb.toStringAsFixed(1)} MB)',
          );
        } else {
          onStatusUpdate?.call('Extracting files... ($processedEntries/$totalEntries)');
        }
      }
    }

    print('[EXTRACT] ✓ Successfully extracted $extractedCount files and $dirCount directories');
    print('[EXTRACT] Destination: $destinationPath');
  }

  /// Downloads and extracts an archive in one operation
  /// Returns the extraction path
  Future<String> downloadAndExtract(
    String url,
    String installDirectory,
    String gameName, {
    ProgressCallback? onDownloadProgress,
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
  }) async {
    // Sanitize game name for use in file/directory names (colons and other chars are invalid on Windows)
    final safeGameName = gameName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

    // Create temporary download path
    final tempDir = Directory.systemTemp;
    final downloadFileName = '${safeGameName}_${DateTime.now().millisecondsSinceEpoch}.zip';
    final downloadPath = path.join(tempDir.path, downloadFileName);

    try {
      print('[INSTALL] ════════════════════════════════════════');
      print('[INSTALL] Starting installation for: $gameName');
      print('[INSTALL] URL: $url');
      print('[INSTALL] Install directory: $installDirectory');
      print('[INSTALL] Temp download path: $downloadPath');
      print('[INSTALL] ════════════════════════════════════════');

      // Download the archive
      onStatusUpdate?.call('Starting download from server...');
      await downloadFile(url, downloadPath, onProgress: onDownloadProgress);

      // Extract to install directory
      final extractPath = path.join(installDirectory, safeGameName);
      onStatusUpdate?.call('Download complete! Extracting to: $extractPath');
      await extractZip(downloadPath, extractPath, onExtractProgress: onExtractProgress, onStatusUpdate: onStatusUpdate);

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
