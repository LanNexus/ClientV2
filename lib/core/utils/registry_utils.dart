import 'dart:io';
import 'package:win32_registry/win32_registry.dart';
import 'exit_codes.dart';

RegistryKey _openOrCreatePath(RegistryHive hive, String path) {
  // Start at the hive root
  RegistryKey current = Registry.openPath(hive, path: '', desiredAccessRights: AccessRights.allAccess);

  final parts = path.split(r'\\').where((part) => part.isNotEmpty);
  for (final part in parts) {
    final parent = current;
    try {
      current = (parent as dynamic).createKey(part) as RegistryKey;
    } on NoSuchMethodError {
      current = (parent as dynamic).createSubKey(part) as RegistryKey;
    }
    parent.close();
  }

  return current;
}

/// Map hive string to RegistryHive enum
RegistryHive _mapHiveStringToRegistryHive(String hive) {
  switch (hive.toUpperCase()) {
    case 'HKEY_CURRENT_USER':
    case 'HKCU':
      return RegistryHive.currentUser;
    case 'HKEY_LOCAL_MACHINE':
    case 'HKLM':
      return RegistryHive.localMachine;
    case 'HKEY_CLASSES_ROOT':
    case 'HKCR':
      return RegistryHive.classesRoot;
    case 'HKEY_USERS':
    case 'HKU':
      return RegistryHive.allUsers;
    case 'HKEY_CURRENT_CONFIG':
    case 'HKCC':
      return RegistryHive.currentConfig;
    default:
      throw Exception('Unknown registry hive: $hive');
  }
}

/// Update Windows Registry using win32_registry
Future<void> updateWindowsRegistry(String hive, String key, String nameVar, String value) async {
  if (!Platform.isWindows) {
    print('Error: Registry operations are only supported on Windows');
    exit(ExitCode.notWindows);
  }

  try {
    // Map hive string to RegistryHive enum
    final registryHive = _mapHiveStringToRegistryHive(hive);

    // Open or create the registry key with write access (creates all missing segments)
    final regKey = _openOrCreatePath(registryHive, key);

    // Set the value
    regKey.createValue(RegistryValue(nameVar, RegistryValueType.string, value));

    // Close the key
    regKey.close();
  } catch (e) {
    throw Exception('Failed to update registry: $e');
  }
}

/// Delete a Windows Registry value using win32_registry
Future<void> deleteWindowsRegistryValue(String hive, String key, String nameVar) async {
  if (!Platform.isWindows) {
    print('Error: Registry operations are only supported on Windows');
    exit(ExitCode.notWindows);
  }

  try {
    // Map hive string to RegistryHive enum
    final registryHive = _mapHiveStringToRegistryHive(hive);

    // Open the registry key with write access
    final regKey = Registry.openPath(registryHive, path: key, desiredAccessRights: AccessRights.allAccess);

    // Delete the value
    regKey.deleteValue(nameVar);

    // Close the key
    regKey.close();
  } catch (e) {
    throw Exception('Failed to delete registry value: $e');
  }
}

/// Determine whether a registry hive requires admin privileges
bool requiresAdminForHive(String hive) {
  switch (hive.toUpperCase()) {
    case 'HKEY_CURRENT_USER':
    case 'HKCU':
      return false;
    case 'HKEY_LOCAL_MACHINE':
    case 'HKLM':
    case 'HKEY_CLASSES_ROOT':
    case 'HKCR':
    case 'HKEY_USERS':
    case 'HKU':
    case 'HKEY_CURRENT_CONFIG':
    case 'HKCC':
      return true;
    default:
      throw Exception('Unknown registry hive: $hive');
  }
}
