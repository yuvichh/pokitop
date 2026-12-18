#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ ! -d "$ROOT/build/engine/PoketopCore.xcframework" ]; then
    "$ROOT/scripts/build_engine.sh"
fi

echo "==> Generating Poketop.xcodeproj with XcodeGen..."
(cd "$ROOT/ios" && xcodegen generate)

DD="$ROOT/build/xcode-derived"

run_xc() {
    local log="$1"; shift
    if ! "$@" > "$log" 2>&1; then
        grep -E 'error:|BUILD FAILED' "$log" | head -n 40
        exit 1
    fi
    tail -n 3 "$log"
}

echo "==> Building iOS / iPadOS (generic/platform=iOS, unsigned check)..."
run_xc "$DD/ios.log" xcodebuild \
    -project "$ROOT/ios/Poketop.xcodeproj" \
    -scheme Poketop \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -derivedDataPath "$DD" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    build

echo "==> Building iOS / iPadOS Simulator (generic/platform=iOS Simulator)..."
run_xc "$DD/iossim.log" xcodebuild \
    -project "$ROOT/ios/Poketop.xcodeproj" \
    -scheme Poketop \
    -configuration Debug \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$DD" \
    CODE_SIGNING_ALLOWED=NO \
    build

echo "==> Building macOS companion preview (PoketopMac)..."
run_xc "$DD/macos.log" xcodebuild \
    -project "$ROOT/ios/Poketop.xcodeproj" \
    -scheme PoketopMac \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath "$DD" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGN_IDENTITY="" \
    build

echo "==> Apple builds complete!"
echo "    iOS/iPadOS device app: $DD/Build/Products/Release-iphoneos/Poketop.app"
echo "    iOS/iPadOS sim app:    $DD/Build/Products/Debug-iphonesimulator/Poketop.app"
echo "    macOS app:             $DD/Build/Products/Release/Poketop.app"
