"""The same check for transitions: strict compiler, starts at A, ends at B, no jump there, not black, unlike all others."""
import sys, time
from fx import *
E = entries("transitions.txt"); bad = []; sig = []; rows = []; cost = []
assert len({e["id"] for e in E}) == len(E) == len({e["title"] for e in E}), "a name is used twice"
for i, e in enumerate(E):
    x = strict(transition_code(e))
    if x: bad.append(f"{e['id']}: {x.splitlines()[1]}"); rows.append(None); sig.append(None); continue
    p = Prog(transition_code(e)); T = [0, .02, .2, .4, .5, .6, .8, .98, 1]
    a, b, f = transition_frames(e, 112, 112, T, i, prog=p); a, b = a.astype("f4"), b.astype("f4"); f = [q.astype("f4") for q in f]
    if abs(f[0] - a).mean() > 1: bad.append(f"{e['id']}: does not begin with the first picture")
    if abs(f[-1] - b).mean() > 1: bad.append(f"{e['id']}: does not end with the second picture")
    if abs(f[1] - a).mean() > 30 or abs(f[-2] - b).mean() > 30: bad.append(f"{e['id']}: jumps at an end ({abs(f[1] - a).mean():.0f}, {abs(f[-2] - b).mean():.0f})")
    if sum(q.mean() < 8 for q in f) > 1 and e["id"] != "fadeBlack": bad.append(f"{e['id']}: black")
    _, _, g = transition_frames(e, 72, 128, [.15, .3, .42, .5, .58, .7, .85], pair=("dancer", "beach"), prog=p); sig.append(np.stack([cv2.GaussianBlur(q.astype("f4"), (0, 0), 1) for q in g])); rows.append(f)
    t0 = time.time(); transition_frames(e, 360, 640, [.4, .5], prog=p); cost.append((time.time() - t0, e["id"])); p.free()
a, b = [load(n, 72, 128)[0].astype("f4") for n in ("dancer", "beach")]; plain = np.stack([a + (b - a) * t for t in (.15, .3, .42, .5, .58, .7, .85)])
for i in range(len(E)):
    for j in range(i):
        if sig[i] is None or sig[j] is None: continue
        x, y = sig[i] - plain, sig[j] - plain; d = abs(x - y).mean() / (abs(x).mean() + abs(y).mean() + 3)
        if d < .08: bad.append(f"{E[i]['id']} looks like {E[j]['id']} ({d:.2f})")
cost.sort(); mid = cost[len(cost) // 2][0]; print("slowest:", [(n, round(t / mid, 1)) for t, n in cost[::-1][:10]])
if len(sys.argv) > 1:
    s = []
    for e, r in zip(E, rows):
        if r is None: continue
        w = np.hstack([cv2.resize(x, (90, 90)) for x in r[2:7]]).astype("u1").copy(); lab = np.zeros((15, 450, 3), "u1"); cv2.putText(lab, e["id"], (3, 11), 0, .4, (255, 255, 255), 1, 16); s.append(np.vstack([lab, w]))
    for k in range(0, len(s), 32):
        q = s[k:k + 32]
        while len(q) % 4: q.append(q[0] * 0)
        cv2.imwrite(f"{sys.argv[1]}/tr{k // 32}.jpg", np.vstack([np.hstack(q[i:i + 4]) for i in range(0, len(q), 4)])[..., ::-1])
print("\n".join(bad)); print(len(E), "transitions,", len(bad), "problems"); sys.exit(bool(bad))
