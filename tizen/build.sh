#!/bin/bash
# Packages RaM tv for Samsung TV (Tizen).
#   bash tizen/build.sh                 -> dist/RaM-tv-Tizen-unsigned.wgt (needs signing before install)
#   TIZEN_PROFILE=myprofile bash tizen/build.sh
#                                       -> dist/RaM-tv.wgt signed with your Samsung certificate profile
#                                          (Tizen Studio CLI "tizen" must be on PATH)
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../dist
FILES="config.xml index.html icon.png css js"

if [ -n "${TIZEN_PROFILE:-}" ] && command -v tizen >/dev/null 2>&1; then
  rm -rf .build && mkdir .build && cp -R $FILES .build/
  tizen package -t wgt -s "$TIZEN_PROFILE" -- .build
  mv .build/*.wgt ../dist/RaM-tv.wgt
  rm -rf .build
  echo "Signed: dist/RaM-tv.wgt"
else
  rm -f ../dist/RaM-tv-Tizen-unsigned.wgt
  zip -qr ../dist/RaM-tv-Tizen-unsigned.wgt $FILES
  echo "Unsigned: dist/RaM-tv-Tizen-unsigned.wgt (sign it with Tizen Studio before installing)"
fi
ls -la ../dist
