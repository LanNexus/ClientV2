#include <windows.h>
#include <d3d9.h>
#include <d3d11.h>
#include <cstdio>
#include <string>

namespace {
void Require(bool condition, const char* message) {
  if (!condition) {
    fprintf(stderr, "%s (Win32 error %lu)\n", message, GetLastError());
    ExitProcess(1);
  }
}

void PumpMessages() {
  MSG message;
  while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
    TranslateMessage(&message);
    DispatchMessageW(&message);
  }
}

void CheckLog(const char* expected) {
  wchar_t temp[MAX_PATH], path[MAX_PATH];
  Require(GetTempPathW(MAX_PATH, temp) != 0, "GetTempPath failed");
  swprintf_s(path, L"%slannexus-overlay-%lu.log", temp, GetCurrentProcessId());
  HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                            nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  Require(file != INVALID_HANDLE_VALUE, "Overlay log missing");
  std::string contents;
  char buffer[1024];
  DWORD count;
  for (;;) {
    Require(ReadFile(file, buffer, sizeof(buffer), &count, nullptr) != FALSE, "Log read failed");
    if (count == 0) break;
    contents.append(buffer, count);
  }
  CloseHandle(file);
  Require(contents.find(expected) != std::string::npos, "Renderer hook did not run");
  Require(contents.find("EXCEPTION") == std::string::npos, "Overlay logged an exception");
}
}

int wmain(int argc, wchar_t** argv) {
  Require(argc == 3, "Usage: overlay_smoke <overlay.dll> <d3d9|d3d11>");
  const bool dx9 = wcscmp(argv[2], L"d3d9") == 0;
  WNDCLASSW cls = {};
  cls.lpfnWndProc = DefWindowProcW;
  cls.hInstance = GetModuleHandleW(nullptr);
  cls.lpszClassName = L"LanNexusOverlaySmoke";
  Require(RegisterClassW(&cls) != 0, "RegisterClass failed");
  HWND window = CreateWindowW(cls.lpszClassName, L"LAN Nexus overlay smoke test",
                              WS_OVERLAPPEDWINDOW, 0, 0, 640, 480,
                              nullptr, nullptr, cls.hInstance, nullptr);
  Require(window != nullptr, "CreateWindow failed");
  ShowWindow(window, SW_SHOWNOACTIVATE);

  IDirect3D9* d3d9 = nullptr;
  IDirect3DDevice9* device9 = nullptr;
  D3DPRESENT_PARAMETERS pp = {};
  ID3D11Device* device11 = nullptr;
  ID3D11DeviceContext* context11 = nullptr;
  IDXGISwapChain* chain = nullptr;
  ID3D11RenderTargetView* target = nullptr;
  if (dx9) {
    d3d9 = Direct3DCreate9(D3D_SDK_VERSION);
    Require(d3d9 != nullptr, "Direct3DCreate9 failed");
    pp.Windowed = TRUE;
    pp.SwapEffect = D3DSWAPEFFECT_DISCARD;
    pp.hDeviceWindow = window;
    Require(SUCCEEDED(d3d9->CreateDevice(D3DADAPTER_DEFAULT, D3DDEVTYPE_HAL, window,
                                        D3DCREATE_SOFTWARE_VERTEXPROCESSING,
                                        &pp, &device9)), "D3D9 device creation failed");
  } else {
    DXGI_SWAP_CHAIN_DESC desc = {};
    desc.BufferCount = 1;
    desc.BufferDesc.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.OutputWindow = window;
    desc.SampleDesc.Count = 1;
    desc.Windowed = TRUE;
    Require(SUCCEEDED(D3D11CreateDeviceAndSwapChain(nullptr, D3D_DRIVER_TYPE_HARDWARE,
                        nullptr, 0, nullptr, 0, D3D11_SDK_VERSION, &desc, &chain,
                        &device11, nullptr, &context11)), "D3D11 device creation failed");
    ID3D11Texture2D* buffer = nullptr;
    Require(SUCCEEDED(chain->GetBuffer(0, IID_PPV_ARGS(&buffer))), "GetBuffer failed");
    Require(SUCCEEDED(device11->CreateRenderTargetView(buffer, nullptr, &target)),
            "CreateRenderTargetView failed");
    buffer->Release();
  }

  // Load into this test program only: no injector and no external target process.
  HMODULE overlay = LoadLibraryW(argv[1]);
  Require(overlay != nullptr, "Overlay LoadLibrary failed");
  const auto status = reinterpret_cast<LONG(__cdecl*)()>(
      GetProcAddress(overlay, "OverlayStatus"));
  const auto show = reinterpret_cast<void(__cdecl*)(BOOL)>(
      GetProcAddress(overlay, "SetOverlayVisible"));
  Require(status && show, "Overlay diagnostic exports missing");
  const ULONGLONG deadline = GetTickCount64() + 10000;
  while (status() == 0 && GetTickCount64() < deadline) {
    PumpMessages();
    Sleep(10);
  }
  Require(status() == 1, "Overlay hook installation failed or timed out");
  show(TRUE);

  for (int frame = 0; frame < 90; ++frame) {
    PumpMessages();
    if (dx9) {
      if (frame == 45) Require(SUCCEEDED(device9->Reset(&pp)), "D3D9 Reset failed");
      Require(SUCCEEDED(device9->BeginScene()), "D3D9 BeginScene failed");
      device9->Clear(0, nullptr, D3DCLEAR_TARGET, D3DCOLOR_XRGB(20, 30, 40), 1, 0);
      Require(SUCCEEDED(device9->EndScene()), "D3D9 EndScene failed");
      Require(SUCCEEDED(device9->Present(nullptr, nullptr, nullptr, nullptr)), "D3D9 Present failed");
    } else {
      context11->OMSetRenderTargets(1, &target, nullptr);
      const float color[] = {0.1f, 0.15f, 0.2f, 1};
      context11->ClearRenderTargetView(target, color);
      Require(SUCCEEDED(chain->Present(0, 0)), "D3D11 Present failed");
      ID3D11RenderTargetView* restored = nullptr;
      context11->OMGetRenderTargets(1, &restored, nullptr);
      Require(restored == target, "Overlay changed host render target");
      if (restored) restored->Release();
    }
    if (frame == 60) show(FALSE);
    Sleep(16);
  }
  CheckLog(dx9 ? "D3D9 frame rendered" : "D3D11 frame rendered");
  show(FALSE);
  if (device9) device9->Release();
  if (d3d9) d3d9->Release();
  if (target) target->Release();
  if (chain) chain->Release();
  if (context11) context11->Release();
  if (device11) device11->Release();
  printf("%s overlay: visible rendering, hide, %s and process shutdown passed\n",
          dx9 ? "D3D9" : "D3D11", dx9 ? "device reset" : "render-state preservation");
  return 0;
}
