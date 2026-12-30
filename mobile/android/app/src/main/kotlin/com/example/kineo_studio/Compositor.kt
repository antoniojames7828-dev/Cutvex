package com.example.kineo_studio

import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.opengl.GLES30.*
import android.opengl.Matrix
import android.util.Log
import org.json.JSONObject

/**
 * Draws one instant of the project. Preview and export both use this class, so what you see is what
 * you get. All methods must run on the thread that owns the OpenGL context.
 */
class Compositor(private val context: Context, private val exporting: Boolean = false) {
    init { Drawn.assets = context.applicationContext.assets }
    private val video = Program(context, "video.frag")
    private val layer = Program(context, "layer.frag")
    private val copy = Program(context, "copy.frag")
    private val effects by lazy { Effects(context, pool, copy, blur) }
    private val transitions = HashMap<String, Program>()   // one small program for each style, made when first used
    private val blur = Program(context, "blur.frag")
    private val pool = TexPool()
    private val looks = Looks(context, pool)
    private val smart = Smart(context, pool, layer)
    private val motion by lazy { Motion(context, pool) }
    private val pictures = HashMap<String, Picture>()
    private val broken = HashSet<String>()
    private val failed = HashSet<String>()        // could not be opened ahead
    private val since = HashMap<String, Long>()   // since when a clip is waited for
    private var late = false
    /** A frame of a video was shown that was not shown before. Always so without a video. */
    var fresh = true; private set
    private val seenUs = HashMap<String, Long>()

    /** What took the time, for the speed report. */
    val busy = Busy()
    /** Why the last picture could not be drawn in time. */
    var why = ""; private set
    /** Opens fewer files ahead: weak phones have few decoders. */
    var weak = false
    /** Light mode, see [Phone.lean]. */
    var lean = false
        set(v) { field = v; FILM = if (v) 110 else 120; side = if (v) 270f else 360f }
    /** How many frames of a repeating piece are kept, and how large. */
    private var FILM = 120
    private var side = 360f
    /** Prepares styles beside the drawing. Without it each is made when it is first used. */
    var maker: Maker? = null
        set(v) { field = v; effects.maker = v }
    /** Given for the preview: videos are then read on threads of their own, from light copies where there are some. */
    var reels: Egl? = null
    var copies: LightCopies? = null
    private val rooms = ArrayList<Room>(); private val empty = ArrayList<Room>()

    private fun reel(l: JSONObject, maxSide: Int): Reel {
        val source = l.getString("source")
        val room = synchronized(empty) { empty.removeLastOrNull() } ?: Room(context, reels!!).also { rooms.add(it) }
        // The video chip of a small phone may only serve one full video at a time: the second one is read by the processor.
        val gentle = lean && copies?.of(source) == null && pictures.values.any { it is Reel && it.original && !it.gentle && !it.handed }
        return Reel(context, Uri.parse(source), copies?.of(source), room, maxSide, gentle) { synchronized(empty) { empty.add(it) } }
    }

    /** What the videos are read from and what kept their threads busy, for the speed report. */
    fun videos(): List<String> = pictures.values.filterIsInstance<Reel>().map { r -> r.about + (if (r.original) copies?.about(r.source)?.let { ", $it" } ?: "" else "") + (r.busy.most()?.takeIf { it.second > 40 }?.let { ", ${it.first} ${it.second} ms" } ?: "") + ", ${r.ahead} frames ready" }
    /** New light copies are there: full files that are still open make room for them. */
    fun renew() { if (!live) for (k in pictures.keys.filter { (pictures[it] as? Reel)?.let { r -> r.original && copies?.of(r.source) != null } == true }) pictures.remove(k)!!.release() }
    fun calm() = pictures.values.forEach { (it as? Reel)?.busy?.clear() }

    private var tidied = Long.MIN_VALUE / 2
    private var background: Pair<String, Tex>? = null

    /** Live values while a finger moves a layer: clip id to x, y, scale and rotation changes. */
    @Volatile var nudge: JSONObject? = null
    /** While the timeline moves under a finger, a near picture at once is better than the exact one later. */
    @Volatile var hurry = false
    /** While playing, people are cut out with the newest mask that is ready, so that the picture never waits. */
    var live: Boolean
        get() = smart.live
        set(v) { smart.live = v }
    // ---- a short piece that repeats, such as a transition in its panel ----

    private class Kept(val tex: Tex) { var used = 0L }
    /** The frames of the videos in it, as small copies: from the second round on nothing has to be decoded or searched for again. */
    private val film = HashMap<String, java.util.TreeMap<Long, Kept>>()
    private var piece: Pair<Long, Long>? = null
    /** Set from the second round on. */
    var again = false
    private var apart = 30000L
    private var turn = 0L          // counts looks into the film, so that the frame nobody used for longest makes room

    /** The frames are kept when the piece stops or changes, because the next style is mostly tried on the same ones. [forget] lets go of them. */
    fun repeat(range: Pair<Long, Long>?, forget: Boolean = false) {
        // Whoever plays now begins somewhere else.
        for (k in pictures.keys.filter { (pictures[it] as? Reel)?.handed == true }) pictures.remove(k)!!.release()
        pictures.values.forEach { (it as? Reel)?.until = Long.MAX_VALUE }
        val fits = range?.takeIf { it.second - it.first <= 7000000 }
        if (fits != piece) { piece = fits; again = false; walks = null; complete = false }
        // Both videos of a long transition must fit.
        if (fits != null) apart = maxOf(30000L, (fits.second - fits.first) * 2 / FILM)
        if (forget) { film.values.forEach { all -> all.values.forEach { it.tex.release() } }; film.clear() }
    }

    /** The kept frame nearest to a moment, and how far away it is. */
    private fun nearest(key: String, us: Long): Pair<Long, Kept>? {
        val all = film[key] ?: return null
        val a = all.floorEntry(us); val b = all.higherEntry(us)
        return (if (a == null) b else if (b == null || us - a.key <= b.key - us) a else b)?.let { it.key to it.value }
    }

    /** True when the right frame is kept: this one, or one of two close neighbours. */
    private fun covered(key: String, us: Long): Boolean {
        val all = film[key] ?: return false
        val a = all.floorKey(us + 4000); val b = all.higherKey(us + 4000)
        return a != null && us - a < apart + 5000 || b != null && b - us < 12000 || a != null && b != null && b - a <= apart * 5 / 2
    }

    /** The kept frame for a moment, or null when it must be decoded. */
    private fun kept(key: String, us: Long): Tex? {
        val (at, k) = nearest(key, us) ?: return null
        // From the second round on the decoders fill the gaps in their own order, see [fill].
        if (!covered(key, us) && !(again && kotlin.math.abs(at - us) < 700000L)) return null
        keptUs = at; k.used = ++turn; return k.tex
    }

    private fun keep(key: String, us: Long, t: Tex) {
        if (piece == null) return
        val all = film.getOrPut(key) { java.util.TreeMap() }
        all.floorKey(us)?.let { if (us - it < apart - 5000) return }; all.ceilingKey(us)?.let { if (it - us < apart - 5000) return }
        // Pictures of 360 by 640 with 2 bytes for each dot: some 55 MB. In light mode some 28 MB.
        if (film.values.sumOf { it.size } >= FILM) {
            val (from, oldest) = film.entries.flatMap { f -> f.value.entries.map { f.value to it } }.minBy { it.second.value.used }.let { it.first to it.second.key }
            from.remove(oldest)?.tex?.release()
        }
        val k = minOf(1f, side / minOf(t.width, t.height))
        val copy = Tex(maxOf(2, (t.width * k).toInt()), maxOf(2, (t.height * k).toInt()), small = true)
        copy.target(); glDisable(GL_BLEND); simple(t.id).draw()
        all[us] = Kept(copy).also { it.used = ++turn }
    }

