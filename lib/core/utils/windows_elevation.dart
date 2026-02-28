import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'exit_codes.dart';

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
      case ExitCode.fileCreateFailed:
        return 'File creation failed';
      case ExitCode.folderCreateFailed:
        return 'Folder creation failed';
      default:
        return errorMessage ?? 'Unknown error';
    }
  }
}

// Windows API constants
const int SW_SHOWNORMAL = 1;
const int SEE_MASK_NOCLOSEPROCESS = 0x00000040;
const int SEE_MASK_NO_CONSOLE = 0x00008000;
const int TOKEN_QUERY = 0x0008;
const int TOKEN_ELEVATION_CLASS = 20;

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

// Token elevation structure
final class TokenElevation extends Struct {
  @Uint32()
  external int TokenIsElevated;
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

typedef OpenProcessTokenNative =
    Int32 Function(IntPtr ProcessHandle, Uint32 DesiredAccess, Pointer<IntPtr> TokenHandle);
typedef OpenProcessTokenDart = int Function(int, int, Pointer<IntPtr>);

typedef GetTokenInformationNative =
    Int32 Function(
      IntPtr TokenHandle,
      Uint32 TokenInformationClass,
      Pointer<Void> TokenInformation,
      Uint32 TokenInformationLength,
      Pointer<Uint32> ReturnLength,
    );
typedef GetTokenInformationDart = int Function(int, int, Pointer<Void>, int, Pointer<Uint32>);

typedef GetCurrentProcessNative = IntPtr Function();
typedef GetCurrentProcessDart = int Function();

typedef CloseHandleNativeIntPtr = Int32 Function(IntPtr hObject);
typedef CloseHandleDartIntPtr = int Function(int hObject);

/// Check if the current process is elevated (running as admin)
bool isProcessElevated() {
  if (!Platform.isWindows) return false;

  try {
    final advapi32 = DynamicLibrary.open('advapi32.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');

    final openProcessToken = advapi32.lookupFunction<OpenProcessTokenNative, OpenProcessTokenDart>('OpenProcessToken');
    final getTokenInformation = advapi32.lookupFunction<GetTokenInformationNative, GetTokenInformationDart>(
      'GetTokenInformation',
    );
    final getCurrentProcess = kernel32.lookupFunction<GetCurrentProcessNative, GetCurrentProcessDart>(
      'GetCurrentProcess',
    );
    final closeHandleIntPtr = kernel32.lookupFunction<CloseHandleNativeIntPtr, CloseHandleDartIntPtr>('CloseHandle');

    final processHandle = getCurrentProcess();
    final tokenHandlePtr = calloc<IntPtr>();

    final opened = openProcessToken(processHandle, TOKEN_QUERY, tokenHandlePtr);
    if (opened == 0) {
      calloc.free(tokenHandlePtr);
      return false;
    }

    final elevation = calloc<TokenElevation>();
    final returnedLength = calloc<Uint32>();

    final infoResult = getTokenInformation(
      tokenHandlePtr.value,
      TOKEN_ELEVATION_CLASS,
      elevation.cast(),
      sizeOf<TokenElevation>(),
      returnedLength,
    );

    final isElevated = infoResult != 0 && elevation.ref.TokenIsElevated != 0;

    closeHandleIntPtr(tokenHandlePtr.value);
    calloc.free(tokenHandlePtr);
    calloc.free(elevation);
    calloc.free(returnedLength);

    return isElevated;
  } catch (_) {
    return false;
  }
}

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
