#!/usr/bin/env bash
set -euo pipefail

# Builds Krouton.app for one CPU architecture and zips it for a release.
#
#   ./Scripts/bundle-app.sh                    # this Mac's architecture, version 1.0.0
#   ARCH=x86_64 VERSION=1.1.0 ./Scripts/bundle-app.sh
#   BUILD_SYSTEM=native ./Scripts/bundle-app.sh   # SwiftPM's own build system instead of the default
#
# Output: dist/macos-<arch>/Krouton.app and dist/Krouton-<version>-macOS-<arch>.zip, the file
# the Homebrew cask in Packaging/Homebrew/Casks downloads. Signs with a "Developer ID
# Application" certificate for team D3BJL3F92P when the keychain has one, otherwise ad hoc
# (fine for your own Mac, not for distribution). Notarize the zip separately with notarytool.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCH="${ARCH:-$(uname -m)}"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 1)}"
TEAM_ID="D3BJL3F92P"

case "$ARCH" in
  arm64|aarch64) SWIFT_ARCH="arm64" ;;
  x86_64)        SWIFT_ARCH="x86_64" ;;
  *) echo "Unsupported architecture: $ARCH (expected arm64 or x86_64)" >&2; exit 1 ;;
esac

APP_DIR="$ROOT_DIR/dist/macos-$SWIFT_ARCH/Krouton.app"
CONTENTS_DIR="$APP_DIR/Contents"
ZIP_PATH="$ROOT_DIR/dist/Krouton-$VERSION-macOS-$SWIFT_ARCH.zip"

echo "=== 1. Building Krouton for $SWIFT_ARCH ==="
cd "$ROOT_DIR"
# The toolchain's default build system (Swift Build with Xcode 27). CI's bundle-app job builds
# with it on every push (dev-notes/open-questions.md #12). BUILD_SYSTEM=native picks SwiftPM's
# own build system instead, if the default one ever can't build the package.
BUILD_FLAGS=()
if [ -n "${BUILD_SYSTEM:-}" ]; then
  BUILD_FLAGS=(--build-system "$BUILD_SYSTEM")
fi
if ! swift build ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"} -c release --arch "$SWIFT_ARCH" --product Krouton; then
  echo "error: swift build failed with the ${BUILD_SYSTEM:-default} build system (the errors are above)." >&2
  if [ -z "${BUILD_SYSTEM:-}" ]; then
    echo "If the build system itself is at fault, try BUILD_SYSTEM=native ./Scripts/bundle-app.sh" >&2
    echo "and record the error in dev-notes/open-questions.md #12." >&2
  fi
  exit 1
fi
BIN_DIR="$(swift build ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"} -c release --arch "$SWIFT_ARCH" --show-bin-path)"

echo "=== 2. Assembling Krouton.app ==="
rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources"
cp "$BIN_DIR/Krouton" "$CONTENTS_DIR/MacOS/Krouton"
cp "XcodeHost/Info.plist" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS_DIR/Info.plist"
cp "Resources/PrivacyInfo.xcprivacy" "$CONTENTS_DIR/Resources/"
for icns in AppIcon AppIcon-Dark AppIcon-Light AppIcon-Clear AppIcon-Tinted; do
  if [ -f "Resources/$icns.icns" ]; then cp "Resources/$icns.icns" "$CONTENTS_DIR/Resources/"; fi
done
# SwiftPM's resource bundle: the manual, localization catalog and asset catalog. Without it the
# app only finds its resources on the machine that built it.
# SwiftPM's native build names it krouton_KroutonApp.bundle; look for either spelling.
RESOURCE_BUNDLE="$(find "$BIN_DIR" -maxdepth 1 -type d -iname 'krouton_KroutonApp.bundle' | head -n 1)"
if [ -z "$RESOURCE_BUNDLE" ]; then
  echo "error: no krouton_KroutonApp.bundle in $BIN_DIR, which has:" >&2
  ls "$BIN_DIR" >&2
  exit 1
fi
cp -R "$RESOURCE_BUNDLE" "$CONTENTS_DIR/Resources/"
# The String Catalog, as one .lproj per language. Swift Build compiles it into the resource
# bundle; SwiftPM's native build only copies the .xcstrings file, so then compile it here with
# Xcode's xcstringstool. SwiftUI looks literals such as Text("Burn") up in the app's bundle and
# KroutonL10n.tr in the resource bundle, so both get the .lproj folders.
COPIED_BUNDLE="$CONTENTS_DIR/Resources/$(basename "$RESOURCE_BUNDLE")"
BUNDLE_RESOURCES="$COPIED_BUNDLE"
if [ -d "$COPIED_BUNDLE/Contents/Resources" ]; then BUNDLE_RESOURCES="$COPIED_BUNDLE/Contents/Resources"; fi
BUILT_LPROJS="$(find "$BUNDLE_RESOURCES" -maxdepth 1 -type d -name '*.lproj' | sort)"
if [ -n "$BUILT_LPROJS" ]; then
  echo "The build compiled the String Catalog: $(echo "$BUILT_LPROJS" | xargs -n 1 basename | tr '\n' ' ')"
  while IFS= read -r lproj; do cp -R "$lproj" "$CONTENTS_DIR/Resources/"; done <<< "$BUILT_LPROJS"
