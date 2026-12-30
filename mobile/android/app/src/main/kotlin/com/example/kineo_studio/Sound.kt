package com.example.kineo_studio

import android.content.Context
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.util.Log
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.tanh

const val RATE = 48000

/** Every mixing step; also the overlap of the time stretcher. */
const val BLOCK = 1024

/** One file's sound, decoded once to 48 kHz stereo on disk so any moment can be read at once. */
class PcmFile(private val context: Context, private val uri: Uri, private val file: File) {
    @Volatile private var frames = 0L
    @Volatile var finished = false; private set
    private val reader: RandomAccessFile
    private var block = ShortArray(0)
    private var blockAt = 0L
    @Volatile private var closed = false
    private val begun = java.util.concurrent.atomic.AtomicBoolean(false)
    private val live: File

    init {
        file.parentFile?.mkdirs()
        if (file.exists()) { frames = file.length() / 4; finished = true }
        live = if (finished) file else File("${file.path}.${System.nanoTime()}.part").also { it.delete(); it.createNewFile() }
        reader = RandomAccessFile(live, "r")
        if (!finished) work.execute { if (!begun.getAndSet(true)) decode() }
    }

    /** Somebody listens to it now: it does not wait for its turn. */
    fun now() { if (!finished && !begun.getAndSet(true)) Thread({ decode() }, "cutvex-sound").start() }

    private fun decode() {
        // The picture and the finger go first.
        android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_DEFAULT + 4)
        val x = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            x.setDataSource(context, uri, null)
            val track = (0 until x.trackCount).firstOrNull { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith("audio/") }
            if (track == null) { finished = true; return }
            x.selectTrack(track)
            val f = x.getTrackFormat(track)
            var rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE); var channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var float = false
            codec = MediaCodec.createDecoderByType(f.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(f, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var done = false; var position = -1.0; var lastL = 0f; var lastR = 0f
            live.outputStream().buffered(1 shl 16).use { out ->
                var written = 0L
                val bytes = ByteArray(1 shl 15); var full = 0
                fun put(l: Float, r: Float) {
                    val a = (l * 32767f).toInt().coerceIn(-32768, 32767); val b = (r * 32767f).toInt().coerceIn(-32768, 32767)
                    bytes[full] = a.toByte(); bytes[full + 1] = (a shr 8).toByte(); bytes[full + 2] = b.toByte(); bytes[full + 3] = (b shr 8).toByte()
                    full += 4; written++
                    if (full == bytes.size) { out.write(bytes, 0, full); full = 0 }
                }
                while (!closed) {
                    if (!done) {
                        val i = codec.dequeueInputBuffer(2000)
                        if (i >= 0) {
                            val n = x.readSampleData(codec.getInputBuffer(i)!!, 0)
                            if (n < 0) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); done = true }
                            else { codec.queueInputBuffer(i, 0, n, x.sampleTime, 0); x.advance() }
                        }
                    }
                    val o = codec.dequeueOutputBuffer(info, 2000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val g = codec.outputFormat
                        rate = g.getInteger(MediaFormat.KEY_SAMPLE_RATE); channels = g.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        float = g.containsKey(MediaFormat.KEY_PCM_ENCODING) && g.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    }
                    if (o < 0) continue
                    val b = codec.getOutputBuffer(o)!!.order(ByteOrder.nativeOrder())
                    b.position(info.offset); b.limit(info.offset + info.size)
                    val n = info.size / (if (float) 4 else 2) / channels
                    if (position < 0 && n > 0) {
                        // Sound that starts after the picture keeps its delay.
                        repeat((info.presentationTimeUs * RATE / 1000000).toInt().coerceIn(0, RATE * 5)) { put(0f, 0f) }
                        position = 0.0
                    }
                    val step = rate.toDouble() / RATE
                    for (k in 0 until n) {
                        var l = 0f; var r = 0f
                        for (c in 0 until channels) {
                            val v = if (float) b.float else b.short / 32768f
                            if (c == 0) { l = v; r = v } else if (c == 1) r = v
                        }
                        // position: how far the next output sample lies between the last and this input sample
                        while (position < 1.0) { val p = position.toFloat(); put(lastL + (l - lastL) * p, lastR + (r - lastR) * p); position += step }
                        position -= 1.0
                        lastL = l; lastR = r
                    }
                    codec.releaseOutputBuffer(o, false)
                    if (full > 0) { out.write(bytes, 0, full); full = 0 }
                    out.flush()
                    frames = written
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            if (!closed) live.renameTo(file)
        } catch (e: Exception) {
            Log.e("Cutvex", "cannot read the sound of $uri", e)
        } finally {
            if (live.exists() && live != file) live.delete()  // readers that are open keep working
            finished = true
            try { codec?.stop() } catch (_: Exception) {}
            codec?.release(); x.release()
        }
    }

    /** Waits until this position is decoded. Preview gives up quickly, export does not. */
    fun ready(frame: Long, waitMs: Long): Boolean {
        now()
        val end = System.currentTimeMillis() + waitMs
        while (!finished && frames <= frame && System.currentTimeMillis() < end) Thread.sleep(4)
        return finished || frames > frame
    }

    val length get() = frames

    /** Reads one stereo sample pair into [out]; silence outside the file. */
    fun sample(frame: Long, out: FloatArray) {
        if (frame < 0 || frame >= frames) { out[0] = 0f; out[1] = 0f; return }
        if (frame < blockAt || frame >= blockAt + block.size / 2) load(frame)
        val i = ((frame - blockAt) * 2).toInt()
        if (i + 1 >= block.size) { out[0] = 0f; out[1] = 0f; return }
        out[0] = block[i] / 32768f; out[1] = block[i + 1] / 32768f
    }

    private fun load(frame: Long) {
        val from = maxOf(0, frame - 4096)
        val n = minOf(16384L, frames - from).toInt()
        val bytes = ByteArray(n * 4)
        reader.seek(from * 4)
        reader.readFully(bytes)
        block = ShortArray(n * 2) { ((bytes[it * 2].toInt() and 255) or (bytes[it * 2 + 1].toInt() shl 8)).toShort() }
        blockAt = from
    }

    fun release() { closed = true; reader.close() }

    private companion object {
        /** Sounds that are not heard yet are read one after the other: ten at once would leave a weak phone nothing for the picture. */
        val work: java.util.concurrent.Executor by lazy { java.util.concurrent.Executors.newSingleThreadExecutor { Thread(it, "cutvex-sound") } }
    }
}

