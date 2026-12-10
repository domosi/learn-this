package dev.domosi.learnthis

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.Log
import android.util.TypedValue
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import kotlin.concurrent.thread

/** Settings: ingest API URL and token (the word list uses the same site and token). Built in code to keep the project tiny. */
class SettingsActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        applyExtras(intent)

        val pad = dp(20)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
        }

        root.addView(TextView(this).apply {
            text = "Settings"
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
        })
        root.addView(TextView(this).apply {
            text = "Select text in any app, tap ⋮ or “Learn this” in the selection toolbar, " +
                    "and it is sent to your collection. Share sheet works too."
            setPadding(0, dp(8), 0, dp(20))
        })

        root.addView(TextView(this).apply { text = "Ingest API URL" })
        val urlField = EditText(this).apply {
            hint = "https://PROJECT.web.app/ingest"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            setText(Prefs.apiUrl(this@SettingsActivity))
        }
        root.addView(urlField)

        root.addView(TextView(this).apply { text = "Token"; setPadding(0, dp(12), 0, 0) })
        val tokenField = EditText(this).apply {
            hint = "INGEST_TOKEN"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
            setText(Prefs.token(this@SettingsActivity))
        }
        root.addView(tokenField)

        val buttons = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; setPadding(0, dp(16), 0, 0) }
        buttons.addView(Button(this).apply {
            text = "Save"
            setOnClickListener {
                Prefs.save(this@SettingsActivity, urlField.text.toString(), tokenField.text.toString())
                toast("Saved")
            }
        })
        buttons.addView(Button(this).apply {
            text = "Send test"
            setOnClickListener {
                val url = urlField.text.toString().trim()
                val token = tokenField.text.toString().trim()
                Prefs.save(this@SettingsActivity, url, token)
                thread {
                    val msg = try {
                        ApiClient.ingest(url, token, "test from android settings", "Android:settings")
                        "OK, server accepted the test"
                    } catch (e: Exception) {
                        "Failed: ${e.message}"
                    }
                    Handler(Looper.getMainLooper()).post { toast(msg) }
                }
            }
        })
        root.addView(buttons)

        root.addView(TextView(this).apply {
            text = "For a word that is not on screen: add the “Learn this” tile to Quick Settings, or type it here."
            setPadding(0, dp(24), 0, dp(4))
        })
        val more = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        more.addView(Button(this).apply {
            text = "Type a word"
            setOnClickListener { startActivity(Intent(this@SettingsActivity, AddWordActivity::class.java)) }
        })
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            more.addView(Button(this).apply {
                text = "Add the tile"
                setOnClickListener {
                    getSystemService(android.app.StatusBarManager::class.java).requestAddTileService(
                        android.content.ComponentName(this@SettingsActivity, AddTileService::class.java),
                        "Learn this", android.graphics.drawable.Icon.createWithResource(this@SettingsActivity, R.drawable.ic_tile),
                        mainExecutor) { }
                }
            })
        }
        root.addView(more)

        setContentFitted(ScrollView(this).apply {
            addView(root, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        })
    }

    // singleTop: a second launch with extras lands here instead of in a new instance.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (applyExtras(intent)) recreate()
    }

    /** adb config:  am start -n .../.SettingsActivity --es api_url URL --es token T */
    private fun applyExtras(intent: Intent?): Boolean {
        val url = intent?.getStringExtra("api_url")
        val token = intent?.getStringExtra("token")
        Log.i("LearnThis", "settings intent extras: url=$url tokenSet=${!token.isNullOrBlank()}")
        if (url.isNullOrBlank() || token.isNullOrBlank()) return false
        Prefs.save(this, url, token)
        toast("Settings applied from intent")
        return true
    }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun toast(msg: String) = Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
}
