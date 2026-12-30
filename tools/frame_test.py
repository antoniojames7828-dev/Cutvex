"""Captions on a small screen like that of the ZTE A7040 (720 by 1600, 360 dp wide): the frame lies around all letters in every style and
size, no caption has more than four lines, nothing blinks between two of them, and the cards show whole words."""
from phone import *

ffmpeg("-f", "lavfi", "-i", "color=0x808080:s=1080x1920:r=30:d=27", "-f", "lavfi", "-i", "sine=330:d=27", "-c:v", "libx264", "-preset", "veryfast", "-g", "30", "-pix_fmt", "yuv420p", "-c:a", "aac", "gray.mp4")
adb("root", check=False); time.sleep(4)
install("gray.mp4"); adb("root"); time.sleep(4)
adb("shell", "wm size 720x1600; wm density 320"); size[:] = [720, 1600]; time.sleep(5)
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); tap("New Video", 90); choose("gray.mp4"); line_up("^Clip 1"); time.sleep(6)
tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")
base = f"/data/data/{APP}/app_flutter/projects"; pid = adb("shell", f"ls {base}").split()[0]; home = f"{base}/{pid}"; S = 1000000
plain = {"font": "asset:Poppins", "bold": False, "caps": False, "size": .075, "color": "#FFFFFF", "color2": "", "stroke": 0.0, "strokeColor": "#000000", "shadow": 0.0, "shadowColor": "#000000", "box": "",
         "radius": .2, "spacing": 0.0, "wordMode": "colour", "wordColor": "#FF2D2D", "align": "center", "fx": "none", "glowColor": "", "boxMode": "block", "wordIn": "none", "wide": .92, "in": "none", "loop": "none",
         "perLine": 0, "line": 0.0, "anchor": "", "caption": True}
long = "Before we think about our plans for today, let us sit down together."; short = "This is my little story"
looks = [("Story", long, dict(font="asset:NunitoBlack", size=.086, wordColor="#FF3333", stroke=.075, strokeColor="#4A0A0A", fx="solid", wordMode="stack", wide=.74, perLine=4, line=.105, anchor="top"), dict(y=-.22)),
         ("Stack up", long, dict(wordMode="stack", wide=.62, font="asset:ArchivoBlack", size=.095, stroke=.1, wordIn="pop"), dict(y=.0)),
         ("Tall tower", long, dict(wordMode="stack", wide=.44, font="asset:BebasNeue", caps=True, size=.15, stroke=.05, wordIn="zoom", wordColor="#FFD60A"), dict(y=.05)),
         ("Classic", short, dict(font="asset:ArchivoBlack", size=.08, stroke=.11), dict(y=.2, scale=.9)),
         ("Big pop", short, dict(wordMode="grow", wordColor="#FFD60A", stroke=.1, font="asset:TitanOne", size=.085, wordIn="pop"), dict(y=-.2)),
         ("Halo", short, dict(fx="halo", glowColor="#FFFFFF", color="#2A2140", font="asset:Sniglet", size=.08, wordColor="#E0327A"), dict(y=.1, scale=.7)),
         ("Story large", long, dict(font="asset:NunitoBlack", size=.086, wordColor="#FF3333", stroke=.075, strokeColor="#4A0A0A", fx="solid", wordMode="stack", wide=.74, perLine=4, line=.105, anchor="top"), dict(y=-.3, scale=1.3)),
         ("Wedding", short, dict(font="asset:GreatVibes", size=.12, wordMode="off", shadow=.1, fx="glow", glowColor="#D9A7A0", **{"in": "fade"}), dict(y=0)),
         ("Story turned", long, dict(font="asset:NunitoBlack", size=.086, wordColor="#FF3333", stroke=.075, strokeColor="#4A0A0A", fx="solid", wordMode="stack", wide=.74, perLine=4, line=.105, anchor="top"), dict(y=-.2, rotation=20))]
j = json.loads(adb("shell", f"cat {home}/draft.json")); clip = j["tracks"][0]["clips"][0]; caps = []; EACH = 3
for i, (name, t, look, props) in enumerate(looks):
    c = json.loads(json.dumps(clip)); n = len(t.split()); c.pop("transition", None); c.pop("name", None)
    c.update(id=f"cap{i}", type="text", source="", text=t, startUs=i * EACH * S, sourceInUs=0, hasAudio=False, width=0, height=0, props=props, style={**plain, **look, "wordsUs": [int(k * 1.6 / n * S) for k in range(n)]})
    for k in ("durationUs", "sourceOutUs"): c[k] = EACH * S - 33333   # one frame short of the next one, as they were made until now
    c["sourceDurationUs"] = 0; caps.append(c)
j["tracks"].append({**{k: v for k, v in j["tracks"][0].items() if k not in ("clips", "id")}, "kind": "text", "clips": caps}); j["playheadUs"] = 0
open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json"); adb("shell", f"rm -f {home}/draft.json.bak")
adb("shell", f"chown -R $(stat -c %u:%g {base}) {home}; restorecon -R {home}; chcon -R $(stat -c %C {base}) {home}")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); time.sleep(5); tap("^Open project", 60); line_up("^Clip 1"); time.sleep(8)


def pixels():
    f = f"{OUT}/{shots_now():02d}-{now}.png"; raw = sh("ffmpeg", "-v", "error", "-i", f, "-f", "rawvideo", "-pix_fmt", "rgb24", "-", binary=True); W, H = size
    return lambda x, y: raw[(y * W + x) * 3:(y * W + x) * 3 + 3]


