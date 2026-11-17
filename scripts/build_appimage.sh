#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

APPIMAGE_TOOL="${APPIMAGE_TOOL:-/tmp/lannexus-appimage-tools/appimagetool.AppImage}"
VERSION=$(grep '^version:' pubspec.yaml | sed 's/version:[[:space:]]*//')
SEMVER=${VERSION%%+*}
BUILD=${VERSION##*+}
ARCH=$(uname -m)
APPDIR="build/AppDir"
OUTDIR="dist/${BUILD}/${VERSION}-linux"
OUTFILE="${OUTDIR}/LANexus-${SEMVER}-${ARCH}.AppImage"

flutter build linux --release
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/applications" "$APPDIR/usr/share/icons/hicolor/256x256/apps"
cp -a build/linux/x64/release/bundle/. "$APPDIR/usr/bin/"
cp assets/icons/256x256.png "$APPDIR/usr/share/icons/hicolor/256x256/apps/LANexus.png"
cp assets/icons/256x256.png "$APPDIR/LANexus.png"

cat > "$APPDIR/LANexus.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=LAN Nexus
Comment=Discover and launch LAN games
Exec=LanNexus
Icon=LANexus
Terminal=false
Categories=Game;
StartupWMClass=cloud.lannexus
EOF

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE=$(dirname "$(readlink -f "$0")")
export LD_LIBRARY_PATH="$HERE/usr/bin/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$HERE/usr/bin/LanNexus" "$@"
EOF

ln -s LANexus.desktop "$APPDIR/cloud.lannexus.desktop"
chmod +x "$APPDIR/AppRun" "$APPDIR/usr/bin/LanNexus"
mkdir -p "$OUTDIR"

if [[ -x "$APPIMAGE_TOOL" ]]; then
  "$APPIMAGE_TOOL" "$APPDIR" "$OUTFILE"
else
  echo "AppImage tool not found: $APPIMAGE_TOOL" >&2
  echo "Set APPIMAGE_TOOL to appimagetool or download the official AppImageKit tool." >&2
  exit 1
fi

chmod +x "$OUTFILE"
printf 'Built %s\n' "$OUTFILE"
sha256sum "$OUTFILE"
