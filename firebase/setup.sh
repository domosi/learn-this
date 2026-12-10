#!/bin/bash
# Set up your own Learn this backend on Firebase, step by step.
#
#   firebase/setup.sh
#
# It asks before each thing it does, and it is safe to run again: steps already
# done are skipped. Three steps need a click in the Firebase console (billing,
# Storage, Authentication); the script opens the page and waits for you.
#
# You need: a Google account, a card for Firebase's Blaze plan (this app's use
# should stay inside or near the free allowances), and a Gemini API key from
# https://aistudio.google.com/apikey
#
# The same steps by hand: FIREBASE.md. With an AI assistant: SETUP-WITH-AI.md.
set -euo pipefail
cd "$(dirname "$0")"

bold() { printf '\n\033[1m%s\033[0m\n' "$*"; }
ask()  { local a; read -r -p "$1 " a; printf %s "$a"; }
yes()  { local a; read -r -p "$1 [Y/n] " a; [[ -z "$a" || "$a" =~ ^[Yy] ]]; }
open_url() { echo "   $1"; (command -v open >/dev/null && open "$1") || (command -v xdg-open >/dev/null && xdg-open "$1" >/dev/null 2>&1) || true; }
wait_for() { open_url "$1"; read -r -p "   Press Enter when that is done. " _; }

# ------------------------------------------------------------------ 1. tools
bold "1/9  Tools"
missing=()
command -v firebase >/dev/null || missing+=(firebase-cli)
command -v node >/dev/null || missing+=(node)
PY=""
for c in python3.12 python3.13 python3.11 python3; do
  if command -v "$c" >/dev/null && "$c" -c 'import sys; sys.exit(0 if (3,10) <= sys.version_info[:2] <= (3,13) else 1)' 2>/dev/null; then PY="$c"; break; fi
