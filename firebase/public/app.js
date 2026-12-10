// Learn this: the data layer shared by the web panel (index.html) and the native apps (bridge.html).
// Words come from Firestore through one live listener; nothing here polls.
import { initializeApp } from "https://www.gstatic.com/firebasejs/13.4.0/firebase-app.js";
import { getAuth, onAuthStateChanged, signInWithCustomToken, signOut, connectAuthEmulator }
  from "https://www.gstatic.com/firebasejs/13.4.0/firebase-auth.js";
import { initializeFirestore, getFirestore, persistentLocalCache, persistentMultipleTabManager, connectFirestoreEmulator,
  collection, doc, query, orderBy, limit, onSnapshot, setDoc, updateDoc, deleteDoc }
  from "https://www.gstatic.com/firebasejs/13.4.0/firebase-firestore.js";
import { getStorage, ref, getDownloadURL, connectStorageEmulator }
  from "https://www.gstatic.com/firebasejs/13.4.0/firebase-storage.js";

const LOCAL = ["localhost", "127.0.0.1"].includes(location.hostname);   // the Firebase emulators
const ARCHIVE_DAYS = 30;
let auth, db, storage, unsubscribe = null;
let handlers = { onItems() {}, onState() {} };
const byId = new Map();
const waiters = new Set();

async function loadConfig() {
  // Firebase Hosting serves the project's web config at this address
  let cfg = {};
  try { const r = await fetch("/__/firebase/init.json"); if (r.ok) cfg = await r.json(); } catch (e) { /* offline: the cached copy below */ }
  if (cfg.projectId) localStorage.setItem("learnthis.firebase", JSON.stringify(cfg));
  else cfg = JSON.parse(localStorage.getItem("learnthis.firebase") || "{}");
  if (LOCAL) cfg = { apiKey: "emulator", projectId: "demo-learnthis", storageBucket: "demo-learnthis.appspot.com", ...cfg };
  if (!cfg.projectId) throw new Error("This site has no Firebase web app yet (see FIREBASE.md).");
  return cfg;
}

// A Firestore document in the shape the apps have always used (API.md).
function shape(d) {
  const x = d.data();
  const it = { ...x, id: d.id, jobs: x.jobs || {}, audio_ready: Object.keys(x.audio || {}) };
  if (!it.received_at) it.received_at = it.captured_at || new Date().toISOString();
  if (!it.enrichment_status) it.enrichment_status = "pending";
  if (it.archived_at && !it.purge_at) it.purge_at = new Date(Date.parse(it.archived_at) + ARCHIVE_DAYS * 86400000).toISOString();
  return it;
}

function listen() {
  if (unsubscribe) unsubscribe();
  const q = query(collection(db, "items"), orderBy("received_at", "desc"), limit(1000));
  unsubscribe = onSnapshot(q, (snap) => {
    byId.clear();
    const items = [], archived = [];
    snap.forEach((d) => { const it = shape(d); byId.set(it.id, it); (it.archived_at ? archived : items).push(it); });
    archived.sort((a, b) => (a.archived_at < b.archived_at ? 1 : -1));
    waiters.forEach((w) => w());
    handlers.onItems(items, archived);
    handlers.onState({ signedIn: true, error: null, offline: snap.metadata.fromCache });
  }, (err) => {
    handlers.onState({ signedIn: !!auth.currentUser, error: err.code === "permission-denied" ? "This sign-in may not read the words." : err.message });
  });
}

/** Connect. onItems(items, archived) is called on every change; onState({signedIn, error, offline}) on sign-in changes. */
export async function start(h) {
  handlers = { ...handlers, ...h };
  const app = initializeApp(await loadConfig());
  auth = getAuth(app);
  try { db = initializeFirestore(app, { localCache: persistentLocalCache({ tabManager: persistentMultipleTabManager() }) }); }
  catch (e) { db = getFirestore(app); }          // no IndexedDB here: works, without the offline copy
  storage = getStorage(app);
  if (LOCAL) {
    connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
    connectFirestoreEmulator(db, "127.0.0.1", 8080);
    connectStorageEmulator(storage, "127.0.0.1", 9199);
  }
  onAuthStateChanged(auth, (user) => {
    if (user) listen();
    else { if (unsubscribe) { unsubscribe(); unsubscribe = null; } byId.clear(); handlers.onState({ signedIn: false, error: null }); }
  });
}

/** Trade the shared token for a Firebase sign-in. Throws "unauthorized" when the token is wrong. */
export async function signIn(token) {
  if (auth.currentUser) return true;
  const r = await fetch("/signin", { method: "POST", headers: { Authorization: "Bearer " + token } });
  if (r.status === 401) throw new Error("unauthorized");
  if (!r.ok) throw new Error((await r.json().catch(() => ({}))).error || "Sign-in answered " + r.status);
  await signInWithCustomToken(auth, (await r.json()).token);
  return true;
}

export function signOutNow() { return signOut(auth); }

const item = (id) => doc(db, "items", id);
// Writes are shown at once and sent when online, so nothing waits for them; a refusal is reported.
const send = (p) => { p.catch((e) => handlers.onState({ signedIn: !!auth.currentUser, error: e.message })); };

function waitFor(id, test, ms) {
  return new Promise((resolve, reject) => {
    const check = () => { const v = test(byId.get(id)); if (v) { done(); resolve(v); } };
    const timer = setTimeout(() => { done(); reject(new Error("timeout")); }, ms);
    const done = () => { clearTimeout(timer); waiters.delete(check); };
    waiters.add(check);
    check();
  });
}

export const actions = {
  /** A word typed by hand. The translation follows by itself. */
  async add(fields) {
    const text = String(fields.text || "").replace(/\s+/g, " ").trim();
    if (!text) throw new Error("missing text");
    const now = new Date().toISOString();
    const id = crypto.randomUUID();
    const pick = (k) => (fields[k] == null || fields[k] === "" ? null : String(fields[k]));
    send(setDoc(item(id), {
      text, context: pick("context"), paragraph: pick("paragraph"), source_url: pick("source_url"), source_title: pick("source_title"),
      source_app: pick("source_app"), device: pick("device"), lang: pick("lang") || "en",
      captured_at: pick("captured_at") || now, received_at: now,
      enrichment: null, enrichment_status: "pending", enrichment_error: null, deep: null, deep_status: null, deep_error: null,
      audio: {}, jobs: {}, next_job_at: null, archived_at: null, purge_at: null, request: null,
    }));
    return id;
  },
  async archive(id) { send(updateDoc(item(id), { archived_at: new Date().toISOString() })); return true; },
  async restore(id) { send(updateDoc(item(id), { archived_at: null })); return true; },
  async remove(id) { send(deleteDoc(item(id))); return true; },
  /** Translation and everything after it again. */
  async retry(id) { send(updateDoc(item(id), { request: "retry" })); return true; },
  /** Only the longer explanation again. */
  async deep(id) { send(updateDoc(item(id), { request: "deep" })); return true; },
  /** A link to one recording (word | explanation | examples | dialogue | notes). One not made yet is recorded first. */
  async audioUrl(id, part) {
    let path = byId.get(id)?.audio?.[part];
    if (!path) {
      await updateDoc(item(id), { request: "audio:" + part });
      path = await waitFor(id, (it) => it?.audio?.[part], 90000);
    }
    return getDownloadURL(ref(storage, path));
  },
};
