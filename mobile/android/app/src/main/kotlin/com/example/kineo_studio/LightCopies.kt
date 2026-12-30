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
class LightCopies(private val context: Context, private val side: Int, private val news: (Int?) -> Unit, private val ready: () -> Unit) {
    private val lean = Phone.lean(context)
    private val room = if (lean) 300000000L else 700000000L
    private val folder = File(context.cacheDir, "light").apply { mkdirs() }
    private val copies = java.util.concurrent.ConcurrentHashMap<String, LightCopy>()
    private val failed = java.util.concurrent.ConcurrentHashMap<String, Int>()
    private val lock = Object()
    private var wanted = listOf<String>()
    @Volatile private var closed = false
    @Volatile private var busyUntil = System.nanoTime() + (if (Phone.lean(context)) 300000000L else 1500000000L)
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
    fun plays(yes: Boolean) { playing = yes; rest(if (lean) 200 else 900) }
    /** Something moves under a finger: the decoders belong to that for a moment. */
    fun rest(ms: Long) { busyUntil = System.nanoTime() + ms * 1000000 }
    private val hold get() = closed || playing || exporting || System.nanoTime() < busyUntil
    /** On a small phone a finger only makes it pause for a moment. What was begun is not given up for that. */
    private val quit get() = if (lean) closed || playing || exporting else hold

    // ---- how far it is, for the screen and for the speed report ----
    @Volatile private var now: String? = null; @Volatile private var part = 0f
    private val problems = java.util.concurrent.ConcurrentHashMap<String, String>()
    private var breaks = 0; private var told: Int? = -1
    /** Percent of all videos of the project that are ready, or null when there is nothing left to do. */
    private fun tell() {
        val all = synchronized(lock) { wanted.toList() }; val open = all.filter { !copies.containsKey(it) && (failed[it] ?: 0) < TRIES }
        val p = if (open.isEmpty()) null else ((all.size - open.size + (if (now in open) part else 0f)) * 100 / all.size).toInt().coerceIn(0, 99)
        if (p != told) { told = p; news(p) }
    }
    /** Why a video is read from the full file. */
    fun about(source: String) = when {
        copies.containsKey(source) -> "its light copy is ready"
        (failed[source] ?: 0) >= TRIES -> "no light copy: ${problems[source]}"
        else -> "light copy ${if (now == source) (part * 100).toInt() else 0}% ready, interrupted $breaks times" + (problems[source]?.let { ", $it" } ?: "")
    }

