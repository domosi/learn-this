package dev.domosi.learnthis

import android.annotation.SuppressLint
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.JavascriptInterface
import android.webkit.WebView
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.Normalizer

/** One word or phrase of the collection, as much of it as this app shows. */
class Word(
    val id: String,
    val text: String,
    val translation: String,
    val status: String,
    val receivedAt: String,
    /** The recordings made so far: part (word, explanation, examples, dialogue, notes) -> Storage path. */
    val audio: Map<String, String>,
    /** What each recording says: part -> text (see [Script]). Present also for parts not recorded yet. */
    val scripts: Map<String, String>,
) {
    /** Sort key of the playlist: capture time, oldest first. */
    val key: String get() = "$receivedAt|$id"
    val searchText: String by lazy { fold("$text $translation") }
}

/** Lower case without accents, so "kerites" finds "kerítés". */
fun fold(s: String): String =
    Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")

/** Screens register here and redraw when the words, the connection or the playback change. */
object Events {
    private val listeners = LinkedHashSet<() -> Unit>()
    fun add(l: () -> Unit) { listeners.add(l) }
    fun remove(l: () -> Unit) { listeners.remove(l) }
    fun fire() { listeners.toList().forEach { it() } }
}

/**
 * The word list, kept current by Firestore. Nothing polls.
 *
 * Like the Mac and iOS apps, this app has no Firebase SDK: a web view nobody sees runs the site's own
 * data layer (firebase/public/app.js), which signs in with the shared token and holds one live
 * Firestore listener. The page below is this app's counterpart of the site's bridge.html; it is loaded
 * with the site as its address, so it may import app.js and call /signin.
 * The last list is also kept in a file, so the app opens with words even without a connection.
 */
@SuppressLint("StaticFieldLeak", "SetJavaScriptEnabled")
object Words {
    private const val TAG = "LearnThis"
    private const val PAGE = """<!doctype html><html><head><meta charset="utf-8"></head><body><script type="module">
const post = (m) => LTAndroid.post(JSON.stringify(m));
// The text of each recording, as firebase/functions/gemini.py (audio_script) builds it.
const scripts = (it) => {
  const e = it.enrichment || {}, d = it.deep || {}, w = it.text, s = {};
  const ctx = (it.context || "").trim();
  s.word = w + ".\n\n" + w + "." + (ctx ? "\n\n" + ctx.slice(0, 300) : "");
  let m = d.meaning || e.explanation;
  if (m) {
    for (const o of d.other_meanings || []) m += "\n\nIt can also mean: " + o.meaning + " For example: " + o.example;
    s.explanation = m;
  }
  if ((d.examples || []).length) s.examples = d.examples.map((x) => x.sentence + "\n" + x.explanation).join("\n\n");
  else if ((e.examples || []).length) s.examples = e.examples.join("\n\n");
  const lines = (d.dialogue || []).filter((l) => l.text);
  if (lines.length) s.dialogue = lines.map((l) => l.speaker + ":\t" + l.text).join("\n");   // the name is shown, not spoken
  const chunks = [];
  if ((d.collocations || []).length) chunks.push("Word partners.\n" + d.collocations.join(".\n") + ".");
  if ((d.similar_words || []).length) chunks.push("Similar words.\n" + d.similar_words.map((x) => x.word + ". " + x.difference).join("\n"));
  if ((d.common_mistakes || "").trim()) chunks.push("Watch out.\n" + d.common_mistakes.trim());
  if (chunks.length) s.notes = chunks.join("\n\n");
  return s;
};
const slim = (it) => ({ id: it.id, text: it.text, translation: (it.enrichment && it.enrichment.translation) || "",
  status: it.enrichment_status, received_at: String(it.received_at), audio: it.audio || {}, scripts: scripts(it) });
try {
  const { start, signIn, actions } = await import(location.origin + "/app.js");
  const calls = { signIn: (a) => signIn(a.token), audioUrl: (a) => actions.audioUrl(a.id, a.part),
    archive: (a) => actions.archive(a.id) };
  window.LT = { call(id, name, args) {
    Promise.resolve().then(() => calls[name](args || {}))
      .then((value) => post({ type: "result", id, ok: true, value: value == null ? null : value }),
            (e) => post({ type: "result", id, ok: false, error: String((e && e.message) || e) }));
  } };
  await start({
    onItems: (items) => post({ type: "items", items: items.map(slim) }),
    onState: (s) => post({ type: "state", ...s }),
  });
} catch (e) {
  post({ type: "state", signedIn: false, error: String((e && e.message) || e), fatal: true });
}
</script></body></html>"""

    /** Current words, newest first (archived ones are not here). */
    var items: List<Word> = emptyList(); private set
    var signedIn = false; private set
    var offline = false; private set
    var error: String? = null; private set
    val connecting: Boolean get() = web != null && !signedIn && error == null

    private lateinit var app: Context
    private val main = Handler(Looper.getMainLooper())
    private var started = false
    private var web: WebView? = null
    private var generation = 0
    private var site = ""
    private var token = ""
    private var failed = false
    private var triedSignIn = false
    private var nextCall = 1
    private val pending = HashMap<Int, (String?, String?) -> Unit>()

