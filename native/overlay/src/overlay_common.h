#pragma once
#include <windows.h>

// Backend-agnostic overlay plumbing shared by the Direct3D 9 and Direct3D 11
// hooks: a single ImGui context, the Win32 platform backend, the game WndProc
// hook, the CTRL+L toggle and the per-frame UI build/render.
namespace overlay {

// Create the ImGui context + Win32 backend and hook the game's WndProc.
// Idempotent: only the first call does work. Must be called once a graphics
// backend knows the game's window handle.
void InitImGuiCommon(HWND hwnd);

bool ImGuiReady();

// Build and render the overlay for this frame. The caller must invoke the
// graphics backend's NewFrame() *before* this, and RenderDrawData() *after*.
void RenderOverlayFrame();

// Tear down the Win32 backend + ImGui context and restore the WndProc.
void ShutdownImGuiCommon();

}  // namespace overlay
