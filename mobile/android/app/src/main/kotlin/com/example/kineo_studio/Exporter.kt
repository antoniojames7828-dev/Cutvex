package com.example.kineo_studio

import android.app.Activity
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Hardware export: decoders fill GPU textures, the compositor draws every frame, and the encoder
 * reads that picture straight from the GPU. Raw frames never pass through the CPU.
 */
class Exporter(activity: Activity, messenger: BinaryMessenger) {
    /** The screen shown now. An export goes on when Android replaces it. */
    @Volatile var activity: Activity = activity
        set(value) { field = value; if (job != null) value.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
    private val channel = MethodChannel(messenger, "cutvex/export")
    private val events = EventChannel(messenger, "cutvex/export/events")
    private val main = mainThread()
    private var sink: EventChannel.EventSink? = null
    private var job: Job? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> if (job != null) result.error("BUSY", "an export is already running", null) else {
                    activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    job = Job(call).also { it.start() }
                    result.success(null)
                }
                "cancel" -> { job?.cancelled = true; result.success(null) }
                else -> result.notImplemented()
            }
        }
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, s: EventChannel.EventSink?) { sink = s }
            override fun onCancel(arguments: Any?) { sink = null }
        })
    }

    fun dispose() {
        job?.cancelled = true
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    private inner class Job(call: MethodCall) : Thread("cutvex-export") {
        @Volatile var cancelled = false
        private val json = call.argument<String>("json")!!
        private val width = call.argument<Int>("width")!!
        private val height = call.argument<Int>("height")!!
        private val fps = call.argument<Int>("fps")!!
        private val bitrate = call.argument<Int>("bitrate")!!
        private val hevc = call.argument<String>("codec") == "hevc"
        private val format = call.argument<String>("format") ?: "mp4"
        private val file = File(call.argument<String>("path")!!)

        override fun run() {
            LightCopies.exporting = true
            var event: Map<String, Any?>? = null
            val raw = File(file.path + ".raw")
            try {
                file.parentFile?.mkdirs()
                when (format) { "mp3" -> mp3(raw); "gif" -> gif(raw); else -> encode(raw) }
                if (!cancelled) {
                    if (format == "mp4") Mp4.moveIndexToFront(raw, file) else { file.delete(); check(raw.renameTo(file)) { "the file could not be written" } }
                    event = mapOf("state" to "done", "path" to file.path, "width" to width, "height" to height, "bytes" to file.length())
                }
            } catch (e: Throwable) {
                Log.e("Cutvex", "export", e)
                file.delete()
                event = mapOf("state" to "error", "message" to (e.message ?: e.javaClass.simpleName))
            } finally { raw.delete(); LightCopies.exporting = false }
            main.post {
                job = null
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                if (!cancelled) sink?.success(event)
            }
        }

        private var reported = 0L
        private fun report(p: Double) {
            val now = System.currentTimeMillis()
            if (now - reported < 100) return
            reported = now
            main.post { if (!cancelled) sink?.success(mapOf("state" to "progress", "progress" to p)) }
        }

        private fun mp3(out: File) {
            val timeline = NativeTimeline(json); val mixer = Mixer(activity, 60000); val encoder = Mp3(bitrate / 1000)
            try {
                mixer.prepare(timeline)
                val samples = timeline.durationUs * RATE / 1000000
                val block = FloatArray(BLOCK * 2); val pass = ShortArray(1152 * 2); var n = 0; var at = 0L
                out.outputStream().buffered().use { o ->
                    while (at < samples && !cancelled) {
                        mixer.mix(timeline, at, block)
                        for (v in block) { pass[n++] = (v * 32767f).toInt().coerceIn(-32768, 32767).toShort(); if (n == pass.size) { encoder.write(pass, o); n = 0 } }
                        at += BLOCK
                        report(at.toDouble() / samples)
                    }
                    if (n > 0) { pass.fill(0, n); encoder.write(pass, o) }
                    encoder.write(null, o)
                }
            } finally { encoder.release(); mixer.release(); timeline.release() }
        }

        private fun gif(out: File) {
            val timeline = NativeTimeline(json); val egl = Egl(); val c = Compositor(activity, exporting = true); val canvas = Tex(width, height)
            var problem: String? = null
            c.onProblem = { problem = it }
            val px = ByteBuffer.allocateDirect(width * height * 4)
            fun read(us: Long): IntArray {
                c.draw(timeline, us, width, height, canvas)
                problem?.let { throw IllegalStateException("a clip could not be read: $it") }
                android.opengl.GLES30.glPixelStorei(android.opengl.GLES30.GL_PACK_ALIGNMENT, 1)
                android.opengl.GLES30.glReadPixels(0, 0, width, height, android.opengl.GLES30.GL_RGBA, android.opengl.GLES30.GL_UNSIGNED_BYTE, px)
                return IntArray(width * height) { val i = ((height - 1 - it / width) * width + it % width) * 4
                    (px.get(i).toInt() and 255 shl 16) or (px.get(i + 1).toInt() and 255 shl 8) or (px.get(i + 2).toInt() and 255) }
            }
            try {
                val frames = maxOf(1L, timeline.durationUs * fps / 1000000)
                val samples = (0 until 8).map { read(timeline.durationUs * it / 8) }
                out.outputStream().buffered().use { o ->
                    val g = Gif(o, width, height, 100 / fps, samples)
                    for (f in 0 until frames) { if (cancelled) return; g.frame(read(f * 1000000 / fps)); report((f + 1.0) / frames) }
                    g.finish()
                }
            } finally { canvas.release(); c.release(); egl.release(); timeline.release() }
        }

        /** The sharpest settings this phone's encoder offers. */
        private fun MediaFormat.best(mime: String) {
            val caps = android.media.MediaCodecList(android.media.MediaCodecList.REGULAR_CODECS).findEncoderForFormat(MediaFormat.createVideoFormat(mime, width, height))
                ?.let { n -> android.media.MediaCodecList(android.media.MediaCodecList.REGULAR_CODECS).codecInfos.first { it.name == n }.getCapabilitiesForType(mime) } ?: return
            if (mime == MediaFormat.MIMETYPE_VIDEO_AVC) {
                val high = caps.profileLevels.filter { it.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh }.maxOfOrNull { it.level }
                // Big sizes need a high level; the encoder lowers it when it can.
                if (high != null && android.os.Build.VERSION.SDK_INT >= 26) { setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileHigh); setInteger(MediaFormat.KEY_LEVEL, high) }
            }
            val modes = caps.encoderCapabilities
            if (modes.isBitrateModeSupported(MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR)) setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_VBR)
        }

        private fun encode(out: File) {
            val timeline = NativeTimeline(json)
            val muxer = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val tracks = Tracks(muxer)
            val video = Encoder(if (hevc) MediaFormat.MIMETYPE_VIDEO_HEVC else MediaFormat.MIMETYPE_VIDEO_AVC, tracks, 0) { it, extra ->
                MediaFormat.createVideoFormat(it, width, height).apply {
                    setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                    setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                    setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                    setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
                    if (extra) best(it)
                    setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709)
                    setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
                    setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
                }
            }
            val surface = video.codec.createInputSurface()
            val audio = Encoder(MediaFormat.MIMETYPE_AUDIO_AAC, tracks, 1) { it, _ ->
                MediaFormat.createAudioFormat(it, RATE, 2).apply {
                    setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                    setInteger(MediaFormat.KEY_BIT_RATE, 192000)
                    setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 8192)
                }
            }
            var egl: Egl? = null
            var compositor: Compositor? = null
            val mixer = Mixer(activity, 60000)
            var problem: String? = null
            try {
                video.codec.start(); audio.codec.start()
                egl = Egl().also { it.attach(surface) }
                compositor = Compositor(activity, exporting = true).also { c -> c.onProblem = { problem = it } }
                mixer.prepare(timeline)
                val frames = maxOf(1L, timeline.durationUs * fps / 1000000)
                val samples = timeline.durationUs * RATE / 1000000
                val block = FloatArray(2048)
                var heard = 0L
                for (f in 0 until frames) {
                    if (cancelled) return
                    val us = f * 1000000 / fps
                    compositor.draw(timeline, us, width, height)
                    problem?.let { throw IllegalStateException("a clip could not be read: $it") }
                    check(egl.present(us * 1000)) { "the video encoder stopped" }
                    video.drain(false)
                    while (heard < samples && heard * 1000000 / RATE <= us + 1000000 / fps) {
                        mixer.mix(timeline, heard, block)
                        audio.pcm(block, heard * 1000000 / RATE)
                        heard += block.size / 2
                    }
                    report((f + 1).toDouble() / frames)
                }
                video.codec.signalEndOfInputStream()
                audio.end()
                video.drain(true); audio.drain(true)
                tracks.finish()
            } finally {
                compositor?.release(); egl?.release(); mixer.release(); timeline.release()
                video.release(); audio.release(); surface.release()
                try { muxer.release() } catch (_: Exception) {}
            }
        }
    }

    /** The file can only start once both formats are known; early packets wait here. */
    private class Tracks(private val muxer: MediaMuxer) {
        private val formats = arrayOfNulls<MediaFormat>(2)
        private val index = IntArray(2)
        private val early = ArrayList<Triple<Int, ByteBuffer, MediaCodec.BufferInfo>>()
        private var started = false

        fun format(kind: Int, f: MediaFormat) {
            formats[kind] = f
            if (formats.all { it != null }) {
                for (k in 0..1) index[k] = muxer.addTrack(formats[k]!!)
                muxer.start()
                started = true
                early.forEach { (k, b, i) -> muxer.writeSampleData(index[k], b, i) }
                early.clear()
            }
        }

        fun write(kind: Int, b: ByteBuffer, i: MediaCodec.BufferInfo) {
            if (started) { muxer.writeSampleData(index[kind], b, i); return }
            val copy = ByteBuffer.allocateDirect(i.size)
            b.position(i.offset); b.limit(i.offset + i.size)
            copy.put(b).flip()
            early.add(Triple(kind, copy, MediaCodec.BufferInfo().apply { set(0, i.size, i.presentationTimeUs, i.flags) }))
        }

        fun finish() { check(started) { "the encoder produced nothing" }; muxer.stop() }
    }

    private class Encoder(mime: String, private val tracks: Tracks, private val kind: Int, format: (String, Boolean) -> MediaFormat) {
        val codec: MediaCodec = MediaCodec.createEncoderByType(mime)
        private val info = MediaCodec.BufferInfo()

        init {
            try { codec.configure(format(mime, true), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE) }
            catch (e: Exception) {
                // Some encoders promise more than they accept: ask again without the extras.
                try {
                    codec.reset()
                    codec.configure(format(mime, false), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                } catch (_: Exception) { codec.release(); throw IllegalStateException("this phone cannot encode these settings") }
            }
        }

        fun pcm(block: FloatArray, us: Long) {
            while (true) {
                val i = codec.dequeueInputBuffer(5000)
                if (i < 0) { drain(false); continue }
                val b = codec.getInputBuffer(i)!!.order(ByteOrder.nativeOrder())
                b.clear()
                for (v in block) b.putShort((v * 32767f).toInt().coerceIn(-32768, 32767).toShort())
                codec.queueInputBuffer(i, 0, block.size * 2, us, 0)
                break
            }
            drain(false)
        }

        fun end() {
            while (true) {
                val i = codec.dequeueInputBuffer(5000)
                if (i < 0) { drain(false); continue }
                codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                return
            }
        }

        fun drain(all: Boolean) {
            var idle = 0
            while (true) {
                val o = codec.dequeueOutputBuffer(info, if (all) 10000L else 0L)
                if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) { tracks.format(kind, codec.outputFormat); continue }
                if (o < 0) { if (!all) return; check(++idle < 1000) { "the encoder does not answer" }; continue }
                idle = 0
                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) tracks.write(kind, codec.getOutputBuffer(o)!!, info)
                codec.releaseOutputBuffer(o, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            }
        }

        fun release() { try { codec.stop() } catch (_: Exception) {}; codec.release() }
    }
}

