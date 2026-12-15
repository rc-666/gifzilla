#!/bin/bash
# Builds "build/Gifzilla.app".
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product GifGenerator
app="build/Gifzilla.app"
rm -rf build && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/AppIcon.iconset
cp .build/release/GifGenerator "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
swift make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
rm -r build/AppIcon.iconset
# A real identity keeps the screen recording permission between builds. "-" is the fallback.
identity=$(security find-identity -v -p codesigning | awk '/[0-9]+\) /{print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
