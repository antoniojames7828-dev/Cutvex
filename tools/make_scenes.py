"""Draws the background pictures for the previews of effects, filters and transitions. Cutvex's own drawings, free to use.
Each is 480 x 480; pictures with people also get a mask (name.who.png). Needs cairocffi, numpy and opencv."""
import math, pathlib, random, sys
import cairocffi as cairo, cv2, numpy as np
OUT = pathlib.Path(__file__).resolve().parent / "scenes"; S = 480
def rgb(h): return [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
class C:
    def __init__(s): s.f = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S); s.c = cairo.Context(s.f)
    def grad(s, *stops, x=0, y=S, r=None):
        g = cairo.LinearGradient(0, 0, x, y) if r is None else cairo.RadialGradient(r[0], r[1], 0, r[0], r[1], r[2])
        for i, k in enumerate(stops): g.add_color_stop_rgba(i / (len(stops) - 1), *rgb(k[:7]), float(k[8:] or 1) if len(k) > 7 else 1)
        return g
    def paint(s, *stops, **k): s.c.set_source(s.grad(*stops, **k)); s.c.paint(); return s
    def fill(s, col, a=1):
        if isinstance(col, str): s.c.set_source_rgba(*rgb(col), a)
        else: s.c.set_source(col)
        s.c.fill()
    def disc(s, x, y, r, col, a=1, sy=1): s.c.save(); s.c.translate(x, y); s.c.scale(1, sy); s.c.arc(0, 0, r, 0, 7); s.c.restore(); s.fill(col, a)
    def glow(s, x, y, r, col, a=.8): s.c.save(); g = cairo.RadialGradient(x, y, 0, x, y, r); g.add_color_stop_rgba(0, *rgb(col), a); g.add_color_stop_rgba(.35, *rgb(col), a * .4); g.add_color_stop_rgba(1, *rgb(col), 0); s.c.set_source(g); s.c.paint(); s.c.restore()
    def poly(s, col, *p, a=1): s.c.move_to(*p[0]); [s.c.line_to(*q) for q in p[1:]]; s.c.close_path(); s.fill(col, a)
    def rect(s, x, y, w, h, col, r=0, a=1):
        if r: s.c.new_sub_path(); [s.c.arc(px, py, r, q, q + math.pi / 2) for px, py, q in ((x + w - r, y + r, -math.pi / 2), (x + w - r, y + h - r, 0), (x + r, y + h - r, math.pi / 2), (x + r, y + r, math.pi))]; s.c.close_path()
        else: s.c.rectangle(x, y, w, h)
        s.fill(col, a)
    def hills(s, y, h, col, seed, step=55, a=1):
        r = random.Random(seed); s.c.move_to(0, S); s.c.line_to(0, y); x, py = 0, y
        while x < S:
            ny = y + r.uniform(-h, h); s.c.curve_to(x + step / 2, py, x + step / 2, ny, x + step, ny); x += step; py = ny
        s.c.line_to(S, S); s.c.close_path(); s.fill(col, a)
    def line(s, col, w, *p, a=1): s.c.set_source_rgba(*rgb(col), a); s.c.set_line_width(w); s.c.set_line_cap(1); s.c.set_line_join(1); s.c.move_to(*p[0]); [s.c.line_to(*q) for q in p[1:]]; s.c.stroke()
    def array(s): return np.frombuffer(s.f.get_data(), "u1").reshape(S, S, 4)[..., :3].copy()
def save(name, c, who=None, soft=0):
    im = c.array(); rnd = np.random.default_rng(3); n = cv2.GaussianBlur(rnd.normal(0, 1, (S, S)).astype("f4"), (0, 0), .8) * 5
    big = cv2.GaussianBlur(im, (0, 0), 16); im = cv2.addWeighted(im, .86, big, .2, 0).astype("f4") + n[..., None]
    y, x = np.mgrid[0:S, 0:S] / S - .5; im *= (1.04 - .5 * (x * x + y * y))[..., None]
    cv2.imwrite(str(OUT / f"{name}.jpg"), np.clip(im, 0, 255).astype("u1"), [1, 90])
    if who is not None: cv2.imwrite(str(OUT / f"{name}.who.png"), cv2.GaussianBlur(who.array()[..., 0], (0, 0), 1.2))
