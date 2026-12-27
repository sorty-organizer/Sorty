#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(uname -s) != Darwin ]]; then
    echo 'Build this bundle on macOS with Blood 0.0.24 and Xcode installed.' >&2
    exit 1
fi
mkdir -p build
stage=$(mktemp -d "$PWD/build/stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Sorty Blood.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
blood pkg fetch
blood build --frozen -o "$app/Contents/MacOS/SortyBlood"
cp ../Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto "$app" "build/Sorty Blood.app"
echo "Built $PWD/build/Sorty Blood.app"
