"""The panels over the timeline, with three videos and a photo of a person: typing, captions from real speech, subtitle file,
effects, filters, transitions with strength, masks, keyframes, removing the background, and how smoothly it all runs.
What the preview shows is compared with the exported file."""
from phone import *

here = os.path.dirname(os.path.abspath(__file__))
person = f"{here}/person.jpg"   # NASA, public domain
move = "scale=1440:1440,crop=1080:1080:x='180+170*sin(t*1.3)':y='150+60*cos(t)',format=yuv420p"
ffmpeg("-loop", "1", "-r", "30", "-i", person, "-i", f"{here}/english.m4a", "-t", "11", "-vf", move, "-c:v", "libx264", "-c:a", "aac", "talk.mp4")
ffmpeg("-f", "lavfi", "-i", "gradients=s=1280x720:r=30:d=7:c0=orange:c1=navy:c2=teal:n=3:speed=0.05", "-i", f"{here}/italian.m4a", "-t", "7", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "sea.mp4")
ffmpeg("-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=30:d=6", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-g", "60", "bars.mp4")
sh("cp", person, "person.jpg")
install("talk.mp4", "sea.mp4", "bars.mp4", "person.jpg")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); time.sleep(1); shot("splash")
tap("New Video", 60); shot("gallery"); choose("talk.mp4", "sea.mp4", "bars.mp4")
row = wait(r"^Clip 3", 90)[0][1]; time.sleep(6); y = row[1] + 25


def region():
    """The part of the screen between the top and the buttons, where the video is."""
    b = [q[1] for t, q in nodes() if t in ("Play", "Pause", "Done")]
    return 0, int(size[1] * .115), size[0], min(b) - 12 - int(size[1] * .115)


def view(name, box=None):
    shot(name); x, t, w, h = box or region()
    raw = sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{shots_now():02d}-{name}.png", "-vf", f"crop={w}:{h}:{x}:{t},scale=36:36:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    if max(raw) < 50: failures.append(f"{name}: the video is black")
    return raw


def where(): t = wait(r"^\d\d:\d\d / ")[0][0]; return int(t[3:5])
def scroll(px, ms=900):
    a = size[0] * (.78 if px < 0 else .24)
    adb("shell", f"input swipe {int(a)} {y} {int(a + px)} {y} {ms}"); time.sleep(2); settle(12)
ruler = none
def go(s):
    """Near a second of the video."""
    ruler()
    for _ in range(14):
        d = s - where()
        if d == 0: return
        scroll(-max(-.5, min(.5, d * .155)) * size[0])
def log(word): return [l.split("Cutvex")[-1] for l in adb("logcat", "-d", check=False).splitlines() if word in l]


def perf(name):
    print("gap", name, "|".join(log("played ")[-2:] + log("Cutvex speed")[-3:] + log("slow frame")[-2:] + log("preview now")[-1:]), flush=True)


# 1 --- how smooth: play all, then drag quickly to and fro
go(0); tap("^Play$"); time.sleep(12); tap("^Pause$|^Play$"); time.sleep(2); perf("playing")
adb("logcat", "-c")
for k in range(6): adb("shell", f"input swipe {int(size[0]*(.8 if k%2 else .25))} {y} {int(size[0]*(.25 if k%2 else .8))} {y} 700")
time.sleep(3); view("after-scrubbing"); perf("scrubbing")

# 2 --- typing: the video stays large above the keyboard
go(2); tool("Text"); tap("^Add text$"); time.sleep(5); view("typing", (0, int(size[1] * .05), size[0], int(size[1] * .25)))
field = [b for t, b in nodes() if t.startswith("FIELD")][0]
print("gap typing: the field begins at", round(field[1] / size[1], 2), "of the height; keyboard", "mInputShown=true" in adb("shell", "dumpsys input_method", check=False))
if field[1] < size[1] * .38: failures.append("typing: too little room for the video")
adb("shell", "input text Mare"); time.sleep(3); shot("typed"); tap("^Font$"); time.sleep(3); shot("fonts"); tap("^Headline$"); time.sleep(2); view("font-chosen"); tap("^Done$"); time.sleep(1)
if not [t for t, _ in nodes() if t.startswith("Layer 1")]: failures.append("the text is not in the timeline")

