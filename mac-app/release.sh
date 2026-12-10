#!/bin/zsh
# Build the Mac app for other people: a universal, Developer ID-signed, notarized disk image.
#   mac-app/release.sh [VERSION]      ->  release/Learn-this-VERSION.dmg
#
# Signing uses the "Developer ID Application" certificate in the keychain
# (or the one named in $SIGN_IDENTITY). Without one the app is signed ad hoc
# and macOS will warn whoever downloads it.
#
# Notarization runs when one of these is set:
#   NOTARY_PROFILE                         a keychain profile made once with
#                                          xcrun notarytool store-credentials learnthis
#   NOTARY_KEY, NOTARY_KEY_ID, NOTARY_ISSUER   an App Store Connect API key (.p8 path), used in CI
set -e
cd "$(dirname "$0")"
VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)}"
VERSION="${VERSION#v}"
OUT="../release"; APP="build/Learn this.app"; DMG="$OUT/Learn-this-$VERSION.dmg"
SRC=(Sources/Model.swift Sources/Bridge.swift Sources/ContentView.swift Sources/Capture.swift Sources/main.swift)
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$OUT"

for ARCH in arm64 x86_64; do
  echo "compiling for $ARCH…"
  swiftc -O -swift-version 5 -target "${ARCH}-apple-macosx14.0" \
    -framework AppKit -framework SwiftUI -framework AVFoundation -framework ServiceManagement -framework WebKit \
    $SRC -o "build/LearnThis-$ARCH"
done
lipo -create build/LearnThis-arm64 build/LearnThis-x86_64 -output "$APP/Contents/MacOS/LearnThis"
rm build/LearnThis-arm64 build/LearnThis-x86_64
cp Info.plist "$APP/Contents/"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}" "$APP/Contents/Info.plist"
[ -f AppIcon.icns ] || python3 make_icon.py AppIcon.icns
cp AppIcon.icns "$APP/Contents/Resources/"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
  echo "signed: $IDENTITY"
else
  codesign --force --sign - "$APP"
  echo "warning: no Developer ID certificate; signed ad hoc"
fi

rm -rf build/dmg "$DMG" && mkdir build/dmg
cp -R "$APP" build/dmg/ && ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname "Learn this" -srcfolder build/dmg -ov -format UDZO "$DMG"
rm -rf build/dmg
[[ -n "$IDENTITY" ]] && codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [[ -n "$IDENTITY" && -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
elif [[ -n "$IDENTITY" && -n "$NOTARY_KEY" ]]; then
  xcrun notarytool submit "$DMG" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
else
  echo "not notarized (set NOTARY_PROFILE, or NOTARY_KEY + NOTARY_KEY_ID + NOTARY_ISSUER)"
  echo "wrote $DMG"; exit 0
fi
xcrun stapler staple "$DMG"
echo "wrote $DMG (signed and notarized)"
