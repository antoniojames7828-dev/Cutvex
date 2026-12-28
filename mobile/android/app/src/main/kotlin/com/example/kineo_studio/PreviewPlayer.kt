package com.example.kineo_studio

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import org.json.JSONObject

/** Live preview: the compositor draws into a Flutter texture, and the sound card keeps the time. */
class PreviewPlayer(activity: Activity, messenger: BinaryMessenger, private val textures: TextureRegistry) {
    private val context: Context = activity.applicationContext
    /** The screen shown now; Android may replace it while a project is open. */
    var activity: Activity = activity
        set(value) { field = value; if (stage != null) main.post { keepBackGesture(false) } }
    private val channel = MethodChannel(messenger, "cutvex/player")
    private val events = EventChannel(messenger, "cutvex/player/events")
    private val main = mainThread()
    private var sink: EventChannel.EventSink? = null
    private var stage: Stage? = null

    init {
        channel.setMethodCallHandler(::onCall)
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, s: EventChannel.EventSink?) { sink = s }
            override fun onCancel(arguments: Any?) { sink = null }
        })
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        val s = stage
        when (call.method) {
            "create" -> {
                keepBackGesture(false)
                stage?.close()
                val made = Stage(textures.createSurfaceProducer())
                stage = made
                result.success(made.producer.id())
                return
            }
            // Answers once drawn, so Dart never sends more positions than can be shown.
            "setProject" -> { s?.setProject(call.argument<String>("json")!!, long(call, "posUs")) { result.success(null) } ?: result.success(null); return }
            "seek" -> { s?.seek(long(call, "posUs"), call.argument<Boolean>("hurry") == true) { result.success(null) } ?: result.success(null); return }
            "play" -> s?.play(long(call, "posUs"), null)
            "loop" -> s?.play(long(call, "startUs"), long(call, "startUs") to long(call, "endUs"))
            "pause" -> s?.pause()
            "size" -> s?.show(call.argument<Int>("short")!!)
            "weak" -> { result.success(Phone.weak(context)); return }
            "nudge" -> s?.nudge(call.argument<String>("json"))
            "dispose" -> { s?.close(); stage = null; keepBackGesture(true) }
            else -> { result.notImplemented(); return }
        }
        result.success(null)
    }

    /** Dragging a clip near the edge of the timeline must not count as Android's "back" swipe. */
    private fun keepBackGesture(keep: Boolean) {
        val view = activity.window?.decorView ?: return
        if (android.os.Build.VERSION.SDK_INT < 29) return
        val d = view.resources.displayMetrics.density
        // Android allows at most 200 dp: the height of the timeline, above the toolbar.
        view.systemGestureExclusionRects = if (keep) emptyList() else
            listOf(android.graphics.Rect(0, view.height - (298 * d).toInt(), view.width, view.height - (98 * d).toInt()))
    }

    private fun long(call: MethodCall, name: String) = call.argument<Number>(name)!!.toLong()
    fun pause() { stage?.pause() }
    fun refresh() { stage?.refresh() }

    fun dispose() {
        stage?.close(); stage = null
        channel.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    /** Everything that belongs to one open editor. Drawing happens on its own thread. */
    private inner class Stage(val producer: TextureRegistry.SurfaceProducer) {
        private val thread = HandlerThread("cutvex-preview").apply { start() }
        private val gl = Handler(thread.looper)
        private var egl: Egl? = null
        private var compositor: Compositor? = null
        private var timeline: NativeTimeline? = null
        private var width = 0
        private var height = 0
        private var position = 0L
        private var speaker: Speaker? = null
        private val mixer = Mixer(context, 40)   // keeps decoded sound between plays
        private var loop: Pair<Long, Long>? = null
        @Volatile private var closed = false

        private val screen by lazy { android.view.Choreographer.getInstance() }   // asked for on the drawing thread only
        private var drawn = -1L; private var told = 0L
        private var freshAt = 0L; private var still = 0L; private var stillAt = 0L; private var freshFrames = 0
        private var before = 0L; private var stalls = 0; private var longest = 0L
        private var shownFrames = 0; private var lateFrames = 0L; private var drawNs = 0L

        /** Called with every refresh of the screen, so that each frame stays on it for the same time. */
        private var lent = false
        private var ticked = 0L; private var stood = 0

        /** Tells the speed report about a stop and what it was spent on. */
        private fun stall(kind: String, ns: Long) {
            val b = compositor?.busy ?: return
            if (ns > 200000000L && stood < 60) {
                stood++
                val m = mapOf("stall" to mapOf("kind" to kind, "ms" to (ns / 1000000).toInt(), "posUs" to position, "why" to b.told(ns), "size" to "${width}x$height", "videos" to compositor!!.videos()))
                Log.i("Cutvex", "stall $m")
                main.post { if (!closed) sink?.success(m) }
            }
            b.clear(); compositor?.calm()
        }

        private val step = object : android.view.Choreographer.FrameCallback {
            override fun doFrame(vsync: Long) {
                if (closed) return
                try { tick() } catch (e: Exception) { Log.e("Cutvex", "preview", e); stopSound(); send(error = e.message ?: e.javaClass.simpleName) }
            }

            /** The longest time in which no new frame of a video came, even when the picture was drawn again. */
            private fun count() {
                if (!moving && compositor?.fresh != false && position != startedAt) { moving = true; Log.i("Cutvex", "moving after ${(System.nanoTime() - pressed) / 1000000} ms") }
                val n = System.nanoTime()
                if (compositor?.fresh != false) {
                    val ms = (n - freshAt) / 1000000
                    if (shownFrames > 0 || ms > 200) stall(if (freshFrames == 0) "start" else "play", n - freshAt)
                    if (ms > 200) Log.i("Cutvex", "no new frame for $ms ms at ${position / 1000}")
                    if (ms > still) { still = ms; stillAt = position / 1000 }
                    freshAt = n; freshFrames++
                }
            }

            private fun tick() {
                val s = speaker ?: return
                val t = timeline ?: return
                val now = s.positionUs(); var rest = 0L
                if (s.rounds() > 0) compositor?.again = true
                // The frames of the piece are all kept by now, and the video chip has nothing to do.
                if (s.rounds() >= 3 && !lent) { lent = true; light.plays(false) }
                if (loop == null && now >= t.durationUs) {
                    position = t.durationUs
                    stopSound()
                    send(ended = true)
                    return
                }
                position = now
                val frame = now * t.project.optInt("fps", 30) / 1000000
                val gone = System.nanoTime() - ticked; ticked += gone
                if (frame == drawn) compositor?.busy?.add("the sound had not moved on", gone)
                if (frame != drawn) {
                    val began = System.nanoTime(); val skipped = if (drawn >= 0) maxOf(0L, frame - drawn - 1) else 0L
                    
                    if (!draw()) { compositor?.let { it.busy.add(it.why, gone) }; if (System.nanoTime() - told > 100000000L) send(); screen.postFrameCallback(this); return }
                    drawn = frame; count()
                    val end = System.nanoTime()
                    if (before > 0) { longest = maxOf(longest, end - before); if (end - before > 100000000L) stalls++ }
                    before = end; shownFrames++; lateFrames += skipped; drawNs += System.nanoTime() - began; rest = (end - began) / 1000000
                }
                if (System.nanoTime() - told > 100000000L) send()
                // A picture that took long is followed by a breath, so that buttons and fingers get their turn on a slow phone.
                if (rest > 60) screen.postFrameCallbackDelayed(this, minOf(rest / 3, 50L)) else screen.postFrameCallback(this)
            }
        }

        init {
            producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                override fun onSurfaceAvailable() { onDrawing { egl?.attach(producer.surface); draw() } }
                override fun onSurfaceDestroyed() { onDrawing { egl?.attach(null) } }
            })
        }

        /** Runs on the drawing thread. A problem is reported, never a crash. */
        private fun onDrawing(work: () -> Unit) {
            gl.post {
                if (closed) return@post
                try { work() } catch (e: Exception) { Log.e("Cutvex", "preview", e); send(error = e.message ?: e.javaClass.simpleName) }
            }
        }

        fun setProject(json: String, us: Long, done: () -> Unit) {
            onDrawing {
                val began = System.nanoTime(); compositor?.busy?.clear()
                compositor?.busy?.with("stopping the sound") { stopSound() } ?: stopSound()
                val next = NativeTimeline(json)
                timeline?.release()
                timeline = next
                light.want(next.project)
                if (egl == null) egl = Egl()
                val e = egl!!
                if (compositor == null) compositor = Compositor(context).also { c ->
                    OneChip.look(context)
                    c.reels = e; c.copies = light
                    c.onProblem = { send(error = it) }; c.weak = weak
                    c.maker = Maker(e) { onDrawing { if (speaker == null && !waiting) draw() } }
                }
                resize(next)
                compositor?.nudge = null
                position = us
                // At once with what is there. The exact picture follows, unless it plays by then.
                compositor?.live = true
                val there = try { draw() } finally { compositor?.live = false }
                gl.removeCallbacks(exact); gl.postDelayed(exact, if (there) 120 else 20)
                stall("edit", System.nanoTime() - began)
                send()
            }
            gl.post { main.post(done) }
            onDrawing { timeline?.let { compositor?.prepare(it.project) } }
        }

        /** The picture as it is, however long it takes. */
        private val exact = Runnable {
            gl.removeCallbacks(ahead); gl.postDelayed(ahead, 20)
            if (!closed && speaker == null && !waiting) try { val t = System.nanoTime(); compositor?.busy?.clear(); draw(); stall("still", System.nanoTime() - t) }
            catch (e: Exception) { Log.e("Cutvex", "preview", e); send(error = e.message ?: e.javaClass.simpleName) }
        }

        /** Everything for pressing play is laid ready while the video stands still. */
        private val ahead = Runnable {
            val t = timeline
            if (!closed && speaker == null && !waiting && t != null && egl?.attached == true) try { compositor?.preroll(t, position.coerceIn(0, maxOf(0, t.durationUs - 1000)), maxOf(width, height)) } catch (e: Exception) { Log.w("Cutvex", "preparing", e) }
        }

        private val weak = Phone.weak(context)
        /** A new light copy: the video that stands still is read from it from now on. */
        private val light = LightCopies(context, if (weak) 540 else 720) { gl.post { if (!closed && speaker == null && !waiting) { gl.removeCallbacks(exact); gl.postDelayed(exact, 30) } } }
        private var want = 720     // as many pixels as the picture has on the screen, so that it is sharp there
        // What this phone can draw in time while playing, remembered from last time.
        private val memory = context.getSharedPreferences("preview", Context.MODE_PRIVATE)
        private var limit = memory.getInt("limit", if (weak) 540 else 1080)
        private val short get() = minOf(want, limit)
        private var slow = 0

        /** The picture on the screen has a new size. */
        fun show(side: Int) = onDrawing {
            val s = side.coerceIn(320, 1080) / 2 * 2
            if (s > want * 1.05 || s < want * .6) { want = s; timeline?.let { if (resize(it)) draw() } }
        }

        private fun resize(t: NativeTimeline): Boolean {
            val r = t.project.getString("ratio").split(":").map { it.toDouble() }.let { it[0] / it[1] }
            val w = if (r >= 1) (short * r).toInt() / 2 * 2 else short
            val h = if (r >= 1) short else (short / r).toInt() / 2 * 2
            if (w == width && h == height && egl?.attached == true) return false
            width = w; height = h
            producer.setSize(w, h)
            egl?.attach(producer.surface)
            return true
        }

        fun seek(us: Long, hurry: Boolean, done: () -> Unit) {
            onDrawing {
                stopSound(); position = us; compositor?.repeat(null); gl.removeCallbacks(exact); gl.removeCallbacks(ahead); light.rest(900)
                val began = System.nanoTime(); compositor?.busy?.clear()
                compositor?.hurry = hurry; compositor?.live = hurry
                try { draw() } finally { compositor?.hurry = false; compositor?.live = false }
                stall(if (hurry) "scroll" else "still", System.nanoTime() - began)
                if (!hurry) { send(); gl.postDelayed(ahead, 20) }
            }
            gl.post { main.post(done) }
        }

        /** Shows the picture again after the app comes back to the front. */
        fun refresh() = onDrawing { if (speaker == null && !waiting) draw() }

        private val moved = java.util.concurrent.atomic.AtomicBoolean(false)
        @Volatile private var newest: String? = null

        /** A finger reports far more positions than can be drawn: only the newest one counts. */
        fun nudge(json: String?) {
            newest = json
            if (moved.getAndSet(true)) return
            onDrawing { moved.set(false); compositor?.nudge = newest?.let { JSONObject(it) }; if (speaker == null && !waiting) draw() }
        }

        private var pressed = 0L
        private var moving = true; private var startedAt = 0L; private var said = false
        /** Sound and picture begin together: as long as the first frame is not there, the sound waits as well, but not for long. */
        private val begin = object : Runnable {
            override fun run() {
                if (closed) return
                try {
                    val us = position
                    compositor?.live = true
                    val there = draw() && compositor?.fresh != false
                    if (!there && System.nanoTime() - pressed < 700000000L) { gl.postDelayed(this, 8); return }
                    waiting = false; drawn = -1
                    restart(us); before = pressed; freshAt = pressed; ticked = System.nanoTime()
                    screen.removeFrameCallback(step); screen.postFrameCallback(step)
                } catch (e: Exception) { Log.e("Cutvex", "preview", e); stopSound(); send(error = e.message ?: e.javaClass.simpleName) }
            }
        }
        private var waiting = false

        fun play(us: Long, range: Pair<Long, Long>?) = onDrawing {
            stopSound()
            loop = range?.takeIf { it.second - it.first > 60000 }; gl.removeCallbacks(exact); gl.removeCallbacks(ahead); light.plays(true)
            pressed = System.nanoTime(); compositor?.busy?.clear(); position = us; waiting = true; moving = false; startedAt = us
            compositor?.repeat(loop, forget = loop == null)
            begin.run()
        }

        private fun restart(us: Long) {
            stopSound()
            position = us
            speaker = timeline?.let { t -> compositor?.busy?.with("starting the sound") { Speaker(mixer, t, us, loop) } ?: Speaker(mixer, t, us, loop) }
            compositor?.repeat(loop, forget = loop == null); light.plays(true); lent = false; gl.removeCallbacks(ahead)
            compositor?.live = true
        }

        fun pause() = onDrawing { val was = speaker != null || waiting; loop = null; stopSound(); compositor?.repeat(null); if (was) { send(); gl.removeCallbacks(exact); gl.postDelayed(exact, 60) } }

        private fun stopSound() {
            // Everything in time and with ease: a larger preview may be tried next time, but not one that was too much in the last days.
            if (shownFrames > 200 && lateFrames * 50 < shownFrames && drawNs / shownFrames < 11000000 && short == limit && limit < 1080) {
                val more = when (limit) { 360 -> 540; 540 -> 720; else -> 1080 }
                if (more < memory.getInt("tooMuch", 9999) || System.currentTimeMillis() - memory.getLong("tooMuchAt", 0) > 5 * 86400000L) { limit = more; memory.edit().putInt("limit", limit).apply() }
            }
            if (shownFrames > 0) {
                val m = mapOf("playing" to false, "posUs" to position, "missing" to Program.missing.toList(), "played" to mapOf("frames" to shownFrames, "leftOut" to lateFrames.toInt(), "msEach" to drawNs / shownFrames / 1e6, "longest" to longest / 1e6, "stalls" to stalls, "size" to "${width}x$height"))
                main.post { if (!closed) sink?.success(m) }
            }
            if (shownFrames > 0) Log.i("Cutvex", "played $shownFrames frames, $lateFrames left out, ${drawNs / shownFrames / 1000} us each, $stalls stops, the longest ${longest / 1000000} ms, at ${width}x$height")
            if (freshFrames > 0) Log.i("Cutvex", "new frames $freshFrames, longest without one $still ms at $stillAt")
            freshFrames = 0; still = 0; shownFrames = 0; lateFrames = 0; drawNs = 0; before = 0; stalls = 0; longest = 0
            screen.removeFrameCallback(step)
            speaker?.stop()
            gl.removeCallbacks(begin)
            if (speaker != null || waiting) { light.plays(false); gl.removeCallbacks(ahead); gl.postDelayed(ahead, 250) }
            waiting = false; speaker = null
            compositor?.live = false
        }

        private var effort = 0f   // how long a picture takes, in ms, on average

        /** False when a clip was not ready and the picture from before stays. */
        private fun draw(): Boolean {
            val t = timeline ?: return true
            if (t.project.getJSONArray("tracks").getJSONObject(0).getJSONArray("clips").length() == 0) return true
            val e = egl ?: return true
            // Android may have taken the surface away while another app (the gallery) was in front.
            if (!e.attached) { e.attach(producer.surface); if (!e.attached) return true }
            // The very end shows the last frame, not nothing.
            val began = System.nanoTime()
            if (compositor?.draw(t, position.coerceIn(0, maxOf(0, t.durationUs - 1000)), width, height) == false) return false
            if (!(compositor?.busy?.with("showing the picture") { e.present() } ?: e.present())) {
                Log.i("Cutvex", "preview surface renewed")
                e.attach(null); e.attach(producer.surface)
                compositor?.draw(t, position.coerceIn(0, maxOf(0, t.durationUs - 1000)), width, height)
                e.present()
            }
            val ms = (System.nanoTime() - began) / 1000000
            effort += (ms - effort) / 8f
            if (ms > 500) Log.i("Cutvex", "slow frame $ms ms at $position us, ${width}x$height")
            // A phone that cannot keep up gets a smaller preview. Exports are always full size.
            slow = if (speaker != null && ms > 34) slow + (if (ms > 120) 4 else 1) else maxOf(0, slow - 1)
            if (slow > 9 && short > 360) {
                slow = 0; limit = if (short > 720) 720 else if (short > 540) 540 else 360
                memory.edit().putInt("limit", limit).putInt("tooMuch", when (limit) { 720 -> 1080; 540 -> 720; else -> 540 }).putLong("tooMuchAt", System.currentTimeMillis()).apply()
                Log.i("Cutvex", "preview now $short")
                resize(t)
            }
            return true
        }

        private fun send(ended: Boolean = false, error: String? = null) {
            told = System.nanoTime()
            if (said != (speaker != null)) { said = !said; Log.i("Cutvex", "button says ${if (said) "playing" else "still"}") }
            // The place that can be heard now, not the one that was drawn: drawing takes a different time for every frame.
            val s = speaker; val now = if (s != null && loop == null) minOf(maxOf(s.positionUs(), position), timeline?.durationUs ?: position) else position
            val m = mapOf("posUs" to now, "playing" to (speaker != null), "ended" to ended, "error" to error, "heavy" to (speaker != null && effort > 22f),
                "missing" to Program.missing.toList())
            main.post { if (!closed) sink?.success(m) }
        }

        fun close() {
            if (closed) return
            closed = true
            light.release()
            producer.setCallback(null)
            gl.post {
                stopSound()
                mixer.release()
                compositor?.release()
                egl?.release()
                timeline?.release()
                main.post { producer.release() }
                thread.quitSafely()
            }
        }
    }

    /** Plays the mix from a position. The number of samples heard so far is the master clock. */
    private class Speaker(private val mixer: Mixer, private val timeline: NativeTimeline, private val startUs: Long, private val loop: Pair<Long, Long>?) {
        @Volatile private var running = true
        private val began = System.nanoTime()
        private val track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(RATE).setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
            .setBufferSizeInBytes(maxOf(AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_FLOAT), RATE * 8 / 4))
            .build().also { if (android.os.Build.VERSION.SDK_INT >= 31) it.setStartThresholdInFrames(RATE / 12) }
        private val worker = Thread({
            android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
            val block = FloatArray(2048)
            var frame = startUs * RATE / 1000000
            try {
                mixer.reset()
                mixer.prepare(timeline)
                while (running) {
                    mixer.mix(timeline, frame, block)
                    // Never a blocking write: on a paused track that would wait for ever.
                    var done = 0
                    while (running && done < block.size) {
                        val n = track.write(block, done, block.size - done, AudioTrack.WRITE_NON_BLOCKING)
                        if (n < 0) return@Thread
                        done += n
                        if (done < block.size) Thread.sleep(4)
                    }
                    frame += block.size / 2
                    // A piece that repeats goes on without a new start, so that neither sound nor picture stops at its end.
                    if (loop != null && frame * 1000000 / RATE >= loop.second) frame = loop.first * RATE / 1000000
                }
            } catch (e: Exception) { Log.e("Cutvex", "sound", e) } finally { track.release() }
        }, "cutvex-speaker")

        init { track.play(); worker.start() }

        /** One round in whole mixing steps, as the worker plays it. */
        private fun round(from: Long): Long {
            val step = 1024L; val first = from * RATE / 1000000; var n = 0L
            while ((first + n) * 1000000 / RATE < loop!!.second) n += step
            return n * 1000000 / RATE
        }
        private val firstRound = if (loop == null) 0L else round(startUs)
        private val otherRounds = if (loop == null) 0L else maxOf(20000L, round(loop.first))

        /** How often the piece was heard whole. */
        fun rounds(): Int { val t = heardUs(); return if (loop == null || t < firstRound) 0 else 1 + ((t - firstRound) / otherRounds).toInt() }

        fun positionUs(): Long {
            val t = heardUs()
            if (loop == null || t < firstRound) return minOf(startUs + t, loop?.second?.minus(1) ?: Long.MAX_VALUE)
            return minOf(loop.first + (t - firstRound) % otherRounds, loop.second - 1)
        }

        private fun heardUs(): Long {
            val heard = try { track.playbackHeadPosition.toLong() and 0xffffffffL } catch (_: Exception) { 0L }
            val clock = (System.nanoTime() - began) / 1000
            // The sound card reports its place in jumps. An even clock follows it gently, so that no frame comes early or late.
            if (heard == 0L) return if (clock > 700000) maxOf(last, clock) else 0
            val real = heard * 1000000 / RATE
            if (even == Long.MIN_VALUE) even = real - clock
            val off = real - (clock + even)
            even += if (kotlin.math.abs(off) > 90000) off else off / 16
            last = maxOf(last, clock + even)
            return last
        }
        private var even = Long.MIN_VALUE; private var last = 0L

        fun stop() {
            running = false
            try { track.pause() } catch (_: Exception) {}
            // At most one mixing step away; the mixer must not be shared by two threads.
            worker.join()
        }
    }
}
