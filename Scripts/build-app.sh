#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
config="${1:-release}"
[[ "$config" == release || "$config" == debug ]] || exit 2
plist="$root/Resources/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw -o - "$plist")"
build="$(plutil -extract CFBundleVersion raw -o - "$plist")"
export MACOSX_DEPLOYMENT_TARGET=15.0
sdk="$(xcrun --sdk macosx --show-sdk-version)"
args=(-c "$config" --arch arm64 -Xswiftc -warnings-as-errors
      -Xlinker -platform_version -Xlinker macos -Xlinker "$MACOSX_DEPLOYMENT_TARGET" -Xlinker "$sdk")
swift build "${args[@]}"
bin="$(swift build "${args[@]}" --show-bin-path)/StudioPair"
app="$root/dist/StudioPair.app"
resources="$app/Contents/Resources"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$resources/Drivers"
xcrun lipo -verify_arch arm64 "$bin"
cp "$bin" "$app/Contents/MacOS/StudioPair"
cp "$plist" "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"
cp THIRD_PARTY_NOTICES.md LICENSE "$resources/"
cp Scripts/manage-router-driver.sh "$resources/Drivers/"

swiftc -swift-version 6 -warnings-as-errors -parse-as-library Scripts/generate-icon.swift -o .build/generate-icon
iconset="$root/.build/AppIcon.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
.build/generate-icon "$iconset"
iconutil -c icns "$iconset" -o "$resources/AppIcon.icns"
rm -rf "$iconset"

driver="$(STUDIOPAIR_ICON="$resources/AppIcon.icns" Scripts/build-router-driver.sh)"
embedded="$resources/Drivers/StudioPairAudioDevice.driver"
ditto "$driver" "$embedded"
codesign --verify --strict "$embedded"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$embedded"
codesign --verify --deep --strict --verbose=2 "$app"
echo "Built StudioPair v$version (build $build) at $app"
