import '../js_bridge_handler_context.dart';
import '../../../core/utils/registry_utils.dart';
import '../../../core/utils/windows_elevation.dart';

/// Registers JS message handlers for Windows registry operations:
/// updateRegistry, deleteRegistry.
void registerRegistryHandlers(JsBridgeHandlerContext ctx) {
  ctx.runtime.onMessage('updateRegistry', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received updateRegistry message: $args');

      final hive = args['hive'] as String?;
      final key = args['key'] as String?;
      final nameVar = args['nameVar'] as String?;
      final subkey = args['subkey'] as String?;
      final value = args['value'] as String?;

      if (hive == null || key == null || nameVar == null || value == null) {
        throw Exception('Missing required parameters (hive, key, nameVar, or value)');
      }

      final fullKey = subkey != null && subkey.isNotEmpty ? '$key\\$subkey' : key;

      if (requiresAdminForHive(hive)) {
        final result = await elevateAndExecuteCommand('updateRegistry', args);
        if (!result.success) {
          final errorDesc = result.getErrorDescription();
          print('Failed to update registry: $errorDesc (Exit code: ${result.exitCode})');
          return 'error:${result.exitCode}:$errorDesc';
        }
        print('Registry update command executed successfully');
        return 'success';
      }

      await updateWindowsRegistry(hive, fullKey, nameVar, value);
      print('Registry updated successfully');
      return 'success';
    } catch (e) {
      print('Error handling message updateRegistry: $e');
      return 'error:0:$e';
    }
  });

  ctx.runtime.onMessage('deleteRegistry', (dynamic message) async {
    try {
      final args = ctx.parseArgs(message);
      print('Received deleteRegistry message: $args');

      final hive = args['hive'] as String?;
      final key = args['key'] as String?;
      final nameVar = args['nameVar'] as String?;
      final subkey = args['subkey'] as String?;

      if (hive == null || key == null || nameVar == null) {
        throw Exception('Missing required parameters (hive, key, or nameVar)');
      }

      final fullKey = subkey != null && subkey.isNotEmpty ? '$key\\$subkey' : key;

      if (requiresAdminForHive(hive)) {
        final result = await elevateAndExecuteCommand('deleteRegistry', args);
        if (!result.success) {
          final errorDesc = result.getErrorDescription();
          print('Failed to delete registry: $errorDesc (Exit code: ${result.exitCode})');
          return 'error:${result.exitCode}:$errorDesc';
        }
        print('Registry delete command executed successfully');
        return 'success';
      }

      await deleteWindowsRegistryValue(hive, fullKey, nameVar);
      print('Registry value deleted successfully');
      return 'success';
    } catch (e) {
      print('Error handling message deleteRegistry: $e');
      return 'error:0:$e';
    }
  });
}
