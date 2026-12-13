#!/bin/bash
# Builds RaM tv for Linux (x86_64) and packages it as a .deb.
# Build it on the oldest system it must run on: CI builds inside Debian 11 and Debian 12.
# Needs: clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev dpkg-dev
set -euo pipefail
cd "$(dirname "$0")/.."
bash ci/prepare.sh linux

set +e
flutter build linux --release --dart-define=TMDB_KEY="${TMDB_KEY:-}" 2>&1 | tee build.log
st=${PIPESTATUS[0]}
set -e
if [ "$st" -ne 0 ]; then bash ci/report_errors.sh build.log; exit "$st"; fi

VERSION=$(grep -E '^version:' pubspec.yaml | sed -E 's/version: *([0-9.]+).*/\1/')
BUNDLE=build/linux/x64/release/bundle
PKG=build/deb/ramtv
rm -rf build/deb
mkdir -p "$PKG/DEBIAN" "$PKG/opt/ramtv" "$PKG/usr/bin" "$PKG/usr/share/applications" \
         "$PKG/usr/share/icons/hicolor/256x256/apps" "$PKG/usr/share/icons/hicolor/512x512/apps"
cp -R "$BUNDLE"/. "$PKG/opt/ramtv/"
ln -s /opt/ramtv/ramtv "$PKG/usr/bin/ramtv"
python3 - "$PKG" <<'PY'
import sys
from PIL import Image
pkg = sys.argv[1]
im = Image.open("assets/icon.png").convert("RGBA")
for s in (256, 512):
    im.resize((s, s), Image.LANCZOS).save(f"{pkg}/usr/share/icons/hicolor/{s}x{s}/apps/ramtv.png")
PY
cat > "$PKG/usr/share/applications/com.ramzi.ramtv.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=RaM tv
Name[ar]=RaM tv
Comment=IPTV player for your own sources
Comment[ar]=مشغّل IPTV لمصادرك الخاصة
Exec=/opt/ramtv/ramtv
Icon=ramtv
Terminal=false
Categories=AudioVideo;Video;Player;TV;
StartupWMClass=com.ramzi.ramtv
EOF
SIZE=$(du -sk "$PKG/opt" | cut -f1)
# Depend on the libmpv this build was linked against (Debian 11: libmpv1, Debian 12: libmpv2).
MPV_SO=$(ldd "$BUNDLE"/lib/*.so "$BUNDLE"/ramtv 2>/dev/null | grep -o 'libmpv\.so\.[0-9]*' | head -1)
case "$MPV_SO" in
  libmpv.so.1) MPV_PKG=libmpv1 ;;
  *) MPV_PKG=libmpv2 ;;
esac
DIST=$(. /etc/os-release; echo "${ID}${VERSION_ID}")
cat > "$PKG/DEBIAN/control" <<EOF
Package: ramtv
Version: ${VERSION}
Section: video
Priority: optional
Architecture: amd64
Installed-Size: ${SIZE}
Depends: libgtk-3-0, ${MPV_PKG}
Maintainer: Random Selection <noreply@ramtv.local>
Description: RaM tv - IPTV player
 Plays your own M3U playlists and Xtream servers: live TV, movies and series,
 favourites, search, Arabic and English, day and night themes.
 RaM tv is a player only and includes no channels or content.
EOF
mkdir -p ../dist
dpkg-deb --root-owner-group --build "$PKG" "../dist/RaM-tv-${VERSION}-${DIST}-amd64.deb"
(cd build/linux/x64/release && tar czf "../../../../../dist/RaM-tv-${VERSION}-${DIST}-x64.tar.gz" bundle)
ls -la ../dist