def figure(c, x, y, k, skin, shirt, hair, pose="portrait", trousers="#26304F", flat=None):
    f = (lambda q: q) if flat is None else (lambda q: flat)
    P = lambda a, b: (x + a * k, y + b * k)
    if pose == "portrait":
        c.disc(*P(0, -4), 116 * k, f(hair)); c.rect(*P(-112, 0), 224 * k, 150 * k, f(hair), 40 * k)
        c.rect(*P(-34, 70), 68 * k, 90 * k, f(skin), 20 * k); c.disc(*P(0, 330), 210 * k, f(shirt), sy=.96); c.disc(*P(0, 10), 88 * k, f(skin), sy=1.14)
        if flat is None:
            c.poly(hair, P(-92, -14), P(-60, -84), P(20, -96), P(86, -46), P(92, 0), P(40, -48), P(-30, -44))
            for e in (-33, 33): c.disc(*P(e, 12), 13 * k, "#FFFFFF", sy=.7); c.disc(*P(e, 12), 7 * k, "#2A1B18"); c.line(hair, 6 * k, P(e - 15, -10), P(e + 14, -13))
            c.line("#A5473F", 5 * k, P(-24, 52), P(-9, 63), P(9, 63), P(24, 52)); c.disc(*P(-50, 40), 16 * k, "#FF7A6B", .28); c.disc(*P(50, 40), 16 * k, "#FF7A6B", .28); c.line("#000000", 4 * k, P(0, 18), P(-6, 38), P(3, 40), a=.15)
    else:
        J = dict(dance=((-14, 0, -52, 74, -40, 160), (14, 0, 66, 50, 118, 104), (-26, -96, -86, -140, -70, -214), (26, -96, 92, -84, 138, -140)),
                 box=((-16, 0, -48, 80, -62, 164), (16, 0, 50, 72, 78, 164), (-24, -92, -50, -40, 14, -66), (24, -92, 82, -92, 150, -104)),
                 stand=((-14, 0, -20, 84, -22, 168), (14, 0, 20, 84, 22, 168), (-28, -92, -52, -40, -50, 20), (28, -92, 52, -40, 50, 20)))[pose]
        for i, j in enumerate(J): c.line(f(trousers if i < 2 else skin), (34 if i < 2 else 22) * k, *[P(j[n], j[n + 1]) for n in (0, 2, 4)])
        c.line(f(shirt), 62 * k, P(0, -14), P(0, -84)); c.line(f(shirt), 30 * k, P(-26, -92), P(26, -92)); c.line(f(skin), 22 * k, P(0, -100), P(0, -124)); c.disc(*P(0, -146), 31 * k, f(skin), sy=1.12); 
        c.c.save(); c.c.arc(*P(0, -152), 34 * k, math.pi * .96, .1); c.c.close_path(); c.fill(f(hair)); c.c.restore()
        if pose == "box": c.disc(*P(154, -104), 24 * k, f("#E0232E")); c.disc(*P(22, -68), 24 * k, f("#E0232E"))
        for q in (J[0], J[1]): c.disc(*P(q[4] + 10, q[5] + 4), 20 * k, f("#F4F4F4"), sy=.6)
def people(name, bg, *who):
    c = C(); bg(c); m = C(); m.paint("#000000", "#000000")
    for w in who: figure(c, **w); figure(m, **w, flat="#FFFFFF")
    save(name, c, m)
def mountains(c):
    c.paint("#3B5BA9", "#F59E7A", "#FFE2B8"); c.glow(330, 190, 190, "#FFF3C9"); c.disc(330, 190, 34, "#FFFBE6")
    c.poly("#6D6FA5", (0, 330), (90, 190), (150, 250), (250, 120), (340, 240), (400, 180), (480, 280), (480, 480), (0, 480)); c.poly("#F4F1FF", (250, 120), (212, 170), (238, 162), (252, 186), (268, 160), (290, 174)); c.poly("#F4F1FF", (90, 190), (66, 226), (92, 216), (108, 210)); c.poly("#4C5590", (330, 480), (330, 260), (250, 120), (400, 310), (480, 330), (480, 480), a=.25)
    c.hills(345, 18, "#3E4B7E", 2); c.hills(390, 16, "#27365E", 5); c.hills(438, 10, "#152039", 7)