    /** Where a piece can begin at once: at its start, or up to where the transition begins when only that is kept. */
    fun soonest(timeline: NativeTimeline, range: Pair<Long, Long>): Long {
        if (film.isEmpty()) return range.first
        for (i in 0..16) {
            val us = range.first + i * 33333L
            if (us >= range.second) break
            val main = main(timeline, us)
            if (main.isNotEmpty() && main.all { val k = key(it); it.getString("type") != "video" || k != null && !it.optBoolean("reversed") && covered(k, it.getLong("sourceTimeUs")) }) return us
            if (main.size > 1) break
        }
        return range.first
    }

    private fun main(timeline: NativeTimeline, us: Long): List<JSONObject> {
        val layers = timeline.frameAt(us).getJSONArray("layers")
        return (0 until layers.length()).map { layers.getJSONObject(it) }.filter { it.getInt("trackIndex") == 0 }
    }

    private class Walk(val key: String, var at: Long, val to: Long) { var since = System.nanoTime(); var there = false }
    private var walks: ArrayList<Walk>? = null
    /** Everything is kept: the decoders have nothing more to do for this piece. */
    var complete = false; private set

    /**
     * While a piece repeats from its kept frames, the decoders have time. They go through it once more at their own speed, so that
     * frames for which the first round was too fast are there as well, and half a second before and after it: a transition or a
     * longer one chosen next moves the clips closer together and then finds its frames ready.
     */
    fun fill(timeline: NativeTimeline) {
        val p = piece ?: return
        if (complete || !again) return
        val now = System.nanoTime()
        val all = walks ?: ArrayList<Walk>().also { list ->
            walks = list
            // Which part of which video the piece shows, whether or not the first round got hold of any of it.
            val parts = LinkedHashMap<String, LongArray>(); val step = maxOf(33333L, (p.second - p.first) / 40)
            var at = p.first
            while (at < p.second + step) {
                for (l in main(timeline, minOf(at, p.second - 1000))) {
                    if (l.getString("type") != "video" || l.optBoolean("reversed")) continue
                    val k = key(l) ?: continue; val us = l.getLong("sourceTimeUs")
                    if (pictures[k] is Reel) parts.getOrPut(k) { longArrayOf(us, us) }.let { it[0] = minOf(it[0], us); it[1] = maxOf(it[1], us) }
                }
                at += step
            }
            val more = if ((p.second - p.first) * 2 / apart + 40 <= FILM) 550000L else 0L
            // The later clip first: its decoder stands nearest to where it has to go.
            for ((i, part) in parts.entries.withIndex().reversed()) {
                val k = part.key; var (from, to) = part.value
                // Only what is missing. Some room at the outer side is enough.
                if (i == 0 && more > 0 && !(0L..200000L step 40000L).all { covered(k, maxOf(0, from - it)) }) from = maxOf(0, from - more)
                if (i == parts.size - 1 && more > 0 && !(0L..200000L step 40000L).all { covered(k, to + it) }) to += more
                while (from < to && covered(k, from)) from += 33000
                while (to > from && covered(k, to)) to -= 33000
                if (from < to) list.add(Walk(k, from, to))
            }
        }
        val w = all.firstOrNull() ?: run { complete = true; return }
        val r = pictures[w.key] as? Reel ?: run { all.remove(w); return }
        val last = r.walk(if (w.there) null else w.at) { at, tex -> keep(w.key, at, tex) }
        w.there = true
        if (last >= 0) { w.at = last; w.since = now }
        else if (last == -2L || now - w.since > 3000000000L) w.at = Long.MAX_VALUE   // the end of the video, or it does not come
        if (w.at >= w.to) { all.remove(w); all.firstOrNull()?.since = now }
    }

    /** A clip cannot be read at all. */
    var onProblem: (String) -> Unit = {}

    /** Prepares the styles a project uses before they are needed, so that nothing stutters when they appear. */
    fun prepare(project: JSONObject) {
        val tracks = project.getJSONArray("tracks")
        for (t in 0 until tracks.length()) {
            val clips = tracks.getJSONObject(t).getJSONArray("clips")
            for (i in 0 until clips.length()) {
                val c = clips.getJSONObject(i)
                c.optJSONObject("transition")?.let { transition(it.optString("type")) }
                c.optJSONObject("look")?.optJSONObject("effect")?.let { effects.ready(it.optString("id")) }
            }
        }
    }

    /** Draws into the current window (or [into]) at [w] x [h]. */
    /** False when a clip is not ready yet while playing: the picture from before then stays on the screen and nothing waits. */
    fun draw(timeline: NativeTimeline, us: Long, w: Int, h: Int, into: Tex? = null): Boolean {
        late = false; fresh = false
        if (namesOf !== timeline) { namesOf = timeline; names.clear() }
        val frame = timeline.frameAt(us)
        val layers = frame.getJSONArray("layers")
        val used = HashSet<String>()
        val canvas = pool.take(w, h)
        val bg = frame.optJSONObject("canvas")?.optJSONObject("background")

        if ((0 until layers.length()).none { layers.getJSONObject(it).getString("type") == "video" }) fresh = true
        peek?.let { shownWhole(timeline, layers, it, us, w, h) }
        val main = (0 until layers.length()).map { layers.getJSONObject(it) }.filter { it.getInt("trackIndex") == 0 }
        val upper = (0 until layers.length()).map { layers.getJSONObject(it) }.filter { it.getInt("trackIndex") > 0 }
        val seam = main.firstOrNull { it.has("transition") }?.getJSONObject("transition")
        if (frozen != null && (!live || seam == null || us < frozenAt)) thaw()
        if (lean && live && seam != null && main.size == 2 && frozen == null && piece == null) freeze(main[0], main[1], us)
        if (seam != null && main.size == 2) {
            val a = pool.take(w, h); val b = pool.take(w, h)
            scene(main[0], bg, a, used); val noA = late; late = false
            scene(main[1], bg, b, used); val noB = late; late = false
            canvas.target()
            glDisable(GL_BLEND)
            // One of the two is not there yet: the other one goes on alone. Only without both the picture from before stays.
            if (noA && noB) late = true
            else if (noA || noB) simple(if (noA) b.id else a.id).draw()
            else {
            val style = transition(seam.getString("type"))
            if (style == null) {   // still being prepared: a plain fade until then
                simple(a.id).draw(); glEnable(GL_BLEND); glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
                simple(b.id, seam.getDouble("progress").toFloat()).draw(); glDisable(GL_BLEND)
            } else style.use().bind("a", 0, a.id).bind("b", 1, b.id)
                .set("p", seam.getDouble("progress").toFloat()).set("aspect", w.toFloat() / h)
                .set("power", seam.optDouble("strength", 1.0).toFloat()).draw()
            }
            pool.give(a); pool.give(b)
        } else scene(main.lastOrNull(), bg, canvas, used)
        if (late) { pool.give(canvas); return false }
        for (l in upper) place(l, canvas, used)   // one that is not ready is left out for the moment
        // The picture of a video that stands still has to be complete: it is asked for again.
        if (late && !live && !exporting && into == null) { pool.give(canvas); return false }

        if (into != null) into.target() else { glBindFramebuffer(GL_FRAMEBUFFER, 0); glViewport(0, 0, w, h) }
        // Blending over opaque black keeps the result opaque even where a layer was see-through.
        glClearColor(0f, 0f, 0f, 1f); glClear(GL_COLOR_BUFFER_BIT)
        glEnable(GL_BLEND); glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
        simple(canvas.id).draw()
        glDisable(GL_BLEND)
        pool.give(canvas)
        if (!live && !exporting && piece == null && maker != null && into == null) { warm(timeline); glBindFramebuffer(GL_FRAMEBUFFER, 0); glViewport(0, 0, w, h) }
        if (hurry || piece != null && again) return true   // no new decoders while the finger moves or a piece repeats
        // Looking ahead opens decoders; four times a second is enough.
        if (us < tidied || us > tidied + (if (lean && pictures.values.any { it is Reel && it.handed }) 60000 else 250000) || pictures.size > used.size + 2) {
            tidied = us; busy.with("looking ahead") { tidy(timeline, us, used, maxOf(w, h)) }
            // Opening a decoder draws its first frame elsewhere; whoever reads the result expects this one.
            if (into != null) into.target(clear = false) else { glBindFramebuffer(GL_FRAMEBUFFER, 0); glViewport(0, 0, w, h) }
        }
        return true
    }

