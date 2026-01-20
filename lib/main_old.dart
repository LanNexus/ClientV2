import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:system_theme/system_theme.dart';
import 'package:win32_registry/win32_registry.dart';
import 'package:window_manager/window_manager.dart';
import 'package:path/path.dart' as path;
import 'app.dart';
import 'core/commands/command_handler.dart';
import 'core/utils/exit_codes.dart';

void main(List<String> args) async {
  // Check for command-line commands BEFORE any initialization or singleton checks
  if (args.isNotEmpty && args[0] == '--command') {
    try {
      await handleCommand(args);
    } catch (e) {
      print('Error handling command: $e');
      exit(ExitCode.unknownError);
    }
    exit(ExitCode.noCommandSpecified);
  }

  WidgetsFlutterBinding.ensureInitialized();

  // Initialize SystemTheme to access accent colors
  await SystemTheme.accentColor.load();

  // Initialize window manager
  await windowManager.ensureInitialized();

  // Check for single instance - if another instance exists, focus it and exit
  final isSingleInstance = await _checkSingleInstance();
  if (!isSingleInstance) {
    // Another instance is running, signal it to show and exit this one
    if (!kDebugMode) {
      await _signalExistingInstance();
      exit(0);
    }
  }

  // Configure window
  WindowOptions windowOptions = WindowOptions(
    size: Size(1280, 720),
    minimumSize: Size(800, 600),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );

  windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  // Prevent window from closing by default - we'll handle it manually
  await windowManager.setPreventClose(true);

  runApp(const MyApp());
}

