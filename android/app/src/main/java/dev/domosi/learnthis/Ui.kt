package dev.domosi.learnthis

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.os.Build
import android.text.format.DateUtils
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.widget.FrameLayout
import android.widget.Toast

const val BLUE = 0xFF1565C0.toInt()
const val GREY = 0xFF6B6B6B.toInt()

fun Context.dp(v: Int) = (v * resources.displayMetrics.density).toInt()

/** Show [content] clear of the status bar, the navigation bar and the keyboard (screens are edge to edge). */
fun Activity.setContentFitted(content: View) {
    val frame = FrameLayout(this).apply { addView(content) }
    frame.setOnApplyWindowInsetsListener { v, insets ->
        if (Build.VERSION.SDK_INT >= 30) {
            val b = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
            v.setPadding(b.left, b.top, b.right, b.bottom)
        } else {
            @Suppress("DEPRECATION")
            v.setPadding(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
        }
        insets
    }
    setContentView(frame)
    if (Build.VERSION.SDK_INT >= 30) {          // dark icons on the light background
        val light = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
        window.insetsController?.setSystemBarsAppearance(light, light)
    }
}

/** Ask, then delete the word (see [Words.delete]); stops it if it is sounding. */
fun Activity.confirmDelete(w: Word) {
    AlertDialog.Builder(this)
        .setTitle("Delete “${w.text}”?")
        .setMessage("It moves to the archive and is removed for good after 30 days. Until then you can restore it in the web panel or the Mac app.")
        .setNegativeButton("Cancel", null)
        .setPositiveButton("Delete") { _, _ ->
            if (Player.isOn(w.id)) Player.stop()
            Words.delete(w.id) { error ->
                Toast.makeText(this, error ?: "Deleted: ${w.text}", Toast.LENGTH_SHORT).show()
            }
        }
        .show()
}

/** "3 times, last 5 minutes ago" */
fun listenedText(s: Progress.Stat?): String {
    val last = s?.last ?: return "Not listened yet"
    val now = System.currentTimeMillis()
    val ago = if (now - last < DateUtils.MINUTE_IN_MILLIS) "just now" else DateUtils.getRelativeTimeSpanString(last, now, DateUtils.MINUTE_IN_MILLIS)
    return "Listened ${s.count} ${if (s.count == 1) "time" else "times"}, last $ago"
}

/**
 * The big button. Nothing playing: a blue disc with a triangle, press to play. While a word plays it
 * widens into an oval of two halves: the left, orange, holds and resumes the playback; the right,
 * red, stops it.
 */
class PlayButton(ctx: Context) : View(ctx) {
    /** Something is playing or held: show the oval. */
    var active = false
        set(v) { if (field != v) { field = v; changed() } }
    /** Held: the left half offers to go on. */
    var paused = false
        set(v) { if (field != v) { field = v; changed() } }
    /** A recording is being fetched: dots in place of the pause bars. */
    var loading = false
        set(v) { if (field != v) { field = v; changed() } }
    var onPlay: () -> Unit = {}
    var onPauseResume: () -> Unit = {}
    var onStop: () -> Unit = {}

    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val shape = Path()
    private val pill = Path()
    private var downX = 0f
    private var pressedPart = 0            // 0 none, 1 play disc, 2 left half, 3 right half

    init {
        isClickable = true
        changed()
    }

    private fun changed() {
        contentDescription = when {
            !active -> "Play the next word"
            paused -> "Left: go on. Right: stop."
            else -> "Left: pause. Right: stop."
        }
        invalidate()
    }

    private fun partAt(x: Float): Int = when {
        active -> if (x < width / 2f) 2 else 3
        Math.abs(x - width / 2f) <= height / 2f -> 1
        else -> 0
    }

    override fun onTouchEvent(e: android.view.MotionEvent): Boolean {
        when (e.actionMasked) {
            android.view.MotionEvent.ACTION_DOWN -> { downX = e.x; pressedPart = partAt(e.x); invalidate() }
            android.view.MotionEvent.ACTION_UP, android.view.MotionEvent.ACTION_CANCEL -> { pressedPart = 0; invalidate() }
        }
        return super.onTouchEvent(e)
    }

    override fun performClick(): Boolean {
        super.performClick()
        when (partAt(downX)) {
            1 -> onPlay()
            2 -> onPauseResume()
            3 -> onStop()
        }
        return true
    }

    override fun onDraw(c: Canvas) {
        val h = height.toFloat()
        val w = width.toFloat()
        val r = h / 2f
        val cy = h / 2f
        val white = 0xFFFFFFFF.toInt()
        if (!active) {
            val cx = w / 2f
            paint.color = if (pressedPart == 1) 0xFF0D47A1.toInt() else BLUE
            c.drawCircle(cx, cy, r, paint)
            paint.color = white
            triangle(c, cx, cy, r)
            return
        }
        // the oval, cut into an orange and a red half
        pill.rewind()
        pill.addRoundRect(0f, 0f, w, h, r, r, Path.Direction.CW)
        c.save()
        c.clipPath(pill)
        paint.color = if (pressedPart == 2) 0xFFE65100.toInt() else 0xFFFB8C00.toInt()
        c.drawRect(0f, 0f, w / 2f, h, paint)
        paint.color = if (pressedPart == 3) 0xFF9A0007.toInt() else 0xFFD32F2F.toInt()
        c.drawRect(w / 2f, 0f, w, h, paint)
        c.restore()

        paint.color = white
        val lx = w * 0.27f                    // centres of the two signs, a little towards the middle
        val rx = w * 0.73f
        when {
            paused -> triangle(c, lx, cy, r * 0.8f)
            loading -> for (i in -1..1) c.drawCircle(lx + i * r * 0.3f, cy, r * 0.08f, paint)
            else -> {                         // pause: two bars
                val bw = r * 0.16f
                val bh = r * 0.34f
                val gap = r * 0.11f
                c.drawRect(lx - gap - bw, cy - bh, lx - gap, cy + bh, paint)
                c.drawRect(lx + gap, cy - bh, lx + gap + bw, cy + bh, paint)
            }
        }
        val s = r * 0.3f
        c.drawRect(rx - s, cy - s, rx + s, cy + s, paint)
    }

    private fun triangle(c: Canvas, cx: Float, cy: Float, r: Float) {
        shape.rewind()
        shape.moveTo(cx - r * 0.26f, cy - r * 0.42f)
        shape.lineTo(cx + r * 0.46f, cy)
        shape.lineTo(cx - r * 0.26f, cy + r * 0.42f)
        shape.close()
        c.drawPath(shape, paint)
    }
}