    /** While captions are being styled and the video stands still, this one is seen with all its words, wherever the video stands. */
    var peek: String? = null
    private fun shownWhole(timeline: NativeTimeline, layers: org.json.JSONArray, id: String, us: Long, w: Int, h: Int) {
        fun find(all: org.json.JSONArray) = (0 until all.length()).map { all.getJSONObject(it) }.firstOrNull { it.optString("clipId") == id && it.optString("type") == "text" }
        val seen = find(layers); var at = seen?.optLong("localUs") ?: us
        val l = seen ?: run {
            val tracks = timeline.project.getJSONArray("tracks")
            val clip = (0 until tracks.length()).flatMap { t -> tracks.getJSONObject(t).getJSONArray("clips").let { c -> (0 until c.length()).map { c.getJSONObject(it) } } }.firstOrNull { it.optString("id") == id } ?: return
            // Another caption is there at this moment: one is enough.
            if ((0 until layers.length()).any { layers.getJSONObject(it).optJSONObject("style")?.optBoolean("caption") == true }) return
            find(timeline.frameAt(clip.getLong("startUs") + clip.getLong("durationUs") / 2).getJSONArray("layers"))?.also { layers.put(it); at = us - clip.getLong("startUs") } ?: return
        }
        val style = l.optJSONObject("style") ?: return; val long = l.optLong("durationUs", 1)
        // Of a long caption the group at the playhead: the first one before it, the last one after it.
        val all = Drawn.whole(l.getString("text"), style, w, h, at.coerceIn(0, long))
        l.put("localUs", minOf(all, maxOf(long - 1, style.optJSONArray("wordsUs")?.let { t -> if (t.length() > 0) t.getLong(t.length() - 1) else 0L } ?: 0L)))
    }

    private fun simple(texture: Int, opacity: Float = 1f) = copy.use().bind("image", 0, texture).set("opacity", opacity)

    /** The layer program with nothing switched on. */
    private fun plain(texture: Int, opacity: Float = 1f) = layer.use().bind("image", 0, texture).bind("under", 1, texture).bind("maskImage", 2, texture)
        .set("opacity", opacity).set("radius", 0f).set("border", 0f).set("shadow", 0f).set("blend", 0).set("maskType", 0)

    /** Background plus one main-track clip. */
    private fun scene(l: JSONObject?, bg: JSONObject?, target: Tex, used: MutableSet<String>) {
        target.target()
        when (bg?.optString("type")) {
            "blur" -> if (l != null) picture(l, maxOf(target.width, target.height), used)?.let { blurred(it, target) }
            "image" -> bg.optString("source").takeIf { it.isNotEmpty() }?.let { src ->
                if (background?.first != src) {
                    background?.second?.release()
                    background = try { src to Tex.of(StillPicture.load(context, Uri.parse(src), 2048)) } catch (e: Exception) { null }
                }
                background?.second?.let { target.target(); cover(it, target) }
            }
            "gradient" -> gradient(bg, target)
            else -> {
                val c = color(bg?.optString("color") ?: "#000000")
                glClearColor(Color.red(c) / 255f, Color.green(c) / 255f, Color.blue(c) / 255f, 1f)
                glClear(GL_COLOR_BUFFER_BIT)
            }
        }
        // A drawn pattern on the background, behind the pictures.
        bg?.optJSONObject("pattern")?.let { p ->
            val key = "pattern $p ${target.width}x${target.height}"
            val t = drawn[key] ?: Tex.of(Drawn.shape(p.optString("name"), p, target.width, target.height)).also { drawn[key] = it }
            target.target(clear = false)
            glEnable(GL_BLEND); glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
            simple(t.id).draw()
            glDisable(GL_BLEND)
        }
        if (l != null) place(l, target, used)
    }

    private fun gradient(bg: JSONObject, target: Tex) {
        val a = color(bg.optString("from", "#202840")); val b = color(bg.optString("to", "#000000"))
        // Two texels stretched over the canvas: the GPU blends between them.
        val px = java.nio.ByteBuffer.allocateDirect(8)
        for (c in listOf(b, a)) { px.put(Color.red(c).toByte()).put(Color.green(c).toByte()).put(Color.blue(c).toByte()).put(-1) }
        px.position(0)
        val t = Tex(1, 2, px)
        target.target()
        glDisable(GL_BLEND)
        simple(t.id).draw()
        t.release()
    }

    private fun cover(t: Tex, target: Tex) {
        val s = maxOf(target.width.toFloat() / t.width, target.height.toFloat() / t.height)
        glDisable(GL_BLEND)
        simple(t.id)
            .draw(matrix(target, 0f, 0f, t.width * s, t.height * s, 0f))
    }

    private fun blurred(t: Tex, target: Tex) {
        val small = pool.take(maxOf(2, target.width / 8), maxOf(2, target.height / 8))
        val other = pool.take(small.width, small.height)
        small.target(); cover(t, small)
        for ((from, to, dx, dy) in listOf(Pass(small, other, 1f, 0f), Pass(other, small, 0f, 1f))) {
            to.target()
            blur.use().bind("image", 0, from.id).set("radius", minOf(small.width, small.height) * .16f)
                .set("along", dx / small.width, dy / small.height).draw()
        }
        target.target()
        simple(small.id, .75f).draw()
        glClearColor(0f, 0f, 0f, 1f)
        pool.give(small); pool.give(other)
    }
    private data class Pass(val from: Tex, val to: Tex, val dx: Float, val dy: Float)

    /** Text, stickers and drawings, redrawn only when they change. */
    private val drawn = LinkedHashMap<String, Tex>(16, .75f, true)

    /** The letters of a text at one moment: a name for the picture, and how it is made. */
    private fun letters(l: JSONObject, style: JSONObject, us: Long, part: Float, w: Int, h: Int): Pair<String, () -> android.graphics.Bitmap> {
        val text = l.getString("text")
        val shown = if (part >= 1f) text.length else (text.length * part).toInt()
        // Writing a style out in every picture kept a small processor busy: it stays the same as long as the project does.
        val name = names.getOrPut(l.getString("clipId")) { style.toString() }
        val word = word(style, us)
        return "$text|$name|${w}x$h|$shown|$word|${if (Lettering.wanted(style)) Lettering.step(style, us) else 0}${if (word < 0 && style.optBoolean("caption")) "|${spoken(style, us)}" else ""}" to { Drawn.text(text, style, w, h, shown, word, us) }
    }