def sea(c):
    c.paint("#1C7FD6", "#8FD6FF", "#FFE9C7", y=270); c.glow(120, 210, 170, "#FFF6D0"); c.disc(120, 208, 28, "#FFFDF0"); c.rect(0, 250, S, 230, c.grad("#0E86C4", "#0A4F86", y=430)); r = random.Random(2)
    for i in range(90): y = 254 + i * 1.9; c.line("#CFF3FF", 1.2 + i * .02, (120 + r.uniform(-14 - i * .9, 14 + i * .9), y), (126 + r.uniform(-14 - i * .9, 20 + i), y), a=.65)
    c.poly("#FFFFFF", (330, 110), (330, 262), (412, 262)); c.poly("#FF5A4E", (322, 136), (322, 262), (262, 262)); c.poly("#6B3A20", (250, 270), (424, 270), (396, 298), (276, 298)); c.hills(420, 8, "#F2CF93", 3); c.hills(446, 5, "#E0B679", 4)
def city(c, night=True):
    c.paint("#070B26", "#2B1D5E", "#B33A7C", "#FF9A6B", y=400); r = random.Random(4); c.glow(370, 90, 110, "#FFF0D0", .5); c.disc(370, 90, 26, "#FFF4DE")
    for lay, (col, top) in enumerate((("#2A2560", 150), ("#161A44", 210), ("#0A0E2A", 280))):
        x = -10
        while x < S:
            w = r.randint(38, 72); t = top + r.randint(-20, 70); c.rect(x, t, w, S, col)
            for wy in range(t + 12, S - 60, 17):
                for wx in range(int(x) + 7, int(x + w) - 8, 13):
                    if r.random() < .5: c.rect(wx, wy, 6, 9, r.choice(("#FFD98A", "#FFB45E", "#8FE3FF")), a=.45 + lay * .25)
            x += w + 3
    c.rect(0, 440, S, 40, "#05060F")
    for i in range(12): c.glow(i * 44, 446, 26, ("#FF4E50", "#FFE9A8")[i % 2], .8)
def forest(c):
    c.paint("#F3F7D8", "#B9DDB2", "#5C9A6C"); c.glow(300, 60, 260, "#FFFBD2", .9)
    for lay, col in enumerate(("#9CC9A0", "#5B9B6B", "#2C6A43", "#123A24")):
        r = random.Random(lay + 9)
        for i in range(11 - lay * 2):
            x = i * S / (10 - lay * 2) + r.uniform(-16, 16); b = 330 + lay * 55; s = 50 + lay * 26
            for k in range(4): c.poly(col, (x - s * (.3 + k * .1), b - s * (1.6 - k * .45)), (x, b - s * (2.6 - k * .45)), (x + s * (.3 + k * .1), b - s * (1.6 - k * .45)))
            c.rect(x - 4, b - s * .3, 8, s * .5, "#3F2817")
    c.hills(448, 6, "#0D2A19", 3)
def flowers(c):
    c.paint("#BFE8FF", "#E8F7D8", "#6FB64F"); r = random.Random(8)
    for i in range(150): x = r.uniform(0, S); y = r.uniform(250, S); c.line(r.choice(("#3E8E3A", "#5BB04B", "#2F7432")), 3, (x, y + 60), (x + r.uniform(-14, 14), y - 10))
    for i in range(30):
        y = 190 + i * 9.5; x = r.uniform(10, 470); R = 9 + i * .95; col = r.choice(("#FF3F5E", "#FFB300", "#FF7AC0", "#A24BE0", "#FFFFFF", "#FF6A2B"))
        for k in range(8): a = k * math.pi / 4; c.disc(x + R * .72 * math.cos(a), y + R * .72 * math.sin(a), R * .46, col)
        c.disc(x, y, R * .4, "#FFD84A" if col != "#FFB300" else "#7A4316")
