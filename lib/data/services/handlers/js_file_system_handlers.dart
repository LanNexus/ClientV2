import 'dart:io';
import 'dart:typed_data';

import '../js_bridge_handler_context.dart';

/// Registers JS message handlers for file system operations:
/// createFile, appendFile, createFolder, removeFile, removeFolder, createHexFile.
void registerFileSystemHandlers(JsBridgeHandlerContext ctx) {
  ctx.runtime.onMessage('createFile', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received createFile message: $args');

      final filePath = args['filePath'] as String?;
      final content = ctx.normalizeFileContent(args['content']);

      if (filePath == null || filePath.trim().isEmpty) {
        throw Exception('Missing required parameter: filePath');
      }

      final normalizedPath = ctx.normalizePath(filePath.trim());

      if (normalizedPath.endsWith('\\') || normalizedPath.endsWith('/')) {
        throw Exception(
          'Invalid filePath: expected a file path including filename, got directory path "$normalizedPath"',
        );
      }

      final file = File(normalizedPath);
      try {
        await file.parent.create(recursive: true);
      } catch (_) {
        // Parent directory likely already exists; proceed with write.
      }
      await file.writeAsString(content, mode: FileMode.write);

      print('File created successfully: $normalizedPath');
      return 'success';
    } catch (e) {
      print('Error handling message createFile: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('appendFile', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received appendFile message: $args');

      final filePath = args['filePath'] as String?;
      final lines = args['lines'];

      if (filePath == null || filePath.trim().isEmpty) {
        throw Exception('Missing required parameter: filePath');
      }

      final normalizedPath = ctx.normalizePath(filePath.trim());

      if (normalizedPath.endsWith('\\') || normalizedPath.endsWith('/')) {
        throw Exception(
          'Invalid filePath: expected a file path including filename, got directory path "$normalizedPath"',
        );
      }

      final content = ctx.normalizeFileContent(lines);

      final file = File(normalizedPath);
      await file.parent.create(recursive: true);

      // If the file already has content, prepend a newline so the appended
      // lines start on a fresh line.
      final existingContent = await file.exists() ? await file.readAsString() : '';
      final separator = existingContent.isNotEmpty && !existingContent.endsWith('\n') ? '\n' : '';
      await file.writeAsString('$separator$content', mode: FileMode.append);

      print('File appended successfully: $normalizedPath');
      return 'success';
    } catch (e) {
      print('Error handling message appendFile: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('createFolder', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received createFolder message: $args');

      final folderPath = args['folderPath'] as String?;

      if (folderPath == null || folderPath.trim().isEmpty) {
        throw Exception('Missing required parameter: folderPath');
      }

      final normalizedPath = ctx.normalizePath(folderPath.trim());
      final directory = Directory(normalizedPath);

      if (await directory.exists()) {
        print('Folder already exists, continuing: $normalizedPath');
        return 'success';
      }
      await directory.create(recursive: true);

      print('Folder created successfully: $normalizedPath');
      return 'success';
    } catch (e) {
      print('Error handling message createFolder: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('removeFile', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received removeFile message: $args');

      final filePath = args['filePath'] as String?;

      if (filePath == null || filePath.trim().isEmpty) {
        throw Exception('Missing required parameter: filePath');
      }

      final normalizedPath = ctx.normalizePath(filePath.trim());

      if (normalizedPath.endsWith('\\') || normalizedPath.endsWith('/')) {
        throw Exception(
          'Invalid filePath: expected a file path including filename, got directory path "$normalizedPath"',
        );
      }

      final file = File(normalizedPath);
      if (!await file.exists()) {
        print('File does not exist, continuing: $normalizedPath');
        return 'success';
      }
      await file.delete();

      print('File removed successfully: $normalizedPath');
      return 'success';
    } catch (e) {
      print('Error handling message removeFile: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('removeFolder', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received removeFolder message: $args');

      final folderPath = args['folderPath'] as String?;

      if (folderPath == null || folderPath.trim().isEmpty) {
        throw Exception('Missing required parameter: folderPath');
      }

      final normalizedPath = ctx.normalizePath(folderPath.trim());
      final directory = Directory(normalizedPath);

      if (!await directory.exists()) {
        print('Folder does not exist, continuing: $normalizedPath');
        return 'success';
      }
      await directory.delete(recursive: true);

      print('Folder removed successfully: $normalizedPath');
      return 'success';
    } catch (e) {
      print('Error handling message removeFolder: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('createHexFile', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received createHexFile message: $args');

      final filePath = args['filePath'] as String?;
      final size = args['size'];
      final patchesDynamic = args['patches'];

      if (filePath == null || filePath.trim().isEmpty) {
        throw Exception('Missing required parameter: filePath');
      }
      if (size == null) {
        throw Exception('Missing required parameter: size');
      }

      final bufferSize = (size as num).toInt();
      final buffer = Uint8List(bufferSize);

      if (patchesDynamic is List) {
        for (final entry in patchesDynamic) {
          if (entry is! Map) continue;
          final patch = Map<String, dynamic>.from(entry);

          final address = (patch['address'] as num?)?.toInt();
          final hexData = patch['data'] as String?;

          if (address == null || hexData == null || hexData.isEmpty) continue;

          // Decode each hex pair to a byte and write at the given address offset.
          final clean = hexData.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
          for (var i = 0; i < clean.length - 1; i += 2) {
            final byteIndex = address + (i ~/ 2);
            if (byteIndex >= bufferSize) break;
            buffer[byteIndex] = int.parse(clean.substring(i, i + 2), radix: 16);
          }
        }
      }

      final normalizedPath = ctx.normalizePath(filePath.trim());
      final file = File(normalizedPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(buffer, mode: FileMode.write);

      print('Hex file created successfully: $normalizedPath ($bufferSize bytes)');
      return 'success';
    } catch (e) {
      print('Error handling message createHexFile: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('findReplaceInFile', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received findReplaceInFile message: $args');

      final filePath = args['filePath'] as String?;
      final find = args['find'] as String?;
      final replace = args['replace'] as String?;

      if (filePath == null || filePath.trim().isEmpty) {
        throw Exception('Missing required parameter: filePath');
      }
      if (find == null) {
        throw Exception('Missing required parameter: find');
      }
      if (replace == null) {
        throw Exception('Missing required parameter: replace');
      }

      final normalizedPath = ctx.normalizePath(filePath.trim());
      final file = File(normalizedPath);

      if (!await file.exists()) {
        throw Exception('File does not exist: $normalizedPath');
      }

      final content = await file.readAsString();
      final updated = content.replaceAll(find, replace);
      await file.writeAsString(updated, mode: FileMode.write);

      print('File updated successfully: $normalizedPath');
      return 'success';
    } catch (e) {
      print('Error handling message findReplaceInFile: $e');
      return 'error:0:$e';
    }
  });
}
