#!/bin/bash
# Builds RaM tv (the same Flutter app as Android TV) for Samsung TVs as a .tpk.
# Needs: Tizen SDK CLI with IOT-Headed-6.5 packages, a certificate profile, flutter-tizen on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter-tizen --version
rm -rf tizen
flutter-tizen create --platforms tizen --org com.ramzi --project-name ramtv .
cp ci/tizen/tizen-manifest.xml tizen/tizen-manifest.xml
mkdir -p tizen/shared/res
cp assets/icon.png tizen/shared/res/ic_launcher.png

flutter-tizen pub get
flutter-tizen build tpk --device-profile tv --release --dart-define=TMDB_KEY="${TMDB_KEY:-}"

mkdir -p ../dist
TPK=$(find build/tizen -name "*.tpk" | head -1)
test -n "$TPK" || { echo "::error::No .tpk produced"; find build -maxdepth 4 | head -50; exit 1; }
cp "$TPK" ../dist/RaM-tv-Samsung-Tizen6.5.tpk
ls -la ../dist
