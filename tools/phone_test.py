"""Uses the finished APK like a person would, on an emulated phone.

Import three files from the real Android gallery picker, play, split, trim, export at 1080p,
reopen the project, and check the exported video. Screenshots go to phone-test/.
"""
import json, os, re, subprocess, sys, time
import xml.etree.ElementTree as ET

APK, OUT, APP = sys.argv[1], "phone-test", "com.example.kineo_studio"
os.makedirs(OUT, exist_ok=True)


def sh(*a, check=True, binary=False):
    r = subprocess.run(a, capture_output=True)
    if check and r.returncode:
        raise SystemExit(f"FAILED {' '.join(a)}\n{r.stdout.decode(errors='replace')}{r.stderr.decode(errors='replace')}")
    return r.stdout if binary else r.stdout.decode(errors="replace")


def adb(*a, **k): return sh("adb", *a, **k)


def diagnose():
    """Says what every thread of the app is doing, and why it ended if it did."""
    print("EXIT", adb("shell", f"dumpsys activity exit-info {APP}", check=False)[:2500])
    print("CRASH", adb("logcat", "-b", "crash", "-d", check=False)[-6000:])
    print("LOG", "\n".join(l for l in adb("logcat", "-d", check=False).splitlines() if re.search(r"Cutvex |ANR|AudioTrack|am_kill|MediaCodec: |kineo", l))[-6000:])
    pid = adb("shell", f"pidof {APP}", check=False).strip()
    if pid:
        adb("root", check=False); time.sleep(3)
        adb("shell", f"kill -3 {pid}", check=False); time.sleep(6)
        t = adb("shell", "cat $(ls -t /data/anr/* | head -1)", check=False)
        for part in re.split(r"\n\n", t):
            if re.search(r'^"(main|cutvex|\d+\.ui|\d+\.raster)', part, re.M): print(part[-3500:], "\n")


shots = 0
def shot(name):
    global shots
    shots += 1
    with open(f"{OUT}/{shots:02d}-{name}.png", "wb") as f:
        f.write(adb("exec-out", "screencap", "-p", binary=True))
    print("shot", name, flush=True)


def moving(a, b):
    """The picture must have changed between two screenshots taken while playing."""
    raw = [sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{n}", "-vf", "crop=iw:ih*0.44:0:ih*0.14,scale=32:32,format=gray", "-f", "rawvideo", "-", binary=True)
           for n in sorted(x for x in os.listdir(OUT) if re.search(f"-({a}|{b})\\.png", x))]
    d = max(abs(x - y) for x, y in zip(*raw))
    print("gap motion", a, b, d)
    if d < 12: diagnose(); failures.append(f"the preview stands still between {a} and {b}")


