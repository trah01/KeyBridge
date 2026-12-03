#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
APP_NAME="KeyBridge"
BUNDLE_ID="cn.trah.KeyBridge"
ARCH="${TARGET_ARCH:-$(uname -m)}"
APP_VERSION="${APP_VERSION:-}"
DIST_DIR="$ROOT/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
ZIP_ARCHIVE="$DIST_DIR/$APP_NAME-macos-$ARCH.zip"
BUILD_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
BUILDER="${BUILDER:-local}"

cd "$ROOT"
echo "Building $APP_NAME ($ARCH, release)..."
swift build -c release --arch "$ARCH" --disable-sandbox
BIN_DIR="$(swift build -c release --arch "$ARCH" --disable-sandbox --show-bin-path)"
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

if [[ -n "$APP_VERSION" ]]; then
  plutil -replace CFBundleShortVersionString -string "$APP_VERSION" "$APP_BUNDLE/Contents/Info.plist"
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
ACTUAL_ARCHS="$(lipo -archs "$APP_BUNDLE/Contents/MacOS/$APP_NAME")"
if [[ "$ACTUAL_ARCHS" != *"$ARCH"* ]]; then
  echo "Error: expected architecture $ARCH in $ACTUAL_ARCHS" >&2
  exit 1
fi
ACTUAL_BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Contents/Info.plist")"
if [[ "$ACTUAL_BUNDLE_ID" != "$BUNDLE_ID" ]]; then
  echo "Error: unexpected CFBundleIdentifier $ACTUAL_BUNDLE_ID" >&2
  exit 1
fi

/usr/bin/ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_ARCHIVE"
echo "Built and signed: $APP_BUNDLE"
echo "Release archive:  $ZIP_ARCHIVE (arch=$ARCH, version=${APP_VERSION:-plist}, build=$BUILD_NUMBER, timestamp=$BUILD_TIMESTAMP)"
