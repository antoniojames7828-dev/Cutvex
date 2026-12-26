package com.example.kineo_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.opengl.GLES30.*
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer

/** Applies crop, turn, flip and all colour work of one layer. */
class Looks(private val context: Context, private val pool: TexPool) {
    private val program = Program(context, "look.frag")
    private val curves = LinkedHashMap<String, Tex>()
    private val luts = HashMap<String, Pair<Int, Int>?>()

    fun needed(l: JSONObject): Boolean {
        val look = l.optJSONObject("look")
        return (l.optJSONObject("adjustments")?.length() ?: 0) > 0 || l.has("filter") ||
            look != null && KEYS.any { look.has(it) }
    }

    /** A new picture from the pool; the caller gives it back. */
    fun apply(t: Tex, l: JSONObject, timeUs: Long): Tex {
        val look = l.optJSONObject("look") ?: JSONObject()
        val crop = look.optJSONArray("crop")
        val left = crop?.getDouble(0)?.toFloat() ?: 0f; val top = crop?.getDouble(1)?.toFloat() ?: 0f
        val w = 1 - left - (crop?.getDouble(2)?.toFloat() ?: 0f); val h = 1 - top - (crop?.getDouble(3)?.toFloat() ?: 0f)
        val turn = ((look.optInt("turn") % 4) + 4) % 4
        val cw = maxOf(2, (t.width * w).toInt()); val ch = maxOf(2, (t.height * h).toInt())
        val out = if (turn % 2 == 0) pool.take(cw, ch) else pool.take(ch, cw)

        // From a corner of the result back to the source: flip, turn, crop.
        val m = FloatArray(16)
        android.opengl.Matrix.setIdentityM(m, 0)
        android.opengl.Matrix.translateM(m, 0, left, 1 - top - h, 0f)
        android.opengl.Matrix.scaleM(m, 0, w, h, 1f)
        android.opengl.Matrix.translateM(m, 0, .5f, .5f, 0f)
        android.opengl.Matrix.rotateM(m, 0, 90f * turn, 0f, 0f, 1f)
        android.opengl.Matrix.scaleM(m, 0, if (look.optBoolean("flipH")) -1f else 1f, if (look.optBoolean("flipV")) -1f else 1f, 1f)
        android.opengl.Matrix.translateM(m, 0, -.5f, -.5f, 0f)

        val a = l.optJSONObject("adjustments")
        val curve = look.optJSONObject("curves")?.let { curve(it) }
        val lut = look.optJSONObject("lut")?.let { lut(it.getString("path")) }
        val key = look.optJSONObject("key")
        val keyColor = key?.let { try { Color.parseColor(it.optString("color", "#28C840")) } catch (_: Exception) { Color.GREEN } } ?: 0
        val filter = l.optJSONObject("filter")
        val grade = filter?.let { Styles.grade(context, it.optString("id")) }
        out.target()
        glDisable(GL_BLEND)
        program.use().bind("image", 0, t.id).bind("curves", 1, (curve ?: t).id)
            .set("texel", 1f / t.width, 1f / t.height)
            .set("adj", *FloatArray(13) { a?.optDouble(ADJUST[it], 0.0)?.toFloat() ?: 0f })
            .set("hsl", *numbers(look.optJSONArray("hsl"), 24))
            .set("wheels", *numbers(look.optJSONArray("wheels"), 9))
            .set("key", if (key == null) 0f else 1f, Color.red(keyColor) / 255f, Color.green(keyColor) / 255f, Color.blue(keyColor) / 255f,
                (key?.optDouble("reach", .14) ?: 0.0).toFloat(), (key?.optDouble("soft", .06) ?: 0.0).toFloat())
            .set("spill", (key?.optDouble("spill", 1.0) ?: 0.0).toFloat())
            .set("filterId", if (grade != null) 99 else filter?.let { FILTERS.indexOf(it.optString("id")) }?.coerceAtLeast(0) ?: 0)
            .set("grade", *(grade ?: NONE))
            .set("filterMix", filter?.optDouble("intensity", 1.0)?.toFloat() ?: 0f)
            .set("curvesOn", if (curve == null) 0f else 1f)
            .set("lutMix", if (lut == null) 0f else look.getJSONObject("lut").optDouble("mix", 1.0).toFloat())
            .set("lutSize", (lut?.second ?: 2).toFloat())
            .set("time", (timeUs % 10000000) / 1e6f)
            .bind("lut", 2, lut?.first ?: 0, GL_TEXTURE_3D)
            .draw(texMatrix = m)
        return out
    }

