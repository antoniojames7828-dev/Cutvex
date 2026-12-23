"""Puts the phone test's screenshots on one sheet and prints it as text for the build log."""
import base64, glob, io, sys
from PIL import Image

files = sorted(glob.glob(f"{sys.argv[1]}/[0-9]*.png"))
for part in range(0, len(files), 6):
    tiles = [Image.open(f).convert("RGB") for f in files[part:part + 6]]
    tiles = [t.resize((400, t.height * 400 // t.width)) for t in tiles]
    sheet = Image.new("RGB", (410 * len(tiles), max(t.height for t in tiles)), "#777")
    for i, t in enumerate(tiles):
        sheet.paste(t, (i * 410, 0))
    b = io.BytesIO()
    sheet.save(b, "JPEG", quality=72)
    print(f"SHEET {part // 6} {base64.b64encode(b.getvalue()).decode()}")
try:
    b = io.BytesIO()
    Image.open(f"{sys.argv[1]}/export-frames.png").convert("RGB").save(b, "JPEG", quality=75)
    print(f"SHEET export {base64.b64encode(b.getvalue()).decode()}")
except FileNotFoundError:
    pass
