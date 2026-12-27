package com.example.kineo_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import org.json.JSONObject

/** One effect, transition or filter from the lists in assets/shaders. */
class Style(val id: String, val options: Map<String, String>, val body: String) {
    fun uses(word: String) = Regex("\\b$word\\b").containsMatchIn(body)
    val blurs = uses("blurred"); val writes = uses("words"); val people = uses("person")
}

/** The lists of styles. Each style is a few lines of drawing that are put between the building blocks in effect.glsl or transition.glsl. */
object Styles {
    private val lists = java.util.concurrent.ConcurrentHashMap<String, Map<String, Style>>()
    private val option = Regex("(\\w+)=(.*?)(?= \\w+=|$)")

    private fun list(context: Context, name: String): Map<String, Style> = lists.getOrPut(name) {
        val out = LinkedHashMap<String, Style>()
        for (part in file(context, "$name.txt").split(Regex("(?m)^@ ")).drop(1)) {
            val head = part.substringBefore('\n').split('|').map { it.trim() }
            val body = part.substringAfter('\n').lineSequence().filter { !it.startsWith("#") }.joinToString("\n")
            val rest = head.getOrElse(3) { "" }; val options = HashMap<String, String>()
            option.findAll(rest).forEach { options[it.groupValues[1]] = if (it.groupValues[1] == "words") it.groupValues[2].trim() else it.groupValues[2].substringBefore(' ') }
            for (w in listOf("own", "body", "still")) if (rest.split(' ').contains(w)) options[w] = "yes"
            out[head[0]] = Style(head[0], options, body)
        }
        out
    }
    private fun file(context: Context, name: String) = context.assets.open("shaders/$name").bufferedReader().use { it.readText() }

    fun effects(context: Context) = list(context, "effects")
    fun transitions(context: Context) = list(context, "transitions")
    fun filters(context: Context) = list(context, "filters")

    fun effect(context: Context, s: Style) = Program(context, "effect.frag", s.id, file(context, "effect.glsl") + EFFECT + s.body + "\n  " +
        (if ("own" in s.options) "" else "o = mix(c, o, power);") + "\n  if (power < 0.01) o = c;\n  color = vec4(clamp(o.rgb, 0.0, 1.0), clamp(o.a, 0.0, 1.0));\n}\n")
    fun transition(context: Context, s: Style) = Program(context, "transition.frag", s.id, file(context, "transition.glsl") + TRANSITION + s.body +
        "\n  color = vec4(clamp(color.rgb, 0.0, 1.0), 1.0);\n  if (p <= 0.0) color = A(uv);\n  if (p >= 1.0) color = B(uv);\n  color = mix(mix(A(uv), B(uv), p), color, power);\n}\n")

    // The same frames around the drawing as in tools/fx.py, which checks every style.
    private const val EFFECT = "\nvoid main() {\n  secs = clock * speed; opens = clamp(clock * speed / 1.3, 0.0, 1.0); shuts = clamp((dur - clock) * speed / 1.3, 0.0, 1.0);\n" +
        "  unit = vec2(aspect, 1.0) / min(aspect, 1.0); v = (uv - 0.5) * unit;\n  vec4 c = at(uv), o = c;\n"
    private const val TRANSITION = "\nvoid main() {\n  unit = vec2(aspect, 1.0) / min(aspect, 1.0); v = (uv - 0.5) * unit;\n" +
        "  float e = ease(p), peak = 1.0 - abs(2.0 * p - 1.0), hill = ease(peak);\n"

