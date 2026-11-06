#include "state.h"
#include "overlay_ui.h"
#include "imgui.h"
#include <cstdio>
#include <cstdlib>

namespace overlay {
OverlayState& State() {
  static OverlayState state;
  return state;
}
void QueueAction(const std::string&) {
  fprintf(stderr, "Unexpected action without input\n");
  exit(1);
}
}

void Require(bool condition, const char* message) {
  if (!condition) { fprintf(stderr, "%s\n", message); exit(1); }
}

void Frame(bool visible) {
  overlay::State().visible.store(visible);
  ImGui::NewFrame();
  overlay::DrawOverlay();
  ImGui::Render();
  const ImDrawData* data = ImGui::GetDrawData();
  if (!visible) {
    Require(data->TotalVtxCount == 0, "Hidden overlay must not dim or draw");
    return;
  }
  Require(data->CmdListsCount > 0, "Visible overlay has no geometry");
  const ImDrawList* background = data->CmdLists[0];
  Require(background->VtxBuffer.Size >= 4, "Missing backdrop rectangle");
  const auto& vertices = background->VtxBuffer;
  Require(vertices[0].pos.x == 0 && vertices[0].pos.y == 0, "Backdrop origin wrong");
  Require(vertices[2].pos.x == ImGui::GetIO().DisplaySize.x &&
          vertices[2].pos.y == ImGui::GetIO().DisplaySize.y, "Backdrop must cover viewport");
  for (int i = 0; i < 4; ++i) {
    Require(vertices[i].col == IM_COL32(0, 0, 0, 166), "Backdrop must be 65% black");
  }
}

int main() {
  ImGui::CreateContext();
  auto& io = ImGui::GetIO();
  io.IniFilename = nullptr;
  io.DisplaySize = ImVec2(1280, 720);
  io.DeltaTime = 1.0f / 60.0f;
  unsigned char* pixels;
  int width, height;
  io.Fonts->GetTexDataAsRGBA32(&pixels, &width, &height);
  Frame(false);
  auto& state = overlay::State();
  state.gameName = "Portal 2";
  // Cover disconnected, idle, incoming, active and muted states at common sizes.
  for (const ImVec2 size : {ImVec2(1280, 720), ImVec2(800, 600), ImVec2(480, 360)}) {
    io.DisplaySize = size;
    for (int mode = 0; mode < 5; ++mode) {
      state.connected = mode != 0;
      state.incoming = mode == 2;
      state.inCall = mode >= 3;
      state.muted = mode == 4;
      state.peer = "LAN party voice";
      Frame(true);
      Frame(true);
      Frame(false);
    }
  }
  ImGui::DestroyContext();
  puts("Overlay UI: full-screen 65% dim, no hidden geometry, all call states passed");
  return 0;
}
