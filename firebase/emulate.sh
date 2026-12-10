#!/bin/bash
# Run the whole Firebase side on this Mac: Firestore, Storage, sign-in, the functions and the web panel.
#   ./emulate.sh            translations and recordings are made up (no Gemini calls, no key needed)
#   ./emulate.sh --gemini   real Gemini, with GEMINI_API_KEY from your environment
# Panel: http://localhost:5005   token: test-token   everything is forgotten when you stop it (Ctrl-C).
# Needs: brew install node openjdk firebase-cli python@3.12
set -euo pipefail
cd "$(dirname "$0")"
[ -d functions/venv ] || { /opt/homebrew/bin/python3.12 -m venv functions/venv && functions/venv/bin/pip install -q -r functions/requirements.txt; }
PROVIDER=mock
if [ "${1:-}" = "--gemini" ]; then
  PROVIDER=gemini
  [ -n "${GEMINI_API_KEY:-}" ] || GEMINI_API_KEY="$(/bin/zsh -ic 'printf %s "$GEMINI_API_KEY"' 2>/dev/null </dev/null)"
fi
( umask 077; printf 'INGEST_TOKEN=test-token\nGEMINI_API_KEY=%s\n' "${GEMINI_API_KEY:-unused}" > functions/.secret.local )
printf 'ENRICH_PROVIDER=%s\nBG_DELAY=0\n' "$PROVIDER" > functions/.env.local
trap 'rm -f functions/.secret.local functions/.env.local' EXIT
export PATH="/opt/homebrew/opt/openjdk/bin:$PATH"
export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES      # macOS: the Python functions fork after loading
export no_proxy='*'                               # macOS: the system proxy lookup crashes in a forked Python
export FUNCTIONS_DISCOVERY_TIMEOUT=60
# The 3-minute job runner has no emulator; run one round by hand with:
#   curl -X POST -H "Authorization: Bearer test-token" http://localhost:5005/jobs/run
firebase emulators:start --project demo-learnthis
