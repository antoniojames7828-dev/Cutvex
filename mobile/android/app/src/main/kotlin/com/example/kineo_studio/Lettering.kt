package com.example.kineo_studio

import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.graphics.Shader
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import org.json.JSONObject
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.sin

/**
 * Text that is drawn word by word: words that come one after the other and stack up, words that jump, slide or type themselves in,
 * and letters with neon, glow, halo, shimmer, glitch, rainbow or retro looks. Plain text stays with Drawn.text, which is cheaper.
 */
object Lettering {
    private val word = Regex("\\S+")
    private const val JUMP = 240000L   // how long one word takes to come in

    fun wanted(s: JSONObject) = s.optInt("perLine") > 0 || s.optString("fx").let { it.isNotEmpty() && it != "none" } || s.optString("wordMode") == "stack" ||
        s.optString("wordIn").let { it.isNotEmpty() && it != "none" } || s.optString("boxMode").let { it.isNotEmpty() && it != "block" } || s.optDouble("wide", .92) < .91

    /** Changes when the picture has to be drawn again. Resting text keeps its picture. */
    fun step(s: JSONObject, us: Long): Long {
        val moving = when (s.optString("fx")) { "shimmer", "rainbow" -> us / 66000; "glitch" -> us / 90000; "neon" -> us / 120000 % 14; else -> 0 }
        val times = s.optJSONArray("wordsUs")
        if (times == null) return if (s.optString("wordIn").let { it.isEmpty() || it == "none" }) moving else moving * 1000 + minOf(us / 33000, 240)
        if (s.optString("wordMode") == "off" && s.optString("fx").isEmpty()) return moving
        // Only words that move in have to be drawn again and again.
        if (s.optString("wordIn").let { it.isEmpty() || it == "none" }) return moving * 1000
        var last = -1L
        for (i in 0 until times.length()) if (times.getLong(i) <= us) last = times.getLong(i)
        val since = us - last
        return moving * 1000 + if (last >= 0 && since < JUMP) 1 + since / 33000 else 0
    }

    /**
     * How many words each line gets: lines of about the same length, of [most] words at most and hardly ever one word alone.
     * The same as wordRows in caption_styles.dart. [w] are the widths of the words, [gap] is the width of a space.
     */
    fun rows(w: List<Float>, gap: Float, limit: Float, most: Int): List<Int> {
        val n = w.size; val cost = FloatArray(n + 1); val take = IntArray(n + 1)
        for (i in n - 1 downTo 0) {
            cost[i] = Float.MAX_VALUE; var wide = -gap
            for (k in 1..minOf(most, n - i)) {
                wide += w[i + k - 1] + gap
                if (k > 1 && wide > limit) break
                val rest = maxOf(0f, (limit - wide) / limit)
                val c = cost[i + k] + rest * rest * (if (i + k == n) .4f else 1f) + (if (k == 1 && n > 1) .6f else 0f) + .12f
                if (c < cost[i]) { cost[i] = c; take[i] = k }
            }
        }
        val out = ArrayList<Int>(); var i = 0
        while (i < n) { out.add(take[i]); i += take[i] }
        return out
    }