    // Words that are spoken soon are drawn beside the picture, so that it never waits for them.
    private val writer by lazy { java.util.concurrent.Executors.newSingleThreadExecutor { Thread(it, "cutvex-letters").apply { priority = Thread.NORM_PRIORITY - 1 } } }
    private val written = LinkedHashMap<String, java.util.concurrent.Future<android.graphics.Bitmap>>()
    private val latest = HashMap<String, String>()   // the picture that each caption showed last
    private var said: String? = null; private var saidAt = 0L   // the caption that was seen last, and when
    private val names = HashMap<String, String>(); private var namesOf: NativeTimeline? = null
    private var canvasWide = 0; private var canvasHigh = 0
    private fun write(l: JSONObject, style: JSONObject, us: Long) {
        if (canvasWide == 0 || style.optString("in") == "type") return
        val (key, make) = letters(l, style, us, 1f, canvasWide, canvasHigh)
        if (key in drawn || key in written) return
        written[key] = writer.submit(java.util.concurrent.Callable { Tex.turned(make()) })
        while (written.size > 4) written.remove(written.keys.first())
    }

    private fun drawn(l: JSONObject, style: JSONObject, pose: Drawn.Pose, canvas: Tex): Tex? {
        val type = l.getString("type")
        val source = l.getString("source")
        val key: String
        val make: () -> android.graphics.Bitmap
        if (type == "text") {
            canvasWide = canvas.width; canvasHigh = canvas.height
            val us = l.getLong("localUs")
            letters(l, style, us, pose.letters, canvas.width, canvas.height).let { key = it.first; make = it.second }
            if (live && !exporting) {
                val times = style.optJSONArray("wordsUs")
                // The video never waits for letters: until they are written, the word before stays a moment longer.
                if (times != null && key !in drawn && canvasWide > 0 && style.optString("in") != "type" && pose.letters >= 1f) {
                    write(l, style, us)
                    // Between two captions the one before stays for that moment, so that the words never blink.
                    if (written[key]?.isDone == false) return (latest[l.getString("clipId")] ?: said?.takeIf { style.optBoolean("caption") && System.nanoTime() - saidAt < 400000000L })?.let { drawn[it] }.also { if (it == null && style.optBoolean("caption")) Log.i("Cutvex", "a caption had no letters") }
                }
                if (times != null) { latest[l.getString("clipId")] = key; if (style.optBoolean("caption")) { said = key; saidAt = System.nanoTime() }; (0 until times.length()).map { times.getLong(it) }.filter { it > us }.take(2).forEach { write(l, style, it) } }
            }
        } else if (source.startsWith("emoji:")) {
            key = source
            make = { Drawn.emoji(source.removePrefix("emoji:")) }
        } else if (source.startsWith("shape:")) {
            // As sharp as the canvas, whatever its size there.
            val sw = (l.getDouble("w") * canvas.width).toInt().coerceIn(2, 2160); val sh = (l.getDouble("h") * canvas.height).toInt().coerceIn(2, 3840)
            key = "$source|$style|${sw}x$sh"
            make = { Drawn.shape(source.removePrefix("shape:"), style, sw, sh) }
        } else if (source.startsWith("doodle:")) {
            val sec = style.optDouble("drawSec", 0.0)
            val k = if (sec <= 0) 1.0 else (l.getLong("localUs") / 1e6 / sec).coerceIn(0.0, 1.0)
            val step = (k * 60).toInt()
            key = "${l.getString("clipId")}|${style.hashCode()}${style.optJSONArray("strokes").toString().hashCode()}|${canvas.width}x${canvas.height}|$step"
            make = { Drawn.doodle(style, canvas.width, canvas.height, step / 60.0) }
        } else return null
        drawn[key]?.let { return it }
        val t = busy.with("drawing a text or sticker") { written.remove(key)?.let { try { it.get() } catch (_: Exception) { null } }?.let { Tex.upload(it) } ?: Tex.of(make()) }
        drawn[key] = t
        while (drawn.size > 32 || (lean || exporting) && drawn.size > 4 && drawn.values.sumOf { it.width * it.height * 4L } > 24000000L) { val old = drawn.keys.first(); drawn.remove(old)!!.release() }
        return t
    }

    /** Which word of a caption is being spoken; -1 for none. */
    private fun word(style: JSONObject, localUs: Long): Int {
        val times = style.optJSONArray("wordsUs") ?: return -1
        return if (style.optString("wordMode") == "off") -1 else spoken(style, localUs)
    }

    private fun spoken(style: JSONObject, localUs: Long): Int {
        val times = style.optJSONArray("wordsUs") ?: return -1
        var w = -1
        for (i in 0 until times.length()) if (times.getLong(i) <= localUs) w = i
        return w
    }

    /** While the user crops with a finger, the layer is drawn with the crop chosen so far. */
    private fun cropped(l: JSONObject): JSONObject {
        val n = nudge ?: return l
        if (!n.has("crop") || n.optString("id") != l.getString("clipId")) return l
        val c = JSONObject(l.toString())
        c.put("look", (c.optJSONObject("look") ?: JSONObject()).put("crop", n.getJSONArray("crop")))
        return c.put("w", n.getDouble("w")).put("h", n.getDouble("h"))
    }

