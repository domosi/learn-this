package dev.domosi.learnthis

import android.content.Context

/** Shared settings: where to POST and which bearer token to use. */
object Prefs {
    private const val FILE = "learnthis"
    private const val KEY_URL = "api_url"
    private const val KEY_TOKEN = "token"

    fun apiUrl(ctx: Context): String = prefs(ctx).getString(KEY_URL, "") ?: ""
    fun token(ctx: Context): String = prefs(ctx).getString(KEY_TOKEN, "") ?: ""

    fun save(ctx: Context, url: String, token: String) {
        prefs(ctx).edit().putString(KEY_URL, url.trim()).putString(KEY_TOKEN, token.trim()).apply()
    }

    /** Play button: go on through the list by itself, or stop after one word. */
    fun playAll(ctx: Context) = prefs(ctx).getBoolean("play_all", false)
    fun setPlayAll(ctx: Context, v: Boolean) = prefs(ctx).edit().putBoolean("play_all", v).apply()

    /** Play button: after the word and its translation, also the explanation recordings. */
    fun playFull(ctx: Context) = prefs(ctx).getBoolean("play_full", false)
    fun setPlayFull(ctx: Context, v: Boolean) = prefs(ctx).edit().putBoolean("play_full", v).apply()

    fun isConfigured(ctx: Context) = apiUrl(ctx).isNotBlank() && token(ctx).isNotBlank()

    private fun prefs(ctx: Context) = ctx.getSharedPreferences(FILE, Context.MODE_PRIVATE)
}
