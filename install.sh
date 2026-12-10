#!/bin/zsh
# Installs the Learn this capture tools on a Mac from this folder.
#
#   ./install.sh --url https://PROJECT.web.app --token TOKEN   # your Firebase site (FIREBASE.md)
#   ./install.sh                                               # another Mac on the same iCloud account
#
# The server address and token live in iCloud Drive > Shortcuts > learn-this.json (see
# set-server.sh), so a second Mac signed in to the same iCloud needs no arguments.
#
# What it does
#   * checks the Command Line Tools (needed for the Swift build) and python3
#   * installs the two Quick Actions (right-click > Services, and the ⌃⌥⌘L clipboard hotkey)
#   * builds "Learn this.app" and installs it to ~/Applications, writes its config, launches it
set -e
cd "$(dirname "$0")"
ROOT="$(pwd)"

URL=""; TOKEN=""; NO_APP=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) URL="$2"; shift 2;;
    --token) TOKEN="$2"; shift 2;;
    --no-app) NO_APP=1; shift;;
    -h|--help) sed -n '2,13p' "$0"; exit 0;;
    *) echo "unknown option $1"; exit 1;;
  esac
done

SHARED="$HOME/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/learn-this.json"
shared() { [[ -f "$SHARED" ]] && python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "$SHARED" "$1" 2>/dev/null || true; }
[[ -z "$URL" ]] && URL="$(shared server)"
[[ -z "$TOKEN" ]] && TOKEN="$(shared token)"
if [[ -z "$URL" || -z "$TOKEN" ]]; then
  echo "No server known yet. Make your backend first (firebase/setup.sh), then:"
  echo "  ./install.sh --url https://PROJECT.web.app --token TOKEN"
  exit 1
fi
URL="${URL%/}"

echo "==> checking tools"
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Command Line Tools missing. Installing them (a dialog will appear); re-run this script when done."
  xcode-select --install; exit 1
fi
command -v python3 >/dev/null || { echo "python3 missing"; exit 1; }

echo "==> shared server setting (iCloud Drive > Shortcuts > learn-this.json)"
./set-server.sh "$URL" "$TOKEN" | sed 's/^/   /'

echo "==> installing Quick Actions (right-click > Services, hotkey ⌃⌥⌘L)"
python3 mac-quick-action/build_quick_actions.py --install "$URL/ingest" "$TOKEN" >/dev/null
defaults write pbs NSServicesStatus -dict-add '"(null) - Learn this (clipboard) - runWorkflowAsService"' \
  '{ "key_equivalent" = "@~^l"; "enabled_context_menu" = 1; "enabled_services_menu" = 1; }'
defaults write pbs NSServicesStatus -dict-add '"(null) - Learn this - runWorkflowAsService"' \
  '{ "enabled_context_menu" = 1; "enabled_services_menu" = 1; }'
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

echo "==> building the Shortcut for iPad/iPhone (import it from shortcut/Learn this.shortcut)"
python3 shortcut/build_shortcut.py >/dev/null

if [[ $NO_APP -eq 0 ]]; then
  echo "==> building Learn this.app"
  CFG="$HOME/Library/Application Support/LearnThis"; mkdir -p "$CFG"
  python3 - "$URL" "$TOKEN" "$CFG/config.json" <<'PY'
import json, sys
url, token, path = sys.argv[1:4]
try: cfg = json.load(open(path))
except Exception: cfg = {}
cfg.update({"serverUrl": url, "token": token}); cfg.pop("pollSeconds", None)
json.dump(cfg, open(path, "w"))
PY
  mac-app/build.sh --install | tail -1
fi

cat <<DONE

Done.
  Server URL : $URL
  Token      : the one in iCloud Drive > Shortcuts > learn-this.json
  Quick Actions: right-click > Services > Learn this (native apps); ⌘C then ⌃⌥⌘L anywhere
  Panel app  : ~/Applications/Learn this.app (menu bar icon)
  Shortcut   : open shortcut/Learn this.shortcut once; it syncs to iPad/iPhone via iCloud
  Browser    : chrome://extensions > Load unpacked > $ROOT/browser-extension, then set URL $URL/ingest and the token
  Change it  : ./set-server.sh https://PROJECT.web.app TOKEN
DONE
