package dev.domosi.learnthis

import android.content.Context
import android.media.MediaPlayer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import kotlin.concurrent.thread

/**
 * Plays a word as a sequence of sounds:
 *   1. the word's recording (English, made by the server),
 *   2. its Hungarian translation, said by the phone's own Hungarian voice (the server has no
 *      Hungarian recordings),
 *   3. with "explanations" switched on: the recordings of the explanation, the examples, the
 *      dialogue and the notes, as far as the server has made them.
 * With "play all" switched on, the next word of the playlist follows by itself, to the end of the list.
 *
 * A recording is downloaded once and kept on the phone (files/audio), so it plays again without a
 * connection. When the word's recording cannot be had, the phone's English voice says the word.
 * Every word whose playback started is counted in [Progress].
 *
 * While something sounds, [caption] holds the sentence being said and the word to highlight: exact for
 * the phone's own voice, estimated for the recordings (see [Script]).
 */
object Player {
    private const val TAG = "LearnThis"
    private val EXTRA_PARTS = listOf("explanation", "examples", "dialogue", "notes")
    private val HUNGARIAN = Locale("hu", "HU")

    /** The word being fetched before its first sound, and the word sounding now. */
    var loadingId: String? = null; private set
    var playingId: String? = null; private set
    val active: Boolean get() = loadingId != null || playingId != null
    fun isOn(id: String) = loadingId == id || playingId == id

    /** The sentence being said; null when nothing with a text sounds. [onCaption] is told of every change. */
    var caption: Caption? = null; private set
    var onCaption: (() -> Unit)? = null

    private val main = Handler(Looper.getMainLooper())
    private var ticket = 0
    private var mp: MediaPlayer? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var ttsFailed = false

    /** Held by [pause]: the sound stops where it is until [resume]. */
    var paused = false; private set
    private var resumeAction: (() -> Unit)? = null     // what to do on resume when no recording is waiting half-played
    private var redo: (() -> Unit)? = null             // says the text of the moment again (the phone's voice cannot pause)
    private var speakGen = 0

    /** Move to the next word of the playlist and play it. False when there is nothing to play. */
    fun playNext(ctx: Context): Boolean {
        val next = Progress.next(Words.items) ?: return false
        Progress.setCurrent(next)
        play(ctx, next, chain = true)
        return true
    }

    /** Play one word. With [chain], and "play all" switched on, the playlist goes on after it. */
    fun play(ctx: Context, w: Word, chain: Boolean) {
        val app = ctx.applicationContext
        stop()
        val mine = ticket
        loadingId = w.id
        Events.fire()

        val steps = ArrayList<(done: () -> Unit) -> Unit>()
        steps.add { done -> recording(app, w, "word", mine, done) { speak(app, w.text, Locale.US, mine, { sounding(w, mine) }, done) } }
        if (w.translation.isNotBlank()) steps.add { done -> speak(app, w.translation, HUNGARIAN, mine, { sounding(w, mine) }, done) }
        if (Prefs.playFull(app)) for (part in EXTRA_PARTS) if (w.audio.containsKey(part)) {
            steps.add { done -> recording(app, w, part, mine, done) { done() } }
        }

        fun run(i: Int) {
            if (mine != ticket) return
            if (paused) { resumeAction = { run(i) }; return }
            if (i < steps.size) { steps[i] { show(null); main.postDelayed({ run(i + 1) }, 350) }; return }
            // the word is over
            show(null)
            loadingId = null; playingId = null
            Events.fire()
            if (chain && Prefs.playAll(app)) main.postDelayed({
                if (mine != ticket) return@postDelayed
                val next = Progress.next(Words.items)
                val cur = Progress.current(Words.items)
                // stop at the end of the list instead of going round for ever
                if (next != null && (cur == null || next.key > cur.key)) { Progress.setCurrent(next); play(app, next, chain = true) }
            }, 600)
        }
        run(0)
    }

    fun stop() {
        ticket++
        mp?.let { try { it.stop() } catch (e: Exception) { }; it.release() }
        mp = null
        speakGen++
        tts?.stop()
        paused = false; resumeAction = null; redo = null
        loadingId = null; playingId = null
        show(null)
        Events.fire()
    }

    /**
     * Hold the playback. A recording goes on from the same place on [resume]; a text said by the
     * phone's own voice is said again from its start, because that voice cannot be held.
     */
    fun pause() {
        if (!active || paused) return
        paused = true
        mp?.let { try { if (it.isPlaying) it.pause() } catch (e: Exception) { } }
        redo?.let { again -> speakGen++; tts?.stop(); resumeAction = again; redo = null }
        Events.fire()
    }

    fun resume() {
        if (!paused) return
        paused = false
        mp?.let { try { it.start() } catch (e: Exception) { } }
        val go = resumeAction
        resumeAction = null
        go?.invoke()
        Events.fire()
    }

    private fun show(c: Caption?) {
        if (c == null && caption == null) return
        caption = c
        onCaption?.invoke()
    }

