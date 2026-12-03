#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
APP_NAME="KeyBridge"
BUNDLE_ID="cn.trah.KeyBridge"
ARCH="$(uname -m)"
DIST_DIR="$ROOT/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
ZIP_ARCHIVE="$DIST_DIR/$APP_NAME-macos-$ARCH.zip"
BUILD_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
BUILD_NUMBER="$(date -u +%Y%m%d%H%M)"
BUILDER="local"

cd "$ROOT"
echo "Building $APP_NAME (release)..."
swift build -c release --disable-sandbox
BIN_DIR="$(swift build -c release --disable-sandbox --show-bin-path)"
EXECUTABLE="$BIN_DIR/$APP_NAME"

if [[ ! -x "$EXECUTABLE" ]]; then
  echo "Error: executable not found at $EXECUTABLE" >&2
  exit 1
fi

echo "Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE" "$ZIP_ARCHIVE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$EXECUTABLE" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod 0755 "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT/Packaging/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [[ -f "$ROOT/Packaging/AppIcon.icns" ]]; then
  cp "$ROOT/Packaging/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist"
plutil -insert KeyBridgeBuildTimestamp -string "$BUILD_TIMESTAMP" "$APP_BUNDLE/Contents/Info.plist"
plutil -insert KeyBridgeBuilder -string "$BUILDER" "$APP_BUNDLE/Contents/Info.plist"

echo "Signing with fixed designated requirement for stable TCC permissions..."
codesign --force --timestamp=none --sign - \
  --requirements "=designated => identifier \"$BUNDLE_ID\"" \
  --entitlements "$ROOT/Packaging/KeyBridge.entitlements" \
  "$APP_BUNDLE"

codesign --verify --deep --strict "$APP_BUNDLE"
/usr/bin/ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_ARCHIVE"
echo "Built and signed: $APP_BUNDLE"
echo "Release archive:  $ZIP_ARCHIVE (build=$BUILD_NUMBER, timestamp=$BUILD_TIMESTAMP)"
