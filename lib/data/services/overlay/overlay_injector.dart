import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Architecture of a target process.
enum ProcessArch { x86, x64, unknown }

/// Injects the LAN Nexus overlay DLL into a *known* game process.
///
/// Injection must be performed by a helper of the *same architecture* as the
/// target (a 64-bit process cannot compute the correct `LoadLibraryW` address
/// for a 32-bit target), so the actual `CreateRemoteThread` injection is done
/// by the bundled `lannexus_injector_{x86,x64}.exe`. This class only detects
/// the target architecture (so the caller can pick the matching helper + DLL)
/// and launches it.
///
/// Only PIDs supplied by `GameSessionTrackingService` are ever injected.
class OverlayInjector {
  // Enough rights to query process information.
  static const int _processQueryLimitedInformation = 0x1000;

  final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  late final _OpenProcess _openProcess = _kernel32
      .lookupFunction<_OpenProcessNative, _OpenProcess>('OpenProcess');
  late final _IsWow64Process _isWow64Process = _kernel32
      .lookupFunction<_IsWow64ProcessNative, _IsWow64Process>('IsWow64Process');
  late final _CloseHandle _closeHandle = _kernel32
      .lookupFunction<_CloseHandleNative, _CloseHandle>('CloseHandle');

  /// Detects whether [pid] is a 32-bit or 64-bit process.
  ///
  /// Assumes a 64-bit OS (LAN Nexus ships as an x64 app): a WOW64 process is
  /// 32-bit, otherwise it is 64-bit.
  ProcessArch detectArch(int pid) {
    if (!Platform.isWindows) return ProcessArch.unknown;

    final handle = _openProcess(_processQueryLimitedInformation, 0, pid);
    if (handle == 0) return ProcessArch.unknown;

    final isWow64 = calloc<Int32>();
    try {
      final ok = _isWow64Process(handle, isWow64);
      if (ok == 0) return ProcessArch.unknown;
      return isWow64.value != 0 ? ProcessArch.x86 : ProcessArch.x64;
    } finally {
      calloc.free(isWow64);
      _closeHandle(handle);
    }
  }

  /// Runs [injectorExe] to inject [dllPath] into [pid]. Returns `true` on
  /// success (helper exit code 0). Never throws.
  Future<bool> inject({
    required int pid,
    required String injectorExe,
    required String dllPath,
  }) async {
    if (!Platform.isWindows) return false;
    if (!File(injectorExe).existsSync() || !File(dllPath).existsSync()) {
      return false;
    }

    try {
      final result = await Process.run(injectorExe, [
        '$pid',
        dllPath,
      ], runInShell: false);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

// ---------------------------------------------------------------------------
// FFI typedefs.
// ---------------------------------------------------------------------------

typedef _OpenProcessNative = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenProcess = int Function(int, int, int);

typedef _IsWow64ProcessNative = Int32 Function(IntPtr, Pointer<Int32>);
typedef _IsWow64Process = int Function(int, Pointer<Int32>);

typedef _CloseHandleNative = Int32 Function(IntPtr);
typedef _CloseHandle = int Function(int);
