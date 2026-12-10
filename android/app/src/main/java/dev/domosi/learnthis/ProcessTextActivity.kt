package dev.domosi.learnthis

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.widget.Toast
import kotlin.concurrent.thread

/**
 * Invisible activity behind the "Learn this" entry in the text-selection toolbar
 * (ACTION_PROCESS_TEXT) and in the Share sheet (ACTION_SEND). Posts the text to
 * the ingest API, shows a toast, and finishes.
 */
class ProcessTextActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val text = when (intent.action) {
            Intent.ACTION_PROCESS_TEXT -> intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
            Intent.ACTION_SEND -> intent.getStringExtra(Intent.EXTRA_TEXT)
            else -> null
        }?.trim()

        if (text.isNullOrEmpty()) {
            toast("Nothing selected")
            finish(); return
        }
        if (!Prefs.isConfigured(this)) {
            toast("Set API URL and token first")
            startActivity(Intent(this, SettingsActivity::class.java))
            finish(); return
        }

        // Which app the text came from (best effort; may be null on some devices).
        val sourceApp = callingActivity?.packageName ?: referrer?.host
        val apiUrl = Prefs.apiUrl(this)
        val token = Prefs.token(this)
        val appCtx = applicationContext

        thread {
            val msg = try {
                ApiClient.ingest(apiUrl, token, text, sourceApp?.let { "Android:$it" })
                "Saved: $text"
            } catch (e: Exception) {
                Log.w(TAG, "ingest failed", e)
                "Learn this failed: ${e.message}"
            }
            Log.i(TAG, msg)
            Handler(Looper.getMainLooper()).post { Toast.makeText(appCtx, msg, Toast.LENGTH_SHORT).show() }
        }
        finish()
    }

    private fun toast(msg: String) = Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()

    companion object { private const val TAG = "LearnThis" }
}