    /** The text with its line ends in fixed places. Measured in one size for all, so that preview and export break the same. */
    private fun broken(text: String, s: JSONObject, w: Int, unit: Float, face: android.graphics.Typeface, set: Boolean): Pair<String, Float> {
        val all = word.findAll(text).toList()
        val p = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG).apply { textSize = 100f; typeface = face; letterSpacing = s.optDouble("spacing", 0.0).toFloat() }
        val size = s.optDouble("size", .09).toFloat() * unit
        val widths = all.map { p.measureText(it.value) }; val gap = p.measureText(" ")
        val rows = if (set) text.split('\n').map { word.findAll(it).count() }.filter { it > 0 } else rows(widths, gap, s.optDouble("wide", .92).toFloat() * w / size * 100, s.optInt("perLine"))
        val out = StringBuilder(text); var i = 0; var widest = 1f
        for (n in rows) {
            widest = maxOf(widest, (i until i + n).sumOf { widths[it].toDouble() }.toFloat() + gap * (n - 1)); i += n
            if (i < all.size) { for (k in all[i - 1].range.last + 1 until all[i].range.first) out.setCharAt(k, ' '); out.setCharAt(all[i].range.first - 1, '\n') }
        }
        // One very long word makes the letters smaller instead of being cut in two.
        return out.toString() to minOf(1f, .94f * w / (widest * size / 100))
    }

    const val LINES = 4   // a caption is never taller

    /** The part of a caption that is seen now: its text with fixed line ends, and the number and place of its first word. */
    class Page(val text: String, val first: Int, val start: Int, val last: Int)

    /** Captions of more than [LINES] lines are shown in groups of lines of about the same height, one after the other. Null when all of it fits. */
    fun pages(given: String, s: JSONObject, w: Int, h: Int, face: android.graphics.Typeface): List<Page>? {
        val times = s.optJSONArray("wordsUs")
        if (times == null || !s.optBoolean("caption") || s.optString("wordMode") == "only" || s.optString("boxMode") == "board") return null
        val text = if (s.optBoolean("caps")) given.uppercase() else given
        val all = word.findAll(text).toList(); if (all.size <= LINES) return null
        val p = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG).apply { textSize = 100f; typeface = face; letterSpacing = s.optDouble("spacing", 0.0).toFloat() }
        val size = s.optDouble("size", .09).toFloat() * minOf(w, h)
        val widths = all.map { p.measureText(it.value) }
        // The first word of every line.
        val lines = ArrayList<Int>()
        if (s.optInt("perLine") > 0) { var i = 0; for (n in rows(widths, p.measureText(" "), s.optDouble("wide", .92).toFloat() * w / size * 100, s.optInt("perLine"))) { lines.add(i); i += n } }
        else {
            val limit = maxOf(w * s.optDouble("wide", .92).coerceIn(.2, .96).toFloat() / size * 100, minOf(widths.max() + 2, w * .96f / size * 100))
            val l = StaticLayout.Builder.obtain(text, 0, text.length, p, limit.toInt()).setIncludePad(false).build()
            for (i in all.indices) if (i == 0 || l.getLineForOffset(all[i].range.first) != l.getLineForOffset(all[i - 1].range.first)) lines.add(i)
        }
        if (lines.size <= LINES) return null
        val count = (lines.size + LINES - 1) / LINES; val out = ArrayList<Page>(); var at = 0
        for (k in 0 until count) {
            val n = (lines.size - at + count - k - 1) / (count - k); val first = lines[at]; val end = if (at + n < lines.size) lines[at + n] else all.size
            val start = all[first].range.first; val t = StringBuilder(text.substring(start, all[end - 1].range.last + 1))
            for (i in first until end - 1) for (c in all[i].range.last + 1 until all[i + 1].range.first) t.setCharAt(c - start, ' ')
            for (i in at + 1 until at + n) t.setCharAt(all[lines[i]].range.first - 1 - start, '\n')
            out.add(Page(t.toString(), first, start, end - 1)); at += n
        }
        return out
    }

    /** The group that is seen at a moment. */
    fun page(given: String, s: JSONObject, w: Int, h: Int, us: Long, face: android.graphics.Typeface): Page? {
        val all = pages(given, s, w, h, face) ?: return null; val times = s.getJSONArray("wordsUs")
        return all.lastOrNull { it.first < times.length() && times.getLong(it.first) <= us } ?: all[0]
    }

    /** From the top of the picture to the middle of its first line. */
    fun first(s: JSONObject, w: Int, h: Int): Float = s.optDouble("size", .09).toFloat() * minOf(w, h) * (.62f + FIRST)
    private const val FIRST = .68f

    private class Word(val from: Int, val to: Int, val line: Int, val box: RectF, val base: Float, val text: String)

    fun draw(given: String, s: JSONObject, w: Int, h: Int, letters: Int, spoken: Int, us: Long, face: android.graphics.Typeface, from: Int = -1): Bitmap {
        fun color(key: String, other: Int) = s.optString(key).takeIf { it.isNotEmpty() }?.let { try { Color.parseColor(it) } catch (_: Exception) { null } } ?: other
        val mode = s.optString("wordMode", "colour"); val fx = s.optString("fx"); val move = s.optString("wordIn"); val boxes = s.optString("boxMode").ifEmpty { "block" }
        var text = if (s.optBoolean("caps")) given.uppercase() else given
        val times = s.optJSONArray("wordsUs"); var now = spoken; var offset = maxOf(0, from)
        if (mode == "only" && spoken >= 0) { word.findAll(text).toList().getOrNull(spoken)?.let { text = it.value; offset = spoken }; now = 0 }
        val unit = minOf(w, h).toFloat(); var size = (s.optDouble("size", .09) * unit).toFloat()
        val fixed = s.optInt("perLine") > 0 && mode != "only" && boxes != "board"
        if (fixed && text.isNotBlank()) broken(text, s, w, unit, face, from >= 0).let { text = it.first; size *= it.second }
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { textSize = size; typeface = face; letterSpacing = s.optDouble("spacing", 0.0).toFloat() }
        val align = when (s.optString("align", "center")) { "left" -> Layout.Alignment.ALIGN_NORMAL; "right" -> Layout.Alignment.ALIGN_OPPOSITE; else -> Layout.Alignment.ALIGN_CENTER }
        // The distance of the lines, when the style sets it, is a part of the width of the video.
        val pitch = s.optDouble("line", 0.0).toFloat() * unit; val natural = paint.fontMetrics.let { it.descent - it.ascent }
        fun layout(width: Int) = StaticLayout.Builder.obtain(text, 0, text.length, paint, width).setAlignment(align).setIncludePad(false)
            .apply { if (pitch > 0) setLineSpacing(pitch - natural, 1f) }.build()
        if (boxes == "board") {   // a board over the whole picture with giant letters cut out of it
            val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); val c = Canvas(b); c.drawColor(color("box", Color.WHITE))
            val rows = text.split('\n').filter { it.isNotBlank() }.ifEmpty { return b }
            val p = TextPaint(paint).apply { textAlign = Paint.Align.CENTER; xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT); textSize = 100f }
            p.textSize = minOf(100f * w * .94f / rows.maxOf { p.measureText(it) }, h * .9f / rows.size)
            val high = (p.descent() - p.ascent()) * .92f
            for ((i, t) in rows.withIndex()) c.drawText(t, w / 2f, h / 2f - high * rows.size / 2 + high * i - p.ascent() * .94f, p)
            return b
        }
        // Never narrower than its longest word, which would otherwise be cut in two.
        val limit = if (fixed) w * 3 else maxOf((w * s.optDouble("wide", .92).coerceIn(.2, .96)).toInt() + (if (from >= 0) (size * .1f).toInt() else 0),
            minOf(ceil(word.findAll(text).maxOfOrNull { paint.measureText(it.value) } ?: 0f).toInt() + 2, (w * .96f).toInt()))
        val first = layout(limit)
        val tight = ceil((0 until first.lineCount).maxOf { first.getLineWidth(it) }).toInt().coerceIn(1, limit)
        val l = layout(tight); val pad = size * .62f
        val b = Bitmap.createBitmap((tight + pad * 2).toInt().coerceAtLeast(2), (l.height + pad * 2).toInt().coerceAtLeast(2), Bitmap.Config.ARGB_8888)
        val c = Canvas(b); c.translate(pad, pad)

        val all = word.findAll(text).map { m ->
            val a = m.range.first; val z = m.range.last + 1; val line = l.getLineForOffset(a)
            val x0 = l.getPrimaryHorizontal(a); val x1 = if (z <= l.getLineEnd(line) && l.getLineForOffset(z) == line) l.getPrimaryHorizontal(z) else l.getLineRight(line)
            Word(a, z, line, RectF(minOf(x0, x1), l.getLineTop(line).toFloat(), maxOf(x0, x1), l.getLineBottom(line).toFloat()), l.getLineBaseline(line).toFloat(), m.value)
        }.toList()
        /** From 0 to 1 while a word comes in; below zero it is not there yet. */
        fun age(i: Int): Float {
            val at = if (times != null && i + offset < times.length()) times.getLong(i + offset) else if (move.isNotEmpty() && move != "none" && times == null) i * 110000L else -JUMP
            if (times != null && mode != "stack" && mode != "only") return if (i == now && move.isNotEmpty()) (.45f + (us - at) / JUMP.toFloat()).coerceIn(0f, 1f) else 1f   // it was there already: it only jumps
            // The first word follows the caption before at once: it does not begin from nothing, or the letters would blink.
            return if (us < at) -1f else ((us - at) / JUMP.toFloat() + (if (i == 0 && s.optBoolean("caption")) .45f else 0f)).coerceIn(0f, 1f)
        }
        val seen = all.indices.filter { age(it) >= 0f && all[it].from < letters }

        // ---- what lies behind the words
        val back = color("box", Color.TRANSPARENT); val r = s.optDouble("radius", .2).toFloat() * size
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = back }
        if (Color.alpha(back) > 0 && seen.isNotEmpty()) {
            val gx = size * .24f; val gy = size * .07f
            val rows = seen.groupBy { all[it].line }.map { (_, q) -> RectF(q.minOf { all[it].box.left } - gx, all[q[0]].box.top - gy, q.maxOf { all[it].box.right } + gx, all[q[0]].box.bottom + gy) }
            when (boxes) {
                "word" -> for (i in seen) c.drawRoundRect(RectF(all[i].box).apply { inset(-size * .12f, size * .01f) }, r, r, fill)
                "line", "reverse" -> for (q in rows) c.drawRoundRect(q, r, r, fill)
                "outline" -> { fill.style = Paint.Style.STROKE; fill.strokeWidth = size * .07f; for (q in rows) c.drawRoundRect(q.apply { inset(-size * .02f, -size * .02f) }, r, r, fill) }
                "underline" -> for (q in rows) c.drawRoundRect(RectF(q.left, q.bottom - size * .30f, q.right, q.bottom - size * .06f), r * .3f, r * .3f, fill)
                else -> c.drawRoundRect(RectF(rows.minOf { it.left }, rows.minOf { it.top }, rows.maxOf { it.right }, rows.maxOf { it.bottom }), r, r, fill)
            }
        }

        // ---- the words
        val main = color("color", Color.WHITE); val second = color("color2", 0); val lit = color("wordColor", 0xFFFF2D2D.toInt())
        val stroke = s.optDouble("stroke", 0.0).toFloat() * size; val edge = color("strokeColor", Color.BLACK)
        val shadow = s.optDouble("shadow", 0.0).toFloat() * size; val dark = color("shadowColor", Color.BLACK)
        val sec = us / 1e6f; val glow = color("glowColor", if (fx == "neon") main else 0xFFFFFFFF.toInt())
        // The solid look has its backs behind all words, so that no line covers the letters of another one.
        val solid = fx == "solid"
        for (behind in if (solid) listOf(true, false) else listOf(false)) for (i in seen) {
            val q = all[i]; val k = age(i); val e = 1 - (1 - k) * (1 - k) * (1 - k)
            var shown = q.text; if (letters < q.to) shown = shown.take(maxOf(0, letters - q.from))
            var alpha = 1f; var grow = 1f; var dx = 0f; var dy = 0f; var turn = 0f
            if (k < 1f) when (move) {
                "pop" -> { val z = k - 1; grow = maxOf(.05f, 1 + 2.7f * 1.7f * z * z * z + 1.7f * 1.7f * z * z) }
                "fade" -> alpha = k
                "slide" -> { dy = (1 - e) * size * .55f; alpha = k }
                "side" -> { dx = -(1 - e) * size * .8f; alpha = k }
                "bounce" -> dy = -size * .55f * exp(-3.2f * k) * abs(kotlin.math.cos(k * 7.5f)) * (1 - k)
                "zoom" -> { grow = 2.1f - 1.1f * e; alpha = k }
                "spin" -> { turn = -50 * (1 - e); grow = .4f + .6f * e; alpha = k }
                "type" -> shown = shown.take(ceil(shown.length * k).toInt().coerceAtLeast(1))
            }
            val speaking = i == now && mode != "off" && (times != null)
            if (speaking && mode == "grow") grow *= 1.17f
            c.save()
            c.translate(dx, dy); c.scale(grow, grow, q.box.centerX(), q.box.centerY()); if (turn != 0f) c.rotate(turn, q.box.centerX(), q.box.centerY())
            val p = TextPaint(paint)
            fun put(style: Paint.Style, tint: Int, x: Float = 0f, y: Float = 0f, wide: Float = 0f, blur: Float = 0f, strength: Float = 1f) {
                p.style = style; p.color = tint; p.alpha = (Color.alpha(tint) * alpha * strength).toInt().coerceIn(0, 255); p.strokeWidth = wide; p.strokeJoin = Paint.Join.ROUND
                p.maskFilter = if (blur > .5f) BlurMaskFilter(blur, BlurMaskFilter.Blur.NORMAL) else null
                c.drawText(shown, q.box.left + x, q.base + y, p)
            }
            var tint = if (speaking && mode != "box") lit else main
            if (speaking && mode == "box") {
                val dim = Color.red(lit) * .3 + Color.green(lit) * .59 + Color.blue(lit) * .11 > 150
                c.drawRoundRect(RectF(q.box).apply { inset(-size * .14f, size * .02f) }, size * .2f, size * .2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = lit; this.alpha = (255 * alpha).toInt() })
                tint = if (dim) Color.BLACK else Color.WHITE
            }
            if (boxes == "reverse" && Color.alpha(back) > 0) {   // the letters are cut out, so that the video shows through them
                p.xfermode = PorterDuffXfermode(if (speaking) PorterDuff.Mode.SRC_OVER else PorterDuff.Mode.DST_OUT)
                put(Paint.Style.FILL, if (speaking) lit else Color.BLACK); c.restore(); continue
            }
            if (behind) {
                val deep = maxOf(1, kotlin.math.round(size * .19f).toInt())
                for (n in deep downTo 0) put(Paint.Style.FILL_AND_STROKE, edge, -.3f * n, n.toFloat(), wide = stroke * 2)
                c.restore(); continue
            }
            if (shadow > 0) put(Paint.Style.FILL, dark, shadow * .4f, shadow * .5f, blur = shadow)
            when (fx) {
                "neon" -> { val on = if (sin(sec * 9 + i) > -.93f) 1f else .35f; val light = if (speaking) lit else glow
                    put(Paint.Style.STROKE, light, wide = size * .16f, blur = size * .42f, strength = .75f * on); put(Paint.Style.STROKE, light, wide = size * .10f, blur = size * .14f, strength = on)
                    put(Paint.Style.STROKE, light, wide = size * .055f, strength = on); tint = Color.rgb(255, 255, 255) }
                "glow" -> { put(Paint.Style.FILL, glow, blur = size * .40f); put(Paint.Style.FILL, glow, blur = size * .18f) }
                "halo" -> { put(Paint.Style.STROKE, glow, wide = size * .62f, blur = size * .16f, strength = .72f) }
                "retro" -> for (n in 5 downTo 1) put(Paint.Style.FILL, listOf(0xFF2B1B5A, 0xFF5A2A82, 0xFFB83280, 0xFFF0566A, 0xFFFFA24C)[5 - n].toInt(), size * .032f * n, size * .032f * n)
                "glitch" -> { val n = (us / 90000).toInt(); val j = java.util.Random((n * 31 + i).toLong()); val d = size * (.03f + .07f * j.nextFloat() * (if (n % 5 < 2) 1.6f else .5f))
                    put(Paint.Style.FILL, 0xFF00F0FF.toInt(), -d, 0f, strength = .9f); put(Paint.Style.FILL, 0xFFFF2050.toInt(), d, size * .015f, strength = .9f)
                    if (n % 5 == 1) { c.save(); val y = q.box.top + q.box.height() * j.nextFloat() * .8f; c.clipRect(q.box.left - size, y, q.box.right + size, y + size * .16f); c.translate(size * .22f, 0f) ; put(Paint.Style.FILL, tint); c.restore() } }
            }
            if (stroke > 0 && !solid) put(Paint.Style.STROKE, edge, wide = stroke * 2)
            if (fx == "rainbow" && !speaking) p.shader = LinearGradient(0f, 0f, size * 5f, size, IntArray(7) { Color.HSVToColor(floatArrayOf(it * 60f % 360, .75f, 1f)) }, null, Shader.TileMode.REPEAT)
                .also { m -> m.setLocalMatrix(android.graphics.Matrix().apply { setTranslate(sec * size * 2.4f, 0f) }) }
            else if (fx == "shimmer") p.shader = LinearGradient(0f, 0f, size * 4f, size * 1.4f, intArrayOf(tint, tint, Color.WHITE, tint, tint), floatArrayOf(0f, .40f, .5f, .60f, 1f), Shader.TileMode.REPEAT)
                .also { m -> m.setLocalMatrix(android.graphics.Matrix().apply { setTranslate(sec * size * 3.2f, 0f) }) }
            else if (second != 0 && !speaking) p.shader = LinearGradient(0f, q.box.top, 0f, q.box.bottom, main, second, Shader.TileMode.CLAMP)
            put(Paint.Style.FILL, tint)
            p.shader = null
            if (fx == "shimmer") put(Paint.Style.STROKE, Color.WHITE, wide = size * .012f, strength = .5f)
            c.restore()
        }
        return b
    }

    /** Moving previews of caption styles, drawn by the same code as the video: [frames] steps side by side in each file. */
    fun strip(styles: List<JSONObject>, says: String, paths: List<String>, frames: Int, w: Int, h: Int) {
        val n = word.findAll(says).count()
        for ((i, s) in styles.withIndex()) {
            val f = java.io.File(paths[i]); if (f.exists()) continue
            val out = Bitmap.createBitmap(w * frames, h, Bitmap.Config.ARGB_8888); val c = Canvas(out)   // see-through: the app shows a photo behind it
            val gap = 1500000L / n
            s.put("wordsUs", org.json.JSONArray().apply { for (k in 0 until n) put(k * gap) })
            val board = s.optString("boxMode") == "board"; val canvasW = if (board) w else (w / .92f).toInt(); val big = if (board) h else maxOf(w, h) * 2
            val lasts = s.optLong("lastsUs", 60000000L)   // short for a text that shows how it leaves
            // All steps are drawn first: together they say how large the letters can be so that every word stays inside the card.
            val steps = (0 until frames).map { k ->
                val us = 60000L + 1700000L * k / frames
                var now = 0; for (q in 0 until n) if (q * gap <= us) now = q
                if (s.optString("wordMode") == "off") now = -1
                val pose = Drawn.pose(s, us, lasts)
                pose to Drawn.text(says, s, canvasW, big, ceil(says.length * pose.letters).toInt(), now, us)
            }
            fun matrix(p: Drawn.Pose, t: Bitmap, z: Float) = android.graphics.Matrix().apply { setTranslate(-t.width / 2f, -t.height / 2f); postScale(z * p.scale, z * p.scale); postRotate(p.turn) }
            val whole = RectF()
            // Where a word flies in from does not count, only how large the letters become.
            for ((p, t) in steps) Drawn.ink(t)?.let { r -> matrix(p, t, 1f).mapRect(r); if (whole.isEmpty) whole.set(r) else whole.union(r) }
            val z = if (board || whole.isEmpty) 1f else minOf(1.2f, w * .92f / whole.width(), h * .86f / whole.height())
            for ((k, step) in steps.withIndex()) {
                val (p, t) = step
                c.save(); c.clipRect(k * w, 0, (k + 1) * w, h)
                val m = matrix(p, t, z).apply { postTranslate(k * w + w / 2f + p.x * w - (if (board) 0f else whole.centerX() * z), h / 2f + p.y * h - (if (board) 0f else whole.centerY() * z)) }
                c.drawBitmap(t, m, Paint(Paint.FILTER_BITMAP_FLAG).apply { alpha = (255 * p.opacity.coerceIn(0f, 1f)).toInt() })
                t.recycle(); c.restore()
            }
            f.parentFile?.mkdirs(); val tmp = java.io.File(f.path + ".part")
            tmp.outputStream().use { @Suppress("DEPRECATION") out.compress(Bitmap.CompressFormat.WEBP, 88, it) }; tmp.renameTo(f); out.recycle()
        }
    }
}
