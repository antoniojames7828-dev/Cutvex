"""A long project: 3 minutes of real 1080p footage with music, a voice, 90 captions, titles and moving overlays.
How long the screen needs for each frame while it plays, scrolls, zooms, trims, splits and copies.
The emulator has no graphics chip, so "draw" is far slower than on a phone; "build" is ordinary computing.
Both can be compared with an earlier version of the app on the same emulator."""
from phone import *

here = os.path.dirname(os.path.abspath(__file__))
footage("face-demographics-walking", "car-detection", "people-detection")
for i, n in enumerate(("face-demographics-walking", "car-detection", "people-detection", "face-demographics-walking", "car-detection", "people-detection")):
    ffmpeg("-stream_loop", "-1", "-ss", str(i % 3 * 2), "-i", f"files/{n}.mp4", "-stream_loop", "-1", "-i", f"{here}/english.m4a", "-t", "30", "-map", "0:v", "-map", "1:a",
           "-vf", "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,fps=30", "-c:v", "libx264", "-preset", "veryfast", "-g", "60", "-c:a", "aac", f"part{i+1}.mp4")
ffmpeg("-f", "lavfi", "-i", "sine=220:d=180,tremolo=3:0.8", "-c:a", "aac", "music.m4a")
ffmpeg("-stream_loop", "-1", "-i", f"{here}/english.m4a", "-t", "170", "-c:a", "aac", "voice.m4a")
install(*[f"part{i+1}.mp4" for i in range(6)])
adb("shell", f"am start -W -n {APP}/.MainActivity")
tap("New Video", 90); choose(*[f"part{i+1}.mp4" for i in range(6)]); line_up("^Clip 6"); time.sleep(8)
tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")

# The rest is written into the saved project, because adding ninety captions by hand takes an hour here.
adb("root"); time.sleep(4); base = f"/data/data/{APP}/app_flutter/projects"
pid = adb("shell", f"ls {base}").split()[0]; home = f"{base}/{pid}"
for f in ("music.m4a", "voice.m4a"): adb("push", f, f"{home}/{f}")
j = json.loads(adb("shell", f"cat {home}/draft.json")); clip = j["tracks"][0]["clips"][0]; n = j["nextId"]
def new(**k):
    global n
    c = json.loads(json.dumps(clip)); c.pop("transition", None); n += 1
    c.update({"id": f"x{n}", "text": "", "style": {}, "keyframes": {}, "look": {}, "sound": {}, "sourceInUs": 0, "speed": 1.0, "freezeAtUs": -1}); c.update(k)
    c["durationUs"] = c["sourceOutUs"] - c["sourceInUs"]; return c
S = 1000000
def words(i): return ["This", "is", "caption", str(i + 1)]
captions = [new(type="text", source="", text=" ".join(words(i)), width=0, height=0, hasAudio=False, sourceDurationUs=0, sourceOutUs=int(1.8 * S), startUs=i * 2 * S,
                style={"size": .075, "font": "asset:Poppins", "color": "#FFFFFF", "stroke": .08, "strokeColor": "#000000", "wordMode": "colour", "wordColor": "#FFD60A", "caption": True, "wordsUs": [0, 400000, 800000, 1200000]}) for i in range(90)]
