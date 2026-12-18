#!/usr/bin/env bash
set -euo pipefail

# Builds an Ad-Hoc signed iOS/iPadOS IPA and an OTA install bundle (manifest.plist + index.html)
# ready to host on GitHub Pages (https://<owner>.github.io/<repo>/).
#
# Usage:
#   ./scripts/export_ios_adhoc.sh --team TEAMID --base-url https://yuvichh.github.io/pokitop \
#       [--profile path/to/AdHoc.mobileprovision | --key AuthKey.p8 --key-id ID --issuer UUID]

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TEAM="${DEVELOPMENT_TEAM:-}"
BASE_URL="${OTA_BASE_URL:-https://yuvichh.github.io/pokitop}"
PROFILE=""
ASC_KEY=""
ASC_KEY_ID=""
ASC_ISSUER=""
BUNDLE_ID="com.yuvrajbiswal.pokitop"
CERT_NAME=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --team)      TEAM="$2"; shift 2 ;;
        --base-url)  BASE_URL="${2%/}"; shift 2 ;;
        --profile)   PROFILE="$2"; shift 2 ;;
        --key)       ASC_KEY="$2"; shift 2 ;;
        --key-id)    ASC_KEY_ID="$2"; shift 2 ;;
        --issuer)    ASC_ISSUER="$2"; shift 2 ;;
        --bundle-id) BUNDLE_ID="$2"; shift 2 ;;
        --cert)      CERT_NAME="$2"; shift 2 ;;
        *) echo "Unknown arg: $1" >&2; exit 2 ;;
    esac
done

OUT="$ROOT/build/ota"
rm -rf "$OUT" "$ROOT/build/export"
mkdir -p "$OUT" "$ROOT/build/export"

if [ ! -d "$ROOT/build/engine/PoketopCore.xcframework" ]; then
    "$ROOT/scripts/build_engine.sh"
fi
(cd "$ROOT/ios" && xcodegen generate >/dev/null)