/** Puts the MP4 index before the pictures ("faststart"), so shared videos start at once. */
object Mp4 {
    fun moveIndexToFront(from: File, to: File) {
        to.delete()
        RandomAccessFile(from, "r").use { f ->
            data class Box(val type: String, val at: Long, val size: Long)
            val boxes = ArrayList<Box>()
            var p = 0L
            while (p + 8 <= f.length()) {
                f.seek(p)
                var size = f.readInt().toLong() and 0xffffffffL
                val type = ByteArray(4).also { f.readFully(it) }.toString(Charsets.ISO_8859_1)
                if (size == 1L) size = f.readLong() else if (size == 0L) size = f.length() - p
                if (size < 8) break
                boxes.add(Box(type, p, size))
                p += size
            }
            val moov = boxes.firstOrNull { it.type == "moov" }
            val data = boxes.firstOrNull { it.type == "mdat" }
            if (moov == null || data == null || moov.at < data.at || moov.size > 200000000) { from.copyTo(to, true); return }
            val index = ByteBuffer.allocate(moov.size.toInt())
            f.seek(moov.at); f.readFully(index.array())
            shift(index, 8, index.capacity(), moov.size)
            to.outputStream().use { out ->
                fun copy(b: Box) {
                    f.seek(b.at)
                    val buffer = ByteArray(1 shl 16)
                    var left = b.size
                    while (left > 0) { val n = f.read(buffer, 0, minOf(left, buffer.size.toLong()).toInt()); if (n < 0) break; out.write(buffer, 0, n); left -= n }
                }
                boxes.filter { it.at < data.at }.forEach { copy(it) }
                out.write(index.array())
                boxes.filter { it.at >= data.at && it !== moov }.forEach { copy(it) }
            }
        }
    }

    /** Chunk positions inside the index all grow by the size of the index. */
    private fun shift(b: ByteBuffer, from: Int, to: Int, by: Long) {
        var p = from
        while (p + 8 <= to) {
            val size = b.getInt(p)
            val type = String(b.array(), p + 4, 4, Charsets.ISO_8859_1)
            if (size < 8) return
            when (type) {
                "trak", "mdia", "minf", "stbl" -> shift(b, p + 8, p + size, by)
                "stco" -> for (i in 0 until b.getInt(p + 12)) b.putInt(p + 16 + i * 4, (b.getInt(p + 16 + i * 4) + by).toInt())
                "co64" -> for (i in 0 until b.getInt(p + 12)) b.putLong(p + 16 + i * 8, b.getLong(p + 16 + i * 8) + by)
            }
            p += size
        }
    }
}
