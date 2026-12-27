"""Draws effects, transitions and filters with a software renderer. Needs moderngl, opencv and pillow."""
import cv2, moderngl, numpy as np
from PIL import Image, ImageDraw, ImageFont
from styles import *
ctx = None
def context():
    global ctx
    if ctx is None: ctx = moderngl.create_standalone_context(backend="egl")
    return ctx
class Prog:
    def __init__(s, code):
        c = context(); s.p = c.program(vertex_shader=(ASSETS / "quad.vert").read_text(), fragment_shader=code)
        m = np.eye(4, dtype="f4"); m[0, 0] = m[1, 1] = 2; s.p["place"].write(m.tobytes()); s.p["texMatrix"].write(np.eye(4, dtype="f4").tobytes())
        s.vao = c.vertex_array(s.p, [(c.buffer(np.array([0, 0, 1, 0, 0, 1, 1, 1], "f4").tobytes()), "2f", "corner")])
    def draw(s, W, H, tex, **u):
        f = target(W, H); f.use()
        for i, (k, t) in enumerate(tex.items()):
            if k in s.p: t.use(i); s.p[k].value = i
        for k, v in u.items():
            if k in s.p: s.p[k].value = v
        s.vao.render(moderngl.TRIANGLE_STRIP); return np.frombuffer(f.read(components=3, alignment=1), "u1").reshape(H, W, 3)[::-1].copy()
    def free(s): s.vao.release(); s.p.release()
_t = {}
def target(W, H):
    if (W, H) not in _t: _t[W, H] = context().simple_framebuffer((W, H), 4)
    return _t[W, H]
def tex(a):
    a = np.ascontiguousarray(a[::-1]); t = context().texture((a.shape[1], a.shape[0]), 1 if a.ndim == 2 else a.shape[2], a.tobytes(), alignment=1); t.repeat_x = t.repeat_y = False; return t
def load(name, W, H):
    """A drawn test picture, or a photo when the name is one from assets/preview_photos."""
    f = PHOTOS / f"{name}.webp"; f = f if f.exists() else SCENES / f"{name}.jpg"
    im = cv2.imread(str(f))[..., ::-1]; m = f.with_suffix(".who.png"); who = cv2.imread(str(m), 0) if m.exists() else np.zeros(im.shape[:2], "u1")
    n = im.shape[0]; k = max(W / n, H / n); w, h = round(n * k), round(n * k); x, y = (w - W) // 2, (h - H) // 2
    f = lambda q: cv2.resize(q, (w, h), interpolation=cv2.INTER_AREA if k < 1 else cv2.INTER_LINEAR)[y:y + H, x:x + W]
    return f(im), f(who)
def small(im): h, w = im.shape[:2]; k = 8 if min(h, w) > 200 else 4; s = cv2.resize(im, (max(2, w // k), max(2, h // k)), interpolation=cv2.INTER_AREA); return cv2.GaussianBlur(s, (0, 0), min(s.shape[:2]) * .045)
def lettering(text, cell):
    """Rows of white words, each fitted into its cell, the first row on top."""
    rows = text.split(";"); h = 160; w = int(h * cell); im = Image.new("L", (w, h * len(rows)))
    for i, r in enumerate(rows):
        if not r.strip(): continue
        r = r.replace("\\n", "\n"); size = 300; f = ImageFont.truetype(str(ROOT / "mobile/assets/fonts/ArchivoBlack.ttf"), size); d = ImageDraw.Draw(im); b = d.multiline_textbbox((0, 0), r, font=f, align="center", spacing=size * .1)
        k = min(w * .94 / (b[2] - b[0]), h * .90 / (b[3] - b[1])); f = ImageFont.truetype(str(ROOT / "mobile/assets/fonts/ArchivoBlack.ttf"), max(8, int(size * k))); b = d.multiline_textbbox((0, 0), r, font=f, align="center", spacing=size * k * .1)
        d.multiline_text(((w - b[2] - b[0]) / 2, i * h + (h - b[3] - b[1]) / 2), r, font=f, fill=255, align="center", spacing=size * k * .1)
    a = np.asarray(im); return np.dstack([a] * 4)
def effect_frames(e, W, H, times, dur, bg=None, power=1.0, speed=1.0, size=1.0, prog=None):
    im, who = load(bg or e["opt"].get("bg", "portrait"), W, H); p = prog or Prog(effect_code(e))
    t = dict(image=tex(im), soft=tex(small(im)), who=tex(who), words=tex(lettering(e["opt"].get("words", " "), float(e["opt"].get("cell", 4)))))
    out = [p.draw(W, H, t, clock=float(s), dur=float(dur), power=power, speed=speed, size=size, aspect=W / H, texel=(1 / W, 1 / H), tint=colour(e["opt"].get("tint", "#FFFFFF"))) for s in times]
    for x in t.values(): x.release()
    if prog is None: p.free()
    return im, out

PAIRS = ["mountains", "sea"], ["portrait", "city"], ["forest", "beach"], ["food", "cafe"], ["dancer", "party"], ["road", "balloonsky"], ["snowcabin", "couple"], ["flowers", "night"]
def transition_frames(e, W, H, at, n=0, pair=None, power=1.0, prog=None):
    x, y = pair or PAIRS[n % len(PAIRS)]; a, b = load(x, W, H)[0], load(y, W, H)[0]; p = prog or Prog(transition_code(e)); t = dict(a=tex(a), b=tex(b))
    out = [p.draw(W, H, t, p=float(q), aspect=W / H, power=power) for q in at]; [q.release() for q in t.values()]
    if prog is None: p.free()
    return a, b, out

OLD_FILTERS = ["", "mono", "noir", "sepia", "vintage", "warm", "cool", "vivid", "fade", "cinema", "film", "sunset", "forest", "candy", "cyber", "bleach", "dusk"]
_look = None
def filtered(e, W, H, bg=None):
    global _look
    if _look is None: _look = Prog((ASSETS / "look.frag").read_text())
    im = load(bg or e["opt"].get("bg", "portrait"), W, H)[0]; t = dict(image=tex(im)); p = _look.p
    for k, v in dict(curves=1, lut=2).items():
        if k in p: p[k].value = v
    own = any(k in e["opt"] for k in GRADE)
    for k in ("adj", "hsl", "wheels", "key"):
        if k in p: p[k].value = [0.] * p[k].array_length
    out = _look.draw(W, H, t, filterId=99 if own else OLD_FILTERS.index(e["id"]), grade=grade(e["opt"]), filterMix=1., texel=(1 / W, 1 / H), curvesOn=0., lutMix=0., lutSize=2., time=.3, spill=0.)
    t["image"].release(); return im, out
