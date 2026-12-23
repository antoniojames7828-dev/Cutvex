package com.example.kineo_studio

import java.io.OutputStream

/** MP3 encoder (the shine library, in its own replaceable file). */
class Mp3(kbps: Int) {
    private val handle: Long
    init { System.loadLibrary("cutvex"); handle = open(RATE, kbps); check(handle != 0L) { "MP3 could not start" } }
    /** Takes 1152 stereo samples; null at the end. */
    fun write(pcm: ShortArray?, to: OutputStream) = to.write(encode(handle, pcm))
    fun release() = close(handle)
    private external fun open(rate: Int, kbps: Int): Long
    private external fun encode(handle: Long, pcm: ShortArray?): ByteArray
    private external fun close(handle: Long)
}

/** Animated GIF with one shared palette of 255 colours, chosen from the pictures themselves. */
class Gif(private val out: OutputStream, private val w: Int, private val h: Int, private val delay: Int, samples: List<IntArray>) {
    private val palette: IntArray = choose(samples)
    private val nearest = ShortArray(32768) { -1 }
    private var last: ByteArray? = null

    init {
        out.write("GIF89a".toByteArray()); short(w); short(h)
        out.write(0xF7); out.write(0); out.write(0)          // 256 shared colours
        for (i in 0..255) { val c = if (i < palette.size) palette[i] else 0; out.write(c shr 16); out.write(c shr 8); out.write(c) }
        out.write(byteArrayOf(0x21, 0xFF.toByte(), 11)); out.write("NETSCAPE2.0".toByteArray()); out.write(byteArrayOf(3, 1, 0, 0, 0)) // repeats for ever
    }

    private fun short(v: Int) { out.write(v); out.write(v shr 8) }

    private fun choose(samples: List<IntArray>): IntArray {
        val count = HashMap<Int, Int>()
        for (s in samples) for (i in s.indices step 3) { val p = s[i]; val k = (p shr 9 and 0x7C00) or (p shr 6 and 0x3E0) or (p shr 3 and 0x1F); count[k] = (count[k] ?: 0) + 1 }
        class Box(val keys: List<Int>) {
            fun part(k: Int, c: Int) = k shr (10 - c * 5) and 31
            val total = keys.sumOf { count[it]!! }
            val span = (0..2).map { c -> keys.maxOf { part(it, c) } - keys.minOf { part(it, c) } }
            val axis = span.indexOf(span.max())
            fun split(): List<Box> {
                val s = keys.sortedBy { part(it, axis) }; var n = 0; var cut = 1
                for (i in 0 until s.size - 1) { n += count[s[i]]!!; cut = i + 1; if (n * 2 >= total) break }
                return listOf(Box(s.subList(0, cut)), Box(s.subList(cut, s.size)))
            }
            fun color(): Int {
                val c = (0..2).map { a -> (keys.sumOf { part(it, a).toLong() * count[it]!! } * 255 / 31 / total).toInt() }
                return (c[0] shl 16) or (c[1] shl 8) or c[2]
            }
        }
        val boxes = ArrayList<Box>().apply { add(Box(count.keys.toList())) }
        while (boxes.size < 255) {
            val b = boxes.filter { it.keys.size > 1 }.maxByOrNull { it.total.toLong() * (it.span.max() + 1) } ?: break
            boxes.remove(b); boxes.addAll(b.split())
        }
        return IntArray(boxes.size) { boxes[it].color() }
    }

    private fun find(r: Int, g: Int, b: Int): Int {
        val k = (r shr 3 shl 10) or (g shr 3 shl 5) or (b shr 3)
        if (nearest[k] >= 0) return nearest[k].toInt()
        var best = Int.MAX_VALUE; var at = 0
        for (i in palette.indices) {
            val dr = (palette[i] shr 16 and 255) - r; val dg = (palette[i] shr 8 and 255) - g; val db = (palette[i] and 255) - b
            val d = 3 * dr * dr + 6 * dg * dg + db * db
            if (d < best) { best = d; at = i }
        }
        nearest[k] = at.toShort()
        return at
    }

    /** Pixels are 0xRRGGBB, top row first. Unchanged pixels are left out, which keeps files small. */
    fun frame(px: IntArray) {
        val index = ByteArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            val p = px[y * w + x]; val n = (BAYER[(y and 3) * 4 + (x and 3)] - 7) * 2
            index[y * w + x] = find(((p shr 16 and 255) + n).coerceIn(0, 255), ((p shr 8 and 255) + n).coerceIn(0, 255), ((p and 255) + n).coerceIn(0, 255)).toByte()
        }
        val before = last
        val send = if (before == null) index else ByteArray(index.size) { if (index[it] == before[it]) -1 else index[it] }
        last = index
        out.write(byteArrayOf(0x21, 0xF9.toByte(), 4, (if (before == null) 4 else 5).toByte())); short(delay); out.write(255); out.write(0)
        out.write(0x2C); short(0); short(0); short(w); short(h); out.write(0)
        compress(send)
    }

    private fun compress(data: ByteArray) {
        out.write(8)
        val block = ByteArray(255); var filled = 0; var bits = 0; var held = 0
        fun byte(b: Int) { block[filled++] = b.toByte(); if (filled == 255) { out.write(255); out.write(block, 0, 255); filled = 0 } }
        var size = 9
        fun code(c: Int) { held = held or (c shl bits); bits += size; while (bits >= 8) { byte(held and 255); held = held ushr 8; bits -= 8 } }
        val table = HashMap<Int, Int>(8192)
        var next = 258
        code(256)
        var prefix = data[0].toInt() and 255
        for (i in 1 until data.size) {
            val c = data[i].toInt() and 255; val k = (prefix shl 8) or c
            val hit = table[k]
            if (hit != null) { prefix = hit; continue }
            code(prefix)
            if (next < 4096) { table[k] = next++; if (next - 1 == 1 shl size && size < 12) size++ }
            else { code(256); table.clear(); next = 258; size = 9 }
            prefix = c
        }
        code(prefix); code(257)
        if (bits > 0) byte(held and 255)
        if (filled > 0) { out.write(filled); out.write(block, 0, filled) }
        out.write(0)
    }

    fun finish() { out.write(0x3B); out.flush() }
    private companion object { val BAYER = intArrayOf(0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5) }
}
