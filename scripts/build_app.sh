#!/bin/bash
# Builds AccessMac.app (universal if both toolchains available; native arch otherwise).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${1:-release}
swift build -c "$CONFIG" --product AccessMac
BIN=$(swift build -c "$CONFIG" --show-bin-path)/AccessMac
APP=build/AccessMac.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AccessMac"
if [ -f tools/AccessBridge.jar ]; then mkdir -p "$APP/Contents/Resources/accessbridge/lib"; cp tools/AccessBridge.jar "$APP/Contents/Resources/accessbridge/"; cp tools/lib/*.jar "$APP/Contents/Resources/accessbridge/lib/"; fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
 <key>CFBundleName</key><string>Access Alternative</string>
 <key>CFBundleDisplayName</key><string>Access Alternative</string>
 <key>CFBundleIdentifier</key><string>com.example.accessmac</string>
 <key>CFBundleExecutable</key><string>AccessMac</string>
 <key>CFBundlePackageType</key><string>APPL</string>
 <key>CFBundleShortVersionString</key><string>1.0.0</string>
 <key>CFBundleVersion</key><string>100</string>
 <key>LSMinimumSystemVersion</key><string>13.0</string>
 <key>NSHighResolutionCapable</key><true/>
 <key>NSPrincipalClass</key><string>NSApplication</string>
 <key>CFBundleDocumentTypes</key><array><dict>
   <key>CFBundleTypeName</key><string>Microsoft Access Database</string>
   <key>CFBundleTypeRole</key><string>Editor</string>
   <key>LSHandlerRank</key><string>Alternate</string>
   <key>CFBundleTypeExtensions</key><array><string>accdb</string><string>mdb</string></array>
 </dict></array>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
