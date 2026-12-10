#!/bin/sh
# Installs Learn this for the current user: the command, a menu entry, the tray icon at login,
# and (on GNOME) the keyboard shortcut. Safe to run again.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
BIN="$HOME/.local/bin"
SHORTCUT="${LEARN_THIS_SHORTCUT:-<Super><Shift>l}"

mkdir -p "$BIN" "$HOME/.local/share/applications" "$HOME/.config/autostart"
install -m 755 "$HERE/learn-this" "$BIN/learn-this"
echo "installed $BIN/learn-this"

cat > "$HOME/.local/share/applications/learn-this.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Learn this
Comment=Save words and phrases for learning
Icon=accessories-dictionary
Exec=$BIN/learn-this panel
Categories=Education;
Actions=selection;type;

[Desktop Action selection]
Name=Add selected text
Exec=$BIN/learn-this selection

[Desktop Action type]
Name=Type a word
Exec=$BIN/learn-this type
DESKTOP

if python3 -c 'import gi' 2>/dev/null; then
  cat > "$HOME/.config/autostart/learn-this-tray.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Learn this (tray)
Icon=accessories-dictionary
Exec=$BIN/learn-this tray
X-GNOME-Autostart-enabled=true
DESKTOP
  echo "tray icon starts at login (start it now with: learn-this tray &)"
else
  echo "no tray icon: python3-gi is not installed (the keyboard shortcut works without it)"
fi

case "${XDG_CURRENT_DESKTOP:-}" in
  *GNOME*|*Unity*|*Budgie*)
    if command -v gsettings >/dev/null 2>&1; then
      SCHEMA=org.gnome.settings-daemon.plugins.media-keys
      KEYPATH=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/learn-this/
      LIST=$(gsettings get $SCHEMA custom-keybindings)
      NEW=$(python3 -c '
import ast, sys
raw, path = sys.argv[1], sys.argv[2]
items = ast.literal_eval(raw[raw.index("["):]) if "[" in raw else []
if path not in items: items.append(path)
print(str(items))' "$LIST" "$KEYPATH")
      gsettings set $SCHEMA custom-keybindings "$NEW"
      gsettings set "$SCHEMA.custom-keybinding:$KEYPATH" name "Learn this"
      gsettings set "$SCHEMA.custom-keybinding:$KEYPATH" command "$BIN/learn-this selection"
      gsettings set "$SCHEMA.custom-keybinding:$KEYPATH" binding "$SHORTCUT"
      echo "keyboard shortcut $SHORTCUT adds the selected text"
    fi ;;
  *)
    echo "set the keyboard shortcut yourself: in your desktop's keyboard settings, add a custom"
    echo "shortcut that runs:  $BIN/learn-this selection" ;;
esac

if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  command -v wl-paste >/dev/null 2>&1 || echo "install wl-clipboard so the selection can be read"
else
  command -v xclip >/dev/null 2>&1 || command -v xsel >/dev/null 2>&1 || echo "install xclip so the selection can be read"
fi
command -v zenity >/dev/null 2>&1 || command -v kdialog >/dev/null 2>&1 || echo "install zenity to get the type-a-word box"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "note: $BIN is not on your PATH" ;; esac

[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/learn-this/config.json" ] || "$BIN/learn-this" setup
