#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

usage() {
  cat <<'EOF'
Usage: scripts/build_appimage.sh [--skip-flutter-build] [--skip-umu]

Builds a versioned, portable Linux AppImage. This is a packaging script, not an
installer; run the generated AppImage directly or use an AppImage manager.

Environment:
  APPIMAGE_TOOL   Path or command name for appimagetool.
  UMU_RUN_SOURCE  Path to a portable, executable umu-run zipapp.
  FLUTTER_BUILD_ARGS
                  Additional arguments passed to `flutter build linux`.
EOF
}

SKIP_FLUTTER_BUILD=0
SKIP_UMU=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-flutter-build) SKIP_FLUTTER_BUILD=1 ;;
    --skip-umu) SKIP_UMU=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

fail() {
  echo "Error: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "Required command '$1' was not found in PATH."
}

[[ "$(uname -m)" == "x86_64" ]] || fail "AppImage packaging currently supports Linux x86-64 only."
require_command flutter
require_command file
require_command ldd
require_command readlink
require_command sha256sum

VERSION="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml)"
[[ "$VERSION" == *+* ]] || fail "pubspec.yaml version must include a build number (for example 2.1.3+23)."
SEMVER="${VERSION%%+*}"
BUILD="${VERSION##*+}"
ARCH="$(uname -m)"
BUNDLE="build/linux/x64/release/bundle"
APPDIR="build/AppDir"
OUTDIR="dist/${BUILD}/${VERSION}-linux"
OUTFILE="${OUTDIR}/LANexus-${SEMVER}-${ARCH}.AppImage"
UMU_VERSION="1.4.4"
UMU_ARCHIVE_URL="https://github.com/Open-Wine-Components/umu-launcher/releases/download/${UMU_VERSION}/umu-launcher-${UMU_VERSION}-zipapp.tar"
UMU_ARCHIVE_SHA256="eb590691841f7fad3fc3ad8fd5db4ccb87849fe7948e62b28ece7a4ee48cc851"
TEMP_DIR=""

cleanup() {
  [[ -z "$TEMP_DIR" ]] || rm -rf "$TEMP_DIR"
}
trap cleanup EXIT

