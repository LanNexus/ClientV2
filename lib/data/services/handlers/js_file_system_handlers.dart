import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

import '../gvas_name.dart';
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

  ctx.runtime.onMessage('copyFile', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      final source = File(ctx.normalizePath(args['sourcePath'] as String));
      final destination = File(ctx.normalizePath(args['destinationPath'] as String));
      if (path.equals(source.absolute.path, destination.absolute.path)) {
        throw const FormatException('Source and destination must be different files');
      }
      await destination.parent.create(recursive: true);
      await source.copy(destination.path);
      return 'success';
    } catch (e) {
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

  ctx.runtime.onMessage('setIniValue', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      final filePath = args['filePath'] as String;
      final section = args['section'] as String;
      final key = args['key'] as String;
      final value = args['value'] as String;
      if (value.isEmpty) return 'success';
      if (value.contains(RegExp(r'[\x00\r\n]'))) {
        throw const FormatException('INI value must be a single line');
      }

      final file = File(ctx.normalizePath(filePath));
      final bytes = await file.readAsBytes();
      // Scan single-byte INI syntax without recoding unrelated settings or the BOM.
      final raw = latin1.decode(bytes);
      final bomLength = raw.startsWith('\xEF\xBB\xBF') ? 3 : 0;
      final content = raw.substring(bomLength);
      final headers = RegExp(
        r'^[ \t]*\[([^\]\r\n]+)\][ \t]*(?:[;#][^\r\n]*)?(?=\r?$)',
        multiLine: true,
      ).allMatches(content);
      final header = headers.firstWhere(
        (match) => match[1]!.trim().toLowerCase() == section.toLowerCase(),
        orElse: () => throw FormatException('INI section [$section] not found'),
      );
      final sectionEnd =
          headers.skipWhile((match) => match.start <= header.start).firstOrNull?.start ??
          content.length;
      final entry = RegExp(
        '^[ \\t]*${RegExp.escape(key)}[ \\t]*=[ \\t]*([^\\r\\n]*)',
        caseSensitive: false,
        multiLine: true,
      ).firstMatch(content.substring(header.end, sectionEnd));
      if (entry == null) throw FormatException('INI key $key not found in [$section]');

      final valueEnd = bomLength + header.end + entry.end;
      final oldValue = entry[1]!;
      final newBytes = utf8.encode(value);
      if (oldValue != latin1.decode(newBytes)) {
        await file.writeAsBytes([
          ...bytes.sublist(0, valueEnd - oldValue.length),
          ...newBytes,
          ...bytes.sublist(valueEnd),
        ], flush: true);
      }
      return 'success';
    } catch (e) {
      print('Error handling message setIniValue: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('setGvasName', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      final value = args['value'] as String;
      if (value.isEmpty) return 'success';
      final relativePath = (args['file'] as String).split(RegExp(r'[/\\]'));
      if (relativePath.any((part) =>
          part.isEmpty || part == '.' || part == '..' || part.contains(':'))) {
        throw const FormatException('Use a path relative to Local AppData');
      }
      final file = File(path.joinAll([_windowsLocalAppData(), ...relativePath]));
      final exists = await file.exists();
      if (exists && await file.length() > 8 * 1024 * 1024) {
        throw const FormatException('Save exceeds the supported size');
      }
      final bytes = exists
          ? await file.readAsBytes()
          : base64Decode(args['template'] as String);
      final updated = updateGvasName(
        bytes,
        saveClass: args['saveClass'] as String,
        property: args['property'] as String,
        structType: args['structType'] as String,
        field: args['field'] as String,
        value: value,
      );

      await file.parent.create(recursive: true);
      final temp = await file.parent.createTemp('.gvas-');
      try {
        final staged = await File(path.join(temp.path, 'save')).writeAsBytes(
          updated,
          flush: true,
        );
        await staged.rename(file.path);
      } finally {
        await temp.delete(recursive: true);
      }
      return 'success';
    } catch (e) {
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('findSubfolder', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      final parent = Directory(ctx.normalizePath(args['directory'] as String));
      final pattern = RegExp(args['namePattern'] as String);
      final requiredFiles = (args['requiredFiles'] as List).cast<String>();
      final pathSeparator = RegExp(r'[/\\:]');
      if (requiredFiles.any((name) =>
          name.isEmpty || name == '.' || name == '..' || name.contains(pathSeparator))) {
        return 'error:Required files must be file names, without a directory path.';
      }

      String? match;
      await for (final entry in parent.list(followLinks: false)) {
        if (entry is! Directory) continue;
        final name = path.basename(entry.path);
        if (!pattern.hasMatch(name)) continue;
        final filesExist = await Future.wait(requiredFiles.map((file) {
          return File(path.join(entry.path, file.replaceAll('*', name))).exists();
        }));
        if (filesExist.contains(false)) continue;
        if (match != null) {
          return 'error:Multiple matching subfolders found in ${parent.path}.';
        }
        match = name;
      }
      return match == null
          ? 'error:No matching subfolder found in ${parent.path}.'
          : 'ok:$match';
    } catch (e) {
      return 'error:Could not search for a subfolder: $e';
    }
  });
}

String _windowsLocalAppData() {
  final env = Platform.environment;
  if (Platform.isWindows) {
    final localAppData = env['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) return localAppData;
  }
  if (Platform.isLinux) {
    final home = env['HOME'];
    if (home != null && home.isNotEmpty) {
      final prefix = env['WINEPREFIX'];
      final store = env['STORE'];
      final gameId = env['GAMEID'];
      final String root;
      if (prefix != null) {
        root = prefix.startsWith('~/')
            ? path.join(home, prefix.substring(2))
            : prefix;
      } else if (store != null && store.isNotEmpty) {
        root = path.join(home, 'Games', store);
      } else {
        root = path.join(home, 'Games', 'umu',
            gameId == null || gameId.isEmpty ? 'umu-default' : gameId);
      }
      if (path.isAbsolute(root)) {
        return path.join(root, 'drive_c', 'users', 'steamuser', 'AppData', 'Local');
      }
    }
  }
  throw UnsupportedError('Windows Local AppData could not be located');
}
