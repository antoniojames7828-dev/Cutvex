"""The recognition and sound tools on real footage: people, a face, cars and real speech, spoiled on purpose where a tool should repair it.
Each result is measured in the exported file. Footage: github.com/intel-iot-devkit/sample-videos (CC BY 4.0), the photo is NASA's."""
import math, random, urllib.request
from phone import *
sh(sys.executable, "-m", "pip", "install", "-q", "opencv-python-headless<5", "numpy", "scipy")
import site; sys.path.append(site.getusersitepackages())
import cv2, numpy as np
here = os.path.dirname(os.path.abspath(__file__)); os.makedirs("files", exist_ok=True)
footage("face-demographics-walking", "head-pose-face-detection-female", "car-detection")
R = random.Random(3)


def frames(f, start=0, length=None, w=640, h=360, every=1):
    raw = sh("ffmpeg", "-v", "error", "-ss", str(start), *(["-t", str(length)] if length else []), "-i", f, "-vf", f"scale={w}:{h}", "-pix_fmt", "bgr24", "-f", "rawvideo", "-", binary=True)
    return np.frombuffer(raw, "u1").reshape(-1, h, w, 3)[::every]


def make(name, src, at, change=None, seconds=5, fps=30, sound="sine=300:d=6"):
    """A piece of real footage, changed frame by frame."""
    f = frames(f"files/{src}.mp4", at, seconds + 1, 640, 360); rate = 30 * len(f) / ((seconds + 1) * 30)
    p = subprocess.Popen(["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-s", "640x360", "-pix_fmt", "bgr24", "-r", str(fps), "-i", "-", "-f", "lavfi", "-i", sound, "-t", str(seconds),
                          "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "17", "-maxrate", "8M", "-bufsize", "8M", "-g", "30", "-c:a", "aac", "-shortest", name], stdin=subprocess.PIPE)
    for i in range(int(seconds * fps)):
        im = f[min(len(f) - 1, int(i / fps * rate))]; p.stdin.write((change(im, i) if change else im).astype("u1").tobytes())
    p.stdin.close(); p.wait()


walk = [0, 0, 0]
def shake(im, i):
    for k, s in enumerate((4.5, 3.5, .5)): walk[k] = walk[k] * .75 + R.gauss(0, s)
    m = cv2.getRotationMatrix2D((320, 180), walk[2], 1.12); m[0, 2] += walk[0]; m[1, 2] += walk[1]
    return cv2.warpAffine(im, m, (640, 360), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
def lamp(im, i): return np.clip(im * (1 + .16 * math.sin(i * 2.4)), 0, 255)
G = np.random.default_rng(1)
def noise(im, i): return np.clip(im + G.normal(0, 17, im.shape), 0, 255)
make("shaky.mp4", "face-demographics-walking", 1, shake); make("lamp.mp4", "head-pose-face-detection-female", 20, lamp); make("face.mp4", "head-pose-face-detection-female", 60)
make("noisy.mp4", "head-pose-face-detection-female", 40, noise); make("clean.mp4", "head-pose-face-detection-female", 40); make("body.mp4", "face-demographics-walking", 5)
make("cars.mp4", "car-detection", 5, fps=10, seconds=4)
ORDER = ["shaky.mp4", "lamp.mp4", "face.mp4", "noisy.mp4", "body.mp4", "cars.mp4"]
open("swap.cube", "w").write("TITLE \"Swap\"\nLUT_3D_SIZE 2\n" + "\n".join(f"{b} {g} {r}" for b in (0, 1) for g in (0, 1) for r in (0, 1)))   # red and blue change places
adb("push", "swap.cube", "/sdcard/Download/swap.cube")
install(*ORDER, "clean.mp4", f"{here}/person.jpg")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); tap("New Video", 60); choose(*ORDER); line_up("^Clip 6"); time.sleep(5)


def smart(second, name, tab="Picture", wait_for=None, seconds=120):
    go(second); tool("Smart"); time.sleep(1)
    tap(f"^{tab}\\n"); time.sleep(1); press(reach(name)); time.sleep(2)
    if wait_for: wait(wait_for, seconds)
    else:   # until the wheel is gone
        for _ in range(seconds // 3):
            if [1 for t, _ in nodes() if t == "Remove"]: break
            time.sleep(3)
    time.sleep(2); shot(re.sub(r"\W+", "-", name)); tap("^Done$"); time.sleep(1.5)
    bad = [t for t, _ in nodes() if re.search("No |not |cannot|too short", t) and len(t) > 12]
    if bad: print("gap said after", name, ":", bad[:2])


# ---- pictures
smart(2, "^Steady the camera"); smart(7, "^Remove flicker"); smart(12, "^Smooth skin", "People"); smart(22, "^Shape the body", "People")
go(17); tool("Smart"); tap("^Picture\\n"); time.sleep(1); b = reach("^Less noise", 12); y = (b[1] + b[3]) // 2
adb("shell", f"input swipe {int(size[0]*.36)} {y} {int(size[0]*.72)} {y} 700"); time.sleep(3); shot("less-noise"); print("gap noise slider:", [t for t, _ in nodes() if "noise" in t.lower()]); tap("^Done$"); time.sleep(1)
go(26); tool("Speed"); tap("^0.5x$"); time.sleep(2); tap("^Done$"); smart(26, "^Smooth slow motion", wait_for="^Smooth slow motion", seconds=5)
# a sticker that follows the car
go(27); tool("Stickers"); tap("🔥|😀"); time.sleep(3); shot("sticker-on-car")
tool("Adjust"); time.sleep(1); print("gap adjust tabs:", [t for t, _ in nodes() if "\n" in t][:9]); shot("adjust"); tap("^Done$"); time.sleep(1)
film = export("tools"); total = float(sh("ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", film)); print("gap film", total, "s")


def part(k, length=4.4): return frames(film, k * 5 + .3, length)
def source(f, length=4.4): return frames(f, .3, length)


def shaking(f):
    """How much the whole picture jumps from one frame to the next, in pixels, and how much it tilts."""
    g = [cv2.cvtColor(x, cv2.COLOR_BGR2GRAY) for x in f]; d = []
    for a, b in zip(g, g[1:]):
        p = cv2.goodFeaturesToTrack(a, 150, .01, 12); q, ok, _ = cv2.calcOpticalFlowPyrLK(a, b, p, None); m, _ = cv2.estimateAffinePartial2D(p[ok == 1], q[ok == 1])
        if m is not None: d.append((m[0, 2] + m[0, 0] * 320 + m[0, 1] * 180 - 320, m[1, 2] + m[1, 0] * 320 + m[1, 1] * 180 - 180, math.degrees(math.atan2(m[1, 0], m[0, 0]))))
    d = np.array(d); jerk = np.diff(d, axis=0); return float(np.hypot(jerk[:, 0], jerk[:, 1]).mean()), float(abs(jerk[:, 2]).mean())
def verdict(name, before, after, good): print(f"gap MEASURED {name}: {before} -> {after} {'GOOD' if good else 'BAD'}", flush=True); (None if good else failures.append(name))

a, b = shaking(source("shaky.mp4")), shaking(part(0)); verdict("steady (jumps in pixels, tilt in degrees)", np.round(a, 2), np.round(b, 2), b[0] < a[0] * .55 and b[1] < a[1] * .75)
light = lambda f: float(np.abs(np.diff(f.reshape(len(f), -1).mean(1))).mean()); a, b = light(source("lamp.mp4")), light(part(1)); verdict("flicker (change of light each frame)", round(a, 2), round(b, 2), b < a * .35)
faces = cv2.CascadeClassifier(cv2.data.haarcascades + "haarcascade_frontalface_default.xml")
def skin(f):
    out = []
    for x in f[::15]:
        g = cv2.cvtColor(x, cv2.COLOR_BGR2GRAY); r = faces.detectMultiScale(g, 1.1, 5)
        for (u, v, w, h) in r[:1]: c = g[v + h // 2:v + h * 3 // 4, u + w // 5:u + w * 4 // 5]; out.append(cv2.Laplacian(c, cv2.CV_64F).var())
    return float(np.mean(out)) if out else 0
a, b = skin(source("face.mp4")), skin(part(2)); verdict("smooth skin (fine detail in the cheeks)", round(a, 1), round(b, 1), 0 < b < a * .8)
clean = source("clean.mp4"); n = source("noisy.mp4"); e = part(3); k = min(len(clean), len(n), len(e))
def level(a, b):
    """Phones and ffmpeg turn colours into numbers a little differently: only what is left after evening that out is noise."""
    p = np.c_[a.reshape(-1, 3), np.full(a.shape[0] * a.shape[1], 255)].astype("f4"); m = np.linalg.lstsq(p[::7], b.reshape(-1, 3)[::7].astype("f4"), rcond=None)[0]
    return (p @ m).reshape(a.shape).clip(0, 255).astype("u1")
psnr = lambda x: float(np.mean([max(cv2.PSNR(level(x[i], clean[j]), clean[j]) for j in range(max(0, i - 2), min(len(clean), i + 3))) for i in range(5, k - 5, 9)]))
a, b = psnr(n), psnr(e); verdict("less noise (dB against the clean video)", round(a, 1), round(b, 1), b > a + 2)
x, y_ = source("body.mp4"), part(4); cv2.imwrite(f"{OUT}/93-body.png", np.hstack([x[40], y_[40]])); d = float(np.abs(x[40].astype(int) - y_[40]).mean()); verdict("body shape (difference to the original)", 0, round(d, 2), d > 1.2)
slow = part(5, 7); same = lambda f: float(np.mean([np.abs(p.astype(int) - q).mean() < .6 for p, q in zip(f, f[1:])])); a = 1 - 1 / 6; b = same(slow); verdict("smooth slow motion (share of repeated frames)", round(a, 2), round(b, 2), b < .35)

# ---- faces: hidden with mosaic, then follow a car, then a .cube file
tap("^Close project$"); wait("Recent projects"); time.sleep(1); tap("New Video"); choose("face.mp4", "cars.mp4"); line_up("^Clip 2"); time.sleep(4)
smart(2, "^Hide faces with mosaic", "People")
go(6); tool("Overlay"); choose("person.jpg"); time.sleep(6); knob = wait("^Resize and rotate$")[0][1]; box = region()
adb("shell", f"input swipe {(knob[0]+knob[2])//2} {(knob[1]+knob[3])//2} {int(size[0]*.62)} {int(box[1]+box[3]*.56)} 900"); time.sleep(3); shot("photo-on-road")
tool("Smart"); tap("^Picture\\n"); time.sleep(1); press(reach("^Follow what is under it")); time.sleep(25); shot("following"); tap("^Done$"); time.sleep(1)
print("gap keyframes of the photo:", len([t for t, _ in nodes() if t.startswith("Keyframe at")]))
film = export("faces"); f = frames(film, .5, 4)
hits = sum(len(faces.detectMultiScale(cv2.cvtColor(x, cv2.COLOR_BGR2GRAY), 1.1, 6)) > 0 for x in f[::10]); was = sum(len(faces.detectMultiScale(cv2.cvtColor(x, cv2.COLOR_BGR2GRAY), 1.1, 6)) > 0 for x in source("face.mp4", 4)[::10])
verdict("hidden faces (frames where a face is still found)", was, hits, was > 3 and hits <= was * .15)
go(2); tool("Adjust"); time.sleep(1); shot("adjust-tabs")
for t, b in [(t, b) for t, b in nodes() if re.match("LUT", t)][:1]: press(b)
time.sleep(2); hit = [b for t, b in nodes() if t.startswith("Choose a .cube")]
if not hit:
    for t in [t for t, _ in nodes() if "\n" in t]: print("tab", repr(t))
else:
    press(hit[0]); time.sleep(6); shot("file-chooser"); found = [b for t, b in nodes() if "swap" in t]
    if found: press(found[0]); time.sleep(8)
    print("gap cube file found:", len(found), [t for t, _ in nodes() if "swap" in t][:2])
    shot("cube-chosen")
if [1 for t, _ in nodes() if t == "Done"]: tap("^Done$")
time.sleep(1); view("cube"); f = f"{OUT}/{shots_now():02d}-cube.png"; b_ = region()
px = np.frombuffer(sh("ffmpeg", "-v", "error", "-i", f, "-vf", f"crop={int(b_[2]*.12)}:20:{int(b_[2]*.46)}:{int(b_[1]+b_[3]*.55)},scale=1:1,format=rgb24", "-f", "rawvideo", "-", binary=True), "u1")[:3]
print("gap skin with red and blue swapped:", px); (None if int(px[2]) > int(px[0]) + 8 else failures.append("the .cube file does not change the colours"))

# ---- sound: speech in noise, a song with a voice in the middle, an equaliser and a voice effect; exported as mp4 and measured
speech = f"{here}/english.m4a"
ffmpeg("-i", speech, "-t", "8", "-ar", "48000", "-ac", "2", "speech.wav")
ffmpeg("-loop", "1", "-i", f"{here}/person.jpg", "-i", "speech.wav", "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.10:d=8:seed=4", "-filter_complex", "[1][2]amix=inputs=2:normalize=0[a]", "-map", "0", "-map", "[a]", "-t", "8", "-vf", "scale=720:720", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-b:a", "256k", "speak.mp4")
ffmpeg("-loop", "1", "-i", f"{here}/person.jpg", "-i", "speech.wav", "-f", "lavfi", "-i", "sine=440:d=8", "-f", "lavfi", "-i", "sine=660:d=8", "-filter_complex", "[2]volume=.5[l];[3]volume=.5[r];[l][r]join=inputs=2:channel_layout=stereo[m];[1][m]amix=inputs=2:normalize=0[a]", "-map", "0", "-map", "[a]", "-t", "8", "-vf", "scale=720:720", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-b:a", "256k", "song.mp4")
for f_ in ("speak.mp4", "song.mp4"): adb("push", f_, "/sdcard/DCIM/Camera/")
adb("shell", "content call --method scan_volume --uri content://media --arg external_primary"); time.sleep(3)
tap("^Close project$"); wait("Recent projects"); time.sleep(1); tap("New Video"); choose("speak.mp4", "song.mp4"); line_up("^Clip 2"); time.sleep(4)
go(3); tool("Volume"); time.sleep(1); press(reach("^Reduce noise")); wait("^Reduce noise[^~]*Done", 180); time.sleep(1); shot("reduce-noise")
def cleaned():   # what the project says about the sound, straight from the phone
    time.sleep(3); return len(re.findall(r'"file":\s*"[^"]*/noise\d+', adb("shell", f"cat $(ls -t /data/data/{APP}/app_flutter/projects/*/draft.json | head -1)")))
on = cleaned(); press(reach("^Reduce noise")); off = cleaned(); shot("reduce-noise-off"); press(reach("^Reduce noise")); again = cleaned()
print("gap MEASURED the switch: on, off, on =", on, off, again, "GOOD" if (on, off, again) == (1, 0, 1) else "BAD"); (failures.append("the noise switch does not go back") if (on, off, again) != (1, 0, 1) else None)
tap("^Done$"); time.sleep(1.5)
go(11); tool("Volume"); time.sleep(1); press(reach("^More$")); time.sleep(1); press(reach("^Keep only the music")); wait("^Turn off$", 180); time.sleep(1); shot("only-music"); tap("^Done$"); time.sleep(1.5)
film = export("sound")
def sound(f, start, length, rate=16000): return np.frombuffer(sh("ffmpeg", "-v", "error", "-ss", str(start), "-t", str(length), "-i", f, "-ac", "1", "-ar", str(rate), "-f", "f32le", "-", binary=True), "f4")
quiet = lambda x: 20 * math.log10(np.percentile([np.sqrt((x[i:i + 800] ** 2).mean()) for i in range(0, len(x) - 800, 800)], 8) + 1e-7); loud = lambda x: 20 * math.log10(np.percentile([np.sqrt((x[i:i + 800] ** 2).mean()) for i in range(0, len(x) - 800, 800)], 90) + 1e-7)
a, b = sound("speak.mp4", .3, 7), sound(film, .3, 7); verdict("noise in speech (dB between voice and pauses)", round(loud(a) - quiet(a), 1), round(loud(b) - quiet(b), 1), loud(b) - quiet(b) > loud(a) - quiet(a) + 6)
def tone(x, hz): s = np.abs(np.fft.rfft(x * np.hanning(len(x)))); k = int(hz * len(x) / 16000); return s[k - 3:k + 4].max() / (s.sum() / len(s))
def voice(x): s = np.abs(np.fft.rfft(x)) ** 2; f_ = np.fft.rfftfreq(len(x), 1 / 16000); keep = (f_ > 150) & (f_ < 3500) & (abs(f_ - 440) > 12) & (abs(f_ - 660) > 12); return s[keep].sum() / s.sum()
a, b = sound("song.mp4", .5, 6.5), sound(film, 8.5, 6.5); verdict("keep only the music (share of the voice)", round(voice(a), 3), round(voice(b), 3), voice(b) < voice(a) * .35)
crashed = crashes(); print("crashes:", crashed); print("\n".join(l[-170:] for l in adb("logcat", "-d", "-s", "Cutvex", check=False).splitlines()[-25:]))
assert not crashed and not failures, failures
print("PHONE TEST PASSED")
