#!/bin/bash
# Builds InnerPlayer and packages it as build/InnerPlayer.app
#
#   ./build.sh                 native architecture, ad-hoc signed (for development)
#   ./build.sh --universal     Apple Silicon + Intel
#
# Environment:
#   SIGN_IDENTITY   codesigning identity, e.g. "Developer ID Application: Name (TEAMID)".
#                   Default "-" (ad-hoc). A real identity also enables the hardened runtime,
#                   which notarization requires (see .github/workflows/release.yml).
#   VERSION         version string; default: latest git tag without the "v" (0.0.0 if none).
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID="io.github.ktwist.innerplayer"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.0.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

ARCH_FLAGS=()
if [[ "${1:-}" == "--universal" ]]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/InnerPlayer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/InnerPlayer" "$APP/Contents/MacOS/InnerPlayer"
[[ -d Sources/InnerPlayer/Private/scripts ]] && cp Sources/InnerPlayer/Private/scripts/*.py "$APP/Contents/Resources/"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"

# SQLCipher is a dynamic framework: ship it inside the app.
FRAMEWORK="$(find .build/artifacts -path '*macos-arm64_x86_64*' -name SQLCipher.framework -maxdepth 6 | head -1)"
cp -R "$FRAMEWORK" "$APP/Contents/Frameworks/"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/InnerPlayer" 2>/dev/null || true

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>InnerPlayer</string>
    <key>CFBundleDisplayName</key><string>InnerPlayer</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>InnerPlayer</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
    <key>NSHumanReadableCopyright</key><string>MIT License</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP" >/dev/null
else
    codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP/Contents/Frameworks/SQLCipher.framework"
    codesign --force --timestamp --options runtime --entitlements InnerPlayer.entitlements \
        --sign "$SIGN_IDENTITY" "$APP"
fi
echo "Built $APP ($VERSION, build $BUILD_NUMBER)"
