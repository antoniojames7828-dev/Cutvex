package com.example.kineo_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.opengl.GLES30.*
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.PoseLandmark
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.Segmenter
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import org.json.JSONArray
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.sqrt

/** Reads a small copy of a GPU picture back, top row first. */
internal fun snapshot(t: Tex, w: Int, h: Int, copy: Program, pool: TexPool): ByteBuffer {
    val small = pool.take(w, h)
    small.target(); glDisable(GL_BLEND)
    // Upside down on purpose: OpenGL reads from the bottom row.
    val flip = FloatArray(16).also { android.opengl.Matrix.setIdentityM(it, 0); it[5] = -1f; it[13] = 1f }
    copy.use().bind("image", 0, t.id).bind("under", 1, t.id).bind("maskImage", 2, t.id).set("opacity", 1f).set("radius", 0f).set("border", 0f)
        .set("shadow", 0f).set("blend", 0).set("maskType", 0).draw(texMatrix = flip)
    val b = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder())
    glPixelStorei(GL_PACK_ALIGNMENT, 1)
    glReadPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, b)
    pool.give(small)
    return b
}

/** People, faces, light and noise for one layer. Everything runs on the phone. */
class Smart(private val context: Context, private val pool: TexPool, private val copy: Program) {
    private val program = Program(context, "smart.frag")
    private var segmenter: Segmenter? = null
    private val masks = LinkedHashMap<String, Tex>()

    /** While playing, the newest finished mask is used and the next one is made on another thread. */
    @Volatile var live = false
    private val worker by lazy { java.util.concurrent.Executors.newSingleThreadExecutor() }
    private val busy = java.util.concurrent.atomic.AtomicBoolean(false)
    private val fresh = java.util.concurrent.ConcurrentHashMap<String, Triple<Int, Int, ByteBuffer>>()
    private val moving = HashMap<String, Tex>()

    fun needed(l: JSONObject) = l.optJSONObject("look")?.let { k -> KEYS.any { k.has(it) } } ?: false

    fun apply(t: Tex, l: JSONObject): Tex {
        val look = l.getJSONObject("look")
        val shape = look.optJSONObject("body")?.takeIf { b -> SHAPES.any { b.optDouble(it, 0.0) != 0.0 } }
        val first = if (KEYS.any { it != "body" && look.has(it) }) light(t, l, look) else t
        val pose = shape?.optJSONArray("track")?.let { bodyAt(it, frameTime(l)) } ?: return if (first === t) copied(t) else first
        val out = pool.take(t.width, t.height)
        out.target(); glDisable(GL_BLEND)
        reshape.use().bind("image", 0, first.id).set("aspect", t.width.toFloat() / t.height)
            .set("shoulder", pose[0], 1 - pose[1]).set("hip", pose[2], 1 - pose[3]).set("reach", pose[4])
            .set("levels", 1 - pose[5], 1 - pose[3], 1 - pose[6], pose[7])
        for (n in SHAPES) reshape.set(n, shape.optDouble(n, 0.0).toFloat())
        reshape.draw()
        if (first !== t) pool.give(first)
        return out
    }
    private fun frameTime(l: JSONObject) = l.optLong("frameTimeUs", l.getLong("sourceTimeUs"))
    private val reshape by lazy { Program(context, "body.frag") }

    private fun copied(t: Tex): Tex {
        val out = pool.take(t.width, t.height)
        out.target(); glDisable(GL_BLEND)
        copy.use().bind("image", 0, t.id).bind("under", 1, t.id).bind("maskImage", 2, t.id).set("opacity", 1f).set("radius", 0f).set("border", 0f)
            .set("shadow", 0f).set("blend", 0).set("maskType", 0).draw()
        return out
    }

    /** The body between two looks at the video, so that the shape follows without jumps. */
    private fun bodyAt(track: JSONArray, us: Long): FloatArray? {
        if (track.length() == 0) return null
        fun at(i: Int) = track.getJSONObject(i).getJSONArray("p").let { a -> FloatArray(8) { a.getDouble(it).toFloat() } }
        var i = 0
        while (i + 1 < track.length() && track.getJSONObject(i + 1).getLong("t") <= us) i++
        val t0 = track.getJSONObject(i).getLong("t")
        if (i + 1 >= track.length()) return at(i)
        val t1 = track.getJSONObject(i + 1).getLong("t"); val f = ((us - t0).toFloat() / (t1 - t0)).coerceIn(0f, 1f)
        val a = at(i); val b = at(i + 1)
        return FloatArray(8) { a[it] + (b[it] - a[it]) * f }
    }

