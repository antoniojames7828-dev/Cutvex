"""The tools that were only partly done, tried on real footage and sound and measured in the exported film:
sound: eight voice effects, equaliser, music lower under speech. picture: follow the face into 9:16, lamp, motion blur, sharp enlarging.
edit: the whole video polished, two languages, an own font, the microphone. Footage: github.com/intel-iot-devkit/sample-videos (CC BY 4.0)."""
import math
from phone import *
sh(sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", "opencv-python-headless<5", "numpy", "scipy", check=False)
import site; sys.path.append(site.getusersitepackages())
import cv2, numpy as np
here = os.path.dirname(os.path.abspath(__file__)); PART = sys.argv[2]
def verdict(name, text, good): print(f"gap MEASURED {name}: {text} {'GOOD' if good else 'BAD'}", flush=True); (None if good else failures.append(name))
def bare(c, **k):
    c = json.loads(json.dumps(c)); c.pop("transition", None); c.update(k); return c
def row(kind, clips): return {"kind": kind, "muted": False, "hidden": False, "clips": clips}
def full(name="film", res="1080p"):
    tap("^Export$"); wait("Frame rate"); time.sleep(1); tap(f"^{res}"); time.sleep(.5); tap("about .*B"); wait("Saved to your gallery|did not finish", 1500)
    newest = adb("shell", "ls -t $(find /sdcard/ -name 'Cutvex_*.mp4')").split()[0]; adb("pull", newest, f"{OUT}/{name}.mp4"); tap("^Back to editor$"); time.sleep(2); return f"{OUT}/{name}.mp4"
def sound(f, start, length, rate=48000): return np.frombuffer(sh("ffmpeg", "-v", "error", "-ss", str(start), "-t", str(length), "-i", f, "-ac", "1", "-ar", str(rate), "-f", "f32le", "-", binary=True), "f4")
def frames(f, start, length, w, h, every=1): return np.frombuffer(sh("ffmpeg", "-v", "error", "-ss", str(start), "-t", str(length), "-i", f, "-vf", f"scale={w}:{h}", "-pix_fmt", "bgr24", "-f", "rawvideo", "-", binary=True), "u1").reshape(-1, h, w, 3)[::every]
def level(x): return 20 * math.log10(np.sqrt((x ** 2).mean()) + 1e-8)
def tone(x, hz): s = np.abs(np.fft.rfft(x * np.hanning(len(x)))) / len(x) * 4; k = int(hz * len(x) / 48000); return 20 * math.log10(s[max(0, k - 8):k + 9].max() + 1e-9)
def part_of(x, lo, hi): s = np.abs(np.fft.rfft(x)) ** 2; f = np.fft.rfftfreq(len(x), 1 / 48000); return s[(f >= lo) & (f < hi)].sum() / s.sum()


if PART == "sound":
    VOICES = ["none", "deep", "chipmunk", "robot", "monster", "echo", "hall", "phone", "radio"]; L = 4
    pic = ["-loop", "1", "-i", f"{here}/person.jpg"]; enc = ["-vf", "scale=720:720", "-r", "30", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-preset", "veryfast", "-g", "30", "-c:a", "aac", "-b:a", "256k", "-ar", "48000"]
    # Three seconds of speech and one of silence, where only an echo or a hall can be heard.
    ffmpeg(*pic, "-i", f"{here}/english.m4a", "-t", str(L), "-map", "0:v", "-map", "1:a", "-af", "atrim=0:2.6,afade=t=out:st=2.5:d=0.1,volume=-4dB,apad", *enc, "speech.mp4")
    TONES = [60, 230, 910, 3600, 14000]
    ffmpeg(*pic, *sum((["-f", "lavfi", "-i", f"sine={t}:r=48000:d={L}"] for t in TONES), []), "-t", str(L), "-filter_complex", "".join(f"[{i + 1}]" for i in range(5)) + "amix=inputs=5:normalize=0,volume=.12[a]", "-map", "0:v", "-map", "[a]", *enc, "tones.mp4")
    ffmpeg("-f", "lavfi", "-i", "sine=7000:r=48000:d=8", "-af", "volume=.8", "-ar", "48000", "-ac", "2", "music.wav")
    j = begin("speech.mp4"); one = j["tracks"][0]["clips"][0]; clips = []; at = 0
    def add(file, sound_, **k):
        global at
        clips.append(bare(one, id=f"c{len(clips)}", source=f"file://{home}/{file}", startUs=at, sourceInUs=0, sourceOutUs=L * S, durationUs=L * S, sourceDurationUs=L * S, sound=sound_, **k)); at += L * S
    for v in VOICES: add("speech.mp4", {"voice": v})
    EQ = [12, -12, 9, -9, 6]; add("tones.mp4", {}); add("tones.mp4", {"eq": EQ}); duck = at; add("speech.mp4", {}); add("tones.mp4", {}, muted=True)
    music = bare(one, id="music", type="audio", source=f"file://{home}/music.wav", startUs=duck, sourceInUs=0, sourceOutUs=8 * S, durationUs=8 * S, sourceDurationUs=8 * S, width=0, height=0, sound={"duck": True})
    j["tracks"] = [row(j["tracks"][0]["kind"], clips), row("audio", [music])]; reopen(j, "speech.mp4", "tones.mp4", "music.wav"); shot("sound-project"); f = full(res="720p")
    ffmpeg("-i", f, "-vn", "-c:a", "aac", "-b:a", "128k", f"{OUT}/voices.m4a")
    plain = sound(f, 0, L); say = slice(int(.2 * 48000), int(2.5 * 48000)); after = slice(int(2.9 * 48000), int(3.8 * 48000))
    def pitch(x):
        """The pitch of the voice: the middle of all loud moments, by autocorrelation."""
        x = x[::4]; out = []
        for i in range(0, len(x) - 600, 300):
            w = x[i:i + 600] - x[i:i + 600].mean()
            if np.abs(w).max() < .05: continue
            c = np.correlate(w, w, "full")[599:]; k = 24 + int(np.argmax(c[24:200]))
            if c[k] > .4 * c[0]: out.append(12000 / k)
        return float(np.median(out)) if out else 0
    p0 = pitch(plain[say]); print("gap pitch of the plain voice", round(p0))
    for i, v in enumerate(VOICES[1:], 1):
        x = sound(f, i * L, L); p = pitch(x[say]) / p0; quiet = level(x[after]) - level(plain[after]); band = part_of(x[say], 300, 3400), part_of(plain[say], 300, 3400); low = part_of(x[say], 60, 260), part_of(plain[say], 60, 260); high = part_of(x[say], 5500, 14000), part_of(plain[say], 5500, 14000); differs = level(x[say] / (np.abs(x[say]).max() + 1e-9) - plain[say] / np.abs(plain[say]).max())
        text = f"pitch x{p:.2f}, after the words {quiet:+.0f} dB, share of 300-3400 Hz {band[1]:.2f} to {band[0]:.2f}, of 60-260 Hz {low[1]:.4f} to {low[0]:.4f}, over 5500 Hz {high[1]:.4f} to {high[0]:.4f}, loudness {level(x[say]) - level(plain[say]):+.1f} dB, highest {np.abs(x).max():.2f}, unlike the plain voice by {differs:+.0f} dB"
        good = {"deep": .7 < p < .92, "monster": .5 < p < .75, "chipmunk": 1.3 < p < 1.7, "echo": 8 < quiet and level(x[after]) < level(x[say]) - 3, "hall": 8 < quiet and level(x[after]) < level(x[say]) - 6, "phone": low[0] < low[1] * .5 and high[0] < high[1] + .001, "radio": differs > -25, "robot": differs > -30}[v]
        verdict("voice " + v, text, good and np.abs(x[4800:-4800]).max() < 1.15 and abs(level(x[say]) - level(plain[say])) < 5)
    a, b = sound(f, 9 * L + .5, 3), sound(f, 10 * L + .5, 3); got = [round(tone(b, t) - tone(a, t), 1) for t in TONES]
    verdict("equaliser (asked, measured in dB)", f"{EQ} {got}", all(abs(g - e) < 3 for g, e in zip(got, EQ)))
    under, alone = tone(sound(f, 11 * L + 1, 1.4), 7000), tone(sound(f, 12 * L + 1.5, 2), 7000); verdict("music under speech", f"{under - alone:+.1f} dB", -16 < under - alone < -8)

if PART == "picture":
    footage("head-pose-face-detection-female", "car-detection")
    # The camera looks past the face: it wanders from the right side of the picture to the left one.
    ffmpeg("-ss", "60", "-t", "6", "-i", "files/head-pose-face-detection-female.mp4", "-f", "lavfi", "-i", "sine=300:d=6", "-vf", "scale=2048:1152,crop=1280:720:'min(768,768*t/5.8)':216,fps=30", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-g", "30", "-c:a", "aac", "wander.mp4")
    ffmpeg("-ss", "5", "-t", "13", "-i", "files/car-detection.mp4", "-f", "lavfi", "-i", "sine=300:d=4.2", "-vf", "setpts=PTS/3,scale=1280:720,fps=30", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "16", "-g", "30", "-c:a", "aac", "cars.mp4")
    ffmpeg("-ss", "60", "-t", "4", "-i", "files/head-pose-face-detection-female.mp4", "-f", "lavfi", "-i", "sine=300:d=4", "-vf", "scale=1280:720,fps=30", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "16", "-g", "30", "-c:a", "aac", "face.mp4")
    # a photo full of detail, for the enlarging: the camera glides over it
    ffmpeg("-loop", "1", "-i", f"{here}/person.jpg", "-f", "lavfi", "-i", "sine=300:d=4", "-t", "4", "-vf", "fps=30,scale=1600:-2,crop=1280:720:'40*t':'60+20*t'", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "14", "-g", "30", "-c:a", "aac", "sharp.mp4")
    ffmpeg("-i", "sharp.mp4", "-vf", "scale=424:240:flags=area", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "18", "-g", "30", "-c:a", "aac", "tiny.mp4")
    faces = cv2.CascadeClassifier(cv2.data.haarcascades + "haarcascade_frontalface_default.xml")
    def seen(f, w, h, length):
        out = []
        for x in frames(f, .3, length, w, h, 6):
            r = faces.detectMultiScale(cv2.cvtColor(x, cv2.COLOR_BGR2GRAY), 1.1, 5, minSize=(h // 8, h // 8))
            out.append(None if not len(r) else float(max(r, key=lambda q: q[2])[0] + max(r, key=lambda q: q[2])[2] / 2) / w)
        return out
    j = begin("wander.mp4"); one = j["tracks"][0]["clips"][0]; j["ratio"] = "9:16"; reopen(j); f0 = full("middle", "720p")
    go(2); tool("Smart"); tap("^Picture\\n"); time.sleep(1); press(reach("^Fit to canvas")); time.sleep(25); shot("fit-to-canvas"); tap("^Done$"); time.sleep(2); f1 = full("followed", "720p")
    a, b = seen("wander.mp4", 640, 360, 5.4), seen(f1, 360, 640, 5.4); print("gap face in the wide video:", [round(x, 2) if x else x for x in a], "in 9:16:", [round(x, 2) if x else x for x in b])
    good = [x for x in b if x and .2 < x < .8]; verdict("follow the face into 9:16", f"in the picture in {len(good)} of {len(b)} moments; a fixed middle would keep it in {len([x for x in a if x and .5 - .158 < x < .5 + .158])} of {len(a)}", len(good) >= len(b) * .85)
    ffmpeg("-i", f0, "-i", f1, "-filter_complex", "[0]fps=2,scale=-2:300[a];[1]fps=2,scale=-2:300[b];[a][b]vstack,tile=11x1", "-frames:v", "1", f"{OUT}/90-followed.png")
    # Each look beside the plain clip
    looks = [("cars.mp4", {}), ("cars.mp4", {"motionBlur": 1.0}), ("face.mp4", {}), ("face.mp4", {"light": {"strength": 1.0, "x": .15, "y": .3, "size": .5, "color": "#FFFFFF"}}), ("tiny.mp4", {}), ("tiny.mp4", {"enlarge": .5})]; clips = []
    for i, (file, look) in enumerate(looks):
        w, h = (424, 240) if file == "tiny.mp4" else (1280, 720)
        clips.append(bare(one, id=f"c{i}", source=f"file://{home}/{file}", startUs=i * 4 * S, sourceInUs=0, sourceOutUs=4 * S, durationUs=4 * S, sourceDurationUs=4 * S, width=w, height=h, look=look))
    j = draft(); j["ratio"] = "16:9"; j["tracks"] = [row(j["tracks"][0]["kind"], clips)]; reopen(j, "cars.mp4", "face.mp4", "tiny.mp4"); f = full("looks", "720p")
    part = [frames(f, k * 4 + .2, 3.5, 1280, 720, 3) for k in range(6)]; grey = lambda x: cv2.cvtColor(x, cv2.COLOR_BGR2GRAY).astype("f4"); n = min(map(len, part))
    fine = lambda g: np.abs(cv2.Sobel(g, cv2.CV_32F, 1, 0, ksize=3)); mov, sta = [], []
    for i in range(1, n - 1):
        a, b = grey(part[0][i]), grey(part[1][i]); d = cv2.GaussianBlur(np.abs(grey(part[0][i + 1]) - grey(part[0][i - 1])), (0, 0), 6); m = d > 14; s = d < np.percentile(d, 30)
        if m.sum() > 4000: mov.append(fine(b)[m].mean() / fine(a)[m].mean())
        sta.append((fine(b)[s].mean() + .5) / (fine(a)[s].mean() + .5))
    verdict("motion blur (edges left where cars drive, where nothing moves)", f"{np.mean(mov):.2f} {np.mean(sta):.2f} in {len(mov)} frames", len(mov) > 5 and np.mean(mov) < .85 and np.mean(sta) > .88)
    a, b = part[2][n // 2].astype("f4"), part[3][n // 2].astype("f4"); left, right = [(b[:, x].mean() - a[:, x].mean()) for x in (slice(80, 360), slice(920, 1200))]; white = [(p > 250).mean() for p in (a, b)]
    a_, b_ = a, b; verdict("lamp at the left (brighter by, left and right)", f"{left:.1f} {right:.1f}; pure white {white[0]:.3f} to {white[1]:.3f}", left > 4 and left > right + 20 and white[1] < white[0] + .08)
    inner = lambda x: x[30:-30, 30:-30]; true = frames("sharp.mp4", .2, 3.5, 1280, 720, 3); sharp = lambda x: cv2.Laplacian(cv2.cvtColor(inner(x), cv2.COLOR_BGR2GRAY), cv2.CV_64F).var(); k = n // 2
    near = lambda x: max(cv2.PSNR(inner(x), inner(t)) for t in true[max(0, k - 2):k + 3]); verdict("sharp enlarging of 240p (detail; likeness to the real 720p in dB)", f"{sharp(part[4][k]):.0f} to {sharp(part[5][k]):.0f}, the real one {sharp(true[k]):.0f}; {near(part[4][k]):.1f} to {near(part[5][k]):.1f}", sharp(part[5][k]) > sharp(part[4][k]) * 1.25 and near(part[5][k]) > near(part[4][k]) - 1)
    cv2.imwrite(f"{OUT}/91-looks.png", np.vstack([np.hstack([cv2.resize(p[k], (640, 360)) for p in part[i:i + 2]]) for i in (0, 2, 4)]))

if PART == "edit":
    footage("face-demographics-walking", "car-detection", "head-pose-face-detection-female")
    # One dark, one bright, one bluish: the colours have to come closer to each other.
    for n, src, at, eq in (("a", "face-demographics-walking", 4, "null"), ("b", "head-pose-face-detection-female", 20, "eq=brightness=-.18"), ("c", "car-detection", 3, "eq=brightness=.14"), ("d", "face-demographics-walking", 9, "colorbalance=bs=.3:bm=.3")):
        ffmpeg("-ss", str(at), "-t", "4", "-i", f"files/{src}.mp4", "-f", "lavfi", "-i", "anullsrc=r=48000", "-t", "4", "-vf", f"scale=1280:720,fps=30,{eq}", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-g", "30", "-c:a", "aac", f"{n}.mp4")
    sh("cp", f"{here}/../mobile/assets/fonts/{[x for x in os.listdir(f'{here}/../mobile/assets/fonts') if 'acifico' in x or 'obster' in x][0]}", "MyOwnFont.ttf")
    adb("push", "MyOwnFont.ttf", "/sdcard/Download/MyOwnFont.ttf"); j = begin("a.mp4", "b.mp4", "c.mp4", "d.mp4"); reopen(); plain = full("plain", "720p")
    tap("^AI Agent$"); time.sleep(3); press(reach("^Polish the whole video")); wait("Added|Matched|Nothing needed|Cut", 240); time.sleep(3); shot("polished"); print("gap polish says:", [t for t, _ in nodes() if re.search("Added|Match|look|music", t)][:4])
    adb("shell", "input keyevent 4"); time.sleep(2); j = draft(); m = j["tracks"][0]["clips"]; print("gap transitions:", [c.get("transition", {}).get("type") for c in m], "filters:", [c.get("filter") for c in m], "adjusted:", [c.get("adjustments") for c in m])
    verdict("a transition on every seam", str(len([c for c in m if c.get("transition")])), len([c for c in m if c.get("transition")]) == 3); verdict("colours and filter", "", any(c.get("adjustments") for c in m) and any(c.get("filter") not in ("", "none", None) for c in m))
    film = full("polished", "720p"); mean = lambda f, at: frames(f, at, .5, 64, 36).reshape(-1, 3).mean(0); mids = [(c["startUs"] + c["durationUs"] / 2) / S for c in m]
    a, b = [mean(plain, k * 4 + 2) for k in range(4)], [mean(film, x) for x in mids]; spread = lambda v: float(np.mean([np.abs(x - v[0]).mean() for x in v[1:]])); verdict("colours of the clips (how far from the first one)", f"{spread(a):.1f} to {spread(b):.1f}", spread(b) < spread(a) * .8)
    ffmpeg("-i", film, "-vf", "fps=1.5,scale=-2:260,tile=6x4", "-frames:v", "1", f"{OUT}/92-polished.png")
    # a text in an own font, then in two languages
    go(1); tool("Text"); tap("^Add text$"); time.sleep(4); tap("^FIELD"); time.sleep(1); adb("shell", "input keyevent KEYCODE_MOVE_END " + " ".join(["67"] * 24)); adb("shell", "input text 'Good%smorning%smy%sfriends'"); time.sleep(3); tap("^Font$"); time.sleep(3); shot("fonts")
    press(reach("^Your font$", 24)); time.sleep(6); shot("file-chooser"); hit = [b for t, b in nodes() if "MyOwnFont" in t]; print("gap font files seen:", len(hit))
    if hit: press(hit[0]); time.sleep(6)
    shot("own-font"); text = [c for t in draft()["tracks"] for c in t["clips"] if c["type"] == "text" and "Good" in c["text"]]; font = text[0]["style"].get("font", "") if text else ""; verdict("own font", font[-40:], "MyOwnFont" in font)
    for b in [b for t, b in nodes() if t == "Done"][:1]: press(b)
    time.sleep(2); tool("Text"); time.sleep(2); shot("text-panel"); press(reach("^Translate")); time.sleep(2); shot("translate"); seen = nodes(); print("gap translate shows", [q for q in seen if q[0]]); lang = [b for t, b in seen if "Deutsch" in t] or [[int(size[0] * .3), int(size[1] * .69), int(size[0] * .8), int(size[1] * .71)]]; press(lang[-1]); time.sleep(2); shot("languages"); press([b for t, b in nodes() if "Italiano" in t][0]); time.sleep(2); tap("^Translate$"); time.sleep(5); 
    for _ in range(40):
        text = [c["text"] for t in draft()["tracks"] for c in t["clips"] if c["type"] == "text"]
        if any("\n" in t for t in text): break
        time.sleep(4)
    print("gap texts now:", text); shot("two-languages"); verdict("two languages", repr(text), any("Good" in t and re.search("[Bb]uon", t) for t in text))
    # the microphone of the emulated phone hears nothing or a tone; only that a file of the right length is made and added can be seen here
    go(0); tool("Audio"); time.sleep(1); tap("^Record"); time.sleep(1.5); press([b for t, b in nodes() if t.startswith("Record") and b[1] > size[1] * .8][-1]); time.sleep(3)
    # While it records the screen never rests, and Android then cannot list what is on it: the button is pressed by its place, in the middle below.
    yes = [b for t, b in wait("^While using the app$|^Allow$", 20)]; press(yes[0]); time.sleep(3); shot("after-permission")
    level = lambda: sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{shots_now():02d}-after-permission.png", "-vf", f"crop=20:20:{int(size[0]*.36)}:{int(size[1]*.927)},scale=1:1,format=rgb24", "-f", "rawvideo", "-", binary=True)
    middle = lambda: adb("shell", f"input tap {size[0] // 2} {int(size[1] * .927)}")
    if min(level()) < 200: middle(); time.sleep(1)   # still the red button: recording has not begun
    time.sleep(6); shot("recording"); middle(); time.sleep(5); shot("recorded"); a = [c for t in draft()["tracks"] for c in t["clips"] if c["type"] == "audio" and "voice_" in c["source"]]
    verdict("voiceover is recorded and added", str([round(c["durationUs"] / S, 1) for c in a]), len(a) == 1 and 3 < a[0]["durationUs"] / S < 20)
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
