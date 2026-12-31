#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="PuppyMenuBar"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
MODULE_CACHE="$BUILD_DIR/ModuleCache"

SWIFTC="$(xcrun --find swiftc)"
SDK="${SDK:-$(xcrun --show-sdk-path 2>/dev/null || echo "/Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk")}"
ARCH="${ARCH:-$(uname -m)}"

mkdir -p "$MODULE_CACHE"
STAGING_DIR="$(mktemp -d "$BUILD_DIR/.stage.XXXXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT
STAGED_BUNDLE="$STAGING_DIR/$APP_NAME.app"
CONTENTS="$STAGED_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
mkdir -p "$MACOS_DIR" "$RES_DIR/Sprites"

cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"
"$SWIFTC" -sdk "$SDK" -module-cache-path "$MODULE_CACHE" \
    "$ROOT_DIR/Sources/SpriteAssets.swift" "$ROOT_DIR/Tools/StageSprites.swift" -o "$STAGING_DIR/stage-sprites"
"$STAGING_DIR/stage-sprites" "$ROOT_DIR/Resources/Sprites" "$RES_DIR/Sprites"

CLANG_MODULE_CACHE_PATH="$MODULE_CACHE" "$SWIFTC" \
    -sdk "$SDK" \
    -target "${ARCH}-apple-macosx14.0" \
    -module-cache-path "$MODULE_CACHE" \
    -O \
    -framework AppKit \
    -framework ServiceManagement \
    "$ROOT_DIR/Sources/"*.swift \
    -o "$MACOS_DIR/$APP_NAME"

codesign --force --deep --sign - "$STAGED_BUNDLE"
"$STAGING_DIR/stage-sprites" --publish "$STAGED_BUNDLE" "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
