import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as path;

import '../js_bridge_handler_context.dart';

/// Synchronously extracts a zip file — runs inside a background isolate so the
/// main/UI thread is never stalled by CPU-heavy decompression.
void _extractZipFile(List<String> args) {
  final sourcePath = args[0];
  final destPath = args[1];
  final inputStream = InputFileStream(sourcePath);
  final archive = ZipDecoder().decodeStream(inputStream);
  for (final file in archive) {
    final filePath = path.join(destPath, file.name);
    if (file.isFile) {
      final outFile = File(filePath);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsBytesSync(file.content as List<int>);
    } else {
      Directory(filePath).createSync(recursive: true);
    }
  }
  inputStream.close();
}

/// Registers JS message handlers used in package install scripts:
///   extractArchive - extracts a zip archive to a destination directory
///   runInstaller   - runs an executable with optional args and waits for exit
void registerPackageHandlers(JsBridgeHandlerContext ctx) {
  // ---------------------------------------------------------------------------
  // extractArchive(sourceZip, label, destDir)
  // Extracts the zip at [sourceZip] into [destDir].
  // [label] is informational only (used for status messages).
  // ---------------------------------------------------------------------------
  ctx.runtime.onMessage('extractArchive', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received extractArchive message: $args');

      final sourceZip = args['sourceZip'] as String?;
      final destDir = args['destDir'] as String?;

      if (sourceZip == null || sourceZip.trim().isEmpty) {
        throw Exception('Missing required parameter: sourceZip');
      }
      if (destDir == null || destDir.trim().isEmpty) {
        throw Exception('Missing required parameter: destDir');
      }

      final normalizedSource = ctx.normalizePath(sourceZip.trim());
      final normalizedDest = ctx.normalizePath(destDir.trim());

      print('[PACKAGE] Extracting: $normalizedSource → $normalizedDest');

      // Run the CPU-heavy zip decode + file I/O in a background isolate so
      // the main/UI thread stays responsive throughout extraction.
      await Isolate.run(() => _extractZipFile([normalizedSource, normalizedDest]));

      print('[PACKAGE] ✓ Extraction complete: $normalizedDest');
      return 'success';
    } catch (e) {
      print('Error handling extractArchive: $e');
      return 'error:0:$e';
    }
  });

  // ---------------------------------------------------------------------------
  // runInstaller(dir, executable, args)
  // Runs [dir]\[executable] with the provided [args] list and waits for exit.
  // Process.run is used to ensure the process fully completes before returning.
  // ---------------------------------------------------------------------------
  ctx.runtime.onMessage('runInstaller', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received runInstaller message: $args');

      final dir = args['dir'] as String?;
      final executable = args['executable'] as String?;
      final installerArgs = (args['args'] as List<dynamic>? ?? []).map((e) => e.toString()).toList();

      if (dir == null || dir.trim().isEmpty) {
        throw Exception('Missing required parameter: dir');
      }
      if (executable == null || executable.trim().isEmpty) {
        throw Exception('Missing required parameter: executable');
      }

      final execPath = path.join(ctx.normalizePath(dir.trim()), executable.trim());
      print('[PACKAGE] Launching: "$execPath" ${installerArgs.join(' ')}');

      // Process.run blocks until the installer fully exits, guaranteeing the
      // package is completely installed before the script continues.
      final result = await Process.run(execPath, installerArgs, runInShell: true);

      if (result.stdout.toString().trim().isNotEmpty) {
        print('[PACKAGE][stdout] ${result.stdout.toString().trim()}');
      }
      if (result.stderr.toString().trim().isNotEmpty) {
        print('[PACKAGE][stderr] ${result.stderr.toString().trim()}');
      }

      print('[PACKAGE] Installer exited with code: ${result.exitCode}');

      if (result.exitCode != 0) {
        throw Exception('Installer "${path.basename(execPath)}" exited with code ${result.exitCode}');
      }

      return 'success';
    } catch (e) {
      print('Error handling runInstaller: $e');
      return 'error:0:$e';
    }
  });
}
