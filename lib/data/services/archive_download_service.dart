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

    final totalBytes = archive.where((e) => e.isFile).fold<int>(0, (sum, e) => sum + e.size.toInt());

    int processedBytes = 0;

    for (final entry in archive) {
      final entryPath = path.join(destinationPath, entry.name);
      if (entry.isFile) {
        final outFile = File(entryPath);
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(entry.content as List<int>);
        processedBytes += entry.size.toInt();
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

/// Background-isolate entry for the complete download + extraction pipeline.
/// Runs entirely off the main isolate so UI rendering is never stalled.
///
/// [args]: [url, installDirectory, gameName, authToken?, mainSendPort]
///
/// Messages sent to main:
///   {'type': 'ready',            'cancelPort': SendPort}
///   {'type': 'download_progress','received': int, 'total': int}
///   {'type': 'extract_progress', 'processed': int, 'total': int}
///   {'type': 'status',           'message': String}
///   {'type': 'done',             'extractPath': String}
///   {'type': 'cancelled'}
///   {'type': 'error',            'message': String}
///
/// Send 'cancel' to the [cancelPort] to abort at the next safe point.
Future<void> _downloadExtractWorkerEntry(List<dynamic> args) async {
  final url = args[0] as String;
  final installDirectory = args[1] as String;
  final gameName = args[2] as String;
  final authToken = args[3] as String?;
  final mainPort = args[4] as SendPort;

  final workerPort = ReceivePort();
  var shouldCancel = false;
  workerPort.listen((msg) {
    if (msg == 'cancel') shouldCancel = true;
  });
  mainPort.send({'type': 'ready', 'cancelPort': workerPort.sendPort});

  final safeGameName = gameName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final extractPath = path.join(installDirectory, safeGameName);

  // Determine format from URL before connecting so we can choose the right path.
  final urlFormat = _detectFormatFromUrl(url);
  File? tempFile;

  try {
    mainPort.send({'type': 'status', 'message': 'Connecting to server...'});
    final request = http.Request('GET', Uri.parse(url));
    request.followRedirects = false;
    if (authToken != null) request.headers['Authorization'] = 'Bearer $authToken';
    final response = await request.send();

    if (response.statusCode != 200) {
      throw Exception('Failed to download: HTTP ${response.statusCode} ${response.reasonPhrase}');
    }

    final totalBytes = response.contentLength ?? 0;

    if (urlFormat == _ArchiveFormat.tar) {
      // ── TAR: concurrent download + extraction ─────────────────────────
      // Pipe HTTP chunks directly into the streaming tar extractor so both
      // download and extraction progress are reported simultaneously and no
      // large temp file is needed on disk.
      mainPort.send({'type': 'status', 'message': 'Downloading & extracting...'});
      final pipe = StreamController<List<int>>();
      final extractDone = _streamExtractTar(pipe.stream, extractPath, totalBytes, mainPort);
      try {
        int received = 0;
        await for (final chunk in response.stream) {
          if (shouldCancel) throw const DownloadCancelledException();
          received += chunk.length;
          mainPort.send({
            'type': 'download_progress',
            'received': received,
            'total': totalBytes > 0 ? totalBytes : received,
          });
          pipe.add(chunk);
        }
      } finally {
        await pipe.close();
      }
      await extractDone;
    } else {
      // ── ZIP / unknown: download to temp file, then extract ────────────
      final tempPath = '$extractPath.tmp';
      tempFile = File(tempPath);
      await tempFile!.parent.create(recursive: true);

      mainPort.send({'type': 'status', 'message': 'Downloading...'});
      final sink = tempFile!.openWrite();
      int received = 0;
      try {
        await for (final chunk in response.stream) {
          if (shouldCancel) throw const DownloadCancelledException();
          received += chunk.length;
          mainPort.send({
            'type': 'download_progress',
            'received': received,
            'total': totalBytes > 0 ? totalBytes : received,
          });
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (shouldCancel) throw const DownloadCancelledException();
      mainPort.send({'type': 'download_progress', 'received': received, 'total': received});

      final format = urlFormat != _ArchiveFormat.unknown ? urlFormat : _detectFormatFromFile(tempPath);
      if (format == _ArchiveFormat.zip) {
        mainPort.send({'type': 'status', 'message': 'Extracting (ZIP)...'});
        _extractZipFileSync(tempPath, extractPath, mainPort);
      } else if (format == _ArchiveFormat.tar) {
        // Tar detected from magic bytes (no extension in URL) — stream from temp file
        mainPort.send({'type': 'status', 'message': 'Extracting (tar)...'});
        await _streamExtractTar(File(tempPath).openRead(), extractPath, 0, mainPort);
      } else {
        throw Exception('Unrecognised archive format. Supported: .zip, .tar');
      }
    }

    mainPort.send({'type': 'status', 'message': 'Installation complete!'});
    mainPort.send({'type': 'done', 'extractPath': extractPath});
  } on DownloadCancelledException {
    mainPort.send({'type': 'cancelled'});
  } catch (e) {
    mainPort.send({'type': 'error', 'message': e.toString()});
  } finally {
    try {
      tempFile?.deleteSync();
    } catch (_) {}
    workerPort.close();
  }
}

/// Extracts a tar archive from an async byte stream.
/// Used inside the worker isolate — for URL-identified tar files the HTTP
/// response stream is piped directly in, so download and extraction overlap.
/// For magic-byte-detected tar files the temp file is opened as a stream.
Future<void> _streamExtractTar(
  Stream<List<int>> source,
  String extractPath,
  int totalBytes, // content-length in bytes, or 0 if unknown
  SendPort mainPort,
) async {
  Directory(extractPath).createSync(recursive: true);

  // Efficient chunk buffer ─────────────────────────────────────────────────
  // bufs: pending Uint8List chunks; off: read offset within bufs[0]; len: total available bytes.
  final bufs = <Uint8List>[];
  int off = 0, len = 0;

  void push(List<int> d) {
    final u = d is Uint8List ? d : Uint8List.fromList(d);
    bufs.add(u);
    len += u.length;
  }

  // Peek at the first [n] bytes without advancing the read position.
  Uint8List peek(int n) {
    final out = Uint8List(n);
    int p = 0, bi = 0, bo = off;
    while (p < n) {
      final c = bufs[bi];
      final a = c.length - bo, t = n - p < a ? n - p : a;
      out.setRange(p, p + t, c, bo);
      p += t;
      bo += t;
      if (bo == c.length) {
        bi++;
        bo = 0;
      }
    }
    return out;
  }

  // Discard [n] bytes from the front.
  void discard(int n) {
    int rem = n;
    while (rem > 0) {
      final c = bufs.first, a = c.length - off;
      if (a <= rem) {
        rem -= a;
        len -= a;
        bufs.removeAt(0);
        off = 0;
      } else {
        off += rem;
        len -= rem;
        rem = 0;
      }
    }
  }

  // Read (and consume) [n] bytes.
  Uint8List readN(int n) {
    final out = peek(n);
    discard(n);
    return out;
  }

  // Write [n] bytes from the buffer front to [sink] without extra allocation.
  void drainToSink(IOSink sink, int n) {
    int rem = n;
    while (rem > 0) {
      final c = bufs.first, a = c.length - off, t = rem < a ? rem : a;
      sink.add(off == 0 && t == c.length ? c : Uint8List.sublistView(c, off, off + t));
      rem -= t;
      len -= t;
      off += t;
      if (off == c.length) {
        bufs.removeAt(0);
        off = 0;
      }
    }
  }

  // Tar parser state ───────────────────────────────────────────────────────
  bool inFile = false;
  int fileRem = 0, padRem = 0;
  IOSink? fileSink;
  String? longName;
  int extracted = 0;

  Future<void> process() async {
    while (true) {
      // ── write buffered data for the current file entry ─────────────────
      if (inFile) {
        final w = len < fileRem ? len : fileRem;
        if (w > 0) {
          drainToSink(fileSink!, w);
          fileRem -= w;
          extracted += w;
          mainPort.send({
            'type': 'extract_progress',
            'processed': extracted,
            'total': totalBytes > 0 ? totalBytes : extracted,
          });
        }
        if (fileRem > 0) return; // need more data
        await fileSink!.flush();
        await fileSink!.close();
        fileSink = null;
        inFile = false;
        // fall through to drain alignment padding
      }

      // ── skip 512-byte alignment padding after previous entry ───────────
      if (padRem > 0) {
        final s = len < padRem ? len : padRem;
        if (s == 0) return;
        discard(s);
        padRem -= s;
        if (padRem > 0) return;
      }

      // ── read next 512-byte header block ────────────────────────────────
      if (len < 512) return;

      final hdr = peek(512);
      if (_isTarEndBlock(hdr)) {
        discard(512);
        return;
      }

      final tf = hdr[156];
      final sz = _parseTarOctal(hdr, 124, 12);
      final padded = ((sz + 511) ~/ 512) * 512;

      // GNU long-name: wait until the name data is also buffered so we never
      // consume the header without being able to read the name that follows it.
      if (tf == 0x4C && len < 512 + sz) return;
      discard(512); // consume the header

      final name = longName ?? _parseTarName(hdr);
      longName = null;

      if (tf == 0x4C) {
        final nameBytes = readN(sz);
        longName = String.fromCharCodes(nameBytes).replaceAll('\x00', '');
        padRem = padded - sz;
        continue;
      }

      if (tf == 0 || tf == 0x30) {
        if (name.isNotEmpty && sz > 0) {
          final f = File(path.join(extractPath, name));
          f.parent.createSync(recursive: true);
          fileSink = f.openWrite();
          fileRem = sz;
          padRem = padded - sz;
          inFile = true;
          continue; // write buffered data immediately
        }
        padRem = padded;
      } else if (tf == 0x35) {
        if (name.isNotEmpty) Directory(path.join(extractPath, name)).createSync(recursive: true);
      } else {
        padRem = padded; // skip unknown entry data
      }
    }
  }

  await for (final chunk in source) {
    push(chunk);
    await process();
  }
  await process(); // flush any bytes remaining after stream ends

  if (fileSink != null) {
    await fileSink!.flush();
    await fileSink!.close();
  }
  mainPort.send({'type': 'extract_progress', 'processed': extracted, 'total': extracted});
}

/// Synchronously extracts a zip file from disk.
/// Called inside the download worker isolate — sync I/O is fine off the main thread.
/// Uses [InputFileStream] so the zip is read lazily from disk rather than loaded
/// entirely into RAM — avoids the N-byte spike that readAsBytesSync() would cause.
void _extractZipFileSync(String zipPath, String extractPath, SendPort progress) {
  final inputStream = InputFileStream(zipPath);
  final archive = ZipDecoder().decodeStream(inputStream);
  final totalBytes = archive.where((e) => e.isFile).fold<int>(0, (sum, e) => sum + e.size.toInt());
  int extractedBytes = 0;

  for (final entry in archive) {
    final entryPath = path.join(extractPath, entry.name);
    if (entry.isFile) {
      final outFile = File(entryPath);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsBytesSync(entry.content as List<int>);
      extractedBytes += entry.size.toInt();
      progress.send({'type': 'extract_progress', 'processed': extractedBytes, 'total': totalBytes});
    } else {
      Directory(entryPath).createSync(recursive: true);
    }
  }
  progress.send({'type': 'extract_progress', 'processed': extractedBytes, 'total': extractedBytes});
  inputStream.closeSync();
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

/// Reads the first few bytes of a file on disk to detect its archive format.
_ArchiveFormat _detectFormatFromFile(String filePath) {
  try {
    final raf = File(filePath).openSync();
    final bytes = raf.readSync(263);
    raf.closeSync();
    return _detectFormatFromBytes(bytes);
  } catch (_) {
    return _ArchiveFormat.unknown;
  }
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
      final token = await _authService.tokenForUrl(url);
      print('[DOWNLOAD] Auth token: ${token != null ? "[PRESENT]" : "[MISSING]"}');

      final uri = Uri.parse(url);
      final request = http.Request('GET', uri);
      request.followRedirects = false;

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

  /// Downloads a game archive and extracts it entirely on a background isolate.
  ///
  /// The HTTP download, format detection, and extraction all run on a dedicated
  /// worker isolate. The main isolate only receives lightweight progress messages
  /// via [SendPort], keeping Flutter's UI pipeline completely unblocked.
  ///
  /// [isCancelled] is polled at 200 ms intervals and forwarded to the worker;
  /// throws [DownloadCancelledException] on cancel. Returns the extraction path.
  Future<String> downloadAndExtract(
    String url,
    String installDirectory,
    String gameName, {
    ProgressCallback? onDownloadProgress,
    ExtractProgressCallback? onExtractProgress,
    StatusUpdateCallback? onStatusUpdate,
    bool Function()? isCancelled,
  }) async {
    // Auth token must be resolved on the main isolate — platform channels
    // (SharedPreferences) are not available inside background isolates.
    final token = await _authService.tokenForUrl(url);
    final mainPort = ReceivePort();
    final completer = Completer<String>();
    SendPort? cancelPort;
    Timer? cancelPoller;

    mainPort.listen((message) {
      if (message is! Map) return;
      switch (message['type'] as String?) {
        case 'ready':
          cancelPort = message['cancelPort'] as SendPort;
          if (isCancelled != null) {
            cancelPoller = Timer.periodic(const Duration(milliseconds: 200), (_) {
              if (isCancelled()) {
                cancelPort?.send('cancel');
                cancelPoller?.cancel();
              }
            });
          }
        case 'download_progress':
          onDownloadProgress?.call(message['received'] as int, message['total'] as int);
        case 'extract_progress':
          onExtractProgress?.call(message['processed'] as int, message['total'] as int);
        case 'status':
          onStatusUpdate?.call(message['message'] as String);
        case 'done':
          cancelPoller?.cancel();
          mainPort.close();
          if (!completer.isCompleted) completer.complete(message['extractPath'] as String);
        case 'cancelled':
          cancelPoller?.cancel();
          mainPort.close();
          if (!completer.isCompleted) completer.completeError(const DownloadCancelledException());
        case 'error':
          cancelPoller?.cancel();
          mainPort.close();
          if (!completer.isCompleted) completer.completeError(Exception(message['message'] as String));
      }
    });

    await Isolate.spawn(_downloadExtractWorkerEntry, [url, installDirectory, gameName, token, mainPort.sendPort]);

    return completer.future;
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
