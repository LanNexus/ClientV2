#include "hooks.h"
#include "overlay_common.h"
#include "diagnostics.h"

#include <windows.h>
#include <d3d11.h>
#include <dxgi.h>

#include "MinHook.h"
#include "imgui.h"
#include "imgui_impl_dx11.h"

namespace overlay {
namespace {

using PresentFn = HRESULT(STDMETHODCALLTYPE*)(IDXGISwapChain*, UINT, UINT);
using ResizeBuffersFn = HRESULT(STDMETHODCALLTYPE*)(IDXGISwapChain*, UINT, UINT, UINT,
                                                    DXGI_FORMAT, UINT);

PresentFn g_originalPresent = nullptr;
ResizeBuffersFn g_originalResizeBuffers = nullptr;

ID3D11Device* g_device = nullptr;
ID3D11DeviceContext* g_context = nullptr;
ID3D11RenderTargetView* g_rtv = nullptr;
bool g_inited = false;
IDXGISwapChain* g_probeSwapChain = nullptr;
ID3D11Device* g_probeDevice = nullptr;
ID3D11DeviceContext* g_probeContext = nullptr;

void CreateRenderTarget(IDXGISwapChain* swapChain) {
  ID3D11Texture2D* backBuffer = nullptr;
  if (SUCCEEDED(swapChain->GetBuffer(0, IID_PPV_ARGS(&backBuffer))) && backBuffer) {
    g_device->CreateRenderTargetView(backBuffer, nullptr, &g_rtv);
    backBuffer->Release();
  }
}

void ReleaseRenderTarget() {
  if (g_rtv) {
    g_rtv->Release();
    g_rtv = nullptr;
  }
}

bool EnsureInitialised(IDXGISwapChain* swapChain) {
  if (g_inited) return true;

  if (FAILED(swapChain->GetDevice(IID_PPV_ARGS(&g_device)))) return false;
  g_device->GetImmediateContext(&g_context);

  DXGI_SWAP_CHAIN_DESC desc;
  swapChain->GetDesc(&desc);

  InitImGuiCommon(desc.OutputWindow);
  if (!ImGuiReady() || !ImGui_ImplDX11_Init(g_device, g_context)) {
    Log("D3D11 renderer initialization failed");
    return false;
  }
  CreateRenderTarget(swapChain);

  g_inited = true;
  Log("D3D11 renderer initialized");
  return true;
}

HRESULT STDMETHODCALLTYPE HookedPresent(IDXGISwapChain* swapChain, UINT syncInterval,
                                        UINT flags) {
  if (EnsureInitialised(swapChain)) {
    if (!g_rtv) CreateRenderTarget(swapChain);

    ImGui_ImplDX11_NewFrame();
    RenderOverlayFrame();
    if (g_rtv) {
      ID3D11RenderTargetView* previousTarget = nullptr;
      ID3D11DepthStencilView* previousDepth = nullptr;
      g_context->OMGetRenderTargets(1, &previousTarget, &previousDepth);
      g_context->OMSetRenderTargets(1, &g_rtv, nullptr);
      ImGui_ImplDX11_RenderDrawData(ImGui::GetDrawData());
      static bool loggedFrame = false;
      if (!loggedFrame) { Log("D3D11 frame rendered"); loggedFrame = true; }
      g_context->OMSetRenderTargets(1, &previousTarget, previousDepth);
      if (previousTarget) previousTarget->Release();
      if (previousDepth) previousDepth->Release();
    }
  }
  return g_originalPresent(swapChain, syncInterval, flags);
}

HRESULT STDMETHODCALLTYPE HookedResizeBuffers(IDXGISwapChain* swapChain, UINT bufferCount,
                                              UINT width, UINT height,
                                              DXGI_FORMAT newFormat, UINT swapChainFlags) {
  ReleaseRenderTarget();
  HRESULT hr = g_originalResizeBuffers(swapChain, bufferCount, width, height, newFormat,
                                       swapChainFlags);
  if (g_inited) CreateRenderTarget(swapChain);
  return hr;
}

// Build a throwaway device + swap chain to read the DXGI vtable addresses.
bool AcquireSwapChainVTable(void*** outVTable) {
  WNDCLASSEXW wc = {sizeof(WNDCLASSEXW)};
  wc.lpfnWndProc = DefWindowProcW;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = L"LanNexusOverlayDummyDx11";
  RegisterClassExW(&wc);
  HWND hwnd = CreateWindowW(wc.lpszClassName, L"", WS_OVERLAPPEDWINDOW, 0, 0, 100, 100,
                            nullptr, nullptr, wc.hInstance, nullptr);
  if (!hwnd) {
    UnregisterClassW(wc.lpszClassName, wc.hInstance);
    return false;
  }

  DXGI_SWAP_CHAIN_DESC scd = {};
  scd.BufferCount = 1;
  scd.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
  scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
  scd.OutputWindow = hwnd;
  scd.SampleDesc.Count = 1;
  scd.Windowed = TRUE;
  scd.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;

  const D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_10_0};
  IDXGISwapChain* swapChain = nullptr;
  ID3D11Device* device = nullptr;
  ID3D11DeviceContext* context = nullptr;

  HRESULT hr = D3D11CreateDeviceAndSwapChain(
      nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, levels, 2, D3D11_SDK_VERSION, &scd,
      &swapChain, &device, nullptr, &context);

  bool ok = false;
  if (SUCCEEDED(hr) && swapChain) {
    *outVTable = *reinterpret_cast<void***>(swapChain);
    ok = true;
  }

  if (ok) {
    g_probeSwapChain = swapChain;
    g_probeDevice = device;
    g_probeContext = context;
  } else {
    if (swapChain) swapChain->Release();
    if (device) device->Release();
    if (context) context->Release();
  }
  DestroyWindow(hwnd);
  UnregisterClassW(wc.lpszClassName, wc.hInstance);
  return ok;
}

}  // namespace

bool CreateD3D11Hooks() {
  void** vtable = nullptr;
  if (!AcquireSwapChainVTable(&vtable)) return false;

  // IDXGISwapChain vtable: Present = 8, ResizeBuffers = 13.
  if (MH_CreateHook(vtable[8], reinterpret_cast<void*>(&HookedPresent),
                    reinterpret_cast<void**>(&g_originalPresent)) != MH_OK) {
    return false;
  }
  if (MH_CreateHook(vtable[13], reinterpret_cast<void*>(&HookedResizeBuffers),
                    reinterpret_cast<void**>(&g_originalResizeBuffers)) != MH_OK) {
    MH_RemoveHook(vtable[8]);
    return false;
  }
  return true;
}

void ReleaseD3D11() {
  if (g_inited) {
    ImGui_ImplDX11_Shutdown();
    g_inited = false;
  }
  ReleaseRenderTarget();
  if (g_context) { g_context->Release(); g_context = nullptr; }
  if (g_device) { g_device->Release(); g_device = nullptr; }
  if (g_probeSwapChain) { g_probeSwapChain->Release(); g_probeSwapChain = nullptr; }
  if (g_probeContext) { g_probeContext->Release(); g_probeContext = nullptr; }
  if (g_probeDevice) { g_probeDevice->Release(); g_probeDevice = nullptr; }
}

}  // namespace overlay