# 3 --- captions, made on the phone, in two languages one after the other
ruler(); adb("logcat", "-c"); tool("Captions"); time.sleep(1); shot("captions-form"); began = time.time(); tap("^Create captions$"); time.sleep(4); shot("captions-listening")
wait(r"^Edit words|Nobody seems", 900); print("gap captions took", round(time.time() - began), "s", log("speech:")); time.sleep(6); shot("captions-style-first"); tap("^Edit words"); time.sleep(2); shot("captions-lines")
said = " ".join(t for t, _ in nodes())
print("gap captions:", [t for t, _ in nodes() if t][:24])
if "country" not in said.lower() and "fellow" not in said.lower(): failures.append("the English words were not recognised")
if "Layer 2" not in said and "sole" not in said and "tutti" not in said: print("gap the Italian lines are further down")
tap("^Style\\n"); time.sleep(1); tap("^Word box$"); time.sleep(3); view("captions-style"); tap("^More\\n"); time.sleep(1); [(tap(f"^{q}$"), time.sleep(9), shot("cards-" + q.split()[0].lower())) for q in ("Font", "Colours", "Animation", "Effects", "Background")]; tap("^Position\\n"); time.sleep(1); tap("^Top$"); time.sleep(3); view("captions-top"); tap("^Bottom$"); time.sleep(2)
tap("^More\\n"); time.sleep(1); tap("^File$"); time.sleep(1); tap("^Save as .srt"); time.sleep(5); shot("srt"); tap("^(SAVE|Save)$"); time.sleep(4)
srt = adb("shell", "cat /sdcard/Download/Cutvex*.srt /sdcard/Documents/Cutvex*.srt /sdcard/Cutvex*.srt", check=False)
print("gap srt:", repr(srt[:420]))
if "-->" not in srt or "country" not in srt.lower() and "fellow" not in srt.lower(): failures.append("the subtitle file is not right")
tap("^Done$"); time.sleep(1)

# 4 --- effects, filters, a transition with half strength
def same(a, b): return far(a, b) < 1.2
go(2); tool("Effects"); time.sleep(9); a = shot("effects-1"); time.sleep(.7); shot("effects-2"); before = view("before-effect"); pick("neon", "Neon lines"); tap("^Pause$|^Play$"); time.sleep(3); neon = view("effect-neon"); tap("^Done$"); time.sleep(1)
if same(before, neon): failures.append("the effect does not show")
go(13); tool("Effects"); pick("tape"); tap("^Done$"); time.sleep(1); view("effect-tape")
go(20); tool("Effects"); pick("mirror"); tap("^Done$"); time.sleep(1); view("effect-mirror")
go(13); tool("Filters"); time.sleep(8); shot("filters"); a = view("before-filter"); pick("noir"); tap("^Apply to all$"); time.sleep(3); b = view("filter-all"); tap("^Done$"); time.sleep(1); tap("^Undo$"); time.sleep(2)
if same(a, b): failures.append("the filter does not show")
go(11); hit = [b for t, b in nodes() if t.startswith("Seam 1")]
if hit: press(hit[0]); time.sleep(8); shot("transitions"); pick("spin"); tap("^Length"); time.sleep(1); shot("transition-strength"); tap("^Done$"); time.sleep(2)

