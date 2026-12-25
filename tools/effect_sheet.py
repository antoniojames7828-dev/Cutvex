"""Draws every video effect at three moments and at half strength: effect_sheet.py picture.jpg out.jpg. Needs moderngl and pillow."""
import moderngl, numpy as np, pathlib, re, sys
from PIL import Image, ImageDraw
root = pathlib.Path(__file__).resolve().parent.parent / "mobile/android/app/src/main"
code = (root / "assets/shaders/effect.frag").read_text()
names = re.search(r"val EFFECTS = listOf\((.*?)\)", (root / "kotlin/com/example/kineo_studio/Compositor.kt").read_text(), re.S)
names = re.findall(r'"(\w+)"', names[1]) if names else [str(n) for n in range(38)]
c = moderngl.create_standalone_context(backend="egl")
photo = Image.open(sys.argv[1]).convert("RGB"); W, H = 270, 270 * photo.height // photo.width
photo = photo.resize((W * 2, H * 2)); t = c.texture(photo.size, 3, photo.transpose(Image.FLIP_TOP_BOTTOM).tobytes(), alignment=1)
f = c.simple_framebuffer((W, H), 4); f.use()
place = np.eye(4, dtype="f4"); place[0, 0] = place[1, 1] = 2
S = 125; T = S * H // W; sheet = Image.new("RGB", (len(names) // 2 * (S + 3), 2 * (4 * T + 22)))
def draw(vao, prog, secs, power):
    for k, v in (("secs", secs), ("power", power), ("aspect", W / H), ("texel", (.5 / W, .5 / H))):
        if k in prog: prog[k].value = v
    t.use(0); vao.render(moderngl.TRIANGLE_STRIP)
    return Image.frombytes("RGBA", (W, H), f.read(components=4, alignment=1)).transpose(Image.FLIP_TOP_BOTTOM).convert("RGB")
for n, name in enumerate(names):
    prog = c.program(vertex_shader=(root / "assets/shaders/quad.vert").read_text(), fragment_shader=code.replace("\n", f"\n#define STYLE {n}\n", 1))
    prog["place"].write(place.tobytes()); prog["texMatrix"].write(np.eye(4, dtype="f4").tobytes())
    vao = c.vertex_array(prog, [(c.buffer(np.array([0, 0, 1, 0, 0, 1, 1, 1], "f4").tobytes()), "2f", "corner")])
    x, y = n % (len(names) // 2) * (S + 3), n // (len(names) // 2) * (4 * T + 22)
    ImageDraw.Draw(sheet).text((x + 2, y + 1), name, fill="white")
    plain = np.asarray(draw(vao, prog, 1.3, 0), float); want = np.asarray(photo.resize((W, H)), float)
    if name not in ("newsprint", "pixels") and abs(plain - want).mean() > 6: print(name, "changes the picture at strength 0 by", round(abs(plain - want).mean(), 1))
    for k, (s, p) in enumerate(((.55, 1), (1.3, 1), (2.45, 1), (1.3, .5))):
        im = draw(vao, prog, s, p)
        if k == 1 and abs(np.asarray(im, float) - plain).mean() < 3: print(name, "is hardly visible", round(abs(np.asarray(im, float) - plain).mean(), 1))
        sheet.paste(im.resize((S, T)), (x, y + 14 + k * T))
sheet.save(sys.argv[2], quality=88)
