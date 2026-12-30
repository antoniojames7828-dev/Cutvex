"""The project from the recording of 28 December: one video of 8 seconds, copied once, and the same with two different videos.
How long until the picture moves after pressing play, and how long the preview shows no new frame, while it plays and in the panel
for transitions, for this app and the one before.
"chip" makes the emulator behave like a phone whose video chip does one thing at a time: opening a decoder holds up all others."""
from phone import *

part = os.environ.get("KIND", "after")
light = "light" in sys.argv
footage("face-demographics-walking"); footage("car-detection")
# Like the camera of a phone: full HD, a key frame every second, and one with a key frame every 8 seconds, like some editors write them.
for name, gop, src in (("camera", 30, "face-demographics-walking"), ("edited", 240, "face-demographics-walking"), ("other", 60, "car-detection")):
    ffmpeg("-stream_loop", "-1", "-i", f"files/{src}.mp4", "-f", "lavfi", "-i", "sine=330:d=8", "-t", "8", "-map", "0:v", "-map", "1:a",
           "-vf", "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,transpose=1,fps=30", "-c:v", "libx264", "-preset", "veryfast", "-b:v", "14M",
           "-g", str(gop), "-keyint_min", str(gop), "-sc_threshold", "0", "-pix_fmt", "yuv420p", "-c:a", "aac", f"{name}.mp4")
adb("root", check=False); time.sleep(4)
install("camera.mp4"); adb("root"); time.sleep(4)
data = f"/data/data/{APP}"; S = 1000000
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); tap("New Video", 90); choose("camera.mp4"); line_up("^Clip 1"); time.sleep(6)
tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")
base = f"{data}/app_flutter/projects"; pid = adb("shell", f"ls {base}").split()[0]; home = f"{base}/{pid}"
first = json.loads(adb("shell", f"cat {home}/draft.json"))
adb("push", "edited.mp4", f"{home}/edited.mp4"); adb("push", "camera.mp4", f"{home}/camera.mp4"); adb("push", "other.mp4", f"{home}/other.mp4")


def own(path): adb("shell", f"chown -R $(stat -c %u:%g {base}) {path}; restorecon -R {path}; chcon -R $(stat -c %C {base}) {path}")


def project(video, second, mix=False):
    j = json.loads(json.dumps(first)); a = j["tracks"][0]["clips"][0]; a["source"] = f"file://{home}/{video}.mp4"
    b = json.loads(json.dumps(a)); b["id"] = "copy1"; a.pop("transition", None)
    b.pop("transition", None); b["startUs"] = a["durationUs"]; b["source"] = f"file://{home}/{second}.mp4"
    if mix:
        for c in (a, b): c.update(durationUs=6 * S, sourceInUs=0, sourceOutUs=6 * S, sourceDurationUs=6 * S, width=432, height=768); b["startUs"] = 6 * S
        a["transition"] = {"type": "dissolve", "durationUs": 2 * S, "nextId": "copy1", "strength": 1.0}; b["startUs"] -= 2 * S
    j["tracks"][0]["clips"] = [a, b]; j["playheadUs"] = 0
    open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json"); adb("shell", f"rm -f {home}/draft.json.bak"); own(home)


def mark(s): adb("shell", f"log -p i -t CutvexMark {s}")
def since(s):
    log = adb("logcat", "-d", check=False); return log[log.rfind(f"CutvexMark: {s}"):]
def told(name):
    """The longest time without a new frame of the video, over all that was played since the mark."""
    log = since(name); new = [(int(a), int(b), int(c)) for a, b, c in re.findall(r"new frames (\d+), longest without one (\d+) ms at (\d+)", log)]
    stops = [(int(a), int(b)) for a, b in re.findall(r"no new frame for (\d+) ms at (\d+)", log)]
    worst = max(new, key=lambda x: x[1]) if new else (0, -1, 0)
    starts = [int(x) for x in re.findall(r"moving after (\d+) ms", log)]; flicker = len(re.findall("button says still", log))
    print(f"gap SEAM {part} {name}: moving {starts} ms after play; the button said Play {flicker} times; {sum(n[0] for n in new)} new frames, longest stop {worst[1]} ms at {worst[2] / 1000:.1f} s; stops over 0.2 s: {len(stops)}, together {sum(s[0] for s in stops)} ms", stops[:12], flush=True)
    why = {}
    for l in re.findall(r"stall \{stall=\{kind=play.*?why=\[(.*?)\], size", log):
        for w, ms in re.findall(r"\[?\[([^\[\],]+), (\d+)\]", l): why[w] = why.get(w, 0) + int(ms)
    print("gap WHY", part, name, sorted(why.items(), key=lambda x: -x[1])[:5], flush=True)
    return worst[1]


def play():
    # From the beginning: the button for playing starts again after the end.
    tap("^Play$"); time.sleep(20)
    if [1 for t, _ in nodes() if t == "Pause"]: time.sleep(12)