def food(c):
    c.paint("#6E4326", "#A06A3E", "#54311A")
    for i in range(9): c.line("#4A2A15", 2, (0, i * 56), (S, i * 56 + 8), a=.5)
    c.disc(246, 252, 196, "#000000", .25); c.disc(240, 240, 190, "#FBFBF8"); c.disc(240, 240, 152, "#EEF1EC"); r = random.Random(6); c.c.set_line_cap(1)
    for i in range(70): a = r.uniform(0, 7); c.c.set_line_width(9); c.c.set_source_rgba(*rgb(r.choice(("#F4B93E", "#EAA62B", "#FFD36B")))); c.c.arc(240 + 58 * math.cos(a), 240 + 58 * math.sin(a), r.uniform(20, 72), a, a + 2.2); c.c.stroke()
    for x, y in ((180, 190), (288, 180), (310, 270), (214, 306), (250, 236)): c.disc(x, y, 22, "#D8402A"); c.disc(x - 6, y - 7, 6, "#FFB59E")
    for x, y in ((230, 160), (330, 222), (170, 250), (270, 320)): c.poly("#2F9350", (x, y), (x + 28, y - 16), (x + 46, y + 2), (x + 20, y + 14))
def road(c):
    c.paint("#FF8B5E", "#FFD39B", "#FFF2D6", y=230); c.glow(240, 215, 150, "#FFFBE0"); c.disc(240, 212, 26, "#FFFFF2"); c.hills(222, 14, "#9C6B78", 4); c.hills(240, 5, "#C48E5C", 9)
    c.poly("#3A3C49", (222, 240), (258, 240), (450, 480), (30, 480)); 
    for i in range(7): y0 = 250 + i * i * 5.2; y1 = y0 + 5 + i * 4.4; c.poly("#FFE08A", (240 - .6 - i * .8, y0), (240 + .6 + i * .8, y0), (241 + i * 1.1, y1), (239 - i * 1.1, y1))
    for i in range(6): 
        t = 246 + i * i * 9; h = 14 + i * i * 4.4
        for d in (-1, 1): x = 240 + d * (30 + (t - 240) * 1.02); c.rect(x - 1.4 - i * .5, t - h, 3 + i, h, "#4B3626"); c.disc(x, t - h, h * .45, "#46763F")
def concert(c):
    c.paint("#080618", "#2A0F4E", "#0A0618")
    for i in range(6): x = 40 + i * 80; c.poly(("#FF3FA4", "#39C2FF", "#FFD34D")[i % 3], (x, 0), (x - 70 + i * 24, 330), (x + 10 + i * 24, 330), a=.22); c.glow(x, 6, 46, "#FFFFFF", .8)
    c.rect(60, 300, 360, 34, "#1D1038"); r = random.Random(5)
    for i in range(46): x = r.uniform(0, S); y = r.uniform(390, 470); c.disc(x, y, 19, "#05030D"); c.line("#05030D", 8, (x + 8, y), (x + r.uniform(-14, 22), y - r.uniform(30, 66)))
def party(c):
    c.paint("#30125E", "#8E2A8A", "#FF6F61"); r = random.Random(3)
    for i in range(16): c.glow(r.uniform(0, S), r.uniform(0, 300), r.uniform(20, 54), r.choice(("#FFD166", "#FF7AC8", "#7CE3FF")), .7)
    for i in range(3): c.line("#FFE8B0", 2, *[(x, 40 + i * 26 + 26 * math.sin(x / S * math.pi * (2 + i))) for x in range(0, S + 1, 16)])
    for i in range(5): x = 50 + i * 95; y = 130 + 40 * (i % 2); c.line("#FFFFFF", 1.5, (x, y + 40), (x + 6, 330), a=.6); c.disc(x, y, 36, ("#FF4D6D", "#FFD23F", "#3BCEAC", "#5AA9FF", "#FF8FD6")[i], sy=1.16); c.disc(x - 11, y - 14, 8, "#FFFFFF", .5)
