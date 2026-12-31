#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
vendor="$root/Vendor/app-router-audio-device"
src="$vendor/proxyAudioDevice"
out="${STUDIOPAIR_DRIVER_BUILD_DIR:-$root/.build/studiopair-driver}"
driver="$out/StudioPairAudioDevice.driver"
resources="$driver/Contents/Resources"
diagnostics=0
case "${1:-}" in
  --diagnostics) diagnostics=1 ;;
  "") ;;
  *) echo "Usage: $0 [--diagnostics]" >&2; exit 2 ;;
esac

export MACOSX_DEPLOYMENT_TARGET=15.0
mkdir -p "$out"
rm -rf "$driver"
mkdir -p "$driver/Contents/MacOS" "$resources/English.lproj"
cp "$src/Info.plist" "$driver/Contents/"
cp "$src/English.lproj/Localizable.strings" "$resources/English.lproj/"
cp "$root/THIRD_PARTY_NOTICES.md" "$resources/"
plutil -lint "$driver/Contents/Info.plist" "$resources/English.lproj/Localizable.strings" >&2

# Use the approved icon for both the HAL device and the menu bar app.
if [[ -n "${STUDIOPAIR_ICON:-}" ]]; then
  cp "$STUDIOPAIR_ICON" "$resources/DeviceIcon.icns"
else
  swiftc -swift-version 6 -warnings-as-errors -parse-as-library "$root/Scripts/generate-icon.swift" -o "$out/generate-icon"
  mkdir -p "$out/DeviceIcon.iconset"
  "$out/generate-icon" "$out/DeviceIcon.iconset"
  iconutil -c icns "$out/DeviceIcon.iconset" -o "$resources/DeviceIcon.icns"
fi

xcrun --sdk macosx clang++ -arch arm64 -mmacosx-version-min=15.0 -std=gnu++17 -fblocks -O2 \
  -Werror -Wno-deprecated-declarations -DSTUDIOPAIR_DRIVER_DIAGNOSTICS="$diagnostics" \
  -I "$vendor/shared" -I "$src" "$src/ProxyAudioDevice.cpp" "$vendor/shared/AudioDevice.cpp" \
  -framework CoreAudio -framework CoreFoundation -framework CoreServices -framework IOKit -framework Security \
  -bundle -o "$driver/Contents/MacOS/StudioPairAudioDevice"
codesign --force --sign - --timestamp=none "$driver"
codesign --verify --strict --verbose=2 "$driver"
xcrun --sdk macosx clang++ -std=gnu++17 -arch arm64 -Werror -Wno-deprecated-declarations \
  "$root/Tests/DriverTests/BundleDiscovery.cpp" -framework CoreAudio -framework CoreFoundation -o "$out/check-factory"
"$out/check-factory" "$driver"
echo "$driver"
