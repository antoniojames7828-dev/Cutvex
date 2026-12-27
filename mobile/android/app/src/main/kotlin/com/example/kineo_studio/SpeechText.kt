package com.example.kineo_studio

import android.content.Context
import android.os.Build
import android.util.Log
import org.json.JSONObject
import java.io.File

/** Writes down what is said in the project, on the phone itself. Nothing is sent anywhere. */
class SpeechText(private val context: Context, private val onPart: (Double) -> Unit) {
    @Volatile var stopped = false

    private external fun listen(assets: android.content.res.AssetManager, name: String, pcm: FloatArray, language: String, cuts: DoubleArray, spoken: DoubleArray, threads: Int): ByteArray
    private external fun voices(assets: android.content.res.AssetManager, pcm: FloatArray, threads: Int): DoubleArray
    @Suppress("unused") fun isStopped() = stopped
    /** The part of the whole work that goes on now. */
    private var from = 0.0; private var share = 0.0
    private var told = -1.0
    @Suppress("unused") fun onProgress(part: Double) = say(from + share * part)
    private fun say(v: Double) { if (v - told >= .005) { told = v; onPart(v) } }

    /**
     * Words with their times on the timeline, in seconds: {"language", "error", "from", "words": [[text, start, end]]}.
     * [choices] are copies of the project in which other clips can be heard, by name. The one in which somebody speaks is used;
     * when people speak in two of them at different times, both.
     */
    fun run(choices: List<Pair<String, String>>, language: String): String {
        if (!loaded) return """{"error":"this phone's processor is too old for automatic captions","words":[]}"""
        // Below the picture and the finger in importance, but not among the tasks that Android lets wait.
        android.os.Process.setThreadPriority(9)
        val threads = maxOf(2, minOf(4, Runtime.getRuntime().availableProcessors() / 2)); val began = System.nanoTime()
        class Heard(val name: String, val json: String, val pcm: FloatArray, val spoken: DoubleArray) {
            val seconds = (spoken.indices step 2).sumOf { spoken[it + 1] - spoken[it] }
            fun shared(o: Heard): Double { var s = 0.0; for (a in spoken.indices step 2) for (b in o.spoken.indices step 2) s += maxOf(0.0, minOf(spoken[a + 1], o.spoken[b + 1]) - maxOf(spoken[a], o.spoken[b])); return s }
        }
        val all = ArrayList<Heard>(); val first = .16 / maxOf(1, choices.size)
        for ((n, c) in choices.withIndex()) {
            from = n * first; share = first * .7
            val pcm = sound(c.second) ?: return """{"error":"","words":[]}"""
            from += share; share = first * .3
            all.add(Heard(c.first, c.second, pcm, voices(context.assets, pcm, threads)))
            if (stopped) return """{"error":"","words":[]}"""
            Log.i("Cutvex", "speech in ${c.first}: ${"%.1f".format(all.last().seconds)} s of ${pcm.size / 16000} s, known after ${(System.nanoTime() - began) / 1000000} ms")
        }
        val some = all.filter { it.seconds >= .4 }.sortedByDescending { it.seconds }
        if (some.isEmpty()) return """{"error":"","language":"","from":"","words":[]}"""
        var use = some[0]
        if (some.size > 1 && some[1].seconds > 1 && some[0].shared(some[1]) < .25 * some[1].seconds) {
            val a = some[0]; val b = some[1]
            val mixed = FloatArray(maxOf(a.pcm.size, b.pcm.size)) { i -> (a.pcm.getOrElse(i) { 0f } + b.pcm.getOrElse(i) { 0f }).coerceIn(-1f, 1f) }
            // One list in order, without overlaps.
            val spans = ((a.spoken.toList().chunked(2)) + b.spoken.toList().chunked(2)).sortedBy { it[0] }.fold(ArrayList<DoubleArray>()) { l, s -> if (l.isNotEmpty() && s[0] <= l.last()[1]) l.last()[1] = maxOf(l.last()[1], s[1]) else l.add(doubleArrayOf(s[0], s[1])); l }
            use = Heard("${a.name} and ${b.name}", a.json, mixed, spans.flatMap { it.toList() }.toDoubleArray())
        }
        from = .16; share = .84; say(from)
        val out = String(listen(context.assets, "speech/model.bin", use.pcm, language, seams(use.json), use.spoken, threads), Charsets.UTF_8)
        Log.i("Cutvex", "speech: ${use.pcm.size / 16000} s of sound took ${(System.nanoTime() - began) / 1000000} ms, fast processor $fast")
        return JSONObject(out).put("from", use.name).toString()
    }

    /** Where a clip from another file follows on the main track, in seconds. */
    private fun seams(json: String): DoubleArray {
        val clips = JSONObject(json).getJSONArray("tracks").getJSONObject(0).getJSONArray("clips")
        return (1 until clips.length()).filter { clips.getJSONObject(it).getString("source") != clips.getJSONObject(it - 1).getString("source") }
            .map { clips.getJSONObject(it).getLong("startUs") / 1e6 }.toDoubleArray()
    }

    /** The project's sound as the listener hears it, 16000 samples a second. */
    private fun sound(json: String): FloatArray? {
        val timeline = NativeTimeline(json); val mixer = Mixer(context, 60000)
        try {
            mixer.prepare(timeline)
            val total = timeline.durationUs * RATE / 1000000
            val out = FloatArray((total * 16000 / RATE).toInt() + 1)
            val block = FloatArray(BLOCK * 2)
            // A gentle low-pass before keeping every third sample, so that hiss does not fold into the voice.
            val taps = FloatArray(TAPS) { i ->
                val x = i - (TAPS - 1) / 2.0; val cut = 7200.0 / RATE
                val s = if (x == 0.0) 2 * cut else Math.sin(2 * Math.PI * cut * x) / (Math.PI * x)
                (s * (.54 - .46 * Math.cos(2 * Math.PI * i / (TAPS - 1)))).toFloat()
            }
            val tail = FloatArray(TAPS + BLOCK)
            var at = 0L; var next = 0.0; val step = RATE / 16000.0; var n = 0
            while (at < total) {
                if (stopped) return null
                mixer.mix(timeline, at, block)
                System.arraycopy(tail, BLOCK, tail, 0, TAPS)
                for (i in 0 until BLOCK) tail[TAPS + i] = (block[i * 2] + block[i * 2 + 1]) * .5f
                while (next < at + BLOCK && n < out.size) {
                    val end = (next - at).toInt() + TAPS
                    var v = 0f
                    for (k in 0 until TAPS) v += tail[end - k] * taps[k]
                    out[n++] = v
                    next += step
                }
                at += BLOCK
                onProgress(at.toDouble() / total)
            }
            return out
        } finally { mixer.release(); timeline.release() }
    }

    companion object {
        private const val TAPS = 48
        private var fast = false
        private val loaded: Boolean by lazy {
            val can = try { File("/proc/cpuinfo").readText() } catch (_: Exception) { "" }
            fast = Build.SUPPORTED_ABIS.firstOrNull() == "arm64-v8a" && "asimddp" in can && "asimdhp" in can && "fphp" in can
            if (Build.SUPPORTED_ABIS.firstOrNull() == "armeabi-v7a" && "vfpv4" !in can) return@lazy false
            try { System.loadLibrary(if (fast) "cutvex_speech_fast" else "cutvex_speech"); true }
            catch (e: UnsatisfiedLinkError) { Log.e("Cutvex", "speech", e); false }
        }
    }
}
