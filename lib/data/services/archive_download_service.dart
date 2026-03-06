import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:archive/archive.dart';
import 'auth_service.dart';

// ─── Isolate entry point (must be top-level) ───────────────────────────────

/// Runs inside a spawned isolate.
/// [args] is [zipPath, destinationPath, sendPort].
/// Messages sent back: Map with 'type' == 'progress' | 'done' | 'error'.
Future<void> _extractZipIsolateEntry(List<dynamic> args) async {
  final zipPath = args[0] as String;
  final destinationPath = args[1] as String;
  final sendPort = args[2] as SendPort;

  try {
    final file = File(zipPath);
    if (!file.existsSync()) {
      sendPort.send({'type': 'error', 'message': 'Archive not found: $zipPath'});
      return;
    }

    final bytes = await file.readAsBytes();

    // Validate zip signature
    if (bytes.length < 4 || !(bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04)) {
      sendPort.send({'type': 'error', 'message': 'File does not have a valid ZIP signature'});
      return;
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      sendPort.send({'type': 'error', 'message': 'Failed to decode archive: $e'});
      return;
    }

    if (archive.isEmpty) {
      sendPort.send({'type': 'error', 'message': 'Archive is empty or corrupted'});
      return;
    }

    final totalBytes = archive.where((e) => e.isFile).fold<int>(0, (sum, e) => sum + e.size);

    int processedBytes = 0;

    for (final entry in archive) {
      final entryPath = path.join(destinationPath, entry.name);
      if (entry.isFile) {
        final outFile = File(entryPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(entry.content as List<int>);
        processedBytes += entry.size;
        sendPort.send({'type': 'progress', 'processed': processedBytes, 'total': totalBytes});
      } else {
        await Directory(entryPath).create(recursive: true);
      }
    }

    sendPort.send({'type': 'done'});
  } catch (e) {
    sendPort.send({'type': 'error', 'message': e.toString()});
  }
}

/// Download progress callback (bytesReceived, totalBytes)
typedef ProgressCallback = void Function(int bytesReceived, int totalBytes);

/// Extraction progress callback (processedBytes, totalBytes)
typedef ExtractProgressCallback = void Function(int processedBytes, int totalBytes);

/// Status update callback
typedef StatusUpdateCallback = void Function(String message);

/// Thrown when a download is cancelled via the isCancelled callback
class DownloadCancelledException implements Exception {
  const DownloadCancelledException();
  @override
  String toString() => 'DownloadCancelledException';
}

/// Service for downloading and extracting game archives
class ArchiveDownloadService {
  final AuthService _authService;

  ArchiveDownloadService([AuthService? authService]) : _authService = authService ?? AuthService();

  /// Downloads a file from a URL and saves it to the specified path.
  /// [isCancelled] is polled each chunk; throws [DownloadCancelledException] when true.
  /// Returns the path to the downloaded file.
  Future<String> downloadFile(
    String url,
    String destinationPath, {
    ProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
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
          if (isCancelled?.call() == true) throw const DownloadCancelledException();
          bytesReceived += chunk.length;
          if (onProgress != null && totalBytes > 0) {
            onProgress(bytesReceived, totalBytes);
          }
          return chunk;
        });

        await fileSink.addStream(stream);
      } on DownloadCancelledException {
        rethrow; // Don't wrap cancellation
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
    } on DownloadCancelledException {
      rethrow; // Propagate without wrapping
    } catch (e) {
      throw Exception('Error downloading from $url: $e');
    }
  }

  /// Extracts a zip archive to the specified destination directory.
  /// All CPU-bound work (decoding + decompressing + writing) runs in a
  /// dedicated Dart isolate so the UI thread stays responsive.
  Future<void> extractZip(
    String zipPath,
    String destinationPath, {
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
  }) async {
    print('[EXTRACT] Starting extraction (isolate)...');
    print('[EXTRACT] Archive path: $zipPath');

    final receivePort = ReceivePort();
    final completer = Completer<void>();

    onStatusUpdate?.call('Preparing extraction...');

    await Isolate.spawn(_extractZipIsolateEntry, [zipPath, destinationPath, receivePort.sendPort]);

    receivePort.listen((message) {
      if (message is! Map) return;
      final type = message['type'] as String?;

      if (type == 'progress') {
        final processed = message['processed'] as int;
        final total = message['total'] as int;
        onExtractProgress?.call(processed, total);
        if (total > 0) {
          final pMb = processed / (1024 * 1024);
          final tMb = total / (1024 * 1024);
          onStatusUpdate?.call('Extracting files... (${pMb.toStringAsFixed(1)} MB / ${tMb.toStringAsFixed(1)} MB)');
        }
      } else if (type == 'done') {
        print('[EXTRACT] ✓ Extraction complete');
        receivePort.close();
        if (!completer.isCompleted) completer.complete();
      } else if (type == 'error') {
        final msg = message['message'] as String? ?? 'Unknown extraction error';
        print('[EXTRACT] ❌ $msg');
        receivePort.close();
        if (!completer.isCompleted) completer.completeError(Exception(msg));
      }
    });

    return completer.future;
  }

  /// Downloads and extracts an archive in one operation.
  /// [isCancelled] is polled during download; throws [DownloadCancelledException] when true.
  /// Returns the extraction path.
  Future<String> downloadAndExtract(
    String url,
    String installDirectory,
    String gameName, {
    ProgressCallback? onDownloadProgress,
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
    bool Function()? isCancelled,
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
      await downloadFile(url, downloadPath, onProgress: onDownloadProgress, isCancelled: isCancelled);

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
    } on DownloadCancelledException {
      // Clean up partial file and rethrow
      final archiveFile = File(downloadPath);
      if (await archiveFile.exists()) {
        await archiveFile.delete();
      }
      rethrow;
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
