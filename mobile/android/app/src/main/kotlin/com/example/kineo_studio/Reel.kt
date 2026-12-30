package com.example.kineo_studio

import android.content.Context
import android.net.Uri
import android.opengl.GLES30.*
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import java.util.concurrent.FutureTask

/** A thread with a share of the graphics memory, on which one video at a time is read. It is used again for the next one. */
class Room(context: Context, egl: Egl) {
    private val thread = HandlerThread("cutvex-reel", android.os.Process.THREAD_PRIORITY_DISPLAY).apply { start() }
    val work = Handler(thread.looper)
    lateinit var blit: Program; private set
    private var own: Egl? = null
    @Volatile var problem: Exception? = null; private set
    init { work.post { try { own = Egl(egl); blit = Program(context, "video.frag") } catch (e: Exception) { Log.e("Cutvex", "a thread for videos", e); problem = e } } }
    fun release() { work.post { own?.release(); thread.quitSafely() } }
}

/**
 * One video of the preview, read on a thread of its own. While playing, that thread works ahead and lays the next frames in a row;
 * the drawing thread only takes what is there and never waits. A phone with one small video chip stops all decoders while it opens
 * another one: the row is there for exactly that time.
 */
class Reel(context: Context, uri: Uri, private val copy: LightCopy?, private val room: Room, maxSide: Int, val gentle: Boolean = false, private val done: (Room) -> Unit) : Picture {
    private class Frame(val us: Long, val tex: Tex)

    override val limit = maxSide
    override val reduced get() = copy == null && video?.reduced == true
    /** The full file is read, not a light copy of it. */
    val original get() = copy == null
    /** What was read, for the speed report. */
    val about get() = if (copy != null) "light copy" else "original ${video?.size ?: ""}${video?.name?.let { " ($it)" } ?: ""}"
    val source = uri.toString()
    val busy = Busy()

    @Volatile private var video: VideoPicture? = null
    @Volatile private var problem: Exception? = null
    @Volatile private var closed = false
    private val shift = copy?.shiftUs ?: 0L
    private val lean = Phone.lean(context)
    private val coarse = lean && copy == null   // twice as many frames in the same memory, for the short time without a light copy

    // Everything below belongs to both threads and is only touched under the lock.
    private val lock = Any()
    private val row = ArrayDeque<Frame>()
    private val free = ArrayList<Tex>()
    private var on: Frame? = null            // on the screen
    private var off: Frame? = null           // was on the screen just before: the graphics chip may still read it
    private var running = false
    private var jumpTo = -1L                 // begin again from there
    private var fresh = false                // the first frame after a jump counts whatever its time is
    private var ended = false
    private var asked = -1L
    private var still: Tex? = null           // the exact picture of the paused video, owned by the decoder
    private var stillUs = -1L
    @Volatile private var target = 0L

    /** In light mode: the last moment that is needed of a full video while it plays. All up to there lies in the row before it is shown,
     * so its decoder closes early and the next video can be opened in good time. */
    @Volatile var until = Long.MAX_VALUE
    /** The decoder is closed; only what lies in the row is left. */
    @Volatile var handed = false; private set

    init {
        room.work.post {
            try { room.problem?.let { throw it }; busy.with("opening the video") { video = if (copy != null) VideoPicture(context, Uri.fromFile(copy.file), room.blit, maxSide * 2, soft = lean) else VideoPicture(context, uri, room.blit, maxSide, soft = gentle) } }
            catch (e: Exception) { Log.w("Cutvex", "opening a video", e); problem = e }
        }
    }

    private fun failed() { problem?.let { throw IllegalStateException("the video cannot be read", it) } }

    // ---- while playing ----

    /** Begins to lay frames in the row, from a moment that will be needed soon. */
    fun warm(sourceUs: Long) = synchronized(lock) {
        val us = sourceUs - shift
        if (running && kotlin.math.abs(us - asked) < 100000) return
        begin(us)
    }

