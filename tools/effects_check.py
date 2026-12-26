"""Checks every effect: strict shader compiler, not black, clearly visible, moving, unlike every other effect, not too slow. Draws sheets to look at.
effects_check.py [sheet folder] [first id ...]"""
import sys, time, numpy as np, cv2
from fx import *
from concurrent.futures import ThreadPoolExecutor
E = entries("effects.txt"); only = sys.argv[2:]; bad = []; N = 8
# Pairs that measure alike on this one picture (both darken the edges, or both fade) and were compared by eye: they are different.
SEEN = {frozenset(x.split()) for x in ("super8 tunnelBlur", "blackFrame oldTv", "fadeInOut flicker", "newsprint oldFilm", "roundedFrame oldTv", "tunnelBlur slowCinema", "colorSplash fadeToMono", "colourOnlyYou colorSplash", "roundedFrame whiteFrame", "rainOnGlass softBlur", "frostEdges tornPaper")}
if only: E = [e for e in E if e["id"] in only]
ids = [e["id"] for e in E]; assert len(set(ids)) == len(ids) and len({e["title"] for e in E}) == len(E), "a name is used twice"
with ThreadPoolExecutor(4) as pool: errs = list(pool.map(lambda e: strict(effect_code(e)), E))
for e, x in zip(E, errs):
    if x: bad.append(f"{e['id']}: {x.splitlines()[1] if len(x.splitlines()) > 1 else x}")
E = [e for e, x in zip(E, errs) if not x]; sig = []; cost = []; rows = []
for e in E:
    L = float(e["opt"].get("len", 2.6)); T = [L * (i + .5) / N for i in range(N)]
    try: p = Prog(effect_code(e))
    except Exception as x: bad.append(f"{e['id']}: {str(x)[:200]}"); rows.append(None); sig.append(None); continue
    im, f = effect_frames(e, 112, 112, T, L, prog=p); f = np.stack(f).astype("f4"); im = im.astype("f4")
    if (f.reshape(N, -1).mean(1) < 6).sum() > (3 if e["cat"].startswith("Openings") else 0): bad.append(f"{e['id']}: black")
    if abs(f - im).mean() < .6: bad.append(f"{e['id']}: hardly visible ({abs(f - im).mean():.1f})")
    if max(abs(f[i] - f[j]).mean() for i in range(N) for j in range(i)) < .2 and "still" not in e["opt"]: bad.append(f"{e['id']}: does not move")
    # The same picture under every effect, tall as on a phone, for the comparison.
    _, g = effect_frames(e, 72, 128, [.35, .9, 1.4, 1.9, 2.3], 2.6, bg="dancer", prog=p); sig.append(np.stack(g).astype("f4"))
    _, z = effect_frames(e, 72, 128, [.9], 2.6, bg="dancer", power=0.0, prog=p); base = load("dancer", 72, 128)[0].astype("f4")
    if abs(z[0] - base).mean() > 5: bad.append(f"{e['id']}: changes the picture at strength 0 ({abs(z[0] - base).mean():.1f})")
    t0 = time.time(); effect_frames(e, 360, 640, [1.0, 1.1], 2.6, bg="dancer", prog=p); cost.append((time.time() - t0, e["id"])); rows.append(f); p.free()
base = load("dancer", 72, 128)[0].astype("f4")
def taken_apart(x):
    """What an effect does to all of the picture (brighter, redder ...) and what it draws or moves by itself."""
    flat = np.empty_like(x)
    for c in range(3):
        for k in range(len(x)):
            m, n = np.polyfit(base[..., c].ravel(), x[k, ..., c].ravel(), 1); flat[k, ..., c] = m * base[..., c] + n
    return flat, np.stack([cv2.GaussianBlur(q, (0, 0), 1.2) for q in x - flat])
q = [(i, *taken_apart(s)) for i, s in enumerate(sig) if s is not None]
for a in range(len(q)):
    for b in range(a):
        i, fx, rx = q[a]; j, fy, ry = q[b]; own = abs(rx - ry).mean() / (abs(rx).mean() + abs(ry).mean() + 1.0); all_ = abs(fx - fy).mean()
        if own < .30 and all_ < 14 and frozenset((E[i]["id"], E[j]["id"])) not in SEEN: bad.append(f"{E[i]['id']} looks like {E[j]['id']} (own {own:.2f}, colours {all_:.0f})")
cost.sort(); mid = cost[len(cost) // 2][0]; print("slowest:", [(n, round(t / mid, 1)) for t, n in cost[::-1][:14]])
if len(sys.argv) > 1:
    per = 24
    for k in range(0, len(E), per):
        s = []
        for e, r in list(zip(E, rows))[k:k + per]:
            if r is None: continue
            w = np.hstack([cv2.resize(x, (100, 100)) for x in r[::2]]).astype("u1").copy(); lab = np.zeros((16, 400, 3), "u1"); cv2.putText(lab, e["id"], (3, 12), 0, .42, (255, 255, 255), 1, 16); s.append(np.vstack([lab, w]))
        while len(s) % 4: s.append(s[0] * 0)
        cv2.imwrite(f"{sys.argv[1]}/fx{k // per}.jpg", np.vstack([np.hstack(s[i:i + 4]) for i in range(0, len(s), 4)])[..., ::-1], [1, 85])
print("\n".join(bad)); print(len(E), "effects,", len(bad), "problems"); sys.exit(bool(bad))
