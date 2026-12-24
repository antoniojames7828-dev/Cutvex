package com.example.kineo_studio

import android.content.Context
import android.opengl.GLES30.*

/** Two neighbouring frames of a video and the place between them, 0 to 1. */
class Between(val a: Tex, val b: Tex, val f: Float)

/** Finds how things move between two frames. Draws the frames in between, or blurs along the movement. */
class Motion(context: Context, private val pool: TexPool) {
    private val program = Program(context, "motion.frag")
    private val done = LinkedHashMap<String, Pair<String, Tex>>()

    /** The result belongs to this class and stays valid until the same clip is drawn at another moment. */
    fun apply(key: String, us: Long, p: Between, smooth: Boolean, blur: Float): Tex {
        val between = smooth && p.a !== p.b && p.f > .02f
        if (program.broken || p.a === p.b || !between && blur <= 0f) return p.a
        val stamp = "$us $smooth $blur"
        done[key]?.let { (s, t) -> if (s == stamp && t.width == p.a.width && t.height == p.a.height) return t }
        var picture = p.a
        val old = done.remove(key)?.second
        val out = old?.takeIf { it.width == p.a.width && it.height == p.a.height } ?: run { old?.release(); Tex(p.a.width, p.a.height) }
        glDisable(GL_BLEND)
        if (between) {
            move(p, p.f) { flow, cut -> out.target(); prepare(2, p.a, p.b, flow, cut).set("f", p.f).draw() }
            picture = out
        }
        if (blur > 0f) move(p, 0f) { flow, cut ->
            val target = if (between) pool.take(out.width, out.height) else out
            target.target()
            prepare(3, picture, p.b, flow, cut).set("f", 0f).set("amount", blur).draw()
            if (between) { out.target(); prepare(5, target, target, flow, cut).draw(); pool.give(target) }
        }
        done[key] = stamp to out
        while (done.size > 4) done.remove(done.keys.first())!!.second.release()
        return out
    }

    private fun prepare(mode: Int, a: Tex, b: Tex, prior: Tex, cut: Tex) =
        program.use().bind("a", 0, a.id).bind("b", 1, b.id).bind("prior", 2, prior.id).bind("cut", 3, cut.id).set("mode", mode)

    /** From a very small copy to a larger one, so that both fast and small movements are found. */
    private fun move(p: Between, f: Float, use: (Tex, Tex) -> Unit) {
        val cut = pool.take(1, 1)
        var flow: Tex? = null
        val long = maxOf(p.a.width, p.a.height)
        for (side in intArrayOf(32, 64, 128, 256)) {
            if (side > 32 && side > long / 4) break   // a small preview needs no finer search
            val w = maxOf(8, p.a.width * side / long); val h = maxOf(8, p.a.height * side / long)
            val a = pool.take(w, h); val b = pool.take(w, h); val out = pool.take(w, h)
            for ((from, to) in listOf(p.a to a, p.b to b)) { to.target(); prepare(0, from, from, from, from).set("texel", 1f / w, 1f / h).draw() }
            if (flow == null) { cut.target(); prepare(4, a, b, a, a).draw() }
            out.target()
            prepare(1, a, b, flow ?: a, a).set("texel", 1f / w, 1f / h).set("f", f).set("first", if (flow == null) 1f else 0f).draw()
            pool.give(a); pool.give(b); flow?.let { pool.give(it) }
            flow = out
        }
        use(flow!!, cut)
        pool.give(flow); pool.give(cut)
    }

    fun release() { done.values.forEach { it.second.release() }; done.clear() }
}
