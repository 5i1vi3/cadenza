set -x
cd lab; sw_vers
make(){ d=out/$1.app/Contents; mkdir -p $d/Resources $d/MacOS; printf '#!/bin/sh\n' > $d/MacOS/x; chmod +x $d/MacOS/x
cat > $d/Info.plist <<P
<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>lab.$1</string><key>CFBundleExecutable</key><string>x</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleIconFile</key><string>I</string>$2</dict></plist>
P
}
for v in r185 r205 r225 r240 full; do make $v; rm -rf t.iconset; mkdir t.iconset; for s in 16 32 128 256 512; do sips -z $s $s $v.png --out t.iconset/icon_${s}x$s.png >/dev/null; sips -z $((s*2)) $((s*2)) $v.png --out t.iconset/icon_${s}x$s@2x.png >/dev/null; done; iconutil -c icns -o out/$v.app/Contents/Resources/I.icns t.iconset; done
mkdir -p Cadenza.icon/Assets; cp full.png Cadenza.icon/Assets/rest.png
echo '{"fill":{"solid":"srgb:0.027,0.027,0.145,1"},"groups":[{"layers":[{"image-name":"rest.png","name":"rest","glass":false}],"shadow":{"kind":"none","opacity":0.5},"translucency":{"enabled":false,"value":0.5}}],"supported-platforms":{"squares":["macOS"]}}' > Cadenza.icon/icon.json
make car '<key>CFBundleIconName</key><string>Cadenza</string>'
mkdir -p car; xcrun actool Cadenza.icon --compile car --platform macosx --minimum-deployment-target 13.0 --app-icon Cadenza --output-partial-info-plist car/p.plist --output-format human-readable-text; ls -l car; cp car/Assets.car car/Cadenza.icns out/car.app/Contents/Resources/; cp car/Cadenza.icns out/car.app/Contents/Resources/I.icns
cat > r.js <<'J'
ObjC.import("AppKit");for(const n of ["r185","r205","r225","r240","full","car"]){const i=$.NSWorkspace.sharedWorkspace.iconForFile($.NSFileManager.defaultManager.currentDirectoryPath.js+"/out/"+n+".app");const b=$.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(null,1024,1024,8,4,true,false,$.NSDeviceRGBColorSpace,0,0);$.NSGraphicsContext.setCurrentContext($.NSGraphicsContext.graphicsContextWithBitmapImageRep(b));i.drawInRect($.NSMakeRect(0,0,1024,1024));b.representationUsingTypeProperties(4,$()).writeToFileAtomically("shot-"+n+".png",true)}
J
osascript -l JavaScript r.js
set +x
for n in r185 r205 r225 r240 full car; do sips -Z 512 shot-$n.png --out s-$n.png >/dev/null; echo "@@s-$n.png"; base64 -b 900 -i s-$n.png | sed 's/^/@=/'; done
for f in Assets.car Cadenza.icns; do echo "@@$f"; base64 -b 900 -i car/$f | sed 's/^/@=/'; done
