"""Makes every Cutvex logo from one picture: app icon (old, adaptive and one-colour), Android splash, splash screen and home logo.

    python3 tools/make_icon.py                 uses tools/cutvex_app_icon.png, the only Cutvex logo
    python3 tools/make_icon.py my_logo.png     uses another square picture with a white sign on a coloured ground
Needs pillow and numpy."""
import pathlib, sys
import numpy as np
from PIL import Image, ImageChops, ImageDraw
M = pathlib.Path(__file__).resolve().parent.parent / "mobile"
RES = M / "android/app/src/main/res"
N = 1024
OURS = pathlib.Path(__file__).resolve().parent / "cutvex_app_icon.png"


def save(im, path, size):
    path.parent.mkdir(parents=True, exist_ok=True); im.resize((size, size), Image.LANCZOS).save(path)


full = Image.open(sys.argv[1] if len(sys.argv) > 1 else OURS).convert("RGB")
side = min(full.size); full = full.crop(((full.width - side) // 2, (full.height - side) // 2, (full.width + side) // 2, (full.height + side) // 2)).resize((N, N), Image.LANCZOS)
face = full.convert("RGBA")
# Phones cut an adaptive icon to a circle or a rounded square of 72 parts out of 108. The picture fills exactly those,
# and its edges are drawn on outwards, because some launchers move the icon a little.
inner = np.asarray(full.resize((N * 72 // 108,) * 2, Image.LANCZOS)); pad = N - inner.shape[0]
top = Image.fromarray(np.pad(inner, ((pad // 2, pad - pad // 2),) * 2 + ((0, 0),), mode="edge")).convert("RGBA")
ground = top
# The one-colour icon of Android 13 is the white sign alone.
white = np.asarray(top.convert("RGB")).min(axis=2).astype(int)
mono = Image.new("RGBA", (N, N), (255, 255, 255, 0)); mono.putalpha(Image.fromarray(np.clip((white - 140) * 255 // 110, 0, 255).astype("uint8")))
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
print("all logos made")
