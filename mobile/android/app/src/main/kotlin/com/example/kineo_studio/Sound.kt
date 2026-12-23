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

/** One file's sound, decoded once to 48 kHz stereo on disk so any moment can be read at once. */
class PcmFile(private val context: Context, private val uri: Uri, private val file: File) {
    @Volatile private var frames = 0L
    @Volatile var finished = false; private set
    private val reader: RandomAccessFile
    private var block = ShortArray(0)
    private var blockAt = 0L
    @Volatile private var closed = false

    init {
        file.parentFile?.mkdirs()
        if (file.exists()) { frames = file.length() / 4; finished = true }
        val live = if (finished) file else File("${file.path}.${System.nanoTime()}.part").also { it.delete(); it.createNewFile() }
        reader = RandomAccessFile(live, "r")
        if (!finished) Thread({ decode(live) }, "cutvex-sound").start()
    }

    private fun decode(live: File) {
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
                fun put(l: Float, r: Float) {
                    for (v in floatArrayOf(l, r)) { val s = (v * 32767f).toInt().coerceIn(-32768, 32767); out.write(s); out.write(s shr 8) }
                    written++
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
}

/** Mixes every audible clip, asking the engine what plays when. Used by preview and export. */
class Mixer(private val context: Context, private val waitMs: Long) {
    private class Voice(val pcm: PcmFile) { var position = -1L; var gain = -1f; var fresh = true }
    private val files = HashMap<String, PcmFile>()
    private val voices = HashMap<String, Voice>()
    private val pair = FloatArray(2)

    fun reset() = voices.clear()

    /** Starts decoding every sound of the project ahead of time. */
    fun prepare(timeline: NativeTimeline) {
        val tracks = timeline.project.getJSONArray("tracks")
        for (t in 0 until tracks.length()) {
            val clips = tracks.getJSONObject(t).getJSONArray("clips")
            for (i in 0 until clips.length()) clips.getJSONObject(i).let { if (it.optBoolean("hasAudio")) file(it.getString("source")) }
        }
    }

    private fun file(source: String) = files.getOrPut(source) {
        PcmFile(context, Uri.parse(source), File(context.cacheDir, "sound/${source.hashCode().toUInt()}_${source.length}.pcm"))
    }

    /** Fills [out] with interleaved stereo for the [out].size / 2 samples that follow [startFrame]. */
    fun mix(timeline: NativeTimeline, startFrame: Long, out: FloatArray) {
        out.fill(0f)
        val n = out.size / 2
        val items = timeline.frameAt(startFrame * 1000000 / RATE).getJSONArray("audio")
        val alive = HashSet<String>()
        for (k in 0 until items.length()) {
            val a = items.getJSONObject(k)
            val id = a.getString("clipId")
            alive.add(id)
            val v = voices.getOrPut(id) { Voice(file(a.getString("source"))) }
            val step = if (a.getBoolean("reversed")) -1 else 1
            val wanted = a.getLong("sourceTimeUs") * RATE / 1000000
            // Rounding differs by a sample or two between blocks; only follow real jumps.
            if (v.fresh || abs(wanted - v.position) > 96) v.position = wanted
            val gain = a.getDouble("gain").toFloat()
            var g = if (v.fresh) gain else v.gain
            v.fresh = false
            if (!v.pcm.ready(v.position + n, waitMs)) { v.position += (n * step).toLong(); v.gain = gain; continue }
            val slope = (gain - g) / n
            for (i in 0 until n) {
                v.pcm.sample(v.position, pair)
                out[i * 2] += pair[0] * g; out[i * 2 + 1] += pair[1] * g
                g += slope
                v.position += step
            }
            v.gain = gain
        }
        voices.keys.retainAll(alive)
        // Rounds off peaks above full level instead of clipping them hard.
        for (i in out.indices) { val s = out[i]; if (abs(s) > .8f) out[i] = (if (s > 0) 1 else -1) * (.8f + .2f * tanh((abs(s) - .8f) / .2f)) }
    }

    fun release() { files.values.forEach { it.release() }; files.clear(); voices.clear() }
}
