"""Makes every Cutvex logo from one picture: app icon (old, adaptive and one-colour), Android splash, splash screen and home logo.

    python3 tools/make_icon.py my_logo.png     use a square picture of at least 512 x 512
    python3 tools/make_icon.py                 use the built-in Cutvex mark
Needs pillow; the built-in mark also needs cairocffi."""
import math, pathlib, sys
from PIL import Image, ImageChops, ImageDraw
M = pathlib.Path(__file__).resolve().parent.parent / "mobile"
RES = M / "android/app/src/main/res"
N = 1024


def mark(back, front):
    """An open C, cut at an angle, with a play triangle in its middle."""
    import cairocffi as cairo
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, N, N); c = cairo.Context(s)
    if back:
        g = cairo.LinearGradient(0, 0, N, N)
        for at, col in ((0, (79, 140, 255)), (.5, (139, 92, 255)), (1, (255, 77, 141))): g.add_color_stop_rgb(at, *(v / 255 for v in col))
        c.set_source(g); c.paint()
    if front:
        k = 1.0 if back else 66 / 72   # inside the circle that every phone shows
        c.translate(N / 2, N / 2); c.scale(k, k)
        c.set_source_rgb(1, 1, 1); c.set_line_width(112)
        c.arc(-14, 0, 262, math.radians(42), math.radians(318)); c.stroke()
        c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_width(46)
        c.move_to(-72, -100); c.line_to(104, 0); c.line_to(-72, 100); c.close_path(); c.fill_preserve(); c.stroke()
    return Image.frombuffer("RGBA", (N, N), bytes(s.get_data()), "raw", "BGRa", 0, 1).copy()


def save(im, path, size):
    path.parent.mkdir(parents=True, exist_ok=True); im.resize((size, size), Image.LANCZOS).save(path)


if len(sys.argv) > 1:
    full = Image.open(sys.argv[1]).convert("RGBA")
    side = max(full.size); sq = Image.new("RGBA", (side, side)); sq.paste(full, ((side - full.width) // 2, (side - full.height) // 2)); full = sq.resize((N, N), Image.LANCZOS)
    edge = [full.getpixel(p) for p in ((N // 2, 8), (N // 2, N - 9), (8, N // 2), (N - 9, N // 2))]
    solid = [p for p in edge if p[3] > 200]
    colour = tuple(sum(p[i] for p in solid) // len(solid) for i in range(3)) if solid else (11, 11, 16)
    ground = Image.new("RGBA", (N, N), colour + (255,))
    # Phones cut the icon to a circle or a rounded square: the logo fills the part that always stays.
    inner = full.resize((N * 72 // 108,) * 2, Image.LANCZOS); top = Image.new("RGBA", (N, N)); top.paste(inner, ((N - inner.width) // 2,) * 2)
    grey = top.convert("L"); away = ImageChops.difference(grey, Image.new("L", (N, N), Image.new("RGB", (1, 1), colour).convert("L").getpixel((0, 0))))
    mono = Image.new("RGBA", (N, N), (255, 255, 255, 0)); mono.putalpha(ImageChops.multiply(away.point(lambda v: min(255, v * 3)), top.getchannel("A")))
    face = Image.alpha_composite(ground, full)
else:
    face = mark(True, True); ground = mark(True, False)
    front = mark(False, True); inner = front.resize((N * 72 // 108,) * 2, Image.LANCZOS)
    top = Image.new("RGBA", (N, N)); top.paste(inner, ((N - inner.width) // 2,) * 2); mono = top
corner = Image.new("L", (N, N)); ImageDraw.Draw(corner).rounded_rectangle((0, 0, N - 1, N - 1), int(N * .24), fill=255)
rounded = face.copy(); rounded.putalpha(ImageChops.multiply(corner, face.getchannel("A")))
save(rounded, M / "assets/brand/logo.png", 512)
for name, k in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)):
    d = RES / f"mipmap-{name}"
    save(rounded, d / "ic_launcher.png", int(48 * k))
    save(ground, d / "ic_launcher_background.png", int(108 * k)); save(top, d / "ic_launcher_foreground.png", int(108 * k)); save(mono, d / "ic_launcher_one_colour.png", int(108 * k))
    save(rounded, RES / f"drawable-{name}" / "splash_logo.png", int(104 * k))
(RES / "mipmap-anydpi-v26").mkdir(exist_ok=True)
(RES / "mipmap-anydpi-v26/ic_launcher.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_one_colour" />
</adaptive-icon>
""")
for d in ("drawable", "drawable-v21"):
    (RES / d / "launch_background.xml").write_text("""<?xml version="1.0" encoding="utf-8"?>
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item><color android:color="#0B0B10" /></item>
    <item><bitmap android:gravity="center" android:src="@drawable/splash_logo" /></item>
</layer-list>
""")
if "--sheet" in sys.argv[-1:]: pass
print("all logos made")
