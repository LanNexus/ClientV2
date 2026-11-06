#include "overlay_ui.h"
#include "state.h"
#include "ipc_client.h"

#include "imgui.h"

#include <string>

namespace overlay {
namespace {

const ImVec4 kSurface(0.075f, 0.085f, 0.11f, 1.0f);
const ImVec4 kCard(0.115f, 0.13f, 0.165f, 1.0f);
const ImVec4 kText(0.94f, 0.95f, 0.98f, 1.0f);
const ImVec4 kSecondary(0.64f, 0.68f, 0.76f, 1.0f);
const ImVec4 kDanger(0.68f, 0.20f, 0.25f, 1.0f);
const ImVec4 kDangerHover(0.80f, 0.27f, 0.32f, 1.0f);

ImVec4 Accent() {
  const COLORREF color = GetSysColor(COLOR_HIGHLIGHT);
  return ImVec4(GetRValue(color) / 255.0f, GetGValue(color) / 255.0f,
                GetBValue(color) / 255.0f, 1.0f);
}

struct Snapshot {
  std::string gameName;
  std::string peer;
  bool inCall = false;
  bool muted = false;
  bool incoming = false;
  bool connected = false;
};

Snapshot ReadSnapshot() {
  OverlayState& st = State();
  std::lock_guard<std::mutex> lock(st.mutex);
  Snapshot s;
  s.gameName = st.gameName;
  s.peer = st.peer;
  s.inCall = st.inCall;
  s.muted = st.muted;
  s.incoming = st.incoming;
  s.connected = st.connected;
  return s;
}

bool AccentButton(const char* label, const ImVec2& size, const ImVec4& base,
                  const ImVec4& hover) {
  ImGui::PushStyleColor(ImGuiCol_Button, base);
  ImGui::PushStyleColor(ImGuiCol_ButtonHovered, hover);
  ImGui::PushStyleColor(ImGuiCol_ButtonActive, base);
  bool pressed = ImGui::Button(label, size);
  ImGui::PopStyleColor(3);
  return pressed;
}

}  // namespace

void DrawOverlay() {
  if (!State().visible.load()) return;

  const Snapshot s = ReadSnapshot();
  ImGuiIO& io = ImGui::GetIO();
  if (io.DisplaySize.x <= 0 || io.DisplaySize.y <= 0) return;
  const ImVec4 accent = Accent();
  ImVec4 accentHover = accent;
  accentHover.x = accent.x * 0.8f + 0.2f;
  accentHover.y = accent.y * 0.8f + 0.2f;
  accentHover.z = accent.z * 0.8f + 0.2f;

  // Draw behind all overlay windows without touching the game's framebuffer.
  ImGui::GetBackgroundDrawList()->AddRectFilled(
      ImVec2(0, 0), io.DisplaySize, IM_COL32(0, 0, 0, 166));

  ImGui::SetNextWindowSize(ImVec2(io.DisplaySize.x < 592 ? io.DisplaySize.x - 32 : 560, 0),
                          ImGuiCond_Always);
  ImGui::SetNextWindowSizeConstraints(ImVec2(0, 0),
      ImVec2(io.DisplaySize.x, io.DisplaySize.y - 16));
  ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x * 0.5f, io.DisplaySize.y * 0.5f),
                          ImGuiCond_Always, ImVec2(0.5f, 0.5f));

  const ImGuiWindowFlags flags = ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoResize |
      ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoMove |
      ImGuiWindowFlags_AlwaysAutoResize;

  ImGui::PushStyleColor(ImGuiCol_WindowBg, kSurface);
  ImGui::PushStyleColor(ImGuiCol_ChildBg, kCard);
  ImGui::PushStyleColor(ImGuiCol_Text, kText);
  ImGui::PushStyleColor(ImGuiCol_TextDisabled, kSecondary);
  ImGui::PushStyleColor(ImGuiCol_Border, ImVec4(1, 1, 1, 0.08f));
  ImGui::PushStyleVar(ImGuiStyleVar_WindowRounding, 24.0f);
  ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(24, 24));
  ImGui::PushStyleVar(ImGuiStyleVar_FrameRounding, 12.0f);
  ImGui::PushStyleVar(ImGuiStyleVar_ChildRounding, 16.0f);
  ImGui::PushStyleVar(ImGuiStyleVar_ItemSpacing, ImVec2(12, 12));
  if (ImGui::Begin("LAN Nexus Overlay", nullptr, flags)) {
    ImGui::TextColored(accent, "LAN NEXUS");
    ImGui::SameLine();
    ImGui::TextDisabled("IN-GAME");
    ImGui::SameLine(ImGui::GetWindowContentRegionMax().x - 32);
    if (ImGui::SmallButton("X##close")) State().visible.store(false);
    if (ImGui::IsItemHovered()) ImGui::SetTooltip("Close overlay (CTRL+L)");
    ImGui::TextDisabled("Stay in the game. Stay connected.");
    ImGui::Spacing();

    const ImGuiChildFlags cardFlags = ImGuiChildFlags_AlwaysUseWindowPadding |
        ImGuiChildFlags_AutoResizeY;
    if (ImGui::BeginChild("NowPlaying", ImVec2(0, 0), cardFlags)) {
      ImGui::TextDisabled("NOW PLAYING");
      ImGui::SetWindowFontScale(1.3f);
      ImGui::TextWrapped("%s", s.gameName.empty() ? "Your game" : s.gameName.c_str());
      ImGui::SetWindowFontScale(1.0f);
    }
    ImGui::EndChild();
    if (ImGui::BeginChild("Voice", ImVec2(0, 0), cardFlags)) {
      ImGui::TextDisabled("VOICE CHAT");
      const char* status = !s.connected ? "LAN Nexus disconnected" :
          s.incoming ? "Incoming call" : s.inCall ? "Call in progress" : "You're all caught up";
      ImGui::TextColored(s.connected ? accent : kSecondary, "%s", status);
      if (!s.peer.empty() && (s.inCall || s.incoming) && s.connected) {
        ImGui::TextWrapped("%s", s.peer.c_str());
      } else {
        ImGui::TextWrapped("%s", s.connected
            ? "Call controls appear here when someone calls."
            : "Waiting for a connection to the LAN Nexus app.");
      }
      if (s.inCall && !s.incoming && s.connected) {
        ImGui::TextDisabled("%s", s.muted ? "Microphone muted" : "Microphone on");
      }
      const float fullW = ImGui::GetContentRegionAvail().x;
      const ImVec2 full(fullW, 44);
      const ImVec2 half((fullW - ImGui::GetStyle().ItemSpacing.x) * 0.5f, 44);
      ImGui::BeginDisabled(!s.connected);
      if (s.incoming) {
        if (AccentButton("Join call", full, accent, accentHover)) QueueAction("join");
      } else if (s.inCall) {
        if (AccentButton(s.muted ? "Unmute mic" : "Mute mic", half, accent, accentHover))
          QueueAction("mute");
        ImGui::SameLine();
        if (AccentButton("End call", half, kDanger, kDangerHover)) QueueAction("end");
      }
      ImGui::EndDisabled();
    }
    ImGui::EndChild();
    ImGui::TextDisabled("CTRL+L  /  Return to game");
  }
  ImGui::End();
  ImGui::PopStyleVar(5);
  ImGui::PopStyleColor(5);
}

}  // namespace overlay
