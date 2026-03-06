import 'dart:io';

import '../js_bridge_handler_context.dart';

/// Registers JS message handlers for folder copy/move operations:
/// copyFolder, moveFolder, copyPath, movePath.
void registerFolderOperationHandlers(JsBridgeHandlerContext ctx) {
  ctx.runtime.onMessage('copyFolder', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received copyFolder message: $args');

      final paths = _resolvePaths(ctx, args);
      await _copyFolder(paths.source, paths.destination);

      print('Folder copied successfully: ${paths.source} -> ${paths.destination}');
      return 'success';
    } catch (e) {
      print('Error handling message copyFolder: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('moveFolder', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received moveFolder message: $args');

      final paths = _resolvePaths(ctx, args);
      await _moveFolder(paths.source, paths.destination);

      print('Folder moved successfully: ${paths.source} -> ${paths.destination}');
      return 'success';
    } catch (e) {
      print('Error handling message moveFolder: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('copyPath', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received copyPath message: $args');

      final paths = _resolvePaths(ctx, args);
      await _copyFolder(paths.source, paths.destination);

      print('Path copied successfully: ${paths.source} -> ${paths.destination}');
      return 'success';
    } catch (e) {
      print('Error handling message copyPath: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('movePath', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received movePath message: $args');

      final paths = _resolvePaths(ctx, args);
      await _moveFolder(paths.source, paths.destination);

      print('Path moved successfully: ${paths.source} -> ${paths.destination}');
      return 'success';
    } catch (e) {
      print('Error handling message movePath: $e');
      return 'error:0:$e';
    }
  });
}

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

({String source, String destination}) _resolvePaths(JsBridgeHandlerContext ctx, Map<String, dynamic> args) {
  final directSource = args['sourceFolderPath'] as String?;
  final directDest = args['destinationFolderPath'] as String?;

  if (directSource != null && directSource.trim().isNotEmpty) {
    if (directDest == null || directDest.trim().isEmpty) {
      throw Exception('Missing required parameter: destinationFolderPath');
    }
    return (source: ctx.normalizePath(directSource.trim()), destination: ctx.normalizePath(directDest.trim()));
  }

  final fromPath = args['fromFolderPath'] as String?;
  final fromName = args['fromFolderName'] as String?;
  final toPath = args['toFolderPath'] as String?;
  final toName = args['toFolderName'] as String?;

  if (fromPath == null || fromPath.trim().isEmpty) throw Exception('Missing required parameter: fromFolderPath');
  if (fromName == null || fromName.trim().isEmpty) throw Exception('Missing required parameter: fromFolderName');
  if (toPath == null || toPath.trim().isEmpty) throw Exception('Missing required parameter: toFolderPath');
  if (toName == null || toName.trim().isEmpty) throw Exception('Missing required parameter: toFolderName');

  return (
    source: ctx.normalizePath('${fromPath.trim()}${Platform.pathSeparator}${fromName.trim()}'),
    destination: ctx.normalizePath('${toPath.trim()}${Platform.pathSeparator}${toName.trim()}'),
  );
}

Future<void> _copyFolder(String sourcePath, String destinationPath) async {
  final source = Directory(sourcePath);
  if (!await source.exists()) throw Exception('Source folder does not exist: $sourcePath');

  final destination = Directory(destinationPath);
  if (await destination.exists()) throw Exception('Destination folder already exists: $destinationPath');

  await _copyDirRecursively(source, destination);
}

Future<void> _moveFolder(String sourcePath, String destinationPath) async {
  final source = Directory(sourcePath);
  if (!await source.exists()) throw Exception('Source folder does not exist: $sourcePath');

  final destination = Directory(destinationPath);
  if (await destination.exists()) throw Exception('Destination folder already exists: $destinationPath');

  await destination.parent.create(recursive: true);
  try {
    await source.rename(destinationPath);
  } on FileSystemException {
    await _copyDirRecursively(source, destination);
    await source.delete(recursive: true);
  }
}

Future<void> _copyDirRecursively(Directory source, Directory destination) async {
  await destination.create(recursive: true);
  await for (final entity in source.list(recursive: false, followLinks: false)) {
    final childName = _lastSegment(entity.path);
    final targetPath = '${destination.path}${Platform.pathSeparator}$childName';
    if (entity is File) {
      await entity.copy(targetPath);
    } else if (entity is Directory) {
      await _copyDirRecursively(entity, Directory(targetPath));
    } else if (entity is Link) {
      final target = await entity.target();
      await Link(targetPath).create(target, recursive: true);
    }
  }
}

String _lastSegment(String path) {
  final normalized = path.replaceAll('\\', '/');
  final lastSep = normalized.lastIndexOf('/');
  return lastSep == -1 ? normalized : normalized.substring(lastSep + 1);
}