/** Mixes every audible clip, asking the engine what plays when. Used by preview and export. */
class Mixer(private val context: Context, private val waitMs: Long) {
    private class Voice(val pcm: PcmFile) { var position = -1L; var gain = -1f; var fresh = true; var chain: SoundChain? = null; var recipe = ""; val tail = FloatArray(BLOCK * 2); var stretched = false; var lastWanted = 0L; var missed = false }
    private val files = HashMap<String, PcmFile>()
    private val voices = HashMap<String, Voice>()
    private val pair = FloatArray(2)
    private var speech = 0f                 // how loud the clips are that music makes room for
    private var lowered = 1f

    private val limiter = Limiter()

    fun reset() { voices.clear(); limiter.reset() }

    /** Starts decoding every sound of the project ahead of time. */
    fun prepare(timeline: NativeTimeline) {
        val tracks = timeline.project.getJSONArray("tracks")
        for (t in 0 until tracks.length()) {
            val clips = tracks.getJSONObject(t).getJSONArray("clips")
            for (i in 0 until clips.length()) clips.getJSONObject(i).let { if (it.optBoolean("hasAudio")) file(source(it)) }
        }
    }

    /** A cleaned copy of the sound takes the place of the original. */
    private fun source(o: org.json.JSONObject) = o.optJSONObject("sound")?.optString("file").orEmpty().ifEmpty { o.getString("source") }

    private fun file(source: String) = files.getOrPut(source) {
        PcmFile(context, Uri.parse(source), File(context.cacheDir, "sound/${source.hashCode().toUInt()}_${source.length}.pcm"))
    }