    /** The numbers of a filter in the order of grade() in look.frag; null for an older filter with a line of its own. */
    fun grade(context: Context, id: String): FloatArray? {
        val o = filters(context)[id]?.options ?: return null
        if (o.keys.none { it != "bg" }) return null
        fun f(k: String, d: String) = (o[k] ?: d).split(',').map { it.toFloat() }
        fun c(k: String, d: String) = Color.parseColor(o[k] ?: d).let { listOf(Color.red(it) / 255f, Color.green(it) / 255f, Color.blue(it) / 255f) }
        return (f("ev", "0") + f("con", "1") + f("sat", "1") + f("temp", "0") + f("tint", "0") + c("lo", "#000000") + c("hi", "#FFFFFF") + f("mid", "1,1,1") +
            f("green", "0,1") + f("blue", "0,1") + f("red", "0,1") + (if ("bw" in o) 1f else 0f) + f("bw", "0,0,0") + f("vig", "0") + f("grain", "0") + f("mist", "0")).toFloatArray()
    }

    /** Rows of white words, each fitted into its cell, the first row on top. */
    fun lettering(context: Context, text: String, cell: Float): Bitmap {
        val rows = text.split(';'); val h = 160; val w = (h * cell).toInt()
        val b = Bitmap.createBitmap(w, h * rows.size, Bitmap.Config.ARGB_8888); val c = Canvas(b)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; textAlign = Paint.Align.CENTER; textSize = 200f
            typeface = try { Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/ArchivoBlack.ttf") } catch (_: Exception) { Typeface.DEFAULT_BOLD } }
        for ((i, row) in rows.withIndex()) {
            val lines = row.replace("\\n", "\n").split('\n').filter { it.isNotBlank() }
            if (lines.isEmpty()) continue
            p.textSize = 200f
            val high = 200f * .76f
            val k = minOf(w * .94f / lines.maxOf { p.measureText(it) }, h * .90f / (high * lines.size + 40f * (lines.size - 1)))
            p.textSize = 200f * k
            val step = (high + 40f) * k; val top = i * h + (h - (high * lines.size + 40f * (lines.size - 1)) * k) / 2
            for ((n, l) in lines.withIndex()) c.drawText(l, w / 2f, top + high * k * .95f + n * step, p)
        }
        return b
    }
}

/** Draws effects. The preview, the export and the check on the phone all use this. */
class Effects(private val context: Context, private val pool: TexPool, private val copy: Program, private val blur: Program) {
    private val programs = HashMap<String, Program>()
    private val letters = HashMap<String, Tex>()
    private val nobody by lazy { Tex(1, 1, java.nio.ByteBuffer.allocateDirect(4)) }

    fun known(id: String) = id in Styles.effects(context)
    var maker: Maker? = null
    /** Null for an unknown effect, and while it is being prepared. */
    fun ready(id: String): Program? = programs[id] ?: Styles.effects(context)[id]?.let { s ->
        val m = maker
        (if (m == null) Styles.effect(context, s) else m.get("effect $id") { Styles.effect(context, s) })?.also { programs[id] = it }
    }

    /** [fx] is what the project holds: id, mix, and if they were changed speed, size, color and words. */
    fun draw(t: Tex, fx: JSONObject, localUs: Long, durationUs: Long, who: (() -> Tex?)?): Tex {
        val id = fx.optString("id"); val s = Styles.effects(context)[id] ?: return t
        val program = ready(id) ?: return t
        val person = if (s.people) who?.invoke() else null
        val small = if (s.blurs) soft(t) else null
        val words = if (s.writes) { val text = fx.optString("words").ifEmpty { s.options["words"] ?: "" }; val cell = (s.options["cell"] ?: "4").toFloat()
            letters.getOrPut("$cell $text") { Tex.of(Styles.lettering(context, text, cell)) } } else null
        val tint = try { Color.parseColor(fx.optString("color").ifEmpty { s.options["tint"] ?: "#FFFFFF" }) } catch (_: Exception) { Color.WHITE }
        val out = pool.take(t.width, t.height)
        out.target(); android.opengl.GLES30.glDisable(android.opengl.GLES30.GL_BLEND)
        program.use().bind("image", 0, t.id).bind("soft", 1, (small ?: t).id).bind("who", 2, (person ?: nobody).id).bind("words", 3, (words ?: nobody).id)
            .set("texel", 1f / t.width, 1f / t.height).set("aspect", t.width.toFloat() / t.height)
            .set("clock", (localUs % 300000000) / 1e6f).set("dur", (durationUs % 300000000) / 1e6f).set("power", fx.optDouble("mix", 1.0).toFloat())
            .set("speed", fx.optDouble("speed", 1.0).toFloat()).set("size", fx.optDouble("size", 1.0).toFloat())
            .set("tint", Color.red(tint) / 255f, Color.green(tint) / 255f, Color.blue(tint) / 255f).draw()
        small?.let { pool.give(it) }
        return out
    }