/// Check if another instance is already running using a lock file
Future<bool> _checkSingleInstance() async {
  try {
    final lockFile = File(path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.lock'));

    // Try to create lock file exclusively
    if (await lockFile.exists()) {
      // Check if the process in the lock file is still running
      final pidStr = await lockFile.readAsString();
      final pid = int.tryParse(pidStr.trim());

      if (pid != null && await _isProcessRunning(pid)) {
        return false; // Another instance is running
      }

      // Lock file exists but process is dead, clean it up
      await lockFile.delete();
    }

    // Write our PID to the lock file
    await lockFile.writeAsString(pid.toString());
    return true; // We are the first instance
  } catch (e) {
    print('Error checking single instance: $e');
    return true; // Assume single instance on error
  }
}

/// Check if a process with the given PID is running
Future<bool> _isProcessRunning(int processId) async {
  try {
    if (Platform.isWindows) {
      final result = await Process.run('tasklist', ['/FI', 'PID eq $processId', '/NH'], runInShell: false);
      return result.exitCode == 0 &&
          !result.stdout.toString().contains('No tasks') &&
          result.stdout.toString().contains(processId.toString());
    } else {
      final result = await Process.run('ps', ['-p', processId.toString()]);
      return result.exitCode == 0;
    }
  } catch (e) {
    return false;
  }
}

/// Signal the existing instance to show and focus itself
Future<void> _signalExistingInstance() async {
  try {
    final signalFile = File(path.join(Platform.environment['TEMP'] ?? '/tmp', 'lan_nexus.show'));
    await signalFile.writeAsString(DateTime.now().millisecondsSinceEpoch.toString());
  } catch (e) {
    print('Error signaling existing instance: $e');
  }
}

/// Handle command-line commands (runs before any UI initialization)
Future<void> _handleCommand(List<String> args) async {
  if (args.length < 2) {
    print('Error: No command specified');
    exit(ExitCode.noCommandSpecified);
  }

  final commandName = args[1];

  switch (commandName) {
    case 'updateRegistryAdmin':
      await _handleUpdateRegistryAdmin(args);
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
Future<void> _handleUpdateRegistryAdmin(List<String> args) async {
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
    await _updateWindowsRegistry(hive, fullKey, nameVar, value);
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

/// Update Windows Registry using win32_registry
Future<void> _updateWindowsRegistry(String hive, String key, String nameVar, String value) async {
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
    final regKey = Registry.openPath(registryHive, path: key, desiredAccessRights: AccessRights.writeOnly);

    // Set the value
    regKey.createValue(RegistryValue(nameVar, RegistryValueType.string, value));

    // Close the key
    regKey.close();
  } catch (e) {
    throw Exception('Failed to update registry: $e');
  }
}

/// Result of an elevated command execution
class ElevateCommandResult {
  final bool success;
  final int exitCode;
  final String? errorMessage;

  ElevateCommandResult({required this.success, required this.exitCode, this.errorMessage});

  String getErrorDescription() {
    switch (exitCode) {
      case ExitCode.success:
        return 'Success';
      case ExitCode.noCommandSpecified:
        return 'No command specified';
      case ExitCode.unknownCommand:
        return 'Unknown command';
      case ExitCode.missingArguments:
        return 'Missing arguments';
      case ExitCode.missingRequiredParameters:
        return 'Missing required parameters (hive, key, nameVar, or value)';
      case ExitCode.jsonParseError:
        return 'Invalid JSON format';
      case ExitCode.registryUpdateFailed:
        return 'Registry update failed';
      case ExitCode.notWindows:
        return 'Operation only supported on Windows';
      case ExitCode.uacCancelled:
        return 'Administrator permission was cancelled by user';
      default:
        return errorMessage ?? 'Unknown error';
    }
  }
}

// Windows API constants
const int SW_SHOWNORMAL = 1;
const int SEE_MASK_NOCLOSEPROCESS = 0x00000040;
const int SEE_MASK_NO_CONSOLE = 0x00008000;

// Windows API structures
final class SHELLEXECUTEINFO extends Struct {
  @Uint32()
  external int cbSize;
  @Uint32()
  external int fMask;
  external Pointer<IntPtr> hwnd;
  external Pointer<Utf16> lpVerb;
  external Pointer<Utf16> lpFile;
  external Pointer<Utf16> lpParameters;
  external Pointer<Utf16> lpDirectory;
  @Int32()
  external int nShow;
  external Pointer<IntPtr> hInstApp;
  external Pointer<Void> lpIDList;
  external Pointer<Utf16> lpClass;
  external Pointer<IntPtr> hkeyClass;
  @Uint32()
  external int dwHotKey;
  external Pointer<IntPtr> hIconOrMonitor;
  external Pointer<IntPtr> hProcess;
}

// Windows API function signatures
typedef ShellExecuteExNative = Int32 Function(Pointer<SHELLEXECUTEINFO> pExecInfo);
typedef ShellExecuteExDart = int Function(Pointer<SHELLEXECUTEINFO> pExecInfo);

typedef WaitForSingleObjectNative = Uint32 Function(Pointer<IntPtr> hHandle, Uint32 dwMilliseconds);
typedef WaitForSingleObjectDart = int Function(Pointer<IntPtr> hHandle, int dwMilliseconds);

typedef GetExitCodeProcessNative = Int32 Function(Pointer<IntPtr> hProcess, Pointer<Uint32> lpExitCode);
typedef GetExitCodeProcessDart = int Function(Pointer<IntPtr> hProcess, Pointer<Uint32> lpExitCode);

typedef CloseHandleNative = Int32 Function(Pointer<IntPtr> hObject);
typedef CloseHandleDart = int Function(Pointer<IntPtr> hObject);

/// Elevate to admin and execute a command
/// Returns ElevateCommandResult with exit code and error details
Future<ElevateCommandResult> elevateAndExecuteCommand(String commandName, Map<String, dynamic> params) async {
  if (!Platform.isWindows) {
    return ElevateCommandResult(
      success: false,
      exitCode: ExitCode.notWindows,
      errorMessage: 'Admin elevation is only supported on Windows',
    );
  }

  try {
    // Get the current executable path
    final exePath = Platform.resolvedExecutable;

    // Convert parameters to JSON and encode as Base64
    final jsonParams = jsonEncode(params);
    final encodedParams = base64Encode(utf8.encode(jsonParams));

    // Build arguments: --command <commandName> --base64 <encodedParams>
    final args = '--command $commandName --base64 $encodedParams';

    // Use Windows ShellExecuteEx API to run with elevation
    final shell32 = DynamicLibrary.open('shell32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');

    final shellExecuteEx = shell32.lookupFunction<ShellExecuteExNative, ShellExecuteExDart>('ShellExecuteExW');
    final waitForSingleObject = kernel32.lookupFunction<WaitForSingleObjectNative, WaitForSingleObjectDart>(
      'WaitForSingleObject',
    );
    final getExitCodeProcess = kernel32.lookupFunction<GetExitCodeProcessNative, GetExitCodeProcessDart>(
      'GetExitCodeProcess',
    );
    final closeHandle = kernel32.lookupFunction<CloseHandleNative, CloseHandleDart>('CloseHandle');

    // Allocate memory for strings
    final lpVerb = 'runas'.toNativeUtf16();
    final lpFile = exePath.toNativeUtf16();
    final lpParameters = args.toNativeUtf16();

    // Create and populate SHELLEXECUTEINFO structure
    final pExecInfo = calloc<SHELLEXECUTEINFO>();
    pExecInfo.ref.cbSize = sizeOf<SHELLEXECUTEINFO>();
    pExecInfo.ref.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NO_CONSOLE;
    pExecInfo.ref.hwnd = nullptr.cast();
    pExecInfo.ref.lpVerb = lpVerb.cast();
    pExecInfo.ref.lpFile = lpFile.cast();
    pExecInfo.ref.lpParameters = lpParameters.cast();
    pExecInfo.ref.lpDirectory = nullptr.cast();
    pExecInfo.ref.nShow = SW_SHOWNORMAL;
    pExecInfo.ref.hInstApp = nullptr.cast();
    pExecInfo.ref.lpIDList = nullptr;
    pExecInfo.ref.lpClass = nullptr.cast();
    pExecInfo.ref.hkeyClass = nullptr.cast();
    pExecInfo.ref.dwHotKey = 0;
    pExecInfo.ref.hIconOrMonitor = nullptr.cast();
    pExecInfo.ref.hProcess = nullptr.cast();

    // Execute with elevation
    final result = shellExecuteEx(pExecInfo);

    if (result == 0) {
      // User cancelled UAC or error occurred
      calloc.free(pExecInfo);
      calloc.free(lpVerb);
      calloc.free(lpFile);
      calloc.free(lpParameters);

      return ElevateCommandResult(
        success: false,
        exitCode: ExitCode.uacCancelled,
        errorMessage: 'Administrator permission was cancelled by user',
      );
    }

    // Get the process handle
    final hProcess = pExecInfo.ref.hProcess;

    // Wait for the process to complete (INFINITE = 0xFFFFFFFF)
    waitForSingleObject(hProcess, 0xFFFFFFFF);

    // Get the exit code
    final exitCodePtr = calloc<Uint32>();
    getExitCodeProcess(hProcess, exitCodePtr);
    final exitCode = exitCodePtr.value;

    // Clean up
    closeHandle(hProcess);
    calloc.free(exitCodePtr);
    calloc.free(pExecInfo);
    calloc.free(lpVerb);
    calloc.free(lpFile);
    calloc.free(lpParameters);

    return ElevateCommandResult(
      success: exitCode == ExitCode.success,
      exitCode: exitCode,
      errorMessage: exitCode != ExitCode.success ? 'Command failed with exit code $exitCode' : null,
    );
  } catch (e) {
    return ElevateCommandResult(
      success: false,
      exitCode: ExitCode.unknownError,
      errorMessage: 'Error elevating process: $e',
    );
  }
}