import phone
# "phone" is small enough for the emulator to read two of them in time, as a phone does with full HD: 6 seconds, then 2 seconds of Mix.
ffmpeg("-i", "camera.mp4", "-t", "6", "-vf", "scale=432:768", "-c:v", "libx264", "-preset", "veryfast", "-b:v", "3M", "-g", "30", "-pix_fmt", "yuv420p", "-c:a", "aac", "phone.mp4"); adb("push", "phone.mp4", f"{home}/phone.mp4")
for video, second, chip, mix in (("phone", "phone", 0, True), ("camera", "camera", 0, False), ("camera", "other", 0, False), ("edited", "edited", 0, False), ("camera", "other", 700, False)):
    adb("shell", f"rm -f {data}/files/one-chip; mkdir -p {data}/files" + (f"; echo {chip} > {data}/files/one-chip" if chip else "")); own(f"{data}/files")
    name = f"{video}-{'twice' if video == second else second}{'-chip' if chip else ''}"
    project(video, second, mix); adb("shell", f"am force-stop {APP}; rm -rf {data}/cache/light"); time.sleep(2)
    adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); time.sleep(6)
    # At once, before anything could be prepared.
    tap("^Open project", 60); mark(f"{name}-opened"); play(); first_time = told(f"{name}-opened")
    if mix:
        near = [(int(a), int(b)) for a, b in re.findall(r"no new frame for (\d+) ms at (\d+)", since(f"{name}-opened")) if 2500 < int(b) < 7500]
        print(f"gap MIX {part}: stops from 2.5 to 7.5 s, before and in the transition:", near, "clips that stood:", len(re.findall("a clip stands during", since(f"{name}-opened"))), flush=True)
        if part == "after" and not light and near and max(near)[0] > 700: failures.append(f"a stop of {max(near)[0]} ms around the transition")
        time.sleep(20); mark("mix-again"); play(); play(); told("mix-again"); continue
    if not wait(r"^\d\d:\d\d / ")[0][0].endswith("00:16"): failures.append("the project is not 16 seconds long")
    if video == second:   # a fresh copy, and play at once
        at = [b for t, b in nodes() if t.startswith("Clip ")]
        if at:
            press(at[0]); time.sleep(1); tap("^Copy$"); mark(f"{name}-copied"); tap("^Play$"); time.sleep(6); told(f"{name}-copied")
            for b in [b for t, b in nodes() if t == "Pause"]: press(b); time.sleep(1)
            tap("^Undo$"); time.sleep(1)
    if part == "warm": print("PHONE TEST PASSED"); sys.exit()
    # Both apps are compared with their light copies ready, however long the emulator needs for them.
    need = 1 if video == second else 2; began = time.time()
    while since(f"{name}-opened").count(": light copy of") < need and time.time() - began < 150: time.sleep(3)
    print(f"gap COPIES {part} {name}: ready after {time.time() - began:.0f} s", since(f"{name}-opened").count(": light copy of"), flush=True)
    time.sleep(8); mark(f"{name}-play"); play(); play(); stood = told(f"{name}-play")
    for _ in range(10):
        seam = [b for t, b in nodes() if t.startswith("Seam 1") and 0 < b[0] < size[0] * .82]
        if seam: break
        at = [b for t, b in nodes() if t.startswith("Clip ")]; y = (at[0][1] + at[0][3]) // 2
        adb("shell", f"input swipe {int(size[0] * .4)} {y} {int(size[0] * .6)} {y} 600"); time.sleep(2)
    if not seam: failures.append("the seam was not found"); continue
    time.sleep(2); mark(f"{name}-panel"); press(seam[0]); time.sleep(6)
    for style in ("Mix", "Fade white", "Fade black", "Slide"):
        card = [b for t, b in nodes() if t == style]
        if card: press(card[0]); time.sleep(7)
        else: print("gap no card", style)
    shot(f"panel-{name}"); told(f"{name}-panel")
    print("gap MEMORY", part, name, re.findall(r"(?:TOTAL PSS|TOTAL|Graphics|Native Heap|Java Heap):\s+\d+", adb("shell", f"dumpsys meminfo {APP}", check=False)), flush=True)
    if part == "after":
        if re.findall("button says still", since(f"{name}-panel")): failures.append(f"{name}: the play button flickers in the panel")
        if stood > 1500: failures.append(f"{name}: the picture stood for {stood} ms")
        if since(f"{name}-opened").count(": light copy of") < need: failures.append(f"{name}: no light copy")
        if not re.search(r"\d\d:\d\d / 00:15", " ".join(t for t, _ in nodes())): failures.append(f"{name}: no transition was set")
    if part == "after":
        for l in [l for l in since(f"{name}-panel").splitlines() if re.search(r"Cutvex\s*:", l)][:28]: print("gap PANEL", l[6:18], l.split("Cutvex", 1)[1][:230])
    tap("^Done$"); time.sleep(3)
    for l in since(f"{name}-opened").splitlines():
        if re.search(r"Cutvex\s*: (light|no picture|read in)", l): print("gap", l.split("Cutvex", 1)[1][:200])
if part != "before":
    phone_line = re.findall(r"phone: .*", adb("logcat", "-d", check=False)); print("gap PHONE", phone_line[-1:])
    if light and not (phone_line and "light mode true" in phone_line[-1]): failures.append("the light mode is not on")
    if not light and phone_line and "light mode true" in phone_line[-1]: failures.append("the light mode is on for a stronger phone")
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
