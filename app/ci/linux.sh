#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Generate the same Linux runner as the locally tested edition.
test ! -e linux
flutter create --no-pub --platforms=linux --org com.ramzi --project-name ramtv _linux_scaffold
mv _linux_scaffold/linux linux
rm -rf _linux_scaffold

python3 - <<'PY'
from pathlib import Path
from PIL import Image, ImageDraw, ImageOps, ImageChops
p = Path("linux/runner/my_application.cc")
s = p.read_text()
marker = 'project = fl_dart_project_new();'
assert marker in s
s = s.replace(marker, marker + '\n  fl_dart_project_set_enable_impeller(project, FALSE);', 1)
p.write_text(s)

# Keep the original artwork and full-size blue rounded tile, without white border.
n = 1024
img = ImageOps.fit(Image.open("assets/icon.png").convert("RGBA"), (n,n),
                   method=Image.Resampling.LANCZOS)
mask = Image.new("L", (n,n), 0)
ImageDraw.Draw(mask).rounded_rectangle((0,0,n-1,n-1), radius=225, fill=255)
img.putalpha(ImageChops.multiply(img.getchannel("A"), mask))
Path("linux/icons").mkdir(exist_ok=True)
for size in (48, 64, 128, 256, 512):
    img.resize((size,size), Image.Resampling.LANCZOS).save(f"linux/icons/ramtv-{size}.png")
PY

flutter pub get
flutter build linux --release --build-name=1.0.2
bundle=build/linux/x64/release/bundle
test -x "$bundle/ramtv"
pkg=$(mktemp -d)
trap 'rm -rf "$pkg"' EXIT
mkdir -p "$pkg/DEBIAN" "$pkg/opt/ramtv" "$pkg/usr/share/applications" ../dist
cp -a "$bundle/." "$pkg/opt/ramtv/"
cat > "$pkg/DEBIAN/control" <<'EOF'
Package: ramtv
Version: 1.0.2
Architecture: amd64
Maintainer: iRaMzi <dev@abu00salman.com>
Section: video
Priority: optional
Depends: libc6 (>= 2.41), libgtk-3-0t64, libglib2.0-0t64, libstdc++6, libegl1, libgl1, libmpv2
Description: RaM tv - IPTV player for Linux
 Developed by Random Selection. Created by iRaMzi.
 Debian 13 amd64 edition.
EOF
for size in 48 64 128 256 512; do
  install -D -m 644 "linux/icons/ramtv-$size.png" "$pkg/usr/share/icons/hicolor/"$size"x"$size"/apps/com.ramzi.ramtv.png"
done
cat > "$pkg/usr/share/applications/com.ramzi.ramtv.desktop" <<'EOF'
[Desktop Entry]
Name=RaM tv
Comment=IPTV Player
Exec=/opt/ramtv/ramtv
Icon=com.ramzi.ramtv
Type=Application
Terminal=false
Categories=AudioVideo;Video;Player;
StartupWMClass=com.ramzi.ramtv
StartupNotify=true
EOF
# Check that the packaged ELF and bundled libraries can find their dependencies.
export LD_LIBRARY_PATH="$pkg/opt/ramtv/lib"
ldd "$pkg/opt/ramtv/ramtv" | tee /tmp/ramtv-ldd.txt
if grep -q 'not found' /tmp/ramtv-ldd.txt; then exit 1; fi
out=../dist/RaM-tv-1.0.2-Linux-amd64.deb
dpkg-deb --root-owner-group --build "$pkg" "$out"
dpkg-deb --info "$out"
sha256sum "$out"
