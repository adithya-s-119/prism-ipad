#!/usr/bin/env bash
# Build an unsigned IPA for iPad from the XcodeGen project.
set -euo pipefail
cd "$(dirname "$0")/.."

xcodegen generate

rm -rf build
xcodebuild \
  -project PrismIpad.xcodeproj \
  -scheme PrismIpad \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -archivePath build/PrismIpad.xcarchive \
  archive \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_ENTITLEMENTS=""

APP_PATH="build/PrismIpad.xcarchive/Products/Applications/Prism.app"
if [ ! -d "$APP_PATH" ]; then
  echo "missing $APP_PATH" >&2
  ls -R build/PrismIpad.xcarchive/Products 2>/dev/null || true
  exit 1
fi

mkdir -p build/Payload
cp -R "$APP_PATH" build/Payload/
(cd build && rm -f Prism.ipa && zip -qry Prism.ipa Payload)
ls -lh build/Prism.ipa