def cafe(c):
    c.paint("#4A2C1E", "#7C4A2C", "#2C1810"); c.rect(40, 40, 170, 220, c.grad("#FFDDA6", "#F4A45E", y=260), 6); c.line("#3A2014", 8, (125, 40), (125, 260)); c.line("#3A2014", 8, (40, 150), (210, 150))
    for i in range(4): x = 270 + i * 58; c.line("#1C0F09", 2, (x, 0), (x, 70 + i % 2 * 24)); c.glow(x, 84 + i % 2 * 24, 60, "#FFC66B", .8); c.disc(x, 84 + i % 2 * 24, 12, "#FFF0C6")
    c.rect(0, 350, S, 130, "#5A3420"); c.rect(0, 350, S, 8, "#8E5836"); c.disc(170, 392, 66, "#F7F2EA", sy=.32); c.rect(120, 300, 100, 86, "#FFFFFF", 22); c.disc(170, 304, 48, "#4B2411", sy=.26); c.disc(170, 303, 20, "#E9C79B", sy=.3); c.c.set_line_width(10); c.c.set_source_rgba(1, 1, 1); c.c.arc(224, 336, 20, -1.4, 1.4); c.c.stroke(); c.disc(350, 402, 52, "#E7A94F", sy=.42); c.disc(350, 392, 42, "#C9782E", sy=.45)
def snowcabin(c):
    c.paint("#0E1D45", "#35548F", "#A9C4E8"); c.disc(90, 80, 24, "#FFF8E2"); c.glow(90, 80, 100, "#FFF8E2", .4); c.hills(300, 26, "#C5D8F2", 2); 
    for i, x in enumerate((40, 110, 400, 455)):
        b = 370 + i % 2 * 20
        for k in range(4): c.poly("#24505A", (x - 24 - k * 9, b - 120 + k * 34), (x, b - 176 + k * 34), (x + 24 + k * 9, b - 120 + k * 34)); c.poly("#FFFFFF", (x - 12 - k * 5, b - 148 + k * 34), (x, b - 176 + k * 34), (x + 12 + k * 5, b - 148 + k * 34))
    c.rect(180, 270, 160, 110, "#6A3B22"); [c.line("#4C2816", 2, (180, y), (340, y)) for y in range(284, 380, 14)]; c.poly("#F6FAFF", (156, 276), (260, 196), (364, 276), (352, 288), (260, 216), (168, 288)); c.glow(222, 320, 70, "#FFC451", .8); c.rect(204, 302, 36, 36, "#FFD978"); c.rect(284, 306, 32, 74, "#3A1F12"); c.hills(384, 8, "#EDF4FF", 6); c.hills(430, 6, "#FFFFFF", 8)
def balloonsky(c):
    c.paint("#4AA8F0", "#A8DCFF", "#FFEBD0"); 
    for x, y, s in ((90, 330, 1), (360, 380, 1.3), (250, 440, 1.6)): [c.disc(x + d * s, y + e * s, q * s, "#FFFFFF", .9) for d, e, q in ((-34, 6, 20), (0, -6, 30), (34, 6, 22), (0, 12, 22))]
    for x, y, k, a, b in ((150, 150, 1.1, "#FF5252", "#FFE066"), (340, 210, .8, "#7C4DFF", "#FF9EDB"), (255, 70, .5, "#00B894", "#FFFFFF")):
        for i in range(6): c.disc(x, y, 70 * k * math.cos(i * .29), (a, b)[i % 2], sy=1.12 / math.cos(i * .29) if i else 1.12)
        c.line("#5A3B22", 2, (x - 28 * k, y + 66 * k), (x - 11 * k, y + 106 * k)); c.line("#5A3B22", 2, (x + 28 * k, y + 66 * k), (x + 11 * k, y + 106 * k)); c.rect(x - 14 * k, y + 104 * k, 28 * k, 22 * k, "#8A5A2E", 3)
def night(c):
    c.paint("#04081E", "#0D1B46", "#2A3F78"); r = random.Random(5); [c.disc(r.uniform(0, S), r.uniform(0, 300), r.uniform(.6, 1.7), "#FFFFFF", r.uniform(.4, 1)) for i in range(130)]
    c.poly("#101B3C", (0, 340), (130, 230), (220, 310), (330, 220), (480, 330), (480, 480), (0, 480)); c.rect(0, 372, S, 108, c.grad("#1A2C5C", "#050A1E", y=480)); c.hills(446, 8, "#02040E", 4); c.poly("#FF9B3D", (330, 446), (356, 404), (384, 446)); c.glow(357, 430, 90, "#FF9B3D", .6)
