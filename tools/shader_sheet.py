"""Draws every transition at three moments, to check them without a phone. Needs moderngl and pillow."""
import moderngl, numpy as np, pathlib, sys
from PIL import Image, ImageDraw
root = pathlib.Path(__file__).resolve().parent.parent / "mobile/android/app/src/main/assets/shaders"
c = moderngl.create_standalone_context(backend="egl")
W, H = 200, 356
def pic(base, label):
    im = Image.new("RGB", (W, H), base); d = ImageDraw.Draw(im)
    for i in range(6): d.ellipse([i * 30, 40 + i * 45, i * 30 + 60, 100 + i * 45], fill=tuple((x + 40 * i) % 256 for x in base))
    d.text((90, 20), label, fill="white"); t = c.texture((W, H), 3, im.transpose(Image.FLIP_TOP_BOTTOM).tobytes(), alignment=1); return t
A, B = pic((170, 60, 40), "A"), pic((30, 90, 170), "B")
def style(n):
    prog = c.program(vertex_shader=(root / "quad.vert").read_text(), fragment_shader=(root / "transition.frag").read_text().replace("\n", f"\n#define STYLE {n}\n", 1))
    place = np.eye(4, dtype="f4"); place[0, 0] = place[1, 1] = 2
    prog["place"].write(place.tobytes()); prog["texMatrix"].write(np.eye(4, dtype="f4").tobytes())
    for k, v in (("a", 0), ("b", 1), ("aspect", W / H), ("power", 1.0)):
        if k in prog: prog[k].value = v
    return prog, c.vertex_array(prog, [(c.buffer(np.array([0, 0, 1, 0, 0, 1, 1, 1], "f4").tobytes()), "2f", "corner")])
f = c.simple_framebuffer((W, H), 3); f.use()
sheet = Image.new("RGB", (28 * (W // 2 + 4), 5 * (H // 2 + 4)))
for t in range(28):
    prog, vao = style(t)
    for k, p in enumerate((0, .25, .5, .75, 1)):
        prog["p"].value = p; A.use(0); B.use(1); vao.render(moderngl.TRIANGLE_STRIP)
        im = Image.frombytes("RGB", (W, H), f.read(alignment=1)).transpose(Image.FLIP_TOP_BOTTOM)
        px = np.asarray(im, float)
        if p in (0, 1):
            ref = np.frombuffer((A if p == 0 else B).read(alignment=1), "u1").reshape(H, W, 3)[::-1]
            err = abs(px - ref).mean()
            if err > 3: print("type", t, "does not start/end cleanly at", p, "error", round(err, 1))
        sheet.paste(im.resize((W // 2, H // 2)), (t * (W // 2 + 4), k * (H // 2 + 4)))
sheet.save(sys.argv[1])
