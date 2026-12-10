"""Learn this on Firebase.

Data
  Firestore  items/{id}       one document per captured word (the shape is in FIREBASE.md)
  Storage    audio/{id}/...   the recordings of a word

Functions
  api              HTTPS, behind Hosting: POST /ingest (capture hooks), POST /signin (apps trade the
                   shared token for a Firebase sign-in), GET /health, POST /jobs/run, POST /deep/backfill
  on_item_created  translates a new word within seconds
  on_item_updated  reacts to what the apps write: archive, restore, request = retry | deep | audio:<part>
  on_item_deleted  removes the word's recordings
  run_jobs         every 3 minutes: one background job (deep section, a recording, a late translation)
                   and the purge of words archived long ago

The apps read Firestore with live listeners and never call a function to read.
"""
import datetime, hmac, json, os, uuid

from firebase_admin import auth, firestore, initialize_app, storage
from firebase_functions import firestore_fn, https_fn, options, scheduler_fn
from google.cloud.firestore_v1.base_query import FieldFilter

import gemini as g

REGION = "us-central1"                # also in ../firebase.json (hosting rewrites); see FIREBASE.md before changing
SECRETS = ["INGEST_TOKEN", "GEMINI_API_KEY"]
OWNER_UID = "owner"                   # the one user the security rules let in

BG_DELAY = float(os.environ.get("BG_DELAY", "60"))            # deep section is due this long after the translation
BG_BACKOFF = [float(x) for x in os.environ.get("BG_BACKOFF", "10,30,60,120,240,480").split(",")]  # minutes after each failure
BG_PAUSE = float(os.environ.get("BG_PAUSE", "720"))           # seconds without background work after Gemini was overloaded
JOBS_PER_TICK = int(os.environ.get("JOBS_PER_TICK", "1"))     # background jobs per 3-minute run
ARCHIVE_DAYS = float(os.environ.get("ARCHIVE_DAYS", "30"))
LEASE = 600                                                   # a job being run is hidden from other runs this long
FIELDS = ["captured_at", "text", "context", "paragraph", "source_url", "source_title", "source_app", "device", "lang"]

options.set_global_options(region=REGION, max_instances=3)
if os.environ.get("FUNCTIONS_EMULATOR"):
    # The local emulators take any caller, but the admin SDK still wants a credential object.
    from firebase_admin import credentials
    from google.auth.credentials import AnonymousCredentials

    class _EmulatorCredential(credentials.Base):
        def get_credential(self):
            return AnonymousCredentials()

    _project = os.environ.get("GCLOUD_PROJECT", "demo-learnthis")
    initialize_app(_EmulatorCredential(), {"projectId": _project, "storageBucket": f"{_project}.appspot.com"})
else:
    initialize_app()


def db():
    return firestore.client()


def items():
    return db().collection("items")


def iso_in(seconds):
    t = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(seconds=seconds)
    return t.replace(tzinfo=None).isoformat(timespec="microseconds") + "Z"


def now_iso():
    return iso_in(0)


def purge_time(archived_at):
    t = datetime.datetime.fromisoformat(archived_at.rstrip("Z")[:26]) + datetime.timedelta(days=ARCHIVE_DAYS)
    return t.isoformat(timespec="microseconds") + "Z"


def new_item(fields):
    """A complete item document, as every writer (ingest, apps, migration) creates it."""
    it = {k: fields.get(k) for k in FIELDS}
    it["text"] = str(it["text"]).strip()
    it["captured_at"] = it["captured_at"] or now_iso()
    it.update(received_at=now_iso(), enrichment=None, enrichment_status="pending", enrichment_error=None,
              deep=None, deep_status=None, deep_error=None, audio={}, jobs={}, next_job_at=None,
              archived_at=None, purge_at=None, request=None)
    return it


# ----------------------------------------------------------------- item updates
@firestore.transactional
def _apply(tx, ref, fn):
    snap = ref.get(transaction=tx)
    if not snap.exists:
        return None
    upd = fn(snap.to_dict() or {})
    if upd:
        if "jobs" in upd:                 # next_job_at is what the job runner queries
            upd["next_job_at"] = min((j["due_at"] for j in upd["jobs"].values()), default=None)
        tx.update(ref, upd)
    return upd


