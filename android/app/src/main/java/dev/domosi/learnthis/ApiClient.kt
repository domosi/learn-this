package dev.domosi.learnthis

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant

/** Minimal client for the ingest API (see API.md). Blocking: call off the main thread. */
object ApiClient {
    class ApiException(msg: String) : Exception(msg)

    /** Send in the background and report with a toast. */
    fun sendWithToast(appCtx: android.content.Context, text: String, sourceApp: String?) {
        val apiUrl = Prefs.apiUrl(appCtx)
        val token = Prefs.token(appCtx)
        kotlin.concurrent.thread {
            val msg = try {
                ingest(apiUrl, token, text, sourceApp)
                "Saved: $text"
            } catch (e: Exception) {
                android.util.Log.w("LearnThis", "ingest failed", e)
                "Learn this failed: ${e.message}"
            }
            android.util.Log.i("LearnThis", msg)
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                android.widget.Toast.makeText(appCtx, msg, android.widget.Toast.LENGTH_SHORT).show()
            }
        }
    }

    fun ingest(apiUrl: String, token: String, text: String, sourceApp: String?, context: String? = null) {
        val body = JSONObject().apply {
            put("text", text)
            if (!context.isNullOrBlank()) put("context", context)
            put("source_app", sourceApp ?: "android")
            put("device", "android")
            put("captured_at", Instant.now().toString())
            put("lang", "en")
        }
        val conn = (URL(apiUrl).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 10_000
            readTimeout = 15_000
            doOutput = true
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            setRequestProperty("Authorization", "Bearer $token")
        }
        try {
            conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            if (code !in 200..299) throw ApiException("HTTP $code")
        } finally {
            conn.disconnect()
        }
    }
}
