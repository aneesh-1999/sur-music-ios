#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="${1:-/tmp/SurMusicRelease}"
DERIVED_DIR="/tmp/SurMusicIOS-ReleaseIPA"
STAGE_DIR="/tmp/SurMusicIPAStage"

cd "$ROOT_DIR"

VERSION="$(grep -E 'MARKETING_VERSION:' project.yml | head -n 1 | sed -E 's/.*"([^"]+)".*/\1/')"
IPA_NAME="SurMusic-v${VERSION}-iOS-unsigned.ipa"
IPA_PATH="${OUT_DIR}/${IPA_NAME}"

mkdir -p "$OUT_DIR"

# Quit Xcode GUI if running so it cannot hold a file-coordination lock on SurMusicIOS.xcodeproj
osascript -e 'tell application "Xcode" to quit' 2>/dev/null || true
sleep 1

echo "Generating Xcode project for Sur Music iOS v${VERSION}..."
xcodegen generate

echo "Building unsigned Release arm64 iOS app..."
rm -rf "$DERIVED_DIR"
xcodebuild build \
  -project SurMusicIOS.xcodeproj \
  -scheme SurMusicIOS \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$DERIVED_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  COMPILER_INDEX_STORE_ENABLE=NO

APP_SRC="$DERIVED_DIR/Build/Products/Release-iphoneos/SurMusicIOS.app"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/Payload"
ditto "$APP_SRC" "$STAGE_DIR/Payload/SurMusicIOS.app"

APP="$STAGE_DIR/Payload/SurMusicIOS.app"
rm -f "$APP/embedded.mobileprovision" "$APP/PlugIns/SurMusicWidget.appex/embedded.mobileprovision"

# Ad-hoc sign with clean App Group entitlements (no personal team ID, valid _CodeSignature for SideStore / AltStore)
codesign --force --sign - --entitlements "$SCRIPT_DIR/sideload.entitlements" "$APP/PlugIns/SurMusicWidget.appex"
codesign --force --sign - --entitlements "$SCRIPT_DIR/sideload.entitlements" "$APP"

rm -f "$IPA_PATH"
(cd "$STAGE_DIR" && zip -9 -qry "$IPA_PATH" Payload)
rm -rf "$STAGE_DIR"

echo "Validating $IPA_PATH..."
python3 "$SCRIPT_DIR/check_ipa.py" "$IPA_PATH"
ls -lh "$IPA_PATH"
