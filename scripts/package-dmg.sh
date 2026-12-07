#!/bin/bash
# Build → sign → DMG → notarize → staple.
# Prereqs (one-time):
#   brew install xcodegen create-dmg
#   # Developer ID Application cert imported into login keychain
#   xcrun notarytool store-credentials "Parleur-Notary" \
#       --apple-id <your@email> --team-id <TEAM_ID> --password <app-spec-pw>
#
# 必填環境變數：
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   TEAM_ID="TEAMID"
# 選填：NOTARY_PROFILE（預設 Parleur-Notary）
#
# Outputs: dist/Parleur-<version>.dmg (signed + notarized + stapled)

set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p build
# 發佈用 build 絕對不能帶 dev key。
unset PARLEUR_BUNDLE_DEV_KEYS

SIGN_IDENTITY="${SIGN_IDENTITY:?請設定 SIGN_IDENTITY（Developer ID Application 憑證名稱）}"
TEAM_ID="${TEAM_ID:?請設定 TEAM_ID}"
NOTARY_PROFILE="${NOTARY_PROFILE:-Parleur-Notary}"
APP_NAME="Parleur"
# WHY: mirror MARKETING_VERSION from project.yml. Bump in both places on release.
VERSION="0.1.0"

DMG_STAGING=$(mktemp -d)
trap "rm -rf '$DMG_STAGING'" EXIT

DIST_DIR="dist"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"

mkdir -p "$DIST_DIR"

echo "▶︎ Regenerating Xcode project…"
xcodegen generate

echo "▶︎ Cleaning previous Release build…"
rm -rf build/Build/Products/Release

echo "▶︎ Building Release (Developer ID signed, hardened runtime)…"
# WHY: CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO prevents Xcode from auto-adding
# `com.apple.security.get-task-allow` (a debugger-attach entitlement) which
# Apple's notary service rejects with "critical validation errors".
xcodebuild \
    -project Parleur.xcodeproj \
    -scheme "$APP_NAME" \
    -configuration Release \
    -derivedDataPath build \
    CODE_SIGN_IDENTITY="$SIGN_IDENTITY" \
    CODE_SIGN_STYLE=Manual \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
    OTHER_CODE_SIGN_FLAGS="--timestamp" \
    build \
    > build/xcodebuild-release.log 2>&1
echo "  ✓ Build succeeded"

APP_PATH="build/Build/Products/Release/${APP_NAME}.app"
if [ -e "$APP_PATH/Contents/Resources/LLMKeys.plist" ]; then
    echo "✗ App bundle 內有 LLMKeys.plist（明文 API key），中止發佈。" >&2
    exit 1
fi

echo "▶︎ Verifying app signature…"
codesign --verify --deep --strict --verbose=2 "$APP_PATH" 2>&1 | tail -3
echo ""
codesign -dv "$APP_PATH" 2>&1 | grep -E "(Authority|TeamIdentifier)" | head -3

echo "▶︎ Staging app for DMG…"
cp -R "$APP_PATH" "$DMG_STAGING/"

echo "▶︎ Creating DMG…"
rm -f "$DMG_PATH"
create-dmg \
    --volname "$APP_NAME" \
    --window-pos 200 120 \
    --window-size 600 380 \
    --icon-size 100 \
    --icon "${APP_NAME}.app" 170 170 \
    --hide-extension "${APP_NAME}.app" \
    --app-drop-link 430 170 \
    "$DMG_PATH" \
    "$DMG_STAGING" \
    > build/create-dmg.log 2>&1 || {
        echo "create-dmg failed; last 20 lines of log:"
        tail -20 build/create-dmg.log
        exit 1
    }
echo "  ✓ $DMG_PATH"

echo "▶︎ Signing DMG…"
codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"

echo "▶︎ Submitting to Apple notary (this usually takes 1-5 minutes)…"
xcrun notarytool submit "$DMG_PATH" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait

echo "▶︎ Stapling notarization ticket…"
xcrun stapler staple "$DMG_PATH"

echo "▶︎ Validating stapled DMG…"
xcrun stapler validate "$DMG_PATH"
spctl -a -t open --context context:primary-signature -vv "$DMG_PATH" 2>&1 | head -3

echo ""
echo "✓ Done: $(pwd)/$DMG_PATH"
echo "  Size: $(du -h "$DMG_PATH" | cut -f1)"
