"""Draws the sample pictures that fill the moving previews of the templates. Cutvex's own drawings, free to use. Needs cairocffi and pillow."""
import math, pathlib, random
import cairocffi as cairo
from PIL import Image, ImageFilter
OUT = pathlib.Path(__file__).resolve().parent.parent / "mobile/assets/samples"
W, H = 600, 800
def rgb(h, a=1): return [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)] + [a]
def sky(c, *stops):
    g = cairo.LinearGradient(0, 0, 0, H)
    for i, s in enumerate(stops): g.add_color_stop_rgba(i / (len(stops) - 1), *rgb(s))
    c.set_source(g); c.paint()
def disc(c, x, y, r, col, a=1): c.set_source_rgba(*rgb(col, a)); c.arc(x, y, r, 0, 7); c.fill()
def hills(c, y, h, col, seed, step=60):
    r = random.Random(seed); c.set_source_rgba(*rgb(col)); c.move_to(0, H); c.line_to(0, y); x, py = 0, y
    while x < W:
        ny = y + r.uniform(-h, h); c.curve_to(x + step / 2, py, x + step / 2, ny, x + step, ny); x += step; py = ny
    c.line_to(W, H); c.close_path(); c.fill()
def poly(c, col, *p): c.set_source_rgba(*rgb(col)); c.move_to(*p[0]); [c.line_to(*q) for q in p[1:]]; c.close_path(); c.fill()
def rect(c, x, y, w, h, col, r=0, a=1):
    c.set_source_rgba(*rgb(col, a))
    if r: c.new_sub_path(); [c.arc(px, py, r, s, s + math.pi / 2) for px, py, s in ((x + w - r, y + r, -math.pi / 2), (x + w - r, y + h - r, 0), (x + r, y + h - r, math.pi / 2), (x + r, y + r, math.pi))]; c.close_path()
    else: c.rectangle(x, y, w, h)
    c.fill()
def mountains(c):
    sky(c, "#FF9E7A", "#FFD3A5", "#FFF1DC"); disc(c, 410, 300, 70, "#FFF6D8")
    poly(c, "#7C6A9C", (0, 520), (150, 300), (270, 440), (400, 250), (600, 480), (600, 800), (0, 800)); poly(c, "#FFFFFF", (150, 300), (118, 348), (150, 340), (178, 334)); poly(c, "#FFFFFF", (400, 250), (352, 320), (400, 305), (440, 312))
    hills(c, 560, 30, "#4F5D8C", 1); hills(c, 660, 25, "#2F3E63", 2)
def sea(c):
    sky(c, "#38B6FF", "#A9E4FF", "#FFF3D6"); disc(c, 160, 190, 60, "#FFF4B8"); rect(c, 0, 430, W, 190, "#1787C9")
    for i in range(9): rect(c, (i * 137) % 520, 450 + i * 18, 90, 4, "#8FD8FF", 2)
    poly(c, "#FFFFFF", (400, 300), (400, 430), (490, 430)); poly(c, "#FF6B6B", (392, 320), (392, 430), (330, 430)); poly(c, "#7A4B2A", (320, 440), (500, 440), (470, 475), (345, 475)); hills(c, 640, 12, "#F4D8A0", 3)
def city(c):
    sky(c, "#0B1033", "#3B1F62", "#C2447A"); r = random.Random(4); disc(c, 460, 150, 44, "#FFE9C9")
    for x in range(0, W, 75):
        t = r.randint(260, 480); rect(c, x, t, 70, H - t, r.choice(("#141B45", "#1C2457", "#0F1537")))
        for wy in range(t + 18, H, 34):
            for wx in range(x + 10, x + 62, 20):
                if r.random() < .55: rect(c, wx, wy, 10, 16, r.choice(("#FFD56B", "#FF9AA2", "#8BE9FD")))
def forest(c):
    sky(c, "#CDEBC5", "#EAF7DF", "#A9D7A0")
    for lay, col in enumerate(("#8CC08A", "#4F8F5B", "#24563A")):
        r = random.Random(lay + 9)
        for i in range(9 - lay):
            x = i * W / (8 - lay) + r.uniform(-20, 20); b = 560 + lay * 95; s = 90 + lay * 38
            for k in range(3): poly(c, col, (x - s * (.35 + k * .13), b - s * (1.5 - k * .6)), (x, b - s * (2.4 - k * .6)), (x + s * (.35 + k * .13), b - s * (1.5 - k * .6)))
            rect(c, x - 6, b - s * .35, 12, s * .6, "#5B3A24")
    rect(c, 0, 730, W, 70, "#1B4029")