def mutate(item_id, fn):
    """Read the item, let fn(current) return the top-level fields to change (or None), write them; all in one transaction."""
    return _apply(db().transaction(), items().document(item_id), fn)


def load(item_id):
    snap = items().document(item_id).get()
    return {**snap.to_dict(), "id": item_id} if snap.exists else None


def job(delay=0.0, attempts=0):
    return {"due_at": iso_in(delay), "attempts": attempts}


def audio_path(it, part):
    name = g.audio_name(it, part)
    return f"audio/{it['id']}/{name}" if name else None


def add_audio_jobs(it, jobs):
    """One job per recording the card has text for and that is not made yet (or is of an older text)."""
    for part in g.AUDIO_PARTS:
        path = audio_path(it, part)
        if path and (it.get("audio") or {}).get(part) != path:
            jobs.setdefault(f"audio:{part}", job())
    return jobs


def can_generate():
    return g.provider() in g.DEEP_PROVIDERS


# ----------------------------------------------------------------- the work itself
def translated(out):
    """Changes that store a finished translation and line up the deep section."""
    def fn(cur):
        jobs = dict(cur.get("jobs") or {})
        jobs.pop("translate", None)
        upd = {"enrichment": out, "enrichment_status": "done", "enrichment_error": None}
        if can_generate() and not cur.get("archived_at"):
            jobs["deep"] = job(BG_DELAY)
            upd.update(deep_status="pending", deep_error=None)
        upd["jobs"] = jobs
        return upd
    return fn


def translate_now(item_id):
    """Quick translation, right away. A failure leaves a 'translate' job for the background runner."""
    it = load(item_id)
    if not it:
        return
    p = g.provider()
    if p not in g.PROVIDERS:
        mutate(item_id, lambda cur: {"enrichment_status": "skipped"})
        return
    try:
        out = g.call_with_retry(g.PROVIDERS[p], it)
        out["enriched_at"] = now_iso()
    except Exception as e:
        msg = g.describe(e)
        print(f"[enrich failed] {it['text']!r}: {msg}  (will try again in the background)")
        mutate(item_id, lambda cur: {"enrichment_status": "error", "enrichment_error": msg[:500],
                                     "jobs": {**(cur.get("jobs") or {}), "translate": job(BG_BACKOFF[0] * 60)}})
        return
    mutate(item_id, translated(out))
    print(f"[enriched] {it['text']!r} -> {out.get('translation')!r}")


def make_audio(it, part):
    """Storage path of this part's recording, recording it first when needed. None if the card has no text for it."""
    path = audio_path(it, part)
    if not path:
        return None
    bucket = storage.bucket()
    blob = bucket.blob(path)
    if not blob.exists():
        data, seconds = g.record(it, part)
        blob.cache_control = "private, max-age=31536000"
        blob.upload_from_string(data, content_type=g.AUDIO_TYPE)
        print(f"[audio] {it['text']!r}/{part}: {seconds:.1f}s, {len(data) / 1000:.0f} KB")
    for old in bucket.list_blobs(prefix=f"audio/{it['id']}/{part}-"):      # drop outdated takes of this part
        if old.name != path:
            old.delete()
    return path


def clear_audio(item_id):
    for blob in storage.bucket().list_blobs(prefix=f"audio/{item_id}/"):
        blob.delete()


