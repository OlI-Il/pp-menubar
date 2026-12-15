#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="PuppyMenuBar"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
MODULE_CACHE="$BUILD_DIR/ModuleCache"

SWIFTC="/Library/Developer/CommandLineTools/usr/bin/swiftc"
SDK="${SDK:-$(xcrun --show-sdk-path 2>/dev/null || echo "/Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk")}"
ARCH="${ARCH:-$(uname -m)}"

if [ ! -x "$SWIFTC" ]; then
    SWIFTC="$(command -v swiftc)"
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR/Sprites" "$MODULE_CACHE"

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"
find "$ROOT_DIR/Resources/Sprites" -type f -name "*.png" -exec cp {} "$RES_DIR/Sprites/" \;

CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" "$SWIFTC" \
    -sdk "$SDK" \
    -target "${ARCH}-apple-macosx14.0" \
    -module-cache-path "$MODULE_CACHE" \
    -O \
    -framework AppKit \
    -framework ServiceManagement \
    "$ROOT_DIR/Sources/"*.swift \
    -o "$MACOS_DIR/$APP_NAME"

codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
