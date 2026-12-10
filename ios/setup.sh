#!/bin/sh
# Prepare the iOS project for your own Apple account, then open it in Xcode.
#   ios/setup.sh TEAM_ID [BUNDLE_PREFIX]
# TEAM_ID        the 10 characters at developer.apple.com/account > Membership details.
#                With a free Apple ID: sign in under Xcode > Settings > Accounts first,
#                then run  ios/setup.sh --teams  to see the ID Xcode made for you.
# BUNDLE_PREFIX  any reverse-domain name that is yours, e.g. com.yourname.learnthis
#                (default: learnthis.<team id in lower case>)
set -e
cd "$(dirname "$0")"
if [ "$1" = "--teams" ]; then
  defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null \
    | grep -E 'teamID|teamName' || echo "No team found. Sign in under Xcode > Settings > Accounts first."
  exit 0
fi
TEAM="$1"
[ -n "$TEAM" ] || { sed -n '2,9p' "$0"; exit 1; }
PREFIX="${2:-learnthis.$(printf %s "$TEAM" | tr '[:upper:]' '[:lower:]')}"
printf 'DEVELOPMENT_TEAM = %s\nBUNDLE_PREFIX = %s\n' "$TEAM" "$PREFIX" > Config/Local.xcconfig
echo "wrote ios/Config/Local.xcconfig (team $TEAM, identifier $PREFIX.ios)"
echo "Next: Xcode opens. Plug in the iPhone or iPad, pick it at the top, press Run (⌘R)."
[ -n "$LEARNTHIS_NO_OPEN" ] || open LearnThis.xcodeproj