    /** Fills [out] with interleaved stereo for the [out].size / 2 samples that follow [startFrame]. */
    fun mix(timeline: NativeTimeline, startFrame: Long, out: FloatArray) {
        out.fill(0f)
        val n = out.size / 2
        val items = timeline.soundAt(startFrame * 1000000 / RATE).getJSONArray("audio")
        val alive = HashSet<String>()
        val music = FloatArray(out.size)        // clips that step back while others speak
        for (k in 0 until items.length()) {
            val a = items.getJSONObject(k)
            val id = a.getString("clipId") + source(a)
            alive.add(id)
            val v = voices.getOrPut(id) { Voice(file(source(a))) }
            val step = if (a.getBoolean("reversed")) -1 else 1
            val wanted = a.getLong("sourceTimeUs") * RATE / 1000000
            // Rounding differs by a sample or two between blocks; only follow real jumps.
            if (v.fresh || a.getBoolean("curved") || abs(a.getDouble("speed") - 1) > .001 || abs(wanted - v.position) > 96) v.position = wanted
            val gain = a.getDouble("gain").toFloat()
            var g = if (v.fresh) gain else v.gain
            v.fresh = false
            // While playing it waits once at most. Waiting again and again would hold up the clock, and with it the picture.
            val there = v.pcm.ready(v.position + n, if (v.missed && waitMs < 1000) 0 else waitMs)
            v.missed = !there
            if (!there) { v.position += (n * step).toLong(); v.gain = gain; continue }
            val slope = (gain - g) / n
            val sound = a.optJSONObject("sound")
            val recipe = sound?.toString() ?: "{}"
            if (recipe != v.recipe) { v.recipe = recipe; v.chain = sound?.let { SoundChain.of(it) } }
            val bus = if (sound?.optBoolean("duck") == true) music else out
            val moving = a.getBoolean("curved") || abs(a.getDouble("speed") - 1) > .001
            if (moving && n == BLOCK) {
                if (sound?.optBoolean("keepPitch", true) != false) stretch(v, wanted, step) else glide(v, wanted, step, a.getDouble("speed"))
            } else v.stretched = false
            for (i in 0 until n) {
                if (moving && n == BLOCK) { pair[0] = work[i * 2]; pair[1] = work[i * 2 + 1] } else v.pcm.sample(v.position, pair)
                v.chain?.run(pair)
                bus[i * 2] += pair[0] * g; bus[i * 2 + 1] += pair[1] * g
                g += slope
                v.position += step
            }
            v.gain = gain
        }
        voices.keys.retainAll(alive)
        for (i in 0 until n) {
            val level = maxOf(abs(out[i * 2]), abs(out[i * 2 + 1]))
            // Reacts within 10 ms and lets go over about half a second.
            speech += (level - speech) * (if (level > speech) .002f else .00004f)
            val goal = if (speech > .02f) .25f else 1f
            lowered += (goal - lowered) * (if (goal < lowered) .0004f else .00006f)
            out[i * 2] += music[i * 2] * lowered; out[i * 2 + 1] += music[i * 2 + 1] * lowered
        }
        limiter.run(out)
    }

    private val work = FloatArray(BLOCK * 2)
    private val fade = FloatArray(BLOCK) { val x = kotlin.math.sin(Math.PI / 2 * (it + .5) / BLOCK).toFloat(); x * x }

    /**
     * Changes speed without changing pitch: every block is a fresh piece of the source, laid over the
     * end of the previous piece where the two waves line up best.
     */
    private fun stretch(v: Voice, wanted: Long, step: Int) {
        var best = 0
        if (v.stretched) {
            fun match(shift: Int, every: Int): Float {
                var dot = 0f; var power = 1e-6f
                var i = 0
                while (i < BLOCK) {
                    v.pcm.sample(wanted + (shift + i) * step, pair)
                    val x = pair[0] + pair[1]; val y = v.tail[i * 2] + v.tail[i * 2 + 1]
                    dot += x * y; power += x * x
                    i += every
                }
                return dot / kotlin.math.sqrt(power)
            }
            var top = -1e9f
            for (s in -560..560 step 14) { val m = match(s, 8); if (m > top) { top = m; best = s } }
            val middle = best; top = -1e9f
            for (s in middle - 13..middle + 13) { val m = match(s, 4); if (m > top) { top = m; best = s } }
        }
        for (i in 0 until BLOCK) {
            v.pcm.sample(wanted + (best + i) * step, pair)
            val a = if (v.stretched) fade[i] else 1f
            work[i * 2] = pair[0] * a + v.tail[i * 2] * (1 - a)
            work[i * 2 + 1] = pair[1] * a + v.tail[i * 2 + 1] * (1 - a)
            v.pcm.sample(wanted + (best + BLOCK + i) * step, pair)
            v.tail[i * 2] = pair[0]; v.tail[i * 2 + 1] = pair[1]
        }
        v.stretched = true
    }

