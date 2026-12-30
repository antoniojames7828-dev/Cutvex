package com.example.kineo_studio

import android.content.Context
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES30.*
import android.opengl.GLUtils
import android.opengl.Matrix
import android.graphics.Bitmap
import android.util.Log
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** An OpenGL ES 3 context on the current thread, drawing to a window (screen or video encoder). */
class Egl(share: Egl? = null) {
    private val display: EGLDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
    private val config: EGLConfig
    private val context: EGLContext
    private val idle: EGLSurface
    private var window: EGLSurface = EGL14.EGL_NO_SURFACE

    init {
        check(EGL14.eglInitialize(display, IntArray(1), 0, IntArray(1), 0)) { "graphics could not start" }
        val configs = arrayOfNulls<EGLConfig>(1)
        val attributes = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT or EGL14.EGL_PBUFFER_BIT,
            EGLExt.EGL_RECORDABLE_ANDROID, 1, EGL14.EGL_NONE)
        val count = IntArray(1)
        check(EGL14.eglChooseConfig(display, attributes, 0, configs, 0, 1, count, 0) && count[0] > 0) { "no OpenGL ES 3" }
        config = configs[0]!!
        context = EGL14.eglCreateContext(display, config, share?.context ?: EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        check(context != EGL14.EGL_NO_CONTEXT) { "no OpenGL ES 3 context" }
        idle = EGL14.eglCreatePbufferSurface(display, config,
            intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0)
        EGL14.eglMakeCurrent(display, idle, idle, context)
    }

    fun attach(surface: Surface?) {
        EGL14.eglMakeCurrent(display, idle, idle, context)
        if (window != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, window)
        window = EGL14.EGL_NO_SURFACE
        if (surface == null || !surface.isValid) return
        window = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
        if (window != EGL14.EGL_NO_SURFACE) EGL14.eglMakeCurrent(display, window, window, context)
    }

    val attached get() = window != EGL14.EGL_NO_SURFACE

    fun present(timeNs: Long? = null): Boolean {
        if (window == EGL14.EGL_NO_SURFACE) return false
        if (timeNs != null) EGLExt.eglPresentationTimeANDROID(display, window, timeNs)
        return EGL14.eglSwapBuffers(display, window)
    }

    fun release() {
        attach(null)
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, idle)
        EGL14.eglDestroyContext(display, context)
        EGL14.eglReleaseThread()
    }
}

/** A picture in graphics memory. Row 0 is the bottom, as OpenGL wants it. */
class Tex(val width: Int, val height: Int, data: ByteBuffer? = null, small: Boolean = false) {
    val id: Int
    private var fbo = 0

    init {
        val t = IntArray(1)
        glGenTextures(1, t, 0)
        id = t[0]
        glBindTexture(GL_TEXTURE_2D, id)
        // A small one takes half the memory, without see-through parts.
        if (small) glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB565, width, height, 0, GL_RGB, GL_UNSIGNED_SHORT_5_6_5, null)
        else glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, data)
        for ((k, v) in listOf(GL_TEXTURE_MIN_FILTER to GL_LINEAR, GL_TEXTURE_MAG_FILTER to GL_LINEAR,
            GL_TEXTURE_WRAP_S to GL_CLAMP_TO_EDGE, GL_TEXTURE_WRAP_T to GL_CLAMP_TO_EDGE)) glTexParameteri(GL_TEXTURE_2D, k, v)
    }

    /** Following draws go into this picture. */
    fun target(clear: Boolean = true) {
        if (fbo == 0) {
            val f = IntArray(1)
            glGenFramebuffers(1, f, 0)
            fbo = f[0]
            glBindFramebuffer(GL_FRAMEBUFFER, fbo)
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, id, 0)
        }
        glBindFramebuffer(GL_FRAMEBUFFER, fbo)
        glViewport(0, 0, width, height)
        if (clear) { glClearColor(0f, 0f, 0f, 0f); glClear(GL_COLOR_BUFFER_BIT) }
    }

    /** Copies this picture into another one. */
    fun copyTo(other: Tex) {
        target(false); other.target(false)
        glBindFramebuffer(GL_READ_FRAMEBUFFER, fbo); glBindFramebuffer(GL_DRAW_FRAMEBUFFER, other.fbo)
        glBlitFramebuffer(0, 0, width, height, 0, 0, other.width, other.height, GL_COLOR_BUFFER_BIT, GL_LINEAR)
        glBindFramebuffer(GL_FRAMEBUFFER, other.fbo)
    }

    fun release() {
        if (fbo != 0) glDeleteFramebuffers(1, intArrayOf(fbo), 0)
        glDeleteTextures(1, intArrayOf(id), 0)
        fbo = 0
    }

    companion object {
        fun of(b: Bitmap) = upload(turned(b))
        /** The slow half of it, which any thread can do. */
        fun turned(b: Bitmap): Bitmap {
            val flipped = Bitmap.createBitmap(b, 0, 0, b.width, b.height,
                android.graphics.Matrix().apply { postScale(1f, -1f) }, false)
            return if (flipped.config == Bitmap.Config.ARGB_8888) flipped else flipped.copy(Bitmap.Config.ARGB_8888, false)
        }
        fun upload(rgba: Bitmap): Tex {
            val t = Tex(rgba.width, rgba.height)
            glBindTexture(GL_TEXTURE_2D, t.id)
            GLUtils.texSubImage2D(GL_TEXTURE_2D, 0, 0, 0, rgba)
            return t
        }
    }
}