def run_job(it, kind):
    """Do one job and return the function that stores its result (and takes the job off the item)."""
    item_id = it["id"]
    p = g.provider()
    if kind == "translate":
        out = g.PROVIDERS[p](it)
        out["enriched_at"] = now_iso()
        print(f"[enriched later] {it['text']!r} -> {out.get('translation')!r}")
        return translated(out)
    if kind == "deep":
        out = g.DEEP_PROVIDERS[p](it)
        out["made_at"] = now_iso()
        print(f"[deep] {it['text']!r}: {len(out.get('examples', []))} examples, {len(out.get('dialogue', []))} lines")

        def fn(cur):
            jobs = dict(cur.get("jobs") or {})
            jobs.pop("deep", None)
            add_audio_jobs({**cur, "deep": out, "id": item_id}, jobs)
            return {"deep": out, "deep_status": "done", "deep_error": None, "jobs": jobs}
        return fn
    if kind.startswith("audio:"):
        part = kind.split(":", 1)[1]
        path = make_audio(it, part) if part in g.AUDIO_PARTS else None

        def fn(cur):
            jobs = dict(cur.get("jobs") or {})
            jobs.pop(kind, None)
            upd = {"jobs": jobs}
            if path:
                upd["audio"] = {**(cur.get("audio") or {}), part: path}
            return upd
        return fn
    return lambda cur: {"jobs": {k: v for k, v in (cur.get("jobs") or {}).items() if k != kind}}


def execute(item_id, kind):
    """Run a job that is already leased. Failure moves it BG_BACKOFF minutes later, or gives up after the last step."""
    it = load(item_id)
    if not it:
        return {"item": item_id, "kind": kind, "result": "gone"}
    attempts = ((it.get("jobs") or {}).get(kind) or {}).get("attempts", 0)
    try:
        if not can_generate():
            raise RuntimeError("no Gemini key is set")
        mutate(item_id, run_job(it, kind))
        return {"item": item_id, "kind": kind, "text": it.get("text"), "result": "done"}
    except Exception as e:
        msg = g.describe(e)
        n = attempts + 1
        overloaded = g.is_overload(e)
        if overloaded:                                # give the API room before the next job
            db().document("meta/runner").set({"pause_until": iso_in(BG_PAUSE)}, merge=True)
        if n > len(BG_BACKOFF):
            print(f"[job gave up] {kind} {it.get('text')!r}: {msg}")

            def give_up(cur):
                jobs = dict(cur.get("jobs") or {})
                jobs.pop(kind, None)
                upd = {"jobs": jobs}
                if kind == "deep":
                    upd.update(deep_status="error", deep_error=msg[:500])
                elif kind == "translate":
                    upd.update(enrichment_error=msg[:500])
                return upd
            mutate(item_id, give_up)
            return {"item": item_id, "kind": kind, "text": it.get("text"), "result": "gave up", "error": msg}
        wait = BG_BACKOFF[n - 1]
        print(f"[job retry] {kind} {it.get('text')!r} in {wait:g} min: {msg}")
        mutate(item_id, lambda cur: {"jobs": {**(cur.get("jobs") or {}),
                                              kind: {"due_at": iso_in(wait * 60), "attempts": n, "last_error": msg[:300]}}})
        return {"item": item_id, "kind": kind, "text": it.get("text"), "result": f"retry in {wait:g} min", "error": msg}


def lease(kind, only_if_due=True):
    """Changes that hide a job from other runs while this one works on it. None when there is nothing to take."""
    def fn(cur):
        j = (cur.get("jobs") or {}).get(kind)
        if cur.get("archived_at") or (only_if_due and (not j or j["due_at"] > now_iso())):
            return None
        return {"jobs": {**(cur.get("jobs") or {}), kind: {**(j or {"attempts": 0}), "due_at": iso_in(LEASE)}}}
    return fn


def resume(item_id):
    """Line up whatever a translated word still lacks: its deep section, or the recordings."""
    def fn(cur):
        if cur.get("archived_at") or cur.get("enrichment_status") != "done" or not can_generate():
            return None
        jobs = dict(cur.get("jobs") or {})
        before = set(jobs)
        if cur.get("deep_status") == "done" and cur.get("deep"):
            add_audio_jobs({**cur, "id": item_id}, jobs)
            return {"jobs": jobs} if set(jobs) != before else None
        jobs.setdefault("deep", job())
        return {"deep_status": "pending", "deep_error": None, "jobs": jobs}
    return mutate(item_id, fn)


