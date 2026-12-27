"""Turns the photos in assets/raw_preview_photos into everything the previews need, then draws all previews anew.

    python3 scripts/build_preview_thumbnails.py            the pictures and all previews (some minutes)
    python3 scripts/build_preview_thumbnails.py --photos   only the pictures

From each photo come a square of 640 (under the effects, transitions and filters), a cover of 540x960 (templates) and a tile
of 240 (behind small cards in the app). Portraits also get a mask of the person. Running it twice gives the same files."""
import pathlib, subprocess, sys
import cv2, numpy as np
from PIL import Image
ROOT = pathlib.Path(__file__).resolve().parent.parent
RAW, SQUARES, COVERS, TILES = ROOT / "assets/raw_preview_photos", ROOT / "assets/preview_photos", ROOT / "mobile/assets/samples", ROOT / "mobile/assets/photos"
FOLDERS = ("alpine_peaks", "coastal_towers", "dusk_skylines", "studio_portraits")
BRIGHT = dict(alpine_peaks=150, coastal_towers=135, dusk_skylines=72, studio_portraits=128)   # how light a folder is meant to be


def crop(im, w, h, across=.5):
    """The largest piece of this shape: in the middle, a little higher, so that heads, peaks and towers stay whole."""
    H, W = im.shape[:2]; k = min(W / w, H / h); cw, ch = int(w * k), int(h * k); x = int((W - cw) * across); y = int((H - ch) * .32)
    return cv2.resize(im[y:y + ch, x:x + cw], (w, h), interpolation=cv2.INTER_AREA if k > 1 else cv2.INTER_CUBIC)


def tone(im, folder):
    """Colours that belong together: a third of the way to the lightness of the folder and to neutral grey, then a little more local contrast."""
    lab = cv2.cvtColor(im, cv2.COLOR_BGR2LAB).astype("f4"); lab[..., 0] += (BRIGHT[folder] - lab[..., 0].mean()) * .33
    if folder != "dusk_skylines": lab[..., 1:] -= (lab[..., 1:].mean((0, 1)) - 128) * .2
    im = cv2.cvtColor(np.clip(lab, 0, 255).astype("u1"), cv2.COLOR_LAB2BGR); soft = cv2.GaussianBlur(im, (0, 0), max(im.shape[:2]) / 60)
    return cv2.addWeighted(im, 1.18, soft, -.18, 0)


def person(im):
    """Where the person is, found by a small model (tools/models); the edge then follows the colours of the photo."""
    try: from ai_edge_litert.interpreter import Interpreter
    except ImportError: raise SystemExit("Portraits need a mask: pip install ai-edge-litert, or put name.who.png beside the photo")
    net = Interpreter(str(ROOT / "tools/models/selfie_segmentation.tflite")); net.allocate_tensors(); a, b = net.get_input_details()[0]["index"], net.get_output_details()[0]["index"]
    net.set_tensor(a, (cv2.resize(im, (256, 256), interpolation=cv2.INTER_AREA)[..., ::-1] / 255).astype("f4")[None]); net.invoke(); m = net.get_tensor(b)[0][..., -1]
    H, W = im.shape[:2]; k = 640 / max(H, W); w, h = int(W * k), int(H * k); m = cv2.resize(m, (w, h)); small = cv2.resize(im, (w, h), interpolation=cv2.INTER_AREA)
    sure = cv2.erode((m > .6).astype("u1"), np.ones((13, 13))); maybe = cv2.dilate((m > .4).astype("u1"), np.ones((13, 13)))
    g = np.where(sure > 0, cv2.GC_FGD, np.where(maybe > 0, np.where(m > .5, cv2.GC_PR_FGD, cv2.GC_PR_BGD), cv2.GC_BGD)).astype("u1")
    if sure.any() and not maybe.all(): cv2.grabCut(small, g, None, np.zeros((1, 65)), np.zeros((1, 65)), 3, cv2.GC_INIT_WITH_MASK)
    out = ((g == cv2.GC_FGD) | (g == cv2.GC_PR_FGD)).astype("f4")
    n, parts, stats, _ = cv2.connectedComponentsWithStats((out > 0).astype("u1"))
    if n > 1: out *= parts == 1 + stats[1:, cv2.CC_STAT_AREA].argmax()   # loose bits are not the person
    return cv2.resize((cv2.GaussianBlur(out, (0, 0), 1.4) * 255).astype("u1"), (W, H))


def save(im, f, limit=None):
    """Writes only what has changed, so that a second run leaves everything as it is."""
    import io
    for q in (84, 78, 72, 66, 60):
        b = io.BytesIO(); Image.fromarray(im[..., ::-1] if im.ndim == 3 else im).save(b, "WEBP", quality=q, method=6)
        if limit is None or b.tell() <= limit: break
    f.parent.mkdir(parents=True, exist_ok=True)
    if not f.exists() or f.read_bytes() != b.getvalue(): f.write_bytes(b.getvalue()); print("made", f.relative_to(ROOT), b.tell() // 1024, "KB")


def main():
    made = set(); count = {}
    for folder in FOLDERS:
        files = sorted(f for f in (RAW / folder).glob("*") if f.suffix.lower() in (".jpg", ".jpeg", ".png", ".webp") and ".who." not in f.name); count[folder] = len(files)
        for f in files:
            im = cv2.imread(str(f)); name = f"{folder}_{f.stem}"
            if im is None or min(im.shape[:2]) < 480: raise SystemExit(f"{f} cannot be read or is smaller than 480 pixels")
            H, W = im.shape[:2]; mask = None
            if folder == "studio_portraits":
                own = f.with_name(f.stem + ".who.png"); mask = cv2.imread(str(own), 0) if own.exists() else person(im)
                if mask.shape != (H, W): mask = cv2.resize(mask, (W, H))
            for to, w, h, limit in ((SQUARES, 640, 640, None), (COVERS, 540, 960, None), (TILES, 240, 240, 25000)):
                out = to / f"{name}.webp"; save(tone(crop(im, w, h), folder), out, limit); made.add(out)
                if mask is not None and to == SQUARES:
                    m = out.with_suffix(".who.png"); cv2.imwrite(str(m), crop(mask, w, h)); made.add(m)
    for d in (SQUARES, COVERS, TILES):
        for f in d.rglob("*"):
            if f.is_file() and f not in made and f.suffix in (".webp", ".png", ".jpg"): f.unlink(); print("removed", f.relative_to(ROOT))
    names = sorted(f.stem for f in made if f.parent == TILES)
    # For the templates light and dark, land and sea take turns.
    rows = [[n for n in names if n.startswith(f)] for f in ("alpine_peaks", "studio_portraits", "coastal_towers", "dusk_skylines")]; covers = []
    while any(rows): covers += [r.pop(0) for r in rows if r]
    dart = "// Written by scripts/build_preview_thumbnails.py: the photos behind small cards.\nconst kPhotos = [\n" + "".join(f"  'assets/photos/{n}.webp',\n" for n in covers) + "];\n\n/// Tall ones for the previews of the templates, in assets/samples.\nconst kCovers = [\n" + "".join(f"  '{n}',\n" for n in covers) + "];\n"
    (ROOT / "mobile/lib/core/photos.g.dart").write_text(dart); print("photos:", count)
    if "--photos" not in sys.argv: subprocess.run([sys.executable, str(ROOT / "tools/make_styles.py")], check=True)


main()