/** Reuses canvas-sized pictures between frames. */
class TexPool {
    private val free = ArrayList<Tex>()
    fun take(w: Int, h: Int): Tex {
        val i = free.indexOfFirst { it.width == w && it.height == h }
        return if (i >= 0) free.removeAt(i) else Tex(w, h)
    }
    fun give(t: Tex) {
        free.add(t)
        while (free.size > 8) free.removeAt(0).release()
    }
    fun release() { free.forEach { it.release() }; free.clear() }
}

/**
 * Prepares styles on a thread of its own that shares the graphics memory: that can take a third of a second on a weak phone,
 * and the picture must not stand still for it. [done] is called after each.
 */
class Maker(egl: Egl, private val done: () -> Unit) {
    private val work = java.util.concurrent.Executors.newSingleThreadExecutor { Thread(it, "cutvex-styles") }
    private var own: Egl? = null
    private val coming = HashMap<String, java.util.concurrent.Future<Program>>()
    init { work.execute { android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_BACKGROUND); own = try { Egl(egl) } catch (e: Exception) { Log.w("Cutvex", "styles are prepared while drawing", e); null } } }

    /** The style, or null while it is being prepared. */
    fun get(key: String, make: () -> Program): Program? {
        val f = coming[key] ?: work.submit(java.util.concurrent.Callable { checkNotNull(own); make().also { glFinish() } }).also { coming[key] = it; work.execute(done) }
        if (!f.isDone) return null
        coming.remove(key)
        return try { f.get() } catch (_: Exception) { make() }
    }

    fun release() { work.execute { own?.release() }; work.shutdown() }
}

/**
 * Only for tests, switched on by a file that nothing in the app writes: the emulator then behaves like a phone with one small
 * video chip. While a decoder is opened, which takes the time written in the file, all other decoders wait.
 */
object OneChip {
    @Volatile var openMs = 0L; private set
    val lock = Any()
    // "700" is a phone whose decoders wait for each other while one opens, "700 one" one whose chip serves only the video that was opened first.
    private var one = false; private val open = ArrayList<Any>()
    fun look(context: Context) {
        val t = try { java.io.File(context.filesDir, "one-chip").readText().trim().split(" ") } catch (_: Exception) { listOf("0") }
        openMs = t[0].toLongOrNull() ?: 0L; one = t.size > 1
    }
    fun enter(v: Any) { synchronized(open) { open.add(v) } }
    fun leave(v: Any) { synchronized(open) { open.remove(v) } }
    fun starves(v: Any) = one && synchronized(open) { val i = open.indexOf(v); i > 0 }
    inline fun <T> use(work: () -> T): T = if (openMs == 0L) work() else synchronized(lock) { work() }
    inline fun <T> open(work: () -> T): T = if (openMs == 0L) work() else synchronized(lock) { Thread.sleep(openMs); work() }
}