    private val worker = Thread({
        android.os.Process.setThreadPriority(if (lean) android.os.Process.THREAD_PRIORITY_DEFAULT + 2 else android.os.Process.THREAD_PRIORITY_BACKGROUND - 1)
        while (!closed) {
            tell()
            val next = synchronized(lock) { wanted.firstOrNull { !copies.containsKey(it) && (failed[it] ?: 0) < TRIES }.also { if (it == null) lock.wait(2000) } } ?: continue
            try {
                val name = name(next)
                folder.listFiles { f -> f.name.startsWith("$name.") && f.name.endsWith(".mp4") }?.firstOrNull()?.let { f ->
                    f.setLastModified(System.currentTimeMillis())
                    copies[next] = LightCopy(f, f.name.split(".")[1].toLong()).also { made[next] = it }; tell(); ready()
                } ?: if (hold) { if (now != next) { now = next; part = 0f }; tell(); Thread.sleep(150) } else { if (now != next) { now = next; part = 0f }; tell(); make(next, name) }
            } catch (e: Exception) {
                if (!closed) { Log.w("Cutvex", "light copy", e); problems[next] = e.message ?: e.javaClass.simpleName; failed[next] = (failed[next] ?: 0) + 1; tell(); Thread.sleep(700) }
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
        for (f in all) { if (sum < room && folder.usableSpace > (if (lean) 250000000L else 600000000L)) break; if (f.name !in used) { sum -= f.length(); f.delete() } }
        check(folder.usableSpace > (if (lean) 120000000L else 400000000L)) { "the phone has no free space" }
    }

    /**
     * When somebody presses play, its decoder and encoder are closed at once. What was written up to the last key frame is kept, and the
     * next piece begins there: at most half a second is lost, however often it is interrupted.
     */
    private fun make(source: String, name: String) {
        clear()
        val x = MediaExtractor(); val f: MediaFormat
        try { x.setDataSource(context, Uri.parse(source), null); f = (0 until x.trackCount).map { x.getTrackFormat(it) }.first { it.getString(MediaFormat.KEY_MIME)!!.startsWith("video/") } } finally { x.release() }
        val long = try { f.getLong(MediaFormat.KEY_DURATION) } catch (_: Exception) { 0L }
        if (long > 1200000000L) { problems[source] = "longer than 20 minutes"; failed[source] = 9; tell(); return }
        val w = f.getInteger(MediaFormat.KEY_WIDTH); val h = f.getInteger(MediaFormat.KEY_HEIGHT)
        val k = minOf(1f, side.toFloat() / minOf(w, h))
        val parts = File(folder, "$name.parts").apply { mkdirs() }
        val began = System.nanoTime()
        var n = 0; var from = 0L
        while (File(parts, "$n.done").exists()) { from = File(parts, "$n.done").readText().toLong(); n++ }
        // The app was closed in the middle of a piece.
        File(parts, "$n").let { f -> if (from >= 0 && f.exists()) cut(f)?.let { File(parts, "$n.done").writeText("$it"); n++; from = it } }
        while (from >= 0) {
            if (hold) return
            // The video chip of a small phone may only serve the preview: the processor reads there, and the chip only when that fails.
            val tries = failed[source] ?: 0; val gentle = lean && w * h <= 1920 * 1088
            val end = part(source, maxOf(w, h) * k, from, File(parts, "$n"), if (tries % 2 == 0) gentle else !gentle, lean && tries < 2, long) ?: run { breaks++; return }
            File(parts, "$n.done").writeText("$end"); n++; from = end
        }
        join(parts, n, name)?.let { copies[source] = it; made[source] = it; part = 1f; tell(); Log.i("Cutvex", "light copy of ${w}x$h, ${long / 1000} ms, ${it.file.length() / 1000} kB, last piece after ${(System.nanoTime() - began) / 1000000} ms"); ready() }
        parts.deleteRecursively()
    }

    /** Copies some seconds. Returns where the next piece begins, -1 at the end of the video, null when it was interrupted. */
    private fun part(source: String, longSide: Float, from: Long, out: File, softRead: Boolean, soft: Boolean, long: Long): Long? {
        var egl: Egl? = null; var video: VideoPicture? = null; var codec: MediaCodec? = null; var surface: android.view.Surface? = null
        try {
            egl = Egl()
            val blit = Program(context, "video.frag"); val copy = Program(context, "copy.frag")
            video = VideoPicture(context, Uri.parse(source), blit, longSide.toInt(), soft = softRead)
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
            c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = c.createInputSurface(); c.start(); egl.attach(surface)
            val info = MediaCodec.BufferInfo(); val frame = Tex(video.wide, video.high)
            var kept = Long.MIN_VALUE / 2; var key = Long.MIN_VALUE / 2; val end = -1L; var stopped = false; var place = -1L; var movedNs = System.nanoTime()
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
                    if (quit) { stopped = true; break }
                    if (lean && System.nanoTime() < busyUntil) { Thread.sleep(25); movedNs = System.nanoTime(); continue }
                    if (video.place != place) { place = video.place; movedNs = System.nanoTime() }
                    check(System.nanoTime() - movedNs < 5000000000L) { "the decoder ${video.name} gave nothing" }
                    val r = video.following({ from }, System.nanoTime() + 50000000L, late = false) { frame }
                    if (r == null) { if (video.over) break; drain(false); continue }
                    if (r.first < from) continue                       // only the end of a file is given twice
                    if (r.first - kept < 26000) continue               // 30 pictures a second are enough here
                    kept = r.first; if (long > 0) { part = (kept.toFloat() / long).coerceIn(0f, 1f); tell() }
                    if (kept - key >= 480000) { key = kept; c.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }) }
                    glBindFramebuffer(GL_FRAMEBUFFER, 0); glViewport(0, 0, w, h); glDisable(GL_BLEND)
                    copy.use().bind("image", 0, frame.id).set("opacity", 1f).draw()
                    check(egl.present(kept * 1000)) { "the encoder stopped" }
                    drain(false)
                }
                if (!stopped) { c.signalEndOfInputStream(); drain(true) }
            }
            if (stopped) { cut(out)?.let { File(out.path + ".done").writeText("$it") }; return null }
            return end
        } finally {
            try { video?.release() } catch (_: Exception) {}
            try { codec?.stop() } catch (_: Exception) {}
            codec?.release(); surface?.release(); egl?.release()
        }
    }

    /** Leaves out what comes after the last key frame, and that one too. Returns its time, or null when nothing is left. */
    private fun cut(f: File): Long? {
        var at = -1L; var us = -1L; var first = true
        java.io.RandomAccessFile(f, "rw").use { r ->
            val data = r.length()
            while (r.filePointer + 16 <= data) {
                val here = r.filePointer; val size = r.readInt(); val time = r.readLong(); val flags = r.readInt()
                if (size < 0 || r.filePointer + size > data) break
                if (flags >= 0 && flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0) { if (!first) { at = here; us = time }; first = false }
                r.seek(r.filePointer + size)
            }
            if (at > 0) r.setLength(at)
        }
        if (at <= 0) { f.delete(); return null }
        return us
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
        private const val TRIES = 4
        /** All copies known to the app: the small pictures of the timeline are taken from them as well. */
        val made = java.util.concurrent.ConcurrentHashMap<String, LightCopy>()
        /** An export needs the video chip for itself. */
        @Volatile var exporting = false
    }
}