    /** Keep [caption] at the word the recording has reached, for as long as this player is the one sounding. */
    private fun follow(player: MediaPlayer, script: Script, mine: Int) {
        val total = player.duration
        if (total <= 0) return
        var last = -1
        val tick = object : Runnable {
            override fun run() {
                if (mine != ticket || mp !== player) return
                val at = try { player.currentPosition } catch (e: Exception) { return }
                val i = script.indexAt(at.toFloat() / total)
                if (i != last) { last = i; show(script.caption(i)) }
                main.postDelayed(this, 60)
            }
        }
        tick.run()
    }

    // the first sound of a word: it counts as listened from here
    private fun sounding(w: Word, mine: Int) {
        if (mine != ticket || playingId == w.id) return
        loadingId = null; playingId = w.id
        Progress.listened(w.id)
        Events.fire()
    }

    /** Play one recording of the word, fetching it first when it is not on the phone yet. */
    private fun recording(app: Context, w: Word, part: String, mine: Int, done: () -> Unit, missing: () -> Unit) {
        val saved = w.audio[part]?.let { fileFor(app, it) }
        if (saved != null && saved.exists()) { playFile(w, part, saved, mine, done, missing); return }
        Words.audioUrl(w.id, part) { url, err ->
            if (mine != ticket) return@audioUrl
            if (url == null) { Log.i(TAG, "no $part recording for ${w.text}: $err"); missing(); return@audioUrl }
            thread {
                val file = try { download(app, url) } catch (e: Exception) { Log.w(TAG, "download failed", e); null }
                main.post {
                    if (mine != ticket) return@post
                    if (file != null) playFile(w, part, file, mine, done, missing) else missing()
                }
            }
        }
    }

    private fun playFile(w: Word, part: String, file: File, mine: Int, done: () -> Unit, missing: () -> Unit) {
        try {
            mp?.release()
            val player = MediaPlayer()
            mp = player
            player.setDataSource(file.path)
            player.setOnCompletionListener {
                if (mp === player) { player.release(); mp = null }
                if (mine == ticket) done()
            }
            player.prepare()
            player.start()
            if (paused) player.pause()                 // paused while it was being fetched: wait for resume
            sounding(w, mine)
            w.scripts[part]?.let { follow(player, Script(it), mine) }
        } catch (e: Exception) {
            Log.w(TAG, "cannot play ${file.name}", e)
            file.delete()
            mp?.release(); mp = null
            missing()
        }
    }

    /** Say a text with the phone's own voice; a language the phone has no voice for is passed over. */
    private fun speak(app: Context, text: String, locale: Locale, mine: Int, started: () -> Unit, done: () -> Unit) {
        val say = say@{
            if (mine != ticket) return@say
            val again = { speak(app, text, locale, mine, started, done) }
            if (paused) { resumeAction = again; return@say }
            val gen = ++speakGen
            val engine = tts
            if (engine == null || engine.setLanguage(locale) < TextToSpeech.LANG_AVAILABLE) {
                Log.i(TAG, "no ${locale.displayLanguage} voice on this phone")
                done(); return@say
            }
            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(id: String?) {}
                // the voice reports each word as it says it
                override fun onRangeStart(id: String?, start: Int, end: Int, frame: Int) {
                    main.post { if (mine == ticket && gen == speakGen && end <= text.length) show(Caption(text, start, end)) }
                }
                override fun onDone(id: String?) { main.post { if (mine == ticket && gen == speakGen) { redo = null; done() } } }
                @Deprecated("Deprecated in Java")
                override fun onError(id: String?) { main.post { if (mine == ticket && gen == speakGen) { redo = null; done() } } }
            })
            engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "lt$mine")
            redo = again
            show(Caption(text, 0, 0))
            started()
        }
        when {
            ttsReady -> say()
            ttsFailed -> done()
            else -> tts = TextToSpeech(app) { status ->
                main.post {
                    if (status == TextToSpeech.SUCCESS) { ttsReady = true; say() }
                    else { ttsFailed = true; tts = null; if (mine == ticket) done() }
                }
            }
        }
    }

    // "audio/<id>/word-<hash>.m4a" -> files/audio/audio_<id>_word-<hash>.m4a
    private fun fileFor(app: Context, storagePath: String) =
        File(File(app.filesDir, "audio"), storagePath.replace(Regex("[^A-Za-z0-9.-]"), "_"))

    private fun download(app: Context, url: String): File {
        // the link ends in the recording's Storage path: …/o/audio%2F<id>%2Fword-<hash>.m4a?alt=media&token=…
        val path = Uri.parse(url).lastPathSegment ?: throw IllegalArgumentException("no path in the link")
        val file = fileFor(app, path)
        file.parentFile?.mkdirs()
        val conn = (URL(url).openConnection() as HttpURLConnection).apply { connectTimeout = 10_000; readTimeout = 20_000 }
        try {
            if (conn.responseCode !in 200..299) throw IllegalStateException("HTTP ${conn.responseCode}")
            val tmp = File(file.path + ".part")
            conn.inputStream.use { input -> tmp.outputStream().use { input.copyTo(it) } }
            // an earlier take of the same part of the same word is outdated now
            val prefix = file.name.substringBeforeLast("-") + "-"
            file.parentFile?.listFiles { f -> f.name.startsWith(prefix) && f != tmp }?.forEach { it.delete() }
            tmp.renameTo(file)
        } finally { conn.disconnect() }
        return file
    }
}
