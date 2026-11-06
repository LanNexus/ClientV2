#include "overlay_common.h"
#include "overlay_ui.h"
#include "state.h"
#include "diagnostics.h"

#include "imgui.h"
#include "imgui_impl_win32.h"

extern IMGUI_IMPL_API LRESULT ImGui_ImplWin32_WndProcHandler(HWND hWnd, UINT msg,
                                                             WPARAM wParam, LPARAM lParam);

namespace overlay {
namespace {

HWND g_window = nullptr;
WNDPROC g_originalWndProc = nullptr;
bool g_inited = false;
bool g_hotkeyWasDown = false;

// Edge-detected CTRL+L toggle.
void UpdateHotkey() {
  bool ctrl = (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0;
  bool l = (GetAsyncKeyState('L') & 0x8000) != 0;
  bool down = ctrl && l;
  if (down && !g_hotkeyWasDown) {
    State().visible.store(!State().visible.load());
    Log(State().visible.load() ? "Overlay opened" : "Overlay closed");
  }
  g_hotkeyWasDown = down;
}

LRESULT CALLBACK HookedWndProc(HWND hWnd, UINT msg, WPARAM wParam, LPARAM lParam) {
  if (State().visible.load()) {
    ImGui_ImplWin32_WndProcHandler(hWnd, msg, wParam, lParam);
    switch (msg) {
      case WM_LBUTTONDOWN: case WM_LBUTTONUP: case WM_LBUTTONDBLCLK:
      case WM_RBUTTONDOWN: case WM_RBUTTONUP: case WM_RBUTTONDBLCLK:
      case WM_MBUTTONDOWN: case WM_MBUTTONUP: case WM_MBUTTONDBLCLK:
      case WM_MOUSEWHEEL: case WM_MOUSEMOVE:
      case WM_KEYDOWN: case WM_KEYUP: case WM_CHAR:
      case WM_SYSKEYDOWN: case WM_SYSKEYUP:
        return 1;  // swallow input while the overlay is open
      default:
        break;
    }
  }
  return CallWindowProcW(g_originalWndProc, hWnd, msg, wParam, lParam);
}

}  // namespace

void InitImGuiCommon(HWND hwnd) {
  if (g_inited || hwnd == nullptr) return;

  IMGUI_CHECKVERSION();
  ImGui::CreateContext();
  ImGuiIO& io = ImGui::GetIO();
  io.IniFilename = nullptr;
  ImFontConfig font;
  font.SizePixels = 18.0f;
  io.Fonts->AddFontDefault(&font);
  io.ConfigFlags |= ImGuiConfigFlags_NavEnableKeyboard;
  ImGui::StyleColorsDark();

  ImGui_ImplWin32_Init(hwnd);

  g_window = hwnd;
  g_originalWndProc = reinterpret_cast<WNDPROC>(
      SetWindowLongPtrW(hwnd, GWLP_WNDPROC,
                        reinterpret_cast<LONG_PTR>(HookedWndProc)));
  g_inited = true;
  Log("ImGui Win32 context initialized");
}

bool ImGuiReady() { return g_inited; }

void RenderOverlayFrame() {
  UpdateHotkey();

  ImGuiIO& io = ImGui::GetIO();
  const bool visible = State().visible.load();
  io.ConfigFlags = visible ? (io.ConfigFlags & ~ImGuiConfigFlags_NoMouse)
                           : (io.ConfigFlags | ImGuiConfigFlags_NoMouse);

  ImGui_ImplWin32_NewFrame();
  ImGui::NewFrame();
  DrawOverlay();
  ImGui::Render();
}

void ShutdownImGuiCommon() {
  if (!g_inited) return;
  if (g_window && g_originalWndProc) {
    SetWindowLongPtrW(g_window, GWLP_WNDPROC,
                      reinterpret_cast<LONG_PTR>(g_originalWndProc));
  }
  ImGui_ImplWin32_Shutdown();
  ImGui::DestroyContext();
  g_window = nullptr;
  g_originalWndProc = nullptr;
  g_inited = false;
}

}  // namespace overlay
