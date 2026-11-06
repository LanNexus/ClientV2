cmake_minimum_required(VERSION 3.20)
project(lannexus_overlay LANGUAGES C CXX)

# ---------------------------------------------------------------------------
# LAN Nexus in-game overlay DLL.
#
# This library is injected into a *known* LAN Nexus game process. It hooks the
# game's Direct3D 9/11 rendering and renders a Dear ImGui
# overlay on top of the game. A loopback TCP client talks back to the LAN Nexus
# Flutter application to show the running game / call state and to forward
# join / end / mute actions.
# ---------------------------------------------------------------------------

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT MSVC)
  message(FATAL_ERROR "The LAN Nexus overlay DLL must be built with MSVC (x64).")
endif()

include(FetchContent)

# MinHook – minimal x64 inline hooking library (MIT).
# v1.3.3 ships no CMakeLists, so we compile its sources directly.
FetchContent_Declare(
  minhook
  GIT_REPOSITORY https://github.com/TsudaKageyu/minhook.git
  GIT_TAG        v1.3.3
)
FetchContent_MakeAvailable(minhook)

set(MINHOOK_SOURCES
  ${minhook_SOURCE_DIR}/src/buffer.c
  ${minhook_SOURCE_DIR}/src/hook.c
  ${minhook_SOURCE_DIR}/src/trampoline.c
  ${minhook_SOURCE_DIR}/src/hde/hde32.c
  ${minhook_SOURCE_DIR}/src/hde/hde64.c
)

# Dear ImGui – immediate-mode GUI (MIT). Sources only, no CMake of its own.
FetchContent_Declare(
  imgui
  GIT_REPOSITORY https://github.com/ocornut/imgui.git
  GIT_TAG        v1.91.5
)
FetchContent_MakeAvailable(imgui)

set(IMGUI_SOURCES
  ${imgui_SOURCE_DIR}/imgui.cpp
  ${imgui_SOURCE_DIR}/imgui_draw.cpp
  ${imgui_SOURCE_DIR}/imgui_tables.cpp
  ${imgui_SOURCE_DIR}/imgui_widgets.cpp
  ${imgui_SOURCE_DIR}/backends/imgui_impl_dx9.cpp
  ${imgui_SOURCE_DIR}/backends/imgui_impl_dx11.cpp
  ${imgui_SOURCE_DIR}/backends/imgui_impl_win32.cpp
)

add_library(lannexus_overlay SHARED
  src/dllmain.cpp
  src/diagnostics.cpp
  src/hooks.cpp
  src/overlay_common.cpp
  src/dx9_hook.cpp
  src/dx11_hook.cpp
  src/overlay_ui.cpp
  src/ipc_client.cpp
  ${IMGUI_SOURCES}
  ${MINHOOK_SOURCES}
)

target_include_directories(lannexus_overlay PRIVATE
  ${imgui_SOURCE_DIR}
  ${imgui_SOURCE_DIR}/backends
  ${minhook_SOURCE_DIR}/include
  ${CMAKE_CURRENT_SOURCE_DIR}/src
)

target_link_libraries(lannexus_overlay PRIVATE
  d3d9
  d3d11
  dxgi
  d3dcompiler
)

# Produce a predictable name: lannexus_overlay.dll
set_target_properties(lannexus_overlay PROPERTIES
  OUTPUT_NAME "lannexus_overlay"
  PREFIX ""
)

target_compile_definitions(lannexus_overlay PRIVATE
  WIN32_LEAN_AND_MEAN
  NOMINMAX
  _CRT_SECURE_NO_WARNINGS
)
target_compile_options(lannexus_overlay PRIVATE /Zi)
target_link_options(lannexus_overlay PRIVATE /DEBUG /OPT:REF /OPT:ICF)

# Architecture-matched injector helper executable.
add_executable(lannexus_injector src/injector.cpp)
set_target_properties(lannexus_injector PROPERTIES OUTPUT_NAME "lannexus_injector")
target_compile_definitions(lannexus_injector PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)

include(CTest)
if(BUILD_TESTING)
  add_executable(overlay_ui_test tests/overlay_ui_test.cpp src/overlay_ui.cpp
    ${imgui_SOURCE_DIR}/imgui.cpp ${imgui_SOURCE_DIR}/imgui_draw.cpp
    ${imgui_SOURCE_DIR}/imgui_tables.cpp ${imgui_SOURCE_DIR}/imgui_widgets.cpp)
  target_include_directories(overlay_ui_test PRIVATE src ${imgui_SOURCE_DIR})
  target_compile_definitions(overlay_ui_test PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
  add_test(NAME overlay_ui COMMAND overlay_ui_test)
  add_executable(overlay_smoke tests/overlay_smoke.cpp)
  target_link_libraries(overlay_smoke PRIVATE d3d9 d3d11 dxgi)
  target_compile_definitions(overlay_smoke PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX)
  add_test(NAME overlay_d3d9 COMMAND overlay_smoke "$<TARGET_FILE:lannexus_overlay>" d3d9)
  add_test(NAME overlay_d3d11 COMMAND overlay_smoke "$<TARGET_FILE:lannexus_overlay>" d3d11)
  set_tests_properties(overlay_d3d9 overlay_d3d11 PROPERTIES TIMEOUT 30)
endif()