    /** The Firebase site's address, from the ingest address in the settings. */
    fun siteOf(apiUrl: String) = apiUrl.trim().trimEnd('/').removeSuffix("/ingest").trimEnd('/')

    /** Call from every screen's onStart: connects once, and again after a failure or changed settings. */
    fun start(ctx: Context) {
        if (!started) {
            started = true
            app = ctx.applicationContext
            loadSaved()
            // back online after a failed start: connect again (told by the system, not polled)
            app.getSystemService(ConnectivityManager::class.java)?.registerDefaultNetworkCallback(
                object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) { main.post { if (failed) connect() } }
                })
        }
        connect()
    }

    private fun connect() {
        val s = siteOf(Prefs.apiUrl(app))
        val t = Prefs.token(app)
        if (web != null && !failed && s == site && t == token) return
        close()
        if (s != site && site.isNotEmpty()) { items = emptyList(); savedFile().delete() }   // another collection
        site = s; token = t
        if (!s.startsWith("http") || t.isBlank()) { Events.fire(); return }
        val gen = generation
        web = WebView(app).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            addJavascriptInterface(object {
                @JavascriptInterface
                fun post(text: String) { main.post { if (gen == generation) receive(text) } }
            }, "LTAndroid")
            loadDataWithBaseURL("$s/android-bridge", PAGE, "text/html", "utf-8", null)
        }
        Events.fire()
    }

    private fun close() {
        generation++
        web?.destroy(); web = null
        failed = false; triedSignIn = false; signedIn = false; offline = false; error = null
        pending.values.toList().also { pending.clear() }.forEach { it(null, "Not connected") }
    }

    private fun receive(text: String) {
        val m = try { JSONObject(text) } catch (e: Exception) { return }
        when (m.optString("type")) {
            "items" -> {
                val arr = m.optJSONArray("items") ?: return
                items = parse(arr)
                try { savedFile().writeText(JSONObject().put("site", site).put("items", arr).toString()) } catch (e: Exception) { Log.w(TAG, "saving the list failed", e) }
                Events.fire()
            }
            "state" -> {
                val nowSignedIn = m.optBoolean("signedIn")
                val err = if (m.isNull("error")) null else m.optString("error")
                if (m.optBoolean("fatal")) {
                    failed = true; signedIn = false
                    error = if (err != null && err.contains("import", true)) "Cannot reach $site, or it is not a Learn this Firebase site" else err
                    Log.w(TAG, "bridge failed: $err")
                } else if (!nowSignedIn && !triedSignIn) {          // first contact: trade the token for a sign-in
                    triedSignIn = true
                    call("signIn", JSONObject().put("token", token)) { _, e ->
                        if (e != null) { error = if (e == "unauthorized") "The server refused the token" else e; Events.fire() }
                    }
                } else {
                    signedIn = nowSignedIn; error = err; offline = m.optBoolean("offline")
                }
                Events.fire()
            }
            "result" -> pending.remove(m.optInt("id"))?.let { done ->
                if (m.optBoolean("ok")) done(if (m.isNull("value")) null else m.optString("value"), null)
                else done(null, m.optString("error", "failed"))
            }
        }
    }

    private fun call(name: String, args: JSONObject, done: (value: String?, error: String?) -> Unit) {
        val w = web ?: return done(null, "Not connected")
        val id = nextCall++
        pending[id] = done
        w.evaluateJavascript("window.LT ? (LT.call($id, '$name', $args), 1) : 0") { r ->
            if (r != "1") pending.remove(id)?.invoke(null, "Not connected")
        }
    }

    /** A link to one recording of the word; one not made yet is recorded first (that can take a while). */
    fun audioUrl(id: String, part: String, done: (url: String?, error: String?) -> Unit) {
        if (!signedIn) return done(null, "Not connected")
        call("audioUrl", JSONObject().put("id", id).put("part", part), done)
    }

    /**
     * Delete a word: it moves to the archive, where the server removes it for good 30 days later
     * (until then the web panel and the Mac app can bring it back). It leaves this list at once,
     * also without a connection; the change is sent when the phone is online again.
     */
    fun delete(id: String, done: (error: String?) -> Unit) {
        if (!signedIn) return done("Not connected, so the word cannot be deleted now")
        call("archive", JSONObject().put("id", id)) { _, e -> done(e) }
    }

    private fun parse(arr: JSONArray): List<Word> = (0 until arr.length()).mapNotNull { i ->
        val o = arr.optJSONObject(i) ?: return@mapNotNull null
        fun texts(name: String): Map<String, String> =
            o.optJSONObject(name)?.let { m -> m.keys().asSequence().associateWith { m.optString(it) } } ?: emptyMap()
        Word(o.optString("id"), o.optString("text"), o.optString("translation"), o.optString("status"),
            o.optString("received_at"), texts("audio"), texts("scripts"))
    }

    private fun savedFile() = File(app.filesDir, "words.json")

    private fun loadSaved() {
        try {
            val o = JSONObject(savedFile().takeIf { it.exists() }?.readText() ?: return)
            site = o.optString("site")
            items = parse(o.getJSONArray("items"))
        } catch (e: Exception) { Log.w(TAG, "reading the saved list failed", e) }
    }
}