titles = [new(type="text", source="", text=f"Title {i+1}", width=0, height=0, hasAudio=False, sourceDurationUs=0, sourceOutUs=4 * S, startUs=(5 + i * 28) * S, style={"size": .09, "font": "asset:Poppins", "color": "#FFFFFF"}) for i in range(6)]
def sound(f, long): return new(type="audio", source=f"file://{home}/{f}", width=0, height=0, hasAudio=True, sourceDurationUs=long * S, sourceOutUs=long * S, startUs=0)
over = [new(startUs=(10 + i * 40) * S, sourceOutUs=6 * S, props={**clip["props"], "scale": .4}, keyframes={"x": [{"tUs": 0, "v": -.2, "ease": "easeInOut"}, {"tUs": 5 * S, "v": .2, "ease": "easeInOut"}]}) for i in range(4)]
j["tracks"] += [{"kind": k, "muted": False, "hidden": False, "clips": c} for k, c in (("overlay", over), ("text", titles), ("text", captions), ("audio", [sound("music.m4a", 180)]), ("audio", [sound("voice.m4a", 170)]))]
j["nextId"] = n + 10; j["playheadUs"] = 0
open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json")
adb("shell", f"rm -f {home}/draft.json.bak; chown -R $(stat -c %u:%g {base}) {home}; restorecon -R {home}; chcon -R $(stat -c %C {base}) {home}")
adb("shell", f"am start -W -n {APP}/.MainActivity"); time.sleep(8)
opened = [b for t, b in wait(r"03:0\d|3:0\d", 60)]; press(opened[0])
wait("^Clip 1", 60); time.sleep(15); shot("long-project")
import phone
def aim():
    """How high the main track lies on the screen now."""
    global line_y
    at = [b for t, b in nodes() if t.startswith("Clip ") and b[1] > size[1] * .35 and b[3] > b[1]]
    if not at: raise SystemExit("FAILED: no clip on the timeline")
    line_y = phone.line_y = (at[0][1] + at[0][3]) // 2; print("gap main track at", line_y, "of", size[1])
aim()
print("gap on the timeline:", [t[:40] for t, _ in nodes() if re.match("Clip|Layer", t)][:14], wait(r"^\d\d:\d\d / ")[0][0])
if wait(r"^\d\d:\d\d / ")[0][0][-5:] < "02:59": failures.append("the long project did not open whole")


def swipe(a, b, ms, dy=0): adb("shell", f"input swipe {int(size[0]*a)} {line_y} {int(size[0]*b)} {line_y+dy} {ms}")


def pinch(a, b):
    """Two fingers that move from [a] to [b] pixels apart."""
    c = int(size[0] * .6)
    open("pinch.txt", "w").write(f"type= raw events\ncount= 1\nspeed= 1.0\nstart data >>\nPinchZoom({c-a},{line_y},{c-b},{line_y},{c+a},{line_y},{c+b},{line_y},40)\n")
    adb("push", "pinch.txt", "/sdcard/pinch.txt"); adb("shell", f"monkey -p {APP} -f /sdcard/pinch.txt 1", check=False); time.sleep(1)


tap("^Play$"); time.sleep(20); tap("^Pause$|^Play$"); time.sleep(3); shot("played")
for _ in range(8): swipe(.85, .3, 350)
time.sleep(4); there = where(); shot("scrolled")
for _ in range(4): swipe(.3, .85, 350)
time.sleep(3); print("gap scrolled to", there, "and back to", where())
if there < 20: failures.append("scrolling does not move the timeline")
# A finger rarely moves in a straight line: a slanted swipe must move the timeline too.
a = where(); swipe(.8, .45, 500, dy=int(size[0] * .40)); time.sleep(3); b = where(); print("gap slanted swipe moved from", a, "to", b)
if a == b: failures.append("a slanted swipe does nothing")
for d in ((60, 330), (330, 60), (330, 40), (60, 330)): pinch(*d)
time.sleep(5); shot("zoomed")
none(); aim(); adb("shell", f"input tap {size[0]//2+60} {line_y}"); time.sleep(3)
for name, d in (("Trim end", -.3), ("Trim start", .25)):
    for _ in range(9):
        h = [q for t, q in nodes() if t == name and 0 < q[0] < size[0] - 60]
        if h: break
        swipe(.75 if name == "Trim end" else .35, .35 if name == "Trim end" else .75, 500); time.sleep(1.5)
    if not h: failures.append(f"{name} was not found"); continue
    x = (h[0][0] + h[0][2]) // 2; adb("shell", f"input swipe {x} {line_y} {int(x + d * size[0])} {line_y} 1500"); time.sleep(3)
