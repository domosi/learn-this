# Learn this on Firebase

The server side lives in Firebase: words in **Firestore**, recordings in **Storage**, the Gemini
work in **Cloud Functions**, the web panel on **Hosting**. Nothing polls. The Mac app, the iOS app
and the web panel hold one live Firestore listener each and are told when a word changes.

Everything is in `firebase/`.

**The quick way:** `firebase/setup.sh` runs the Deploy steps below for you (Mac, Linux), and
[SETUP-WITH-AI.md](SETUP-WITH-AI.md) has a prompt that lets an AI assistant walk you through them.
This page is the same thing by hand, plus how it works and what to do when something is wrong.

- [How it fits together](#how-it-fits-together)
- [Deploy](#deploy): steps 1 to 8, about half an hour the first time
- [Try it on this Mac first](#try-it-on-this-mac-first)
- [Day to day](#day-to-day)
- [When something is wrong](#when-something-is-wrong)

## How it fits together

| Piece | Where | What it does |
|---|---|---|
| Words | Firestore `items/{id}` | One document per word: the capture, the translation, the deep section, which recordings exist, what work still waits |
| Recordings | Storage `audio/{id}/{part}-{hash}.m4a` (AAC, about a twelfth of the WAV size) | Written by the functions, read by the signed-in apps |
| `api` function | `https://PROJECT.web.app/ingest`, `/signin`, `/health` | `/ingest` takes captures (see [API.md](API.md)); `/signin` trades the token for a Firebase sign-in |
| `on_item_created` | Firestore trigger | Translates a new word within seconds |
| `on_item_updated` | Firestore trigger | Reacts to what the apps write: archive, restore, "translate again", "play this now" |
| `on_item_deleted` | Firestore trigger | Removes the word's recordings |
| `run_jobs` | every 3 minutes | One background job per run (deep section, a recording, a late translation), and the purge of words archived 30 days ago |
| Web panel | Hosting `/` | `firebase/public/index.html` |

**Who talks to what**

- **Capture hooks** (Quick Actions, Shortcut, Chrome extension, Android, iOS share and Safari buttons,
  Windows, Linux) send one request to `/ingest` with the token.
- **Mac app, iOS app, web panel** sign in once with the same token, then read Firestore live and write
  to it directly: adding a word, archiving, restoring, deleting. To ask for work they set the word's
  `request` field (`retry`, `deep`, `audio:word`…), and a function picks it up.
- The Mac and iOS apps use no Firebase SDK. They load `/bridge.html` from the site in a web view nobody
  sees; that page holds the Firestore listener and passes changes to the app (`mac-app/Sources/Bridge.swift`).
  The Mac app therefore still builds with plain `swiftc`.

**One user.** The security rules let in a single account, `owner`, which only `/signin` can hand out,
and only to someone who has the token. Firestore and Storage are closed to everyone else.

## Deploy

### 1. Tools

```bash
brew install node firebase-cli python@3.12
```

```bash
firebase login
```

### 2. Create the project

In the [Firebase console](https://console.firebase.google.com):

1. **Add project.** Note its ID (shown under the name); below it is `PROJECT`.
2. **Upgrade to the Blaze plan** (bottom left). Functions and Storage need it. It asks for a card;
   this app's use should stay inside or near the free allowances.
3. **Build › Firestore Database › Create database.** Production mode, location `nam5 (United States)`.
4. **Build › Storage › Get started.** Production mode, location `US-CENTRAL1`.
5. **Build › Authentication › Get started.** No sign-in method needs to be turned on.
6. **Project settings › Your apps › Add app › Web** (`</>`), name it "Learn this". Skip the code it
   shows; Hosting hands the settings to the pages by itself.

The functions run in `us-central1`. To use another region, change `REGION` in
`firebase/functions/main.py` and the five `"region"` entries in `firebase/firebase.json`, and pick
matching locations in steps 3 and 4.

### 3. Point this folder at the project

```bash
cd firebase
```

```bash
firebase use --add
```

Pick the project and give it the alias `default`.

### 4. The two secrets

A new, long token (every device will need it):

```bash
openssl rand -hex 24
```

```bash
firebase functions:secrets:set INGEST_TOKEN
```

```bash
firebase functions:secrets:set GEMINI_API_KEY
```

Each command asks for the value and stores it in Google Secret Manager, not in any file here.
Language and models are plain settings in `firebase/functions/.env`.

### 5. Deploy

The Firebase CLI builds the Python functions from a virtual environment in `functions/venv`:

```bash
python3.12 -m venv functions/venv && functions/venv/bin/pip install -r functions/requirements.txt
```

```bash
firebase deploy
```

The first deploy asks to turn on several Google services (Cloud Functions, Cloud Build, Cloud Run,
Eventarc, Cloud Scheduler, Secret Manager); answer yes. If it stops with a permission error about
Eventarc or the Firestore triggers, wait two minutes and run `firebase deploy` again: the new
permissions take a moment to spread.

### 6. Let the functions hand out sign-ins

`/signin` creates a sign-in token, and Google wants one extra permission for that.

1. Open [IAM](https://console.cloud.google.com/iam-admin/iam) for the project.
2. Find the principal `NUMBER-compute@developer.gserviceaccount.com` (the default compute service
   account, which the functions run as) and press the pencil.
3. **Add another role › Service Account Token Creator › Save.**
4. Turn on the [IAM Service Account Credentials API](https://console.cloud.google.com/apis/library/iamcredentials.googleapis.com).

Without this, capturing works but the apps say "The functions may not create sign-in tokens yet".

### 7. Check it

```bash
curl -s https://PROJECT.web.app/health
```

It should show `"enrich": "gemini"` and `"token_set": true`.

```bash
curl -s -X POST https://PROJECT.web.app/ingest -H "Authorization: Bearer TOKEN" -H "Content-Type: application/json" -d '{"text":"serendipity","device":"test"}'
```

Open `https://PROJECT.web.app`, enter the token, and the word should be there with its translation
a few seconds later. Its deep section follows within about four minutes, its recordings after that.

### 8. Set up every device

On a Mac, from the project folder:

```bash
./set-server.sh https://PROJECT.web.app TOKEN
```

That sets the Quick Actions and the Shortcut on Mac, iPad and iPhone (through iCloud Drive). Then:

- **Mac panel app:** it follows the same iCloud setting; elsewhere type the address and token under its settings.
- **iPhone / iPad app:** Settings › **Import from iCloud Drive**, or type them in.
- **Chrome extension:** Options › URL `https://PROJECT.web.app/ingest` and the token.
- **Android app:** Learn this › URL `https://PROJECT.web.app/ingest` and the token.
- **Windows, Linux:** server address `https://PROJECT.web.app` and the token.

Capture one word from each and watch it appear in the panel.

### Optional: your own address

Hosting › **Add custom domain** in the console connects an address of your own, such as `learn.example.com`, to the site. After that
use that address everywhere instead of `PROJECT.web.app`.

## Try it on this Mac first

The emulators run the whole thing locally: Firestore, Storage, sign-in, the functions and the panel.
Nothing touches the real project, and everything is forgotten when you stop it.

```bash
brew install openjdk
```

```bash
firebase/emulate.sh
```

- Panel: <http://localhost:5005>, token `test-token`. Emulator console: <http://localhost:4000>.
- Translations and recordings are made up, so no Gemini key is used. `firebase/emulate.sh --gemini`
  uses the real Gemini with `GEMINI_API_KEY` from your shell.
- The 3-minute job runner does not exist in the emulator. Run one round by hand:

  ```bash
  curl -X POST -H "Authorization: Bearer test-token" http://localhost:5005/jobs/run
  ```

- The Mac app against it, without touching its settings:

  ```bash
  LEARNTHIS_SERVER=http://localhost:5005 LEARNTHIS_TOKEN=test-token "mac-app/build/Learn this.app/Contents/MacOS/LearnThis"
  ```

- The iOS app in the Simulator, likewise:

  ```bash
  SIMCTL_CHILD_LEARNTHIS_SERVER=http://localhost:5005 SIMCTL_CHILD_LEARNTHIS_TOKEN=test-token xcrun simctl launch booted dev.domosi.learnthis.ios   # or YOUR_PREFIX.ios, see ios/Config/Local.xcconfig
  ```

## Day to day

- **Change the code:** edit, then `cd firebase && firebase deploy`. Only the panel or bridge page:
  `firebase deploy --only hosting`. Only the functions: `firebase deploy --only functions`.
- **Logs:** `firebase functions:log`, or Functions in the console. Each capture, translation,
  recording and retry writes one line.
- **Settings** (`firebase/functions/.env`, then deploy): `TARGET_LANG`, `GEMINI_MODELS`, `DEEP_MODELS`,
  `TTS_MODELS`, `AUDIO_BITRATE` (32k; applies to recordings made from then on), `ARCHIVE_DAYS` (30), `BG_DELAY` (60 s before a deep section is due), `BG_BACKOFF`
  (minutes between retries), `JOBS_PER_TICK` (1 background job per 3-minute run; raise it to work
  through a backlog faster).
- **Missing deep sections or recordings:**

  ```bash
  curl -X POST -H "Authorization: Bearer TOKEN" https://PROJECT.web.app/deep/backfill
  ```

- **A new token:** `firebase functions:secrets:set INGEST_TOKEN`, `firebase deploy --only functions`,
  then step 8 again. Devices already signed in stay signed in; to shut one out, delete the user
  `owner` under Authentication › Users.
- **Look at the data:** Firestore and Storage in the console. Editing a word there shows up in the
  apps at once.

### What a word looks like in Firestore

```
text, context, paragraph, source_url, source_title, source_app, device, lang
captured_at, received_at          ISO times, as text
enrichment_status                 pending | done | error | skipped
enrichment                        { lemma, part_of_speech, translation, explanation, examples[], … }
deep_status, deep                 null | pending | done | error, and the deep section
audio                             { word: "audio/<id>/word-<hash>.m4a", explanation: …, … }
jobs                              { "deep": { due_at, attempts }, "audio:word": … }   work that waits
next_job_at                       the earliest due_at; the job runner looks for this
archived_at, purge_at             set while the word is in the archive
request                           retry | deep | audio:<part>; an app sets it, a function clears it
```

### Cost

Reads are counted per document: opening an app reads each word once, after that only words that
change. The job runner starts 480 times a day and does nothing most of the time. Recordings are
AAC at 32 kbit/s (`AUDIO_BITRATE` in `functions/.env`), about 0.6 MB a word, so the free 5 GB holds
roughly 8,000 words. Set a budget alert under Billing if you want a warning.

## When something is wrong

| What you see | Cause and fix |
|---|---|
| App or panel: "The functions may not create sign-in tokens yet" | Step 6 was skipped |
| App: "… is not a Learn this Firebase site" | The address is not your Firebase site: step 8 |
| App: "Wrong token" / panel: "That token was refused" | The token differs from the `INGEST_TOKEN` secret |
| Panel: "This site has no Firebase web app yet" | Step 2.6, then `firebase deploy --only hosting` |
| Words stay on "Translating…" | `/health` shows `"enrich": "off"`: the `GEMINI_API_KEY` secret is missing; set it and deploy the functions |
| No deep sections or recordings | Check `firebase functions:log` for `run_jobs`. After Gemini was overloaded the runner pauses 12 minutes |
| `firebase deploy`: "Storage has not been set up" | Step 2.4 |
| Emulator: the functions fail to load on the first start | Start `emulate.sh` once more; the first Python import is slow |
