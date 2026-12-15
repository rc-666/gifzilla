#!/bin/bash
# Builds "build/Gifzilla.dmg" for sharing, for Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
app="build/Gifzilla.app"
for arch in arm64 x86_64; do
  swift build -c release --product GifGenerator --triple "$arch-apple-macosx15.0" --scratch-path ".build/share-$arch"
  cp "$(swift build -c release --triple "$arch-apple-macosx15.0" --scratch-path ".build/share-$arch" --show-bin-path)/GifGenerator" "build/$arch"
done
stage=$(mktemp -d)
trap 'rm -rf "$stage" build/arm64 build/x86_64' EXIT
cp -R "$app" "$stage/"
shared="$stage/Gifzilla.app"
lipo -create build/arm64 build/x86_64 -output "$shared/Contents/MacOS/GifGenerator"
strip -S -x "$shared/Contents/MacOS/GifGenerator"
# A development certificate carries its owner's name, so the shared copy is signed without one.
codesign --force --sign - "$shared"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Gifzilla" -srcfolder "$stage" -format UDZO -ov "build/Gifzilla.dmg"