    /** A small blurred copy, which makes glows and wide blurs cheap. */
    private fun soft(t: Tex): Tex {
        val k = if (minOf(t.width, t.height) > 200) 8 else 4
        val a = pool.take(maxOf(2, t.width / k), maxOf(2, t.height / k)); val b = pool.take(a.width, a.height)
        android.opengl.GLES30.glDisable(android.opengl.GLES30.GL_BLEND)
        a.target(); copy.use().bind("image", 0, t.id).set("opacity", 1f).draw()
        val r = minOf(a.width, a.height) * .105f
        b.target(); blur.use().bind("image", 0, a.id).set("radius", r).set("along", 1f / a.width, 0f).draw()
        a.target(); blur.use().bind("image", 0, b.id).set("radius", r).set("along", 0f, 1f / a.height).draw()
        pool.give(b)
        return a
    }

    fun release() { programs.values.forEach { it.release() }; programs.clear(); letters.values.forEach { it.release() }; letters.clear() }

    /** For the automatic test: draws every style once on this phone's graphics chip and names those that fail or stay black. */
    fun checkAll(): String {
        val px = java.nio.ByteBuffer.allocateDirect(64 * 64 * 4); val r = java.util.Random(3)
        fun picture() = Tex(64, 64, java.nio.ByteBuffer.allocateDirect(64 * 64 * 4).also { b -> while (b.remaining() >= 4) { b.put((90 + r.nextInt(150)).toByte()).put((90 + r.nextInt(150)).toByte()).put((90 + r.nextInt(150)).toByte()).put(-1) }; b.position(0) })
        val a = picture(); val b = picture(); val bad = ArrayList<String>(); var n = 0; var slow = 0L; var slowest = ""
        fun light(t: Tex): Int { t.target(clear = false); px.position(0); android.opengl.GLES30.glReadPixels(0, 0, 64, 64, android.opengl.GLES30.GL_RGBA, android.opengl.GLES30.GL_UNSIGNED_BYTE, px); var s = 0; for (i in 0 until 4096) s += px.get(i * 4 + 1).toInt() and 255; return s / 4096 }
        for (id in Styles.effects(context).keys) {
            n++; val t0 = System.nanoTime()
            if (ready(id)!!.broken) { bad.add(id); continue }
            val o = draw(a, JSONObject().put("id", id), 1300000, 2600000) { b }
            if (light(o) < 3) bad.add("$id is black"); pool.give(o)
            val e = android.opengl.GLES30.glGetError(); if (e != 0) bad.add("$id error $e")
            if (System.nanoTime() - t0 > slow) { slow = System.nanoTime() - t0; slowest = id }
            programs.remove(id)!!.release()
        }
        val out = Tex(64, 64)
        for ((id, s) in Styles.transitions(context)) {
            n++
            val p = Styles.transition(context, s)
            if (p.broken) { bad.add(id); continue }
            out.target()
            p.use().bind("a", 0, a.id).bind("b", 1, b.id).set("p", .8f).set("aspect", 1f).set("power", 1f).draw()
            if (light(out) < 3) bad.add("$id is black"); p.release()
        }
        for (id in Styles.filters(context).keys) { n++; Styles.grade(context, id) }
        a.release(); b.release(); out.release()
        return "$n styles tried on ${android.opengl.GLES30.glGetString(android.opengl.GLES30.GL_RENDERER)}, broken: $bad, slowest to prepare and draw: $slowest ${slow / 1000000} ms"
    }
}