    private fun place(given: JSONObject, canvas: Tex, used: MutableSet<String>) {
        val l = cropped(given)
        if (l.getString("type") == "adjust") { adjust(l, canvas); return }
        val style = l.optJSONObject("style") ?: EMPTY
        val pose = Drawn.pose(style, l.optLong("localUs"), l.optLong("durationUs", 1))
        val raw = drawn(l, style, pose, canvas) ?: picture(l, maxOf(canvas.width, canvas.height), used) ?: return
        // An effect that fails is left out; the picture itself always stays visible.
        fun safely(name: String, before: Tex, effect: () -> Tex): Tex = try { effect() } catch (e: Exception) {
            if (Program.missing.add(name)) Log.e("Cutvex", "effect $name", e)
            before
        }
        val seen = if (smart.needed(l) && l.getString("type") != "text") safely("Smart tools", raw) { busy.with("smart tools") { smart.apply(raw, l) } } else raw
        val toned = if (looks.needed(l)) safely("Colour, crop and green screen", seen) { looks.apply(seen, l, l.optLong("localUs")) } else seen
        if (toned !== seen && seen !== raw) pool.give(seen)
        val fx = l.optJSONObject("look")?.optJSONObject("effect")
        val t = if (fx != null) safely("Video effects", toned) { effect(toned, fx, l) } else toned
        if (t !== toned && toned !== raw) pool.give(toned)
        val text = l.getString("type") == "text"
        val width = if (text) t.width * l.getDouble("scale").toFloat() else (l.getDouble("w") * canvas.width).toFloat()
        val height = if (text) t.height * l.getDouble("scale").toFloat() else (l.getDouble("h") * canvas.height).toFloat()
        var x = l.getDouble("x").toFloat(); var y = l.getDouble("y").toFloat()
        var turn = l.getDouble("rotation").toFloat(); var grow = 1f
        nudge?.takeIf { it.optString("id") == l.getString("clipId") }?.let {
            x += it.optDouble("x", 0.0).toFloat(); y += it.optDouble("y", 0.0).toFloat()
            turn += it.optDouble("rotation", 0.0).toFloat(); grow = it.optDouble("scale", 1.0).toFloat()
        }
        l.optJSONObject("look")?.optJSONObject("steady")?.let { k ->
            // Zoomed in a little, so the correction never shows an empty edge.
            val time = l.optLong("frameTimeUs", l.getLong("sourceTimeUs")); val at = path(k.getJSONArray("path"), time)
            grow *= 1.16f
            x += at.first * width * grow / canvas.width; y += at.second * height * grow / canvas.height
            k.optJSONArray("turn")?.let { turn += path(it, time).first }
        }
        x += pose.x; y += pose.y; turn += pose.turn; grow *= pose.scale
        // Captions that grow line by line hang on their first line, so that it stays where it is however many lines follow.
        if (text && style.optString("anchor") == "top") {
            val down = (t.height / 2f - Lettering.first(style, canvas.width, canvas.height)) * l.getDouble("scale").toFloat() * grow
            val a = Math.toRadians(turn.toDouble())
            x -= (kotlin.math.sin(a) * down).toFloat() / canvas.width; y += (kotlin.math.cos(a) * down).toFloat() / canvas.height
        }
        val wide = width * grow; val high = height * grow
        val look = l.optJSONObject("look") ?: EMPTY
        val frame = look.optJSONObject("frame")
        // Small videos and photos are enlarged with care when there is time for it: in the export and while paused.
        val crisp = look.optDouble("enlarge", 0.0).toFloat()
        val shown = if (crisp > 0f && !live && !hurry && (l.getString("type") == "video" || l.getString("type") == "image")) safely("Sharp enlarging", t) { enlarged(t, wide, high, crisp) } else t
        val side = minOf(wide, high)
        val radius = (frame?.optDouble("radius", 0.0) ?: 0.0).toFloat() * side
        val opacity = l.getDouble("opacity").toFloat() * pose.opacity.coerceIn(0f, 1f)
        val blend = BLENDS.indexOf(l.optString("blendMode", "normal")).coerceAtLeast(0)
        val under = if (blend > 0) pool.take(canvas.width, canvas.height).also { u -> u.target(); glDisable(GL_BLEND); simple(canvas.id).draw() } else null

        canvas.target(clear = false)
        glEnable(GL_BLEND)
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
        val shadow = (frame?.optDouble("shadow", 0.0) ?: 0.0).toFloat() * side * .15f
        if (shadow > .5f) {
            plain(shown.id, opacity).set("size", wide, high).set("canvas", canvas.width.toFloat(), canvas.height.toFloat())
                .set("radius", radius).set("shadow", shadow)
                .draw(matrix(canvas, x, y + shadow * .5f / canvas.height, wide + 4 * shadow, high + 4 * shadow, turn))
        }
        val edge = try { Color.parseColor(frame?.optString("color", "#FFFFFF") ?: "#FFFFFF") } catch (_: Exception) { Color.WHITE }
        val border = (frame?.optDouble("border", 0.0) ?: 0.0).toFloat() * side
        if (under == null && radius <= 0f && border <= 0f && !look.has("mask")) {
            simple(shown.id, opacity).draw(matrix(canvas, x, y, wide, high, turn))
            glDisable(GL_BLEND)
            if (shown !== t) pool.give(shown)
            if (t !== raw) pool.give(t)
            return
        }
        plain(shown.id, opacity).set("size", wide, high).set("canvas", canvas.width.toFloat(), canvas.height.toFloat())
            .set("radius", radius).set("border", border)
            .set("borderColor", Color.red(edge) / 255f, Color.green(edge) / 255f, Color.blue(edge) / 255f, 1f)
        if (under != null) layer.bind("under", 1, under.id).set("blend", blend)
        look.optJSONObject("mask")?.let { mask(it, l, shown) }
        layer.draw(matrix(canvas, x, y, wide, high, turn))
        glDisable(GL_BLEND)
        if (under != null) pool.give(under)
        if (shown !== t) pool.give(shown)
        if (t !== raw) pool.give(t)
    }

    private val enlarge by lazy { Program(context, "enlarge.frag") }

    /** The picture in the size it gets on the canvas, when that is clearly larger than the picture itself. */
    private fun enlarged(t: Tex, wide: Float, high: Float, detail: Float): Tex {
        val k = minOf(maxOf(wide / t.width, high / t.height), 4f, 4096f / maxOf(t.width, t.height))
        if (k < 1.08f) return t
        val out = pool.take((t.width * k).toInt() / 2 * 2, (t.height * k).toInt() / 2 * 2)
        out.target(); glDisable(GL_BLEND)
        enlarge.use().bind("image", 0, t.id).set("size", t.width.toFloat(), t.height.toFloat()).set("detail", detail).draw()
        return out
    }

    /** Reads a flat list of time, x, y at one moment. */
    private fun path(a: org.json.JSONArray, us: Long): Pair<Float, Float> {
        val n = a.length() / 3
        if (n == 0) return 0f to 0f
        var lo = 0; var hi = n - 1
        while (lo < hi) { val m = (lo + hi + 1) / 2; if (a.getDouble(m * 3) <= us) lo = m else hi = m - 1 }
        val k = minOf(lo + 1, n - 1); val t0 = a.getDouble(lo * 3); val t1 = a.getDouble(k * 3)
        val f = if (t1 > t0) ((us - t0) / (t1 - t0)).coerceIn(0.0, 1.0) else 0.0
        fun v(c: Int) = (a.getDouble(lo * 3 + c) + (a.getDouble(k * 3 + c) - a.getDouble(lo * 3 + c)) * f).toFloat()
        return v(1) to v(2)
    }

    private fun mask(m: JSONObject, l: JSONObject, t: Tex) {
        val type = MASKS.indexOf(m.optString("type")).coerceAtLeast(0)
        val pose = l.optJSONArray("maskPose")
        val n = nudge?.takeIf { it.optString("id") == l.getString("clipId") && it.has("maskX") }   // the mask under the finger
        fun part(i: Int, name: String, rest: Double) = (n?.getDouble(name) ?: pose?.getDouble(i) ?: rest)
        layer.set("maskType", type)
            .set("maskPose", part(0, "maskX", 0.0).toFloat(), part(1, "maskY", 0.0).toFloat(), part(2, "maskSize", 1.0).toFloat(),
                Math.toRadians(part(3, "maskRotation", 0.0)).toFloat())
            .set("maskShape", m.optDouble("w", .7).toFloat(), m.optDouble("h", .7).toFloat(), m.optDouble("feather", 0.0).toFloat(), if (m.optBoolean("invert")) 1f else 0f)
        if (type == 7) {
            val w = minOf(720, t.width); val h = maxOf(2, w * t.height / t.width)
            val key = "mask ${m.toString().hashCode()} ${m.toString().length} ${w}x$h"
            val tex = drawn[key] ?: Tex.of(Paint2.mask(m, w, h)).also { drawn[key] = it }
            layer.use().bind("maskImage", 2, tex.id)
        }
    }

    private val warmed = HashSet<String>()
    /** Every transition of the project is drawn once, very small, while the video stands still: its first use costs some phones a long moment. */
    private fun warm(timeline: NativeTimeline) {
        val clips = timeline.project.getJSONArray("tracks").getJSONObject(0).getJSONArray("clips")
        for (i in 0 until clips.length()) {
            val id = clips.getJSONObject(i).optJSONObject("transition")?.optString("type") ?: continue
            if (id in warmed) continue
            val style = transition(id) ?: continue
            warmed.add(id)
            val a = pool.take(16, 16); val b = pool.take(16, 16); val c = pool.take(16, 16)
            a.target(); b.target(); c.target(); glDisable(GL_BLEND)
            style.use().bind("a", 0, a.id).bind("b", 1, b.id).set("p", .5f).set("aspect", 1f).set("power", 1f).draw()
            pool.give(a); pool.give(b); pool.give(c)
            return
        }
    }

    private fun transition(id: String): Program? {
        val all = Styles.transitions(context); val s = all[id] ?: all.values.first()
        val m = maker
        return transitions[s.id] ?: (if (m == null) Styles.transition(context, s) else m.get("transition ${s.id}") { Styles.transition(context, s) })?.also { transitions[s.id] = it }
    }

    /** [l] is the layer the effect belongs to: its own picture, or everything below it for a block of its own. */
    private fun effect(t: Tex, fx: JSONObject, l: JSONObject): Tex =
        effects.draw(t, fx, l.optLong("localUs"), l.optLong("durationUs", 3000000)) { smart.people(t, l) }

