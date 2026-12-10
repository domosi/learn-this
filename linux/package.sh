#!/bin/sh
# Build the Linux downloads:  linux/package.sh [VERSION]
#   release/learn-this_VERSION_all.deb      Debian, Ubuntu, Mint… (needs dpkg-deb)
#   release/learn-this-VERSION-linux.tar.gz any distribution: unpack, run ./install.sh
set -e
cd "$(dirname "$0")"
VERSION="${1:-0.1.0}"; VERSION="${VERSION#v}"
OUT="$(cd .. && pwd)/release"; mkdir -p "$OUT"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT

T="$WORK/learn-this-$VERSION"
mkdir -p "$T" && cp learn-this install.sh ../LICENSE "$T/"
tar -C "$WORK" -czf "$OUT/learn-this-$VERSION-linux.tar.gz" "learn-this-$VERSION"
echo "wrote $OUT/learn-this-$VERSION-linux.tar.gz"

command -v dpkg-deb >/dev/null || { echo "dpkg-deb not found: skipped the .deb"; exit 0; }
D="$WORK/deb"
mkdir -p "$D/DEBIAN" "$D/usr/bin" "$D/usr/share/applications" "$D/etc/xdg/autostart" "$D/usr/share/doc/learn-this"
install -m 755 learn-this "$D/usr/bin/learn-this"
cp ../LICENSE "$D/usr/share/doc/learn-this/copyright"
cat > "$D/DEBIAN/control" <<CONTROL
Package: learn-this
Version: $VERSION
Section: education
Priority: optional
Architecture: all
Depends: python3
Recommends: xclip | wl-clipboard, zenity | kdialog, libnotify-bin, python3-gi, gir1.2-ayatanaappindicator3-0.1
Maintainer: Learn this <noreply@users.noreply.github.com>
Homepage: https://github.com/domosi/learn-this
Description: Save words and phrases for learning
 Adds the selected text to your Learn this collection with a keyboard
 shortcut or from the tray menu. Needs your own Learn this backend.
CONTROL
cat > "$D/usr/share/applications/learn-this.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Learn this
Comment=Save words and phrases for learning
Icon=accessories-dictionary
Exec=learn-this panel
Categories=Education;
Actions=selection;type;setup;

[Desktop Action selection]
Name=Add selected text
Exec=learn-this selection

[Desktop Action type]
Name=Type a word
Exec=learn-this type

[Desktop Action setup]
Name=Server address and token
Exec=learn-this setup
Terminal=true
DESKTOP
cat > "$D/etc/xdg/autostart/learn-this-tray.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Learn this (tray)
Icon=accessories-dictionary
Exec=learn-this tray
X-GNOME-Autostart-enabled=true
DESKTOP
dpkg-deb --root-owner-group --build "$D" "$OUT/learn-this_${VERSION}_all.deb" >/dev/null
echo "wrote $OUT/learn-this_${VERSION}_all.deb"
