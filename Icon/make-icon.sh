#!/bin/sh
# Redraws Icon/AppIcon.icns; only needed after editing make-icon.swift.
set -eu
cd "$(dirname "$0")"
sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
[ -d "$sdk" ] || sdk=$(xcrun --show-sdk-path)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -sdk "$sdk" make-icon.swift -o "$work/make-icon"
"$work/make-icon" "$work/icon.png"
mkdir "$work/AppIcon.iconset"
for size in 16 32 128 256 512; do
  double=$((size * 2))
  sips -z $size $size "$work/icon.png" --out "$work/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $double $double "$work/icon.png" --out "$work/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o AppIcon.icns