else
  STRINGS_DIR="$(mktemp -d)"
  if xcrun xcstringstool compile "Sources/KroutonApp/Resources/Localizable.xcstrings" --output-directory "$STRINGS_DIR"; then
    for lproj in "$STRINGS_DIR"/*.lproj; do
      [ -d "$lproj" ] || continue
      cp -R "$lproj" "$CONTENTS_DIR/Resources/"
      cp -R "$lproj" "$BUNDLE_RESOURCES/"
    done
    echo "Localizations (xcstringstool): $(cd "$STRINGS_DIR" && ls -d *.lproj | tr '\n' ' ')"
  else
    echo "warning: xcstringstool isn't available (it comes with Xcode); the app will be in English only" >&2
  fi
  rm -rf "$STRINGS_DIR"
fi

echo "=== 3. Signing ==="
DEV_ID_CERT="$(security find-identity -v -p codesigning 2>/dev/null | grep "Developer ID Application" | grep "$TEAM_ID" | head -n 1 | awk -F '"' '{print $2}' || true)"
# Settings in iCloud need the key-value entitlement, which macOS only honours with a Developer
# ID provisioning profile that grants it (an app claiming it without one won't launch). Put the
# profile for app.krouton, with iCloud enabled, at Packaging/Krouton.provisionprofile.
ENTITLEMENTS="XcodeHost/Krouton.entitlements"
PROFILE="$ROOT_DIR/Packaging/Krouton.provisionprofile"
if [ -n "$DEV_ID_CERT" ] && [ -f "$PROFILE" ]; then
  # macOS refuses to launch an app whose profile doesn't grant what it claims, so check it first.
  PROFILE_PLIST="$(mktemp)"
  security cms -D -i "$PROFILE" > "$PROFILE_PLIST" || { echo "error: $PROFILE isn't a provisioning profile" >&2; exit 1; }
  PROFILE_APP_ID="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$PROFILE_PLIST" 2>/dev/null || true)"
  PROFILE_KVSTORE="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.ubiquity-kvstore-identifier' "$PROFILE_PLIST" 2>/dev/null || true)"
  PROFILE_EXPIRES="$(/usr/libexec/PlistBuddy -c 'Print :ExpirationDate' "$PROFILE_PLIST" 2>/dev/null || true)"
  rm -f "$PROFILE_PLIST"
  if [ "$PROFILE_APP_ID" != "$TEAM_ID.app.krouton" ]; then
    echo "error: the provisioning profile is for '$PROFILE_APP_ID', not $TEAM_ID.app.krouton" >&2; exit 1
  fi
  if [ -z "$PROFILE_KVSTORE" ]; then
    echo "error: the provisioning profile doesn't grant iCloud key-value storage; enable iCloud for app.krouton and download it again" >&2; exit 1
  fi
  if [ -n "$PROFILE_EXPIRES" ] && [ "$(date -j -f '%a %b %d %T %Z %Y' "$PROFILE_EXPIRES" +%s 2>/dev/null || echo 0)" -lt "$(date +%s)" ]; then
    echo "error: the provisioning profile expired on $PROFILE_EXPIRES; download a new one" >&2; exit 1
  fi
  cp "$PROFILE" "$CONTENTS_DIR/embedded.provisionprofile"
  ENTITLEMENTS="XcodeHost/Krouton-iCloud.entitlements"
  echo "Provisioning profile embedded; settings can be kept in iCloud"
fi
if [ -n "$DEV_ID_CERT" ]; then
  echo "Developer ID: $DEV_ID_CERT (hardened runtime)"
  codesign --force --deep --options runtime --timestamp \
    --entitlements "$ENTITLEMENTS" --sign "$DEV_ID_CERT" "$APP_DIR"
else
  echo "No Developer ID certificate for $TEAM_ID in the keychain; signing ad hoc"
  codesign --force --deep --entitlements "XcodeHost/Krouton.entitlements" --sign - "$APP_DIR"
fi
codesign --verify --strict "$APP_DIR"

echo "=== 4. Checking ==="
file "$CONTENTS_DIR/MacOS/Krouton"
"$CONTENTS_DIR/MacOS/Krouton" --version

echo "=== 5. Zipping ==="
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"
shasum -a 256 "$ZIP_PATH"
echo "Done: $ZIP_PATH"
