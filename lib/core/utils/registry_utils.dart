import 'dart:io';
import 'package:win32_registry/win32_registry.dart';
import 'exit_codes.dart';

RegistryKey _openOrCreatePath(PredefinedRegistryKey hive, String path) =>
    hive.open(path, config: const RegistryOpenConfig(access: RegistryAccess.all, create: true));

/// Map hive string to predefined registry root key.
PredefinedRegistryKey _mapHiveStringToRegistryHive(String hive) {
  switch (hive.toUpperCase()) {
    case 'HKEY_CURRENT_USER':
    case 'HKCU':
      return CURRENT_USER;
    case 'HKEY_LOCAL_MACHINE':
    case 'HKLM':
      return LOCAL_MACHINE;
    case 'HKEY_CLASSES_ROOT':
    case 'HKCR':
      return CLASSES_ROOT;
    case 'HKEY_USERS':
    case 'HKU':
      return USERS;
    case 'HKEY_CURRENT_CONFIG':
    case 'HKCC':
      return CURRENT_CONFIG;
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
    regKey.setValue(nameVar, RegistryValue.string(value));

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
    final regKey = registryHive.open(key, config: const RegistryOpenConfig(access: RegistryAccess.all));

    // Delete the value
    regKey.removeValue(nameVar);

    // Close the key
    regKey.close();
  } catch (e) {
    throw Exception('Failed to delete registry value: $e');
  }
}

/// Read a Windows Registry value using win32_registry
Future<String?> readWindowsRegistryValue(String hive, String key, String nameVar) async {
  if (!Platform.isWindows) {
    return null;
  }

  try {
    // Map hive string to RegistryHive enum
    final registryHive = _mapHiveStringToRegistryHive(hive);

    // Open the registry key with read access
    final regKey = registryHive.open(key, config: const RegistryOpenConfig(access: RegistryAccess.read));

    // Read the value
    final value = regKey.getString(nameVar);

    // Close the key
    regKey.close();

    return value;
  } catch (e) {
    // Return null if the key/value doesn't exist or can't be read
    return null;
  }
}

/// Get the Windows Machine GUID (unique identifier for this Windows installation)
Future<String?> getWindowsMachineGuid() async {
  return readWindowsRegistryValue('HKEY_LOCAL_MACHINE', r'SOFTWARE\Microsoft\Cryptography', 'MachineGuid');
}

/// Get the macOS Hardware UUID
Future<String?> getMacOSHardwareUUID() async {
  if (!Platform.isMacOS) {
    return null;
  }

  try {
    final result = await Process.run('ioreg', ['-rd1', '-c', 'IOPlatformExpertDevice']);

    if (result.exitCode == 0) {
      final output = result.stdout.toString();
      // Parse the IOPlatformUUID from the output
      final regex = RegExp(r'"IOPlatformUUID"\s*=\s*"([^"]+)"');
      final match = regex.firstMatch(output);
      if (match != null) {
        return match.group(1);
      }
    }
  } catch (e) {
    // If command fails, return null
  }

  return null;
}

/// Get the Linux machine ID
Future<String?> getLinuxMachineId() async {
  if (!Platform.isLinux) {
    return null;
  }

  // Try /etc/machine-id first (most common)
  final paths = ['/etc/machine-id', '/var/lib/dbus/machine-id'];

  for (final path in paths) {
    try {
      final file = File(path);
      if (await file.exists()) {
        final content = await file.readAsString();
        return content.trim();
      }
    } catch (e) {
      continue;
    }
  }

  return null;
}

/// Get a unique platform-specific machine identifier
/// - Windows: MachineGuid from registry
/// - macOS: Hardware UUID from IOPlatformExpertDevice
/// - Linux: machine-id from /etc/machine-id or /var/lib/dbus/machine-id
Future<String?> getPlatformMachineId() async {
  if (Platform.isWindows) {
    return getWindowsMachineGuid();
  } else if (Platform.isMacOS) {
    return getMacOSHardwareUUID();
  } else if (Platform.isLinux) {
    return getLinuxMachineId();
  }
  return null;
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