    private fun numbers(a: JSONArray?, n: Int) = FloatArray(n) { a?.optDouble(it, 0.0)?.toFloat() ?: 0f }

    /** Curve points become a 256-step table; the main curve is applied before the colour curves. */
    private fun curve(c: JSONObject): Tex? {
        val key = c.toString()
        curves[key]?.let { return it }
        val main = table(c.optJSONArray("m"))
        val each = listOf("r", "g", "b").map { table(c.optJSONArray(it)) }
        val px = ByteBuffer.allocateDirect(1024)
        for (i in 0..255) {
            val m = (main[i] * 255).toInt().coerceIn(0, 255)
            for (t in each) px.put((t[m] * 255 + .5f).toInt().coerceIn(0, 255).toByte())
            px.put(-1)
        }
        px.position(0)
        val t = Tex(256, 1, px)
        curves[key] = t
        while (curves.size > 12) curves.remove(curves.keys.first())!!.release()
        return t
    }

    /** Smooth curve through the points that never overshoots (monotone cubic). */
    private fun table(points: JSONArray?): FloatArray {
        val p = (0 until (points?.length() ?: 0)).map { points!!.getJSONArray(it).let { q -> q.getDouble(0).toFloat() to q.getDouble(1).toFloat() } }
            .sortedBy { it.first }.distinctBy { it.first }
        if (p.size < 2) return FloatArray(256) { it / 255f }
        val n = p.size
        val slope = FloatArray(n - 1) { (p[it + 1].second - p[it].second) / (p[it + 1].first - p[it].first) }
        val tan = FloatArray(n) { if (it == 0) slope[0] else if (it == n - 1) slope[n - 2] else if (slope[it - 1] * slope[it] <= 0) 0f else 2 / (1 / slope[it - 1] + 1 / slope[it]) }
        return FloatArray(256) { i ->
            val x = i / 255f
            if (x <= p[0].first) p[0].second else if (x >= p[n - 1].first) p[n - 1].second else {
                val k = p.indexOfLast { it.first <= x }; val w = p[k + 1].first - p[k].first; val t = (x - p[k].first) / w
                val t2 = t * t; val t3 = t2 * t
                (2 * t3 - 3 * t2 + 1) * p[k].second + (t3 - 2 * t2 + t) * w * tan[k] + (-2 * t3 + 3 * t2) * p[k + 1].second + (t3 - t2) * w * tan[k + 1]
            }
        }
    }

    private fun lut(path: String): Pair<Int, Int>? = luts.getOrPut(path) {
        try {
            val (n, data) = Cube.read(File(path))
            val px = ByteBuffer.allocateDirect(data.size)
            px.put(data); px.position(0)
            val t = IntArray(1)
            glGenTextures(1, t, 0)
            glActiveTexture(GL_TEXTURE2); glBindTexture(GL_TEXTURE_3D, t[0])
            glPixelStorei(GL_UNPACK_ALIGNMENT, 1)
            glTexImage3D(GL_TEXTURE_3D, 0, GL_RGB8, n, n, n, 0, GL_RGB, GL_UNSIGNED_BYTE, px)
            glPixelStorei(GL_UNPACK_ALIGNMENT, 4)
            for (k in intArrayOf(GL_TEXTURE_MIN_FILTER, GL_TEXTURE_MAG_FILTER)) glTexParameteri(GL_TEXTURE_3D, k, GL_LINEAR)
            for (k in intArrayOf(GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T, GL_TEXTURE_WRAP_R)) glTexParameteri(GL_TEXTURE_3D, k, GL_CLAMP_TO_EDGE)
            t[0] to n
        } catch (e: Exception) { Log.e("Cutvex", "LUT $path", e); null }
    }

    fun release() {
        curves.values.forEach { it.release() }; curves.clear()
        luts.values.filterNotNull().forEach { glDeleteTextures(1, intArrayOf(it.first), 0) }; luts.clear()
    }

    companion object {
        private val KEYS = listOf("crop", "turn", "flipH", "flipV", "hsl", "curves", "wheels", "lut", "key")
        private val ADJUST = listOf("brightness", "contrast", "saturation", "vibrance", "highlights", "shadows",
            "temperature", "tint", "sharpen", "clarity", "texture", "vignette", "grain")
        private val NONE = FloatArray(27)
        /** The older filters, which have their own lines in look.frag. */
        private val FILTERS = listOf("", "mono", "noir", "sepia", "vintage", "warm", "cool", "vivid", "fade", "cinema",
            "film", "sunset", "forest", "candy", "cyber", "bleach", "dusk")
    }
}