def around(name):
    """Letters outside the white frame, and how much air there is inside it."""
    p = pixels(); W, H = size; x0, y0, w, h = region()
    gray = lambda c: all(abs(v - 128) < 26 for v in c); white = lambda c: min(c) > 243
    # the picture itself: gray at its edges
    left = next(x for x in range(W) if gray(p(x, y0 + 60))); right = next(x for x in range(W - 1, 0, -1) if gray(p(x, y0 + 60)))
    top = next(y for y in range(y0 - 60, y0 + 200) if gray(p(left + 6, y)) and gray(p(left + 6, y + 8))); low = next(y for y in range(y0 + h, y0, -1) if gray(p(left + 6, y)))
    def run(y):
        best = (0, 0, 0); n = 0
        for x in range(0, W):
            if white(p(x, y)): n += 1; best = max(best, (n, x - n + 1, x))
            else: n = 0
        return best
    rows = [(y, run(y)) for y in range(top, low)]; lines = [(y, r) for y, r in rows if r[0] > 90 and (r[0] > (right - left) * .3)]
    if not lines: failures.append(f"{name}: no frame is seen"); return
    a, b = lines[0][0], lines[-1][0]; l, r = lines[0][1][1], lines[0][1][2]
    l2, r2 = lines[-1][1][1], lines[-1][1][2]; l, r = min(l, l2), max(r, r2)
    knob = lambda x, y: abs(x - l) < 46 and abs(y - a) < 46 or abs(x - r) < 46 and abs(y - b) < 46
    out = sum(1 for y in range(top + 3, low - 3, 2) for x in range(left + 3, right - 3, 2) if not (l - 2 <= x <= r + 2 and a - 2 <= y <= b + 2) and not knob(x, y) and not gray(p(x, y)))
    ink = [(x, y) for y in range(a + 7, b - 6, 2) for x in range(max(left, l + 7), min(right, r - 6), 2) if not knob(x, y) and not gray(p(x, y))]
    air = (min(x for x, _ in ink) - l, min(y for _, y in ink) - a, r - max(x for x, _ in ink), b - max(y for _, y in ink)) if ink else None
    print(f"gap FRAME {name}: frame {l},{a} to {r},{b} in the picture {left},{top} to {right},{low}; letters outside {out}; air inside {air}", flush=True)
    if out > 6: failures.append(f"{name}: letters stick out of the frame ({out})")
    if air and max(air) > 50: failures.append(f"{name}: the frame is much larger than the letters {air}")


for i, (name, t, _, props) in enumerate(looks):
    go(i * EACH + 2); time.sleep(2); x0, y0, w, h = region()
    # A tap on the letters chooses the caption.
    for dy in (.09, .04, .0, .14):
        adb("shell", f"input tap {w // 2} {y0 + int(h * (.5 + props.get('y', 0) + dy))}"); time.sleep(2)
        if [1 for q, _ in nodes() if q == "Delete layer"]: break
    time.sleep(1.5); now = "frame-" + name.replace(" ", "-"); shot(now)
    if "turned" not in name: around(name)
print("gap words not ready while playing:", end=" ")
none(); go(0); adb("shell", "log -t CutvexMark playing"); tap("^Play$"); time.sleep(30)
log = adb("logcat", "-d", check=False); log = log[log.rfind("CutvexMark"):]; holes = len(re.findall("a caption had no letters", log)); print(holes, re.findall(r"played .*|new frames .*", log)[-2:])
if holes: failures.append(f"a caption was missing for {holes} pictures while playing")

tool("Captions"); time.sleep(12)
for part in ("One line", "Multi-line"):
    tap(f"^{part}$"); time.sleep(12); shot(f"cards-{part.replace(' ', '-')}-0")
    for k in range(1, 5 if part == "One line" else 4):
        adb("shell", f"input swipe 360 {int(1600 * .9)} 360 {int(1600 * .66)} 900"); time.sleep(12); shot(f"cards-{part.replace(' ', '-')}-{k}")
tap("^Done$"); time.sleep(2)

tap("^Export$"); wait("Frame rate"); time.sleep(1); tap("about .*B")
wait("Saved|did not|Share", 900); adb("pull", adb("shell", "find /sdcard/ -name 'Cutvex_*.mp4'").split()[-1], f"{OUT}/export.mp4")
raw = sh("ffmpeg", "-v", "error", "-i", f"{OUT}/export.mp4", "-vf", "scale=270:480:flags=area,format=gray", "-f", "rawvideo", "-", binary=True); n = 270 * 480
seen = []; tall = {}
for k in range(len(raw) // n):
    f = raw[k * n:(k + 1) * n]; rows = [y for y in range(480) if max(f[y * 270:(y + 1) * 270]) > 160 or min(f[y * 270:(y + 1) * 270]) < 96]; seen.append(len(rows))
    if rows: tall[k // (EACH * 30)] = max(tall.get(k // (EACH * 30), 0), rows[-1] - rows[0] + 1)
empty = [k for k, v in enumerate(seen[:len(looks) * EACH * 30 - 3]) if v == 0]; print("gap EXPORT frames without letters:", empty[:20], "of", len(seen))
if empty: failures.append(f"the captions blink off in the export at frames {empty[:8]}")
for i, most in ((0, 4 * .105 + .06), (1, 4 * .095 * 1.2 + .06), (2, 4 * .15 * 1.4 + .06)):
    print("gap HEIGHT", looks[i][0], round(tall.get(i, 0) / 270, 3), "of the width, at most", round(most, 3))
    if tall.get(i, 9999) / 270 > most: failures.append(f"{looks[i][0]}: more than four lines")
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
