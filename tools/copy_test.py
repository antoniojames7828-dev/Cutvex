"""The project behind the Speed report of 30 December: videos of 720 by 1280 on a phone with 3 GB whose video chip serves only one full video
at a time ("one" in the file one-chip). Light copies have to be made there as well, also while a finger keeps moving the timeline, and used."""
from phone import *

part = os.environ.get("KIND", "after")
footage("face-demographics-walking"); footage("car-detection")
for name, gop, src in (("a", 250, "face-demographics-walking"), ("b", 30, "car-detection"), ("c", 120, "face-demographics-walking")):
    ffmpeg("-stream_loop", "-1", "-i", f"files/{src}.mp4", "-f", "lavfi", "-i", "sine=330:d=9", "-t", "9", "-map", "0:v", "-map", "1:a", "-vf", "scale=1280:720:force_original_aspect_ratio=increase,crop=1280:720,transpose=1,fps=30",
           "-c:v", "libx264", "-preset", "veryfast", "-b:v", "5M", "-g", str(gop), "-keyint_min", str(gop), "-sc_threshold", "0", "-pix_fmt", "yuv420p", "-c:a", "aac", f"{name}.mp4")
adb("root", check=False); time.sleep(4); install("a.mp4"); adb("root"); time.sleep(4)
data = f"/data/data/{APP}"; S = 1000000
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); tap("New Video", 90); choose("a.mp4"); line_up("^Clip 1"); time.sleep(4)
tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")
base = f"{data}/app_flutter/projects"; pid = adb("shell", f"ls {base}").split()[0]; home = f"{base}/{pid}"
j = json.loads(adb("shell", f"cat {home}/draft.json")); one = j["tracks"][0]["clips"][0]; clips = []; at = 0
for i, n in enumerate("abc"):
    adb("push", f"{n}.mp4", f"{home}/{n}.mp4"); c = json.loads(json.dumps(one)); c.pop("transition", None)
    c.update(id=f"clip{i}", source=f"file://{home}/{n}.mp4", startUs=at, sourceInUs=500000, sourceOutUs=8500000, durationUs=8 * S, sourceDurationUs=9 * S, width=720, height=1280)
    if i < 2: c["transition"] = {"type": "dissolve", "durationUs": S, "nextId": f"clip{i + 1}", "strength": 1.0}
    clips.append(c); at += 7 * S
j["tracks"][0]["clips"] = clips; j["playheadUs"] = 0; open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json")
adb("shell", f"rm -f {home}/draft.json.bak; rm -rf {data}/cache/light; mkdir -p {data}/files; echo 100 one > {data}/files/one-chip")
for p in (home, f"{data}/files"): adb("shell", f"chown -R $(stat -c %u:%g {base}) {p}; restorecon -R {p}; chcon -R $(stat -c %C {base}) {p}")


def mark(s): adb("shell", f"log -p i -t CutvexMark {s}")
def since(s): log = adb("logcat", "-d", check=False); return log[log.rfind(f"CutvexMark: {s}"):]
def told(name):
    log = since(name); stops = [(int(a), round(int(b) / 1000, 1)) for a, b in re.findall(r"no new frame for (\d+) ms at (\d+)", log)]
    new = re.findall(r"new frames (\d+), longest without one (\d+) ms", log); worst = max([int(b) for _, b in new] + [0])
    print(f"gap COPY {part} {name}: moving {re.findall(r'moving after (\d+) ms', log)} ms after play; {sum(int(a) for a, _ in new)} new frames, longest stop {worst} ms; over 0.2 s: {stops}", flush=True)
    for l in re.findall(r"stall \{stall=.*", log)[:6]: print("gap WHY", l[:420])
    return worst


adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); time.sleep(6); tap("^Open project", 60); mark("opened"); seen = {t for t, _ in nodes() if "Preparing" in t}; tap("^Play$"); time.sleep(32); told("opened"); shot("opened")
# A finger that never rests for long.
mark("busy"); began = time.time(); line = [b for t, b in nodes() if t.startswith("Clip ")]; y = (line[0][1] + line[0][3]) // 2 if line else 1700
for k in range(12):
    adb("shell", f"input swipe 500 {y} {500 + (120 if k % 2 else -120)} {y} 900"); time.sleep(.6)
    seen |= {t for t, _ in nodes() if "Preparing" in t}
    if since("opened").count(": light copy of") >= 3: break
while since("opened").count(": light copy of") < 3 and time.time() - began < 150: time.sleep(3); seen |= {t for t, _ in nodes() if "Preparing" in t}
made = since("opened").count(": light copy of"); print(f"gap MADE {part}: {made} of 3 light copies after {time.time() - began:.0f} s; on the screen: {sorted(seen)}", flush=True)
for l in re.findall(r"light copy.*", since("opened"))[:12]: print("gap LOG", l[:200])
shot("prepared")
line_up("^Clip "); go(0)
shot("at-the-start"); time.sleep(5); mark("ready"); tap("^Play$"); time.sleep(30)
worst = told("ready"); used = re.findall(r"opened (\S+) for (\d+x\d+)", since("ready")); print("gap USED", part, used)
for b in [b for t, b in nodes() if t == "Pause"]: press(b)
if part == "after":
    if made < 3: failures.append(f"only {made} light copies")
    if not seen: failures.append("Preparing video was not shown")
    if [1 for t, _ in nodes() if "Preparing" in t]: failures.append("Preparing video does not go away")
    if sum(int(a) for a in re.findall(r"new frames (\d+), longest", since("ready").split("CutvexMark: export")[0])) < 60: failures.append("hardly any frame was shown with light copies")
    if worst > 700: failures.append(f"a stop of {worst} ms with light copies")
    if any("720" in s or "1280" in s for _, s in used): failures.append(f"full videos are still read: {used}")
    mark("export"); tap("^Export$"); wait("Frame rate"); time.sleep(1); tap("about .*B"); wait("Saved|did not|Share", 900)
    used = re.findall(r"opened (\S+) for (\d+x\d+)", since("export")); print("gap EXPORT reads", used)
    if not used or any("720" not in s for _, s in used): failures.append(f"the export reads something else than the originals: {used}")
    adb("pull", adb("shell", "find /sdcard/ -name 'Cutvex_*.mp4'").split()[-1], f"{OUT}/export.mp4")
    ffmpeg("-i", f"{OUT}/export.mp4", "-vf", "fps=1/3,scale=-2:600,tile=7x1", "-frames:v", "1", f"{OUT}/90-export.png")
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
