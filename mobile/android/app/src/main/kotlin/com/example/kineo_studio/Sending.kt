package com.example.kineo_studio

import android.content.Context
import android.net.Uri
import android.util.Base64
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.security.MessageDigest

/** What a cloud backup and signing in need from Android: reading any chosen file piece by piece, and fingerprints. */
object Sending {
    private fun <T> open(context: Context, uri: Uri, work: (java.nio.channels.FileChannel, Long) -> T): T {
        if (uri.scheme == "file") return FileInputStream(File(uri.path!!)).use { work(it.channel, it.channel.size()) }
        val d = context.contentResolver.openAssetFileDescriptor(uri, "r") ?: throw IllegalStateException("a file of this project is no longer on the phone")
        return d.use { FileInputStream(it.fileDescriptor).use { f -> val size = f.channel.size(); work(f.channel, if (size > 0) size else it.length) } }
    }

    /** Its size, and a name that is the same whenever its content is the same. Long videos are judged by three pieces and their size. */
    fun describe(context: Context, uri: Uri): Map<String, Any> = try {
        open(context, uri) { c, size ->
            val sha = MessageDigest.getInstance("SHA-1"); sha.update("$size".toByteArray())
            for (at in setOf(0L, maxOf(0, size / 2 - PIECE / 2), maxOf(0, size - PIECE))) sha.update(part(c, at, PIECE))
            val known = uri.lastPathSegment?.substringAfterLast('.', "")?.lowercase()?.takeIf { Regex("[a-z0-9]{2,5}").matches(it) }
            val kind = context.contentResolver.getType(uri)?.let { android.webkit.MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }?.lowercase()
            mapOf("bytes" to size, "name" to sha.digest().joinToString("") { "%02x".format(it) } + "." + (kind ?: known ?: "bin"))
        }
    } catch (e: Exception) {
        if (e is java.io.FileNotFoundException || e is SecurityException) throw IllegalStateException("a file of this project is no longer on the phone") else throw e
    }

    fun read(context: Context, uri: Uri, at: Long, length: Int): ByteArray = open(context, uri) { c, _ -> part(c, at, length) }

    private fun part(c: java.nio.channels.FileChannel, at: Long, length: Int): ByteArray {
        val b = ByteBuffer.allocate(length); c.position(at)
        while (b.hasRemaining()) if (c.read(b) < 0) break
        return b.array().copyOf(b.position())
    }

    /** The SHA-256 of a text in the letters that web addresses allow. */
    fun fingerprint(text: String): String = Base64.encodeToString(MessageDigest.getInstance("SHA-256").digest(text.toByteArray()), Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)

    private const val PIECE = 1 shl 20

    /** The link with which the browser came back to the app after signing in. It is handed out once. */
    @Volatile var link: String? = null
    fun take(): String? = link.also { link = null }
}
