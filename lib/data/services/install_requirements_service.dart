import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/entities/game.dart';
import '../../domain/entities/game_package.dart';
import 'auth_service.dart';

/// Aggregated download-size estimate for a game install.
class DownloadEstimate {
  final int knownBytes;
  final int unknownItemCount;
  final int itemCount;

  const DownloadEstimate({required this.knownBytes, required this.unknownItemCount, required this.itemCount});

  bool get hasUnknownItems => unknownItemCount > 0;
}

/// Storage details for the drive containing a selected install path.
class StorageSpaceInfo {
  final int freeBytes;
  final int totalBytes;

  const StorageSpaceInfo({required this.freeBytes, required this.totalBytes});

  int get usedBytes => (totalBytes - freeBytes).clamp(0, totalBytes);
}

/// Provides install preflight data such as remote download size and free disk space.
class InstallRequirementsService {
  final AuthService _authService;

  InstallRequirementsService({AuthService? authService}) : _authService = authService ?? AuthService();

  /// Estimates the total download size for the archive + prerequisite packages.
  Future<DownloadEstimate> estimateDownloadBytes(Game game) async {
    final urls = <String>[];
    var knownBytes = 0;
    var itemCount = 0;

    final archiveSizeBytes = game.archivesSizeBytes;
    final archiveUrl = game.archives?.trim();
    if (archiveSizeBytes != null && archiveSizeBytes > 0) {
      knownBytes += archiveSizeBytes;
      itemCount += 1;
    } else if (archiveUrl != null && archiveUrl.isNotEmpty) {
      urls.add(archiveUrl);
      itemCount += 1;
    }

    final packages = game.packages ?? const <GamePackage>[];
    for (final package in packages) {
      final url = package.url.trim();
      if (url.isNotEmpty) {
        urls.add(url);
        itemCount += 1;
      }
    }

    if (itemCount == 0) {
      return const DownloadEstimate(knownBytes: 0, unknownItemCount: 0, itemCount: 0);
    }

    if (urls.isEmpty) {
      return DownloadEstimate(knownBytes: knownBytes, unknownItemCount: 0, itemCount: itemCount);
    }

    final token = await _authService.getToken();
    final futures = urls.map((url) => _fetchContentLength(url, token: token));
    final lengths = await Future.wait(futures);

    var unknown = 0;

    for (final length in lengths) {
      if (length != null && length >= 0) {
        knownBytes += length;
      } else {
        unknown += 1;
      }
    }

    return DownloadEstimate(knownBytes: knownBytes, unknownItemCount: unknown, itemCount: itemCount);
  }

  Future<int?> _fetchContentLength(String url, {String? token}) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final head = await http.head(uri, headers: headers);
      if (head.statusCode >= 200 && head.statusCode < 300) {
        final headerValue = head.headers['content-length'];
        if (headerValue != null) {
          return int.tryParse(headerValue);
        }
      }
    } catch (_) {
      // Continue to range fallback.
    }

    try {
      final rangeHeaders = <String, String>{...headers, 'Range': 'bytes=0-0'};
      final request = http.Request('GET', uri)..headers.addAll(rangeHeaders);
      final response = await request.send();

      // Prefer parsing Content-Range: bytes 0-0/TOTAL
      final contentRange = response.headers['content-range'];
      if (contentRange != null) {
        final match = RegExp(r'/([0-9]+)$').firstMatch(contentRange);
        if (match != null) {
          final total = int.tryParse(match.group(1)!);
          if (total != null) {
            await response.stream.drain<List<int>>(<int>[]);
            return total;
          }
        }
      }

      final headerValue = response.headers['content-length'];
      if (headerValue != null) {
        await response.stream.drain<List<int>>(<int>[]);
        return int.tryParse(headerValue);
      }

      await response.stream.drain<List<int>>(<int>[]);
    } catch (_) {
      return null;
    }

    return null;
  }

  /// Returns available free bytes for [directoryPath], or null if unavailable.
  Future<int?> getAvailableBytes(String directoryPath) async {
    final info = await getStorageInfo(directoryPath);
    return info?.freeBytes;
  }

  /// Returns free/used/total storage for [directoryPath], or null if unavailable.
  Future<StorageSpaceInfo?> getStorageInfo(String directoryPath) async {
    if (directoryPath.trim().isEmpty) return null;

    try {
      if (Platform.isWindows) {
        return _getStorageInfoWindows(directoryPath);
      }
      if (Platform.isLinux || Platform.isMacOS) {
        return _getStorageInfoUnix(directoryPath);
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  Future<StorageSpaceInfo?> _getStorageInfoWindows(String directoryPath) async {
    final normalized = directoryPath.replaceAll('/', '\\');
    final driveMatch = RegExp(r'^([a-zA-Z]):').firstMatch(normalized);
    if (driveMatch == null) return null;

    final drive = driveMatch.group(1)!.toUpperCase();
    final command =
        "Get-CimInstance Win32_LogicalDisk -Filter \"DeviceID='$drive:'\" | "
        "Select-Object Size,FreeSpace | ConvertTo-Json -Compress";
    final result = await Process.run('powershell', ['-NoProfile', '-Command', command]);

    if (result.exitCode != 0) return null;

    final output = (result.stdout as String).trim();
    if (output.isEmpty) return null;

    final line = const LineSplitter().convert(output).firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    if (line.isEmpty) return null;

    final json = jsonDecode(line);
    final total = int.tryParse(json['Size']?.toString() ?? '');
    final free = int.tryParse(json['FreeSpace']?.toString() ?? '');
    if (total == null || total <= 0 || free == null || free < 0) return null;

    return StorageSpaceInfo(freeBytes: free, totalBytes: total);
  }

  Future<StorageSpaceInfo?> _getStorageInfoUnix(String directoryPath) async {
    final result = await Process.run('df', ['-Pk', directoryPath]);
    if (result.exitCode != 0) return null;

    final output = (result.stdout as String).trim();
    if (output.isEmpty) return null;

    final lines = const LineSplitter().convert(output);
    if (lines.length < 2) return null;

    final dataLine = lines[1].trim();
    if (dataLine.isEmpty) return null;

    final cols = dataLine.split(RegExp(r'\s+'));
    if (cols.length < 4) return null;

    final totalKb = int.tryParse(cols[1]);
    final availableKb = int.tryParse(cols[3]);
    if (totalKb == null || totalKb <= 0 || availableKb == null || availableKb < 0) return null;

    return StorageSpaceInfo(freeBytes: availableKb * 1024, totalBytes: totalKb * 1024);
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }
}