    private fun light(t: Tex, l: JSONObject, look: JSONObject): Tex {
        val cut = look.optJSONObject("cutout")
        val person = if (cut != null) mask(t, l.getString("clipId"), "${l.getString("source")} ${l.getLong("sourceTimeUs")}") else null
        val boxes = faces(look.optJSONArray("faces"), frameTime(l))
        val skin = look.optJSONObject("retouch"); val lamp = look.optJSONObject("light")
        val out = pool.take(t.width, t.height)
        out.target(); glDisable(GL_BLEND)
        program.use().bind("image", 0, t.id).bind("person", 1, (person ?: t).id)
            .set("texel", 1f / t.width, 1f / t.height)
            .set("cutout", if (person == null) 0f else 1f).set("soften", (cut?.optDouble("soft", .2) ?: 0.0).toFloat())
            .set("faceCount", boxes.size)
            .set("privacy", when (look.optString("privacy")) { "mosaic" -> 1; "blur" -> 2; else -> 0 })
            .set("smoothSkin", (skin?.optDouble("smooth", 0.0) ?: 0.0).toFloat()).set("brighten", (skin?.optDouble("brighten", 0.0) ?: 0.0).toFloat())
            .set("gain", look.optJSONObject("flicker")?.let { gain(it.getJSONArray("gain"), frameTime(l)) } ?: 1f)
            .set("denoise", look.optDouble("denoise", 0.0).toFloat())
            .set("light", (lamp?.optDouble("x", .3) ?: .5).toFloat(), 1 - (lamp?.optDouble("y", .2) ?: .5).toFloat(),
                (lamp?.optDouble("strength", 0.0) ?: 0.0).toFloat(), (lamp?.optDouble("size", .5) ?: .5).toFloat())
        val c = try { Color.parseColor(lamp?.optString("color", "#FFFFFF") ?: "#FFFFFF") } catch (_: Exception) { Color.WHITE }
        program.set("lightColor", Color.red(c) / 255f, Color.green(c) / 255f, Color.blue(c) / 255f)
        for ((i, b) in boxes.withIndex()) program.set("faces[$i]", b[0], 1 - b[1], b[2], b[3])
        program.draw()
        return out
    }

    /** Where people are in this picture, for the effects around a body. */
    fun people(t: Tex, l: JSONObject): Tex? = mask(t, l.getString("clipId") + " fx", "${l.optString("source")} ${l.optLong("sourceTimeUs")} ${l.optLong("localUs")} fx ${l.getString("clipId")}")

    /** Where people are, 0 to 255 for every point of a 256-wide picture. */
    private fun mask(t: Tex, clip: String, key: String): Tex? {
        masks[key]?.let { return it }
        return try {
            if (live) {
                fresh.remove(clip)?.let { (w, h, px) -> moving.put(clip, Tex(w, h, px))?.release() }
                val last = moving[clip]
                if (!busy.getAndSet(true)) {
                    val b = picture(t)
                    worker.execute { try { fresh[clip] = find(b) } catch (e: Exception) { Log.e("Cutvex", "segmentation", e) } finally { busy.set(false) } }
                }
                if (last != null) return last
            }
            val (w, h, px) = find(picture(t))
            Tex(w, h, px).also { masks[key] = it; while (masks.size > 6) masks.remove(masks.keys.first())!!.release() }
        } catch (e: Exception) { Log.e("Cutvex", "segmentation", e); null }
    }

    private fun picture(t: Tex): Bitmap {
            val w = 256; val h = maxOf(32, 256 * t.height / t.width / 2 * 2).coerceAtMost(512)
            val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            b.copyPixelsFromBuffer(snapshot(t, w, h, copy, pool))
            return b
    }