def settle(limit=40):
    """The emulator draws in software; wait until its preview stops changing."""
    last = None
    for _ in range(limit // 2):
        raw = adb("exec-out", "screencap", "-p", binary=True)
        open("/tmp/s.png", "wb").write(raw)
        now = sh("ffmpeg", "-v", "error", "-y", "-i", "/tmp/s.png", "-vf", "crop=iw:ih*0.44:0:ih*0.14,scale=32:32,format=gray", "-f", "rawvideo", "-", binary=True)
        if last is not None and max(abs(a - b) for a, b in zip(now, last)) < 6: return
        last = now; time.sleep(2)


def picture(name):
    """Fails when the preview area is black."""
    shot(name)
    f = f"{OUT}/{shots:02d}-{name}.png"
    px = sh("ffmpeg", "-v", "error", "-i", f, "-vf", "crop=iw:ih*0.44:0:ih*0.14,scale=16:16,format=gray", "-f", "rawvideo", "-", binary=True)
    print("preview brightness", name, max(px))
    if max(px) < 60:
        diagnose()
        failures.append(f"{name}: preview is black")


def yellow_bar(name):
    """The portrait test clip must show its second bar in yellow: right colours, shape and rotation."""
    f = f"{OUT}/{shots:02d}-{name}.png"
    r, g, b = sh("ffmpeg", "-v", "error", "-i", f, "-vf", "crop=8:8:iw*0.41:ih*0.28,scale=1:1,format=rgb24",
                 "-f", "rawvideo", "-", binary=True)[:3]
    print("yellow bar", name, (r, g, b))
    if not (r > 130 and g > 130 and b < 70):
        failures.append(f"{name}: wrong colours {(r, g, b)}")


failures = []
def nodes():
    for _ in range(4):
        adb("shell", "uiautomator dump /sdcard/ui.xml", check=False)
        try:
            root = ET.fromstring(adb("shell", "cat /sdcard/ui.xml", check=False))
        except ET.ParseError:
            time.sleep(1); continue
        found = []
        for n in root.iter("node"):
            x = [int(v) for v in re.findall(r"\d+", n.get("bounds"))]
            found.append((n.get("text") or n.get("content-desc") or n.get("hint") or "", x))
        return found
    return []


def wait(pattern, seconds=30):
    end = time.time() + seconds
    while time.time() < end:
        seen = nodes()
        if any("Launcher isn't responding" in n[0] for n in seen):
            press(next(n for n in seen if n[0] == "Wait")[1]); time.sleep(2); continue
        hit = [n for n in seen if re.search(pattern, n[0], re.S)]
        if hit: return hit
        time.sleep(1)
    shot("missing")
    print("ON SCREEN:", [n[0] for n in nodes() if n[0]])
    diagnose()
    raise SystemExit(f"FAILED: never saw {pattern!r}")


def press(box): adb("shell", f"input tap {(box[0]+box[2])//2} {(box[1]+box[3])//2}")
def tap(pattern, seconds=30): press(wait(pattern, seconds)[0][1])


def ffmpeg(*a): sh("ffmpeg", "-y", "-v", "error", *a)
ffmpeg("-f", "lavfi", "-i", "testsrc2=s=1280x720:r=30:d=4", "-f", "lavfi", "-i", "sine=440:d=4",
       "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-shortest", "wide.mp4")
ffmpeg("-f", "lavfi", "-i", "smptebars=s=720x1280:r=30:d=3", "-vf", "transpose=1", "-pix_fmt", "yuv420p", "-c:v", "libx264", "sideways.mp4")
# Stored sideways with a rotation tag, exactly like portrait video from a phone camera.
ffmpeg("-display_rotation:v:0", "90", "-i", "sideways.mp4", "-c", "copy", "tall.mp4")
ffmpeg("-f", "lavfi", "-i", "mandelbrot=s=3000x4000", "-frames:v", "1", "-update", "1", "photo.jpg")
adb("shell", "mkdir -p /sdcard/DCIM/Camera")
for f in ("wide.mp4", "tall.mp4", "photo.jpg"):
    adb("push", f, "/sdcard/DCIM/Camera/")
adb("shell", "content call --method scan_volume --uri content://media --arg external_primary")
adb("shell", "settings put global hide_error_dialogs 1")  # slow emulator launcher, not our app
adb("install", "-r", APK)
adb("logcat", "-c")
adb("shell", f"am start -W -n {APP}/.MainActivity")
time.sleep(1.2); shot("splash")
wait("New Video"); shot("home")
tap("^White$"); time.sleep(1); shot("home-white"); tap("^Black$")
tap("New Video")
media = wait(r"(?i)(photo|video) taken|media", 40); shot("gallery")
media = [n for n in media if re.search(r"(?i)(photo|video).* taken", n[0])] or media
print("gallery items:", [m[0] for m in media])
for m in media[:3]:
    press(m[1]); time.sleep(1.5)
shot("gallery-chosen")
tap(r"^(Add|Done|Select)( \(\d+\))?$")
clips = wait(r"^Clip 3", 60); time.sleep(3); shot("editor")
print("timeline:", [n[0] for n in nodes() if n[0].startswith("Clip")])
tap("^Play$"); time.sleep(2.2); picture("playing"); time.sleep(3.5); picture("playing-later"); time.sleep(8)
size = [int(v) for v in re.findall(r"\d+", adb("shell", "wm size"))][:2]
y = clips[0][1][1] + 10; info_h = size[1]
row = wait("Add text")[0][1]; ry = (row[1] + row[3]) // 2 + 60
def position(): return wait(r"^\d\d:\d\d / ")[0][0]
wait("^Play$", 60); before = position()
for attempt in range(1, 4):
    adb("shell", f"input swipe {size[0]//4} {ry} {size[0]*3//4} {ry} 1500"); time.sleep(3)
    print("swipe", attempt, before, "->", position())
    if position() != before: break
tap("^Split$"); wait("^Clip 4"); time.sleep(1); picture("split"); yellow_bar("split")
seen = [n for n in nodes() if n[0].startswith("Clip")]
mid = max((n for n in seen if n[1][0] > 150), key=lambda n: min(n[1][2], size[0]*.85) - n[1][0])  # widest clip whose start is visible
adb("shell", f"input tap {int((mid[1][0] + min(mid[1][2], size[0]*.85))/2)} {(mid[1][1]+mid[1][3])//2}"); time.sleep(1)
end = wait("^Trim start$")[0][1]; shot("selected")
cx, cy = (end[0]+end[2])//2, (end[1]+end[3])//2
adb("shell", f"input swipe {cx} {cy} {cx+90} {cy} 900"); time.sleep(2); shot("trimmed")
after = [n[0] for n in nodes() if n[0].startswith("Clip")]
print("before trim:", [n[0] for n in seen], "after:", after)
# ---- Phase 2 ----
def scroll_tools(n=1):
    for _ in range(n): adb("shell", f"input swipe {size[0]*3//4} {tools_y} {size[0]//4} {tools_y} 400"); time.sleep(1)
tools_y = (lambda b: (b[1] + b[3]) // 2)(wait("^Add media$")[0][1])
def pick_first():
    items = [n for n in wait(r"(?i)(photo|video).* taken", 40) if re.search(r"(?i)photo.* taken", n[0])]
    press(items[0][1]); time.sleep(1.5); tap(r"^(Add|Done|Select)( \(\d+\))?$"); time.sleep(4)
adb("shell", f"input tap {size[0]//2 + 40} {ry}"); time.sleep(1)
tap("^Seam"); tap("^Camera"); time.sleep(1); tap("Whip pan"); time.sleep(3); shot("whip-chosen"); tap("Whip pan"); time.sleep(3); picture("transition-a"); picture("transition-b"); picture("transition-c")
tap("^Done$"); time.sleep(1.5)
seams = [n[0] for n in nodes() if n[0].startswith("Seam")]; print("layers seams:", seams)
if not any("whipPan" in x for x in seams): failures.append("the transition was not applied")
scroll_tools()
tap("^Overlay$"); pick_first(); time.sleep(4); settle(); picture("overlay")
adb("shell", f"input swipe {size[0]//2} {int(info_h*.36)} {int(size[0]*.75)} {int(info_h*.36)} 900"); time.sleep(2); shot("overlay-moved")
adb("shell", f"input swipe {size[0]//4} {ry+20} {size[0]*3//4} {ry+20} 900"); time.sleep(2)
adb("shell", f"input swipe {size[0]//4} {ry+20} {size[0]*3//4} {ry+20} 900"); time.sleep(3)
print("before reverse:", [n[0] for n in nodes()]); tap("^Clip 1"); time.sleep(1)
scroll_tools(); tap("^Reverse$"); time.sleep(3); time.sleep(4); settle(); picture("reversed")
tap("^Play$"); time.sleep(4); picture("reversed-playing"); time.sleep(1); picture("reversed-later"); moving("reversed-playing", "reversed-later"); time.sleep(5)
print("layers:", [n[0] for n in nodes() if re.match("Clip|Layer|Seam", n[0])])
# ---- Phase 3 ----
def tool(name, seconds=30):
    """Scrolls the toolbar to a button and presses it."""
    for _ in range(3): adb("shell", f"input swipe {size[0]//5} {tools_y} {size[0]*4//5} {tools_y} 200")
    time.sleep(1)
    for _ in range(9):
        hit = [n for n in nodes() if re.match(name + "$", n[0]) and n[1][1] > size[1]*.88 and n[1][2]-n[1][0] > 60]
        if hit: press(hit[0][1]); time.sleep(2); return
        adb("shell", f"input swipe {size[0]*3//4} {tools_y} {size[0]//3} {tools_y} 500"); time.sleep(1)
    raise SystemExit(f"FAILED: no tool {name}")
wait("^Play$", 60)
tool("Text"); tap("^Sunset$"); time.sleep(3); picture("text-look"); tap("^Animation"); time.sleep(1); shot("text-animation"); tap("^Done$"); time.sleep(1)
tool("Stickers"); tap("🔥|😀"); time.sleep(3); picture("sticker")
tool("Audio"); tap("^Big energy$"); time.sleep(6); shot("music")
tool("Sound"); shot("sound"); adb("shell", f"input swipe {size[0]//2} {int(size[1]*.9)} {size[0]//2} {int(size[1]*.66)} 400"); time.sleep(1)
tap("^Find the beat$"); beats = wait("beats marked|No steady beat", 60)[0][0]; print("gap beats:", beats); shot("beats")
if not re.search(r"^(6[5-9]|7\d) beats", beats): failures.append("128 bpm music should give about 72 beats: " + beats)
tap("^Done$"); time.sleep(5)
print("layers:", [n[0] for n in nodes() if re.match("Clip|Layer|Seam", n[0])]); shot("timeline-3")
# ---- Phase 4 ----
def to_start():
    """Scrolls the timeline back until the first clip can be pressed."""
    for _ in range(8):
        hit = [n for n in nodes() if re.match("Clip 1,", n[0]) and n[1][2] - n[1][0] > 200]
        if hit: press(hit[0][1]); time.sleep(1.5); return
        adb("shell", f"input swipe {size[0]//5} {y + 30} {size[0]*4//5} {y + 30} 700"); time.sleep(2)
    raise SystemExit("FAILED: clip 1 cannot be reached")
adb("shell", f"input tap {size[0]//5} {int(size[1]*.67)}"); time.sleep(1)      # ruler: nothing selected
tool("Canvas"); tap("^Blurred video$"); time.sleep(3); picture("canvas-blur"); tap("^Done$"); time.sleep(1)
to_start()
tool("Speed"); tap("^2x$"); time.sleep(2); tap("^Curve"); time.sleep(1); tap("^Ramp up$"); time.sleep(4); shot("speed-curve"); tap("^Done$"); time.sleep(1)
tool("Colour"); tap("^Noir$"); time.sleep(3); picture("noir")
f = f"{OUT}/{shots:02d}-noir.png"
r, g, b = sh("ffmpeg", "-v", "error", "-i", f, "-vf", "crop=8:8:iw*0.1:ih*0.45,scale=1:1,format=rgb24", "-f", "rawvideo", "-", binary=True)[:3]
print("gap noir pixel:", (r, g, b))
if max(r, g, b) - min(r, g, b) > 12: failures.append("the Noir filter left colour behind")
tap("^Wheels"); time.sleep(2); shot("wheels"); tap("^Curves"); time.sleep(2); shot("curves"); tap("^Done$"); time.sleep(1)
tool("Cutout"); tap("^Mask"); time.sleep(1); tap("^Circle$"); time.sleep(3); picture("mask"); tap("^Done$"); time.sleep(1)
def up(): adb("shell", f"input swipe {size[0]//2} {int(size[1]*.88)} {size[0]//2} {int(size[1]*.70)} 500"); time.sleep(1.5)
tool("Motion"); up(); up(); up(); tap("^Zoom in$"); time.sleep(3); shot("motion"); tap("^Done$"); time.sleep(1)
tool("Layer look"); shot("layer-look"); tap("^Done$"); time.sleep(1)
tool("Crop"); tap("^Mirror$"); time.sleep(2); picture("crop"); tap("^Done$"); time.sleep(1)
# ---- Phase 5 ----
to_start()
tool("Smart"); tap("^Remove background"); time.sleep(8); settle(); shot("cutout"); tap("^Done$"); time.sleep(1)
tap("^Undo$"); time.sleep(3)
tool("Smart"); tap("^Picture"); time.sleep(1); tap("^Remove flicker"); time.sleep(20); shot("flicker")
tap("Smooth slow motion"); time.sleep(6); picture("smooth-slow")
tap("^Done$"); time.sleep(1); tap("^Undo$"); time.sleep(3)
tool("AI Agent"); shot("agent")
if not [n for n in nodes() if "Connect your server first" in n[0]]: failures.append("the agent does not say that a server is needed")
tap("^Done$"); time.sleep(1)
tool("Audio"); adb("shell", f"input swipe {size[0]*3//4} {int(size[1]*.64)} {size[0]//4} {int(size[1]*.64)} 300"); time.sleep(1); tap("^Speech"); time.sleep(2); shot("speech")
tap("^Done$"); time.sleep(1)
tap("^Export$"); wait("Frame rate"); time.sleep(1); shot("export")
total = None
tap("about .*B")
for i in range(3):
    time.sleep(2.5); shot(f"exporting-{i}")
start = time.time()
done = wait(r"Saved to your gallery|did not finish", 600); shot("export-done")
print("export screen:", [n[0] for n in nodes() if n[0]])
if "did not finish" in done[0][0]:
    print(adb("logcat", "-d", "-t", "600", check=False)[-15000:]); raise SystemExit("FAILED: export")
path = adb("shell", "find /sdcard/ -name 'Cutvex_*.mp4' 2>/dev/null", check=False).split()
print("in gallery:", path)
adb("pull", path[-1], f"{OUT}/export.mp4")
info = json.loads(sh("ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", f"{OUT}/export.mp4"))
for s in info["streams"]:
    print("stream:", {k: s.get(k) for k in ("codec_name", "width", "height", "avg_frame_rate", "duration", "bit_rate", "side_data_list")})
loud = subprocess.run(["ffmpeg", "-i", f"{OUT}/export.mp4", "-af", "astats=metadata=0:measure_perchannel=none", "-f", "null", "-"], capture_output=True, text=True).stderr
print("gap loudness:", re.findall(r"(?:RMS level|Peak level) dB: \S+", loud))
ffmpeg("-i", f"{OUT}/export.mp4", "-vf", "fps=2,scale=-2:240,tile=10x2", "-frames:v", "1", f"{OUT}/export-frames.png")
# ---- Phase 6 ----
tap("^Back to editor$"); time.sleep(2)
def export_as(label, pattern):
    tap("^Export$"); wait("^Video$"); tap(f"^{label}$"); time.sleep(1); shot(f"export-{label}"); tap("about .*B")
    r = wait(r"Saved to|did not finish", 600)
    if "did not" in r[0][0]: diagnose(); failures.append(f"{label} export: {r[0][0]}"); tap("^Change settings$"); tap("^Back to editor$"); return
    f = adb("shell", f"find /sdcard/ -name 'Cutvex_*.{pattern}' 2>/dev/null", check=False).split()[-1]
    adb("pull", f, f"{OUT}/export.{pattern}")
    print("stream", label, sh("ffprobe", "-v", "error", "-show_entries", "stream=codec_name,width,height,duration,nb_frames,sample_rate", "-of", "csv", f"{OUT}/export.{pattern}").split())
    ffmpeg("-i", f"{OUT}/export.{pattern}", "-f", "null", "-")   # must decode without an error
    tap("^Back to editor$"); time.sleep(2)
export_as("MP3", "mp3"); export_as("GIF", "gif")
ffmpeg("-i", f"{OUT}/export.gif", "-vf", "fps=1,tile=10x1", "-frames:v", "1", f"{OUT}/90-gif.png")
def small(f):
    raw = sh("ffmpeg", "-v", "error", "-i", f, "-vf", "scale=48:27:flags=area,format=gray", "-fps_mode", "passthrough", "-f", "rawvideo", "-", binary=True)
    return [raw[i:i + 1296] for i in range(0, len(raw) - 1295, 1296)]
def far(a, b): return sum(abs(x - y) for x, y in zip(a, b)) / 1296
film, gif = small(f"{OUT}/export.mp4"), small(f"{OUT}/export.gif")
wrong = []
for i, g in enumerate(gif):
    k = round(i * len(film) / len(gif))
    d = min(far(g, f) for f in film[max(0, k - 3):k + 4])
    if d > 14: wrong.append((i, round(d)))
print("gap GIF frames that differ from the video:", wrong, "of", len(gif))
if wrong: failures.append(f"GIF shows other pictures than the video: {wrong}")
tap("^Export$"); wait("^Cover$"); tap("^Cover$"); time.sleep(8); shot("cover"); tap("^Save cover$"); time.sleep(6); shot("cover-saved")
if not adb("shell", "find /sdcard/ -name 'Cutvex_cover_*.jpg'", check=False).strip(): failures.append("the cover was not saved")
else:
    adb("pull", adb("shell", "find /sdcard/ -name 'Cutvex_cover_*.jpg'").split()[-1], f"{OUT}/cover.jpg")
    d = min(far(small(f"{OUT}/cover.jpg")[0], f) for f in film); print("gap cover against the video:", round(d, 1))
    if d > 14: failures.append("the cover shows a picture that is not in the video")
tap("^Back to editor$"); tap("^Close project$"); wait("Recent projects"); time.sleep(1.5); shot("home-with-project")
adb("shell", f"am force-stop {APP}"); adb("shell", f"am start -W -n {APP}/.MainActivity")
tap("^Open project"); wait("^Clip "); time.sleep(12); picture("reopened")
crashes = [l for l in adb("logcat", "-d", check=False).splitlines() if "FATAL EXCEPTION" in l or ("flutter" in l and "Exception" in l)]
print("crashes:", crashes)
print("\n".join(l[-90:] for l in adb("logcat", "-d", "-s", "Cutvex", check=False).splitlines()[-60:]))
v = next(s for s in info["streams"] if s["codec_type"] == "video")
assert {v["width"], v["height"]} & {1080}, "export is not 1080p"
assert any(s["codec_type"] == "audio" for s in info["streams"]), "export has no sound"
assert not crashes and not failures, failures
print("PHONE TEST PASSED")
