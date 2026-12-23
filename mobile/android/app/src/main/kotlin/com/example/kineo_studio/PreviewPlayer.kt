package com.example.kineo_studio

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/** Turns the clip list sent by Dart into Media3 items; shared by preview and export. */
@OptIn(UnstableApi::class)
internal fun mediaItem(c: Map<String, Any>): MediaItem {
    val builder = MediaItem.Builder()
        .setMediaId(c["id"] as String)
        .setUri(Uri.parse(c["uri"] as String))
    if (c["type"] == "image") {
        return builder.setMimeType(c["mime"] as String?)
            .setImageDurationMs(maxOf(1L, (c["durationUs"] as Number).toLong() / 1000)).build()
    }
    return builder.setClippingConfiguration(
        MediaItem.ClippingConfiguration.Builder()
            .setStartPositionUs((c["inUs"] as Number).toLong())
            .setEndPositionUs((c["outUs"] as Number).toLong())
            .build()
    ).build()
}

/** Plays all clips back to back, hardware decoded straight into a Flutter texture. */
@OptIn(UnstableApi::class)
class PreviewPlayer(private val context: Context, messenger: BinaryMessenger, private val textures: TextureRegistry) {
    private val channel = MethodChannel(messenger, "cutvex/player")
    private val events = EventChannel(messenger, "cutvex/player/events")
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var player: ExoPlayer? = null
    private var texture: TextureRegistry.SurfaceProducer? = null

    private val tick = object : Runnable {
        override fun run() {
            send()
            if (player?.isPlaying == true) handler.postDelayed(this, 50)
        }
    }

    init {
        channel.setMethodCallHandler(::onCall)
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, s: EventChannel.EventSink?) { sink = s }
            override fun onCancel(arguments: Any?) { sink = null }
        })
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "create" -> { result.success(create()); return }
            "setClips" -> {
                val p = player
                val clips = call.argument<List<Map<String, Any>>>("clips")!!
                if (p != null) {
                    if (clips.isEmpty()) p.clearMediaItems()
                    else {
                        p.setMediaItems(clips.map(::mediaItem), call.argument<Int>("index")!!, call.argument<Number>("posUs")!!.toLong() / 1000)
                        p.prepare()
                    }
                }
            }
            "seek" -> player?.seekTo(call.argument<Int>("index")!!, call.argument<Number>("posUs")!!.toLong() / 1000)
            "play" -> player?.let { if (it.playbackState == Player.STATE_IDLE) it.prepare(); it.play() }
            "pause" -> player?.pause()
            "dispose" -> release()
            else -> { result.notImplemented(); return }
        }
        result.success(null)
    }

    private fun create(): Long {
        release()
        val producer = textures.createSurfaceProducer()
        val p = ExoPlayer.Builder(context)
            .setSeekParameters(SeekParameters.EXACT)
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
            .setHandleAudioBecomingNoisy(true)
            .build()
        p.setVideoSurface(producer.surface)
        // Android may take the surface away while the app is in the background.
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() { player?.setVideoSurface(producer.surface) }
            override fun onSurfaceDestroyed() { player?.setVideoSurface(null) }
        })
        p.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                handler.removeCallbacks(tick)
                tick.run()
            }
            override fun onPlaybackStateChanged(state: Int) = send()
            override fun onMediaItemTransition(item: MediaItem?, reason: Int) = send()
            override fun onTracksChanged(tracks: Tracks) = send()
            override fun onPlayerError(error: PlaybackException) = send(error.errorCodeName)
        })
        texture = producer; player = p
        return producer.id()
    }

    private fun send(error: String? = null) {
        val p = player ?: return
        sink?.success(mapOf(
            "index" to p.currentMediaItemIndex, "posUs" to p.currentPosition * 1000,
            "playing" to p.isPlaying, "ready" to (p.playbackState == Player.STATE_READY),
            "rotation" to rotation(p), "ended" to (p.playbackState == Player.STATE_ENDED), "error" to error))
    }

    /** Phones store portrait video sideways; degrees Dart must turn the picture on screen. */
    private fun rotation(p: ExoPlayer): Int {
        if (texture?.handlesCropAndRotation() == true) return 0
        for (group in p.currentTracks.groups) {
            if (group.type != C.TRACK_TYPE_VIDEO) continue
            for (i in 0 until group.length) if (group.isTrackSelected(i)) return group.getTrackFormat(i).rotationDegrees
        }
        return 0
    }

    fun pause() { player?.pause() }

    private fun release() {
        handler.removeCallbacks(tick)
        player?.release(); player = null
        texture?.release(); texture = null
    }

    fun dispose() {
        release()
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }
}
