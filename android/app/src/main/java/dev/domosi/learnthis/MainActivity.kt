package dev.domosi.learnthis

import android.app.Activity
import android.content.Intent
import android.graphics.Typeface
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.view.WindowManager
import android.widget.PopupMenu
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast

/**
 * The main screen: one big play button. Each press moves to the next word of the playlist, plays
 * it and shows it large in English and Hungarian. While it plays the button is an oval: the left
 * half pauses and resumes, the right half stops. The menu under
 * the button chooses one word or the whole list, with or without the explanations.
 * The place in the list is remembered.
 */
class MainActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var english: TextView
    private lateinit var hungarian: TextView
    private lateinit var info: TextView
    private lateinit var caption: TextView
    private lateinit var play: PlayButton
    private lateinit var again: Button
    private lateinit var delete: Button
    private lateinit var notNeeded: Button
    private lateinit var options: Button
    private lateinit var place: TextView
    private val redraw = { render() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Progress.load(this)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(8), dp(20), dp(16))
        }

        val bar = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL }
        bar.addView(TextView(this).apply {
            text = "Learn this"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
        }, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
        bar.addView(flat("List") { startActivity(Intent(this, ListActivity::class.java)) })
        bar.addView(flat("Add") { startActivity(Intent(this, AddWordActivity::class.java)) })
        bar.addView(flat("Settings") { startActivity(Intent(this, SettingsActivity::class.java)) })
        root.addView(bar)

        status = TextView(this).apply { setTextColor(GREY) }
        root.addView(status)

        // the word, large
        val words = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER }
        english = TextView(this).apply {
            gravity = Gravity.CENTER
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(0xFF111111.toInt())
        }
        hungarian = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextColor(BLUE)
            setPadding(0, dp(14), 0, 0)
        }
        info = TextView(this).apply { gravity = Gravity.CENTER; setTextColor(GREY); setPadding(0, dp(18), 0, 0) }
        words.addView(english, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        words.addView(hungarian, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        words.addView(info, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        // the sentence being said, with the word of the moment highlighted
        caption = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f)
            setTextColor(0xFF111111.toInt())
            setLineSpacing(dp(3).toFloat(), 1f)
            minLines = 3; maxLines = 6
            setPadding(0, dp(18), 0, 0)
        }
        words.addView(caption, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        root.addView(words, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))

        play = PlayButton(this).apply {
            onPlay = { playNext() }
            onPauseResume = { if (Player.paused) Player.resume() else Player.pause() }
            onStop = { Player.stop() }
        }
        root.addView(play, LinearLayout.LayoutParams(dp(312), dp(176)).apply { gravity = Gravity.CENTER_HORIZONTAL })

        // what the play button does: one word or the whole list, with or without the explanations
        options = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            isAllCaps = false
            setTextColor(BLUE)
            setOnClickListener { showOptions() }
        }
        root.addView(options, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { gravity = Gravity.CENTER_HORIZONTAL })

        place = TextView(this).apply { gravity = Gravity.CENTER; setTextColor(GREY); setPadding(0, 0, 0, dp(6)) }
        root.addView(place, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))

        val below = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER }
        again = Button(this).apply {
            text = "Again"
            setOnClickListener { Progress.current(Words.items)?.let { Player.play(this@MainActivity, it, chain = false) } }
        }
        // "not needed next time": pressed again, the word is back in the playlist
        notNeeded = Button(this).apply {
            setOnClickListener {
                Progress.current(Words.items)?.let { Progress.setSkip(it.id, !Progress.skipped(it.id)) }
                render()
            }
        }
        delete = Button(this).apply {
            text = "Delete"
            setOnClickListener { Progress.current(Words.items)?.let { confirmDelete(it) } }
        }
        below.addView(notNeeded)
        below.addView(again, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { leftMargin = dp(8) })
        below.addView(delete, LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { leftMargin = dp(8) })
        root.addView(below, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))

        setContentFitted(root)
    }

    override fun onStart() {
        super.onStart()
        Events.add(redraw)
        Player.onCaption = { showCaption() }
        Words.start(this)
        render()
        showCaption()
    }

    override fun onStop() {
        Player.onCaption = null
        Events.remove(redraw)
        super.onStop()
    }

    private fun playNext() {
        if (!Prefs.isConfigured(this)) { startActivity(Intent(this, SettingsActivity::class.java)); return }
        if (!Player.playNext(this)) {
            val msg = if (Words.items.isEmpty()) "No words yet" else "Every word is marked not needed. Change that in the list."
            Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
        }
    }

    private fun showOptions() {
        val all = Prefs.playAll(this)
        val full = Prefs.playFull(this)
        PopupMenu(this, options).apply {
            menu.add(1, 1, 0, "Play one word").isChecked = !all
            menu.add(1, 2, 1, "Play all, one by one").isChecked = all
            menu.setGroupCheckable(1, true, true)
            menu.add(2, 3, 2, "Word + Hungarian").isChecked = !full
            menu.add(2, 4, 3, "Word + Hungarian + explanations").isChecked = full
            menu.setGroupCheckable(2, true, true)
            setOnMenuItemClickListener { item ->
                when (item.itemId) {
                    1 -> Prefs.setPlayAll(this@MainActivity, false)
                    2 -> Prefs.setPlayAll(this@MainActivity, true)
                    3 -> Prefs.setPlayFull(this@MainActivity, false)
                    4 -> Prefs.setPlayFull(this@MainActivity, true)
                }
                render()
                true
            }
        }.show()
    }

    private fun showCaption() {
        val c = Player.caption
        if (c == null) { caption.text = ""; return }
        caption.text = SpannableString(c.text).apply {
            if (c.to > c.from) setSpan(BackgroundColorSpan(0xFFFFD54F.toInt()), c.from, c.to, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
    }

    private fun render() {
        val items = Words.items
        val cur = Progress.current(items)
        status.text = when {
            !Prefs.isConfigured(this) -> "Not set up yet: open Settings and enter the server address and token."
            Words.error != null -> Words.error
            Words.connecting -> "Connecting…"
            Words.offline -> "Offline: showing the saved copy."
            else -> ""
        }
        status.visibility = if (status.text.isEmpty()) View.INVISIBLE else View.VISIBLE

        if (cur == null) {
            show(english, if (items.isEmpty()) "No words yet" else "Press play", 34f)
            show(hungarian, "", 28f)
            info.text = if (items.isEmpty()) "" else "${items.size} words in your collection"
        } else {
            show(english, cur.text, sizeFor(cur.text, 44f))
            val hu = cur.translation.ifEmpty { if (cur.status == "pending") "translating…" else "" }
            show(hungarian, hu, sizeFor(hu, 34f))
            info.text = listenedText(Progress.stat(cur.id))
        }

        play.active = Player.active
        play.paused = Player.paused
        play.loading = Player.loadingId != null
        options.text = (if (Prefs.playAll(this)) "All, one by one" else "One word") + " · " +
                (if (Prefs.playFull(this)) "with explanations" else "word + Hungarian") + "  ▾"
        // the screen stays on while something plays, so "play all" is not cut off by the phone going to sleep
        if (Player.active) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        again.isEnabled = cur != null
        delete.isEnabled = cur != null
        notNeeded.isEnabled = cur != null
        notNeeded.text = if (cur != null && Progress.skipped(cur.id)) "✓ Not needed" else "Not needed"

        val list = Progress.playlist(items)
        val skipped = items.size - list.size
        val at = cur?.let { c -> list.indexOfFirst { it.id == c.id } } ?: -1
        place.text = buildString {
            if (at >= 0) append("${at + 1} of ${list.size}") else if (list.isNotEmpty()) append("${list.size} in the playlist")
            if (skipped > 0) append(if (isEmpty()) "$skipped not needed" else " · $skipped not needed")
        }
    }

    private fun show(v: TextView, text: String, sp: Float) {
        v.text = text
        v.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
    }

    // long phrases get smaller letters so they still fit
    private fun sizeFor(text: String, big: Float) = when {
        text.length <= 16 -> big
        text.length <= 40 -> big * 0.75f
        else -> big * 0.55f
    }

    private fun flat(label: String, action: () -> Unit) =
        Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            text = label
            minWidth = 0; minimumWidth = 0
            setPadding(dp(10), 0, dp(10), 0)
            setOnClickListener { action() }
        }
}
