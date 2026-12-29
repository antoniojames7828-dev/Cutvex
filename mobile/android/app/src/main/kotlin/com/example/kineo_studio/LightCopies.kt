package com.example.kineo_studio

import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.opengl.GLES30.*
import android.os.Bundle
import android.util.Log
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.nio.ByteBuffer

/** A small copy of a video, only for the preview. [shiftUs] is the time of its first frame in the full file. */
class LightCopy(val file: File, val shiftUs: Long)

/**
 * Makes a light copy of every video of the project: smaller, and with a key frame every half second, so that any place in it is there
 * at once and two of them can be read at the same time. It works in the background and only while nothing plays or moves.
 * Exports never use the copies.
 */
class LightCopies(private val context: Context, private val side: Int, private val ready: () -> Unit) {
    private val lean = Phone.lean(context)
    private val room = if (lean) 300000000L else 700000000L
    @Volatile private var soft = lean
    private val folder = File(context.cacheDir, "light").apply { mkdirs() }
    private val copies = java.util.concurrent.ConcurrentHashMap<String, LightCopy>()
    private val failed = HashMap<String, Int>()
    private val lock = Object()
    private var wanted = listOf<String>()
    @Volatile private var closed = false
    @Volatile private var busyUntil = System.nanoTime() + 1500000000L
    @Volatile private var playing = false

    /** The copy of a video, or null as long as there is none. */
    fun of(source: String): LightCopy? = copies[source]

    fun want(project: org.json.JSONObject) {
        val all = LinkedHashSet<String>()
        val tracks = project.getJSONArray("tracks")
        for (t in 0 until tracks.length()) {
            val clips = tracks.getJSONObject(t).getJSONArray("clips")
            for (i in 0 until clips.length()) clips.getJSONObject(i).let { if (it.optString("type") == "video") all.add(it.getString("source")) }
        }
        synchronized(lock) { wanted = all.toList(); lock.notifyAll() }
    }

    /** The video plays, or stands still again. */
    fun plays(yes: Boolean) { playing = yes; rest(900) }
    /** Something moves under a finger: the decoders belong to that for a moment. */
    fun rest(ms: Long) { busyUntil = System.nanoTime() + ms * 1000000 }
    private val hold get() = closed || playing || exporting || System.nanoTime() < busyUntil

