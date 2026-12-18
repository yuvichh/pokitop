#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
NDK="${ANDROID_NDK_HOME:-$(ls -d "$SDK/ndk/"* | sort -V | tail -n 1)}"
BUILD_TOOLS="$(ls -d "$SDK/build-tools/"* | sort -V | tail -n 1)"
PLATFORM_JAR="$SDK/platforms/android-35/android.jar"
if [ ! -f "$PLATFORM_JAR" ]; then
    PLATFORM_JAR="$(ls -d "$SDK/platforms/android-"*/android.jar | sort -V | tail -n 1)"
fi

HOST_TAG="darwin-x86_64"
[ -d "$NDK/toolchains/llvm/prebuilt/darwin-arm64" ] && HOST_TAG="darwin-arm64"
[ -d "$NDK/toolchains/llvm/prebuilt/linux-x86_64" ] && HOST_TAG="linux-x86_64"
CC_BIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin"
GLUE_DIR="$NDK/sources/android/native_app_glue"

API=28
OUT="$ROOT/build/android"
rm -rf "$OUT"
mkdir -p "$OUT"/{obj,classes,dex,res_compiled,apk_stage/lib/arm64-v8a,apk_stage/lib/x86_64}

echo "==> Using SDK=$SDK"
echo "==> Using NDK=$NDK"
echo "==> Using BUILD_TOOLS=$BUILD_TOOLS"

build_abi() {
    local ABI="$1"
    local ODIN_TARGET="$2"
    local CLANG_PREFIX="$3"

    echo "==> Compiling raw Odin ($ABI -> $ODIN_TARGET)..."
    ODIN_ANDROID_NDK="$NDK" odin build "$ROOT/android/src" \
        -collection:pk="$ROOT" \
        -build-mode:obj \
        -use-single-module \
        -no-entry-point \
        -reloc-mode:pic \
        -o:speed \
        -target:"$ODIN_TARGET" \
        -subtarget:android \
        -minimum-os-version:"$API" \
        -out:"$OUT/obj/poketop_${ABI}"

    local ODIN_OBJ="$OUT/obj/poketop_${ABI}.obj"
    [ -f "$OUT/obj/poketop_${ABI}.o" ] && ODIN_OBJ="$OUT/obj/poketop_${ABI}.o"

    echo "==> Compiling thin C native_app_glue bridge ($ABI)..."
    "$CC_BIN/${CLANG_PREFIX}${API}-clang" -O2 -fPIC -c \
        -I"$GLUE_DIR" \
        "$GLUE_DIR/android_native_app_glue.c" \
        -o "$OUT/obj/glue_${ABI}.o"

    "$CC_BIN/${CLANG_PREFIX}${API}-clang" -O2 -fPIC -c \
        -I"$GLUE_DIR" \
        "$ROOT/android/jni/android_bridge.c" \
        -o "$OUT/obj/bridge_${ABI}.o"

    echo "==> Linking libpoketop.so ($ABI, 16KB page aligned)..."
    "$CC_BIN/${CLANG_PREFIX}${API}-clang" -shared -O2 \
        -Wl,-z,max-page-size=16384 \
        -Wl,-u,ANativeActivity_onCreate \
        "$ODIN_OBJ" "$OUT/obj/glue_${ABI}.o" "$OUT/obj/bridge_${ABI}.o" \
        -o "$OUT/apk_stage/lib/${ABI}/libpoketop.so" \
        -landroid -llog -lEGL -lGLESv3 -laaudio -lm
}

build_abi "arm64-v8a" "linux_arm64" "aarch64-linux-android"
build_abi "x86_64"    "linux_amd64" "x86_64-linux-android"

echo "==> Compiling Android resources with aapt2..."
"$BUILD_TOOLS/aapt2" compile --dir "$ROOT/android/res" -o "$OUT/res_compiled/res.zip"
"$BUILD_TOOLS/aapt2" link \
    -o "$OUT/unaligned.apk" \
    -I "$PLATFORM_JAR" \
    --manifest "$ROOT/android/AndroidManifest.xml" \
    --min-sdk-version "$API" \
    --target-sdk-version 35 \
    --version-code 1 \
    --version-name "1.0.0" \
    --auto-add-overlay \
    "$OUT/res_compiled/res.zip"

echo "==> Compiling minimal PoketopActivity.java -> classes.dex..."
javac --release 11 \
    -classpath "$PLATFORM_JAR" \
    -d "$OUT/classes" \
    "$ROOT/android/java/com/poketop/ko/PoketopActivity.java"

"$BUILD_TOOLS/d8" \
    --min-api "$API" \
    --lib "$PLATFORM_JAR" \
    --output "$OUT/dex" \
    "$OUT"/classes/com/poketop/ko/*.class

echo "==> Packaging APK..."
cp "$OUT/dex/classes.dex" "$OUT/apk_stage/classes.dex"
cp "$OUT/unaligned.apk" "$OUT/packaged.apk"
(cd "$OUT/apk_stage" && zip -q -r -u "$OUT/packaged.apk" classes.dex && zip -q -0 -r -u "$OUT/packaged.apk" lib)

echo "==> Aligning APK..."
"$BUILD_TOOLS/zipalign" -f -P 16 4 "$OUT/packaged.apk" "$OUT/aligned.apk"

KEYSTORE="$ROOT/build/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
    echo "==> Generating debug keystore..."
    keytool -genkeypair -v -keystore "$KEYSTORE" -storepass android \
        -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 \
        -validity 10000 -dname "CN=Poketop Debug,O=Poketop,C=US" >/dev/null 2>&1
fi

FINAL_APK="$ROOT/build/poketop-android-debug.apk"
echo "==> Signing APK..."
"$BUILD_TOOLS/apksigner" sign \
    --ks "$KEYSTORE" \
    --ks-key-alias androiddebugkey \
    --ks-pass pass:android \
    --key-pass pass:android \
    --out "$FINAL_APK" \
    "$OUT/aligned.apk"

"$BUILD_TOOLS/apksigner" verify --print-certs "$FINAL_APK" >/dev/null
echo "==> Android APK ready: $FINAL_APK ($(du -h "$FINAL_APK" | cut -f1))"
