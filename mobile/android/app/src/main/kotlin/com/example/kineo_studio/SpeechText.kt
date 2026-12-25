package com.example.kineo_studio

import android.content.Context
import android.os.Build
import android.util.Log
import org.json.JSONObject
import java.io.File

/** Writes down what is said in the project, on the phone itself. Nothing is sent anywhere. */
class SpeechText(private val context: Context, private val onPart: (Double) -> Unit) {
    @Volatile var stopped = false

    private external fun listen(assets: android.content.res.AssetManager, name: String, pcm: FloatArray, language: String, cuts: DoubleArray, threads: Int): ByteArray
    @Suppress("unused") fun isStopped() = stopped
    @Suppress("unused") fun onProgress(part: Double) = onPart(.1 + .9 * part)

    /** Words with their times on the timeline, in seconds: {"language", "error", "words": [[text, start, end]]}. */
    fun run(json: String, language: String): String {
        if (!loaded) return """{"error":"this phone's processor is too old for automatic captions","words":[]}"""
        val pcm = sound(json) ?: return """{"error":"","words":[]}"""
        val began = System.nanoTime()
        val cores = Runtime.getRuntime().availableProcessors()
        val out = String(listen(context.assets, "speech/model.bin", pcm, language, seams(json), minOf(4, cores)), Charsets.UTF_8)
        Log.i("Cutvex", "speech: ${pcm.size / 16000} s of sound took ${(System.nanoTime() - began) / 1000000} ms, fast processor $fast")
        return out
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
                onPart(.1 * at / total)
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