def person(c, bg, shirt, skin, hair, long=False):
    sky(c, *bg); disc(c, 300, 330, 230, "#FFFFFF", .16)
    if long: rect(c, 195, 235, 210, 300, hair, 90)
    rect(c, 262, 420, 76, 110, skin, 20); rect(c, 130, 505, 340, 330, shirt, 95); disc(c, 300, 340, 98, skin)
    c.set_source_rgba(*rgb(hair)); c.arc(300, 318, 106, math.pi, 0); c.curve_to(400, 270, 330, 262, 300, 268); c.curve_to(250, 262, 210, 290, 194, 318); c.fill()
    disc(c, 266, 350, 9, "#2A2230"); disc(c, 334, 350, 9, "#2A2230"); c.set_source_rgba(*rgb("#B2433F")); c.set_line_width(6); c.arc(300, 376, 30, .35, math.pi - .35); c.stroke()
def food(c):
    sky(c, "#F7E7CE", "#EBCFA3"); disc(c, 306, 436, 236, "#8A5A34", .25); disc(c, 300, 420, 232, "#FFFFFF"); disc(c, 300, 420, 190, "#E8F3EC"); r = random.Random(6)
    c.set_line_width(13); c.set_line_cap(1)
    for i in range(46):
        a = r.uniform(0, 7); c.set_source_rgba(*rgb(r.choice(("#F6C453", "#F2B134", "#FFD873")))); c.arc(300 + 70 * math.cos(a), 420 + 70 * math.sin(a), r.uniform(30, 88), a, a + 2.2); c.stroke()
    for x, y in ((230, 370), (350, 350), (380, 460), (270, 490), (320, 420)): disc(c, x, y, 25, "#E4572E"); disc(c, x - 7, y - 7, 6, "#FFB59E")
    for x, y in ((290, 340), (400, 400), (230, 440), (340, 510)): poly(c, "#3C9D5B", (x, y), (x + 34, y - 16), (x + 52, y + 4), (x + 22, y + 16))
def room(c):
    sky(c, "#EFE6DA", "#E2D3BF"); rect(c, 0, 600, W, 200, "#B98B5E"); rect(c, 330, 130, 200, 260, "#FFFFFF"); rect(c, 342, 142, 84, 236, "#9BD3F0"); rect(c, 434, 142, 84, 236, "#9BD3F0")
    rect(c, 70, 440, 330, 170, "#3E7C76", 34); rect(c, 95, 395, 280, 110, "#4C938C", 30); rect(c, 120, 440, 90, 70, "#F2C14E", 14); rect(c, 90, 160, 160, 120, "#D9694A"); disc(c, 170, 220, 34, "#F7E3C8")
    rect(c, 470, 470, 60, 140, "#D98E5F", 12); [poly(c, "#2F7D4F", (500, 480), (500 + dx, 360 + abs(dx) // 2), (510 + dx // 3, 470)) for dx in (-80, -40, 0, 45, 85)]
def balloon(c):
    sky(c, "#6BC5F8", "#C9ECFF", "#FFE9CF"); hills(c, 620, 40, "#E0A26B", 8); hills(c, 700, 20, "#C67B4B", 5)
    for x, y, s, cols in ((330, 290, 1.0, ("#EF476F", "#FFD166", "#06D6A0")), (130, 440, .45, ("#7B61FF", "#FFFFFF", "#7B61FF")), (500, 480, .35, ("#FF8C42", "#FFF1D0", "#FF8C42"))):
        for i, col in enumerate((cols[0], cols[1], cols[2], cols[1], cols[0])):
            c.save(); c.translate(x, y); c.scale(s * (1 - i * .22), s); c.set_source_rgba(*rgb(col)); c.arc(0, 0, 130, 0, 7); c.fill(); c.restore()
        poly(c, cols[0], (x - 60 * s, y + 112 * s), (x + 60 * s, y + 112 * s), (x + 20 * s, y + 175 * s), (x - 20 * s, y + 175 * s)); rect(c, x - 24 * s, y + 195 * s, 48 * s, 38 * s, "#8A5A34", 6 * s)
DRAW = [mountains, lambda c: person(c, ("#FFB88C", "#DE6262"), "#2D6A9F", "#F1C3A0", "#4A2C2A"), sea, food, city, lambda c: person(c, ("#A1C4FD", "#C2E9FB"), "#F2C14E", "#8D5A3B", "#1E1512", True), balloon, room, forest]
OUT.mkdir(parents=True, exist_ok=True)
for n, d in enumerate(DRAW):
    s = cairo.ImageSurface(cairo.FORMAT_RGB24, W, H); c = cairo.Context(s); d(c); s.flush()
    Image.frombuffer("RGB", (W, H), bytes(s.get_data()), "raw", "BGRX", s.get_stride(), 1).save(OUT / f"{n}.jpg", quality=84)
sheet = Image.new("RGB", (len(DRAW) * 154, 200)); [sheet.paste(Image.open(OUT / f"{n}.jpg").resize((150, 200)), (n * 154, 0)) for n in range(len(DRAW))]; sheet.save("/tmp/w/samples.jpg")