def purge():
    """Remove words whose 30 days in the archive are over. Their recordings go in on_item_deleted."""
    n = 0
    for snap in items().where(filter=FieldFilter("purge_at", "<=", now_iso())).limit(50).get():
        print(f"[purged] {(snap.to_dict() or {}).get('text')!r} (archived over {ARCHIVE_DAYS:g} days ago)")
        snap.reference.delete()
        n += 1
    return n


def run_due_jobs(limit):
    """One run of the background queue: translations and deep sections first, recordings after."""
    out = {"purged": purge(), "jobs": []}
    now = now_iso()
    pause = (db().document("meta/runner").get().to_dict() or {}).get("pause_until")
    if pause and pause > now:
        out["paused_until"] = pause
        return out
    due = []
    for snap in items().where(filter=FieldFilter("next_job_at", "<=", now)).order_by("next_job_at").limit(25).get():
        d = snap.to_dict() or {}
        if d.get("archived_at"):                      # no explanations or recordings for a word on its way out
            mutate(snap.id, lambda cur: {"jobs": {}})
            continue
        for kind, j in (d.get("jobs") or {}).items():
            if j["due_at"] <= now:
                due.append((kind.startswith("audio:"), j["due_at"], snap.id, kind))
    due.sort()
    out["waiting"] = len(due)
    for _, _, item_id, kind in due[:limit]:
        if mutate(item_id, lease(kind)):
            res = execute(item_id, kind)
            out["jobs"].append(res)
            if "error" in res:                        # leave the rest for the next run
                break
    return out


# ----------------------------------------------------------------- Firestore triggers
@firestore_fn.on_document_created(document="items/{id}", secrets=SECRETS, timeout_sec=300,
                                  memory=options.MemoryOption.MB_512)
def on_item_created(event: firestore_fn.Event[firestore_fn.DocumentSnapshot | None]) -> None:
    if event.data is None:
        return
    item_id = event.params["id"]
    d = event.data.to_dict() or {}
    if not str(d.get("text") or "").strip():
        return
    if d.get("enrichment_status") == "done":          # arrived complete (migration): only fill what is missing
        resume(item_id)
        return
    if not d.get("received_at"):
        event.data.reference.update({"received_at": now_iso()})
    translate_now(item_id)


def handle_request(item_id, req):
    """`request` is how an app asks for work: retry | deep | audio:<part>. It is cleared as soon as it is taken."""
    taken = {}

    def take(cur):
        if cur.get("request") != req:                 # a second delivery of the same event
            return None
        upd = {"request": None}
        if req == "retry":                            # everything again: translation first, the rest follows
            upd.update(enrichment_status="pending", enrichment_error=None, deep=None, deep_status=None,
                       deep_error=None, audio={}, jobs={})
        elif req == "deep" and cur.get("enrichment_status") == "done":
            upd.update(deep_status="pending", deep_error=None,
                       jobs={**(cur.get("jobs") or {}), "deep": job(LEASE)})
        elif req.startswith("audio:") and req.split(":", 1)[1] in g.AUDIO_PARTS:
            upd.update(jobs={**(cur.get("jobs") or {}), req: job(LEASE)})
        else:                                         # unknown or not possible yet: just clear it
            taken["ok"] = False
            return upd
        taken["ok"] = True
        return upd

    if not mutate(item_id, take) or not taken.get("ok"):
        return
    if req == "retry":
        clear_audio(item_id)
        translate_now(item_id)
    else:
        execute(item_id, req)


@firestore_fn.on_document_updated(document="items/{id}", secrets=SECRETS, timeout_sec=300,
                                  memory=options.MemoryOption.MB_512)
