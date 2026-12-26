"""Filters: strict shader, each clearly changes the picture and is unlike all others on three pictures."""
import sys
from fx import *
E = entries("filters.txt"); bad = []; pics = ["portrait", "beach", "forest", "night_portrait"]
x = strict((ASSETS / "look.frag").read_text())
if x: sys.exit(x)
assert len({e["id"] for e in E}) == len(E) == len({e["title"] for e in E})
for e in E:
    for k in e["opt"]: assert k in GRADE + ["bg"], (e["id"], k)
S = [np.stack([cv2.GaussianBlur(filtered(e, 120, 120, b)[1].astype("f4"), (0, 0), 2) for b in pics]) for e in E]; plain = np.stack([cv2.GaussianBlur(load(b, 120, 120)[0].astype("f4"), (0, 0), 2) for b in pics])
near = []
for i, e in enumerate(E):
    if abs(S[i] - plain).mean() < 6: bad.append(f"{e['id']}: hardly visible ({abs(S[i] - plain).mean():.1f})")
    if S[i].mean() < 20: bad.append(f"{e['id']}: too dark")
    for j in range(i):
        d = abs(S[i] - S[j]).mean(); near.append((round(float(d), 1), e["id"], E[j]["id"]))
        if d < 5: bad.append(f"{e['id']} looks like {E[j]['id']} ({d:.1f})")
print(sorted(near)[:12])
if len(sys.argv) > 1:
    s = []
    for e in E:
        w = filtered(e, 130, 130)[1].copy(); cv2.putText(w, e["title"], (3, 124), 0, .4, (255, 255, 255), 2, 16); cv2.putText(w, e["title"], (3, 124), 0, .4, (0, 0, 0), 1, 16); s.append(w)
    while len(s) % 14: s.append(s[0] * 0)
    cv2.imwrite(f"{sys.argv[1]}/filters.jpg", np.vstack([np.hstack(s[i:i + 14]) for i in range(0, len(s), 14)])[..., ::-1])
print("\n".join(bad)); print(len(E), "filters,", len(bad), "problems"); sys.exit(bool(bad))