    /** Like a record played faster or slower: the pitch moves with the speed. */
    private fun glide(v: Voice, wanted: Long, step: Int, speed: Double) {
        val rate = if (v.stretched) (wanted - v.lastWanted).toDouble() / BLOCK else speed * step
        val from = if (v.stretched) v.lastWanted else wanted
        val other = FloatArray(2)
        for (i in 0 until BLOCK) {
            val x = from + i * rate; val k = Math.floor(x).toLong(); val f = (x - k).toFloat()
            v.pcm.sample(k, pair); v.pcm.sample(k + 1, other)
            work[i * 2] = pair[0] + (other[0] - pair[0]) * f; work[i * 2 + 1] = pair[1] + (other[1] - pair[1]) * f
        }
        v.lastWanted = wanted; v.stretched = true
    }

    fun release() { files.values.forEach { it.release() }; files.clear(); voices.clear() }
}

/**
 * Keeps loud sound clean: it looks 5 ms ahead and turns the whole mix down smoothly just before a peak would go over full level,
 * then lets go slowly. That makes quiet sound up to ten times louder without the crackling of cut-off peaks.
 */
class Limiter {
    private val ahead = RATE / 200
    private val line = FloatArray(ahead * 2)
    private val need = FloatArray(ahead + 1); private val due = LongArray(ahead + 1)   // the lowest gains to come, in order
    private var head = 0; private var count = 0
    private var at = 0; private var clock = 0L; private var gain = 1f
    private val down = 1 - Math.exp(-6.0 / ahead).toFloat(); private val up = 1 - Math.exp(-1.0 / (RATE * .15)).toFloat()

    fun reset() { line.fill(0f); head = 0; count = 0; at = 0; clock = 0; gain = 1f }

    fun run(out: FloatArray) {
        for (i in 0 until out.size / 2) {
            val l = out[i * 2]; val r = out[i * 2 + 1]
            val g = TOP / maxOf(TOP, abs(l), abs(r))
            while (count > 0 && need[(head + count - 1) % need.size] >= g) count--
            need[(head + count) % need.size] = g; due[(head + count) % need.size] = clock; count++
            if (due[head] < clock - ahead) { head = (head + 1) % need.size; count-- }
            val goal = need[head]
            gain += (goal - gain) * (if (goal < gain) down else up)
            for (c in 0..1) {
                val s = line[at * 2 + c] * gain; line[at * 2 + c] = if (c == 0) l else r
                // What little is left over is rounded off.
                out[i * 2 + c] = if (abs(s) <= TOP) s else (if (s > 0) 1 else -1) * (TOP + (1 - TOP) * tanh((abs(s) - TOP) / (1 - TOP)))
            }
            at = (at + 1) % ahead; clock++
        }
    }

    private companion object { const val TOP = .96f }
}

/** Equaliser and voice effects for one clip. */
class SoundChain private constructor(private val eq: List<Biquad>, private val voice: String) {
    private class Biquad(private val b0: Float, private val b1: Float, private val b2: Float, private val a1: Float, private val a2: Float) {
        private val z = FloatArray(4)
        fun run(p: FloatArray) {
            for (c in 0..1) {
                val x = p[c]; val y = b0 * x + z[c]
                z[c] = b1 * x - a1 * y + z[c + 2]
                z[c + 2] = b2 * x - a2 * y
                p[c] = y
            }
        }
    }

    private val delay = Array(2) { FloatArray(RATE) }
    private var at = 0
    private var phase = 0.0
    private var clock = 0L
    private val band = if (voice == "phone" || voice == "radio") listOf(pass(true, if (voice == "phone") 400.0 else 250.0), pass(false, if (voice == "phone") 3000.0 else 4500.0)) else emptyList()
    private val tail = intArrayOf(1423, 1811, 2293, 2777)
    private val shift = when (voice) { "deep" -> .8f; "monster" -> .62f; "chipmunk" -> 1.5f; else -> 1f }
    private var head = 0.0

