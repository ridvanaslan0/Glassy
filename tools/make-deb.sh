#!/usr/bin/env bash
# Build the Linux .deb package: dist/Glassy-<version>-linux-x64.deb
# Needs a built build/glassy (run ./build-linux.sh first) and dpkg-deb.
# Usage: tools/make-deb.sh [version]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-2.2.0}"
VERSION="${VERSION#v}"
# optional file name tag, e.g. "v2.2.0" -> dist/Glassy-v2.2.0-linux-x64.deb (Debian Version must stay 2.2.0)
FILETAG="${2:-$VERSION}"
ROOT="build/deb/glassy_${VERSION}_amd64"

[ -x build/glassy ] || { echo "build/glassy not found, run ./build-linux.sh first" >&2; exit 1; }

rm -rf build/deb
mkdir -p "$ROOT/DEBIAN" \
         "$ROOT/usr/bin" \
         "$ROOT/usr/share/applications" \
         "$ROOT/usr/share/icons/hicolor/256x256/apps" \
         "$ROOT/usr/share/doc/glassy" \
         dist

install -m 0755 build/glassy "$ROOT/usr/bin/glassy"
install -m 0644 resources/glassy.desktop "$ROOT/usr/share/applications/glassy.desktop"
install -m 0644 resources/glassy-256.png "$ROOT/usr/share/icons/hicolor/256x256/apps/glassy.png"
install -m 0644 LICENSE "$ROOT/usr/share/doc/glassy/copyright"
install -m 0644 README.md "$ROOT/usr/share/doc/glassy/README.md"

SIZE_KB="$(du -sk "$ROOT" | cut -f1)"
cat > "$ROOT/DEBIAN/control" <<EOF
Package: glassy
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: amd64
Installed-Size: ${SIZE_KB}
Depends: libc6, libx11-6, libxext6, libxi6
Maintainer: Ridvan Aslan <ridvanaslan0@users.noreply.github.com>
Homepage: https://github.com/ridvanaslan0/Glassy
Description: A round liquid glass screen magnifier
 A tiny screen magnifier with a liquid glass edge that follows the cursor.
 Press Ctrl+Alt+Z to toggle the lens, use the mouse wheel to zoom and
 Shift+wheel to resize. Settings live in ~/.config/glassy/settings.conf.
EOF

dpkg-deb --build --root-owner-group "$ROOT" "dist/Glassy-${FILETAG}-linux-x64.deb"
echo "Built dist/Glassy-${FILETAG}-linux-x64.deb"