    @Synchronized
    private fun find(b: Bitmap): Triple<Int, Int, ByteBuffer> {
            val s = segmenter ?: Segmentation.getClient(SelfieSegmenterOptions.Builder().setDetectorMode(SelfieSegmenterOptions.SINGLE_IMAGE_MODE).build()).also { segmenter = it }
            val m = Tasks.await(s.process(InputImage.fromBitmap(b, 0)), 5, TimeUnit.SECONDS)
            val px = ByteBuffer.allocateDirect(m.width * m.height * 4)
            val v = m.buffer.order(ByteOrder.nativeOrder()); v.rewind()
            for (y in 0 until m.height) for (x in 0 until m.width) {
                val a = (v.float * 255).toInt().coerceIn(0, 255).toByte()
                val at = ((m.height - 1 - y) * m.width + x) * 4
                px.put(at, a).put(at + 1, a).put(at + 2, a).put(at + 3, -1)
            }
            px.position(0)
            return Triple(m.width, m.height, px)
    }

    /** Flat list of time and strength. */
    private fun gain(a: JSONArray, us: Long): Float {
        var lo = 0; var hi = a.length() / 2 - 1
        if (hi < 0) return 1f
        while (lo < hi) { val m = (lo + hi + 1) / 2; if (a.getDouble(m * 2) <= us + 1000) lo = m else hi = m - 1 }
        return a.getDouble(lo * 2 + 1).toFloat()
    }

    /** Boxes between two looks at the video are blended, so they follow smoothly. */
    private fun faces(track: JSONArray?, us: Long): List<FloatArray> {
        if (track == null || track.length() == 0) return emptyList()
        var i = 0
        while (i + 1 < track.length() && track.getJSONObject(i + 1).getLong("t") <= us) i++
        fun boxes(k: Int) = track.getJSONObject(k).getJSONArray("b").let { a -> (0 until minOf(6, a.length())).map { n -> a.getJSONArray(n).let { q -> FloatArray(4) { j -> q.getDouble(j).toFloat() } } } }
        val a = boxes(i)
        if (i + 1 >= track.length()) return a
        val b = boxes(i + 1)
        val t0 = track.getJSONObject(i).getLong("t"); val t1 = track.getJSONObject(i + 1).getLong("t")
        val f = ((us - t0).toFloat() / (t1 - t0)).coerceIn(0f, 1f)
        if (a.isEmpty()) return if (f > .5f) b else a
        return a.map { p ->
            val n = b.minByOrNull { abs(it[0] - p[0]) + abs(it[1] - p[1]) }?.takeIf { abs(it[0] - p[0]) + abs(it[1] - p[1]) < .3f }
            if (n == null) p else FloatArray(4) { p[it] + (n[it] - p[it]) * f }
        }
    }

    fun release() { worker.shutdown(); masks.values.forEach { it.release() }; masks.clear(); moving.values.forEach { it.release() }; moving.clear(); segmenter?.close(); segmenter = null }
    private companion object { val KEYS = listOf("cutout", "privacy", "retouch", "denoise", "light", "flicker", "body"); val SHAPES = listOf("slim", "waist", "legs", "wide") }
}

/** Looks through a video once and reports what it found. Runs on a worker thread. */
class Analysis(private val context: Context, private val source: String, private val image: Boolean) {
    private val egl = Egl()
    private val pool = TexPool()
    private val copy = Program(context, "layer.frag")
    private val picture: Picture =
        if (image) StillPicture(context, Uri.parse(source), 960) else VideoPicture(context, Uri.parse(source), Program(context, "video.frag"), 960)

    private fun bitmap(us: Long, side: Int): Bitmap? {
        val t = picture.at(us, false) ?: return null
        val k = minOf(1f, side.toFloat() / maxOf(t.width, t.height))
        val w = maxOf(32, (t.width * k).toInt()); val h = maxOf(32, (t.height * k).toInt())
        return Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { it.copyPixelsFromBuffer(snapshot(t, w, h, copy, pool)) }
    }

