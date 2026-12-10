#!/bin/bash
# Builds Limits.app from the Swift package and signs it.
#
#   cd helper && ./scripts/build-app.sh
#   codesign --verify --deep --strict build/Limits.app
#
# Steps: `swift build -c release` for LimitsApp and limits-statusline; a fresh
# build/Limits.app with Contents/MacOS/LimitsApp, Contents/Helpers/
# limits-statusline and Contents/Info.plist (from Resources/Info.plist, with
# the bundle ID and version filled in); then codesign with the hardened
# runtime and Resources/Limits.entitlements, the helper first and the app
# last.
#
# Environment:
#   LIMITS_SIGN_IDENTITY  codesign identity. Default "-" (ad hoc). A
#                         "Developer ID Application: ..." identity also adds a
#                         secure timestamp; see scripts/RELEASE-SIGNING.md.
#   LIMITS_BUNDLE_ID      CFBundleIdentifier. Default com.limits.Limits.
#   LIMITS_VERSION        CFBundleShortVersionString. Default: LimitsInfo.version
#                         from Sources/LimitsCore/LimitsInfo.swift, without any
#                         "-suffix" (0.1.0-dev becomes 0.1.0).
#   LIMITS_BUILD_NUMBER   CFBundleVersion. Default: the git commit count, or 1.
#   LIMITS_BUILD_DIR      Output folder. Default build/ in the package.
set -euo pipefail

PACKAGE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PACKAGE_DIR"

IDENTITY="${LIMITS_SIGN_IDENTITY:--}"
BUNDLE_ID="${LIMITS_BUNDLE_ID:-com.limits.Limits}"
BUILD_DIR="${LIMITS_BUILD_DIR:-$PACKAGE_DIR/build}"
INFO_TEMPLATE="$PACKAGE_DIR/Resources/Info.plist"
ENTITLEMENTS="$PACKAGE_DIR/Resources/Limits.entitlements"

fail() {
    echo "build-app: $*" >&2
    exit 1
}

if [[ -n "${LIMITS_VERSION:-}" ]]; then
    VERSION="$LIMITS_VERSION"
else
    VERSION="$(sed -n -E 's/.*static let version = "([^"]+)".*/\1/p' \
        Sources/LimitsCore/LimitsInfo.swift | head -n 1)"
    VERSION="${VERSION%%-*}"
fi
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] \
    || fail "version '$VERSION' is not of the form 1, 1.2 or 1.2.3"

BUILD_NUMBER="${LIMITS_BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
[[ "$BUILD_NUMBER" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] \
    || fail "build number '$BUILD_NUMBER' is not numeric"

echo "build-app: swift build -c release"
swift build -c release --product LimitsApp
swift build -c release --product limits-statusline
BIN_DIR="$(swift build -c release --show-bin-path)"
[[ -x "$BIN_DIR/LimitsApp" ]] || fail "missing $BIN_DIR/LimitsApp"
[[ -x "$BIN_DIR/limits-statusline" ]] || fail "missing $BIN_DIR/limits-statusline"

APP="$BUILD_DIR/Limits.app"
echo "build-app: assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"

cp "$BIN_DIR/LimitsApp" "$APP/Contents/MacOS/LimitsApp"
cp "$BIN_DIR/limits-statusline" "$APP/Contents/Helpers/limits-statusline"
chmod 755 "$APP/Contents/MacOS/LimitsApp" "$APP/Contents/Helpers/limits-statusline"

PLIST="$APP/Contents/Info.plist"
cp "$INFO_TEMPLATE" "$PLIST"
plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$PLIST"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$PLIST"
plutil -convert xml1 "$PLIST"
plutil -lint "$PLIST" >/dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"

SIGN_ARGS=(--force --sign "$IDENTITY" --options runtime --entitlements "$ENTITLEMENTS")
if [[ "$IDENTITY" != "-" ]]; then
    # Notarization requires a secure timestamp; ad hoc signatures cannot have one.
    SIGN_ARGS+=(--timestamp)
fi

echo "build-app: signing with identity '$IDENTITY'"
# Inside out: the nested helper first, then the bundle, which seals it.
codesign "${SIGN_ARGS[@]}" --identifier "$BUNDLE_ID.statusline" \
    "$APP/Contents/Helpers/limits-statusline"
codesign "${SIGN_ARGS[@]}" "$APP"

codesign --verify --deep --strict "$APP"
echo "build-app: built $APP ($BUNDLE_ID $VERSION build $BUILD_NUMBER)"
