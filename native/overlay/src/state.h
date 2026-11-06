#pragma once
#include <windows.h>
#include <string>
#include <mutex>
#include <atomic>

// ---------------------------------------------------------------------------
// Shared overlay state.
//
// The named-pipe client (ipc_client.cpp) writes into this struct whenever the
// LAN Nexus app pushes a STATE message, and reads the pending action so it can
// forward it back. The render thread (dx11_hook.cpp / overlay_ui.cpp) reads the
// state to draw the overlay and sets pending actions when the user clicks a
// button. All access is guarded by `mutex`.
// ---------------------------------------------------------------------------

namespace overlay {

struct OverlayState {
  std::mutex mutex;

  // Pushed from the LAN Nexus app (STATE messages).
  std::string gameName = "";
  bool inCall = false;
  bool muted = false;
  bool incoming = false;   // an incoming call is ringing
  std::string peer = "";   // remote party / room label
  bool connected = false;  // pipe currently connected to the app

  // Toggled by the CTRL+L hotkey; read by the render loop.
  std::atomic<bool> visible{false};
};

// The single global overlay state instance.
OverlayState& State();

}  // namespace overlay
