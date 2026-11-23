#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT_DIR/GeminiTTS.xcodeproj"
SCHEME="GeminiTTS"
BUILD_DIR="$ROOT_DIR/build/iphoneos"
DIST_DIR="$ROOT_DIR/dist"
IPA_PATH="$DIST_DIR/GeminiTTS-unsigned.ipa"

rm -rf "$BUILD_DIR" "$DIST_DIR/Payload" "$IPA_PATH"
mkdir -p "$BUILD_DIR" "$DIST_DIR"

echo "==> Building Release arm64 unsigned .app for iphoneos..."
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath "$BUILD_DIR" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  AD_HOC_CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$BUILD_DIR/Build/Products/Release-iphoneos/GeminiTTS.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: Built app not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Packaging unsigned IPA..."
mkdir -p "$DIST_DIR/Payload"
cp -R "$APP_PATH" "$DIST_DIR/Payload/GeminiTTS.app"
# Ensure no stray code signature artifacts remain
rm -rf "$DIST_DIR/Payload/GeminiTTS.app/_CodeSignature"

(
  cd "$DIST_DIR"
  zip -r -y -q "$IPA_PATH" Payload
)
rm -rf "$DIST_DIR/Payload"

echo "==> Done: $IPA_PATH"
ls -lh "$IPA_PATH"
