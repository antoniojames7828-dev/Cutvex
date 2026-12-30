"""The user's list, tested with four videos: gallery, timeline, mute, transitions, overlay, keyframes, AI button, refused effects.
Every edit is checked on the screen and again in the exported file."""
from phone import *

tone = lambda f: ("-f", "lavfi", "-i", f"sine={f}:d=5", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-shortest")
ffmpeg("-f", "lavfi", "-i", "testsrc2=s=720x1280:r=30:d=5", *tone(440), "one.mp4")
ffmpeg("-f", "lavfi", "-i", "gradients=s=1280x720:r=30:d=5:c0=orange:c1=navy:c2=teal:n=3:speed=0.05", *tone(880), "two.mp4")
ffmpeg("-f", "lavfi", "-i", "mandelbrot=s=1080x1080:r=30:end_scale=0.05", "-f", "lavfi", "-i", "sine=1320:d=5", "-t", "5", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "three.mp4")
# A bright disc on black: with Screen the black must vanish.
ffmpeg("-f", "lavfi", "-i", "color=black:s=640x640:r=30:d=5,geq=lum='if(lt(hypot(X-320,Y-320),200),235,16)':cb=128:cr=128", "-pix_fmt", "yuv420p", "-c:v", "libx264", "disc.mp4")
install("one.mp4", "two.mp4", "three.mp4", "disc.mp4")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity")
tap("New Video", 40); choose("one.mp4", "two.mp4", "three.mp4")
row = wait(r"^Clip 3", 90)[0][1]; time.sleep(5); y = row[1] + 25


def area():
    """Where the video is on the screen: 9:16, as high as fits between the top bar and the buttons."""
    n = nodes()
    top = next(b for t, b in n if t == "Export")[3] + 16
    below = [b[1] for t, b in n if t in ("Play", "Pause", "Done", "Apply to all")]
    h = min(below) - 8 - top
    return size[0] / 2 - h * 9 / 32, top, h * 9 / 16, h


def seen(name, box=None):
    """Only the video, as a small grey picture; fails when it is black."""
    shot(name)
    x, t, w, h = box or area()
    f = f"{OUT}/{shots_now():02d}-{name}.png"
    raw = sh("ffmpeg", "-v", "error", "-i", f, "-vf", f"crop={int(w*.94)}:{int(h*.94)}:{int(x+w*.03)}:{int(t+h*.03)},scale=27:48:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    if max(raw) < 60: failures.append(f"{name}: the video is black")
    return raw


def where():
    t = wait(r"^\d\d:\d\d / ")[0][0]
    return int(t[3:5])


def scroll(px, ms=1200):
    """Moves the timeline by a distance; the finger starts away from the buttons at its edges."""
    a = size[0] * (.75 if px < 0 else .25)
    adb("shell", f"input swipe {int(a)} {y} {int(a + px)} {y} {ms}"); time.sleep(2.5); settle(16)


ruler = none


def drag(box, dx, dy, ms=900):
    x, z = (box[0] + box[2]) // 2, (box[1] + box[3]) // 2
    adb("shell", f"input swipe {x} {z} {int(x + dx)} {int(z + dy)} {ms}"); time.sleep(4)


# 1 --- layout
n = {t: b for t, b in nodes()}
shot("editor")
play, ai, mute = n["Play"], n.get("AI Agent"), n.get("Mute all")
if abs((play[0] + play[2]) / 2 - size[0] / 2) > 12: failures.append("play is not in the middle")
if not ai or ai[2] > size[0] * .25: failures.append("no AI button on the left")
if not mute or mute[2] > size[0] * .25: failures.append("no mute button on the left")
if not (row[1] < n["Add audio"][1] < n["Add text"][1] < n["Split"][1]): failures.append("rows are in the wrong order")
print("gap layout:", {k: n.get(k) for k in ("Play", "AI Agent", "Mute all", "Add clip", "Add audio", "Add text", "Split")})

# 2 --- every video plays: start to end
step = size[0] * .5
for _ in range(7): scroll(step, 500)
box = area()   # worked out before: reading the screen takes longer than a clip lasts
tap("^Play$"); time.sleep(2); a = seen("play-one", box); time.sleep(4); b = seen("play-two", box); time.sleep(4); c = seen("play-three", box)
print("gap playing: differences", round(far(a, b)), round(far(b, c)))
# The first video changes little from one second to the next, so the clock is checked too.
clocks = [t for t, _ in nodes() if re.match(r"^\d\d:\d\d / ", t)]; print("gap clock after playing:", clocks)
if far(a, b) + far(b, c) < 8: failures.append("the preview does not move on")
wait("^Play$", 90)

# 3 --- mute the second video (5 to 10 s)
while where() >= 9: scroll(size[0] * .3)
print("gap muting at", where(), "s"); tap("^Mute all$"); time.sleep(1)
if not [t for t, _ in nodes() if t == "Unmute all"]: failures.append("mute all does not show")
tap("^Unmute all$"); time.sleep(1); tool("Mute")
if not [t for t, _ in nodes() if t == "Unmute"]: failures.append("mute of one clip does not show")
ruler()
shot("muted")

# 4 --- transitions, one on each seam
def seam(i):
    for _ in range(8):
        hit = [b for t, b in nodes() if re.match(f"Seam {i}", t) and b[0] > size[0] * .18 and b[2] < size[0] * .85]
        if hit: press(hit[0]); time.sleep(4); return
        scroll(size[0] * .3 if where() > i * 5 else -size[0] * .3)
    raise SystemExit(f"FAILED: seam {i} cannot be reached")
ruler(); seam(1); time.sleep(12)
# Every card rests on its first and last picture for a moment, longer while the phone is busy: more than two looks.
seen("transitions-1")
for i in range(2, 6): time.sleep(.9); shot(f"transitions-{i}")
grid = [b for t, b in nodes() if t in ("Mix", "Fade black", "Fade white", "Slide")]
x0, y0 = min(b[0] for b in grid), min(b[1] for b in grid); x1, y1 = max(b[2] for b in grid), max(b[3] for b in grid)
tiles = [sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{f}", "-vf", f"crop={x1-x0}:{y1-y0}:{x0}:{y0},scale=80:40,format=gray", "-f", "rawvideo", "-", binary=True)
         for f in sorted(os.listdir(OUT)) if "-transitions-" in f]
moved = max(far(tiles[0], t) for t in tiles[1:]); print("gap transition previews move by", round(moved, 1), "contrast", max(tiles[0]) - min(tiles[0]))
if moved < .7: failures.append("the transition previews stand still")
if [t for t, _ in nodes() if t == "None"] == []: failures.append("no None tile")
tap("^Mix$"); time.sleep(4); seen("mix"); tap("^Done$"); time.sleep(2)
seam(2); pick("iris"); time.sleep(3); seen("iris"); tap("^Done$"); time.sleep(2)
print("gap seams:", [t for t, _ in nodes() if t.startswith("Seam")])

# 5 --- overlay on the first video: Screen, bigger, turned, cropped, two keyframes
for _ in range(7): scroll(step, 500)
scroll(-size[0] * .2)
tool("Overlay"); choose("disc.mp4"); time.sleep(10); settle(16); before = seen("overlay-black-box")
drag(wait("^Resize and rotate$")[0][1], size[0] * .12, size[0] * .05); bigger = seen("overlay-resized")
if far(before, bigger) < 1: failures.append("the corner handle does nothing")
x, t, w, h = area()
adb("shell", f"input swipe {int(x + w/2)} {int(t + h/2)} {int(x + w/2)} {int(t + h*.33)} 900"); time.sleep(4); seen("overlay-moved")
tool("Crop"); drag(wait("^Crop left edge$")[0][1], size[0] * .06, 0); seen("overlay-cropped"); tap("^Done$"); time.sleep(2)
tool("Blend"); tap("^Screen$"); time.sleep(4); screen = seen("overlay-screen"); tap("^Done$"); time.sleep(2)
tap("^Add keyframe$"); time.sleep(3); shot("keyframe-1")
if not [q for q, _ in nodes() if q == "Remove keyframe"]: failures.append("the keyframe button does not change")
time.sleep(4); start = where()
scroll(-size[0] * .28); x, t, w, h = area()
knob = wait("^Resize and rotate$")[0][1]
adb("shell", f"input swipe {int(x + w*.5)} {int(t + h*.33)} {int(x + w*.5)} {int(t + h*.66)} 900"); time.sleep(4)
moved = seen("keyframe-2"); there = where()
if len([q for q, _ in nodes() if q.startswith("Keyframe at")]) < 2: failures.append("the second keyframe was not made")

# ... and two more videos as overlays, on the second and the third video
for name, second, mode in (("one.mp4", 7, "Screen"), ("two.mp4", 11, "Multiply")):
    ruler()
    for _ in range(8):
        if where() >= second: break
        scroll(-size[0] * .28)
    tool("Overlay"); choose(name); time.sleep(10); settle(16); a = seen(f"{name[:3]}-added")
    drag(wait("^Resize and rotate$")[0][1], size[0] * .05, size[0] * .05); b = seen(f"{name[:3]}-resized")
    tool("Crop"); drag(wait("^Crop bottom edge$")[0][1], 0, -size[0] * .07); c = seen(f"{name[:3]}-cropped"); tap("^Done$"); time.sleep(2)
    tool("Blend"); tap(f"^{mode}$"); time.sleep(4); d = seen(f"{name[:3]}-blended")
    bar = wait("^Opacity 100%$|^100%$")[0][1]; line_y = (bar[1] + bar[3]) // 2
    adb("shell", f"input swipe {int(size[0]*.785)} {line_y} {int(size[0]*.62)} {line_y} 900"); time.sleep(3)
    opaque = [q for q, _ in nodes() if re.search(r"\d+%$", q)]; seen(f"{name[:3]}-opacity"); tap("^Done$"); time.sleep(2)
    print("gap overlay", name, "changes: resize", round(far(a, b), 1), "blend", round(far(c, d), 1), "opacity", opaque[:2])
    if far(a, b) < .8 or far(c, d) < .8 or any(q.endswith("100%") for q in opaque[:1]): failures.append(f"overlay {name}: an edit has no effect")
    tap("^Add keyframe$"); time.sleep(8); scroll(-size[0] * .2); x, t, w, h = area()
    adb("shell", f"input swipe {int(x + w/2)} {int(t + h/2)} {int(x + w/2)} {int(t + h*.75)} 900"); time.sleep(4); seen(f"{name[:3]}-keyframe")
    if len([q for q, _ in nodes() if q.startswith("Keyframe at")]) < 2: failures.append(f"overlay {name}: the second keyframe was not made")
ruler(); shot("timeline-done")

# Android rebuilds the screen when the phone's colours change: the open project must stay as it is
kept = [q for q, _ in nodes() if re.match(r"\d\d:|Layer|Clip", q)]
adb("logcat", "-c")
adb("shell", """settings put secure theme_customization_overlay_packages '{"android.theme.customization.system_palette":"B00020","android.theme.customization.accent_color":"B00020"}'"""); time.sleep(15)
print("gap screen rebuilt:", len([l for l in adb("logcat", "-d", check=False).splitlines() if "relaunch" in l and "kineo" in l]), "times")
settle(16); seen("after-rebuild")
now = [q for q, _ in nodes() if re.match(r"\d\d:|Layer|Clip", q)]
if now != kept: failures.append(f"the project changed when Android rebuilt the screen: {kept} -> {now}")

# 6 --- AI agent without a server says what is missing
tap("^AI Agent$"); time.sleep(3); shot("agent")
if not [q for q, _ in nodes() if "Connect your server first" in q]: failures.append("the agent does not say what it needs")
tap("^AI settings$"); time.sleep(2); shot("agent-server")
if not [q for q, _ in nodes() if "What it costs" in q]: failures.append("the guide does not start with the cost")
tap("^Done$"); time.sleep(1)

# 7 --- blurred background and a filter, then export
tool("Aspect ratio"); tap("^Blurred video$"); time.sleep(4); tap("^Done$"); time.sleep(1); ruler()
final = {}
for _ in range(8): scroll(step, 500)
for k in range(7):
    scroll(-size[0] * (.15 if k == 0 else .3)); final[k] = (where(), seen(f"final-{k}"))
tap("^Export$"); wait("Frame rate"); time.sleep(1); tap("about .*B")
done = wait(r"Saved to your gallery|did not finish", 900)
if "did not" in done[0][0]: diagnose(); raise SystemExit("FAILED: export")
adb("pull", adb("shell", "find /sdcard/ -name 'Cutvex_*.mp4'").split()[-1], f"{OUT}/export.mp4")
ffmpeg("-i", f"{OUT}/export.mp4", "-vf", "fps=2,scale=-2:300,tile=14x2", "-frames:v", "1", f"{OUT}/export-frames.png")
info = json.loads(sh("ffprobe", "-v", "error", "-show_streams", "-of", "json", f"{OUT}/export.mp4"))["streams"]
print("stream:", [(s["codec_name"], s.get("width"), s.get("height"), s["duration"]) for s in info])
crop = "crop=iw*.94:ih*.94,"
raw = sh("ffmpeg", "-v", "error", "-i", f"{OUT}/export.mp4", "-vf", crop + "scale=27:48:flags=area,format=gray", "-fps_mode", "passthrough", "-f", "rawvideo", "-", binary=True)
film = [raw[i:i + 1296] for i in range(0, len(raw) - 1295, 1296)]; fps = 30
print("gap frames:", len(film), "darkest frame:", min(max(f) for f in film))
if min(max(f) for f in film) < 60: failures.append("the export has black frames")
for k, (s, view) in final.items():
    d = min(far(view, f) for f in film[max(0, (s - 1) * fps):(s + 2) * fps])
    print("gap preview", k, "at", s, "s differs from the export by", round(d, 1))
    # The playhead may stand between two frames of the export: in a quick transition these two differ a lot from each other.
    near = min(range(max(0, (s - 1) * fps), min(len(film), (s + 2) * fps)), key=lambda i: far(view, film[i]))
    step = max(far(film[near], film[i]) for i in (max(0, near - 1), min(len(film) - 1, near + 1)))
    if d > 14 + step / 2: failures.append(f"preview and export differ at {s} s: {d:.0f}, one frame is {step:.0f}")


def loud(a, b):
    r = subprocess.run(["ffmpeg", "-ss", str(a), "-t", str(b - a), "-i", f"{OUT}/export.mp4", "-af", "volumedetect", "-vn", "-f", "null", "-"], capture_output=True, text=True).stderr
    return float(re.search(r"mean_volume: (\S+)", r)[1])
levels = [loud(1, 4), loud(5.2, 6.6), loud(10.5, 13)]
print("gap loudness of the three videos in dB:", levels)
if levels[1] > -60 or min(levels[0], levels[2]) < -40: failures.append(f"mute is wrong in the export: {levels}")
# With Mix, a frame in the middle of the seam lies between its neighbours.
m = int(4.75 * fps); mid = min((film[i] for i in range(m - 9, m + 10)), key=lambda f: abs(far(f, film[m - 24]) - far(f, film[m + 24])))
print("gap mix: to the first", round(far(mid, film[m - 24]), 1), "to the second", round(far(mid, film[m + 24]), 1), "apart", round(far(film[m - 24], film[m + 24]), 1))
if min(far(mid, film[m - 24]), far(mid, film[m + 24])) < 4: failures.append("Mix is not in the export")

# 8 --- a phone that refuses every effect still shows the video
tap("^Back to editor$"); time.sleep(3)
if [q for q, _ in nodes() if "This phone cannot draw" in q]: failures.append("an effect does not work"); crashes()
tap("^Close project$"); wait("Recent projects"); time.sleep(2)
adb("shell", f"am force-stop {APP}")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity --es refuseShaders blur.frag,look.frag,smart.frag,motion.frag,transition.frag,layer.frag,video.frag")
tap("^Open project", 40); wait("^Clip "); time.sleep(14)
for k in range(4): seen(f"refused-{k}"); scroll(size[0] * .45)
if not [q for q, _ in nodes() if "This phone cannot draw" in q]: failures.append("nothing says that effects are missing")
tap("^Play$"); time.sleep(3); seen("refused-playing")
crashed = crashes()
print("crashes:", crashed)
print("\n".join(l[-150:] for l in adb("logcat", "-d", "-s", "Cutvex", check=False).splitlines()[-40:]))
assert not crashed and not failures, failures
print("PHONE TEST PASSED")