    fun run(p: FloatArray) {
        for (e in eq) e.run(p)
        if (voice == "none") return
        clock++
        if (shift != 1f) pitch(p)
        when (voice) {
            "robot" -> { phase += 2 * Math.PI * 70 / RATE; val m = kotlin.math.sin(phase).toFloat(); echo(p, RATE / 90, .4f); p[0] *= .3f + .8f * m; p[1] *= .3f + .8f * m }
            "monster" -> { p[0] = tanh(p[0] * 2.2f) * .7f; p[1] = tanh(p[1] * 2.2f) * .7f }
            "echo" -> echo(p, RATE * 3 / 10, .45f)
            "hall" -> hall(p)
            "phone", "radio" -> {
                for (b in band) b.run(p)
                val drive = if (voice == "radio") 5f else 2.5f; val level = if (voice == "radio") .33f else .5f   // about as loud as the voice was
                for (c in 0..1) p[c] = tanh(p[c] * drive) * level
            }
        }
    }

    private fun echo(p: FloatArray, frames: Int, back: Float) {
        val from = (at - frames + RATE) % RATE
        for (c in 0..1) { val y = p[c] + delay[c][from] * back; delay[c][at] = y; p[c] = y }
        at = (at + 1) % RATE
    }

    private fun hall(p: FloatArray) {
        for (c in 0..1) {
            var wet = 0f
            for ((i, d) in tail.withIndex()) wet += delay[c][(at - d - c * 37 + RATE) % RATE] * (if (i % 2 == 0) 1 else -1)
            // Four echoes feed each other: together they must give back less than they get, or the sound grows without end.
            delay[c][at] = p[c] * .5f + wet * .215f
            p[c] = p[c] * .75f + wet * .5f
        }
        at = (at + 1) % RATE
    }

    /** Two reading heads, half a window apart, cross-fade while they glide through a short delay. */
    private fun pitch(p: FloatArray) {
        val window = 2400
        delay[0][at] = p[0]; delay[1][at] = p[1]
        head = (head + 1 - shift + window) % window
        for (c in 0..1) {
            var y = 0f
            for (k in 0..1) {
                val d = (head + k * window / 2) % window
                val i = d.toInt(); val f = (d - i).toFloat()
                val a = delay[c][(at - i + RATE) % RATE]; val b = delay[c][(at - i - 1 + RATE) % RATE]
                y += (a + (b - a) * f) * kotlin.math.sin(Math.PI * d / window).toFloat().let { it * it }
            }
            p[c] = y
        }
        at = (at + 1) % RATE
    }

    companion object {
        private val BANDS = doubleArrayOf(60.0, 230.0, 910.0, 3600.0, 14000.0)

        fun of(s: org.json.JSONObject): SoundChain? {
            val gains = s.optJSONArray("eq")
            val eq = if (gains == null) emptyList() else BANDS.indices.filter { abs(gains.getDouble(it)) > .05 }.map { peak(BANDS[it], gains.getDouble(it)) }
            val voice = s.optString("voice", "none")
            return if (eq.isEmpty() && voice == "none") null else SoundChain(eq, voice)
        }

        private fun peak(hz: Double, db: Double): Biquad {
            val a = Math.pow(10.0, db / 40); val w = 2 * Math.PI * hz / RATE; val alpha = Math.sin(w) / 1.8; val c = Math.cos(w); val n = 1 + alpha / a
            return Biquad(((1 + alpha * a) / n).toFloat(), (-2 * c / n).toFloat(), ((1 - alpha * a) / n).toFloat(), (-2 * c / n).toFloat(), ((1 - alpha / a) / n).toFloat())
        }

        private fun pass(high: Boolean, hz: Double): Biquad {
            val w = 2 * Math.PI * hz / RATE; val alpha = Math.sin(w) / 1.414; val c = Math.cos(w); val n = 1 + alpha
            val e = if (high) (1 + c) / 2 else (1 - c) / 2
            return Biquad((e / n).toFloat(), ((if (high) -2 else 2) * e / n).toFloat(), (e / n).toFloat(), (-2 * c / n).toFloat(), ((1 - alpha) / n).toFloat())
        }
    }
}