if [ -n "$PROFILE" ]; then
    echo "==> Signing Ad-Hoc IPA manually using profile: $PROFILE"
    PROF_PLIST="$ROOT/build/export/profile.plist"
    security cms -D -i "$PROFILE" > "$PROF_PLIST"
    if [ -z "$TEAM" ]; then
        TEAM="$(plutil -extract TeamIdentifier.0 raw "$PROF_PLIST")"
    fi
    if [ -z "$CERT_NAME" ]; then
        CERT_NAME="$(security find-identity -v -p codesigning | grep -F "Apple Distribution" | grep -F "($TEAM)" | head -n 1 | sed -E 's/.*"([^"]+)".*/\1/')"
    fi
    if [ -z "$CERT_NAME" ]; then
        echo "Error: No 'Apple Distribution' signing identity found for team $TEAM" >&2
        exit 1
    fi
    APP_IDENT="$(plutil -extract Entitlements.application-identifier raw "$PROF_PLIST")"
    echo "    Team=$TEAM  Cert=$CERT_NAME  AppID=$APP_IDENT"

    xcodebuild \
        -project "$ROOT/ios/Poketop.xcodeproj" \
        -scheme Poketop \
        -configuration Release \
        -destination "generic/platform=iOS" \
        -derivedDataPath "$ROOT/build/xcode-derived" \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
        build > "$ROOT/build/export/build.log" 2>&1

    STAGE="$ROOT/build/export/stage"
    mkdir -p "$STAGE/Payload"
    cp -R "$ROOT/build/xcode-derived/Build/Products/Release-iphoneos/Poketop.app" "$STAGE/Payload/"
    cp "$PROFILE" "$STAGE/Payload/Poketop.app/embedded.mobileprovision"

    ENT="$ROOT/build/export/entitlements.plist"
    cat > "$ENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>application-identifier</key>
    <string>${TEAM}.${BUNDLE_ID}</string>
    <key>com.apple.developer.team-identifier</key>
    <string>${TEAM}</string>
    <key>get-task-allow</key>
    <false/>
</dict>
</plist>
EOF
    codesign --force --sign "$CERT_NAME" --entitlements "$ENT" --timestamp=none --generate-entitlement-der "$STAGE/Payload/Poketop.app"
    codesign --verify --deep --strict "$STAGE/Payload/Poketop.app"
    (cd "$STAGE" && zip -q -r "$OUT/Poketop.ipa" Payload)
else
    if [ -z "$TEAM" ]; then
        echo "Error: pass --team TEAMID (or set DEVELOPMENT_TEAM)" >&2
        exit 2
    fi
    AUTH_ARGS=(-allowProvisioningUpdates)
    if [ -n "$ASC_KEY" ]; then
        AUTH_ARGS+=(-authenticationKeyPath "$ASC_KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER")
    fi

    echo "==> Archiving with Xcode automatic signing (team $TEAM)..."
    xcodebuild \
        -project "$ROOT/ios/Poketop.xcodeproj" \
        -scheme Poketop \
        -configuration Release \
        -destination "generic/platform=iOS" \
        -archivePath "$ROOT/build/export/Poketop.xcarchive" \
        DEVELOPMENT_TEAM="$TEAM" \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        CODE_SIGN_STYLE=Automatic \
        "${AUTH_ARGS[@]}" \
        archive > "$ROOT/build/export/archive.log" 2>&1

    cat > "$ROOT/build/export/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>ad-hoc</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>${TEAM}</string>
    <key>stripSwiftSymbols</key><true/>
    <key>compileBitcode</key><false/>
    <key>thinning</key><string>&lt;none&gt;</string>
</dict>
</plist>
EOF
    echo "==> Exporting Ad-Hoc IPA..."
    xcodebuild \
        -exportArchive \
        -archivePath "$ROOT/build/export/Poketop.xcarchive" \
        -exportOptionsPlist "$ROOT/build/export/ExportOptions.plist" \
        -exportPath "$ROOT/build/export/ipa" \
        "${AUTH_ARGS[@]}" > "$ROOT/build/export/export.log" 2>&1
    cp "$ROOT/build/export/ipa/Poketop.ipa" "$OUT/Poketop.ipa"
fi

# Generate OTA manifest icons
ICON_SRC="$ROOT/ios/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
if [ -f "$ICON_SRC" ]; then
    sips -z 57 57 "$ICON_SRC" --out "$OUT/icon-57.png" >/dev/null
    sips -z 512 512 "$ICON_SRC" --out "$OUT/icon-512.png" >/dev/null
fi

cat > "$OUT/manifest.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>items</key>
    <array>
        <dict>
            <key>assets</key>
            <array>
                <dict>
                    <key>kind</key><string>software-package</string>
                    <key>url</key><string>${BASE_URL}/Poketop.ipa</string>
                </dict>
                <dict>
                    <key>kind</key><string>display-image</string>
                    <key>url</key><string>${BASE_URL}/icon-57.png</string>
                </dict>
                <dict>
                    <key>kind</key><string>full-size-image</string>
                    <key>url</key><string>${BASE_URL}/icon-512.png</string>
                </dict>
            </array>
            <key>metadata</key>
            <dict>
                <key>bundle-identifier</key><string>${BUNDLE_ID}</string>
                <key>bundle-version</key><string>1.0.0</string>
                <key>kind</key><string>software</string>
                <key>title</key><string>Poketop</string>
            </dict>
        </dict>
    </array>
</dict>
</plist>
EOF

cat > "$OUT/index.html" <<EOF
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>Poketop — PO-33 K.O! Install</title>
<style>
  body { margin:0; min-height:100vh; display:grid; place-items:center; background:#0b0c0e; color:#f0f0eb; font-family:ui-monospace,SFMono-Regular,Menlo,monospace; padding:24px; }
  .card { max-width:420px; width:100%; background:#16171a; border:1px solid #33363d; border-radius:16px; padding:28px; text-align:center; }
  img { width:96px; height:96px; border-radius:22px; margin-bottom:14px; }
  h1 { margin:0 0 6px; font-size:22px; letter-spacing:1px; }
  h1 span { color:#ff5a1f; }
  p { color:#9ea1a8; font-size:13px; line-height:1.5; margin:0 0 22px; }
  a.btn { display:block; background:#ff5a1f; color:#0b0c0e; text-decoration:none; font-weight:900; padding:15px 20px; border-radius:10px; font-size:14px; letter-spacing:0.6px; }
  a.sec { display:block; margin-top:10px; color:#f0f0eb; background:#25272c; border:1px solid #33363d; text-decoration:none; font-weight:700; padding:12px 16px; border-radius:10px; font-size:12px; }
  .note { margin-top:16px; font-size:11px; color:#6e717a; }
</style>
</head>
<body>
  <div class="card">
    <img src="icon-512.png" alt="Poketop" />
    <h1>PO-33 <span>K.O!</span></h1>
    <p>Poketop micro-sampler emulator for iPad &amp; iPhone (Ad-Hoc signed). Open this page in Safari and tap Install.</p>
    <a class="btn" href="itms-services://?action=download-manifest&url=${BASE_URL}/manifest.plist">INSTALL ON IPAD / IPHONE</a>
    <a class="sec" href="https://github.com/yuvichh/pokitop/releases/latest">DOWNLOAD ANDROID APK</a>
    <div class="note">Registered devices only. If prompted, enable Developer Mode in Settings &rarr; Privacy &amp; Security.</div>
  </div>
</body>
</html>
EOF

echo "==> OTA bundle ready in $OUT ($(ls -lh "$OUT/Poketop.ipa" | awk '{print $5}'))"
