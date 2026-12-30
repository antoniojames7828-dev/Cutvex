"""Loud and quiet sound: the same loudness for all clips, ten times the volume without crackling, and a transition of four seconds.
Then copy and paste of a video, a photo, music and a sound effect. Everything is measured in the exported film."""
from phone import *

here = os.path.dirname(os.path.abspath(__file__))
# The same speech twice, the second time 24 dB quieter (a sixteenth of it).
for n, v in (("loud", "-3dB"), ("quiet", "-27dB")):
    ffmpeg("-f", "lavfi", "-i", f"testsrc2=s=640x360:r=30:d=9", "-stream_loop", "-1", "-i", f"{here}/english.m4a", "-t", "9", "-af", f"loudnorm=I=-16:TP=-2,volume={v}", "-ar", "48000", "-c:v", "libx264", "-preset", "veryfast", "-g", "30", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", f"{n}.mp4")
install("loud.mp4", "quiet.mp4", f"{here}/person.jpg")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity")


def lufs(f, a, b):
    t = subprocess.run(["ffmpeg", "-hide_banner", "-ss", str(a), "-t", str(b - a), "-i", f, "-af", "ebur128", "-f", "null", "-"], capture_output=True, text=True).stderr
    return float(re.findall(r"I:\s+(-?[\d.]+) LUFS", t)[-1])


def volumes():
    """The volume of each video clip, read from its panel."""
    out = []
    for k in (1, 2):
        none(); go(3 if k == 1 else 13); tool("Volume"); out.append(int(re.search(r"(\d+)%", wait(r"\d+%")[0][0])[1])); tap("^Done$"); time.sleep(1.5)
    return out


tap("New Video", 90); choose("loud.mp4", "quiet.mp4"); line_up("^Clip 2"); time.sleep(5)
print("gap volumes at first", volumes()); plain = export("plain"); a, b = lufs(plain, .5, 8.5), lufs(plain, 9.5, 17.5); print("gap loudness before", a, b)
if a - b < 15: failures.append("the test sounds are not different enough")
go(3); tool("Volume"); shot("volume"); tap("^Same loudness for all clips"); said = wait("equally loud|usual loudness|silent|could not", 60)[0][0]; print("gap says", said); shot("same-loudness"); tap("^Done$"); time.sleep(1.5)
v = volumes(); print("gap volumes now", v); even = export("even"); a, b = lufs(even, .5, 8.5), lufs(even, 9.5, 17.5); print("gap loudness after", a, b)
if abs(a - b) > 2.5: failures.append(f"the clips are not equally loud: {a} and {b}")

# Ten times as loud: the slider to its end. The loud clip must stay below full level and keep its shape.
go(3); tool("Volume"); s = [q for t, q in nodes() if t.startswith("Volume") and "%" in t][0]
adb("shell", f"input swipe {(s[0]+s[2])//2} {(s[1]+s[3])//2} {s[2]-4} {(s[1]+s[3])//2} 900"); time.sleep(2)
top = [t for t, _ in nodes() if re.search(r"\d+%", t)][0]; print("gap slider at its end:", top); shot("volume-most"); tap("^Done$"); time.sleep(1.5)
if "1000%" not in top: failures.append(f"the volume ends at {top}")
most = export("most")
sh(sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", "numpy", check=False); import site; sys.path.append(site.getusersitepackages()); import numpy as np
def pcm(f, a, b): return np.frombuffer(sh("ffmpeg", "-v", "error", "-ss", str(a), "-t", str(b - a), "-i", f, "-ac", "1", "-ar", "48000", "-f", "f32le", "-", binary=True), "<f4")
x, y = pcm(plain, 1, 8), pcm(most, 1, 8); n = min(len(x), len(y)); x, y = x[:n], y[:n]
c = np.fft.irfft(np.fft.rfft(y, 2 * n) * np.conj(np.fft.rfft(x, 2 * n))); d = int(np.argmax(c)); d = d - 2 * n if d > n else d
x, y = (x[: n - d], y[d:]) if d >= 0 else (x[-d:], y[: n + d]); w = 480; m = len(x) // w; X, Y = x[: m * w].reshape(m, w), y[: m * w].reshape(m, w)
g = (X * Y).sum(1) / ((X * X).sum(1) + 1e-9); lost = ((Y - g[:, None] * X) ** 2).sum() / (Y ** 2).sum(); clip = np.clip(x * 10, -1, 1)[: m * w].reshape(m, w); g2 = (X * clip).sum(1) / ((X * X).sum(1) + 1e-9)
hard = ((clip - g2[:, None] * X) ** 2).sum() / (clip ** 2).sum()
print("gap ten times: loudness", lufs(most, 1, 8), "highest", round(float(abs(y).max()), 3), "distortion %.1f%%" % (100 * lost ** .5), "cut off hard it would be %.1f%%" % (100 * hard ** .5))
if lost ** .5 > .75 * hard ** .5: failures.append("ten times the volume crackles like sound that is cut off")
if lufs(most, 1, 8) < a + 3: failures.append("ten times the volume is not louder")

# Four seconds of transition.
none(); go(9); seam = [q for t, q in nodes() if t.startswith("Seam 1") and q[2] < size[0] * .82]
if not seam: scroll(size[0] * .1); seam = [wait("^Seam 1")[0][1]]
press(seam[0]); time.sleep(3); pick("mix", "Mix"); s = [q for t, q in nodes() if t.startswith("Length")]
s = [q for q in s if q[2] - q[0] > size[0] * .25] or s; adb("shell", f"input swipe {(s[0][0]+s[0][2])//2} {(s[0][1]+s[0][3])//2} {s[0][2]-4} {(s[0][1]+s[0][3])//2} 900"); time.sleep(3)
long_ = [t for t, _ in nodes() if re.search(r"\d\.\d s", t)]; print("gap transition:", long_); shot("transition-long"); tap("^Done$"); time.sleep(2)
if not any("4.0 s" in t for t in long_): failures.append(f"a transition does not reach 4 s: {long_}")
total = wait(r"^\d\d:\d\d / ")[0][0][-5:]; print("gap the film lasts", total)
if total != "00:14": failures.append(f"9 + 9 - 4 seconds should be 14, not {total}")


def clips(kind): return len({t for t, _ in nodes() if t.startswith(kind)})
def copied(name, press_):
    """A copy of every kind goes right after its original."""
    before = json.loads(adb("shell", f"cat $(ls -t /data/data/{APP}/app_flutter/projects/*/draft.json | head -1)")); press_(); time.sleep(1.5); tap("^Copy$"); time.sleep(4); shot(f"copied-{name}")
    after = json.loads(adb("shell", f"cat $(ls -t /data/data/{APP}/app_flutter/projects/*/draft.json | head -1)")); count = lambda j: sum(c["type"] == name for t in j["tracks"] for c in t["clips"])
    print("gap", name, "clips before and after copying", count(before), count(after)); none()
    if count(after) <= count(before): failures.append(f"{name}: no copy was made")


adb("root"); time.sleep(4)
go(2); tool("Overlay"); choose("person.jpg"); time.sleep(5); copied("image", lambda: None)
go(1); tool("Audio"); time.sleep(1); tap("^Sunny walk$"); time.sleep(5); copied("audio", lambda: None)
go(1); tool("Stickers"); time.sleep(1); tap("🔥|😀"); time.sleep(4); copied("sticker", lambda: None)
go(1); copied("video", lambda: tool("Split") or tool("Edit"))
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
