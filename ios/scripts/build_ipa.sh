#!/usr/bin/env bash
# Build an unsigned IPA for iPad from the XcodeGen project.
set -euo pipefail
cd "$(dirname "$0")/.."

# ONNX Runtime (static xcframework) for on-device Spleeter vocal separation. Not committed;
# fetched on CI and kept in ios/Vendor.
ORT_VERSION="1.32.0"
ORT_SHA256="2fd99488c8033955795fd5b8785cd7308486fdbff7ec304685e8fe2b83137172"
if [ ! -d Vendor/onnxruntime.xcframework ]; then
  mkdir -p Vendor
  ORT_ZIP="$(mktemp /tmp/onnxruntime-ios.XXXXXX.zip)"
  curl -L --fail --silent --show-error \
    "https://github.com/csukuangfj/onnxruntime-libs/releases/download/v${ORT_VERSION}/onnxruntime-ios-static-xcframework-${ORT_VERSION}.xcframework.zip" \
    -o "$ORT_ZIP"
  echo "${ORT_SHA256}  ${ORT_ZIP}" | shasum -a 256 -c -
  unzip -q -o "$ORT_ZIP" -d Vendor
  rm -f "$ORT_ZIP"
fi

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

WIDGET_PATH="$APP_PATH/PlugIns/PrismWidget.appex"
if [ ! -d "$WIDGET_PATH" ]; then
  echo "missing widget extension $WIDGET_PATH" >&2
  ls -R "$APP_PATH/PlugIns" 2>/dev/null || true
  exit 1
fi

# Embed the App Group capability request as an ad-hoc signature template. AltServer/AltStore
# reads these entitlements to provision the App IDs + shared App Group, then replaces the
# signature with the user's Apple ID.
APP_GROUP="${PRISM_APP_GROUP:-group.com.prism.music.ios}"
ENTITLEMENTS_DIR=$(mktemp -d /tmp/prism-entitlements.XXXXXX)
cleanup() {
  if [ -n "${ENTITLEMENTS_DIR:-}" ] && [ -d "$ENTITLEMENTS_DIR" ]; then
    rm -rf "$ENTITLEMENTS_DIR"
  fi
}
trap cleanup EXIT

APP_ENTITLEMENTS="$ENTITLEMENTS_DIR/app.plist"
WIDGET_ENTITLEMENTS="$ENTITLEMENTS_DIR/widget.plist"

cat > "$APP_ENTITLEMENTS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.application-groups</key>
  <array>
    <string>$APP_GROUP</string>
  </array>
</dict>
</plist>
EOF

cat > "$WIDGET_ENTITLEMENTS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.application-groups</key>
  <array>
    <string>$APP_GROUP</string>
  </array>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_PATH"
codesign --force --sign - --entitlements "$WIDGET_ENTITLEMENTS" "$WIDGET_PATH"
codesign --force --sign - --entitlements "$APP_ENTITLEMENTS" "$APP_PATH"
codesign -d --entitlements :- "$APP_PATH" 2>/dev/null > "$ENTITLEMENTS_DIR/signed-app.plist" || true
codesign -d --entitlements :- "$WIDGET_PATH" 2>/dev/null > "$ENTITLEMENTS_DIR/signed-widget.plist" || true
grep -q "$APP_GROUP" "$ENTITLEMENTS_DIR/signed-app.plist" || { echo "app lost App Group entitlement" >&2; exit 1; }
grep -q "$APP_GROUP" "$ENTITLEMENTS_DIR/signed-widget.plist" || { echo "widget lost App Group entitlement" >&2; exit 1; }
codesign --verify --deep --strict "$APP_PATH"
echo "embedded sideload App Group capability template: $APP_GROUP"

mkdir -p build/Payload
cp -R "$APP_PATH" build/Payload/
(cd build && rm -f Prism.ipa && zip -qry Prism.ipa Payload)
ls -lh build/Prism.ipa