    private fun begin(us: Long) {
        free.addAll(row.map { it.tex }); row.clear()
        asked = us; target = us; jumpTo = us; fresh = true; ended = false
        if (!running) { running = true; room.work.post(fill) } else if (idle) { idle = false; room.work.post(fill) }
    }
    private var idle = false

    /** The newest frame that is due, or the one before while there is no newer one. Null only when there was never any. Never waits.
     * [over] gets the frames that were ready but came too late for the screen. */
    fun live(sourceUs: Long, over: ((Long, Tex) -> Unit)? = null): Tex? = synchronized(lock) {
        failed()
        val us = sourceUs - shift + 500
        if (!running || us < asked - 100000 || us > asked + 1500000) begin(us)
        asked = us; target = us
        var due: Frame? = null
        while (row.isNotEmpty() && (row.first().us <= us || fresh)) {
            due?.let { over?.invoke(it.us + shift, it.tex); free.add(it.tex) }
            due = row.removeFirst(); fresh = false
        }
        if (due != null) {
            off?.let { free.add(it.tex) }
            off = on; on = due
            time = due.us + shift; still = null; stillUs = -1
        }
        if (idle && !ended && row.size < depth) { idle = false; room.work.post(fill) }
        // After a jump the frame from before is not the right one: better none, so that whoever asks can decide.
        if (fresh) return still?.takeIf { stillUs >= 0 && kotlin.math.abs(stillUs - us) < 100000 }
        return on?.tex ?: still
    }

    /** True when the exact frame for a moment is there. If not, it is asked for, without waiting. */
    fun holds(sourceUs: Long): Boolean = synchronized(lock) {
        val us = sourceUs - shift + 500; val step = video?.frameUs ?: return problem != null
        if (problem != null || still != null && stillUs >= 0 && us >= stillUs && us < stillUs + step) return true
        if (on.let { it != null && covers(it, us, step) } || row.any { covers(it, us, step) }) return true
        if (!running || us < asked - 1000 || us > asked + 1500000 || row.isNotEmpty() && row.first().us > us) begin(us)
        else {
            asked = us; target = us
            while (row.isNotEmpty() && row.first().us + step <= us) free.add(row.removeFirst().tex)
            if (idle && !ended && row.size < depth) { idle = false; room.work.post(fill) }
        }
        false
    }

    private val taken = ArrayList<Tex>()
    /** For keeping a piece: gives all frames that are ready, one after the other, whatever the time is, beginning at [from] when it is set.
     * The time of the last one, -1 when none was ready, or -2 at the end of the video. */
    fun walk(from: Long?, each: (Long, Tex) -> Unit): Long = synchronized(lock) {
        failed()
        free.addAll(taken); taken.clear()   // what was drawn from the last time is no longer read
        if (from != null) begin(from - shift)
        if (row.isEmpty()) return if (ended && jumpTo < 0) -2 else -1
        var last = -1L; var n = 0
        while (row.isNotEmpty() && n++ < 8) { val f = row.removeFirst(); each(f.us + shift, f.tex); taken.add(f.tex); last = f.us }
        fresh = false; asked = last; target = last + 1000
        if (idle && !ended) { idle = false; room.work.post(fill) }
        last + shift
    }

    /** The last frame of a video stays to the end, however long that is. */
    private fun covers(f: Frame, us: Long, step: Long) = us >= f.us && (us < f.us + step || ended && jumpTo < 0 && f === (row.lastOrNull() ?: on))

    /** How many frames are ready. */
    val ahead get() = synchronized(lock) { row.size }

    /** Nothing more has to be read. */
    val over get() = synchronized(lock) { ended }

    private var depth = 6
    private var made = 0

