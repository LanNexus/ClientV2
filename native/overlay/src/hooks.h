#pragma once

// Graphics hook coordination. The overlay installs both the Direct3D 9 and
// Direct3D 11 hooks; whichever API the game actually uses will drive the
// overlay. Old Source-engine titles (Battlefield 2, Portal 2, ...) use D3D9.
namespace overlay {

// Install all available graphics hooks. Returns true if at least one hook was
// created and enabled.
bool InstallGraphicsHooks();

// Remove all hooks and release graphics/ImGui resources.
void RemoveGraphicsHooks();

// Per-backend creation/teardown (implemented in dx9_hook.cpp / dx11_hook.cpp).
// These create (but do not enable) their MinHook hooks.
bool CreateD3D9Hooks();
void ReleaseD3D9();

bool CreateD3D11Hooks();
void ReleaseD3D11();

}  // namespace overlay
