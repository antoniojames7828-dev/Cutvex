"""Captions as asked for on 29 December: the new look is the first one, one is always seen while the panel is open, dragging one moves
all of them, switching "Apply to all" off moves one, a change shows at once, and the export looks like the preview.
Also run with 3 GB of memory and Android 11 ("light")."""
from phone import *

light = "light" in sys.argv
footage("face-demographics-walking")
ffmpeg("-stream_loop", "-1", "-i", "files/face-demographics-walking.mp4", "-f", "lavfi", "-i", "sine=330:d=14", "-t", "14", "-map", "0:v", "-map", "1:a",
       "-vf", "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,transpose=1,fps=30,eq=brightness=0.05", "-c:v", "libx264", "-preset", "veryfast", "-b:v", "14M", "-g", "30",
       "-pix_fmt", "yuv420p", "-c:a", "aac", "beach.mp4")
adb("root", check=False); time.sleep(4)
install("beach.mp4"); adb("root"); time.sleep(4)
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); tap("New Video", 90); choose("beach.mp4"); line_up("^Clip 1"); time.sleep(6)
tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")
base = f"/data/data/{APP}/app_flutter/projects"; pid = adb("shell", f"ls {base}").split()[0]; home = f"{base}/{pid}"; S = 1000000


def draft(): return json.loads(adb("shell", f"cat {home}/draft.json"))
def own(path): adb("shell", f"chown -R $(stat -c %u:%g {base}) {path}; restorecon -R {path}; chcon -R $(stat -c %C {base}) {path}")
def open_it(): adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); time.sleep(5); tap("^Open project", 60); wait("^Clip 1", 60); time.sleep(8)
def close_it(): tap("^Close project$"); time.sleep(4)


# Three sentences, in an older look and in three different places. The first one begins at 2 seconds: at 0:00 there is none.
j = draft(); clip = j["tracks"][0]["clips"][0]
said = [(2.0, "Let's take a moment this morning to breathe."), (6.0, "Before we think about our plans, let us pray together."), (10.5, "Thank you.")]
caps = []
for i, (at, t) in enumerate(said):
    c = json.loads(json.dumps(clip)); n = len(t.split())
    c.update(id=f"cap{i}", type="text", source="", text=t, startUs=int(at * S), sourceInUs=0, hasAudio=False, width=0, height=0, props={"x": .02 * i, "y": .1 * i},
             style={"caption": True, "wordsUs": [int(k * .35 * S) for k in range(n)], "font": "asset:Poppins", "size": .07, "wordMode": "stack", "wide": .8, "color": "#FFFFFF"})
    long = int((n * .35 + .8) * S); c.pop("transition", None); c.pop("name", None)
    for k in ("durationUs", "sourceOutUs"): c[k] = long
    c["sourceDurationUs"] = 0; caps.append(c)
j["tracks"].append({**{k: v for k, v in j["tracks"][0].items() if k not in ("clips", "id")}, "kind": "text", "clips": caps}); j["playheadUs"] = 0
open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json"); adb("shell", f"rm -f {home}/draft.json.bak"); own(home)


def places():
    """The place and size of every caption in the saved project."""
    time.sleep(3); return [tuple(round(c.get("props", {}).get(k, d), 3) for k, d in (("x", 0), ("y", 0), ("scale", 1))) for t in draft()["tracks"] for c in t["clips"] if c.get("style", {}).get("caption")]


