import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;

/// Service for caching game images to the file system.
///
/// Features:
/// - Downloads and caches images from URLs
/// - Stores images in app documents directory
/// - Checks for image updates using MD5 checksums
/// - Returns local file paths for cached images
class ImageCacheService {
  static const String _cacheSubdirectory = 'image_cache';
  static const String _checksumSuffix = '.md5';

  final http.Client _client;
  Directory? _cacheDir;

  ImageCacheService({http.Client? client}) : _client = client ?? http.Client();

  /// Initialize the cache directory
  Future<void> initialize() async {
    if (_cacheDir != null) return;

    final appDocDir = await getApplicationDocumentsDirectory();
    _cacheDir = Directory(path.join(appDocDir.path, _cacheSubdirectory));

    if (!await _cacheDir!.exists()) {
      await _cacheDir!.create(recursive: true);
    }
  }

  /// Get the local file path for a cached image
  /// Returns null if image is not cached
  Future<String?> getCachedImagePath(String imageUrl) async {
    await initialize();

    final fileName = _getFileNameFromUrl(imageUrl);
    final file = File(path.join(_cacheDir!.path, fileName));

    if (await file.exists()) {
      return file.path;
    }

    return null;
  }

  /// Download and cache an image from a URL
  /// Returns the local file path of the cached image
  Future<String> cacheImage(String imageUrl) async {
    await initialize();

    final fileName = _getFileNameFromUrl(imageUrl);
    final file = File(path.join(_cacheDir!.path, fileName));
    final checksumFile = File(path.join(_cacheDir!.path, '$fileName$_checksumSuffix'));

    try {
      print('Downloading image: $imageUrl');
      final response = await _client.get(Uri.parse(imageUrl));

      if (response.statusCode != 200) {
        throw Exception('Failed to download image: ${response.statusCode}');
      }

      // Calculate MD5 checksum of downloaded image
      final checksum = md5.convert(response.bodyBytes).toString();

      // Save image file
      await file.writeAsBytes(response.bodyBytes);

      // Save checksum
      await checksumFile.writeAsString(checksum);

      print('Cached image: $fileName (checksum: $checksum)');
      return file.path;
    } catch (e) {
      print('Error caching image $imageUrl: $e');
      rethrow;
    }
  }

  /// Check if an image needs to be updated by comparing checksums
  /// Returns true if the server image is different from cached version
  Future<bool> needsUpdate(String imageUrl) async {
    await initialize();

    final fileName = _getFileNameFromUrl(imageUrl);
    final file = File(path.join(_cacheDir!.path, fileName));
    final checksumFile = File(path.join(_cacheDir!.path, '$fileName$_checksumSuffix'));

    // If file doesn't exist, it needs to be downloaded
    if (!await file.exists() || !await checksumFile.exists()) {
      return true;
    }

    try {
      // Get cached checksum
      final cachedChecksum = await checksumFile.readAsString();

      // Download image to get current checksum (using HEAD request would be better if server supports ETag)
      final response = await _client.get(Uri.parse(imageUrl));

      if (response.statusCode != 200) {
        // If we can't reach server, assume no update needed (offline mode)
        return false;
      }

      final currentChecksum = md5.convert(response.bodyBytes).toString();

      return cachedChecksum != currentChecksum;
    } catch (e) {
      // If we can't check, assume no update needed (offline mode)
      print('Error checking image update for $imageUrl: $e');
      return false;
    }
  }

  /// Cache an image only if it doesn't exist or needs update
  /// Returns the local file path
  Future<String> cacheImageIfNeeded(String imageUrl) async {
    final cachedPath = await getCachedImagePath(imageUrl);

    if (cachedPath != null) {
      // Check if update is needed
      final shouldUpdate = await needsUpdate(imageUrl);
      if (!shouldUpdate) {
        return cachedPath;
      }
    }

    // Download and cache
    return await cacheImage(imageUrl);
  }

  /// Cache multiple images in batch
  /// Returns a map of URL -> local file path
  Future<Map<String, String>> cacheImages(List<String> imageUrls) async {
    final results = <String, String>{};

    for (final url in imageUrls) {
      try {
        final localPath = await cacheImageIfNeeded(url);
        results[url] = localPath;
      } catch (e) {
        print('Failed to cache image $url: $e');
        // Continue with other images even if one fails
      }
    }

    return results;
  }

  /// Clear all cached images
  Future<void> clearCache() async {
    await initialize();

    if (await _cacheDir!.exists()) {
      await _cacheDir!.delete(recursive: true);
      await _cacheDir!.create(recursive: true);
    }
  }

  /// Get the size of the cache directory in bytes
  Future<int> getCacheSize() async {
    await initialize();

    int totalSize = 0;

    if (await _cacheDir!.exists()) {
      final files = _cacheDir!.listSync(recursive: true);
      for (final file in files) {
        if (file is File) {
          totalSize += await file.length();
        }
      }
    }

    return totalSize;
  }

  /// Generate a safe filename from a URL
  String _getFileNameFromUrl(String url) {
    // Use MD5 hash of URL to create a unique, safe filename
    final hash = md5.convert(utf8.encode(url)).toString();

    // Try to preserve file extension
    final uri = Uri.parse(url);
    final pathSegments = uri.pathSegments;
    String extension = '';

    if (pathSegments.isNotEmpty) {
      final lastSegment = pathSegments.last;
      final dotIndex = lastSegment.lastIndexOf('.');
      if (dotIndex != -1) {
        extension = lastSegment.substring(dotIndex);
      }
    }

    return '$hash$extension';
  }
}