/** Loudness pictures and beats, worked out from the decoded sound. */
object Listen {
    fun open(context: Context, source: String) =
        PcmFile(context, Uri.parse(source), File(context.cacheDir, "sound/${source.hashCode().toUInt()}_${source.length}.pcm"))

    /** Loudest value of every 1/[perSecond] s, 0 to 255. */
    fun peaks(pcm: PcmFile, perSecond: Int): ByteArray {
        while (!pcm.finished) Thread.sleep(20)
        val hop = RATE / perSecond; val n = (pcm.length / hop).toInt(); val p = FloatArray(2)
        return ByteArray(n) { k ->
            var m = 0f
            for (i in 0 until hop step 6) { pcm.sample(k.toLong() * hop + i, p); m = maxOf(m, abs(p[0]), abs(p[1])) }
            (m * 255).toInt().coerceIn(0, 255).toByte()
        }
    }

    /**
     * How loud a piece sounds, in decibels below full level, measured like broadcasters do: low rumble counts less, high tones more,
     * and pauses do not count. -100 for silence.
     */
    fun loudness(pcm: PcmFile, fromUs: Long, toUs: Long): Double {
        val from = fromUs * RATE / 1000000; val to = toUs * RATE / 1000000
        while (!pcm.finished && pcm.length < to) Thread.sleep(20)
        val end = minOf(to, pcm.length); val hop = RATE / 10; val n = ((end - from) / hop).toInt()
        if (n < 1) return -100.0
        // ITU-R BS.1770, the two filters for 48 kHz.
        val a = arrayOf(doubleArrayOf(1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, .73248077421585), doubleArrayOf(1.0, -2.0, 1.0, -1.99004745483398, .99007225036621))
        val z = Array(2) { DoubleArray(4) }; val p = FloatArray(2)
        // A long recording is judged by pieces from all of it.
        val every = maxOf(1, n / 3000)
        val power = ArrayList<Double>()
        for (k in 0 until n step every) {
            var e = 0.0
            for (i in 0 until hop) {
                pcm.sample(from + k.toLong() * hop + i, p)
                for (c in 0..1) {
                    var x = p[c].toDouble()
                    for (f in 0..1) { val q = a[f]; val m = z[c]; val y = q[0] * x + m[f * 2]; m[f * 2] = q[1] * x - q[3] * y + m[f * 2 + 1]; m[f * 2 + 1] = q[2] * x - q[4] * y; x = y }
                    e += x * x
                }
            }
            power.add(e / hop)
        }
        fun db(v: Double) = -.691 + 10 * Math.log10(v + 1e-12)
        val heard = power.filter { db(it) > -70 }; if (heard.isEmpty()) return -100.0
        val floor = db(heard.average()) - 10
        return db(heard.filter { db(it) > floor }.average())
    }

    /** Beat times in seconds: finds the steady tempo that best fits the sudden rises in loudness. */
    fun beats(pcm: PcmFile): List<Double> {
        while (!pcm.finished) Thread.sleep(20)
        val hop = 480; val n = (pcm.length / hop).toInt(); if (n < 200) return emptyList()
        val p = FloatArray(2); var low = 0f
        val energy = FloatArray(n) { k ->
            var e = 0f
            for (i in 0 until hop step 2) { pcm.sample(k.toLong() * hop + i, p); val x = (p[0] + p[1]) / 2; low += (x - low) * .03f; e += low * low * 6 + x * x * .15f }
            Math.log10(1e-7 + e / hop).toFloat()
        }
        val rise = FloatArray(n) { k -> if (k < 3) 0f else maxOf(0f, energy[k] - energy[k - 3]) }
        val mean = rise.average().toFloat()
        for (k in rise.indices) rise[k] = maxOf(0f, rise[k] - mean)
        var best = 50; var score = -1.0
        for (lag in 32..100) {                  // 60 to 187 beats per minute
            var s = 0.0
            for (k in lag * 2 until n) s += rise[k] * (rise[k - lag] + .5 * rise[k - lag * 2])
            val bpm = 6000.0 / lag
            s *= Math.exp(-.5 * Math.pow(Math.log(bpm / 115) / .55, 2.0))   // prefers ordinary tempos
            if (s > score) { score = s; best = lag }
        }
        // Follows the beat through the song, allowing small tempo changes.
        val total = FloatArray(n); val from = IntArray(n) { -1 }
        for (k in 0 until n) {
            var m = 0f
            for (d in best * 8 / 10..best * 12 / 10) if (k - d >= 0) {
                val off = Math.log(d.toDouble() / best); val v = total[k - d] - (off * off * 60).toFloat() * (mean + .02f)
                if (v > m) { m = v; from[k] = k - d }
            }
            total[k] = rise[k] + m
        }
        var k = (maxOf(0, n - best * 2) until n).maxByOrNull { total[it] } ?: return emptyList()
        val out = ArrayList<Double>()
        while (k >= 0) { out.add(k * hop.toDouble() / RATE); k = from[k] }
        out.reverse()   // in place: List.reversed() does not exist before Android 15
        return out
    }
}

