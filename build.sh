#!/bin/bash
# Builds build/Fanline.app (with embedded FanlineHelper) from source.
set -euo pipefail

APP_NAME="Fanline"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"
LAUNCH_SERVICES_DIR="$APP_DIR/Contents/Library/LaunchServices"
LAUNCH_DAEMONS_DIR="$APP_DIR/Contents/Library/LaunchDaemons"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PROJECT_DIR/Info.plist")"
HELPER_ID="io.github.tikacrazy.fanline.helper"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Info.plist")"
ARCHS="${ARCHS:-arm64 x86_64}"

echo "==> Building $APP_NAME $VERSION ($ARCHS)"
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$LAUNCH_SERVICES_DIR" "$LAUNCH_DAEMONS_DIR"

ARCH_FLAGS=()
for a in $ARCHS; do ARCH_FLAGS+=(-arch "$a"); done

echo "==> [1/4] Compiling $APP_NAME"
clang -fobjc-arc -O2 -Wall \
    "${ARCH_FLAGS[@]}" \
    -mmacosx-version-min=14.0 \
    -framework Cocoa \
    -framework IOKit \
    -framework ServiceManagement \
    -framework CoreGraphics \
    -I"$PROJECT_DIR/src" \
    "$PROJECT_DIR"/src/*.m \
    -o "$MACOS_DIR/$APP_NAME"

echo "==> [2/4] Compiling $HELPER_ID"
clang -fobjc-arc -O2 -Wall -DFANLINE_ENABLE_SMC_WRITE=1 \
    "${ARCH_FLAGS[@]}" \
    -mmacosx-version-min=14.0 \
    -framework Foundation \
    -framework IOKit \
    -I"$PROJECT_DIR/src" \
    -I"$PROJECT_DIR/helper" \
    "$PROJECT_DIR/helper/main.m" \
    "$PROJECT_DIR/helper/HelperService.m" \
    "$PROJECT_DIR/src/SMC.m" \
    "$PROJECT_DIR/src/FanSafety.m" \
    -o "$LAUNCH_SERVICES_DIR/$HELPER_ID"

if ! nm "$LAUNCH_SERVICES_DIR/$HELPER_ID" | grep -q "writeDouble:forKey:"; then
    echo "❌ Error: $HELPER_ID is missing SMC write symbols (FANLINE_ENABLE_SMC_WRITE not enabled)." >&2
    exit 1
fi

cat > "$LAUNCH_DAEMONS_DIR/$HELPER_ID.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$HELPER_ID</string>
	<key>MachServices</key>
	<dict>
		<key>$HELPER_ID</key>
		<true/>
	</dict>
	<key>BundleProgram</key>
	<string>Contents/Library/LaunchServices/$HELPER_ID</string>
	<key>RunAtLoad</key>
	<true/>
</dict>
</plist>
EOF

echo "==> [3/4] Copying Info.plist and resources"
cp "$PROJECT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp -R "$PROJECT_DIR"/Resources/*.lproj "$RESOURCES_DIR/"

echo "==> [4/4] Ad-hoc signing with a stable designated requirement"
codesign --force --sign - -r="designated => identifier \"$HELPER_ID\"" "$LAUNCH_SERVICES_DIR/$HELPER_ID"
codesign --force --deep --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP_DIR"

echo "✅ Built $APP_DIR"
