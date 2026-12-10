package dev.domosi.learnthis

import android.app.Activity
import android.content.ClipboardManager
import android.content.Intent
import android.os.Bundle
import android.text.InputType
import android.view.Gravity
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast

/**
 * Small "Add a word" box, opened from the Quick Settings tile (and the app's own screen).
 * For words that are not on screen. A short copied word or phrase is already filled in.
 */
class AddWordActivity : Activity() {
    private lateinit var field: EditText
    private var clipboardChecked = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!Prefs.isConfigured(this)) {
            Toast.makeText(this, "Set API URL and token first", Toast.LENGTH_SHORT).show()
            startActivity(Intent(this, SettingsActivity::class.java))
            finish(); return
        }
        setTitle(R.string.add_title)
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)

        val pad = (20 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad / 2, pad, pad / 2) }
        field = EditText(this).apply {
            hint = "Word or phrase"
            inputType = InputType.TYPE_CLASS_TEXT
            imeOptions = EditorInfo.IME_ACTION_DONE
            setSingleLine()
            setOnEditorActionListener { _, id, _ -> if (id == EditorInfo.IME_ACTION_DONE) { add(); true } else false }
        }
        root.addView(field)
        root.addView(TextView(this).apply { text = "Sent to your Learn this collection." })
        val buttons = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.END }
        buttons.addView(Button(this, null, android.R.attr.borderlessButtonStyle).apply { text = "Cancel"; setOnClickListener { finish() } })
        buttons.addView(Button(this, null, android.R.attr.borderlessButtonStyle).apply { text = "Add"; setOnClickListener { add() } })
        root.addView(buttons)
        setContentView(root)
        field.requestFocus()
    }

    // The clipboard is readable only once this window has focus.
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || clipboardChecked) return
        clipboardChecked = true
        val clip = (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).primaryClip
        val text = clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()?.trim().orEmpty()
        if (field.text.isEmpty() && text.isNotEmpty() && text.length <= 80 && text.split(Regex("\\s+")).size <= 8) {
            field.setText(text)
            field.selectAll()                      // typing replaces it
        }
    }

    private fun add() {
        val text = field.text.toString().trim()
        if (text.isEmpty()) { field.error = "Type a word first"; return }
        ApiClient.sendWithToast(applicationContext, text, "Android:typed")
        finish()
    }
}
