"""Which photo lies under which preview. All previews share the photos in assets/preview_photos (scripts/build_preview_thumbnails.py)."""
import itertools
import cv2, numpy as np
from styles import PHOTOS, uses

POOL = {f: sorted(p.stem for p in PHOTOS.glob(f"{f}_*.webp")) for f in ("alpine_peaks", "coastal_towers", "dusk_skylines", "studio_portraits")}
PEOPLE = POOL["studio_portraits"]


def is_body(e): return "body" in e["opt"] or uses(e, "person")


def turns(*lists):
    """One from each list in turn, until all are used."""
    return [x for row in itertools.zip_longest(*lists) for x in row if x]


def under(kind, entries):
    """The photo for each filter or effect by its id. Body effects need a person with a mask: without portraits they are left out,
    and the picture that was there before stays."""
    if kind == "filters":
        pool = turns(PEOPLE or POOL["coastal_towers"], POOL["alpine_peaks"]); return {e["id"]: pool[i % len(pool)] for i, e in enumerate(entries)}
    out = {}; pool = turns(POOL["coastal_towers"], POOL["dusk_skylines"]); n = 0
    for e in entries:
        if is_body(e):
            if PEOPLE: out[e["id"]] = PEOPLE[len(out) % len(PEOPLE)]
        else: out[e["id"]] = pool[n % len(pool)]; n += 1
    return out


def pairs():
    """Two photos for a transition that differ clearly in lightness and colour. Mountains go with the evening, towers with people."""
    def look(n): return cv2.cvtColor(cv2.resize(cv2.imread(str(PHOTOS / f"{n}.webp")), (8, 8), interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2LAB).astype("f4").reshape(-1, 3)
    looks = {n: look(n) for v in POOL.values() for n in v}
    far = lambda a, b: float(np.abs(looks[a] - looks[b]).mean(0) @ (1, 1.5, 1.5))
    left = [(a, b) for a in POOL["alpine_peaks"] for b in POOL["dusk_skylines"]]
    right = [(a, b) for a in POOL["coastal_towers"] for b in PEOPLE or POOL["dusk_skylines"] + POOL["alpine_peaks"]]
    left, right = ([p for p in sorted(q, key=lambda p: -far(*p)) if far(*p) > 30][:8] for q in (left, right)); all_ = turns(left, right)
    # Every other one begins with the dark side.
    return [(b, a) if i % 2 else (a, b) for i, (a, b) in enumerate(all_)]
