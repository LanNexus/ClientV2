#include "hooks.h"
#include "overlay_common.h"
#include "diagnostics.h"

#include <windows.h>
#include <d3d9.h>

#include "MinHook.h"
#include "imgui.h"
#include "imgui_impl_dx9.h"

#pragma comment(lib, "d3d9.lib")

namespace overlay {
namespace {

using EndSceneFn = HRESULT(STDMETHODCALLTYPE*)(IDirect3DDevice9*);
using ResetFn = HRESULT(STDMETHODCALLTYPE*)(IDirect3DDevice9*, D3DPRESENT_PARAMETERS*);

EndSceneFn g_originalEndScene = nullptr;
ResetFn g_originalReset = nullptr;

IDirect3DDevice9* g_device = nullptr;
bool g_inited = false;
IDirect3D9* g_probeD3D = nullptr;
IDirect3DDevice9* g_probeDevice = nullptr;

HWND ResolveWindow(IDirect3DDevice9* device) {
  // Prefer the swap chain's present window; fall back to the focus window.
  IDirect3DSwapChain9* swapChain = nullptr;
  if (SUCCEEDED(device->GetSwapChain(0, &swapChain)) && swapChain) {
    D3DPRESENT_PARAMETERS pp = {};
    if (SUCCEEDED(swapChain->GetPresentParameters(&pp))) {
      swapChain->Release();
      if (pp.hDeviceWindow) return pp.hDeviceWindow;
    } else {
      swapChain->Release();
    }
  }
  D3DDEVICE_CREATION_PARAMETERS cp = {};
  if (SUCCEEDED(device->GetCreationParameters(&cp)) && cp.hFocusWindow) {
    return cp.hFocusWindow;
  }
  return GetForegroundWindow();
}

bool EnsureInitialised(IDirect3DDevice9* device) {
  if (g_inited) return true;

  InitImGuiCommon(ResolveWindow(device));
  if (!ImGuiReady()) { Log("D3D9 window initialization failed"); return false; }
  if (!ImGui_ImplDX9_Init(device)) return false;

  g_device = device;
  g_inited = true;
  Log("D3D9 renderer initialized");
  return true;
}

HRESULT STDMETHODCALLTYPE HookedEndScene(IDirect3DDevice9* device) {
  if (EnsureInitialised(device)) {
    ImGui_ImplDX9_NewFrame();
    RenderOverlayFrame();
    ImGui_ImplDX9_RenderDrawData(ImGui::GetDrawData());
    static bool loggedFrame = false;
    if (!loggedFrame) { Log("D3D9 frame rendered"); loggedFrame = true; }
  }
  return g_originalEndScene(device);
}

HRESULT STDMETHODCALLTYPE HookedReset(IDirect3DDevice9* device,
                                      D3DPRESENT_PARAMETERS* params) {
  if (g_inited) ImGui_ImplDX9_InvalidateDeviceObjects();
  HRESULT hr = g_originalReset(device, params);
  if (g_inited && SUCCEEDED(hr)) ImGui_ImplDX9_CreateDeviceObjects();
  return hr;
}

// Build a throwaway device to read the IDirect3DDevice9 vtable addresses.
bool AcquireDeviceVTable(void*** outVTable) {
  IDirect3D9* d3d = Direct3DCreate9(D3D_SDK_VERSION);
  if (!d3d) return false;

  WNDCLASSEXW wc = {sizeof(WNDCLASSEXW)};
  wc.lpfnWndProc = DefWindowProcW;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = L"LanNexusOverlayDummyDx9";
  RegisterClassExW(&wc);
  HWND hwnd = CreateWindowW(wc.lpszClassName, L"", WS_OVERLAPPEDWINDOW, 0, 0, 100, 100,
                            nullptr, nullptr, wc.hInstance, nullptr);
  if (!hwnd) {
    d3d->Release();
    UnregisterClassW(wc.lpszClassName, wc.hInstance);
    return false;
  }

  D3DPRESENT_PARAMETERS pp = {};
  pp.Windowed = TRUE;
  pp.SwapEffect = D3DSWAPEFFECT_DISCARD;
  pp.hDeviceWindow = hwnd;
  pp.BackBufferFormat = D3DFMT_UNKNOWN;

  IDirect3DDevice9* device = nullptr;
  HRESULT hr = d3d->CreateDevice(
      D3DADAPTER_DEFAULT, D3DDEVTYPE_HAL, hwnd,
      D3DCREATE_SOFTWARE_VERTEXPROCESSING | D3DCREATE_DISABLE_DRIVER_MANAGEMENT, &pp,
      &device);
  if (FAILED(hr)) {
    hr = d3d->CreateDevice(D3DADAPTER_DEFAULT, D3DDEVTYPE_HAL, hwnd,
                           D3DCREATE_HARDWARE_VERTEXPROCESSING, &pp, &device);
  }

  bool ok = false;
  if (SUCCEEDED(hr) && device) {
    *outVTable = *reinterpret_cast<void***>(device);
    ok = true;
  }

  if (ok) {
    // Keep the device and driver alive for the lifetime of the hook targets.
    g_probeD3D = d3d;
    g_probeDevice = device;
  } else {
    if (device) device->Release();
    d3d->Release();
  }
  DestroyWindow(hwnd);
  UnregisterClassW(wc.lpszClassName, wc.hInstance);
  return ok;
}

}  // namespace

bool CreateD3D9Hooks() {
  void** vtable = nullptr;
  if (!AcquireDeviceVTable(&vtable)) {
    Log("D3D9 probe device creation failed");
    return false;
  }

  // IDirect3DDevice9 vtable: Reset = 16, EndScene = 42.
  if (MH_CreateHook(vtable[42], reinterpret_cast<void*>(&HookedEndScene),
                    reinterpret_cast<void**>(&g_originalEndScene)) != MH_OK) {
    Log("D3D9 EndScene hook creation failed");
    return false;
  }
  if (MH_CreateHook(vtable[16], reinterpret_cast<void*>(&HookedReset),
                    reinterpret_cast<void**>(&g_originalReset)) != MH_OK) {
    MH_RemoveHook(vtable[42]);
    Log("D3D9 Reset hook creation failed; EndScene hook rolled back");
    return false;
  }
  Log("D3D9 hooks created");
  return true;
}

void ReleaseD3D9() {
  if (g_inited) {
    ImGui_ImplDX9_Shutdown();
    g_inited = false;
  }
  g_device = nullptr;
  if (g_probeDevice) { g_probeDevice->Release(); g_probeDevice = nullptr; }
  if (g_probeD3D) { g_probeD3D->Release(); g_probeD3D = nullptr; }
}

}  // namespace overlay
