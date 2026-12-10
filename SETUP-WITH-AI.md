# Set up your backend with an AI assistant

Learn this has no shared server. Everyone runs their own small backend on Firebase, which
keeps your words private and normally costs nothing or a few cents a month.

There are three ways to set it up:

1. **Script** (Mac, Linux): `firebase/setup.sh` asks a few questions and does the rest.
2. **AI assistant**: paste the prompt below into a coding assistant that can run commands
   on your computer (Claude Code, Codex, Gemini CLI, Cursor…). It works on Windows too.
3. **By hand**: follow [FIREBASE.md](FIREBASE.md).

## Before you start

- A Google account.
- A card for Firebase's Blaze plan. Cloud Functions need it; this app's use should stay
  inside or near the free allowances.
- A Gemini API key from <https://aistudio.google.com/apikey>.
- This repository on your computer:

  ```bash
  git clone https://github.com/domosi/learn-this.git learn-this
  ```

## The prompt

Open the assistant in the `learn-this` folder and paste this:

```text
Help me set up my own Learn this backend on Firebase. I am not a developer, so explain
each step in one or two plain sentences before you do it.

Read FIREBASE.md in this folder first; its "Deploy" section, steps 1 to 7, is the
source of truth. firebase/setup.sh does the same steps on Mac and Linux: read it to see
the exact commands, but run the steps yourself one at a time so you can react to errors.

Rules:
- Check what is already done before each step (tools installed, logged in, project
  chosen in firebase/.firebaserc, database exists, secrets set) and skip what is done.
- Install missing tools with my system's package manager (Homebrew, winget, apt…), and
  ask me before installing anything.
- Run `firebase login` and let me finish the sign-in in the browser myself.
- Ask me for the project ID I want and the language I want words translated into
  (TARGET_LANG in firebase/functions/.env).
- The steps that need the Firebase or Google Cloud console (Blaze plan, Storage,
  Authentication, the Service Account Token Creator role) are mine to click. Give me the
  direct link with my project ID in it, tell me exactly what to press, and wait until I
  say it is done. Never enter payment details for me.
- Secrets: generate the token with `openssl rand -hex 24` (or an equivalent) and pipe it
  straight into `firebase functions:secrets:set INGEST_TOKEN --data-file -`. For the
  Gemini key, have me run the `firebase functions:secrets:set GEMINI_API_KEY` command
  myself in my own terminal so the key never appears in this chat. Do not write either
  secret into any file in this folder.
- If `firebase deploy` fails with a permission error about Eventarc or triggers, wait two
  minutes and deploy once more before trying anything else.
- Do not change any code. If something does not work, look at "When something is wrong"
  in FIREBASE.md and at `firebase functions:log`.

When everything is deployed, verify it:
1. `curl -s https://PROJECT.web.app/health` shows "enrich": "gemini" and "token_set": true.
2. A POST to /signin with the token answers 200.
3. Send the test word from step 7 and tell me to open https://PROJECT.web.app.

Finish by showing me, once, the two things I type into every app: the server address
(https://PROJECT.web.app) and the token. Remind me that Android and the Chrome extension
want the address with /ingest at the end, and that the token is the only key to my data.
```

## Afterwards

Install the apps from the [Releases page](https://github.com/domosi/learn-this/releases) and type
the server address and the token into each. On a Mac, `./set-server.sh ADDRESS TOKEN` shares
them with the Mac app, the Quick Actions and the Shortcut through iCloud Drive.
