import 'dart:convert';
import 'dart:io';
import '../utils/exit_codes.dart';
import '../utils/registry_utils.dart';
import '../utils/windows_elevation.dart';

/// Handle command-line commands (runs before any UI initialization)
Future<void> handleCommand(List<String> args) async {
  if (args.length < 2) {
    print('Error: No command specified');
    exit(ExitCode.noCommandSpecified);
  }

  final commandName = args[1];

  switch (commandName) {
    case 'updateRegistry':
      await handleupdateRegistry(args);
      break;
    case 'deleteRegistry':
      await handledeleteRegistry(args);
      break;
    case 'createFile':
      await handleCreateFile(args);
      break;
    case 'createFolder':
      await handleCreateFolder(args);
      break;
    case 'removeFile':
      await handleRemoveFile(args);
      break;
    case 'removeFolder':
      await handleRemoveFolder(args);
      break;
    case 'findReplaceInFile':
      await handleFindReplaceInFile(args);
      break;
    default:
      print('Error: Unknown command: $commandName');
      exit(ExitCode.unknownCommand);
  }
}

/// Handle updateRegistry command
/// Expected args: --command updateRegistry <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"hive": "...", "key": "...", "nameVar": "...", "value": "..."}
Future<void> handleupdateRegistry(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for updateRegistry');
    exit(ExitCode.missingArguments);
  }

  try {
    // Parse JSON arguments (base64 already decoded in main)
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final hive = params['hive'] as String?;
    final key = params['key'] as String?;
    final nameVar = params['nameVar'] as String?;
    final value = params['value'] as String?;

    if (hive == null || key == null || nameVar == null || value == null) {
      print('Error: Missing required parameters (hive, key, nameVar, or value)');
      exit(ExitCode.missingRequiredParameters);
    }

    // If admin privileges are required, elevate when needed
    final needsAdmin = requiresAdminForHive(hive);
    if (needsAdmin && !isProcessElevated()) {
      final result = await elevateAndExecuteCommand('updateRegistry', params);
      if (!result.success) {
        final errorDesc = result.getErrorDescription();
        print('Error updating registry: $errorDesc');
        exit(result.exitCode);
      }
      print('Registry updated successfully');
      exit(ExitCode.success);
    }

    // Execute registry update
    await updateWindowsRegistry(hive, key, nameVar, value);
    print('Registry updated successfully');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error updating registry: $e');
    exit(ExitCode.registryUpdateFailed);
  }
}

/// Handle deleteRegistry command
/// Expected args: --command deleteRegistry <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"hive": "...", "key": "...", "nameVar": "..."}
Future<void> handledeleteRegistry(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for deleteRegistry');
    exit(ExitCode.missingArguments);
  }

  try {
    // Parse JSON arguments (base64 already decoded in main)
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final hive = params['hive'] as String?;
    final key = params['key'] as String?;
    final nameVar = params['nameVar'] as String?;

    if (hive == null || key == null || nameVar == null) {
      print('Error: Missing required parameters (hive, key, or nameVar)');
      exit(ExitCode.missingRequiredParameters);
    }

    // If admin privileges are required, elevate when needed
    final needsAdmin = requiresAdminForHive(hive);
    if (needsAdmin && !isProcessElevated()) {
      final result = await elevateAndExecuteCommand('deleteRegistry', params);
      if (!result.success) {
        final errorDesc = result.getErrorDescription();
        print('Error deleting registry: $errorDesc');
        exit(result.exitCode);
      }
      print('Registry value deleted successfully');
      exit(ExitCode.success);
    }

    // Execute registry delete
    await deleteWindowsRegistryValue(hive, key, nameVar);
    print('Registry value deleted successfully');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error deleting registry: $e');
    exit(ExitCode.registryUpdateFailed);
  }
}

/// Handle createFile command
/// Expected args: --command createFile <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"filePath": "...", "content": "..."}
Future<void> handleCreateFile(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for createFile');
    exit(ExitCode.missingArguments);
  }

  try {
    // Parse JSON arguments (base64 already decoded in main)
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final filePath = params['filePath'] as String?;
    final content = _normalizeFileContent(params['content']);

    if (filePath == null || filePath.trim().isEmpty) {
      print('Error: Missing required parameter (filePath)');
      exit(ExitCode.missingRequiredParameters);
    }

    final expandedPath = _expandEnvironmentVariables(filePath.trim());
    final normalizedPath = Platform.isWindows ? expandedPath.replaceAll('/', '\\') : expandedPath;

    if (normalizedPath.endsWith('\\') || normalizedPath.endsWith('/')) {
      print('Error: Invalid filePath (expected a file path including filename): $normalizedPath');
      exit(ExitCode.missingRequiredParameters);
    }

    final file = File(normalizedPath);
    await file.parent.create(recursive: true);
    if (await file.exists()) {
      print('File exists, overwriting: $normalizedPath');
    }
    await file.writeAsString(content, mode: FileMode.write);

    print('File created successfully: $normalizedPath');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error creating file: $e');
    exit(ExitCode.fileCreateFailed);
  }
}

