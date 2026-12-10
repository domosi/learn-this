#!/bin/bash
# Point every client at one server.
#
#   ./set-server.sh                                    show the current setting
#   ./set-server.sh https://YOUR-PROJECT.web.app TOKEN   the Firebase site (see FIREBASE.md)
#
# Writes iCloud Drive > Shortcuts > learn-this.json, which the Mac panel app, the Mac
# Quick Actions and the "Learn this" Shortcut (Mac, iPad, iPhone) read every time they run.
# Android and the Chrome extension have their own settings screens; the values to type
# there are printed at the end.
set -euo pipefail
cd "$(dirname "$0")"
CFG="$HOME/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/learn-this.json"

current() { [ -f "$CFG" ] && python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(c.get(sys.argv[2],""))' "$CFG" "$1" || true; }

if [ $# -eq 0 ]; then
  if [ -f "$CFG" ]; then echo "Shared config ($CFG):"; echo "  server: $(current server)"; echo "  token:  $(current token | sed 's/./*/g')"
  else echo "No shared config yet. Run: ./set-server.sh https://YOUR-PROJECT.web.app TOKEN"; fi
  exit 0
fi

URL="$1"
TOKEN="${2:-}"
URL="${URL%/}"
[ -z "$TOKEN" ] && TOKEN="$(current token)"
[ -n "$TOKEN" ] || { echo "No token: pass one as the second argument"; exit 1; }

mkdir -p "$(dirname "$CFG")"
python3 -c 'import json,sys; json.dump({"server": sys.argv[1], "token": sys.argv[2]}, open(sys.argv[3], "w"), indent=2)' "$URL" "$TOKEN" "$CFG"
echo "Saved: $URL  (iCloud Drive > Shortcuts > learn-this.json)"

if curl -fsS -m 5 "$URL/health" >/dev/null 2>&1; then echo "Server reachable: $URL/health OK"
else echo "Warning: $URL/health did not answer from this Mac"; fi

cat <<MSG

Apple devices follow automatically (Mac panel within a few seconds, Quick Actions and the
Shortcut on their next run). Set these two by hand:
  Android app (Learn this > settings):   $URL/ingest
  Chrome extension (Options):            $URL/ingest
  Token for both:                        the token in learn-this.json
MSG