find_appimage_tool() {
  if [[ -n "${APPIMAGE_TOOL:-}" ]]; then
    if [[ "$APPIMAGE_TOOL" == */* ]]; then
      printf '%s\n' "$APPIMAGE_TOOL"
    else
      command -v "$APPIMAGE_TOOL" 2>/dev/null || true
    fi
    return
  fi

  command -v appimagetool 2>/dev/null || true
  [[ -x /tmp/lannexus-appimage-tools/appimagetool.AppImage ]] && \
    printf '%s\n' /tmp/lannexus-appimage-tools/appimagetool.AppImage
}

APPIMAGE_TOOL="$(find_appimage_tool | head -n 1)"
[[ -n "$APPIMAGE_TOOL" ]] || fail \
  "appimagetool was not found. Install it on PATH or set APPIMAGE_TOOL=/path/to/appimagetool.AppImage."
[[ -x "$APPIMAGE_TOOL" ]] || fail "AppImage tool is not executable: $APPIMAGE_TOOL"

# AppImage-hosted appimagetool builds commonly need FUSE. APPIMAGE_EXTRACT_AND_RUN
# uses their embedded extraction runtime and also works on FUSE-less systems.
APPIMAGE_EXTRACT_AND_RUN=1 "$APPIMAGE_TOOL" --version >/dev/null 2>&1 || \
  fail "Cannot execute appimagetool: $APPIMAGE_TOOL"

if [[ "$SKIP_FLUTTER_BUILD" -eq 0 ]]; then
  if [[ -n "${FLUTTER_BUILD_ARGS:-}" ]]; then
    # shellcheck disable=SC2206
    flutter_args=($FLUTTER_BUILD_ARGS)
    flutter build linux --release "${flutter_args[@]}"
  else
    flutter build linux --release
  fi
fi
[[ -x "$BUNDLE/LanNexus" ]] || fail "Flutter release bundle is missing: $BUNDLE/LanNexus"

rm -rf "$APPDIR"
mkdir -p \
  "$APPDIR/usr/bin" \
  "$APPDIR/usr/share/applications" \
  "$APPDIR/usr/share/icons/hicolor/256x256/apps"
cp -a "$BUNDLE/." "$APPDIR/usr/bin/"
cp assets/icons/256x256.png "$APPDIR/usr/share/icons/hicolor/256x256/apps/LANexus.png"
cp assets/icons/256x256.png "$APPDIR/LANexus.png"

# Bundle the OpenSSL ABI actually required by this release. These are copied as
# real files with their SONAME names; broad desktop stacks remain host-provided.
mapfile -t OPENSSL_LIBRARIES < <(
  LD_LIBRARY_PATH="$BUNDLE/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ldd "$BUNDLE/LanNexus" |
    awk '$1 ~ /^lib(crypto|ssl)\.so\./ && $2 == "=>" && $3 ~ /^\// { print $3 }' |
    sort -u
)
for library in "${OPENSSL_LIBRARIES[@]}"; do
  real_library="$(readlink -f "$library")"
  [[ -f "$real_library" ]] || fail "Cannot resolve required OpenSSL library: $library"
  file "$real_library" | grep -q 'ELF 64-bit.*x86-64' || \
    fail "Required OpenSSL library is not x86-64 ELF: $real_library"
  install -m 0644 "$real_library" "$APPDIR/usr/bin/lib/$(basename "$library")"
  printf 'Bundled native dependency %s from %s\n' "$(basename "$library")" "$real_library"
done

if [[ "$SKIP_UMU" -eq 0 ]]; then
  UMU_SOURCE="${UMU_RUN_SOURCE:-}"
  if [[ -z "$UMU_SOURCE" ]]; then
    require_command curl
    require_command tar
    TEMP_DIR="$(mktemp -d)"
    curl --fail --location --retry 3 --silent --show-error "$UMU_ARCHIVE_URL" \
      --output "$TEMP_DIR/umu.tar"
    printf '%s  %s\n' "$UMU_ARCHIVE_SHA256" "$TEMP_DIR/umu.tar" | sha256sum --check --status || \
      fail "Downloaded umu-run archive failed its SHA-256 check."
    tar -xf "$TEMP_DIR/umu.tar" -C "$TEMP_DIR"
    UMU_SOURCE="$TEMP_DIR/umu/umu-run"
  fi
  [[ -x "$UMU_SOURCE" ]] || fail "UMU_RUN_SOURCE is not executable: $UMU_SOURCE"
  install -m 0755 "$UMU_SOURCE" "$APPDIR/usr/bin/umu-run"
  printf 'Bundled umu-run from %s\n' "$UMU_SOURCE"
fi

cat > "$APPDIR/LANexus.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=LAN Nexus
Comment=Discover and launch LAN games
Exec=LanNexus %u
Icon=LANexus
Terminal=false
Categories=Game;
MimeType=x-scheme-handler/lannexus;
StartupWMClass=cloud.lanNexus
EOF
install -m 0644 "$APPDIR/LANexus.desktop" "$APPDIR/usr/share/applications/cloud.lanNexus.desktop"
ln -sf LANexus.desktop "$APPDIR/cloud.lanNexus.desktop"

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
export APPDIR="$HERE"
export LD_LIBRARY_PATH="$HERE/usr/bin/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$HERE/usr/bin/LanNexus" "$@"
EOF
chmod 0755 "$APPDIR/AppRun" "$APPDIR/usr/bin/LanNexus"
mkdir -p "$OUTDIR"
rm -f "$OUTFILE" "$OUTFILE.sha256"

APPIMAGE_EXTRACT_AND_RUN=1 "$APPIMAGE_TOOL" --no-appstream "$APPDIR" "$OUTFILE"
chmod 0755 "$OUTFILE"
sha256sum "$OUTFILE" | sed "s|  $OUTFILE$|  $(basename "$OUTFILE")|" > "$OUTFILE.sha256"

printf 'Built %s\n' "$OUTFILE"
printf 'SHA-256: %s\n' "$(cut -d ' ' -f 1 "$OUTFILE.sha256")"
printf 'Size: %s bytes\n' "$(stat -c '%s' "$OUTFILE")"
