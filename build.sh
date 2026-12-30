#!/bin/sh
# Builds Cadenza.app. Needs only Apple's command line tools (xcode-select --install).
#   ./build.sh            build into ./build
#   ./build.sh install    build, then copy to /Applications and open it
#   ./build.sh universal  build for Apple silicon and Intel
set -eu
cd "$(dirname "$0")"
app=build/Cadenza.app
rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

if [ "${1:-}" = universal ]; then
  for arch in arm64 x86_64; do swift build -c release --triple "$arch-apple-macosx13.0"; done
  lipo -create -output "$app/Contents/MacOS/Cadenza" \
    .build/arm64-apple-macosx/release/Cadenza .build/x86_64-apple-macosx/release/Cadenza
else
  swift build -c release
  cp "$(swift build -c release --show-bin-path)/Cadenza" "$app/Contents/MacOS/Cadenza"
fi

cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/"
cp Resources/index.html "$app/Contents/Resources/"
cp -R Resources/Fonts "$app/Contents/Resources/"
mkdir -p build/Cadenza.iconset
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/icon.png --out build/Cadenza.iconset/icon_${size}x$size.png >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/icon.png --out "build/Cadenza.iconset/icon_${size}x$size@2x.png" >/dev/null
done
iconutil -c icns -o "$app/Contents/Resources/Cadenza.icns" build/Cadenza.iconset
codesign --force --options runtime --sign - "$app"
echo "Built $app"

if [ "${1:-}" = install ]; then
  osascript -e 'quit app id "io.github.5i1vi3.cadenza"' 2>/dev/null || true
  # A rebuilt app has a new signature, so macOS needs to be asked again.
  tccutil reset ListenEvent io.github.5i1vi3.cadenza >/dev/null 2>&1 || true
  rm -rf /Applications/Cadenza.app
  cp -R "$app" /Applications/
  open /Applications/Cadenza.app
fi