def frame():
    """The part of the screen the picture itself takes, in the open panel: found by its red and white letters is not needed, 9:16 in the middle."""
    x, t, w, h = region(); wide = min(w, int(h * 9 / 16)); return (x + (w - wide) // 2, t, wide, h)


def reds():
    """How much bright caption red (#FF3333) is on the picture, and how high it lies."""
    f = f"{OUT}/{shots_now():02d}-{last}.png"; x, t, w, h = region()
    raw = sh("ffmpeg", "-v", "error", "-i", f, "-vf", f"crop={w}:{h}:{x}:{t},scale={w//2}:{h//2}:flags=neighbor,format=rgb24", "-f", "rawvideo", "-", binary=True)
    W = w // 2; hits = [i // W for i in range(len(raw) // 3) if raw[i * 3] > 235 and 30 < raw[i * 3 + 1] < 75 and 30 < raw[i * 3 + 2] < 75]
    return len(hits), (sum(hits) / len(hits) / (h // 2) if hits else 0)


last = ""
def look(name):
    global last
    last = name; shot(name)


open_it()
look("at-zero"); print("gap red without the panel:", reds())
tool("Captions"); time.sleep(5); look("panel-older-look")
cards = [(t, b) for t, b in nodes() if t in ("Story", "Classic", "Word box")]
print("gap first cards:", cards)
if not cards or cards[0][0] != "Story": failures.append("the new look is not the first one")
tap("^Story$"); time.sleep(5); look("story-at-zero"); n, high = reds(); print("gap red with the new look at 0:00:", n, round(high, 2))
if n < 40: failures.append("no caption is seen at 0:00 while the panel is open")
now = places(); print("gap places after the look:", now)
if {p[1] for p in now} != {-.22}: failures.append("the new look does not lie 28 percent from the top")
st = [c["style"] for t in draft()["tracks"] for c in t["clips"] if c.get("style", {}).get("caption")]
if {s["font"] for s in st} != {"asset:NunitoBlack"}: failures.append("not every caption got the look")

# one dragged: all move
x, t, w, h = region(); cx = x + w // 2; cy = t + int(h * .30)
def drag(dy, dx=0): adb("shell", f"input swipe {cx} {cy} {cx + dx} {cy + dy} 900"); time.sleep(4)
before = places(); drag(int(h * .2), int(w * .03)); after = places(); look("dragged-all"); print("gap dragged:", before, "->", after, "red at", reds())
if len(set(after)) != 1: failures.append("dragging one caption did not bring all to the same place")
if not after[0][1] > before[0][1] + .08: failures.append("dragging a caption did not move it")
cy += int(h * .2)
# off: only one
tap("^Apply to all$"); time.sleep(2); drag(-int(h * .12)); single = places(); look("dragged-one"); print("gap one dragged:", single)
if len({p[1] for p in single}) != 2: failures.append("with Apply to all off not exactly one caption moved")
tap("^Undo$"); time.sleep(3)
if places() != after: failures.append("Undo did not bring the one caption back")
tap("^Apply to all$"); time.sleep(2)
# a colour shows at once
tap("^More"); time.sleep(2); look("more"); tap("^Colours$"); time.sleep(4); look("colours")
tap("^Position"); time.sleep(2); tap("^Top$"); time.sleep(3); look("position-top"); print("gap at the top:", places())
tap("^Edit words"); time.sleep(3); look("edit-words")
if not [1 for q, _ in nodes() if "moment this morning" in q]: failures.append("the words are not in the list")
tap("^Done$"); time.sleep(2)

# the words come one by one while it plays, and nothing stops for them
go(1); adb("shell", "log -t CutvexMark playing"); tap("^Play$"); time.sleep(11)
for b in [b for q, b in nodes() if q == "Pause"]: press(b)
time.sleep(3); log = adb("logcat", "-d", check=False); log = log[log.rfind("CutvexMark"):]
print("gap played:", re.findall(r"played .*|new frames .*", log)[-3:], "letters on the drawing thread:", re.findall(r"drawing a text or sticker, \d+", log)[:6])
late = [int(v) for v in re.findall(r"drawing a text or sticker, (\d+)", log)]
if late and max(late) > 250: failures.append(f"drawing a caption held the picture up for {max(late)} ms")
box = region(); final = {}
for s in (3, 7, 8): go(s); time.sleep(3); look(f"final-{s}"); final[s] = (f"{OUT}/{shots_now():02d}-final-{s}.png", box)

tap("^Export$"); wait("Frame rate"); time.sleep(1); tap("about .*B")
done = wait("Saved|did not|Share", 900); shot("export")
adb("pull", adb("shell", "find /sdcard/ -name 'Cutvex_*.mp4'").split()[-1], f"{OUT}/export.mp4")
info = json.loads(sh("ffprobe", "-v", "error", "-show_streams", "-of", "json", f"{OUT}/export.mp4"))["streams"][0]; print("gap export:", info["width"], info["height"])
if min(info["width"], info["height"]) < 1080: failures.append("the export is not in full size")
def edges(f):
    """Where the video itself lies on a screenshot: the bright part around a point in its upper half."""
    W, H = size[0] // 2, size[1] // 2; g = sh("ffmpeg", "-v", "error", "-i", f, "-vf", f"scale={W}:{H}:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    cx, cy = W // 2, int(H * .2); at = lambda x, y: g[y * W + x] > 24
    top = next(y for y in range(cy, 0, -1) if not at(cx, y)) + 1; left = next((x for x in range(cx, 0, -1) if not at(x, cy)), -1) + 1; right = next((x for x in range(cx, W) if not at(x, cy)), W)
    wide = (right - left) * 2; return left * 2, top * 2, wide // 2 * 2, wide * 16 // 9 // 2 * 2


for s, (f, _) in final.items():
    left, t, wide, h = edges(f); print("gap the video lies at", left, t, wide, h)
    a = sh("ffmpeg", "-v", "error", "-i", f, "-vf", f"crop={wide}:{h}:{left}:{t},scale=54:96:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    film = sh("ffmpeg", "-v", "error", "-ss", str(max(0, s - .6)), "-t", "1.8", "-i", f"{OUT}/export.mp4", "-vf", "scale=54:96:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    n = 54 * 96; best = min((far(a, film[i:i + n]), i // n) for i in range(0, len(film) - n + 1, n)); print("gap preview against export at", s, "s:", [round(v, 2) for v in best])
    ffmpeg("-ss", str(max(0, s - .6) + best[1] / 30), "-i", f"{OUT}/export.mp4", "-frames:v", "1", "-vf", "scale=-2:900", f"{OUT}/98-export-{s}.png")
    if best[0] > 7: failures.append(f"the export does not look like the preview at {s} s: {best[0]:.0f}")
mode = re.findall(r"phone: .*", open("/tmp/logcat.txt", errors="replace").read()); print("gap PHONE", mode[-1:])
if light != ("light mode true" in (mode or [""])[-1]): failures.append("the light mode is wrong for this phone")
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