/** What the drawing thread spent its time on since the last picture, so that a stop can be explained. */
class Busy {
    private val spent = LinkedHashMap<String, Long>()
    inline fun <T> with(what: String, work: () -> T): T { val t = System.nanoTime(); try { return work() } finally { add(what, System.nanoTime() - t) } }
    @Synchronized fun add(what: String, ns: Long) { spent[what] = (spent[what] ?: 0L) + ns }
    @Synchronized fun clear() = spent.clear()
    /** The longest one, in ms. */
    @Synchronized fun most(): Pair<String, Int>? = spent.entries.maxByOrNull { it.value }?.let { it.key to (it.value / 1000000).toInt() }
    /** The longest three, in ms, and what is left of the whole time. */
    @Synchronized fun told(wholeNs: Long): List<List<Any>> {
        val top = spent.entries.sortedByDescending { it.value }.take(3).filter { it.value > 20000000 }.map { listOf<Any>(it.key, (it.value / 1000000).toInt()) }
        val rest = (wholeNs - spent.values.sum()) / 1000000
        return if (rest > 50) top + listOf(listOf<Any>("the phone was busy with something else", rest.toInt())) else top
    }
}

/** Old and small phones get a smaller preview and calmer panels from the start. The export is the same on every phone. */
object Phone {
    private var known: Boolean? = null
    /**
     * About 3 GB of memory, or a chip as slow as the UNISOC T606: these phones have one small video chip and little room beside it.
     * The preview then keeps to 360 lines, holds a third of the frames, and leaves the video chip alone as far as it can.
     */
    @Volatile private var small = false
    fun lean(context: Context): Boolean { weak(context); return small }
    fun weak(context: Context): Boolean = known ?: run {
        val m = context.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        val all = android.app.ActivityManager.MemoryInfo().also { m.getMemoryInfo(it) }.totalMem
        val cores = Runtime.getRuntime().availableProcessors()
        val fastest = (0 until cores).maxOfOrNull { try { java.io.File("/sys/devices/system/cpu/cpu$it/cpufreq/cpuinfo_max_freq").readText().trim().toLong() } catch (_: Exception) { 0L } } ?: 0L
        (m.isLowRamDevice || all < 3300000000L || cores < 6 || fastest in 300000..1900000 || android.os.Build.VERSION.SDK_INT < 28)
            .also {
                known = it; small = all < 3300000000L || fastest in 300000..1700000
                Log.i("Cutvex", "phone: ${all / 1000000} MB, $cores cores, ${fastest / 1000} MHz, weak $it, light mode $small")
            }
    }
}

/** One effect on the graphics chip. If this phone refuses it, a plain version keeps the picture visible. */
class Program(context: Context, fragment: String, define: String = "", code: String? = null) {
    /** True when the plain version is used instead. */
    val broken: Boolean
    private val id: Int
    private val places = HashMap<String, Int>()

    init {
        fun file(name: String) = context.assets.open("shaders/$name").bufferedReader().use { it.readText() }
        var failed = false
        id = try {
            check(fragment !in refuse) { "switched off for a test" }
            build(file("quad.vert"), code ?: file(fragment))
        } catch (e: Exception) {
            Log.e("Cutvex", "shader $fragment $define does not work on ${glGetString(GL_RENDERER)}: ${e.message}")
            failed = true
            if (fragment == "video.frag") build(PLAIN_VERTEX, PLAIN_VIDEO)
            else build(file("quad.vert"), "#version 300 es\nprecision highp float;\nin vec2 uv;\nout vec4 color;\n" + when (fragment) {
                "transition.frag" -> "uniform sampler2D a, b;\nuniform float p;\nvoid main() { color = mix(texture(a, uv), texture(b, uv), p); }"
                "effect.frag", "smart.frag", "look.frag", "blur.frag" -> "uniform sampler2D image;\nvoid main() { color = texture(image, uv); }"
                "motion.frag" -> "uniform sampler2D a;\nvoid main() { color = texture(a, uv); }"
                "layer.frag" -> "uniform sampler2D image;\nuniform float opacity, shadow;\nvoid main() { color = shadow > 0.0 ? vec4(0.0) : texture(image, uv) * opacity; }"
                else -> "uniform sampler2D image;\nuniform float opacity;\nvoid main() { color = texture(image, uv) * opacity; }"
            })
        }
        broken = failed
        if (failed) missing.add(NAMES[fragment] ?: fragment)
    }

