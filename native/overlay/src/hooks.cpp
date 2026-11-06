#include "hooks.h"
#include "overlay_common.h"

#include "MinHook.h"

namespace overlay {

bool InstallGraphicsHooks() {
  if (MH_Initialize() != MH_OK) return false;

  const bool d3d11 = CreateD3D11Hooks();
  const bool d3d9 = CreateD3D9Hooks();
  if (!d3d11 && !d3d9) {
    MH_Uninitialize();
    return false;
  }

  return MH_EnableHook(MH_ALL_HOOKS) == MH_OK;
}

void RemoveGraphicsHooks() {
  MH_DisableHook(MH_ALL_HOOKS);
  MH_Uninitialize();
  ReleaseD3D11();
  ReleaseD3D9();
  ShutdownImGuiCommon();
}

}  // namespace overlay
