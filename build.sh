#!/bin/sh
# Builds build/DiskTree.app
set -eu
cd "$(dirname "$0")"
app=build/DiskTree.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Icon/AppIcon.icns "$app/Contents/Resources/"
# Calls the compiler directly, so the Command Line Tools are enough (no Xcode needed).
# MacOSX.sdk is the SDK that shipped with the compiler; the default pick may be newer.
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
[ -d "$sdk" ] || sdk=$(xcrun --show-sdk-path)
swiftc -sdk "$sdk" -O -whole-module-optimization -swift-version 6 -parse-as-library \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/DiskTree/*.swift -o "$app/Contents/MacOS/DiskTree"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>DiskTree</string>
<key>CFBundleExecutable</key><string>DiskTree</string>
<key>CFBundleIdentifier</key><string>local.disktree</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $app"
