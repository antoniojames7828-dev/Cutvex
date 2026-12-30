package com.example.kineo_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.SurfaceTexture
import android.media.ExifInterface
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.opengl.GLES30.*
import android.opengl.Matrix
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit

/** Something that can show its picture for a moment in the source file. Lives on one GL thread. */
interface Picture {
    /** An upright picture, or null if it cannot be read. Owned by the source. */
    fun at(sourceUs: Long, reversed: Boolean): Tex?
    fun release()
    /** The longest side that was asked for, and whether the file itself has more. */
    val limit: Int
    val reduced: Boolean
}

class StillPicture(picture: Bitmap, maxSide: Int) : Picture {
    constructor(context: Context, uri: Uri, maxSide: Int) : this(load(context, uri, maxSide), maxSide)
    private val tex = Tex.of(picture)
    override val limit = maxSide
    override val reduced = maxOf(tex.width, tex.height) >= maxSide
    override fun at(sourceUs: Long, reversed: Boolean) = tex
    override fun release() = tex.release()

    companion object {
        /** Upright and no larger than needed: camera originals can exceed graphics memory. */
        fun load(context: Context, uri: Uri, maxSide: Int): Bitmap {
            val r = context.contentResolver
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            r.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, o) }
            require(o.outWidth > 0) { "the image cannot be read" }
            o.inJustDecodeBounds = false
            o.inSampleSize = 1
            while (maxOf(o.outWidth, o.outHeight) / (o.inSampleSize * 2) >= maxSide) o.inSampleSize *= 2
            val raw = r.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, o) }
                ?: throw IllegalArgumentException("the image cannot be read")
            val turn = try {
                r.openInputStream(uri)!!.use {
                    when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) { 3, 4 -> 180; 5, 6 -> 90; 7, 8 -> 270; else -> 0 }
                }
            } catch (_: Exception) { 0 }
            val scale = minOf(1f, maxSide.toFloat() / maxOf(raw.width, raw.height))
            if (turn == 0 && scale == 1f) return raw
            return Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height,
                android.graphics.Matrix().apply { postScale(scale, scale); postRotate(turn.toFloat()) }, true)
        }
    }
}

/** Reads a video frame by frame through Android's thumbnail reader: slow, but it works when a decoder does not. */
class SlowPicture(context: Context, uri: Uri, private val maxSide: Int) : Picture {
    private val reader = android.media.MediaMetadataRetriever().apply { setDataSource(context, uri) }
    private var tex: Tex? = null
    private var time = -1L
    override val limit = maxSide
    override val reduced = false

    override fun at(sourceUs: Long, reversed: Boolean): Tex? {
        val want = sourceUs / 33000 * 33000
        if (want == time && tex != null) return tex
        val b = reader.getFrameAtTime(want, android.media.MediaMetadataRetriever.OPTION_CLOSEST) ?: return tex
        val scale = minOf(1f, maxSide.toFloat() / maxOf(b.width, b.height))
        val small = if (scale == 1f) b else Bitmap.createScaledBitmap(b, maxOf(2, (b.width * scale).toInt()), maxOf(2, (b.height * scale).toInt()), true)
        tex?.release()
        tex = Tex.of(small); time = want
        return tex
    }

    override fun release() { tex?.release(); tex = null; try { reader.release() } catch (_: Exception) {} }
}

/** Android's own decoders and encoders that run on the processor. */
fun softDecoders(mime: String) = when (mime) {
    "video/avc" -> listOf("c2.android.avc.decoder", "OMX.google.h264.decoder")
    "video/hevc" -> listOf("c2.android.hevc.decoder", "OMX.google.hevc.decoder")
    "video/x-vnd.on2.vp9" -> listOf("c2.android.vp9.decoder", "OMX.google.vp9.decoder")
    else -> emptyList()
}
val SOFT_ENCODERS = listOf("c2.android.avc.encoder", "OMX.google.h264.encoder")

/**
 * Hardware video decoder that can show any frame. Going forward it just decodes on; going back it
 * jumps to the previous key frame. For reversed clips it keeps a short run of decoded frames.
 */
