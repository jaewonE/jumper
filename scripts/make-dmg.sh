#!/bin/bash
# Builds a universal Release Jumper.app, signed ad-hoc, and packs it into
# dist/Jumper-<version>.dmg. Needs only Xcode.
#
#   scripts/make-dmg.sh               build, check, pack
#   scripts/make-dmg.sh --check PATH  only run the privacy check on PATH
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"

# Fails if any byte of any file under $1 holds a home-folder path or an
# email address. Debug symbols, for one, carry the build machine's paths.
check_private() {
    local target="$1" found=0 pattern
    local email='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
    for pattern in "/Users/" "$HOME"; do
        if grep -a -r -F -l -- "$pattern" "$target" >/dev/null 2>&1; then
            echo "error: '$pattern' found in:" >&2
            grep -a -r -F -c -- "$pattern" "$target" 2>/dev/null | grep -v ':0$' | sed 's/^/  /' >&2
            found=1
        fi
    done
    if grep -a -r -E -l -- "$email" "$target" >/dev/null 2>&1; then
        echo "error: an email address found in:" >&2
        grep -a -r -E -c -- "$email" "$target" 2>/dev/null | grep -v ':0$' | sed 's/^/  /' >&2
        found=1
    fi
    if [ "$found" -ne 0 ]; then
        echo "error: personal information in $target; not packing" >&2
        return 1
    fi
    echo "privacy check passed: $target"
}

if [ "${1:-}" = "--check" ]; then
    check_private "${2:?usage: $0 --check PATH}"
    exit
fi

echo "==> Building Release (arm64 + x86_64)"
xcodebuild -project Jumper.xcodeproj -scheme Jumper -configuration Release \
    -derivedDataPath "$BUILD" -destination "generic/platform=macOS" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" \
    clean build -quiet

APP="$BUILD/Build/Products/Release/Jumper.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$DIST/Jumper-$VERSION.dmg"

echo "==> Checking the app"
lipo -archs "$APP/Contents/MacOS/Jumper"
codesign --verify --deep --strict "$APP"
codesign -dv "$APP" 2>&1 | grep -E '^(Identifier|Signature|TeamIdentifier)='

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Jumper.app"
check_private "$STAGE/Jumper.app"
ln -s /Applications "$STAGE/Applications"

echo "==> Packing $DMG"
mkdir -p "$DIST"
rm -f "$DMG"
hdiutil create -volname "Jumper $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" -quiet
shasum -a 256 "$DMG"
echo "==> Done: $DMG"
