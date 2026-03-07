import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:archive/archive.dart';
import 'auth_service.dart';

// ─── Isolate entry points (must be top-level) ─────────────────────────────

/// Runs inside a spawned isolate: extracts a zip already on disk.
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

/// Runs inside a spawned isolate: extracts a zip supplied as in-memory bytes
/// (transferred zero-copy via [TransferableTypedData]).
/// [args] is [TransferableTypedData, destinationPath, sendPort].
Future<void> _extractZipBytesIsolateEntry(List<dynamic> args) async {
  final transferable = args[0] as TransferableTypedData;
  final destinationPath = args[1] as String;
  final sendPort = args[2] as SendPort;

  try {
    final bytes = transferable.materialize().asUint8List();

    // Validate ZIP signature (PK\x03\x04)
    if (bytes.length < 4 || !(bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04)) {
      sendPort.send({'type': 'error', 'message': 'Buffer does not have a valid ZIP signature'});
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

/// Detected archive format
enum _ArchiveFormat { zip, tar, unknown }

/// Detect archive format from the URL path extension.
_ArchiveFormat _detectFormatFromUrl(String url) {
  final pathPart = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
  if (pathPart.endsWith('.tar')) return _ArchiveFormat.tar;
  if (pathPart.endsWith('.zip')) return _ArchiveFormat.zip;
  return _ArchiveFormat.unknown;
}

/// Detect archive format from the first bytes of the buffer (magic bytes).
_ArchiveFormat _detectFormatFromBytes(Uint8List bytes) {
  // ZIP: PK\x03\x04
  if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04) {
    return _ArchiveFormat.zip;
  }
  // Tar: bytes 257–262 contain "ustar" (POSIX/GNU tar)
  if (bytes.length >= 263) {
    final magic = String.fromCharCodes(bytes, 257, 263);
    if (magic.startsWith('ustar')) return _ArchiveFormat.tar;
  }
  return _ArchiveFormat.unknown;
}

// ─── Tar header helpers (top-level so isolate entries can reach them) ────────

/// Returns true when a 512-byte block is all zeros (end-of-archive marker).
bool _isTarEndBlock(Uint8List block) {
  for (int i = 0; i < 512; i++) {
    if (block[i] != 0) return false;
  }
  return true;
}

/// Parse the entry name from a 512-byte tar header.
/// Handles the POSIX ustar prefix field (bytes 345–500).
String _parseTarName(Uint8List hdr) {
  final rawName = String.fromCharCodes(hdr, 0, 100).replaceAll('\x00', '');
  final prefix = String.fromCharCodes(hdr, 345, 500).replaceAll('\x00', '');
  return prefix.isNotEmpty ? '$prefix/$rawName' : rawName;
}

/// Parse an octal-encoded integer from the tar header.
int _parseTarOctal(Uint8List hdr, int offset, int length) {
  final raw = String.fromCharCodes(hdr, offset, offset + length).replaceAll('\x00', '').trim();
  return raw.isNotEmpty ? int.tryParse(raw, radix: 8) ?? 0 : 0;
}

// ─── Streaming tar worker isolate ───────────────────────────────────────────

/// Runs in a background isolate: receives raw HTTP chunks via its ReceivePort,
/// parses tar entries incrementally, and writes files to disk using synchronous
/// I/O (fine for a worker isolate — keeps the main thread free).
///
/// Protocol:
///   main → worker: [TransferableTypedData] chunks, then `null` (EOF)
///   worker → main: [SendPort] (handshake), then per-chunk:
///                   'ack' (backpressure signal)
///                   {'type':'progress','extracted':int}
///                   and finally:
///                   {'type':'done','extracted':int}     |
///                   {'type':'error','message':String}
Future<void> _tarStreamWorkerEntry(List<dynamic> args) async {
  final extractPath = args[0] as String;
  final mainSendPort = args[1] as SendPort;

  final workerReceivePort = ReceivePort();
  mainSendPort.send(workerReceivePort.sendPort);

  try {
    Directory(extractPath).createSync(recursive: true);

    final pending = BytesBuilder(copy: false);
    int bytesExtracted = 0;
    String? pendingLongName;

    await for (final message in workerReceivePort) {
      if (message == null) break; // EOF

      final chunk = (message as TransferableTypedData).materialize().asUint8List();
      pending.add(chunk);

      var data = pending.takeBytes();
      int offset = 0;

      while (offset + 512 <= data.length) {
        final hdr = Uint8List.sublistView(data, offset, offset + 512);
        if (_isTarEndBlock(hdr)) {
          offset += 512;
          continue;
        }

        final size = _parseTarOctal(hdr, 124, 12);
        final paddedDataSize = ((size + 511) ~/ 512) * 512;
        if (offset + 512 + paddedDataSize > data.length) break;

        final typeFlag = hdr[156];

        String name;
        if (pendingLongName != null) {
          name = pendingLongName!;
          pendingLongName = null;
        } else {
          name = _parseTarName(hdr);
        }

        if (typeFlag == 0x4C /* GNU LongLink 'L' */ ) {
          pendingLongName = String.fromCharCodes(data, offset + 512, offset + 512 + size).replaceAll('\x00', '');
        } else if (typeFlag == 0 || typeFlag == 0x30 /* regular file */ ) {
          if (name.isNotEmpty) {
            final filePath = path.join(extractPath, name);
            final file = File(filePath);
            file.parent.createSync(recursive: true);
            file.writeAsBytesSync(Uint8List.sublistView(data, offset + 512, offset + 512 + size));
            bytesExtracted += size;
          }
        } else if (typeFlag == 0x35 /* directory '5' */ ) {
          if (name.isNotEmpty) {
            Directory(path.join(extractPath, name)).createSync(recursive: true);
          }
        }

        offset += 512 + paddedDataSize;
      }

      // Keep unconsumed tail bytes for the next chunk.
      if (offset > 0 && offset < data.length) {
        pending.add(data.sublist(offset));
      } else if (offset == 0) {
        pending.add(data);
      }

      // Report extraction progress back to the main isolate.
      mainSendPort.send({'type': 'progress', 'extracted': bytesExtracted});
    }

    mainSendPort.send({'type': 'done', 'extracted': bytesExtracted});
  } catch (e) {
    mainSendPort.send({'type': 'error', 'message': e.toString()});
  }

  workerReceivePort.close();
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

  /// Downloads an archive and extracts it.
  ///
  /// **Tar** (`.tar`): Extracted on the fly during download. Each tar entry is
  /// written to disk the moment its bytes have fully arrived, so download and
  /// extraction are overlapped — no buffering of the full archive.
  ///
  /// **ZIP** (`.zip`): Buffered in RAM then extracted in a background isolate
  /// (ZIP requires a central directory at the end of the file).
  ///
  /// [isCancelled] is polled each chunk; throws [DownloadCancelledException].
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
    final safeGameName = gameName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final extractPath = path.join(installDirectory, safeGameName);

    // Pre-detect format from URL so we can choose the right code path before
    // the first byte arrives. If the URL doesn't reveal the format we fall
    // through to the buffered path which inspects magic bytes.
    final urlFormat = _detectFormatFromUrl(url);

    try {
      print('[INSTALL] ════════════════════════════════════════');
      print('[INSTALL] Starting installation for: $gameName');
      print('[INSTALL] URL: $url');
      print('[INSTALL] Install directory: $installDirectory');
      print('[INSTALL] Detected format (URL): ${urlFormat.name}');
      print('[INSTALL] ════════════════════════════════════════');

      onStatusUpdate?.call('Connecting to server...');

      final token = await _authService.getToken();
      final request = http.Request('GET', Uri.parse(url));
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }

      final response = await request.send();
      if (response.statusCode != 200) {
        throw Exception('Failed to download: ${response.statusCode} ${response.reasonPhrase}');
      }

      final totalBytes = response.contentLength ?? 0;
      print('[DOWNLOAD] Content-Length: ${totalBytes > 0 ? "$totalBytes bytes" : "unknown"}');

      // ── Tar: stream & extract on the fly ───────────────────────────────
      if (urlFormat == _ArchiveFormat.tar) {
        return await _downloadAndExtractTarStreaming(
          response,
          extractPath,
          totalBytes,
          onDownloadProgress: onDownloadProgress,
          onExtractProgress: onExtractProgress,
          onStatusUpdate: onStatusUpdate,
          isCancelled: isCancelled,
        );
      }

      // ── ZIP (or unknown – inspect bytes): buffer then isolate ──────────
      onStatusUpdate?.call('Downloading...');

      final builder = BytesBuilder(copy: false);
      int bytesReceived = 0;

      await for (final chunk in response.stream) {
        if (isCancelled?.call() == true) throw const DownloadCancelledException();
        builder.add(chunk);
        bytesReceived += chunk.length;
        onDownloadProgress?.call(bytesReceived, totalBytes > 0 ? totalBytes : bytesReceived);
      }

      onDownloadProgress?.call(bytesReceived, bytesReceived);
      print('[DOWNLOAD] ✓ Buffered $bytesReceived bytes in memory');

      final rawBytes = builder.takeBytes();

      // If URL didn't tell us, check magic bytes now.
      final format = urlFormat != _ArchiveFormat.unknown ? urlFormat : _detectFormatFromBytes(rawBytes);

      // Tar detected from bytes (URL had no extension): use streaming-style
      // extraction on the already-in-memory bytes.
      if (format == _ArchiveFormat.tar) {
        onStatusUpdate?.call('Extracting (tar)...');
        await _extractTarFromBytes(rawBytes, extractPath, onExtractProgress, onStatusUpdate);
        onStatusUpdate?.call('Installation complete!');
        return extractPath;
      }

      if (format != _ArchiveFormat.zip) {
        throw Exception('Unrecognised archive format for "$url". Supported formats: .zip, .tar');
      }

      print('[INSTALL] Detected format: ZIP');
      onStatusUpdate?.call('Extracting (ZIP)...');

      final transferable = TransferableTypedData.fromList([rawBytes]);
      final receivePort = ReceivePort();
      final completer = Completer<void>();

      await Isolate.spawn(_extractZipBytesIsolateEntry, [transferable, extractPath, receivePort.sendPort]);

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

      await completer.future;

      onStatusUpdate?.call('Installation complete!');
      return extractPath;
    } on DownloadCancelledException {
      rethrow;
    } catch (e) {
      onStatusUpdate?.call('Error: $e');
      rethrow;
    }
  }

  // ── Streaming tar: download + extract simultaneously (isolate) ────────────

  /// Downloads a .tar archive while a background isolate extracts entries on
  /// the fly.  The main isolate only reads HTTP chunks and forwards them
  /// (via zero-copy [TransferableTypedData]) to the worker, keeping the UI
  /// thread free from disk I/O.
  Future<String> _downloadAndExtractTarStreaming(
    http.StreamedResponse response,
    String extractPath,
    int totalBytes, {
    ProgressCallback? onDownloadProgress,
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
    bool Function()? isCancelled,
  }) async {
    print('[INSTALL] Mode: streaming tar (download + isolate extraction)');
    onStatusUpdate?.call('Downloading & extracting (tar)...');

    // ── Spin up the tar-extraction worker isolate ────────────────────────
    final mainReceivePort = ReceivePort();
    final portCompleter = Completer<SendPort>();
    final doneCompleter = Completer<int>();
    Isolate? workerIsolate;
    int lastExtracted = 0;

    mainReceivePort.listen((message) {
      if (message is SendPort) {
        portCompleter.complete(message);
      } else if (message is Map) {
        final type = message['type'];
        if (type == 'progress') {
          lastExtracted = message['extracted'] as int;
          // Forward real-time extraction progress so the UI can show the
          // extraction speed graph alongside the download graph.
          onExtractProgress?.call(lastExtracted, totalBytes > 0 ? totalBytes : lastExtracted);
        } else if (type == 'done') {
          lastExtracted = message['extracted'] as int;
          mainReceivePort.close();
          if (!doneCompleter.isCompleted) doneCompleter.complete(lastExtracted);
        } else if (type == 'error') {
          mainReceivePort.close();
          if (!doneCompleter.isCompleted) {
            doneCompleter.completeError(Exception(message['message'] as String));
          }
        }
      }
    });

    workerIsolate = await Isolate.spawn(_tarStreamWorkerEntry, [extractPath, mainReceivePort.sendPort]);

    final workerPort = await portCompleter.future;

    // ── Stream HTTP chunks to the worker ─────────────────────────────────
    // Batch small HTTP chunks (~64 KB each) into larger blocks before
    // forwarding to the worker isolate.  This cuts isolate messages from
    // ~62 000 (for a 4 GB tar) to ~1 000, eliminating per-message overhead
    // as the throughput bottleneck.
    const batchSize = 4 * 1024 * 1024; // 4 MB
    int bytesReceived = 0;
    final batchBuilder = BytesBuilder(copy: false);

    try {
      await for (final chunk in response.stream) {
        if (isCancelled?.call() == true) throw const DownloadCancelledException();

        bytesReceived += chunk.length;
        onDownloadProgress?.call(bytesReceived, totalBytes > 0 ? totalBytes : bytesReceived);
        batchBuilder.add(chunk);

        // Flush the batch when it reaches the target size.
        if (batchBuilder.length >= batchSize) {
          final block = batchBuilder.takeBytes();
          workerPort.send(TransferableTypedData.fromList([block]));
        }
      }

      // Flush any remaining bytes.
      if (batchBuilder.length > 0) {
        final block = batchBuilder.takeBytes();
        workerPort.send(TransferableTypedData.fromList([block]));
      }

      // Signal end-of-stream and wait for the worker to finish writing.
      workerPort.send(null);
      onDownloadProgress?.call(bytesReceived, bytesReceived);
      onStatusUpdate?.call('Finishing extraction...');

      final bytesExtracted = await doneCompleter.future;

      onExtractProgress?.call(bytesExtracted, bytesExtracted);
      onStatusUpdate?.call('Installation complete!');

      print('[INSTALL] ✓ Streaming tar extraction complete');
      print('[INSTALL]   Downloaded: ${(bytesReceived / (1024 * 1024)).toStringAsFixed(1)} MB');
      print('[INSTALL]   Extracted:  ${(bytesExtracted / (1024 * 1024)).toStringAsFixed(1)} MB');

      return extractPath;
    } catch (e) {
      // Kill the worker isolate on error / cancellation.
      workerIsolate?.kill(priority: Isolate.immediate);
      mainReceivePort.close();
      rethrow;
    }
  }

  /// Extracts a tar from an already-buffered [Uint8List] (used when the URL
  /// didn't reveal the format and we had to buffer first to inspect magic bytes).
  Future<void> _extractTarFromBytes(
    Uint8List data,
    String extractPath,
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
  ) async {
    await Directory(extractPath).create(recursive: true);

    int offset = 0;
    int bytesExtracted = 0;
    String? pendingLongName;

    while (offset + 512 <= data.length) {
      final hdr = Uint8List.sublistView(data, offset, offset + 512);
      if (_isTarEndBlock(hdr)) {
        offset += 512;
        continue;
      }

      final size = _parseTarOctal(hdr, 124, 12);
      final paddedDataSize = ((size + 511) ~/ 512) * 512;
      if (offset + 512 + paddedDataSize > data.length) break;

      final typeFlag = hdr[156];
      String name;
      if (pendingLongName != null) {
        name = pendingLongName!;
        pendingLongName = null;
      } else {
        name = _parseTarName(hdr);
      }

      if (typeFlag == 0x4C) {
        pendingLongName = String.fromCharCodes(data, offset + 512, offset + 512 + size).replaceAll('\x00', '');
      } else if (typeFlag == 0 || typeFlag == 0x30) {
        if (name.isNotEmpty) {
          final file = File(path.join(extractPath, name));
          await file.parent.create(recursive: true);
          await file.writeAsBytes(Uint8List.sublistView(data, offset + 512, offset + 512 + size));
          bytesExtracted += size;
          onExtractProgress?.call(bytesExtracted, data.length);
        }
      } else if (typeFlag == 0x35) {
        if (name.isNotEmpty) {
          await Directory(path.join(extractPath, name)).create(recursive: true);
        }
      }

      offset += 512 + paddedDataSize;
    }

    onExtractProgress?.call(bytesExtracted, bytesExtracted);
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