/** Takes noise out of speech, or splits voices from music, in overlapping slices of the spectrum. */
object Clean {
    private const val N = 2048
    private const val HOP = N / 4

    fun run(pcm: PcmFile, out: File, mode: String): String {
        while (!pcm.finished) Thread.sleep(20)
        val total = pcm.length
        if (mode == "speech") return speech(pcm, out)
        require(total > N) { "this sound is too short" }
        val window = FloatArray(N) { (.5 - .5 * Math.cos(2 * Math.PI * it / N)).toFloat() }
        val l = FloatArray(N * 2); val r = FloatArray(N * 2); val p = FloatArray(2)
        fun load(at: Long) {
            for (i in 0 until N) { pcm.sample(at + i, p); l[i * 2] = p[0] * window[i]; l[i * 2 + 1] = 0f; r[i * 2] = p[1] * window[i]; r[i * 2 + 1] = 0f }
            fft(l, false); fft(r, false)
        }
        // The quietest fifth of each frequency tells how strong the background noise is there (its power, on average).
        val floor = FloatArray(N / 2 + 1); val before = FloatArray(N / 2 + 1)
        if (mode == "noise") {
            val looks = 200; val seen = Array(N / 2 + 1) { FloatArray(looks) }
            for (k in 0 until looks) { load((total - N) * k / looks); for (b in floor.indices) seen[b][k] = Math.hypot(l[b * 2].toDouble(), l[b * 2 + 1].toDouble()).toFloat() }
            for (b in floor.indices) { seen[b].sort(); val q = seen[b][looks / 5] / .668f; floor[b] = 2 * q * q }
            val rough = floor.copyOf()
            for (b in floor.indices) { var s = 0f; for (d in -2..2) s += rough[(b + d).coerceIn(0, N / 2)]; floor[b] = maxOf(s / 5, 1e-9f) }
        }
        val gain = FloatArray(N / 2 + 1) { 1f }
        val mixL = FloatArray(N); val mixR = FloatArray(N)
        out.parentFile?.mkdirs()
        java.io.RandomAccessFile(out, "rw").use { f ->
            f.setLength(0); f.write(ByteArray(44))
            val bytes = java.nio.ByteBuffer.allocate(HOP * 4).order(ByteOrder.LITTLE_ENDIAN)
            var at = -(N - HOP).toLong(); var written = 0L
            while (written < total) {
                load(at)
                for (b in 0..N / 2) {
                    val lx = l[b * 2]; val ly = l[b * 2 + 1]; val rx = r[b * 2]; val ry = r[b * 2 + 1]
                    val ml = kotlin.math.sqrt(lx * lx + ly * ly); val mr = kotlin.math.sqrt(rx * rx + ry * ry)
                    var g = 1f
                    if (mode == "noise") {
                        // How far the voice stands above the noise, judged together with the moment before: this keeps soft sounds and leaves no chirping.
                        val e = maxOf(ml, mr); val now = e * e / floor[b]; val voice = .92f * before[b] + .08f * maxOf(now - 1, 0f)
                        g = maxOf(.06f, voice / (1 + voice)); before[b] = g * g * now; gain[b] = g
                    } else {
                        // Voices usually sit in the middle: alike on the left and the right.
                        val same = if (ml + mr < 1e-6f) 0f else (2 * (lx * rx + ly * ry) / (ml * ml + mr * mr + 1e-9f)).coerceIn(0f, 1f)
                        val hz = b * RATE.toFloat() / N
                        val voice = if (hz < 110 || hz > 9000) 0f else same * same * same
                        g = if (mode == "vocals") voice else 1 - voice
                    }
                    // Rises at once and falls slowly, which avoids chirping.
                    gain[b] = if (g > gain[b]) g else gain[b] * .7f + g * .3f
                    for (a in arrayOf(l, r)) {
                        a[b * 2] *= gain[b]; a[b * 2 + 1] *= gain[b]
                        if (b > 0 && b < N / 2) { a[(N - b) * 2] = a[b * 2]; a[(N - b) * 2 + 1] = -a[b * 2 + 1] }
                    }
                }
                fft(l, true); fft(r, true)
                for (i in 0 until N) { mixL[i] += l[i * 2] * window[i] / 1.5f; mixR[i] += r[i * 2] * window[i] / 1.5f }
                if (at >= 0) {
                    val n = minOf(HOP.toLong(), total - written).toInt()
                    bytes.clear()
                    for (i in 0 until n) for (v in floatArrayOf(mixL[i], mixR[i])) bytes.putShort((v * 32767).toInt().coerceIn(-32768, 32767).toShort())
                    f.write(bytes.array(), 0, n * 4)
                    written += n
                }
                System.arraycopy(mixL, HOP, mixL, 0, N - HOP); mixL.fill(0f, N - HOP); System.arraycopy(mixR, HOP, mixR, 0, N - HOP); mixR.fill(0f, N - HOP)
                at += HOP
            }
            val size = (written * 4).toInt()
            val h = java.nio.ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            h.put("RIFF".toByteArray()).putInt(36 + size).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(2)
                .putInt(RATE).putInt(RATE * 4).putShort(4).putShort(16).put("data".toByteArray()).putInt(size)
            f.seek(0); f.write(h.array())
        }
        return out.path
    }