/** Reads the .cube colour table format, 3D and 1D. */
object Cube {
    fun read(f: File): Pair<Int, ByteArray> {
        var n = 0; var flat = false
        val low = floatArrayOf(0f, 0f, 0f); val high = floatArrayOf(1f, 1f, 1f)
        val v = ArrayList<Float>()
        f.forEachLine { raw ->
            val s = raw.substringBefore('#').trim()
            if (s.isEmpty()) return@forEachLine
            val p = s.split(Regex("\\s+"))
            when {
                p[0] == "LUT_3D_SIZE" -> n = p[1].toInt()
                p[0] == "LUT_1D_SIZE" -> { n = p[1].toInt(); flat = true }
                p[0] == "DOMAIN_MIN" -> for (i in 0..2) low[i] = p[i + 1].toFloat()
                p[0] == "DOMAIN_MAX" -> for (i in 0..2) high[i] = p[i + 1].toFloat()
                p.size == 3 && (p[0][0].isDigit() || p[0][0] in "-.+") -> p.forEach { v.add(it.toFloat()) }
            }
        }
        fun b(x: Float) = (x * 255 + .5f).toInt().coerceIn(0, 255).toByte()
        if (flat) {
            require(n >= 2 && v.size == n * 3) { "the LUT file is incomplete" }
            val m = 33
            fun at(c: Int, i: Int): Byte { val x = i / (m - 1f) * (n - 1); val k = x.toInt().coerceAtMost(n - 2); return b(v[k * 3 + c] + (v[k * 3 + 3 + c] - v[k * 3 + c]) * (x - k)) }
            val d = ByteArray(m * m * m * 3); var o = 0
            for (z in 0 until m) for (y in 0 until m) for (x in 0 until m) { d[o++] = at(0, x); d[o++] = at(1, y); d[o++] = at(2, z) }
            return m to d
        }
        require(n in 2..128 && v.size == n * n * n * 3) { "the LUT file is incomplete" }
        require(low.all { it == 0f } && high.all { it == 1f }) { "this LUT uses an unusual range" }
        return n to ByteArray(v.size) { b(v[it]) }
    }
}

/** Masks painted by hand: brush strokes that keep or erase, and closed outlines. */
object Paint2 {
    fun mask(m: JSONObject, w: Int, h: Int): Bitmap {
        val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val c = Canvas(b)
        val strokes = m.optJSONArray("strokes") ?: return b
        // Starting with "erase" means the rest of the picture stays.
        if (strokes.length() > 0 && strokes.getJSONObject(0).optBoolean("erase")) c.drawColor(Color.WHITE)
        val soft = (m.optDouble("feather", 0.0) * minOf(w, h) * .25).toFloat()
        for (i in 0 until strokes.length()) {
            val o = strokes.getJSONObject(i); val pts = o.getJSONArray("points"); val n = pts.length() / 2
            if (n == 0) continue
            val closed = o.optBoolean("closed")
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.WHITE; style = if (closed) Paint.Style.FILL else Paint.Style.STROKE
                strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
                strokeWidth = (o.optDouble("width", .08) * minOf(w, h)).toFloat()
                if (soft > .5f) maskFilter = BlurMaskFilter(soft, BlurMaskFilter.Blur.NORMAL)
                if (o.optBoolean("erase")) xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OUT)
            }
            fun x(k: Int) = (pts.getDouble(k * 2) * w).toFloat()
            fun y(k: Int) = (pts.getDouble(k * 2 + 1) * h).toFloat()
            val path = Path()
            if (closed && n > 2 && o.optBoolean("smooth")) {
                // A smooth outline through every point.
                path.moveTo(x(0), y(0))
                for (k in 0 until n) {
                    val a = (k + n - 1) % n; val d = (k + 1) % n; val e = (k + 2) % n
                    path.cubicTo(x(k) + (x(d) - x(a)) / 6, y(k) + (y(d) - y(a)) / 6, x(d) - (x(e) - x(k)) / 6, y(d) - (y(e) - y(k)) / 6, x(d), y(d))
                }
            } else {
                path.moveTo(x(0), y(0))
                for (k in 1 until n) path.lineTo(x(k), y(k))
                if (n == 1) path.lineTo(x(0) + .1f, y(0))
            }
            if (closed) path.close()
            c.drawPath(path, p)
        }
        return b
    }
}