shot("trimmed")
tap("^Split$"); time.sleep(2)
tap("^Copy$|^Duplicate$"); time.sleep(1); shot("copied"); print("gap after the copy:", [t for t, _ in nodes() if "opied" in t or t.startswith("Clip")]); time.sleep(3)
tap("^Undo$"); time.sleep(3)
tap("^Play$"); time.sleep(8); tap("^Pause$|^Play$"); time.sleep(2)
tap("^Undo$", 5) if [1 for t, _ in nodes() if t == "Undo"] else None; time.sleep(2)

# The panel for transitions: the piece around the seam repeats while the cards move and the list is scrolled.
none(); tap("^Close project$"); time.sleep(4); tap(r"03:0\d|3:0\d"); wait("^Clip ", 60); time.sleep(8); aim()
for _ in range(25):
    if where() < 5: break
    swipe(.2, .9, 300); time.sleep(1.5)
for _ in range(9):
    if [1 for t, b in nodes() if t.startswith("Seam 1") and b[2] < size[0] * .82]: break   # clear of the button for more clips
    swipe(.75, .35, 700); time.sleep(1.5)
tap("^Seam 1"); time.sleep(4); shot("transitions")
def mark(s): adb("shell", f"log -p i -t CutvexMark {s}")
def shown(part):
    """Pictures of the video per second in a part of the test, how many were left out, and the longest wait."""
    log = adb("logcat", "-d", check=False); log = log[log.rfind(f"CutvexMark: {part}-begin"):]; log = log[:log.find(f"CutvexMark: {part}-end")]
    all_ = [tuple(map(int, m)) for m in re.findall(r"played (\d+) frames, (\d+) left out, (\d+) us each, \d+ stops, the longest (\d+) ms", log)]
    f = sum(a[0] for a in all_); out = sum(a[1] for a in all_)
    print("gap SHOWN", part, "pictures", f, "of", f + out, f"= {30 * f / max(1, f + out):.1f} a second; longest wait", max([a[3] for a in all_] or [0]), "ms;", len(all_), "starts")
pick("whip", "Whip pan") if [1 for t, _ in nodes() if t.startswith("FIELD")] else None
tap("^Clear search$", 5); time.sleep(4)
mark("panel-begin"); time.sleep(20); mark("panel-still")
grid = int(size[1] * .8)
for k in range(8): adb("shell", f"input swipe {size[0]//2} {grid} {size[0]//2} {int(size[1]*.66)} 400"); time.sleep(.6)
tap("^Done$"); time.sleep(3); mark("panel-end"); shown("panel")
none(); tap("^Play$"); mark("play-begin"); time.sleep(20); tap("^Pause$|^Play$"); time.sleep(3); mark("play-end"); shown("play")
# The end of the video, where the music goes on: the last clips were cut shorter, the music was not.
for _ in range(30):
    if where() >= 160: break
    swipe(.9, .1, 160)
time.sleep(4); print("gap playing the end from", where(), "s of", wait(r"^\d\d:\d\d / ")[0][0]); tap("^Play$"); mark("end-begin"); time.sleep(30); tap("^Pause$", 5) if [1 for t, _ in nodes() if t == "Pause"] else None; time.sleep(3); mark("end-end"); shown("end"); shot("end")
tap("^Close project$"); time.sleep(5)
for l in adb("logcat", "-d", check=False).splitlines():
    if "Cutvex  : stall" in l or "Cutvex: stall" in l or "phone: " in l: print("gap STALL", l.split("Cutvex", 1)[1][:260])
said = [l for l in adb("logcat", "-d", check=False).splitlines() if "Cutvex speed " in l]
if not said: raise SystemExit("FAILED: no measurements")
r = json.loads(said[-1].split("Cutvex speed ", 1)[1]); json.dump(r, open(f"{OUT}/speed.json", "w"))
for k, v in r.items(): print("gap SPEED", k, v)
print("gap", "|".join(l.split("Cutvex")[-1] for l in adb("logcat", "-d", check=False).splitlines() if "played " in l or "slow frame" in l or "preview now" in l)[-1500:])
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