    private fun build(vertex: String, fragment: String): Int {
        fun compile(type: Int, code: String): Int {
            val s = glCreateShader(type)
            glShaderSource(s, code)
            glCompileShader(s)
            val ok = IntArray(1)
            glGetShaderiv(s, GL_COMPILE_STATUS, ok, 0)
            if (ok[0] == 0) { val why = glGetShaderInfoLog(s); glDeleteShader(s); throw IllegalStateException(why) }
            return s
        }
        val v = compile(GL_VERTEX_SHADER, vertex)
        val f = try { compile(GL_FRAGMENT_SHADER, fragment) } catch (e: Exception) { glDeleteShader(v); throw e }
        val p = glCreateProgram()
        glAttachShader(p, v); glAttachShader(p, f)
        glBindAttribLocation(p, 0, "corner")
        glLinkProgram(p)
        glDeleteShader(v); glDeleteShader(f)
        val ok = IntArray(1)
        glGetProgramiv(p, GL_LINK_STATUS, ok, 0)
        if (ok[0] == 0) { val why = glGetProgramInfoLog(p); glDeleteProgram(p); throw IllegalStateException(why) }
        return p
    }

    fun release() = glDeleteProgram(id)
    private fun at(name: String) = places.getOrPut(name) { glGetUniformLocation(id, name) }
    fun use(): Program { glUseProgram(id); return this }
    fun set(name: String, vararg v: Float): Program {
        when (v.size) {
            1 -> glUniform1f(at(name), v[0])
            2 -> glUniform2f(at(name), v[0], v[1])
            3 -> glUniform3f(at(name), v[0], v[1], v[2])
            4 -> glUniform4f(at(name), v[0], v[1], v[2], v[3])
            else -> glUniform1fv(at(name), v.size, v, 0)
        }
        return this
    }
    fun set(name: String, v: Int): Program { glUniform1i(at(name), v); return this }
    fun bind(name: String, unit: Int, texture: Int, kind: Int = GL_TEXTURE_2D): Program {
        glActiveTexture(GL_TEXTURE0 + unit)
        glBindTexture(kind, texture)
        glUniform1i(at(name), unit)
        return this
    }

    /** Draws a unit square. Without [place] it fills the target. */
    fun draw(place: FloatArray = FULL, texMatrix: FloatArray = SAME) {
        glUniformMatrix4fv(at("place"), 1, false, place, 0)
        glUniformMatrix4fv(at("texMatrix"), 1, false, texMatrix, 0)
        glBindBuffer(GL_ARRAY_BUFFER, 0)
        glEnableVertexAttribArray(0)
        glVertexAttribPointer(0, 2, GL_FLOAT, false, 0, CORNERS.position(0))
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
    }

    companion object {
        /** Effects this phone refused, in words for the user. */
        val missing: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()
        /** Only for the automatic test: shaders that must count as refused. */
        @Volatile var refuse: Set<String> = emptySet()
        private val NAMES = mapOf("blur.frag" to "Blurred background", "look.frag" to "Colour, crop and green screen", "smart.frag" to "Smart tools",
            "motion.frag" to "Smooth slow motion and motion blur", "transition.frag" to "Transition styles", "layer.frag" to "Masks and blend modes", "effect.frag" to "Video effects", "copy.frag" to "Fast drawing", "video.frag" to "Fast video")
        // For chips without the newer way to read video frames.
        private const val PLAIN_VERTEX = "attribute vec2 corner;\nuniform mat4 place;\nuniform mat4 texMatrix;\nvarying vec2 uv;\n" +
            "void main() { uv = (texMatrix * vec4(corner, 0.0, 1.0)).xy; gl_Position = place * vec4(corner - 0.5, 0.0, 1.0); }"
        private const val PLAIN_VIDEO = "#extension GL_OES_EGL_image_external : require\nprecision mediump float;\nuniform samplerExternalOES image;\nvarying vec2 uv;\n" +
            "void main() { gl_FragColor = vec4(texture2D(image, uv).rgb, 1.0); }"
        val SAME = FloatArray(16).also { Matrix.setIdentityM(it, 0) }
        val FULL = FloatArray(16).also { Matrix.setIdentityM(it, 0); it[0] = 2f; it[5] = 2f }
        private val CORNERS = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer()
            .put(floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f))
        const val EXTERNAL = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
    }
}

/** Messages for the main thread that Android does not hold back while the screen is waiting to be drawn. */
fun mainThread(): android.os.Handler = android.os.Looper.getMainLooper().let {
    if (android.os.Build.VERSION.SDK_INT >= 28) android.os.Handler.createAsync(it) else android.os.Handler(it)
}