# 5 --- the photo of a person as a layer: background away, circle mask, two keyframes with easing
go(15); tool("Overlay"); choose("person.jpg"); time.sleep(8); settle(16); a = view("person")
tool("Remove BG"); tap("^Remove background$"); time.sleep(9); settle(); b = view("person-cut"); tap("^Done$"); time.sleep(1)
if same(a, b): failures.append("the background of the photo stays")
tool("Mask"); tap("^Circle$"); time.sleep(3); shot("mask-circle"); up = (size[0] // 2, int(size[1] * .3))
adb("shell", f"input swipe {up[0]} {up[1]} {up[0]} {up[1] - 60} 700"); time.sleep(3); tap("^Invert$"); time.sleep(2); shot("mask-inverted"); tap("^Invert$"); time.sleep(1)
tap("^Mirror$"); time.sleep(2); shot("mask-mirror"); tap("^Linear$"); time.sleep(2); shot("mask-linear"); tap("^None$"); time.sleep(1); tap("^Done$"); time.sleep(1)
tool("Keyframe"); shot("keyframes"); tap("^Add keyframe$"); time.sleep(2); tap("^Done$"); time.sleep(1); scroll(-size[0] * .3)
tool("Keyframe"); tap("^Add keyframe$"); time.sleep(2); tap("^Previous keyframe$"); time.sleep(3); tap("^Bounce$"); time.sleep(2); shot("keyframe-easing")
if not [t for t, _ in nodes() if t == "Keyframes: 2"]: failures.append("two keyframes were not made")
tap("^Done$"); time.sleep(1)
# ... and the background of the talking person in the video
go(5); tool("Remove BG"); a = view("video-person"); tap("^Remove background$"); time.sleep(9); settle(); b = view("video-person-cut"); tap("^Done$"); time.sleep(1)
if same(a, b): failures.append("the background of the video stays")
adb("logcat", "-c"); tap("^Play$"); time.sleep(5); view("cut-playing"); tap("^Pause$|^Play$"); time.sleep(2); perf("playing with people cut out")

# 6 --- mute, then export and compare
tap("^Mute all$"); time.sleep(1); shot("muted")
if not [t for t, _ in nodes() if t == "Unmute all"]: failures.append("mute all does not show")
tap("^Unmute all$"); time.sleep(1); ruler()
final = {}; box = region()   # the screen changes when the export opens
for s in (1, 4, 8, 13, 16, 20): go(s); time.sleep(2); final[s] = view(f"final-{s}")
adb("logcat", "-c")
tap("^Export$"); wait("Frame rate"); time.sleep(1); shot("export"); began = time.time(); tap("about .*B")
done = wait(r"Saved to your gallery|did not finish", 1500)
if "did not" in done[0][0]: diagnose(); raise SystemExit("FAILED: export")
print("gap export took", round(time.time() - began), "s")
adb("pull", adb("shell", "find /sdcard/ -name 'Cutvex_*.mp4'").split()[-1], f"{OUT}/export.mp4")
ffmpeg("-i", f"{OUT}/export.mp4", "-vf", "fps=1.2,scale=-2:300,tile=14x2", "-frames:v", "1", f"{OUT}/export-frames.png")
info = json.loads(sh("ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", f"{OUT}/export.mp4"))
print("stream:", [(s["codec_name"], s.get("profile"), s.get("width"), s.get("height"), s["duration"], s.get("bit_rate")) for s in info["streams"]])
W, H = next((int(x["width"]), int(x["height"])) for x in info["streams"] if x["codec_type"] == "video")
crashed = crashes(); print("crashes:", crashed)
print("\n".join(l[-170:] for l in adb("logcat", "-d", "-s", "Cutvex", check=False).splitlines()[-30:]))
# The canvas has the same place in every shot; some videos leave black bars in it. The largest picture shows the whole canvas.
def bounds(s):
    name = next(f for f in sorted(os.listdir(OUT)) if f.endswith(f"-final-{s}.png"))
    raw = sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{name}", "-vf", f"crop=iw:{box[3]}:0:{box[1]},scale=180:-2:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    n = len(raw) // 180
    rows = [r for r in range(n) if max(raw[r * 180:(r + 1) * 180]) > 40]; cols = [c for c in range(180) if max(raw[r * 180 + c] for r in range(n)) > 40]
    return name, rows[0], rows[-1] + 1, cols[0], cols[-1] + 1
found = {s: bounds(s) for s in final}; k = size[0] / 180
top, low = min(f[1] for f in found.values()) * k, max(f[2] for f in found.values()) * k
left, right = min(f[3] for f in found.values()) * k, max(f[4] for f in found.values()) * k
print("gap canvas on the screen:", [round(v) for v in (left, top, right, low)], "film", W, H)
for s in final:
    # The edges of the canvas are only known to a few points, so the closest of some nearby cuts counts.
    cut = lambda dx, dy: sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{found[s][0]}", "-vf", f"crop={int(right-left)}:{int(right-left)}:{int(left)+dx}:{int(box[1]+top)+dy},scale=32:32:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    mine = [(dx, dy, cut(dx, dy)) for dx in (-4, 0, 4) for dy in (-16, -8, 0, 8, 16)]
    film = sh("ffmpeg", "-v", "error", "-ss", str(max(0, s - .5)), "-t", "2.4", "-i", f"{OUT}/export.mp4", "-vf", "scale=32:32:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    d, at, dx, dy = min((far(m, film[i:i + 1024]), i // 1024, dx, dy) for dx, dy, m in mine for i in range(0, len(film) - 1023, 1024))
    print("gap preview at", s, "s differs from the export by", round(d, 1), "at", round(max(0, s - .5) + at / 30, 2), "s, moved by", dx, dy)
    if d > 14: failures.append(f"preview and export differ at {s} s: {d:.0f}")
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
