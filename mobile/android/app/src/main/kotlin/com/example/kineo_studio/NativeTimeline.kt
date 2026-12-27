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

    // Picture and sound ask at the same time, from their own threads, and never wait for each other.
    private val lock = java.util.concurrent.locks.ReentrantReadWriteLock()

    /** Only the picture. */
    fun frameAt(us: Long): JSONObject = ask(us, 1)
    /** Only what can be heard: a small part of the answer, asked for some fifty times a second. */
    fun soundAt(us: Long): JSONObject = ask(us, 2)

    private fun ask(us: Long, part: Int): JSONObject {
        lock.readLock().lock()
        try { return JSONObject(if (handle == 0L) """{"layers":[],"audio":[]}""" else frame(handle, us, part)) } finally { lock.readLock().unlock() }
    }

    fun release() {
        lock.writeLock().lock()
        try { if (handle != 0L) free(handle); handle = 0 } finally { lock.writeLock().unlock() }
    }

    private external fun load(json: String): Long
    private external fun free(handle: Long)
    private external fun frame(handle: Long, us: Long, part: Int): String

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