done
[[ -n "$PY" ]] || missing+=(python@3.12)
if (( ${#missing[@]} )); then
  echo "Missing: ${missing[*]}"
  if command -v brew >/dev/null && yes "Install with Homebrew?"; then brew install "${missing[@]}"; exec "$0" "$@"; fi
  echo "Install them (Linux: 'npm install -g firebase-tools' and Python 3.12 from your package manager), then run this again."
  exit 1
fi
echo "   firebase $(firebase --version), $($PY --version)"
firebase login:list 2>/dev/null | grep -q "Logged in as" || firebase login

# ---------------------------------------------------------------- 2. project
bold "2/9  Firebase project"
PROJECT=""
[[ -f .firebaserc ]] && PROJECT=$("$PY" -c 'import json; print(json.load(open(".firebaserc")).get("projects", {}).get("default", ""))' 2>/dev/null || true)
if [[ -n "$PROJECT" ]] && ! yes "Use the project '$PROJECT'?"; then PROJECT=""; fi
if [[ -z "$PROJECT" ]]; then
  if yes "Create a new Firebase project? (No: use one you already have)"; then
    PROJECT=$(ask "   Project ID (6-30 lower-case letters, digits, dashes; must be new worldwide, e.g. learnthis-$(whoami | tr -cd 'a-z0-9')):")
    firebase projects:create "$PROJECT" --display-name "Learn this"
  else
    firebase projects:list
    PROJECT=$(ask "   Project ID:")
  fi
  firebase use "$PROJECT" --alias default
fi
SITE="https://$PROJECT.web.app"
echo "   project: $PROJECT   site: $SITE"

# ---------------------------------------------------------------- 3. billing
bold "3/9  Blaze plan (needed by Cloud Functions and Storage)"
echo "   Choose 'Upgrade' and pick the Blaze plan. A budget alert of a few dollars is a good idea."
wait_for "https://console.firebase.google.com/project/$PROJECT/usage/details"

# -------------------------------------------------------------- 4. databases
bold "4/9  Firestore, Storage, Authentication"
if firebase firestore:databases:list --project "$PROJECT" 2>/dev/null | grep -q "(default)"; then
  echo "   Firestore: already there"
else
  firebase firestore:databases:create "(default)" --location nam5 --project "$PROJECT"
fi
echo "   Storage: press 'Get started', production mode, location US-CENTRAL1."
wait_for "https://console.firebase.google.com/project/$PROJECT/storage"
echo "   Authentication: press 'Get started'. No sign-in method needs to be turned on."
wait_for "https://console.firebase.google.com/project/$PROJECT/authentication"
if firebase apps:list WEB --project "$PROJECT" 2>/dev/null | grep -q "WEB"; then
  echo "   Web app: already there"
else
  firebase apps:create WEB "Learn this" --project "$PROJECT" >/dev/null && echo "   Web app: created"
fi

# ---------------------------------------------------------------- 5. secrets
bold "5/9  The token and the Gemini key"
TOKEN=$(firebase functions:secrets:access INGEST_TOKEN --project "$PROJECT" 2>/dev/null || true)
if [[ -n "$TOKEN" ]]; then
  echo "   Token: keeping the one already stored"
else
  TOKEN=$(openssl rand -hex 24)
  printf %s "$TOKEN" | firebase functions:secrets:set INGEST_TOKEN --data-file - --project "$PROJECT" >/dev/null
  echo "   Token: made a new one and stored it in Google Secret Manager"
fi
if firebase functions:secrets:access GEMINI_API_KEY --project "$PROJECT" >/dev/null 2>&1 && ! yes "A Gemini key is stored already. Replace it?"; then
  :
else
  echo "   Get a key at https://aistudio.google.com/apikey and paste it here (it is not shown)."
  read -r -s -p "   Gemini API key: " GKEY; echo
  if [[ -n "$GKEY" ]]; then
    printf %s "$GKEY" | firebase functions:secrets:set GEMINI_API_KEY --data-file - --project "$PROJECT" >/dev/null
    echo "   Gemini key: stored in Google Secret Manager"
  else
    echo "   No key given: words will be stored without translation until you run this again."
  fi
  unset GKEY
fi

# --------------------------------------------------------------- 6. language
bold "6/9  Your language"
CUR=$(grep '^TARGET_LANG=' functions/.env | cut -d= -f2-)
LANG_T=$(ask "   Translate words into which language? [$CUR]")
if [[ -n "$LANG_T" && "$LANG_T" != "$CUR" ]]; then
  "$PY" - "$LANG_T" <<'PYEOF'
import re, sys
p = "functions/.env"; s = open(p).read()
open(p, "w").write(re.sub(r"(?m)^TARGET_LANG=.*$", lambda m: "TARGET_LANG=" + sys.argv[1], s))
PYEOF
fi

# ----------------------------------------------------------------- 7. deploy
bold "7/9  Deploy (a few minutes; answer yes if it asks to turn on Google services)"
[[ -d functions/venv ]] || "$PY" -m venv functions/venv
functions/venv/bin/pip install -q -r functions/requirements.txt
if ! firebase deploy --project "$PROJECT"; then
  echo "   The first deploy often stops while new permissions spread. Waiting two minutes, then once more…"
  sleep 120
  firebase deploy --project "$PROJECT"
fi

# ---------------------------------------------------------- 8. sign-in right
bold "8/9  Let the functions hand out sign-ins"
signin() { curl -s -o /dev/null -w '%{http_code}' -X POST -H "Authorization: Bearer $TOKEN" "$SITE/signin"; }
if [[ "$(signin)" == 200 ]]; then
  echo "   already works"
else
  if command -v gcloud >/dev/null; then
    NUMBER=$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')
    gcloud services enable iamcredentials.googleapis.com --project "$PROJECT"
    gcloud projects add-iam-policy-binding "$PROJECT" --quiet --condition=None \
      --member "serviceAccount:$NUMBER-compute@developer.gserviceaccount.com" \
      --role roles/iam.serviceAccountTokenCreator >/dev/null
  else
    echo "   Two clicks in the Google Cloud console:"
    echo "   a) Find '…-compute@developer.gserviceaccount.com', press the pencil,"
    echo "      Add another role > Service Account Token Creator > Save."
    wait_for "https://console.cloud.google.com/iam-admin/iam?project=$PROJECT"
    echo "   b) Press Enable."
    wait_for "https://console.cloud.google.com/apis/library/iamcredentials.googleapis.com?project=$PROJECT"
  fi
  for _ in 1 2 3 4 5 6; do [[ "$(signin)" == 200 ]] && break; echo "   waiting for the permission to spread…"; sleep 20; done
fi

# ------------------------------------------------------------------ 9. check
bold "9/9  Check"
HEALTH=$(curl -s "$SITE/health" || true)
echo "   $HEALTH"
OK=1
[[ "$HEALTH" == *'"token_set": true'* ]] || { OK=0; echo "   ! the token is not set"; }
[[ "$HEALTH" == *'"enrich": "gemini"'* ]] || echo "   ! no Gemini key: words stay untranslated"
[[ "$(signin)" == 200 ]] || { OK=0; echo "   ! sign-in does not work yet: FIREBASE.md, step 6"; }
if (( OK )); then
  curl -s -o /dev/null -X POST "$SITE/ingest" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
    -d '{"text":"serendipity","device":"setup"}' && echo "   sent a first word: serendipity"
fi

bold "Your backend"
cat <<DONE
   Server address : $SITE
   Token          : $TOKEN

   Type these two into every app (Android and the Chrome extension want
   $SITE/ingest as the address). Open $SITE and enter the
   token to see your words. Keep the token private: it is the only key.

   On a Mac, this shares them with the Mac app, the Quick Actions and the Shortcut:
     ./set-server.sh $SITE $TOKEN
DONE
(( OK )) || { echo; echo "Something above still needs attention; see 'When something is wrong' in FIREBASE.md."; exit 1; }