def church(c):
    c.paint("#F7B267", "#F4845F", "#7B3F61"); c.glow(240, 170, 260, "#FFF1C4", .95); c.hills(340, 22, "#5A2D52", 3); c.hills(392, 14, "#33193A", 6); c.rect(233, 130, 15, 220, "#2A1230"); c.rect(188, 186, 105, 15, "#2A1230")
    r = random.Random(3); [c.line("#1C0B24", 2.5, (x, 480), (x + r.uniform(-8, 8), 430 + r.uniform(-18, 18))) for x in range(0, S, 7)]
def beach(c):
    c.paint("#3FB4E8", "#C9F0F7", "#FCE6BE", y=300); c.rect(0, 230, S, 90, c.grad("#1BA3C6", "#7FE0D8", y=320)); c.hills(318, 7, "#FFFFFF", 5); c.hills(328, 7, "#F5D7A0", 5); c.hills(420, 10, "#E9C283", 7)
    for i in range(6): c.line("#7B5230", 15 - i, (392 - i * 5, 420 - i * 40), (388 - i * 5, 384 - i * 40))
    for a in range(9): q = a * .55 - 2.9; c.c.set_line_width(13); c.c.set_source_rgba(*rgb(("#2F9E57", "#4CBF6E")[a % 2])); c.c.move_to(362, 186); c.c.curve_to(362 + 50 * math.cos(q), 186 + 50 * math.sin(q) - 26, 362 + 90 * math.cos(q), 186 + 90 * math.sin(q) - 8, 362 + 112 * math.cos(q), 200 + 90 * math.sin(q) + 34); c.c.stroke()
    c.poly("#FF5A5F", (90, 346), (150, 288), (212, 346)); c.poly("#FFFFFF", (132, 346), (150, 288), (170, 346)); c.line("#8A6B4A", 4, (151, 288), (151, 414))
def wedding(c):
    c.paint("#F6E7E4", "#FBD9D4", "#D9A7A0"); r = random.Random(3); c.glow(240, 180, 240, "#FFFFFF", .9)
    for i in range(70): a = math.pi + i / 69 * math.pi; x = 240 + 190 * math.cos(a) + r.uniform(-12, 12); y = 300 + 250 * math.sin(a) + r.uniform(-12, 12); c.disc(x, y, r.uniform(9, 20), r.choice(("#FFFFFF", "#F7B9C4", "#E98FA2", "#A9C9A0")))
    c.hills(410, 4, "#C2CFA8", 3)
def neonroom(c): c.paint("#120A2A", "#3A1366", "#0A1238"); c.glow(90, 240, 260, "#FF2EA6", .75); c.glow(400, 220, 260, "#1FC8FF", .75)
def studio(c): c.paint("#F2B8A0", "#E58B78"); c.glow(150, 120, 330, "#FFE6D0", .9)
SK = "#E0A07A", "#8D5A3B", "#F3C6A5", "#6B4028"
def main():
    OUT.mkdir(exist_ok=True)
    for f in (mountains, sea, city, forest, flowers, food, road, party, cafe, snowcabin, balloonsky, night, church, beach): c = C(); f(c); save(f.__name__, c)
    people("portrait", studio, dict(x=240, y=190, k=1, skin=SK[0], shirt="#2F6F8F", hair="#3A2018")); people("dancer", neonroom, dict(x=240, y=270, k=1.05, skin=SK[1], shirt="#FFC83D", hair="#160D0A", pose="dance"))
    people("boxer", lambda c: c.paint("#23262F", "#4A505E", "#15171D") and c.glow(240, 80, 300, "#CFE3FF", .5), dict(x=210, y=276, k=1.1, skin=SK[3], shirt="#F2F2F2", hair="#100907", pose="box", trousers="#C2182B"))
    people("concert", concert, dict(x=240, y=236, k=.62, skin=SK[2], shirt="#F03A5F", hair="#241210", pose="dance")); people("couple", wedding, dict(x=195, y=250, k=.98, skin=SK[2], shirt="#1E2433", hair="#2A1A12", pose="stand", trousers="#1E2433"), dict(x=285, y=258, k=.94, skin=SK[0], shirt="#FFFFFF", hair="#5B3420", pose="stand", trousers="#FFFFFF"))
    people("night_portrait", lambda c: city(c), dict(x=240, y=210, k=.95, skin=SK[1], shirt="#C73E6B", hair="#120A08"))
main()
