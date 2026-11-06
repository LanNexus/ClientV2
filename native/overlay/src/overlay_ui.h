#pragma once

namespace overlay {

// Build the Dear ImGui overlay window for the current frame.
// Must be called between ImGui::NewFrame() and ImGui::Render().
void DrawOverlay();

}  // namespace overlay
