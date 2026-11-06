#include "state.h"
#include "ipc_client.h"
#include "hooks.h"
#include "diagnostics.h"

#include <windows.h>

namespace overlay {

OverlayState& State() {
  static OverlayState state;
  return state;
}

namespace {

HMODULE g_module = nullptr;
volatile LONG g_status = 0;

DWORD WINAPI InitThread(LPVOID) {
  HMODULE pinned = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                          GET_MODULE_HANDLE_EX_FLAG_PIN,
                          reinterpret_cast<LPCWSTR>(g_module), &pinned)) {
    OutputDebugStringA("LAN Nexus: could not pin overlay module\n");
    InterlockedExchange(&g_status, -1);
    return 1;
  }
  InitDiagnostics(g_module);
  if (InstallGraphicsHooks()) {
    Log("Graphics hooks enabled");
    StartIpcClient();
    InterlockedExchange(&g_status, 1);
  } else {
    Log("Graphics hook installation failed");
    InterlockedExchange(&g_status, -1);
  }
  return 0;
}

}  // namespace
}  // namespace overlay

extern "C" __declspec(dllexport) LONG __cdecl OverlayStatus() {
  return InterlockedCompareExchange(&overlay::g_status, 0, 0);
}

extern "C" __declspec(dllexport) void __cdecl SetOverlayVisible(BOOL visible) {
  overlay::State().visible.store(visible != FALSE);
}

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
  switch (reason) {
    case DLL_PROCESS_ATTACH:
      overlay::g_module = module;
      DisableThreadLibraryCalls(module);
      {
        HANDLE worker = CreateThread(nullptr, 0, overlay::InitThread, nullptr, 0, nullptr);
        if (!worker) return FALSE;
        CloseHandle(worker);
      }
      break;
    default:
      break;
  }
  return TRUE;
}
