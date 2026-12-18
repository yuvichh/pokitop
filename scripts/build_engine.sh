#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/engine"
rm -rf "$OUT/macos" "$OUT/ios" "$OUT/ios-sim"
mkdir -p "$OUT"

echo "==> Running Odin engine unit tests..."
(cd "$ROOT" && odin test engine)

echo "==> Building libpoketop_core.a (macOS arm64 + x86_64)..."
mkdir -p "$OUT/macos"
odin build "$ROOT/engine" -build-mode:lib -no-entry-point -o:speed \
    -target:darwin_arm64 -minimum-os-version:14.0.0 \
    -out:"$OUT/macos/libpoketop_core_arm64.a"
odin build "$ROOT/engine" -build-mode:obj -use-single-module -no-entry-point -o:speed \
    -target:darwin_amd64 -minimum-os-version:14.0.0 \
    -out:"$OUT/macos/core_x86_64"
ar rcs "$OUT/macos/libpoketop_core_x86_64.a" "$OUT/macos/core_x86_64.obj"
lipo -create "$OUT/macos/libpoketop_core_arm64.a" "$OUT/macos/libpoketop_core_x86_64.a" \
    -output "$OUT/macos/libpoketop_core.a"
rm -f "$OUT/macos/core_x86_64.obj" "$OUT/macos/libpoketop_core_arm64.a" "$OUT/macos/libpoketop_core_x86_64.a"

echo "==> Building libpoketop_core.a (iOS device arm64)..."
mkdir -p "$OUT/ios"
odin build "$ROOT/engine" -build-mode:lib -no-entry-point -o:speed \
    -target:darwin_arm64 -subtarget:iphone -minimum-os-version:17.0.0 \
    -out:"$OUT/ios/libpoketop_core.a"

echo "==> Building libpoketop_core.a (iOS Simulator arm64)..."
mkdir -p "$OUT/ios-sim"
odin build "$ROOT/engine" -build-mode:lib -no-entry-point -o:speed \
    -target:darwin_arm64 -subtarget:iphonesimulator -minimum-os-version:17.0.0 \
    -out:"$OUT/ios-sim/libpoketop_core.a"

echo "==> Building libpoketop_core.a (iOS Simulator x86_64)..."
odin build "$ROOT/engine" -build-mode:obj -use-single-module -no-entry-point -o:speed \
    -target:darwin_amd64 -subtarget:iphonesimulator -minimum-os-version:17.0.0 \
    -out:"$OUT/ios-sim/core_x86_64"
ar rcs "$OUT/ios-sim/libpoketop_core_x86_64.a" "$OUT/ios-sim/core_x86_64.obj"
rm -f "$OUT/ios-sim/core_x86_64.obj"
mv "$OUT/ios-sim/libpoketop_core.a" "$OUT/ios-sim/libpoketop_core_arm64.a"
lipo -create "$OUT/ios-sim/libpoketop_core_arm64.a" "$OUT/ios-sim/libpoketop_core_x86_64.a" \
    -output "$OUT/ios-sim/libpoketop_core.a"
rm -f "$OUT/ios-sim/libpoketop_core_arm64.a" "$OUT/ios-sim/libpoketop_core_x86_64.a"

echo "==> Creating PoketopCore.xcframework..."
rm -rf "$OUT/PoketopCore.xcframework"
xcodebuild -create-xcframework \
    -library "$OUT/ios/libpoketop_core.a" -headers "$ROOT/engine/include" \
    -library "$OUT/ios-sim/libpoketop_core.a" -headers "$ROOT/engine/include" \
    -library "$OUT/macos/libpoketop_core.a" -headers "$ROOT/engine/include" \
    -output "$OUT/PoketopCore.xcframework"

# Also drop a module.modulemap inside each XCFramework Headers dir? Not needed since we use a bridging header,
# and XcodeGen links PoketopCore.xcframework cleanly for iphoneos, iphonesimulator, and macosx!
echo "==> Done: $OUT/PoketopCore.xcframework"
