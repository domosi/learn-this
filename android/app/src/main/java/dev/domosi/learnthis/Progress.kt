package dev.domosi.learnthis

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * What this phone remembers about listening: where the playlist stands, how often and when each
 * word was played, and which words are marked "not needed next time". Kept in one small file on
 * the device (files/progress.json); it is not sent to the server.
 */
object Progress {
    class Stat(var count: Int = 0, val times: ArrayList<Long> = ArrayList(), var skip: Boolean = false) {
        val last: Long? get() = times.lastOrNull()
    }

    private const val KEEP_TIMES = 500
    private var file: File? = null
    private val stats = HashMap<String, Stat>()
    /** The word played last: the playlist continues after it. */
    var currentId: String? = null; private set
    private var currentKey: String? = null

    fun load(ctx: Context) {
        if (file != null) return
        val f = File(ctx.applicationContext.filesDir, "progress.json").also { file = it }
        if (!f.exists()) return
        try {
            val o = JSONObject(f.readText())
            currentId = o.optString("current_id").ifEmpty { null }
            currentKey = o.optString("current_key").ifEmpty { null }
            val words = o.optJSONObject("words") ?: return
            for (id in words.keys()) {
                val w = words.getJSONObject(id)
                val t = w.optJSONArray("times") ?: JSONArray()
                stats[id] = Stat(w.optInt("count"), ArrayList((0 until t.length()).map { t.getLong(it) }), w.optBoolean("skip"))
            }
        } catch (e: Exception) { Log.w("LearnThis", "reading progress failed", e) }
    }

    private fun save() {
        val f = file ?: return
        val words = JSONObject()
        for ((id, s) in stats) words.put(id, JSONObject().put("count", s.count).put("times", JSONArray(s.times)).put("skip", s.skip))
        val o = JSONObject().put("current_id", currentId ?: "").put("current_key", currentKey ?: "").put("words", words)
        try {
            val tmp = File(f.path + ".tmp")
            tmp.writeText(o.toString())
            tmp.renameTo(f)
        } catch (e: Exception) { Log.w("LearnThis", "saving progress failed", e) }
    }

    fun stat(id: String): Stat? = stats[id]
    fun skipped(id: String) = stats[id]?.skip == true

    /** One more listen, now. */
    fun listened(id: String) {
        val s = stats.getOrPut(id) { Stat() }
        s.count++
        s.times.add(System.currentTimeMillis())
        while (s.times.size > KEEP_TIMES) s.times.removeAt(0)
        save()
    }

    fun setSkip(id: String, skip: Boolean) {
        stats.getOrPut(id) { Stat() }.skip = skip
        save()
    }

    fun setCurrent(w: Word) {
        currentId = w.id; currentKey = w.key
        save()
    }

    /** The words to play, in the order they were collected; "not needed" ones are left out. */
    fun playlist(items: List<Word>): List<Word> = items.filter { !skipped(it.id) }.sortedBy { it.key }

    fun current(items: List<Word>): Word? = currentId?.let { id -> items.firstOrNull { it.id == id } }

    /**
     * The word after the current one; after the last, the first again. The place is remembered by
     * capture time, so it survives the current word being removed, and new words (always the latest)
     * join at the end of the round in progress.
     */
    fun next(items: List<Word>): Word? {
        val list = playlist(items)
        val key = currentKey ?: return list.firstOrNull()
        return list.firstOrNull { it.key > key } ?: list.firstOrNull()
    }
}
