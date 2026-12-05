#!/usr/bin/env bash
set -euo pipefail

# Build, sign, notarize, and package a universal macOS release tarball for grab-select.
#
# Required environment variables:
#   SIGN_IDENTITY   Developer ID Application signing identity (e.g. "Developer ID Application: Name (TEAMID)")
#   NOTARY_PROFILE  xcrun notarytool keychain profile name (created with `xcrun notarytool store-credentials`)
#
# Optional environment variables:
#   VERSION         Release version (defaults to GrabSelect.version in Sources/GrabSelectCore/GrabSelect.swift)
#   SIGN_IDENTIFIER Code-signing identifier (defaults to "grab-select")
#   SKIP_NOTARIZE   Set to 1 to skip notarization (diagnostic / dry-run only)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

: "${SIGN_IDENTITY:?set SIGN_IDENTITY (e.g. \"Developer ID Application: Your Name (TEAMID)\")}"
SKIP_NOTARIZE="${SKIP_NOTARIZE:-0}"
if [ "$SKIP_NOTARIZE" != "1" ]; then
  : "${NOTARY_PROFILE:?set NOTARY_PROFILE (xcrun notarytool keychain profile)}"
fi

VERSION="${VERSION:-$(sed -n 's/.*public static let version = "\([^"]*\)".*/\1/p' Sources/GrabSelectCore/GrabSelect.swift | head -n 1)}"
if [ -z "$VERSION" ]; then
  echo "error: could not determine version from GrabSelect.swift" >&2
  exit 1
fi

SIGN_IDENTIFIER="${SIGN_IDENTIFIER:-grab-select}"
DIST_DIR="$ROOT/dist"
STAGE_DIR="$DIST_DIR/stage"
TARBALL_NAME="grab-select-${VERSION}-macos-universal.tar.gz"
TARBALL_PATH="$DIST_DIR/$TARBALL_NAME"
SHA_PATH="$TARBALL_PATH.sha256"
NOTARY_ZIP="$DIST_DIR/grab-select-${VERSION}-notary.zip"

rm -rf "$DIST_DIR"
mkdir -p "$STAGE_DIR"

echo "==> Running unit tests"
swift test --disable-sandbox

echo "==> Building universal release binary (arm64 + x86_64)"
swift build -c release --disable-sandbox --arch arm64 --arch x86_64
BIN_PATH="$(swift build -c release --disable-sandbox --arch arm64 --arch x86_64 --show-bin-path)/grab-select"

if [ ! -x "$BIN_PATH" ]; then
  echo "error: built binary not found at $BIN_PATH" >&2
  exit 1
fi

cp "$BIN_PATH" "$STAGE_DIR/grab-select"
chmod 755 "$STAGE_DIR/grab-select"

echo "==> Verifying universal slices"
LIPO_INFO="$(lipo -info "$STAGE_DIR/grab-select")"
echo "    $LIPO_INFO"
if [[ "$LIPO_INFO" != *"arm64"* || "$LIPO_INFO" != *"x86_64"* ]]; then
  echo "error: expected universal arm64 + x86_64 binary" >&2
  exit 1
fi

echo "==> Code-signing with hardened runtime + secure timestamp"
codesign --force --options runtime --timestamp \
  --identifier "$SIGN_IDENTIFIER" \
  --sign "$SIGN_IDENTITY" \
  "$STAGE_DIR/grab-select"

codesign --verify --strict --verbose=2 "$STAGE_DIR/grab-select"
codesign -dvvv "$STAGE_DIR/grab-select" 2>&1 | grep -E '^(Identifier|Format|Authority|TeamIdentifier|Timestamp|CodeDirectory)'

ACTUAL_VERSION="$("$STAGE_DIR/grab-select" --version)"
if [ "$ACTUAL_VERSION" != "grab-select $VERSION" ]; then
  echo "error: binary reported '$ACTUAL_VERSION', expected 'grab-select $VERSION'" >&2
  exit 1
fi

if [ "$SKIP_NOTARIZE" != "1" ]; then
  echo "==> Submitting to Apple notary service (profile: $NOTARY_PROFILE)"
  ditto -c -k --keepParent "$STAGE_DIR/grab-select" "$NOTARY_ZIP"
  xcrun notarytool submit "$NOTARY_ZIP" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait
  rm -f "$NOTARY_ZIP"
  echo "    Notarization accepted (note: bare Mach-O binaries use Apple's cloud ticket; stapler is not applicable)."
else
  echo "==> SKIP_NOTARIZE=1 set; skipping notarization"
fi

echo "==> Packaging release tarball"
cp "$ROOT/LICENSE" "$ROOT/README.md" "$STAGE_DIR/"
tar -czf "$TARBALL_PATH" -C "$STAGE_DIR" grab-select LICENSE README.md
(cd "$DIST_DIR" && shasum -a 256 "$TARBALL_NAME" > "$(basename "$SHA_PATH")")
rm -rf "$STAGE_DIR"

echo ""
echo "Release artifact ready:"
echo "  Tarball: $TARBALL_PATH"
echo "  SHA256:  $(cat "$SHA_PATH")"
