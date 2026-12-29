#!/bin/zsh
# Compile build/TXT-INJECT.app
set -e
cd "${0:A:h}/.."
# destination facultative : ne pas remplacer une app ouverte
A="${1:-build}/TXT-INJECT.app"; rm -rf "$A"; mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources" build/icone.iconset
App/natif/compiler.sh "$A.natif"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14 -o "$A/Contents/MacOS/TXTInject" \
  -import-objc-header App/natif/Pont.h Sources/{Codage,Pages,Emetteur,Signal}.swift App/*.swift "$A".natif/*.o -lc++
rm -rf "$A.natif"
cp App/bedstead.otf exemples/demo.tti "$A/Contents/Resources/"
if [ ! -f build/AppIcon.icns ]; then
  cp App/icone.swift.txt build/icone.swift; swiftc -o build/mkicone build/icone.swift; build/mkicone build/icone.png
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icone.png --out build/icone.iconset/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) build/icone.png --out build/icone.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build/icone.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$A/Contents/Resources/"
cat > "$A/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>TXT-INJECT</string><key>CFBundleIdentifier</key><string>fr.valentin.txt-inject</string>
<key>CFBundleExecutable</key><string>TXTInject</string><key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.1</string><key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>NSHighResolutionCapable</key><true/><key>CFBundleDevelopmentRegion</key><string>fr</string>
<key>NSLocalNetworkUsageDescription</key><string>TXT-INJECT reçoit les sources NDI et envoie le télétexte au Raspberry Pi par le réseau local.</string>
<key>NSBonjourServices</key><array><string>_ndi._tcp</string></array>
<key>CFBundleLocalizations</key><array><string>fr</string><string>en</string><string>pt</string><string>es</string><string>de</string><string>it</string></array>
</dict></plist>
P
codesign --force --sign - "$A"
echo "✓ $A"