    /** [{t, b: [[centre x, centre y, half width, half height]]}] as fractions of the picture. */
    fun faces(from: Long, to: Long): String {
        val finder = FaceDetection.getClient(FaceDetectorOptions.Builder().setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_ACCURATE).setMinFaceSize(.06f).build())
        val out = JSONArray()
        try {
            val step = maxOf(133333L, (to - from) / 600)
            var t = from
            while (t <= to) {
                val b = bitmap(t, 640) ?: break
                val found = Tasks.await(finder.process(InputImage.fromBitmap(b, 0)), 10, TimeUnit.SECONDS)
                val boxes = JSONArray()
                for (f in found) f.boundingBox.let { r ->
                    boxes.put(JSONArray(listOf(r.exactCenterX().toDouble() / b.width, r.exactCenterY().toDouble() / b.height, r.width() * .58 / b.width, r.height() * .66 / b.height)))
                }
                out.put(JSONObject().put("t", stamp(t)).put("b", boxes))
                if (image) break
                t += step
            }
        } finally { finder.close() }
        return out.toString()
    }

    /**
     * Where one standing person is: [{t, p: [shoulders x, y, hips x, y, reach, top of the head, ankles, 1 when the legs are seen]}],
     * as fractions of the picture with y down; the reach counts in heights of the picture.
     */
    fun body(from: Long, to: Long): String {
        val finder = PoseDetection.getClient(PoseDetectorOptions.Builder()
            .setDetectorMode(if (image) PoseDetectorOptions.SINGLE_IMAGE_MODE else PoseDetectorOptions.STREAM_MODE)
            .setPreferredHardwareConfigs(PoseDetectorOptions.CPU).build())   // the graphics chip is busy with the preview
        val out = JSONArray(); var calm: DoubleArray? = null
        try {
            val step = maxOf(133333L, (to - from) / 500)
            var t = from
            while (t <= to) {
                val b = bitmap(t, 512) ?: break
                val pose = Tasks.await(finder.process(InputImage.fromBitmap(b, 0)), 20, TimeUnit.SECONDS)
                fun mark(i: Int) = pose.getPoseLandmark(i)?.takeIf { it.inFrameLikelihood > .5f }?.position
                fun middle(i: Int, k: Int): DoubleArray? { val p = mark(i) ?: return null; val q = mark(k) ?: return null; return doubleArrayOf((p.x + q.x) / 2.0 / b.width, (p.y + q.y) / 2.0 / b.height) }
                val s = middle(PoseLandmark.LEFT_SHOULDER, PoseLandmark.RIGHT_SHOULDER); val h = middle(PoseLandmark.LEFT_HIP, PoseLandmark.RIGHT_HIP)
                val nose = mark(PoseLandmark.NOSE)
                if (s != null && h != null && h[1] > s[1]) {
                    val l = mark(PoseLandmark.LEFT_SHOULDER)!!; val r = mark(PoseLandmark.RIGHT_SHOULDER)!!
                    val reach = maxOf(1.15 * abs(l.x - r.x) / b.height, .62 * (h[1] - s[1]))
                    val head = if (nose != null) nose.y / b.height - (s[1] - nose.y / b.height) * .95 else s[1] - (h[1] - s[1]) * .55
                    val feet = middle(PoseLandmark.LEFT_ANKLE, PoseLandmark.RIGHT_ANKLE)
                    val now = doubleArrayOf(s[0], s[1], h[0], h[1], reach, head.coerceIn(0.0, 1.0), feet?.get(1) ?: 1.0, if (feet != null) 1.0 else 0.0)
                    // The finder trembles a little; the shape must not.
                    val v = calm?.let { c -> DoubleArray(8) { i -> if (abs(now[0] - c[0]) > .12) now[i] else c[i] + (now[i] - c[i]) * .45 } } ?: now
                    calm = v
                    out.put(JSONObject().put("t", stamp(t)).put("p", JSONArray(v.map { Math.round(it * 1e4) / 1e4 })))
                }
                if (image) break
                t += step
            }
        } finally { finder.close() }
        return out.toString()
    }

    /** When the frame that was read last really begins. */
    private fun stamp(asked: Long) = (picture as? VideoPicture)?.time?.takeIf { it >= 0 } ?: asked
    private val step get() = (picture as? VideoPicture)?.frameUs ?: 33333L

    private fun gray(us: Long, w: Int, h: Int): FloatArray? {
        val t = picture.at(us, false) ?: return null
        val b = snapshot(t, w, h, copy, pool)
        return FloatArray(w * h) { ((b.get(it * 4).toInt() and 255) * .3f + (b.get(it * 4 + 1).toInt() and 255) * .59f + (b.get(it * 4 + 2).toInt() and 255) * .11f) }
    }

    private fun size(side: Int): Pair<Int, Int> {
        val t = picture.at(0, false) ?: throw IllegalStateException("the video cannot be read")
        return if (t.width >= t.height) side to maxOf(16, side * t.height / t.width) else maxOf(16, side * t.width / t.height) to side
    }

    /** Follows the patch around (x, y) through the video. Flat list of time, x, y, size (1 at the start) and turn in degrees. */
    fun track(from: Long, to: Long, x: Double, y: Double, size: Double): DoubleArray {
        val (w, h) = size(320)
        val r = (size * minOf(w, h) / 2).toInt().coerceIn(7, 40)
        var px = (x * w).toInt().coerceIn(r, w - r - 1); var py = (y * h).toInt().coerceIn(r, h - r - 1)
        val side = 2 * r + 1
        val first = gray(from, w, h) ?: throw IllegalStateException("the video cannot be read")
        fun patch(g: FloatArray, cx: Int, cy: Int) = FloatArray(side * side) { g[(cy - r + it / side) * w + cx - r + it % side] }.also { p ->
            val m = p.average().toFloat(); var n = 1e-3f
            for (i in p.indices) { p[i] -= m; n += p[i] * p[i] }
            n = sqrt(n); for (i in p.indices) p[i] /= n
        }
        val ox = px; val oy = py
        /** The first look, as it appears when the thing has become [s] times as large and has turned by [a]. */
        fun seen(s: Float, a: Float): FloatArray {
            val c = kotlin.math.cos(a) / s; val d = kotlin.math.sin(a) / s
            return FloatArray(side * side) {
                val i = it % side - r; val j = it / side - r
                val sx = (ox + i * c + j * d).coerceIn(0f, w - 1.01f); val sy = (oy - i * d + j * c).coerceIn(0f, h - 1.01f)
                val x0 = sx.toInt(); val y0 = sy.toInt(); val fx = sx - x0; val fy = sy - y0; val q = y0 * w + x0
                (first[q] * (1 - fx) + first[q + 1] * fx) * (1 - fy) + (first[q + w] * (1 - fx) + first[q + w + 1] * fx) * fy
            }.also { p -> val m = p.average().toFloat(); var n = 1e-3f; for (i in p.indices) { p[i] -= m; n += p[i] * p[i] }; n = sqrt(n); for (i in p.indices) p[i] /= n }
        }
        fun alike(p: FloatArray, q: FloatArray): Float { var s = 0f; for (i in p.indices) s += p[i] * q[i]; return s }
        var large = 1f; var turned = 0f
        var original = patch(first, px, py); var model = original
        val out = ArrayList<Double>()
        fun put(t: Long) { out.add(t.toDouble()); out.add(px.toDouble() / w); out.add(py.toDouble() / h); out.add(large.toDouble()); out.add(Math.toDegrees(turned.toDouble())) }
        put(from)
        var vx = 0; var vy = 0; var lost = 0
        val step = 66667L
        var t = from + step
        while (t <= to) {
            val g = gray(t, w, h) ?: break
            var best = -1f; var bx = px; var by = py
            val reach = 22 + lost * 10
            fun test(cx: Int, cy: Int, every: Int) {
                if (cx < r || cy < r || cx > w - r - 1 || cy > h - r - 1) return
                var s = 0f; var sum = 0f; var sq = 0f; var n = 0; var both = 0f
                var i = 0
                while (i < side * side) {
                    val v = g[(cy - r + i / side) * w + cx - r + i % side]
                    s += v * model[i]; both += model[i]; sum += v; sq += v * v; n++
                    i += every
                }
                val dev = sqrt(maxOf(1e-3f, sq - sum * sum / n)) / sqrt(n.toFloat() / (side * side)) * sqrt(n.toFloat() / (side * side))
                val score = (s - both * sum / n) * sqrt(side * side / n.toFloat()) / dev
                if (score > best) { best = score; bx = cx; by = cy }
            }
            for (dy in -reach..reach step 3) for (dx in -reach..reach step 3) test(px + vx + dx, py + vy + dy, 5)
            val mx = bx; val my = by; best = -1f
            for (dy in -3..3) for (dx in -3..3) test(mx + dx, my + dy, 1)
            if (best > .55f) {
                vx = ((bx - px) * .7f).toInt(); vy = ((by - py) * .7f).toInt()
                px = bx; py = by; lost = 0
                // Learns slow changes but never forgets the first look.
                val now = patch(g, px, py)
                // Has it come closer or turned? Only a clear gain counts, or the layer would tremble.
                var top = alike(original, now) + .004f; var ns = large; var na = turned
                for (ds in SIZES) for (da in TURNS) if (ds != 1f || da != 0f) {
                    val sz = (large * ds).coerceIn(.35f, 3f); val v = alike(seen(sz, turned + da), now)
                    if (v > top) { top = v; ns = sz; na = turned + da }
                }
                if (ns != large || na != turned) { large = ns; turned = na; original = seen(large, turned) }
                model = FloatArray(model.size) { original[it] * .5f + model[it] * .3f + now[it] * .2f }
            } else { lost++; vx = 0; vy = 0; if (lost > 12) break }
            if (lost == 0) put(stamp(t))
            t += step
        }
        return out.toDoubleArray()
    }

    /**
     * Camera shake: how far every frame has to move to follow a calm path.
     * Flat list of time, x, y as fractions of the picture, and degrees.
     */
    fun steady(from: Long, to: Long): DoubleArray {
        val (w, h) = size(320)
        val times = ArrayList<Long>(); val xs = ArrayList<Float>(); val ys = ArrayList<Float>(); val turns = ArrayList<Float>()
        var before = gray(from, w, h) ?: throw IllegalStateException("the video cannot be read")
        var x = 0f; var y = 0f; var a = 0f
        times.add(stamp(from)); xs.add(0f); ys.add(0f); turns.add(0f)
        var t = from + step
        while (t <= to) {
            val g = gray(t, w, h) ?: break
            if (stamp(t) <= times.last()) { t += step; continue }   // the same frame again
            val (dx, dy, da) = shift(before, g, w, h)
            x += dx; y += dy; a += da
            times.add(stamp(t)); xs.add(x); ys.add(y); turns.add(a)
            before = g
            t += step
        }
        val out = ArrayList<Double>()
        for (i in times.indices) {
            var sx = 0f; var sy = 0f; var sa = 0f; var n = 0f
            for (k in maxOf(0, i - 30)..minOf(times.size - 1, i + 30)) { val q = (k - i) / 14f; val e = exp(-q * q); sx += xs[k] * e; sy += ys[k] * e; sa += turns[k] * e; n += e }
            out.add(times[i].toDouble())
            out.add(((sx / n - xs[i]) / w).toDouble().coerceIn(-.07, .07)); out.add(((sy / n - ys[i]) / h).toDouble().coerceIn(-.07, .07))
            out.add(Math.toDegrees((sa / n - turns[i]).toDouble()).coerceIn(-1.8, 1.8))
        }
        return out.toDoubleArray()
    }

    /** How bright every frame is. Flat list of time and brightness, 0 to 255. */
    fun brightness(from: Long, to: Long): DoubleArray {
        val out = ArrayList<Double>(); var last = -1L
        var t = from
        while (t <= to) { val g = gray(t, 32, 32) ?: break; if (stamp(t) > last) { last = stamp(t); out.add(last.toDouble()); out.add(g.average()) }; t += step }
        return out.toDoubleArray()
    }

    /** The movement and the tilt most parts of the picture agree on: pixels, pixels and radians. */
    private fun shift(a: FloatArray, b: FloatArray, w: Int, h: Int): Triple<Float, Float, Float> {
        val r = 7; val reach = 9; val edge = r + reach + 2; val across = 6; val down = 5
        val vx = FloatArray(across * down); val vy = FloatArray(vx.size); val px = FloatArray(vx.size); val py = FloatArray(vx.size); var n = 0
        for (gy in 0 until down) for (gx in 0 until across) {
            // The strongest corner of this part: a plain wall or a straight edge does not tell where it went.
            var strong = 900f; var cx = -1; var cy = 0
            for (y in h * gy / down until h * (gy + 1) / down step 4) for (x in w * gx / across until w * (gx + 1) / across step 4) {
                if (x < edge || y < edge || x >= w - edge || y >= h - edge) continue
                var xx = 0f; var yy = 0f; var xy = 0f
                for (j in -r..r step 2) for (i in -r..r step 2) { val q = (y + j) * w + x + i; val dx = a[q + 1] - a[q - 1]; val dy = a[q + w] - a[q - w]; xx += dx * dx; yy += dy * dy; xy += dx * dy }
                val e = (xx + yy) / 2 - sqrt((xx - yy) * (xx - yy) / 4 + xy * xy)
                if (e > strong) { strong = e; cx = x; cy = y }
            }
            if (cx < 0) continue
            fun cost(dx: Int, dy: Int): Float { var s = 0f; for (j in -r..r) for (i in -r..r) s += abs(a[(cy + j) * w + cx + i] - b[(cy + j + dy) * w + cx + i + dx]); return s }
            var best = Float.MAX_VALUE; var bx = 0; var by = 0
            for (dy in -reach..reach) for (dx in -reach..reach) { val c = cost(dx, dy); if (c < best) { best = c; bx = dx; by = dy } }
            fun fine(l: Float, c: Float, m: Float) = if (l + m - 2 * c <= 0) 0f else ((l - m) / (2 * (l + m - 2 * c))).coerceIn(-.5f, .5f)
            vx[n] = bx + fine(cost(bx - 1, by), best, cost(bx + 1, by)); vy[n] = by + fine(cost(bx, by - 1), best, cost(bx, by + 1))
            px[n] = cx - w / 2f; py[n] = cy - h / 2f; n++
        }
        if (n < 3) return Triple(0f, 0f, 0f)
        val mx = vx.copyOf(n).sorted()[n / 2]; val my = vy.copyOf(n).sorted()[n / 2]
        var found = Triple(mx, my, 0f)
        // Parts that move on their own, such as people, are left out more strictly each time.
        for (limit in floatArrayOf(-1f, 1f, .6f)) {
            val good = (0 until n).filter {
                abs(vx[it] - mx) < 3.5f && abs(vy[it] - my) < 3.5f && (limit < 0 || kotlin.math.hypot(vx[it] - (found.first - found.third * py[it]), vy[it] - (found.second + found.third * px[it])) <= limit)
            }
            if (good.size < 5) break
            val cx = good.map { px[it] }.average().toFloat(); val cy = good.map { py[it] }.average().toFloat()
            val ux = good.map { vx[it] }.average().toFloat(); val uy = good.map { vy[it] }.average().toFloat()
            var cross = 0f; var size = 1e-3f
            for (i in good) { val x = px[i] - cx; val y = py[i] - cy; cross += x * (vy[i] - uy) - y * (vx[i] - ux); size += x * x + y * y }
            val tilt = (cross / size).coerceIn(-.05f, .05f)
            found = Triple(ux + tilt * cy, uy - tilt * cx, tilt)   // what the middle of the picture did
        }
        return found
    }

    /** Average red, green, blue, spread of brightness and saturation, 0 to 1. */
    fun colors(times: List<Long>): DoubleArray {
        val s = DoubleArray(6); var n = 0
        for (t in times) {
            val b = bitmap(t, 64) ?: continue
            val px = IntArray(b.width * b.height); b.getPixels(px, 0, b.width, 0, 0, b.width, b.height)
            for (p in px) {
                val r = Color.red(p) / 255.0; val g = Color.green(p) / 255.0; val u = Color.blue(p) / 255.0; val y = .2126 * r + .7152 * g + .0722 * u
                s[0] += r; s[1] += g; s[2] += u; s[3] += y * y; s[4] += maxOf(r, g, u) - minOf(r, g, u); s[5] += y; n++
            }
        }
        check(n > 0) { "the picture cannot be read" }
        for (i in s.indices) s[i] = s[i] / n
        return doubleArrayOf(s[0], s[1], s[2], sqrt(maxOf(0.0, s[3] - s[5] * s[5])), s[4])
    }

    fun release() { picture.release(); pool.release(); egl.release() }
    private companion object { val SIZES = floatArrayOf(1f, .96f, 1.04f); val TURNS = floatArrayOf(0f, -.035f, .035f) }
}
