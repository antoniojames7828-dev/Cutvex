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
    private val fonts = java.util.concurrent.ConcurrentHashMap<String, Typeface>()   // letters are also drawn ahead, beside the picture
    /** For the fonts packed inside the app. */
    @Volatile var assets: android.content.res.AssetManager? = null

    private fun color(s: JSONObject, key: String, fallback: Int) =
        s.optString(key).takeIf { it.isNotEmpty() }?.let { try { Color.parseColor(it) } catch (_: Exception) { null } } ?: fallback

    private fun font(s: JSONObject): Typeface {
        val name = s.optString("font")
        val style = (if (s.optBoolean("bold", true)) Typeface.BOLD else 0) or (if (s.optBoolean("italic")) Typeface.ITALIC else 0)
        val base = fonts.getOrPut(name) {
            try { if (name.startsWith("asset:")) Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/${name.removePrefix("asset:")}.ttf")
                else if (name.startsWith("/")) Typeface.createFromFile(File(name)) else Typeface.create(name.ifEmpty { "sans-serif" }, Typeface.NORMAL) }
            catch (_: Exception) { Typeface.DEFAULT }
        }
        return Typeface.create(base, style)
    }

    /** Text block for a canvas of [w] x [h]. [shown] letters are visible, which types text out letter by letter. */
    fun text(all: String, s: JSONObject, w: Int, h: Int, seen: Int, says: Int, us: Long = 0): Bitmap {
        var given = all; var letters = seen; var spoken = says
        val page = Lettering.page(all, s, w, h, us, font(s))
        if (page != null) { given = page.text; letters = if (seen >= all.length) given.length else (seen - page.start).coerceIn(0, given.length); if (says >= 0) spoken = maxOf(0, says - page.first) }
        if (Lettering.wanted(s)) return Lettering.draw(given, s, w, h, letters, spoken, us, font(s), page?.first ?: -1)
        val mode = s.optString("wordMode", "colour")
        var text = if (s.optBoolean("caps")) given.uppercase() else given
        var word = spoken; var shown = if (text.length == given.length) letters else if (letters >= given.length) text.length else minOf(letters, text.length)
        if (mode == "only" && word >= 0) {   // one word at a time
            Regex("\\S+").findAll(text).toList().getOrNull(word)?.let { text = it.value; shown = text.length }
            word = 0
        }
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
        val limit = (w * .92f).toInt() + (if (page != null) (size * .1f).toInt() else 0)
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
        // The spoken word of a caption lights up, gets a box, or grows.
        val now = if (word >= 0) Regex("\\S+").findAll(text).toList().getOrNull(word)?.range else null
        val lit = color(s, "wordColor", 0xFFFFD60A.toInt())
        var place: RectF? = null
        if (now != null) {
            val line = l.getLineForOffset(now.first)
            val a = l.getPrimaryHorizontal(now.first)
            val z = if (l.getLineForOffset(now.last + 1) == line) l.getPrimaryHorizontal(now.last + 1) else l.getLineRight(line)
            place = RectF(minOf(a, z), l.getLineTop(line).toFloat(), maxOf(a, z), l.getLineBottom(line).toFloat())
            when (mode) {
                "box" -> {
                    val r = RectF(place).apply { inset(-size * .14f, size * .02f) }
                    c.drawRoundRect(r, size * .2f, size * .2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = lit })
                    val dark = Color.red(lit) * .3 + Color.green(lit) * .59 + Color.blue(lit) * .11 > 150
                    styled.setSpan(android.text.style.ForegroundColorSpan(if (dark) Color.BLACK else Color.WHITE), now.first, now.last + 1, 0)
                }
                "grow" -> styled.setSpan(clear, now.first, now.last + 1, 0)
                else -> styled.setSpan(android.text.style.ForegroundColorSpan(lit), now.first, now.last + 1, 0)
            }
        }
        val gradient = color(s, "color2", 0)
        if (gradient != 0) paint.shader = android.graphics.LinearGradient(0f, 0f, 0f, l.height.toFloat(), main, gradient, android.graphics.Shader.TileMode.CLAMP)
        l.draw(c)
        if (mode == "grow" && now != null && place != null) {
            val p = TextPaint(paint).apply { shader = null; textSize = size * 1.2f; textAlign = Paint.Align.CENTER }
            val base = l.getLineBaseline(l.getLineForOffset(now.first)) + size * .06f; val t = text.substring(now.first, now.last + 1)
            if (stroke > 0) { p.style = Paint.Style.STROKE; p.strokeWidth = stroke * 2.4f; p.color = color(s, "strokeColor", Color.BLACK); c.drawText(t, place.centerX(), base, p); p.style = Paint.Style.FILL }
            p.color = lit
            c.drawText(t, place.centerX(), base, p)
        }
        return b
    }

    /**
     * Where the letters of a text really are, with their edges, shadows and boxes: left, top, right and bottom from the point the text
     * hangs on, in parts of the shorter side of the video. A long caption is seen in groups: five numbers for each, the first is when it
     * begins, in microseconds.
     */
    fun box(text: String, style: JSONObject, aspect: Double): List<Double>? {
        val unit = 270; val w = if (aspect >= 1) (unit * aspect).toInt() else unit; val h = if (aspect >= 1) unit else (unit / aspect).toInt()
        val s = JSONObject(style.toString()).put("wordIn", "none"); val times = s.optJSONArray("wordsUs"); val n = times?.length() ?: 0
        val mode = s.optString("wordMode", "colour")
        val groups = if (n == 0) listOf(-1..-1) else if (mode == "only") (0 until minOf(n, 60)).map { it..it }
            else (Lettering.pages(text, s, w, h, font(s))?.map { minOf(it.first, n - 1)..minOf(it.last, n - 1) } ?: listOf(0..n - 1))
        val out = ArrayList<Double>()
        for (g in groups) {
        var l = Float.MAX_VALUE; var t = Float.MAX_VALUE; var r = -Float.MAX_VALUE; var d = -Float.MAX_VALUE
        // Where the spoken word is larger or has a box, each word counts.
        for (i in if (mode == "grow" || mode == "box") g else g.last..g.last) {
            val b = text(text, s, w, h, text.length, if (mode == "off") -1 else i, if (i < 0) 10000000 else times!!.getLong(i))
            val k = ink(b)
            if (k != null) {
                val up = if (s.optString("anchor") == "top") Lettering.first(s, w, h) else b.height / 2f
                l = minOf(l, k.left - b.width / 2f); r = maxOf(r, k.right - b.width / 2f); t = minOf(t, k.top - up); d = maxOf(d, k.bottom - up)
            }
            b.recycle()
        }
        if (l <= r) { out.add(if (out.isEmpty() || g.first < 0) 0.0 else times!!.getLong(g.first).toDouble()); for (v in listOf(l, t, r, d)) out.add(v.toDouble() / unit) }
        }
        return out.ifEmpty { null }
    }

    /** The moment in which the group of a caption that is seen at [us] has all its words. */
    fun whole(text: String, s: JSONObject, w: Int, h: Int, us: Long): Long {
        val times = s.optJSONArray("wordsUs"); val n = times?.length() ?: 0; if (n == 0) return 800000
        val all = if (w > 0) Lettering.pages(text, s, w, h, font(s)) else null
        val i = all?.indexOfLast { it.first < n && times!!.getLong(it.first) <= us }?.coerceAtLeast(0) ?: 0
        val last = times!!.getLong(minOf(all?.get(i)?.last ?: (n - 1), n - 1)); val next = all?.getOrNull(i + 1)?.let { times.getLong(minOf(it.first, n - 1)) - 1 }
        return if (all == null) maxOf(last + 300000, 800000) else minOf(last + 300000, next ?: Long.MAX_VALUE)
    }

    /** The part of a picture that is not empty. */
    fun ink(b: Bitmap): RectF? {
        val px = IntArray(b.width * b.height); b.getPixels(px, 0, b.width, 0, 0, b.width, b.height)
        var l = b.width; var r = -1; var t = -1; var d = -1
        for (y in 0 until b.height) for (x in 0 until b.width) if (px[y * b.width + x] ushr 24 > 24) { if (x < l) l = x; if (x > r) r = x; if (t < 0) t = y; d = y }
        return if (r < 0) null else RectF(l.toFloat(), t.toFloat(), r + 1f, d + 1f)
    }

    /** Drawn shapes for templates: frames, bars, confetti and small signs. Sizes in the style are parts of the shorter side. */
    fun shape(name: String, s: JSONObject, w: Int, h: Int): Bitmap {
        val b = Bitmap.createBitmap(w.coerceAtLeast(2), h.coerceAtLeast(2), Bitmap.Config.ARGB_8888)
        val c = Canvas(b); val fw = b.width.toFloat(); val fh = b.height.toFloat(); val u = minOf(fw, fh)
        val a = color(s, "color", Color.WHITE); val z = color(s, "color2", 0)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = a }
        if (z != 0 && !s.optBoolean("mixed")) p.shader = if (s.optBoolean("across")) android.graphics.LinearGradient(0f, 0f, fw, 0f, a, z, android.graphics.Shader.TileMode.CLAMP)
            else android.graphics.LinearGradient(0f, 0f, 0f, fh, a, z, android.graphics.Shader.TileMode.CLAMP)
        val line = s.optDouble("stroke", .02).toFloat() * u
        fun pen(k: Float = line) = Paint(p).apply { style = Paint.Style.STROKE; strokeWidth = k; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }
        val chance = java.util.Random(s.optLong("seed", 7)); val n = s.optInt("count", 24)
        val all = s.optJSONArray("colors")?.let { l -> (0 until l.length()).map { Color.parseColor(l.getString(it)) } } ?: listOf(a, if (z != 0) z else a)
        fun star(x: Float, y: Float, r: Float, inner: Float, points: Int, turn: Float = 0f) = Path().apply {
            for (i in 0 until points * 2) { val q = (i * PI / points - PI / 2 + turn).toFloat(); val k = if (i % 2 == 0) r else r * inner
                val px = x + k * kotlin.math.cos(q); val py = y + k * sin(q); if (i == 0) moveTo(px, py) else lineTo(px, py) }
            close()
        }
        fun heart(x: Float, y: Float, r: Float) = Path().apply {
            moveTo(x, y + r * .9f); cubicTo(x - r * 1.7f, y - r * .25f, x - r * .75f, y - r * 1.25f, x, y - r * .45f)
            cubicTo(x + r * .75f, y - r * 1.25f, x + r * 1.7f, y - r * .25f, x, y + r * .9f); close()
        }
        when (name) {
            "rect" -> { val r = s.optDouble("radius", 0.0).toFloat() * u; c.drawRoundRect(RectF(0f, 0f, fw, fh), r, r, p) }
            "outline" -> { val r = s.optDouble("radius", 0.0).toFloat() * u; c.drawRoundRect(RectF(line, line, fw - line, fh - line), r, r, pen()) }
            "circle" -> c.drawOval(RectF(0f, 0f, fw, fh), p)
            "ring" -> c.drawOval(RectF(line, line, fw - line, fh - line), pen())
            "corners" -> { val l = u * s.optDouble("length", .16).toFloat(); val m = line * 1.2f; val q = pen()
                for ((x, dx) in listOf(m to 1f, fw - m to -1f)) for ((y, dy) in listOf(m to 1f, fh - m to -1f)) c.drawPath(Path().apply { moveTo(x + dx * l, y); lineTo(x, y); lineTo(x, y + dy * l) }, q) }
            "triangle" -> c.drawPath(Path().apply { moveTo(0f, fh); lineTo(fw, fh); lineTo(if (s.optBoolean("right")) fw else 0f, 0f); close() }, p)
            "slant" -> { val d = fh * s.optDouble("lean", .3).toFloat(); c.drawPath(Path().apply { moveTo(d, 0f); lineTo(fw, 0f); lineTo(fw - d, fh); lineTo(0f, fh); close() }, p) }
            "wave" -> c.drawPath(Path().apply { moveTo(0f, fh); var x = 0f; while (x <= fw) { lineTo(x, fh * (.45f + .32f * sin(x / fw * s.optDouble("waves", 2.0).toFloat() * 2 * PI.toFloat()))); x += 3f }; lineTo(fw, fh); close() }, p)
            "heart" -> c.drawPath(heart(fw / 2, fh / 2, u * .42f), p)
            "star" -> c.drawPath(star(fw / 2, fh / 2, u * .48f, .42f, 5), p)
            "badge" -> c.drawPath(star(fw / 2, fh / 2, u * .49f, .86f, 18), p)
            "cross" -> { val t = u * .11f; c.drawRoundRect(RectF(fw / 2 - t, fh * .04f, fw / 2 + t, fh * .96f), t * .3f, t * .3f, p); c.drawRoundRect(RectF(fw * .5f - u * .3f, fh * .28f, fw * .5f + u * .3f, fh * .28f + t * 2), t * .3f, t * .3f, p) }
            "house" -> { c.drawPath(Path().apply { moveTo(fw * .5f, fh * .1f); lineTo(fw * .95f, fh * .5f); lineTo(fw * .82f, fh * .5f); lineTo(fw * .82f, fh * .92f); lineTo(fw * .58f, fh * .92f); lineTo(fw * .58f, fh * .66f)
                lineTo(fw * .42f, fh * .66f); lineTo(fw * .42f, fh * .92f); lineTo(fw * .18f, fh * .92f); lineTo(fw * .18f, fh * .5f); lineTo(fw * .05f, fh * .5f); close() }, p) }
            "burst" -> for (i in 0 until n) { val q = (i * 2 * PI / n).toFloat(); val k = (PI / n * .5).toFloat(); val r = fw + fh
                c.drawPath(Path().apply { moveTo(fw / 2, fh / 2); lineTo(fw / 2 + r * kotlin.math.cos(q - k), fh / 2 + r * sin(q - k)); lineTo(fw / 2 + r * kotlin.math.cos(q + k), fh / 2 + r * sin(q + k)); close() }, p) }
            "dots" -> { val g = u * s.optDouble("gap", .08).toFloat(); val r = g * s.optDouble("dot", .2).toFloat(); var y = g / 2; while (y < fh) { var x = g / 2; while (x < fw) { c.drawCircle(x, y, r, p); x += g }; y += g } }
            "grid" -> { val g = u * s.optDouble("gap", .12).toFloat(); val q = pen(maxOf(1f, line * .3f)); var y = 0f; while (y < fh) { c.drawLine(0f, y, fw, y, q); y += g }; var x = 0f; while (x < fw) { c.drawLine(x, 0f, x, fh, q); x += g } }
            "stripes" -> { val g = u * s.optDouble("gap", .1).toFloat(); var x = -fh; while (x < fw) { c.drawPath(Path().apply { moveTo(x, fh); lineTo(x + g / 2, fh); lineTo(x + g / 2 + fh, 0f); lineTo(x + fh, 0f); close() }, p); x += g } }
            "confetti" -> repeat(n) { i -> val q = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = all[i % all.size] }; val x = chance.nextFloat() * fw; val y = chance.nextFloat() * fh; val r = u * (.012f + .016f * chance.nextFloat())
                c.save(); c.rotate(chance.nextFloat() * 360, x, y); when (i % 3) { 0 -> c.drawRect(x - r, y - r * .5f, x + r, y + r * .5f, q); 1 -> c.drawCircle(x, y, r * .6f, q); else -> c.drawPath(Path().apply { moveTo(x - r, y); quadTo(x - r * .4f, y - r * 1.6f, x, y); quadTo(x + r * .4f, y + r * 1.6f, x + r, y) }, Paint(q).apply { style = Paint.Style.STROKE; strokeWidth = r * .5f }) }; c.restore() }
            "hearts" -> repeat(n) { i -> c.drawPath(heart(chance.nextFloat() * fw, chance.nextFloat() * fh, u * (.012f + .025f * chance.nextFloat())), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = all[i % all.size]; alpha = 110 + chance.nextInt(145) }) }
            "stars" -> repeat(n) { i -> c.drawPath(star(chance.nextFloat() * fw, chance.nextFloat() * fh, u * (.01f + .025f * chance.nextFloat()), .22f, 4), Paint(Paint.ANTI_ALIAS_FLAG).apply { color = all[i % all.size]; alpha = 120 + chance.nextInt(135) }) }
            "petals" -> repeat(n) { i -> val q = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = all[i % all.size]; alpha = 130 + chance.nextInt(120) }; val x = chance.nextFloat() * fw; val y = chance.nextFloat() * fh; val r = u * (.015f + .02f * chance.nextFloat())
                c.save(); c.rotate(chance.nextFloat() * 360, x, y); c.drawPath(Path().apply { moveTo(x, y - r); quadTo(x + r * .9f, y - r * .2f, x, y + r); quadTo(x - r * .9f, y - r * .2f, x, y - r); close() }, q); c.restore() }
            "snow" -> repeat(n) { val x = chance.nextFloat() * fw; val y = chance.nextFloat() * fh; val r = u * (.012f + .022f * chance.nextFloat()); val q = pen(r * .16f).apply { alpha = 150 + chance.nextInt(105) }
                for (k in 0 until 6) { val t = (k * PI / 3).toFloat(); val ex = x + r * kotlin.math.cos(t); val ey = y + r * sin(t); c.drawLine(x, y, ex, ey, q)
                    for (v in listOf(-.6f, .6f)) c.drawLine(x + r * .6f * kotlin.math.cos(t), y + r * .6f * sin(t), x + r * .6f * kotlin.math.cos(t) + r * .3f * kotlin.math.cos(t + v), y + r * .6f * sin(t) + r * .3f * sin(t + v), q) } }
            "film" -> { c.drawRect(0f, 0f, fw, fh, p); val e = Paint(Paint.ANTI_ALIAS_FLAG).apply { xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.CLEAR) }
                if (fh > fw) { val g = fw * .9f; var y = g * .3f; while (y < fh) { c.drawRoundRect(RectF(fw * .25f, y, fw * .75f, y + g * .5f), fw * .1f, fw * .1f, e); y += g } }
                else { val g = fh * .9f; var x = g * .3f; while (x < fw) { c.drawRoundRect(RectF(x, fh * .25f, x + g * .5f, fh * .75f), fh * .1f, fh * .1f, e); x += g } } }
            "brush" -> { val lines = 26; for (i in 0 until lines) { val y = fh * (.12f + .76f * i / (lines - 1)); val l = fw * .09f * chance.nextFloat(); val r = fw * (1 - .10f * chance.nextFloat())
                c.drawLine(l + fh * .06f, y, r - fh * .06f, y + fh * .03f * (chance.nextFloat() - .5f), pen(fh * (.045f + .03f * chance.nextFloat()))) } }
            "torn" -> c.drawPath(Path().apply { moveTo(0f, fh); lineTo(0f, fh * .4f); var x = 0f; while (x < fw) { x += u * (.05f + .1f * chance.nextFloat()); lineTo(minOf(x, fw), fh * (.15f + .4f * chance.nextFloat())) }; lineTo(fw, fh); close() }, p)
            "tape" -> { p.alpha = 190; c.drawPath(Path().apply { moveTo(0f, 0f); lineTo(fw, 0f); var y = 0f; var o = 0; while (y < fh) { y += fh / 8; lineTo(if (o++ % 2 == 0) fw * .96f else fw, minOf(y, fh)) }; lineTo(0f, fh); y = fh; while (y > 0) { y -= fh / 8; lineTo(if (o++ % 2 == 0) fw * .04f else 0f, maxOf(y, 0f)) }; close() }, p) }
            "bars" -> { val g = fw / n; for (i in 0 until n) { val k = .2f + .8f * kotlin.math.abs(sin(i * 1.7f) * kotlin.math.cos(i * .6f)); c.drawRoundRect(RectF(i * g + g * .18f, fh / 2 - fh / 2 * k, i * g + g * .82f, fh / 2 + fh / 2 * k), g * .3f, g * .3f, p) } }
            "leaves" -> { val q = pen(u * .006f); for (side in 0..1) { c.save(); if (side == 1) c.scale(-1f, 1f, fw / 2, 0f); c.drawPath(Path().apply { moveTo(fw * .02f, fh * .98f); quadTo(fw * .02f, fh * .4f, fw * .44f, fh * .06f) }, q)
                for (i in 1..9) { val t = i / 10f; val x = (1 - t) * (1 - t) * fw * .02f + 2 * (1 - t) * t * fw * .02f + t * t * fw * .44f; val y = (1 - t) * (1 - t) * fh * .98f + 2 * (1 - t) * t * fh * .4f + t * t * fh * .06f; val r = u * .13f * (1.15f - t * .6f)
                    for (v in listOf(-1f, 1f)) { c.save(); c.rotate(-70 + 60 * t + v * 48, x, y); c.drawPath(Path().apply { moveTo(x, y); quadTo(x + r * .5f, y - r * .34f, x + r, y); quadTo(x + r * .5f, y + r * .34f, x, y) }, p); c.restore() } }; c.restore() } }
            "vignette" -> c.drawRect(0f, 0f, fw, fh, Paint().apply { shader = android.graphics.RadialGradient(fw / 2, fh / 2, kotlin.math.hypot(fw, fh) / 2, intArrayOf(0, 0, a), floatArrayOf(0f, .45f, 1f), android.graphics.Shader.TileMode.CLAMP) })
            else -> return b
        }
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
        fun edge(kind: String, at: Float) {
            // A caption that follows another one begins half there, so that it does not blink.
            val k = if (kind == "fade" && s.optBoolean("caption")) .5f + at / 2 else at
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
