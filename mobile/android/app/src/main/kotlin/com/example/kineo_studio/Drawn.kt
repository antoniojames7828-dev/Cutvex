package com.example.kineo_studio

import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import org.json.JSONObject
import java.io.File
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.sin

/** Pictures the app draws itself: text, emoji stickers and freehand drawings. */
object Drawn {
    private val fonts = HashMap<String, Typeface>()

    private fun color(s: JSONObject, key: String, fallback: Int) =
        s.optString(key).takeIf { it.isNotEmpty() }?.let { try { Color.parseColor(it) } catch (_: Exception) { null } } ?: fallback

    private fun font(s: JSONObject): Typeface {
        val name = s.optString("font")
        val style = (if (s.optBoolean("bold", true)) Typeface.BOLD else 0) or (if (s.optBoolean("italic")) Typeface.ITALIC else 0)
        val base = fonts.getOrPut(name) {
            try { if (name.startsWith("/")) Typeface.createFromFile(File(name)) else Typeface.create(name.ifEmpty { "sans-serif" }, Typeface.NORMAL) }
            catch (_: Exception) { Typeface.DEFAULT }
        }
        return Typeface.create(base, style)
    }

    /** Text block for a canvas of [w] x [h]. [shown] letters are visible, which types text out letter by letter. */
    fun text(text: String, s: JSONObject, w: Int, h: Int, shown: Int, word: Int): Bitmap {
        val unit = minOf(w, h).toFloat()
        val size = (s.optDouble("size", .09) * unit).toFloat()
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = size; typeface = font(s); letterSpacing = s.optDouble("spacing", 0.0).toFloat()
        }
        val align = when (s.optString("align", "center")) { "left" -> Layout.Alignment.ALIGN_NORMAL; "right" -> Layout.Alignment.ALIGN_OPPOSITE; else -> Layout.Alignment.ALIGN_CENTER }
        val main = color(s, "color", Color.WHITE)
        val styled = android.text.SpannableString(text)
        val clear = android.text.style.ForegroundColorSpan(Color.TRANSPARENT)
        fun layout(width: Int) = StaticLayout.Builder.obtain(styled, 0, styled.length, paint, width).setAlignment(align).setIncludePad(false).build()
        val limit = (w * .92f).toInt()
        val wide = layout(limit)
        val tight = ceil((0 until wide.lineCount).maxOf { wide.getLineWidth(it) }).toInt().coerceIn(1, limit)
        val l = layout(tight)
        val pad = size * .35f
        val b = Bitmap.createBitmap((tight + pad * 2).toInt().coerceAtLeast(2), (l.height + pad * 2).toInt().coerceAtLeast(2), Bitmap.Config.ARGB_8888)
        val c = Canvas(b)
        val box = color(s, "box", Color.TRANSPARENT)
        if (Color.alpha(box) > 0 && shown > 0) {
            val r = s.optDouble("radius", .2).toFloat() * size
            c.drawRoundRect(RectF(pad * .3f, pad * .3f, b.width - pad * .3f, b.height - pad * .3f), r, r, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = box })
        }
        if (shown < text.length) styled.setSpan(clear, shown, text.length, 0)
        c.translate(pad, pad)
        val stroke = s.optDouble("stroke", 0.0).toFloat() * size
        val shadow = s.optDouble("shadow", 0.0).toFloat() * size
        if (shadow > 0 && shown >= text.length) {
            paint.color = color(s, "shadowColor", Color.BLACK); paint.maskFilter = BlurMaskFilter(shadow, BlurMaskFilter.Blur.NORMAL)
            c.save(); c.translate(shadow * .4f, shadow * .5f); l.draw(c); c.restore()
            paint.maskFilter = null
        }
        if (stroke > 0) {
            paint.style = Paint.Style.STROKE; paint.strokeWidth = stroke * 2; paint.strokeJoin = Paint.Join.ROUND
            paint.color = color(s, "strokeColor", Color.BLACK)
            l.draw(c)
            paint.style = Paint.Style.FILL
        }
        paint.color = main
        // The spoken word of a caption lights up.
        if (word >= 0) {
            val words = Regex("\\S+").findAll(text).toList()
            words.getOrNull(word)?.let {
                styled.setSpan(android.text.style.ForegroundColorSpan(color(s, "wordColor", 0xFFFFD60A.toInt())), it.range.first, it.range.last + 1, 0)
            }
        }
        val gradient = color(s, "color2", 0)
        if (gradient != 0) paint.shader = android.graphics.LinearGradient(0f, 0f, 0f, l.height.toFloat(), main, gradient, android.graphics.Shader.TileMode.CLAMP)
        l.draw(c)
        return b
    }

    fun emoji(symbol: String): Bitmap {
        val b = Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 400f; textAlign = Paint.Align.CENTER }
        Canvas(b).drawText(symbol, 256f, 256f - (p.ascent() + p.descent()) / 2, p)
        return b
    }

    /** Strokes are {color, width, points: [x0, y0, x1, y1, ...]} in fractions of the canvas. */
    fun doodle(s: JSONObject, w: Int, h: Int, progress: Double): Bitmap {
        val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(b)
        val strokes = s.optJSONArray("strokes") ?: return b
        var total = 0
        for (i in 0 until strokes.length()) total += strokes.getJSONObject(i).getJSONArray("points").length() / 2
        var left = ceil(total * progress).toInt()
        for (i in 0 until strokes.length()) {
            if (left <= 0) break
            val o = strokes.getJSONObject(i); val pts = o.getJSONArray("points")
            val n = minOf(left, pts.length() / 2); left -= n
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = color(o, "color", Color.WHITE); style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
                strokeWidth = (o.optDouble("width", .015) * minOf(w, h)).toFloat()
            }
            fun x(k: Int) = (pts.getDouble(k * 2) * w).toFloat()
            fun y(k: Int) = (pts.getDouble(k * 2 + 1) * h).toFloat()
            if (o.optBoolean("glow")) p.setShadowLayer(p.strokeWidth, 0f, 0f, p.color)
            val path = Path().apply { moveTo(x(0), y(0)) }
            for (k in 1 until n) path.quadTo(x(k - 1), y(k - 1), (x(k - 1) + x(k)) / 2, (y(k - 1) + y(k)) / 2)
            if (n == 1) path.lineTo(x(0) + .1f, y(0))
            c.drawPath(path, p)
        }
        return b
    }

    /** Where an animation has moved a layer at this moment. */
    class Pose(var x: Float = 0f, var y: Float = 0f, var scale: Float = 1f, var turn: Float = 0f, var opacity: Float = 1f, var letters: Float = 1f)

    fun pose(s: JSONObject, localUs: Long, durationUs: Long): Pose {
        val p = Pose()
        val t = localUs / 1e6f; val left = (durationUs - localUs) / 1e6f
        val span = minOf(s.optDouble("animSec", .5).toFloat(), durationUs / 2e6f).coerceAtLeast(.05f)
        fun edge(kind: String, k: Float) {
            if (kind.isEmpty() || kind == "none" || k >= 1f) return
            val e = 1 - (1 - k) * (1 - k) * (1 - k)
            when (kind) {
                "fade" -> p.opacity *= k
                "slideUp" -> { p.y += (1 - e) * .25f; p.opacity *= k }
                "slideDown" -> { p.y -= (1 - e) * .25f; p.opacity *= k }
                "slideLeft" -> { p.x += (1 - e) * .6f; p.opacity *= k }
                "slideRight" -> { p.x -= (1 - e) * .6f; p.opacity *= k }
                "zoom" -> { p.scale *= .2f + .8f * e; p.opacity *= k }
                "pop" -> { val c = 2.7f; val q = k - 1; p.scale *= maxOf(.01f, 1 + (c + 1) * q * q * q + c * q * q) }
                "spin" -> { p.turn += (1 - e) * -180; p.scale *= maxOf(.01f, e); p.opacity *= k }
                "type" -> p.letters *= k
            }
        }
        edge(s.optString("in"), t / span)
        edge(s.optString("out"), left / span)
        val a = (2 * PI * t).toFloat()
        when (s.optString("loop")) {
            "pulse" -> p.scale *= 1 + .08f * sin(a * 1.2f)
            "wiggle" -> p.turn += 7 * sin(a * 1.6f)
            "float" -> p.y += .02f * sin(a * .6f)
            "spin" -> p.turn += t * 120
            "shake" -> { p.x += .008f * sin(a * 9); p.y += .006f * sin(a * 11.3f) }
            "flash" -> p.opacity *= if (sin(a * 2) > -.2f) 1f else .15f
            "bounce" -> p.y -= .05f * kotlin.math.abs(sin(a * .8f))
        }
        return p
    }
}