    private val worker = Thread({
        android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND - 1)
        while (!closed) {
            val next = synchronized(lock) { wanted.firstOrNull { !copies.containsKey(it) && (failed[it] ?: 0) < 3 }.also { if (it == null) lock.wait(2000) } } ?: continue
            try {
                val name = name(next)
                folder.listFiles { f -> f.name.startsWith("$name.") && f.name.endsWith(".mp4") }?.firstOrNull()?.let { f ->
                    f.setLastModified(System.currentTimeMillis())
                    copies[next] = LightCopy(f, f.name.split(".")[1].toLong()); ready()
                } ?: if (hold) Thread.sleep(150) else make(next, name)
            } catch (e: Exception) {
                if (!closed) { Log.w("Cutvex", "light copy", e); failed[next] = (failed[next] ?: 0) + 1; Thread.sleep(1500) }
            }
        }
    }, "cutvex-light").apply { start() }

    private fun name(source: String): String {
        val long = try { context.contentResolver.openAssetFileDescriptor(Uri.parse(source), "r")!!.use { it.length } } catch (_: Exception) { 0L }
        return java.security.MessageDigest.getInstance("SHA-1").digest("$source $long $side 1".toByteArray()).joinToString("") { "%02x".format(it) }.take(24)
    }

    /** Room for a new copy: the ones not used for the longest time go first. */
    private fun clear() {
        val all = folder.listFiles()?.filter { it.name.endsWith(".mp4") }?.sortedBy { it.lastModified() } ?: return
        var sum = all.sumOf { it.length() }; val used = copies.values.map { it.file.name }
        for (f in all) { if (sum < room && folder.usableSpace > 600000000L) break; if (f.name !in used) { sum -= f.length(); f.delete() } }
        check(folder.usableSpace > 400000000L) { "no room for light copies" }
    }

    /**
     * Written in pieces of a few seconds, each finished by itself. When somebody presses play, only the piece at hand is lost and both
     * its decoder and encoder are closed at once.
     */
    private fun make(source: String, name: String) {
        clear()
        val x = MediaExtractor(); val f: MediaFormat
        try { x.setDataSource(context, Uri.parse(source), null); f = (0 until x.trackCount).map { x.getTrackFormat(it) }.first { it.getString(MediaFormat.KEY_MIME)!!.startsWith("video/") } } finally { x.release() }
        val long = try { f.getLong(MediaFormat.KEY_DURATION) } catch (_: Exception) { 0L }
        if (long > 1200000000L) { failed[source] = 9; return }
        val w = f.getInteger(MediaFormat.KEY_WIDTH); val h = f.getInteger(MediaFormat.KEY_HEIGHT)
        val k = minOf(1f, side.toFloat() / minOf(w, h))
        val parts = File(folder, "$name.parts").apply { mkdirs() }
        val began = System.nanoTime()
        var n = 0; var from = 0L
        while (File(parts, "$n.done").exists()) { from = File(parts, "$n.done").readText().toLong(); n++ }
        while (from >= 0) {
            if (hold) return
            val end = part(source, maxOf(w, h) * k, from, File(parts, "$n")) ?: return
            File(parts, "$n.done").writeText("$end"); n++; from = end
        }
        join(parts, n, name)?.let { copies[source] = it; Log.i("Cutvex", "light copy of ${w}x$h, ${long / 1000} ms, ${it.file.length() / 1000} kB, last piece after ${(System.nanoTime() - began) / 1000000} ms"); ready() }
        parts.deleteRecursively()
    }

    /** Copies some seconds. Returns where the next piece begins, -1 at the end of the video, null when it was interrupted. */
    private fun part(source: String, longSide: Float, from: Long, out: File): Long? {
        var egl: Egl? = null; var video: VideoPicture? = null; var codec: MediaCodec? = null; var surface: android.view.Surface? = null
        try {
            egl = Egl()
            val blit = Program(context, "video.frag"); val copy = Program(context, "copy.frag")
            video = VideoPicture(context, Uri.parse(source), blit, longSide.toInt())
            val w = maxOf(2, (video.wide + 8) / 16) * 16; val h = maxOf(2, (video.high + 8) / 16) * 16
            val f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, w * h * 6); setInteger(MediaFormat.KEY_FRAME_RATE, 30); setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_PRIORITY, 1)
                setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709); setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
            }
            File(out.parentFile, "size").writeText("$w $h")
            // In light mode the processor writes the copy: the video chip has enough to do with reading.
            val gentle = if (!soft) null else SOFT_ENCODERS.firstNotNullOfOrNull { n -> try { MediaCodec.createByCodecName(n) } catch (_: Exception) { null } }
            val c = gentle ?: OneChip.open { MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC) }; codec = c
            try { c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE) } catch (e: Exception) { soft = false; throw e }
            surface = c.createInputSurface(); c.start(); egl.attach(surface)
            val info = MediaCodec.BufferInfo(); val frame = Tex(video.wide, video.high)
            var kept = Long.MIN_VALUE / 2; var key = Long.MIN_VALUE / 2; var end = -1L
            DataOutputStream(out.outputStream().buffered()).use { o ->
                /** Takes what is written so far. */
                fun drain(all: Boolean) {
                    val until = System.nanoTime() + 4000000000L
                    while (true) {
                        val i = c.dequeueOutputBuffer(info, if (all) 10000 else 0)
                        if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                            for (n in 0..1) c.outputFormat.getByteBuffer("csd-$n")?.duplicate()?.let { b -> b.rewind(); val a = ByteArray(b.remaining()); b.get(a); o.writeInt(a.size); o.writeLong(n.toLong()); o.writeInt(-1); o.write(a) }
                        } else if (i >= 0) {
                            if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                                val a = ByteArray(info.size); c.getOutputBuffer(i)!!.apply { position(info.offset); limit(info.offset + info.size) }.get(a)
                                o.writeInt(a.size); o.writeLong(info.presentationTimeUs); o.writeInt(info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME); o.write(a)
                            }
                            c.releaseOutputBuffer(i, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                        } else if (!all) return else check(System.nanoTime() < until) { "the encoder stopped" }
                    }
                }
                video.go(from)
                while (true) {
                    if (hold) return null
                    val r = video.following({ from }, System.nanoTime() + 50000000L, late = false) { frame }
                    if (r == null) { if (video.over) break; drain(false); continue }
                    if (r.first < from) continue                       // only the end of a file is given twice
                    if (r.first >= from + PIECE) { end = r.first; break }
                    if (r.first - kept < 26000) continue               // 30 pictures a second are enough here
                    kept = r.first
                    if (kept - key >= 480000) { key = kept; c.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }) }
                    glBindFramebuffer(GL_FRAMEBUFFER, 0); glViewport(0, 0, w, h); glDisable(GL_BLEND)
                    copy.use().bind("image", 0, frame.id).set("opacity", 1f).draw()
                    check(egl.present(kept * 1000)) { "the encoder stopped" }
                    drain(false)
                }
                c.signalEndOfInputStream(); drain(true)
            }
            return end
        } finally {
            try { video?.release() } catch (_: Exception) {}
            try { codec?.stop() } catch (_: Exception) {}
            codec?.release(); surface?.release(); egl?.release()
        }
    }

    private fun join(parts: File, count: Int, name: String): LightCopy? {
        val raw = File(folder, "$name.raw"); val muxer = MediaMuxer(raw.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var track = -1; var shift = 0L; var setup = listOf<ByteArray>(); val info = MediaCodec.BufferInfo(); var last = -1L
        try {
            for (n in 0 until count) DataInputStream(File(parts, "$n").inputStream().buffered()).use { i ->
                val own = ArrayList<ByteArray>()
                while (true) {
                    val size = try { i.readInt() } catch (_: java.io.EOFException) { break }
                    val us = i.readLong(); val flags = i.readInt(); val a = ByteArray(size).also { i.readFully(it) }
                    if (flags == -1) { own.add(a); continue }
                    if (track < 0) {
                        setup = own.toList(); shift = us
                        val (w, h) = size(File(parts, "size"))
                        track = muxer.addTrack(MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply { setup.forEachIndexed { k, b -> setByteBuffer("csd-$k", ByteBuffer.wrap(b)) } })
                        muxer.start()
                    }
                    check(own.size == setup.size && own.indices.all { own[it].contentEquals(setup[it]) }) { "the pieces do not fit together" }
                    if (us - shift <= last) continue
                    last = us - shift
                    info.set(0, size, last, flags); muxer.writeSampleData(track, ByteBuffer.wrap(a), info)
                }
            }
            check(track >= 0) { "nothing was copied" }
            muxer.stop()
        } catch (e: Exception) { raw.delete(); parts.deleteRecursively(); throw e } finally { try { muxer.release() } catch (_: Exception) {} }
        val file = File(folder, "$name.$shift.mp4")
        return if (raw.renameTo(file)) LightCopy(file, shift) else null
    }
    private fun size(f: File) = f.readText().split(" ").map { it.toInt() }.let { it[0] to it[1] }

    fun release() { closed = true; synchronized(lock) { lock.notifyAll() } }

    companion object {
        private const val PIECE = 4000000L
        /** An export needs the video chip for itself. */
        @Volatile var exporting = false
    }
}