    private val fill = object : Runnable {
        override fun run() {
            val v = video
            if (closed || problem != null || v == null) return
            var from = -1L
            synchronized(lock) {
                if (!running) return
                if (jumpTo >= 0) { from = jumpTo; jumpTo = -1 }
                else if (ended || row.size >= depth) { idle = true; return }
            }
            try {
                if (from >= 0) {
                    // As many as fit in some 45 MB: two thirds of a second of a light copy. In light mode 12 MB.
                    synchronized(lock) { depth = ((if (lean) 12000000 else 45000000) / (v.wide * v.high * (if (coarse) 2 else 4))).coerceIn(4, 24) }
                    busy.with("going to another place in the file") { target.let { t -> v.go(if (t > from + 300000 && t < from + 3000000) t else from) } }   // opening took a while: straight to where the picture is now
                }
                val r = busy.with("decoding the video") { v.following({ target }, System.nanoTime() + 30000000L) { synchronized(lock) { free.removeLastOrNull() } ?: Tex(v.wide, v.high, small = coarse).also { made++ } } }
                if (r != null) glFinish()
                val done = r != null && copy == null && r.first + shift + v.frameUs >= until
                synchronized(lock) {
                    if (done && jumpTo < 0 && running) { ended = true; handed = true }
                    if (r == null) { if (v.over && jumpTo < 0) ended = true }
                    else if (jumpTo >= 0 || !running) free.add(r.second) else row.addLast(Frame(r.first, r.second))
                    Unit
                }
                if (handed) { v.release(); video = null; return }
            } catch (e: Exception) { Log.w("Cutvex", "reading a video", e); problem = e; return }
            room.work.post(this)
        }
    }

    // ---- while paused: the exact frame, however long it takes ----

    /** Runs on the thread of the video; whoever asks waits for it. */
    private fun <T> now(what: (VideoPicture) -> T): T {
        synchronized(lock) { running = false; idle = false; jumpTo = -1; free.addAll(row.map { it.tex }); row.clear() }
        val task = FutureTask { room.work.removeCallbacks(fill); failed(); what(video!!).also { glFinish() } }
        room.work.post(task)
        try { return task.get() } catch (e: java.util.concurrent.ExecutionException) { throw (e.cause as? Exception ?: e) }
    }

    override fun at(sourceUs: Long, reversed: Boolean): Tex? {
        val us = sourceUs - shift
        if (!reversed) synchronized(lock) {
            val step = video?.frameUs ?: 0L
            if (still != null && stillUs >= 0 && us + 500 >= stillUs && us + 500 < stillUs + step) return still
            on?.let { if (stillUs < 0 && covers(it, us + 500, step)) return it.tex }
            // It may lie in the row already.
            if (running && row.any { covers(it, us + 500, step) }) {
                while (!covers(row.first(), us + 500, step)) free.add(row.removeFirst().tex)
                off?.let { free.add(it.tex) }
                off = on; on = row.removeFirst(); fresh = false; still = null; stillUs = -1
                time = on!!.us + shift
                return on!!.tex
            }
        }
        val t = now { v -> v.at(us, reversed).also { time = v.time + shift } }
        if (t == null) Log.w("Cutvex", "no picture at $us of $about: ${video?.state}")
        synchronized(lock) { still = t; stillUs = if (reversed || t == null) -1 else time - shift; asked = -1000000000L; letGo() }
        return t
    }

    fun near(sourceUs: Long): Tex? = now { v -> v.near(sourceUs - shift).also { time = v.time + shift } }.also { t -> synchronized(lock) { still = t; stillUs = -1; asked = -1000000000L; letGo() } }
    fun between(sourceUs: Long, reversed: Boolean) = now { v -> v.between(sourceUs - shift, reversed) }.also { synchronized(lock) { still = null; stillUs = -1; asked = -1000000000L } }

    private fun letGo() { on?.let { free.add(it.tex) }; off?.let { free.add(it.tex) }; on = null; off = null }

    /** The time of the frame that was given last, in the full file. */
    @Volatile var time = -1L; private set

    override fun release() {
        closed = true
        room.work.post {
            synchronized(lock) { running = false; letGo(); free.addAll(taken); taken.clear(); free.addAll(row.map { it.tex }); row.clear(); free.forEach { it.release() }; free.clear() }
            try { video?.release() } catch (e: Exception) { Log.w("Cutvex", "closing a video", e) }
            video = null
            done(room)
        }
    }

    /** Opened, or known to be unreadable. */
    val settled get() = video != null || problem != null
    val bad get() = problem != null
}
