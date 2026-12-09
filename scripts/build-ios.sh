#!/bin/bash
# Builds AloopClaw without an Xcode project.
# Requires an iPhoneOS SDK (and, for the simulator slice, an iPhoneSimulator SDK).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$ROOT/build}"
DEVICE_SDK="${DEVICE_SDK:-$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null || true)}"
SIM_SDK="${SIM_SDK:-$(xcrun --sdk iphonesimulator --show-sdk-path 2>/dev/null || true)}"
TARGET_IOS="${TARGET_IOS:-17.0}"

if [ -z "$DEVICE_SDK" ]; then
  echo "No iPhoneOS SDK found. Set DEVICE_SDK to an iPhoneOS.sdk path." >&2
  exit 1
fi

SOURCES=$(find "$ROOT/Sources" -name '*.swift' | sort)

build_device() {
  echo "==> Device build (iOS $TARGET_IOS) using $DEVICE_SDK"
  mkdir -p "$OUT/device"
  xcrun swiftc -sdk "$DEVICE_SDK" -target "arm64-apple-ios$TARGET_IOS" \
    -O -whole-module-optimization -module-name AloopClaw -parse-as-library \
    $SOURCES -o "$OUT/device/AloopClaw"

  local app="$OUT/device/Payload/AloopClaw.app"
  rm -rf "$OUT/device/Payload"
  mkdir -p "$app"
  cp "$OUT/device/AloopClaw" "$app/AloopClaw"
  cp "$ROOT/Sources/Support/Info.plist" "$app/Info.plist"
  local icons="$ROOT/Sources/Resources/Assets.xcassets/AppIcon.appiconset"
  sips -z 120 120 "$icons/icon-120.png" --out "$app/AppIcon60x60@2x.png" >/dev/null
  sips -z 180 180 "$icons/icon-180.png" --out "$app/AppIcon60x60@3x.png" >/dev/null
  sips -z 152 152 "$icons/icon-152.png" --out "$app/AppIcon76x76@2x.png" >/dev/null
  chmod 755 "$app/AloopClaw"
  (cd "$OUT/device/Payload" && rm -f ../AloopClaw-unsigned.ipa && zip -qry ../AloopClaw-unsigned.ipa AloopClaw.app)
  echo "==> $OUT/device/AloopClaw-unsigned.ipa"
}

build_simulator() {
  if [ -z "$SIM_SDK" ]; then
    echo "==> Simulator SDK not found; skipping simulator build. Set SIM_SDK to an iPhoneSimulator.sdk path." >&2
    return 0
  fi
  echo "==> Simulator build using $SIM_SDK"
  mkdir -p "$OUT/simulator"
  xcrun swiftc -sdk "$SIM_SDK" -target "arm64-apple-ios$TARGET_IOS-simulator" \
    -O -whole-module-optimization -module-name AloopClaw -parse-as-library \
    $SOURCES -o "$OUT/simulator/AloopClaw"

  local app="$OUT/simulator/AloopClaw.app"
  rm -rf "$app"
  mkdir -p "$app"
  cp "$OUT/simulator/AloopClaw" "$app/AloopClaw"
  cp "$ROOT/Sources/Support/Info.plist" "$app/Info.plist"
  local icons="$ROOT/Sources/Resources/Assets.xcassets/AppIcon.appiconset"
  sips -z 120 120 "$icons/icon-120.png" --out "$app/AppIcon60x60@2x.png" >/dev/null
  sips -z 180 180 "$icons/icon-180.png" --out "$app/AppIcon60x60@3x.png" >/dev/null
  chmod 755 "$app/AloopClaw"
  (cd "$OUT/simulator" && rm -f ../AloopClaw-simulator.zip && ditto -c -k --sequesterRsrc --keepParent AloopClaw.app ../AloopClaw-simulator.zip)
  echo "==> $OUT/simulator/AloopClaw-simulator.zip"
}

mkdir -p "$OUT"
build_device
build_simulator
