# Builds the LAN Nexus in-game overlay DLL + injector for x86 and x64, and
# copies the artifacts into assets/native/.
#
# Usage:
#   pwsh scripts/build_overlay.ps1            # Release build, both architectures
#   pwsh scripts/build_overlay.ps1 -Config Debug
#
# Requires: CMake 3.20+, Visual Studio with the C++ x86 and x64 toolchains.
# The first configure downloads MinHook and Dear ImGui via CMake FetchContent.
#
# Old games such as Battlefield 2 and Portal 2 are 32-bit Direct3D 9, so the
# x86 artifacts are the primary target; x64 covers newer titles.

param(
  [string]$Config = "Release"
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$overlayDir = Join-Path $repoRoot "native\overlay"
$assetDir = Join-Path $repoRoot "assets\native"
New-Item -ItemType Directory -Force -Path $assetDir | Out-Null

function Build-Arch([string]$Arch, [string]$Suffix) {
  $buildDir = Join-Path $overlayDir "build-$Suffix"

  Write-Host "Configuring overlay ($Arch / $Config)..." -ForegroundColor Cyan
  cmake -S $overlayDir -B $buildDir -A $Arch
  if ($LASTEXITCODE -ne 0) { throw "CMake configure failed for $Arch" }

  Write-Host "Building overlay ($Arch)..." -ForegroundColor Cyan
  cmake --build $buildDir --config $Config
  if ($LASTEXITCODE -ne 0) { throw "CMake build failed for $Arch" }

  ctest --test-dir $buildDir -C $Config --output-on-failure
  if ($LASTEXITCODE -ne 0) { throw "Overlay smoke tests failed for $Arch; not copying artifacts" }

  $dll = Join-Path $buildDir "$Config\lannexus_overlay.dll"
  $exe = Join-Path $buildDir "$Config\lannexus_injector.exe"
  if (-not (Test-Path $dll)) { throw "Missing $dll" }
  if (-not (Test-Path $exe)) { throw "Missing $exe" }

  Copy-Item $dll (Join-Path $assetDir "lannexus_overlay_$Suffix.dll") -Force
  Copy-Item $exe (Join-Path $assetDir "lannexus_injector_$Suffix.exe") -Force
}

Build-Arch -Arch "Win32" -Suffix "x86"
Build-Arch -Arch "x64" -Suffix "x64"

Write-Host "Overlay artifacts built and copied to assets/native/:" -ForegroundColor Green
Get-ChildItem $assetDir | Select-Object Name, Length | Format-Table | Out-String | Write-Host
