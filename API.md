# API

Every capture hook (Shortcut, Quick Actions, browser extension, Android, iOS, Windows, Linux)
talks to one endpoint, `POST /ingest`: the `api` function behind
`https://PROJECT.web.app/ingest`. A hook only ever needs that address and the token.

The apps that show words do not fetch them over this API. They sign in through `/signin`,
read the words live from Firestore and act by writing to it; the fields of a word are listed
in [FIREBASE.md](FIREBASE.md#what-a-word-looks-like-in-firestore).

## POST /signin

`Authorization: Bearer <INGEST_TOKEN>` → `{"ok": true, "token": "<Firebase custom token>"}`.
The apps pass it to Firebase Auth and are then signed in as the one user the
security rules allow.

## POST /ingest

Headers

    Content-Type: application/json
    Authorization: Bearer <INGEST_TOKEN>

Body (all fields except `text` are optional)

```json
{
  "text":        "the selected word or phrase",
  "context":     "the full sentence it appeared in",
  "paragraph":   "the surrounding paragraph (browser extension only)",
  "source_url":  "https://example.com/article",
  "source_title":"Page or document title",
  "source_app":  "Safari | Kindle | Books | Chrome | Android:com.whatsapp ...",
  "device":      "mac | ipad | iphone | android | browser",
  "captured_at": "2026-11-01T08:15:00Z",
  "lang":        "en"
}
```

Response `201 Created`

```json
{ "id": "uuid", "ok": true }
```

Errors: `401` bad/missing token, `400` missing `text`.

## POST /deep/backfill

Schedules deep sections and recordings that are missing: `{"ok": true, "queued": N}`.

## POST /jobs/run

Runs one round of background jobs now instead of waiting for the 3-minute schedule.

## GET /health

No token needed: `{"ok": true, "backend": "firebase", "enrich": "gemini | mock | off", "target_lang": "…", "models": […], "token_set": true}`.

## Token

A single shared secret, stored as the `INGEST_TOKEN` secret of the functions
(`firebase functions:secrets:set INGEST_TOKEN`). The same value goes into each hook's settings.
