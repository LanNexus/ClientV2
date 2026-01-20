import 'dart:convert';
import 'dart:io';
import '../utils/exit_codes.dart';
import '../utils/registry_utils.dart';

/// Handle command-line commands (runs before any UI initialization)
Future<void> handleCommand(List<String> args) async {
  if (args.length < 2) {
    print('Error: No command specified');
    exit(ExitCode.noCommandSpecified);
  }

  final commandName = args[1];

  switch (commandName) {
    case 'updateRegistryAdmin':
      await handleUpdateRegistryAdmin(args);
      break;
    default:
      print('Error: Unknown command: $commandName');
      exit(ExitCode.unknownCommand);
  }
}

/// Handle updateRegistryAdmin command
/// Expected args: --command updateRegistryAdmin <jsonArgs>
///            or: --command updateRegistryAdmin --base64 <base64EncodedJson>
/// jsonArgs contains: {"hive": "...", "key": "...", "nameVar": "...", "subkey": "...", "value": "..."}
Future<void> handleUpdateRegistryAdmin(List<String> args) async {
  if (args.length < 3) {
    print('Error: Missing arguments for updateRegistryAdmin');
    exit(ExitCode.missingArguments);
  }

  try {
    // Parse JSON arguments (either direct or base64 encoded)
    String jsonArgs;
    if (args[2] == '--base64') {
      if (args.length < 4) {
        print('Error: Missing base64 argument');
        exit(ExitCode.missingArguments);
      }
      // Decode base64
      final decoded = utf8.decode(base64Decode(args[3]));
      jsonArgs = decoded;
    } else {
      jsonArgs = args[2];
    }

    final Map<String, dynamic> params = jsonDecode(jsonArgs);

    final hive = params['hive'] as String?;
    final key = params['key'] as String?;
    final nameVar = params['nameVar'] as String?;
    final subkey = params['subkey'] as String?;
    final value = params['value'] as String?;

    if (hive == null || key == null || nameVar == null || value == null) {
      print('Error: Missing required parameters (hive, key, nameVar, or value)');
      exit(ExitCode.missingRequiredParameters);
    }

    // Build the full registry path
    final fullKey = subkey != null && subkey.isNotEmpty ? '$key\\$subkey' : key;

    // Execute registry update
    await updateWindowsRegistry(hive, fullKey, nameVar, value);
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
