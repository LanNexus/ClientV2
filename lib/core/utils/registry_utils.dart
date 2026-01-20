import 'dart:io';
import 'package:win32_registry/win32_registry.dart';
import 'exit_codes.dart';

/// Update Windows Registry using win32_registry
Future<void> updateWindowsRegistry(String hive, String key, String nameVar, String value) async {
  if (!Platform.isWindows) {
    print('Error: Registry operations are only supported on Windows');
    exit(ExitCode.notWindows);
  }

  try {
    // Map hive string to RegistryHive enum
    final RegistryHive registryHive;
    switch (hive.toUpperCase()) {
      case 'HKEY_CURRENT_USER':
      case 'HKCU':
        registryHive = RegistryHive.currentUser;
        break;
      case 'HKEY_LOCAL_MACHINE':
      case 'HKLM':
        registryHive = RegistryHive.localMachine;
        break;
      case 'HKEY_CLASSES_ROOT':
      case 'HKCR':
        registryHive = RegistryHive.classesRoot;
        break;
      case 'HKEY_USERS':
      case 'HKU':
        registryHive = RegistryHive.allUsers;
        break;
      case 'HKEY_CURRENT_CONFIG':
      case 'HKCC':
        registryHive = RegistryHive.currentConfig;
        break;
      default:
        throw Exception('Unknown registry hive: $hive');
    }

    // Open or create the registry key with write access
    final regKey = Registry.openPath(registryHive, path: key, desiredAccessRights: AccessRights.allAccess);

    // Set the value
    regKey.createValue(RegistryValue(nameVar, RegistryValueType.string, value));

    // Close the key
    regKey.close();
  } catch (e) {
    throw Exception('Failed to update registry: $e');
  }
}