class VideoPicture(context: Context, uri: Uri, private val blit: Program, maxSide: Int, private val eye: Eye = Eye(), soft: Boolean = false) : Picture {
    /** Where the decoder paints. Made on the drawing thread; everything else may then be opened on another one. */
    class Eye {
        val oes = IntArray(1).also { glGenTextures(1, it, 0) }[0]
        val input: SurfaceTexture
        val surface: Surface
        init {
            glBindTexture(Program.EXTERNAL, oes)
            glTexParameteri(Program.EXTERNAL, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
            glTexParameteri(Program.EXTERNAL, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
            input = SurfaceTexture(oes)
            surface = Surface(input)
        }
        fun release() { surface.release(); input.release(); glDeleteTextures(1, intArrayOf(oes), 0) }
    }

    private val extractor = MediaExtractor()
    private val codec: MediaCodec
    private val oes = eye.oes
    private val input = eye.input
    private val surface = eye.surface
    private val arrived = Semaphore(0)
    private val info = MediaCodec.BufferInfo()
    private val matrix = FloatArray(16)
    private val upright: FloatArray
    val frameUs: Long
    /** The size of the file, in words. */
    val size: String
    private val width: Int
    private val height: Int
    override val limit = maxSide
    override val reduced: Boolean
    private val spread: Float               // see video.frag

    private var shown = -1L                 // time of the frame in `current`
    private var current: Tex? = null
    private var waiting = -1                // decoded output buffer not shown yet
    private var waitingUs = 0L
    private var inputDone = false
    private var fed = false                 // anything given to the decoder since it started
    private var answered = false            // the decoder has produced something, so it knows the format
    private val setup: List<ByteArray>      // codec set-up data (SPS/PPS)
    private val setupLeft = ArrayDeque<ByteArray>()
    private var outputDone = false
    private val run = ArrayList<Pair<Long, Tex>>()  // reversed clips: frames in time order
    private var runFrom = 0L

    init {
        extractor.setDataSource(context, uri, null)
        val track = (0 until extractor.trackCount).first {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith("video/")
        }
        extractor.selectTrack(track)
        val f = extractor.getTrackFormat(track)
        val rotation = if (f.containsKey(MediaFormat.KEY_ROTATION)) f.getInteger(MediaFormat.KEY_ROTATION) else 0
        f.setInteger(MediaFormat.KEY_ROTATION, 0)  // turned here, the same way on every phone
        val fps = try { f.getInteger(MediaFormat.KEY_FRAME_RATE).coerceIn(5, 240) } catch (_: Exception) { 30 }
        frameUs = 1000000L / fps
        fun edge(a: String, b: String, k: String) =
            if (f.containsKey(a) && f.containsKey(b)) f.getInteger(b) - f.getInteger(a) + 1 else f.getInteger(k)
        val w = edge("crop-left", "crop-right", MediaFormat.KEY_WIDTH)
        val h = edge("crop-top", "crop-bottom", MediaFormat.KEY_HEIGHT)
        size = "${w}x$h"
        val scale = minOf(1f, maxSide.toFloat() / maxOf(w, h))
        reduced = scale < 1f
        spread = if (scale < .67f) .25f else 0f
        val sw = maxOf(2, (w * scale).toInt()); val sh = maxOf(2, (h * scale).toInt())
        width = if (rotation % 180 == 0) sw else sh
        height = if (rotation % 180 == 0) sh else sw
        upright = FloatArray(16).also {
            Matrix.setIdentityM(it, 0)
            Matrix.translateM(it, 0, .5f, .5f, 0f)
            Matrix.rotateM(it, 0, rotation.toFloat(), 0f, 0f, 1f)
            Matrix.translateM(it, 0, -.5f, -.5f, 0f)
        }
        if (Build.VERSION.SDK_INT >= 31) f.setInteger(MediaFormat.KEY_COLOR_TRANSFER_REQUEST, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)

        setup = (0..2).mapNotNull { i -> f.getByteBuffer("csd-$i")?.duplicate()?.let { b -> b.rewind(); ByteArray(b.remaining()).also { b.get(it) } } }

        input.setOnFrameAvailableListener({ arrived.release() }, listener)
        val opening = System.nanoTime()
        // A light copy is small enough for the processor. The one video chip of a small phone then stays free.
        val gentle = if (!soft || w * h > 1920 * 1088) null else softDecoders(f.getString(MediaFormat.KEY_MIME)!!).firstNotNullOfOrNull { n ->
            try { MediaCodec.createByCodecName(n) } catch (_: Exception) { null }?.let { c ->
                try { c.configure(f, surface, null, 0); c.start(); c } catch (e: Exception) { android.util.Log.w("Cutvex", "$n", e); c.release(); null } }
        }
        codec = gentle ?: OneChip.open { MediaCodec.createDecoderByType(f.getString(MediaFormat.KEY_MIME)!!) }
        try {
            if (gentle == null) { codec.configure(f, surface, null, 0); codec.start(); OneChip.enter(this) }
            android.util.Log.i("Cutvex", "opened ${codec.name} for ${w}x$h in ${(System.nanoTime() - opening) / 1000000} ms")
        } catch (e: Exception) {
            codec.release(); extractor.release()
            throw e
        }
    }

    /** While playing: how long, in ns, one picture may keep the drawing waiting. 0 waits until it is there. */
    var patience = 0L
    /** Keeps the times for the speed report. */
    var busy: Busy? = null

    // The newest frame that is due. It is let go only when a newer one is there, so the last frame of a file is never lost.
    private var held = -1; private var heldUs = 0L
    private var aside: Tex? = null          // the held frame, when the decoder needs its place back
    private var quietNs = 0L                // since when the decoder gave nothing
    private var tight = false               // this decoder stops as soon as one of its places is not given back

    private fun letHeld() { if (held >= 0 && held != ASIDE) codec.releaseOutputBuffer(held, false); held = -1 }

    /**
     * Some decoders, mostly on small phones, only have as many places as they need themselves: while one of them is held here, they give
     * nothing more, and both sides would wait for ever. The held frame is then painted into a picture of its own and its place given back.
     */
    private fun layAside() {
        // On a thread that cannot draw, the frame is only let go: it is an earlier one than the one that is wanted.
        if (android.opengl.EGL14.eglGetCurrentContext() == android.opengl.EGL14.EGL_NO_CONTEXT) { letHeld(); return }
        val t = aside ?: Tex(width, height).also { aside = it }
        val b = held; val before = shown
        held = -1
        if (show(t, b, heldUs)) held = ASIDE
        shown = before
        if (!tight) { tight = true; android.util.Log.i("Cutvex", "${codec.name} needs all its places back") }
    }
    private var passed = -1L                // time of the newest frame the decoder gave
    private var base = -1L                  // the earliest time that can be reached without going back; -1 for none

    private var ahead: Tex? = null          // the frame after `current`, when it was asked for
    private var aheadUs = -1L

    /** Decodes up to the frame for a moment without drawing, so that it can be shown at once. May run on another thread. */
    fun ready(us: Long) { jump(us); reach(us, 0) }

    /** Decodes until the frame for a moment is held. False when time ran out first. */
    private fun reach(us: Long, until: Long): Boolean {
        while (true) {
            if (held >= 0 && heldUs + frameUs * 9 / 10 > us) return true
            if (!next(until)) return outputDone
            if (waitingUs > us && (shown >= 0 || held >= 0)) return true
            letHeld()
            held = waiting; heldUs = waitingUs; waiting = -1
        }
    }

    // ---- for a thread that works ahead and lays the frames in a row ----

    /** The time of the newest frame that was decoded, and by what. */
    val place get() = passed
    val name: String get() = codec.name

    val wide get() = width
    val high get() = height
    /** All frames up to the end of the file were given. */
    val over get() = outputDone && waiting < 0 && held < 0
    private var lastNs = 0L

    /** The frames from a moment on are wanted, one after the other. */
    fun go(us: Long) {
        // The decoder stands just before that place: it only has to go on.
        if (shown < 0 || us < shown || us > shown + 700000 || reached >= 0 || outputDone && waiting < 0) jump(us)
        lastNs = System.nanoTime() + 350000000L
    }

    /**
     * The next frame that is not over at [from], drawn into a picture of the caller. Null when there is none before [until], or at the end.
     * A decoder that is too slow gives a late frame now and then, unless [late] is false: late pictures still move.
     */
    fun following(from: () -> Long, until: Long, late: Boolean = true, into: () -> Tex): Pair<Long, Tex>? {
        shown = -1; base = -1; aheadUs = -1   // whoever asks for a single frame afterwards begins with a jump
        while (next(until)) {
            val want = from()
            if (waitingUs + frameUs * 9 / 10 <= want && !(late && System.nanoTime() - lastNs > 100000000L)) {
                letHeld()
                held = waiting; heldUs = waitingUs; waiting = -1
                if (late && want > passed + 700000) skip(want)
                continue
            }
            letHeld()
            val t = into(); val us = waitingUs
            lastNs = System.nanoTime()
            if (show(t)) return us to t
            check(late) { "a frame did not come" }
            t.release(); return null
        }
        if (!outputDone || held < 0) return null
        // The last frame stays to the end, however long that is.
        val t = into(); val h = held; held = -1
        return if (show(t, h, heldUs)) heldUs to t else { t.release(); null }
    }

    /** Goes on from a later key frame when there is one between what was decoded and [us]. */
    private fun skip(us: Long) {
        if (us < tried + 500000) return
        tried = us
        val at = extractor.sampleTime; val key = keyBefore(us)
        if (key > maxOf(at, passed) + 200000) { val n = lastNs; jump(us); tried = us; lastNs = n }
        else if (at >= 0) { extractor.seekTo(at, MediaExtractor.SEEK_TO_PREVIOUS_SYNC); while (extractor.sampleTime.let { t -> t >= 0 && t != at } && extractor.advance()) {} }
    }

    /** The key frame from which a moment can be decoded. */
    private fun keyBefore(us: Long): Long = try {
        extractor.seekTo(us, MediaExtractor.SEEK_TO_PREVIOUS_SYNC); extractor.sampleTime
    } catch (_: Exception) { -1L }

    /** The frames before and after a moment, for work that looks at movement. */
    fun between(us: Long, reversed: Boolean): Between? {
        if (reversed) {
            backwards(us) ?: return null
            val i = run.indexOfLast { it.first <= us + 1000 }.coerceAtLeast(0)
            val a = run[i]; val b = run.getOrNull(i + 1) ?: a
            return Between(a.second, b.second, part(us, a.first, b.first))
        }
        val a = at(us, false) ?: return null
        if (aheadUs < 0) {
            if (!next()) return Between(a, a, 0f)
            val t = ahead ?: Tex(width, height).also { ahead = it }
            val from = shown
            val ok = show(t)
            aheadUs = shown; shown = from
            if (!ok) { aheadUs = -1; return Between(a, a, 0f) }
        }
        return Between(a, ahead!!, part(us, shown, aheadUs))
    }

    // ---- while the timeline is dragged ----

    /** Small copies of frames around the playhead. Going back and forth in them costs nothing. */
    private val small = java.util.TreeMap<Long, Tex>()
    private var reached = -1L               // how far the decoder has come while it fills `small`

    /** The frame nearest to a moment that can be shown within a blink. */
    fun near(us: Long): Tex? {
        if (current != null && shown >= 0 && us >= shown && us < shown + frameUs) return current
        fun closest(): Map.Entry<Long, Tex>? {
            val a = small.floorEntry(us + frameUs / 2); val b = small.higherEntry(us + frameUs / 2)
            return if (a == null) b else if (b == null || us - a.key <= b.key - us) a else b
        }
        closest()?.let { if (kotlin.math.abs(it.key - us) <= frameUs * 2) { time = it.key; return it.value } }
        // Go on decoding when the place is just ahead, or else start from the key frame before it.
        if (reached < 0 || us < reached || us > reached + 1500000) { jump(us); reached = -1 }
        aheadUs = -1
        val until = System.nanoTime() + 70000000L
        var last = -1000000000000L
        while (next()) {
            reached = waitingUs
            val there = waitingUs + frameUs / 2 >= us
            if (there || waitingUs - last >= frameUs * 3 / 2) {
                last = waitingUs
                val k = minOf(1f, 480f / maxOf(width, height))
                val t = small.remove(waitingUs) ?: if (small.size < 56) Tex(maxOf(2, (width * k).toInt()), maxOf(2, (height * k).toInt()))
                    else small.remove(if (us - small.firstKey() > small.lastKey() - us) small.firstKey() else small.lastKey())!!
                val at = waitingUs
                if (show(t)) small[at] = t else t.release()
            } else drop()
            if (there || System.nanoTime() > until && small.isNotEmpty()) break
        }
        shown = -1; base = -1   // the full-size frame is no longer the one the decoder stands at
        return closest()?.also { time = it.key }?.value ?: current
    }

    private fun part(us: Long, a: Long, b: Long) = if (b <= a) 0f else ((us - a).toFloat() / (b - a)).coerceIn(0f, 1f)

    /** The time of the frame that was given last. Corrections made for single frames go by this, never by the time asked for. */
    var time = -1L; private set

    override fun at(asked: Long, reversed: Boolean): Tex? {
        if (reversed) return backwards(asked)
        // Times in files are rounded: a frame that begins half a millisecond later is the one that was meant.
        return forwards(asked + 500).also { time = shown }
    }

    private fun forwards(sourceUs: Long): Tex? {
        if (aheadUs >= 0) {
            if (sourceUs >= aheadUs) { val t = current; current = ahead; ahead = t; shown = aheadUs; aheadUs = -1 }
            else if (sourceUs >= shown) return current
        }
        if (shown >= 0 && sourceUs >= shown && (sourceUs < shown + frameUs || outputDone && waiting < 0 && held < 0)) return current
        val lost = base < 0 || sourceUs < (if (shown >= 0) shown else minOf(base, asked)) || shown < 0 && held < 0 && passed > sourceUs
        // Far behind, a jump helps only when there is a key frame between here and there. Without one it would mean to begin again
        // from an earlier place, and the picture would stand still for seconds.
        if (lost) jump(sourceUs)
        else if (sourceUs > maxOf(passed, shown, base) + 1500000 && sourceUs > tried + 700000) {
            tried = sourceUs
            val at = extractor.sampleTime; val key = keyBefore(sourceUs)
            if (key > maxOf(at, passed) + 300000) { jump(sourceUs); jumped = 0 }   // all from there on is newer than what is shown
            else if (at >= 0) { extractor.seekTo(at, MediaExtractor.SEEK_TO_PREVIOUS_SYNC); while (extractor.sampleTime.let { t -> t >= 0 && t != at } && extractor.advance()) {} }
        }
        reached = -1
        val there = reach(sourceUs, if (patience > 0) System.nanoTime() + patience else 0)
        // Out of time: a late picture still moves. Just after a jump there is only a rush of old ones, and the picture from before stays;
        // but a slow decoder that needs long shows them all the same, because a video that moves late is better than one that stands still.
        if (held >= 0 && (there || shown >= 0 || System.nanoTime() - jumped > 450000000L)) {
            val t = current ?: Tex(width, height)
            val h = held; held = -1
            if (show(t, h, heldUs)) current = t else if (t !== current) t.release()
        }
        return if (shown < 0 && patience > 0) null else current
    }
    private var asked = 0L; private var jumped = 0L; private var tried = Long.MIN_VALUE / 2

    /** The picture from before a jump, while the new one is on its way. */
    val last get() = current
    /** For the log. */
    val state get() = "shown $shown, held $heldUs/$held, passed $passed, base $base, over $outputDone, fed $inputDone"

    private fun backwards(sourceUs: Long): Tex? {
        fun pick() = run.lastOrNull { it.first <= sourceUs + 1000 } ?: run.firstOrNull()
        if (run.isNotEmpty() && sourceUs >= runFrom && sourceUs <= run.last().first + frameUs * 2) return pick()?.also { time = it.first }?.second
        run.forEach { it.second.release() }
        run.clear()
        // One more jump backwards costs a key-frame seek, so keep several frames each time.
        val keep = (70000000 / (width * height * 4)).coerceIn(3, 14)
        runFrom = maxOf(0, sourceUs - frameUs * keep)
        jump(runFrom)
        while (next()) {
            if (run.isNotEmpty() && run.last().first > sourceUs) break   // one frame beyond, for movement
            if (waitingUs < runFrom - frameUs / 2) { drop(); continue }
            val t = Tex(width, height)
            if (show(t)) run.add(shown to t) else t.release()
        }
        shown = -1; base = -1
        return pick()?.also { time = it.first }?.second
    }

    private fun jump(us: Long) { val b = busy; if (b == null) jumpTo(us) else b.with("of that, going to another place in the file") { jumpTo(us) } }

    private fun jumpTo(us: Long) {
        reached = -1
        if (waiting >= 0) drop()
        letHeld()
        extractor.seekTo(us, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        base = maxOf(0L, extractor.sampleTime); asked = us; jumped = System.nanoTime(); passed = -1; tried = Long.MIN_VALUE / 2
        if (fed) {
            codec.flush()
            // A reset before the first answer also throws away the set-up data: send it again.
            if (!answered) { setupLeft.clear(); setupLeft.addAll(setup) }
        }
        inputDone = false; outputDone = false; shown = -1; aheadUs = -1
    }

    /** Decodes until a frame is waiting. False at the end of the file, or when it is later than [until]. */
    private fun next(until: Long = 0): Boolean {
        if (waiting >= 0) return true
        if (System.nanoTime() - quietNs > 200000000L) quietNs = System.nanoTime()
        val giveUp = if (until > 0) until else System.nanoTime() + 3000000000L
        var first = true
        while (!outputDone && (first || System.nanoTime() < giveUp)) {
            first = false
            // All free places are filled at once: the decoder then works ahead and the next picture is there when it is needed.
            while (!inputDone) {
                val i = codec.dequeueInputBuffer(0)
                if (i < 0) break
                feed@ do {
                    fed = true
                    val again = setupLeft.removeFirstOrNull()
                    if (again != null) {
                        codec.getInputBuffer(i)!!.put(again)
                        codec.queueInputBuffer(i, 0, again.size, 0, MediaCodec.BUFFER_FLAG_CODEC_CONFIG)
                        break@feed
                    }
                    val n = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                    if (n < 0) {
                        codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        codec.queueInputBuffer(i, 0, n, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                } while (false)
            }
            val o = if (OneChip.starves(this)) { Thread.sleep(2); -1 } else OneChip.use { codec.dequeueOutputBuffer(info, 2000) }
            if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED || o >= 0) answered = true
            if (o < 0) {
                if (held >= 0 && held != ASIDE && System.nanoTime() - quietNs > (if (tight) 5000000L else 25000000L)) layAside()
                continue
            }
            quietNs = System.nanoTime()
            val last = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
            if (last) outputDone = true
            if (info.size > 0 || !last) {
                waiting = o; waitingUs = info.presentationTimeUs; passed = waitingUs
                return true
            }
            codec.releaseOutputBuffer(o, false)
        }
        return false
    }

    private fun drop() { codec.releaseOutputBuffer(waiting, false); waiting = -1 }

    private fun show(t: Tex): Boolean { val w = waiting; waiting = -1; return show(t, w, waitingUs) }

    private fun show(t: Tex, buffer: Int, us: Long): Boolean {
        if (buffer == ASIDE) { aside!!.copyTo(t); shown = us; return true }
        arrived.drainPermits()
        codec.releaseOutputBuffer(buffer, true)
        shown = us
        val asked = System.nanoTime()
        val there = arrived.tryAcquire(if (patience > 0) 150 else 3000, TimeUnit.MILLISECONDS)
        busy?.add("of that, waiting for the picture of the decoder", System.nanoTime() - asked)
        if (!there) return false
        input.updateTexImage()
        input.getTransformMatrix(matrix)
        val m = FloatArray(16)
        Matrix.multiplyMM(m, 0, matrix, 0, upright, 0)
        glDisable(GL_BLEND)
        t.target()
        // A quarter of an output pixel, in the source's own coordinates.
        val turned = kotlin.math.abs(upright[0]) < .5f
        blit.use().bind("image", 0, oes, Program.EXTERNAL)
            .set("spread", spread / (if (turned) t.height else t.width), spread / (if (turned) t.width else t.height)).draw(texMatrix = m)
        return true
    }

    private var ended = false

    /** Lets go of the decoder. That can take a tenth of a second, and may be done on another thread. */
    @Synchronized fun end() {
        if (ended) return
        ended = true; OneChip.leave(this)
        try { codec.stop() } catch (_: Exception) {}
        codec.release(); extractor.release()
    }

    override fun release() {
        end()
        eye.release()
        current?.release(); ahead?.release(); aside?.release(); aside = null
        small.values.forEach { it.release() }; small.clear()
        run.forEach { it.second.release() }
        run.clear()
    }

    private companion object {
        /** Stands for a held frame that was painted already. */
        const val ASIDE = 1000000
        // Frame signals must not wait for the GL thread, which is the one waiting for them.
        val listener by lazy { Handler(HandlerThread("cutvex-frames").apply { start() }.looper) }
    }
}
