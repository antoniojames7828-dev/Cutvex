"""Draws the moving preview of every effect, transition and filter with the app's own shaders (assets/styles/...),
and writes the lists for the app (styles.g.dart) and the engine (styles.g.hpp). Run after changing a style. [ids ...] draws only those."""
import sys
from fx import *
from preview_photos import under, pairs
FRAMES, SIDE = 12, 136; OUT = ROOT / "mobile/assets/styles"; only = set(sys.argv[1:])
POPULAR = dict(effects="glow zoomPunch lensFlare fireworks neonOutline filmBurn heavenlyLight goldDust shake vhs snow auraFlame polaroid confettiDrop bloom rgbDrift floatingHearts infiniteZoom starryNight curtainOpen spotlight clones rainOnGlass outlineGlow".split(),
    transitions="dissolve zoom whipPan flash spin glitch slide blur pageFold inkBleed heartZoom filmRoll cubeTurn photoCard burn waveWash".split(),
    filters="cinema goldenHour tealOrange silk clearDay vivid mono seventies moonlit deepBlue meadow champagne candleEve punchy".split())
NEW = dict(effects="angelWings electricBody stickerCut openSky prayerCandles dovesOfPeace newYearCountdown snowGlobe pageCurl polarPlanet liquidGlass auroraLights galaxySpiral laserShow typewriterPrint floralFrame butterflies slidingDoors tvOff lightTrail speedLines halloweenBats fireworksText cubeSpin".split(),
    transitions="puzzle tornApart brushStroke fingerSwipe smokeBomb honeyDrip ringTurn honeycomb foldAccordion bookOpen splashDrops liquidMerge mosaicBlur sparkleWipe polaroidFlash confettiPop".split(),
    filters="romance western sciFi thriller indie expired redFilter goldRush sugarSnow tokyo turquoise violetDusk autumn porcelain".split())
lists = {k: entries(k + ".txt") for k in ("effects", "transitions", "filters")}
def keep(kind, id, frames):
    if only and id not in only: return
    (OUT / kind).mkdir(parents=True, exist_ok=True); Image.fromarray(np.hstack(frames).astype("u1")).save(OUT / kind / f"{id}.webp", quality=62, method=6)
UNDER = {k: under(k, lists[k]) for k in ("effects", "filters")}; PAIR = pairs()
def drift(e, prog):
    """For effects that do not move by themselves the picture under them moves."""
    bg = UNDER["effects"].get(e["id"]) or e["opt"].get("bg", "portrait"); out = []
    for i in range(FRAMES):
        a = 2 * np.pi * i / FRAMES; big, who = load(bg, SIDE + 24, SIDE + 24); x, y = int(12 + 11 * np.sin(a)), int(12 + 7 * np.cos(a)); im, w = big[y:y + SIDE, x:x + SIDE], who[y:y + SIDE, x:x + SIDE]
        t = dict(image=tex(im), soft=tex(small(im)), who=tex(w), words=tex(lettering(e["opt"].get("words", " "), float(e["opt"].get("cell", 4)))))
        out.append(prog.draw(SIDE, SIDE, t, clock=.9 + i * .1, dur=2.6, power=1., speed=1., size=1., aspect=1., texel=(1 / SIDE, 1 / SIDE), tint=colour(e["opt"].get("tint", "#FFFFFF")))); [q.release() for q in t.values()]
    return out
for e in lists["effects"]:
    if only and e["id"] not in only: continue
    p = Prog(effect_code(e)); L = float(e["opt"].get("len", 2.4))
    keep("effects", e["id"], drift(e, p) if "still" in e["opt"] else effect_frames(e, SIDE, SIDE, [L * (i + .5) / FRAMES for i in range(FRAMES)], L, bg=UNDER["effects"].get(e["id"]), prog=p)[1]); p.free()
for i, e in enumerate(lists["transitions"]):
    if not only or e["id"] in only: keep("transitions", e["id"], transition_frames(e, SIDE, SIDE, [k / (FRAMES - 1) for k in range(FRAMES)], pair=PAIR[i % len(PAIR)])[2])
for e in lists["filters"]: keep("filters", e["id"], [filtered(e, 240, 240, UNDER["filters"][e["id"]])[1]])

q = lambda s: s.replace("\\", "\\\\").replace("'", "\\'")
def row(kind, e):
    o = e["opt"]; bits = [f"'{e['id']}'", f"'{q(e['title'])}'", f"'{e['cat']}'"]
    if kind == "effects":
        if uses(e, "secs") or uses(e, "opens") or uses(e, "shuts"): bits.append("speed: true")
        if uses(e, "size"): bits.append("size: true")
        if uses(e, "tint"): bits.append(f"tint: '{o.get('tint', '#FFFFFF')}'")
        if "words" in o: bits.append(f"words: '{q(o['words'])}'")
        if "body" in o or uses(e, "person"): bits.append("body: true")
        if "len" in o: bits.append(f"seconds: {o['len']}")
        elif e["cat"].startswith("Openings"): bits.append("seconds: 3")
    if e["id"] in POPULAR[kind]: bits.append("popular: true")
    if e["id"] in NEW[kind]: bits.append("fresh: true")
    return f"  StyleInfo({', '.join(bits)}),"
for kind in lists:
    ids = {e["id"] for e in lists[kind]}; assert set(POPULAR[kind]) <= ids and set(NEW[kind]) <= ids, kind
(ROOT / "mobile/lib/core/styles.g.dart").write_text("""// Written by tools/make_styles.py from the lists in assets/shaders. Change those, not this file.

/// One effect, transition or filter and what can be changed on it.
class StyleInfo {
  final String id, name, group;
  final bool speed, size, body, popular, fresh;

  /// Its colour and its words, when those can be changed.
  final String? tint, words;

  /// How long a block with it is at first.
  final double seconds;
  const StyleInfo(this.id, this.name, this.group,
      {this.speed = false, this.size = false, this.body = false, this.popular = false, this.fresh = false, this.tint, this.words, this.seconds = 3});
}

""" + "\n".join(f"const {n} = <StyleInfo>[\n" + "\n".join(row(k, e) for e in lists[k]) + "\n];\n" for k, n in (("effects", "kEffects"), ("transitions", "kTransitions"), ("filters", "kFilters"))))
(ROOT / "engine/src/styles.g.hpp").write_text("// Written by tools/make_styles.py from the list in assets/shaders/transitions.txt.\n#pragma once\n#include <string>\n#include <vector>\ninline const std::vector<std::string> kTransitions{\n    " + ", ".join(f'"{e["id"]}"' for e in lists["transitions"]) + "};\n")
print({k: len(v) for k, v in lists.items()})
