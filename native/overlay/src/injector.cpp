// Minimal architecture-matched DLL injector.
//
// Injecting into a process requires the injector to be the *same* architecture
// as the target (an x64 process cannot compute the correct LoadLibraryW address
// for a 32-bit target). LAN Nexus therefore ships both an x86 and an x64 build
// of this helper and runs the one matching the game.
//
//   lannexus_injector.exe <pid> <path-to-dll>
//
// Exit codes: 0 = success, non-zero = failure.

#include <windows.h>
#include <cstdio>
#include <cstdlib>

int wmain(int argc, wchar_t** argv) {
  if (argc < 3) {
    fwprintf(stderr, L"usage: lannexus_injector <pid> <dll>\n");
    return 2;
  }

  const DWORD pid = static_cast<DWORD>(_wtoi(argv[1]));
  const wchar_t* dllPath = argv[2];
  if (pid == 0) return 2;

  const DWORD access = PROCESS_CREATE_THREAD | PROCESS_QUERY_INFORMATION |
                       PROCESS_VM_OPERATION | PROCESS_VM_WRITE | PROCESS_VM_READ;
  HANDLE process = OpenProcess(access, FALSE, pid);
  if (!process) {
    fwprintf(stderr, L"OpenProcess failed: %lu\n", GetLastError());
    return 3;
  }

  int result = 0;
  LPVOID remote = nullptr;
  const SIZE_T bytes = (wcslen(dllPath) + 1) * sizeof(wchar_t);

  do {
    remote = VirtualAllocEx(process, nullptr, bytes, MEM_RESERVE | MEM_COMMIT,
                            PAGE_READWRITE);
    if (!remote) { result = 4; break; }

    if (!WriteProcessMemory(process, remote, dllPath, bytes, nullptr)) {
      result = 5;
      break;
    }

    HMODULE kernel32 = GetModuleHandleW(L"kernel32.dll");
    FARPROC loadLibrary = GetProcAddress(kernel32, "LoadLibraryW");
    if (!loadLibrary) { result = 6; break; }

    HANDLE thread = CreateRemoteThread(
        process, nullptr, 0,
        reinterpret_cast<LPTHREAD_START_ROUTINE>(loadLibrary), remote, 0, nullptr);
    if (!thread) { result = 7; break; }

    WaitForSingleObject(thread, 10000);

    DWORD exitCode = 0;
    GetExitCodeThread(thread, &exitCode);
    CloseHandle(thread);
    // A zero return from LoadLibraryW means the DLL failed to load.
    if (exitCode == 0) result = 8;
  } while (false);

  if (remote) VirtualFreeEx(process, remote, 0, MEM_RELEASE);
  CloseHandle(process);
  return result;
}