    /** Small 16 kHz mono file, enough for speech recognition. */
    private fun speech(pcm: PcmFile, out: File): String {
        val n = (pcm.length / 3).toInt()
        val b = java.nio.ByteBuffer.allocate(44 + n * 2).order(ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray()).putInt(36 + n * 2).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(16000).putInt(32000).putShort(2).putShort(16).put("data".toByteArray()).putInt(n * 2)
        val p = FloatArray(2)
        for (i in 0 until n) { var s = 0f; for (k in 0..2) { pcm.sample(i * 3L + k, p); s += p[0] + p[1] }; b.putShort((s / 6 * 32767).toInt().coerceIn(-32768, 32767).toShort()) }
        out.writeBytes(b.array())
        return out.path
    }

    /** In-place radix-2 transform of interleaved complex numbers. */
    private fun fft(a: FloatArray, back: Boolean) {
        val n = a.size / 2
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) { j = j xor bit; bit = bit shr 1 }
            j = j xor bit
            if (i < j) { val x = a[i * 2]; a[i * 2] = a[j * 2]; a[j * 2] = x; val y = a[i * 2 + 1]; a[i * 2 + 1] = a[j * 2 + 1]; a[j * 2 + 1] = y }
        }
        var len = 2
        while (len <= n) {
            val ang = 2 * Math.PI / len * (if (back) 1 else -1)
            val wr = Math.cos(ang); val wi = Math.sin(ang)
            var i = 0
            while (i < n) {
                var cr = 1.0; var ci = 0.0
                for (k in 0 until len / 2) {
                    val u = (i + k) * 2; val v = u + len
                    val xr = (a[v] * cr - a[v + 1] * ci).toFloat(); val xi = (a[v] * ci + a[v + 1] * cr).toFloat()
                    a[v] = a[u] - xr; a[v + 1] = a[u + 1] - xi; a[u] += xr; a[u + 1] += xi
                    val t = cr * wr - ci * wi; ci = cr * wi + ci * wr; cr = t
                }
                i += len
            }
            len = len shl 1
        }
        if (back) for (i in a.indices) a[i] = a[i] / n
    }
}
