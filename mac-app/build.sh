#!/bin/zsh
# Build Learn this.app with the command-line Swift toolchain (no Xcode needed).
#   ./build.sh            -> build/Learn this.app
#   ./build.sh --install  -> also copy to ~/Applications and (re)launch it
set -e
cd "$(dirname "$0")"
APP="build/Learn this.app"
ARCH=$(uname -m)
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
echo "compiling for $ARCH…"
swiftc -O -swift-version 5 -target "${ARCH}-apple-macosx14.0" \
  -framework AppKit -framework SwiftUI -framework AVFoundation -framework ServiceManagement -framework WebKit \
  Sources/Model.swift Sources/Bridge.swift Sources/ContentView.swift Sources/Capture.swift Sources/main.swift \
  -o "$APP/Contents/MacOS/LearnThis"
cp Info.plist "$APP/Contents/"
[ -f AppIcon.icns ] || python3 make_icon.py AppIcon.icns
cp AppIcon.icns "$APP/Contents/Resources/"
# A real signing identity keeps the Accessibility permission (menu bar "add" button) across rebuilds;
# an ad-hoc signature changes with every build, and macOS then asks for the permission again.
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | awk '/^ *1\)/ {print $2}')
if [[ -n "$IDENTITY" ]] && codesign --force --sign "$IDENTITY" "$APP" >/dev/null 2>&1; then
  echo "signed with your developer certificate"
else
  codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "warning: codesign failed (app still runs locally)"
  echo "signed ad hoc: allow the app again under Accessibility after each rebuild"
fi
echo "built $APP"
if [[ "$1" == "--install" ]]; then
  DEST="$HOME/Applications/Learn this.app"
  mkdir -p "$HOME/Applications"
  pkill -x LearnThis 2>/dev/null || true
  rm -rf "$DEST" && cp -R "$APP" "$DEST"
  open "$DEST"
  echo "installed and launched $DEST"
fi