/// Handle createFolder command
/// Expected args: --command createFolder <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"folderPath": "..."}
Future<void> handleCreateFolder(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for createFolder');
    exit(ExitCode.missingArguments);
  }

  try {
    // Parse JSON arguments (base64 already decoded in main)
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final folderPath = params['folderPath'] as String?;

    if (folderPath == null || folderPath.trim().isEmpty) {
      print('Error: Missing required parameter (folderPath)');
      exit(ExitCode.missingRequiredParameters);
    }

    final expandedPath = _expandEnvironmentVariables(folderPath.trim());
    final normalizedPath = Platform.isWindows ? expandedPath.replaceAll('/', '\\') : expandedPath;

    final directory = Directory(normalizedPath);
    if (await directory.exists()) {
      print('Folder already exists, continuing: $normalizedPath');
      exit(ExitCode.success);
    }
    await directory.create(recursive: true);

    print('Folder created successfully: $normalizedPath');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error creating folder: $e');
    exit(ExitCode.folderCreateFailed);
  }
}

/// Handle removeFile command
/// Expected args: --command removeFile <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"filePath": "..."}
Future<void> handleRemoveFile(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for removeFile');
    exit(ExitCode.missingArguments);
  }

  try {
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final filePath = params['filePath'] as String?;

    if (filePath == null || filePath.trim().isEmpty) {
      print('Error: Missing required parameter (filePath)');
      exit(ExitCode.missingRequiredParameters);
    }

    final expandedPath = _expandEnvironmentVariables(filePath.trim());
    final normalizedPath = Platform.isWindows ? expandedPath.replaceAll('/', '\\') : expandedPath;

    if (normalizedPath.endsWith('\\') || normalizedPath.endsWith('/')) {
      print('Error: Invalid filePath (expected a file path including filename): $normalizedPath');
      exit(ExitCode.missingRequiredParameters);
    }

    final file = File(normalizedPath);
    if (!await file.exists()) {
      print('File does not exist, continuing: $normalizedPath');
      exit(ExitCode.success);
    }

    await file.delete();
    print('File removed successfully: $normalizedPath');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error removing file: $e');
    exit(ExitCode.fileRemoveFailed);
  }
}

/// Handle removeFolder command
/// Expected args: --command removeFolder <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"folderPath": "..."}
Future<void> handleRemoveFolder(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for removeFolder');
    exit(ExitCode.missingArguments);
  }

  try {
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final folderPath = params['folderPath'] as String?;

    if (folderPath == null || folderPath.trim().isEmpty) {
      print('Error: Missing required parameter (folderPath)');
      exit(ExitCode.missingRequiredParameters);
    }

    final expandedPath = _expandEnvironmentVariables(folderPath.trim());
    final normalizedPath = Platform.isWindows ? expandedPath.replaceAll('/', '\\') : expandedPath;

    final directory = Directory(normalizedPath);
    if (!await directory.exists()) {
      print('Folder does not exist, continuing: $normalizedPath');
      exit(ExitCode.success);
    }

    await directory.delete(recursive: true);
    print('Folder removed successfully: $normalizedPath');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error removing folder: $e');
    exit(ExitCode.folderRemoveFailed);
  }
}

/// Handle findReplaceInFile command
/// Expected args: --command findReplaceInFile <jsonArgs>
/// Base64 decoding is handled in main before dispatching.
/// jsonArgs contains: {"filePath": "...", "find": "...", "replace": "..."}
Future<void> handleFindReplaceInFile(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for findReplaceInFile');
    exit(ExitCode.missingArguments);
  }

  try {
    final jsonArgs = args[2];
    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final filePath = params['filePath'] as String?;
    final find = params['find'] as String?;
    final replace = params['replace'] as String?;

    if (filePath == null || filePath.trim().isEmpty) {
      print('Error: Missing required parameter (filePath)');
      exit(ExitCode.missingRequiredParameters);
    }
    if (find == null) {
      print('Error: Missing required parameter (find)');
      exit(ExitCode.missingRequiredParameters);
    }
    if (replace == null) {
      print('Error: Missing required parameter (replace)');
      exit(ExitCode.missingRequiredParameters);
    }

    final expandedPath = _expandEnvironmentVariables(filePath.trim());
    final normalizedPath = Platform.isWindows ? expandedPath.replaceAll('/', '\\') : expandedPath;

    final file = File(normalizedPath);
    if (!await file.exists()) {
      print('Error: File does not exist: $normalizedPath');
      exit(ExitCode.findReplaceInFileFailed);
    }

    final content = await file.readAsString();
    final updated = content.replaceAll(find, replace);
    await file.writeAsString(updated, mode: FileMode.write);

    print('File updated successfully: $normalizedPath');
    exit(ExitCode.success);
  } on FormatException catch (e) {
    print('Error: Invalid JSON format: $e');
    exit(ExitCode.jsonParseError);
  } catch (e) {
    print('Error in findReplaceInFile: $e');
    exit(ExitCode.findReplaceInFileFailed);
  }
}

String _expandEnvironmentVariables(String input) {
  if (!Platform.isWindows) return input;

  return input.replaceAllMapped(RegExp(r'%([^%]+)%'), (match) {
    final variableName = match.group(1);
    if (variableName == null || variableName.isEmpty) {
      return match.group(0) ?? '';
    }
    return Platform.environment[variableName] ?? (match.group(0) ?? '');
  });
}

/// Normalize supported createFile payload formats into file text.
/// Always returns content with Unix (LF) line endings.
String _normalizeFileContent(dynamic value) {
  if (value == null) return '';
  final String raw;
  if (value is List) {
    raw = value.map((line) => line?.toString() ?? '').join('\n');
  } else {
    raw = value.toString();
  }
  return raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}
