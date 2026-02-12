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
