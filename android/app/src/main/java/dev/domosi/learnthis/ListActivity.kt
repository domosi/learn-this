package dev.domosi.learnthis

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Typeface
import android.os.Bundle
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.text.format.DateFormat
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.BaseAdapter
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.TextView
import java.util.Date

/**
 * Every word, newest first, with a search box. A row shows how often and when the word was played.
 * Tap a word to play it (the playlist continues from there); hold it for "not needed next time"
 * its listening history, and deleting it.
 */
class ListActivity : Activity() {
    private lateinit var title: TextView
    private lateinit var search: EditText
    private var shown: List<Word> = emptyList()
    private val adapter = Rows()
    private val redraw = { refresh() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Progress.load(this)

        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(8), dp(12), 0)
        }
        bar.addView(Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            text = "‹ Back"
            minWidth = 0; minimumWidth = 0
            setOnClickListener { finish() }
        })
        title = TextView(this).apply { setTextSize(TypedValue.COMPLEX_UNIT_SP, 20f); setPadding(dp(8), 0, 0, 0) }
        bar.addView(title, LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
        root.addView(bar)

        search = EditText(this).apply {
            hint = "Search in English or Hungarian"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            setSingleLine()
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) { refresh() }
            })
        }
        root.addView(search, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { leftMargin = dp(16); rightMargin = dp(16) })
        root.addView(TextView(this).apply {
            text = "Tap a word to play it, tap again to stop. Hold it for more."
            setTextColor(GREY)
            setPadding(dp(20), 0, dp(20), dp(6))
        })

        val list = ListView(this).apply {
            adapter = this@ListActivity.adapter
            setOnItemClickListener { _, _, pos, _ ->
                val w = shown[pos]
                if (Player.isOn(w.id)) Player.stop()            // a second tap stops it
                else { Progress.setCurrent(w); Player.play(this@ListActivity, w, chain = true) }
            }
            setOnItemLongClickListener { _, _, pos, _ -> more(shown[pos]); true }
        }
        root.addView(list, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))

        setContentFitted(root)
    }

    override fun onStart() {
        super.onStart()
        Events.add(redraw)
        Words.start(this)
        refresh()
    }

    override fun onStop() {
        Events.remove(redraw)
        super.onStop()
    }

    private fun refresh() {
        val all = Words.items
        val q = fold(search.text.toString().trim())
        shown = if (q.isEmpty()) all else all.filter { it.searchText.contains(q) }
        val skipped = all.count { Progress.skipped(it.id) }
        title.text = buildString {
            append(if (q.isEmpty()) "${all.size} words" else "${shown.size} of ${all.size} words")
            if (skipped > 0) append(" · $skipped not needed")
        }
        adapter.notifyDataSetChanged()
    }

    private fun more(w: Word) {
        val skip = Progress.skipped(w.id)
        val choices = arrayOf("Play", if (skip) "Needed again: back into the playlist" else "Not needed next time", "Listening history", "Delete")
        AlertDialog.Builder(this).setTitle(w.text).setItems(choices) { _, which ->
            when (which) {
                0 -> { Progress.setCurrent(w); Player.play(this, w, chain = true) }
                1 -> { Progress.setSkip(w.id, !skip); refresh() }
                2 -> history(w)
                3 -> confirmDelete(w)
            }
        }.show()
    }

    private fun history(w: Word) {
        val s = Progress.stat(w.id)
        val times = s?.times.orEmpty()
        val text = if (times.isEmpty()) "Not listened yet." else buildString {
            append("Listened ${s!!.count} ${if (s.count == 1) "time" else "times"}:\n\n")
            times.asReversed().forEach { append(DateFormat.format("EEE d MMM yyyy, HH:mm", Date(it))).append('\n') }
        }
        AlertDialog.Builder(this).setTitle(w.text).setMessage(text).setPositiveButton("Close", null).show()
    }

    private inner class Rows : BaseAdapter() {
        override fun getCount() = shown.size
        override fun getItem(position: Int) = shown[position]
        override fun getItemId(position: Int) = position.toLong()

        override fun getView(position: Int, convertView: View?, parent: ViewGroup?): View {
            val row = (convertView as? LinearLayout) ?: LinearLayout(this@ListActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(20), dp(10), dp(20), dp(10))
                addView(TextView(context).apply { setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f) })
                addView(TextView(context).apply { setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f) })
                addView(TextView(context).apply { setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f); setPadding(0, dp(2), 0, 0) })
            }
            val w = shown[position]
            val skip = Progress.skipped(w.id)
            val current = w.id == Progress.currentId
            val english = row.getChildAt(0) as TextView
            val hungarian = row.getChildAt(1) as TextView
            val note = row.getChildAt(2) as TextView
            english.text = w.text
            english.setTypeface(null, if (current) Typeface.BOLD else Typeface.NORMAL)
            english.setTextColor(if (skip) 0xFF9A9A9A.toInt() else 0xFF111111.toInt())
            hungarian.text = w.translation.ifEmpty { if (w.status == "pending") "translating…" else "" }
            hungarian.visibility = if (hungarian.text.isEmpty()) View.GONE else View.VISIBLE
            hungarian.setTextColor(if (skip) 0xFF9A9A9A.toInt() else BLUE)
            note.text = buildString {
                if (w.id == Player.playingId) append("Playing · ") else if (w.id == Player.loadingId) append("Loading · ") else if (current) append("You are here · ")
                if (skip) append("Not needed · ")
                append(listenedText(Progress.stat(w.id)))
            }
            note.setTextColor(GREY)
            row.setBackgroundColor(if (current) 0x141565C0 else 0)
            return row
        }
    }
}
