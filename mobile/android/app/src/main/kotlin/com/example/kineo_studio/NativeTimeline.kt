package com.example.kineo_studio

import org.json.JSONObject

/** The C++ engine's answer to "what is on screen, and what can be heard, at this instant?" */
class NativeTimeline(json: String) {
    private var handle: Long
    val project = JSONObject(json)
    val durationUs = project.getLong("durationUs")

    init {
        System.loadLibrary("cutvex")
        handle = load(ascii(json))
        require(handle != 0L) { "the project cannot be read" }
    }

    @Synchronized
    fun frameAt(us: Long): JSONObject =
        if (handle == 0L) JSONObject("""{"layers":[],"audio":[]}""") else JSONObject(frame(handle, us))

    @Synchronized
    fun release() {
        if (handle != 0L) free(handle)
        handle = 0
    }

    private external fun load(json: String): Long
    private external fun free(handle: Long)
    private external fun frame(handle: Long, us: Long): String

    private companion object {
        /** Emoji must cross into C++ as \uXXXX escapes, because JNI text is not standard UTF-8. */
        fun ascii(s: String): String {
            if (s.all { it.code < 128 }) return s
            return buildString(s.length + 64) {
                for (c in s) if (c.code < 128) append(c) else append("\\u%04x".format(c.code))
            }
        }
    }
}