def on_item_updated(event: firestore_fn.Event[firestore_fn.Change[firestore_fn.DocumentSnapshot | None]]) -> None:
    if event.data is None or event.data.before is None or event.data.after is None:
        return
    item_id = event.params["id"]
    before = event.data.before.to_dict() or {}
    after = event.data.after.to_dict() or {}
    req = after.get("request")
    if req and req != before.get("request"):
        handle_request(item_id, str(req))
    elif after.get("archived_at") and not before.get("archived_at"):
        mutate(item_id, lambda cur: {"jobs": {}, "purge_at": purge_time(cur["archived_at"])} if cur.get("archived_at") else None)
    elif before.get("archived_at") and not after.get("archived_at"):
        mutate(item_id, lambda cur: {"purge_at": None})
        if after.get("enrichment_status") != "done":  # pick up the work dropped when it was archived
            translate_now(item_id)
        else:
            resume(item_id)


@firestore_fn.on_document_deleted(document="items/{id}")
def on_item_deleted(event: firestore_fn.Event[firestore_fn.DocumentSnapshot | None]) -> None:
    clear_audio(event.params["id"])


# ----------------------------------------------------------------- background queue
@scheduler_fn.on_schedule(schedule="every 3 minutes", secrets=SECRETS, timeout_sec=300, max_instances=1,
                          memory=options.MemoryOption.MB_512)
def run_jobs(event: scheduler_fn.ScheduledEvent) -> None:
    print(json.dumps(run_due_jobs(JOBS_PER_TICK), ensure_ascii=False))


# ----------------------------------------------------------------- HTTP
CORS = {"Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "Content-Type, Authorization",
        "Access-Control-Allow-Methods": "POST, GET, OPTIONS"}


def reply(code, obj):
    return https_fn.Response(json.dumps(obj, ensure_ascii=False), status=code,
                             headers=CORS, content_type="application/json; charset=utf-8")


def authed(req):
    token = os.environ.get("INGEST_TOKEN", "")
    given = req.headers.get("Authorization", "")
    return bool(token) and hmac.compare_digest(given.encode(), f"Bearer {token}".encode())


@https_fn.on_request(secrets=SECRETS, timeout_sec=300, memory=options.MemoryOption.MB_512)
def api(req: https_fn.Request) -> https_fn.Response:
    path = "/" + req.path.strip("/")
    if req.method == "OPTIONS":
        return https_fn.Response("", status=204, headers=CORS)
    if path == "/health" and req.method == "GET":
        p = g.provider()
        return reply(200, {"ok": True, "backend": "firebase", "enrich": p, "target_lang": g.target_lang(),
                           "models": g.text_models() if p == "gemini" else [],
                           "token_set": bool(os.environ.get("INGEST_TOKEN"))})
    if not authed(req):
        return reply(401, {"error": "unauthorized"})
    if req.method != "POST":
        return reply(404, {"error": "not found"})
    if path == "/signin":
        # the apps trade the shared token for a Firebase sign-in as the one user the rules allow
        try:
            token = auth.create_custom_token(OWNER_UID)
        except Exception as e:  # almost always the missing permission described in FIREBASE.md, step 6
            print(f"[signin failed] {type(e).__name__}: {e}")
            return reply(500, {"error": "The functions may not create sign-in tokens yet: "
                                        "give their service account the Service Account Token Creator role (FIREBASE.md, step 6)."})
        return reply(200, {"ok": True, "token": token.decode() if isinstance(token, bytes) else token})
    if path == "/jobs/run":
        return reply(200, {"ok": True, **run_due_jobs(JOBS_PER_TICK)})
    if path == "/deep/backfill":
        n = 0
        for snap in items().where(filter=FieldFilter("enrichment_status", "==", "done")).get():
            n += 1 if resume(snap.id) else 0
        return reply(200, {"ok": True, "queued": n})
    if path != "/ingest":
        return reply(404, {"error": "not found"})
    body = req.get_json(silent=True)
    if not isinstance(body, dict) or not str(body.get("text") or "").strip():
        return reply(400, {"error": "missing text" if isinstance(body, dict) else "invalid json"})
    item = new_item(body)
    item_id = str(uuid.uuid4())
    items().document(item_id).set(item)
    print(f"[+] {str(item.get('device') or '?'):8} {item['text']!r}  <- {item.get('source_app') or item.get('source_url') or ''}")
    return reply(201, {"id": item_id, "ok": True})
