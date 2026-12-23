package com.example.kineo_studio

import android.app.Activity
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.annotation.OptIn
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.FrameDropEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import com.google.common.collect.ImmutableList
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Hardware export: MediaCodec decodes into GPU textures, the frames are scaled in OpenGL ES and
 * handed to the MediaCodec encoder as a surface. Raw frames never pass through the CPU.
 */
@OptIn(UnstableApi::class)
class Exporter(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "cutvex/export")
    private val events = EventChannel(messenger, "cutvex/export/events")
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var transformer: Transformer? = null
    private var output: File? = null

    private val poll = object : Runnable {
        override fun run() {
            val t = transformer ?: return
            val holder = ProgressHolder()
            if (t.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                sink?.success(mapOf("state" to "progress", "progress" to holder.progress / 100.0))
            }
            handler.postDelayed(this, 150)
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> try {
                    start(call); result.success(null)
                } catch (e: Exception) {
                    finish(); output?.delete()
                    result.error("EXPORT", e.message ?: e.javaClass.simpleName, null)
                }
                "cancel" -> { cancel(); result.success(null) }
                else -> result.notImplemented()
            }
        }
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, s: EventChannel.EventSink?) { sink = s }
            override fun onCancel(arguments: Any?) { sink = null }
        })
    }

    private fun start(call: MethodCall) {
        check(transformer == null) { "an export is already running" }
        val clips = call.argument<List<Map<String, Any>>>("clips")!!
        val width = call.argument<Int>("width")!!
        val height = call.argument<Int>("height")!!
        val fps = call.argument<Int>("fps")!!
        val file = File(call.argument<String>("path")!!)
        file.parentFile?.mkdirs()
        file.delete()
        output = file

        val items = clips.map { c ->
            val effects = listOf(
                // Fits every clip inside the same canvas without stretching it.
                Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT),
                FrameDropEffect.createDefaultFrameDropEffect(fps.toFloat()))
            val b = EditedMediaItem.Builder(mediaItem(c)).setEffects(Effects(ImmutableList.of(), effects))
            if (c["type"] == "image") b.setDurationUs((c["durationUs"] as Number).toLong()).setFrameRate(fps)
            else if (c["audio"] != true) b.setRemoveAudio(true)
            b.build()
        }
        val composition = Composition.Builder(EditedMediaItemSequence.Builder(items).build())
            // Fills photos and silent clips with silence so sound never drifts.
            .experimentalSetForceAudioTrack(clips.any { it["audio"] == true })
        if (Build.VERSION.SDK_INT >= 29) composition.setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL)

        val t = Transformer.Builder(activity)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setEncoderFactory(DefaultEncoderFactory.Builder(activity)
                .setRequestedVideoEncoderSettings(
                    VideoEncoderSettings.Builder().setBitrate(call.argument<Int>("bitrate")!!).build())
                .build())
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, result: ExportResult) {
                    finish()
                    sink?.success(mapOf("state" to "done", "path" to file.path, "width" to result.width,
                        "height" to result.height, "bytes" to file.length()))
                }
                override fun onError(composition: Composition, result: ExportResult, e: ExportException) {
                    finish()
                    file.delete()
                    sink?.success(mapOf("state" to "error", "message" to "${e.errorCodeName}: ${e.cause?.message ?: e.message}"))
                }
            })
            .build()
        transformer = t
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        t.start(composition.build(), file.path)
        handler.post(poll)
    }

    private fun cancel() {
        transformer?.cancel()
        if (transformer != null) output?.delete()
        finish()
    }

    private fun finish() {
        handler.removeCallbacks(poll)
        transformer = null
        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    fun dispose() {
        cancel()
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }
}
