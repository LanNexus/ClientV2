# LAN Nexus In-Game Overlay

A Steam/Discord-style in-game overlay for LAN Nexus games. The overlay is a
native DLL that is injected into **games LAN Nexus launches/manages** (never
arbitrary processes). It hooks the game's Direct3D 9/11 rendering and draws a
Dear ImGui panel on top of the game, toggled with **CTRL+L**.

The panel shows the running game + LAN Nexus branding and lets the player
**join**, **end**, and **mute** LAN Nexus SIP calls without alt-tabbing.

While open, the overlay dims the whole game viewport with a 65% black scrim.
Closing it removes both the scrim and panel. The dark, rounded panel uses
separate now-playing and voice-chat cards, larger type, and Windows highlight
color for accents. This native UI follows the app's Material-inspired layout;
it does not render Flutter widgets or replicate its dynamic color scheme exactly.

## How it works

```
  LAN Nexus app (Flutter/Dart)                 Game process (x86 or x64)
  ┌───────────────────────────┐                ┌────────────────────────────┐
  │ GameSessionTrackingService │  known PID     │  lannexus_overlay_*.dll     │
  │   └─ OverlayService ───────┤                │   ├─ D3D9 EndScene hook     │
  │        ├─ OverlayInjector  │                │   ├─ D3D11 Present hook     │
  │        │   (detect arch)   │                │   │   (MinHook + ImGui)     │
  │        │      │            │                │   ├─ CTRL+L hotkey          │
  │        │      ▼            │                │   └─ Winsock IPC client     │
  │        │  lannexus_injector_│── inject ────▶ │                            │
  │        │     {x86,x64}.exe  │               │                            │
  │        └─ OverlayIpcServer │◀── TCP ───────▶│                            │
  │            (127.0.0.1)     │   STATE/ACTION │                            │
  └───────────────────────────┘                └────────────────────────────┘
```

1. `GameSessionTrackingService` detects a known game start and reports its PID.
2. `OverlayService` detects the game's architecture (`IsWow64Process`) and runs
   the matching `lannexus_injector_{x86,x64}.exe`, which injects the matching
   `lannexus_overlay_{x86,x64}.dll` via `CreateRemoteThread` + `LoadLibraryW`.
   (The injector must match the target architecture, so a per-arch helper exe is
   used rather than injecting from the x64 app directly.)
3. The DLL installs both a Direct3D 9 (`IDirect3DDevice9::EndScene`) and a
   Direct3D 11 (`IDXGISwapChain::Present`) hook; whichever the game uses drives
   the overlay. It initialises ImGui and connects back over a loopback TCP
   socket. The app writes its port to `%TEMP%\lannexus_overlay.port`.
4. The app pushes call state (`STATE ...`); the overlay sends button presses
   back (`ACTION join|end|mute`), which map to `SipBackendService`.

## IPC protocol (newline-delimited UTF-8)

```
app -> overlay:  STATE game=<name>|incall=0|muted=0|incoming=0|peer=<label>
overlay -> app:  ACTION join | ACTION end | ACTION mute
```

## Building

```powershell
pwsh scripts/build_overlay.ps1
```

This builds `native/overlay` for both Win32 (x86) and x64 with CMake/MSVC and
copies the resulting DLLs and injector helpers into `assets/native/`:

```
assets/native/lannexus_overlay_x86.dll   lannexus_overlay_x64.dll
assets/native/lannexus_injector_x86.exe  lannexus_injector_x64.exe
```

They are bundled with the app and extracted to the application support directory
at runtime.

Dependencies are fetched automatically on first configure:
- [MinHook](https://github.com/TsudaKageyu/minhook) (MIT) — inline hooking
- [Dear ImGui](https://github.com/ocornut/imgui) (MIT) — overlay UI

The script runs a controlled rendering host for each architecture and API before
copying artifacts. These tests load the DLL into the test program itself, without
remote injection, and exercise visible rendering, hiding, D3D9 device reset,
D3D11 render-target preservation and process exit. They do not prove compatibility
with Portal 2, other games, anti-cheat or exclusive fullscreen.
UI tests also check full-viewport scrim coverage and opacity, zero geometry when
closed, and layout construction for all call states at multiple viewport sizes.

Release builds retain debugging symbols alongside the DLL in each
`build-*/Release/lannexus_overlay.pdb`. Keep the matching PDB with each tested
binary; addresses from a different build cannot be reliably symbolicated.

## Diagnostics and crash investigation

Each loaded overlay writes `%TEMP%\lannexus-overlay-<game-pid>.log`. It records
the build, hook initialization, renderer initialization, IPC changes, and hotkey
toggles. An exception whose instruction address is inside our DLL is logged
with its exception code, thread ID and DLL-relative address. The handler leaves
normal Windows exception processing unchanged; this is a best-effort text log,
not a crash dump, and it does not catch faults whose instruction is outside our
DLL. Logs remain local and are not uploaded.

If a game still crashes, retain that log and the Windows Application Error
event (faulting module, exception code and offset). A full crash dump may still
be necessary for a stack trace. If there is no log, the DLL may not have loaded,
or logging may have failed; check the app output and Windows Protection History.
Do not disable antivirus protection or add exclusions to collect diagnostics.

The startup crash recorded for Portal 2 at RVA `0x18D3` in the old x86 binary
was a read of D3D9 vtable slot 42 after releasing its temporary device and
Direct3D object. The probe objects now stay alive while hook targets are used.
The DLL is pinned for the process lifetime and does not join worker threads or
tear down rendering inside `DllMain` under the loader lock. Restart the game
to unload it or apply a new DLL; toggling injection off cannot unload an
already loaded overlay.

## Scope / limitations

- **Direct3D 9 and Direct3D 11** are hooked. Older games such as Battlefield 2
  and Portal 2 use D3D9; some newer games use D3D11. D3D12, D3D10,
  OpenGL and Vulkan are not yet hooked and will run without the overlay (the
  hook install fails gracefully).
- **x86 and x64** games are both supported via per-architecture DLL + injector.
- **Anti-cheat.** DLL injection + graphics hooking can be flagged by anti-cheat
  (EAC/BattlEye/VAC/Vanguard). The overlay only injects into LAN Nexus-managed
  games, and users can disable it in Settings → In-Game Overlay.