    /** An adjustment layer recolours everything below it, and can carry an effect for the whole picture. */
    private fun adjust(l: JSONObject, canvas: Tex) {
        val fx = l.optJSONObject("look")?.optJSONObject("effect")
        if (!looks.needed(l) && fx == null) return
        val toned = if (looks.needed(l)) looks.apply(canvas, l, l.optLong("localUs")) else canvas
        val t = if (fx != null) effect(toned, fx, l) else toned
        if (t !== toned && toned !== canvas) pool.give(toned)
        if (t === canvas) return
        canvas.target(clear = false)
        glEnable(GL_BLEND); glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA)
        simple(t.id, l.getDouble("opacity").toFloat()).draw()
        glDisable(GL_BLEND)
        pool.give(t)
    }

    /** x and y are fractions of the canvas from its centre, y pointing down; sizes are pixels. */
    private fun matrix(c: Tex, x: Float, y: Float, w: Float, h: Float, degrees: Float): FloatArray {
        val m = FloatArray(16)
        Matrix.setIdentityM(m, 0)
        Matrix.scaleM(m, 0, 2f / c.width, 2f / c.height, 1f)
        Matrix.translateM(m, 0, x * c.width, -y * c.height, 0f)
        Matrix.rotateM(m, 0, -degrees, 0f, 0f, 1f)
        Matrix.scaleM(m, 0, w, h, 1f)
        return m
    }

    private fun picture(l: JSONObject, side: Int, used: MutableSet<String>): Tex? {
        // Zoomed or cropped parts need more of the source than the canvas has pixels.
        val maxSide = if (exporting) minOf(3840, side * 2) else side
        val key = key(l) ?: return null
        used.add(key)
        if (live) frozen?.takeIf { it.first == key }?.let { return it.second }
        val lasting = piece != null && (live || again) && l.getString("type") == "video" && !l.optBoolean("reversed")
        if (lasting) kept(key, l.getLong("sourceTimeUs"))?.let { new(key, keptUs, l.getLong("sourceTimeUs")); l.put("frameTimeUs", l.getLong("sourceTimeUs")); return it }
        // A decoder can fail or be taken away by Android: try once more, then read the video in a simpler way.
        for (attempt in 0..1) {
            val p = open(l, key, maxSide) ?: if (late) return null else break
            try { near = false; shown(p, key, l)?.let { if (near) { new(key, keptUs, l.getLong("sourceTimeUs")); return it }; new(key, (p as? VideoPicture)?.time ?: (p as? Reel)?.time ?: l.getLong("sourceTimeUs"), l.getLong("sourceTimeUs")); if (lasting) keep(key, (p as? Reel)?.time ?: l.getLong("sourceTimeUs"), it); misses.remove(key); return it }; if (late) return null
                // A video that is all right but has no picture this once is asked again. The one from before stays on the screen.
                if (p is Reel && !p.bad && !exporting && (misses.merge(key, 1, Int::plus) ?: 1) < 4) { late = true; why = "a video gave no picture"; return null }
            } catch (e: Exception) { Log.e("Cutvex", "reading ${l.getString("source")}", e) }
            pictures.remove(key)?.release()
            if (p is Reel) { failed.add(key); Log.w("Cutvex", "read in the ordinary way from now on: $key") }
            if (p is SlowPicture) break
        }
        if (key in broken) return card
        if (l.getString("type") == "video") try {
            val p = SlowPicture(context, Uri.parse(l.getString("source")), maxSide)
            pictures[key] = p
            busy.with("reading a video the slow way") { p.at(l.getLong("sourceTimeUs"), false) }?.let { return it }
        } catch (e: Exception) { fail(key, l, e); return card }
        fail(key, l, IllegalStateException("the file cannot be read"))
        return card
    }

    /** Stands in for a file that cannot be read at all, so that the preview is never black. */
    private val card by lazy {
        val b = android.graphics.Bitmap.createBitmap(640, 640, android.graphics.Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(b); c.drawColor(Color.rgb(58, 62, 78))
        val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; textSize = 40f; textAlign = android.graphics.Paint.Align.CENTER }
        c.drawText("This file cannot be read", 320f, 334f, p)
        Tex.of(b)
    }

    private var keptUs = 0L
    private val misses = HashMap<String, Int>()
    private var near = false   // a kept frame stood in for one that is still being decoded
    /** The right frame is no stop, even when it was there before: a frozen clip, or a very slow one. */
    private fun new(key: String, us: Long, wanted: Long) { if (seenUs.put(key, us) != us || kotlin.math.abs(wanted - us) < 40000) fresh = true }

    private fun shown(p: Picture, key: String, l: JSONObject): Tex? {
        val us = l.getLong("sourceTimeUs"); val back = l.optBoolean("reversed")
        val look = l.optJSONObject("look")
        val smooth = look?.optBoolean("smoothSlow") ?: false; val blur = (look?.optDouble("motionBlur", 0.0) ?: 0.0).toFloat()
        if (hurry && p is VideoPicture && !back) return busy.with("finding a picture while the timeline moves") { p.near(us) }.also { l.put("frameTimeUs", p.time) }
        if (p is Reel) {
            if (hurry && !p.settled) { late = true; why = "the video was still being opened"; return null }
            if (hurry && !back) return busy.with("finding a picture while the timeline moves") { p.near(us) }.also { l.put("frameTimeUs", p.time) }
            if (live && !back) {
                val t = p.live(us, if (piece != null) { at, tex -> keep(key, at, tex) } else null)
                // While it goes to another place it still holds the frame from before. A kept one nearby is better than a jump there and back.
                if (piece != null && (t == null || kotlin.math.abs(p.time - us) > 60000)) nearest(key, us)?.let { (at, k) ->
                    if (kotlin.math.abs(at - us) < if (t == null) 700000L else kotlin.math.abs(p.time - us)) { k.used = ++turn; keptUs = at; near = true; return k.tex }
                }
                if (t != null) { since.remove(key); l.put("frameTimeUs", p.time) } else { late = true; why = "the video was still being opened" }
                return t
            }
            if (live || !smooth && blur <= 0f) return busy.with(if (back) "reading a reversed clip" else "decoding the video") { p.at(us, back) }.also { l.put("frameTimeUs", p.time) }
            return p.between(us, back)?.let { motion.apply(key, us, it, smooth, blur * 1.5f) }
        }
        // Working out movement is too slow for playback on many phones: paused pictures and exports have it.
        if (p !is VideoPicture) return if (p is SlowPicture) busy.with("reading a video the slow way") { p.at(us, back) } else p.at(us, back)
        if (live && !back) {
            p.patience = PATIENCE; p.busy = busy
            val t = try { busy.with("decoding the video") { p.at(us, false) } } finally { p.patience = 0; p.busy = null }
            if (t != null) { since.remove(key); l.put("frameTimeUs", p.time); return t }
            if (wait(key, "the decoder was behind")) return null
        }
        if (live || !smooth && blur <= 0f) return busy.with(if (back) "reading a reversed clip" else "decoding the video") { p.at(us, back) }.also { l.put("frameTimeUs", p.time) }
        return p.between(us, back)?.let { motion.apply(key, us, it, smooth, blur * 1.5f) }
    }

    /** Notes that a clip is not ready. False when that lasted so long that it must be read whatever it takes. */
    private fun wait(key: String, reason: String): Boolean {
        val t = System.nanoTime()
        if (t - since.getOrPut(key) { t } > 4000000000L) { since.remove(key); return false }
        late = true; why = reason
        return true
    }

    private fun key(l: JSONObject): String? = when (l.getString("type")) {
        "image" -> "image ${l.getString("source")}"
        "video" -> "video ${l.getString("clipId")} ${l.getString("source")}"
        else -> null
    }

    /** Files that are being opened ahead of time on another thread, while the picture goes on. */
    private class Coming(val eye: VideoPicture.Eye?, val task: java.util.concurrent.Future<Any>)
    private val coming = HashMap<String, Coming>()
    private val leaving = ArrayList<Pair<VideoPicture, java.util.concurrent.Future<*>>>()
    private val opener by lazy { java.util.concurrent.Executors.newFixedThreadPool(2) { Thread(it, "cutvex-opener") } }
    private val closer by lazy { java.util.concurrent.Executors.newSingleThreadExecutor { Thread(it, "cutvex-closer") } }

    private fun ask(l: JSONObject, key: String, maxSide: Int) {
        val uri = Uri.parse(l.getString("source")); val us = l.getLong("sourceTimeUs"); val back = l.optBoolean("reversed")
        val eye = if (l.getString("type") == "video") VideoPicture.Eye() else null
        coming[key] = Coming(eye, opener.submit(java.util.concurrent.Callable<Any> {
            if (eye == null) StillPicture.load(context, uri, maxSide)
            else VideoPicture(context, uri, video, maxSide, eye).also { if (!back) try { it.ready(us + 500) } catch (e: Exception) { Log.w("Cutvex", "decoding ahead", e) } }
        }))
    }

    /** Takes over a file that was opened ahead; waits for it if it is not quite there yet. */
    private fun arrived(key: String, maxSide: Int): Picture? {
        val c = coming.remove(key) ?: return null
        return try {
            when (val v = c.task.get()) { is Picture -> v; else -> StillPicture(v as android.graphics.Bitmap, maxSide) }
        } catch (e: Exception) { Log.w("Cutvex", "opening ahead", e); failed.add(key); c.eye?.release(); null }
    }

    private fun open(l: JSONObject, key: String, maxSide: Int): Picture? {
        pictures[key]?.let {
            // Its decoder is closed already, and now another place in it is wanted.
            if (it is Reel && it.handed && !live) { pictures.remove(key)!!.release(); return@let }
            // A light copy was made in the meantime.
            if (it is Reel && it.original && !live && !hurry && copies?.of(l.getString("source")) != null) { pictures.remove(key)!!.release(); return@let }
            // The preview has grown since: read the file again in the size it needs now.
            if (it.limit >= maxSide * .8f || !it.reduced || live || hurry) return it
            pictures.remove(key)!!.release()
        }
        if (key in broken) return null
        if (reels != null && l.getString("type") == "video" && key !in failed) return reel(l, maxSide).also { pictures[key] = it; if (live && !l.optBoolean("reversed")) it.warm(l.getLong("sourceTimeUs")) }
        if (live && !exporting && key !in failed) {
            if (key !in coming) ask(l, key, maxSide)
            if (!coming[key]!!.task.isDone && wait(key, "a clip was still being opened")) return null
        }
        busy.with("opening a clip") { arrived(key, maxSide) }?.let { pictures[key] = it; since.remove(key); return it }
        val uri = Uri.parse(l.getString("source"))
        return try { busy.with("opening a clip") {
            (if (l.getString("type") == "image") StillPicture(context, uri, maxSide) else VideoPicture(context, uri, video, maxSide))
                .also { pictures[key] = it } }
        } catch (e: Exception) { Log.e("Cutvex", "opening ${l.getString("source")}", e); null }
    }

    private fun fail(key: String, l: JSONObject, e: Exception) {
        Log.e("Cutvex", "cannot show ${l.getString("source")}", e)
        pictures.remove(key)?.release()
        broken.add(key)
        onProblem(e.message ?: e.javaClass.simpleName)
    }

    /** Opens a video that will be needed soon and lays its first frames ready. */
    private fun begin(timeline: NativeTimeline, l: JSONObject, k: String, at: Long, notBefore: Long, maxSide: Int): Boolean {
        if ((lost[k] ?: 0) > 1) return true  // no decoder left for it now: opened when it is needed
        // Only a phone that failed to open a second full video gets one at a time from then on. All others open it early, on a thread of its own.
        if (lean && (lost[k] ?: 0) > 0 && copies?.of(l.getString("source")) == null && pictures.values.any { it is Reel && it.original && !it.handed && it.ahead < 8 && !it.over }) {
            // Its thread is made now, while there is time.
            if (rooms.size < 2) reels?.let { e -> Room(context, e).let { rooms.add(it); synchronized(empty) { empty.add(it) } } }
            // Half a second before the cut a slow phone has not read the first one to its end: then both are open for a moment.
            if (at == notBefore || at - notBefore > 600000) return false
        }
        // What it shows first, not what it shows at the moment of looking.
        val there = timeline.frameAt(maxOf(notBefore, at - l.optLong("localUs"))).getJSONArray("layers")
        val first = (0 until there.length()).map { there.getJSONObject(it) }.firstOrNull { key(it) == k } ?: l
        pictures[k] = reel(first, maxSide).also { if (!first.optBoolean("reversed")) it.warm(first.getLong("sourceTimeUs")) }
        return true
    }

    // In light mode, when the phone cannot read two full videos at the same time: until there are light copies, the clip that ends stands
    // on its last frame during a transition, and its decoder makes room for the next one.
    private var starving = 0L
    private var frozen: Pair<String, Tex>? = null
    private var frozenAt = 0L
    private fun freeze(a: JSONObject, b: JSONObject, us: Long) {
        val k = key(a) ?: return; val p = pictures[k] as? Reel ?: return
        if (!p.original || p.handed && p.time < 0 || b.getString("type") != "video" || copies?.of(b.getString("source")) != null || a.optBoolean("reversed")) return
        val other = pictures[key(b)] as? Reel; val now = System.nanoTime()
        if (other != null && !other.bad && !p.handed) {
            // Both move, as long as frames of the next one keep coming.
            if (other.ahead > 0) { starving = 0; return }
            if (starving == 0L) starving = now
            if (now - starving < 400000000L) return
        }
        starving = 0
        Log.i("Cutvex", "a clip stands during its transition")
        val t = p.live(a.getLong("sourceTimeUs")) ?: return
        val copy = Tex(t.width, t.height, small = true)
        copy.target(); glDisable(GL_BLEND); simple(t.id).draw()
        frozen = k to copy; frozenAt = us
        pictures.remove(k)!!.release()
    }
    private fun thaw() { frozen?.second?.release(); frozen = null }

    /** Android is short of memory: everything that can be made again goes. */
    fun trim() {
        if (piece == null) { film.values.forEach { all -> all.values.forEach { it.tex.release() } }; film.clear() }
        pool.release()
        while (drawn.size > 6) { val old = drawn.keys.first(); drawn.remove(old)!!.release() }
    }

    private val lost = HashMap<String, Int>()
    /** Videos that could not be opened ahead are tried again later: the phone may only be short of decoders. */
    private fun drop(used: Set<String>) {
        for (k in pictures.keys.filter { it !in used && (pictures[it] as? Reel)?.bad == true }) { pictures.remove(k)!!.release(); lost[k] = (lost[k] ?: 0) + 1 }
    }

    /** The clip that follows on the main track, and when it begins to be seen. */
    private fun next(timeline: NativeTimeline, us: Long): Pair<String, Long>? {
        val clips = timeline.project.getJSONArray("tracks").getJSONObject(0).getJSONArray("clips")
        val c = (0 until clips.length()).map { clips.getJSONObject(it) }.let { all -> all.filter { it.optLong("startUs") > us }.minByOrNull { it.optLong("startUs") } ?: all.minByOrNull { it.optLong("startUs") } } ?: return null   // after the last one it begins again
        return if (c.optString("type") == "video") "video ${c.getString("id")} ${c.getString("source")}" to c.optLong("startUs") else null
    }

    private fun before(timeline: NativeTimeline, us: Long): String? {
        val clips = timeline.project.getJSONArray("tracks").getJSONObject(0).getJSONArray("clips")
        val c = (0 until clips.length()).map { clips.getJSONObject(it) }.filter { it.optLong("startUs") + it.optLong("durationUs") <= us }.maxByOrNull { it.optLong("startUs") } ?: return null
        return "video ${c.getString("id")} ${c.getString("source")}"
    }

    /**
     * While the video stands still: the frames that follow are laid ready, and the next clip is opened with its first frames, however
     * far away it is. Pressing play then finds everything there, and no decoder has to be opened in the middle of it.
     */
    fun preroll(timeline: NativeTimeline, us: Long, side: Int, patient: Boolean): Boolean {
        if (reels == null) return true
        val layers = timeline.frameAt(us).getJSONArray("layers")
        var short = false
        for (i in 0 until layers.length()) {
            val l = layers.getJSONObject(i)
            if (l.getString("type") == "video" && !l.optBoolean("reversed")) (pictures[key(l)] as? Reel)?.let { it.warm(l.getLong("sourceTimeUs")); if (it.ahead < 4) short = true }
        }
        // First what is needed first: some phones can do nothing else while another decoder opens.
        if (short && patient) return false
        val (k, at) = next(timeline, us) ?: return true
        val r = pictures[k]
        if (k in broken || k in failed || r != null && r !is Reel || (0 until layers.length()).any { key(layers.getJSONObject(it)) == k }) return true
        val soon = timeline.frameAt(at).getJSONArray("layers")
        val l = (0 until soon.length()).map { soon.getJSONObject(it) }.firstOrNull { key(it) == k } ?: return true
        if (r is Reel) {
            if (!r.original || copies?.of(l.getString("source")) == null) { if (!l.optBoolean("reversed")) r.warm(l.getLong("sourceTimeUs")); return true }
            pictures.remove(k)!!.release()
        }
        return begin(timeline, l, k, at, at, side) || !patient
    }

    /** True when the exact frames of all videos at a moment are there, or when they can only be found the slow way. Never waits. */
    fun ready(timeline: NativeTimeline, us: Long): Boolean {
        val layers = timeline.frameAt(us).getJSONArray("layers"); var all = true
        for (i in 0 until layers.length()) {
            val l = layers.getJSONObject(i); val look = l.optJSONObject("look")
            if (l.getString("type") != "video" || l.optBoolean("reversed") || look?.optBoolean("smoothSlow") == true || (look?.optDouble("motionBlur", 0.0) ?: 0.0) > 0) continue
            val r = pictures[key(l)] as? Reel ?: continue
            if (r.handed) continue
            if (!(r.original && copies?.of(l.getString("source")) != null) && !r.holds(l.getLong("sourceTimeUs"))) all = false
        }
        return all
    }

    /** Closes decoders that are no longer needed and opens the ones needed within the next seconds, without holding up the picture. */
    private fun tidy(timeline: NativeTimeline, us: Long, used: MutableSet<String>, maxSide: Int) {
        if (!exporting) {
            drop(used)
            // Seconds before it is needed: the next clip never has to be opened in a hurry just before its transition.
            if (weak && live && piece == null) next(timeline, us)?.let { (k, at) ->
                if (at > us && at < us + 6000000 && k !in pictures && k !in coming && k !in broken && k !in failed && reels != null)
                    main(timeline, at).firstOrNull { key(it) == k && !it.optBoolean("reversed") }?.let { begin(timeline, it, k, at, us, maxSide) }
            }
            if (lean && live && piece == null) next(timeline, us)?.let { (k, at) ->
                val open = (pictures[k] as? Reel)?.bad == false
                val l = if (!open && (lost[k] ?: 0) > 0 && at > us && at < us + 1500000) main(timeline, at - 1000).firstOrNull() else null
                if (l != null && !l.optBoolean("reversed") && l.getString("type") == "video") (pictures[key(l)] as? Reel)?.until = l.getLong("sourceTimeUs")
            }
            for (later in if (weak) longArrayOf(500000, 1100000, 1700000) else longArrayOf(500000, 1000000, 1600000, 2300000)) {
                if (us + later >= minOf(timeline.durationUs, piece?.second ?: Long.MAX_VALUE)) break
                val soon = timeline.frameAt(us + later).getJSONArray("layers")
                for (i in 0 until soon.length()) {
                    val l = soon.getJSONObject(i)
                    if (later == 500000L && l.getString("type") == "text") l.optJSONObject("style")?.let { if (it.has("wordsUs")) write(l, it, maxOf(0, l.getLong("localUs") - 500000)) }
                    val k = key(l) ?: continue
                    used.add(k)
                    if (k in pictures || k in coming || k in broken || k == frozen?.first || coming.size >= 2) continue
                    if (reels != null && l.getString("type") == "video" && k !in failed) { begin(timeline, l, k, us + later, us, maxSide); continue }
                    // What it shows first, not what it shows at the moment of looking.
                    val there = timeline.frameAt(maxOf(us, us + later - l.optLong("localUs"))).getJSONArray("layers")
                    ask((0 until there.length()).map { there.getJSONObject(it) }.firstOrNull { key(it) == k } ?: l, k, maxSide)
                }
            }
            if (piece == null) next(timeline, us)?.let { used.add(it.first) }
            // The clip before stays open as well when it is a light copy: whoever taps on a seam or plays again from a little earlier needs it.
            if (!lean) before(timeline, us)?.let { if ((pictures[it] as? Reel)?.original == false) used.add(it) }
            for (k in pictures.keys.filter { it !in used }) {
                val p = pictures.remove(k)!!
                if (p is VideoPicture) leaving.add(p to closer.submit { p.end() }) else p.release()
            }
            leaving.removeAll { (p, task) -> task.isDone.also { if (it) p.release() } }
            coming.keys.filter { it !in used && coming[it]!!.task.isDone }.forEach { arrived(it, maxSide)?.release() }
            return
        }
        val soon = timeline.frameAt(us + 1000000).getJSONArray("layers")
        for (i in 0 until soon.length()) {
            val l = soon.getJSONObject(i)
            val k = key(l) ?: continue
            used.add(k)
            if (k !in pictures) { open(l, k, if (exporting) minOf(3840, maxSide * 2) else maxSide)?.let { try { it.at(l.getLong("sourceTimeUs"), l.optBoolean("reversed")) } catch (e: Exception) { pictures.remove(k)?.release() } }; break }
        }
        pictures.keys.filter { it !in used }.forEach { pictures.remove(it)!!.release() }
    }

    fun release() {
        repeat(null, forget = true)
        coming.keys.toList().forEach { arrived(it, 1080)?.release() }
        leaving.forEach { it.first.release() }; leaving.clear()
        opener.shutdown(); closer.shutdown(); writer.shutdownNow(); written.clear(); maker?.release()
        pictures.values.forEach { it.release() }
        pictures.clear(); rooms.forEach { it.release() }; rooms.clear(); drawn.values.forEach { it.release() }; drawn.clear(); looks.release(); effects.release(); smart.release(); motion.release(); pool.release(); background?.second?.release(); background = null
    }

    private fun color(s: String) = try { Color.parseColor(s) } catch (_: Exception) { Color.BLACK }

    companion object {
        private val EMPTY = JSONObject()
        /** How long one picture may keep the others waiting while playing, in ns. */
        private const val PATIENCE = 45000000L
        private val BLENDS = listOf("normal", "overlay", "screen", "multiply", "lighten", "darken", "softLight")
        private val MASKS = listOf("none", "circle", "rect", "line", "band", "heart", "star", "paint")
    }
}
