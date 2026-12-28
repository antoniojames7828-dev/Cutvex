"""The project from the report of 28 December: one video of 8 seconds, copied once, with a Mix of 2 seconds between the two.
How long the preview shows no new frame of the video, while it plays and in the panel for transitions, for this app and the one before.
"chip" makes the emulator behave like a phone whose video chip does one thing at a time: opening a decoder holds up all others."""
from phone import *

part = os.environ.get("KIND", "after")
footage("face-demographics-walking")
# Like the camera of a phone: full HD, a key frame every second, and one with a key frame every 8 seconds, like some editors write them.
for name, gop in (("camera", 30), ("edited", 240)):
    ffmpeg("-stream_loop", "-1", "-i", "files/face-demographics-walking.mp4", "-f", "lavfi", "-i", "sine=330:d=8", "-t", "8", "-map", "0:v", "-map", "1:a",
           "-vf", "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,transpose=1,fps=30", "-c:v", "libx264", "-preset", "veryfast", "-b:v", "14M",
           "-g", str(gop), "-keyint_min", str(gop), "-sc_threshold", "0", "-pix_fmt", "yuv420p", "-c:a", "aac", f"{name}.mp4")
adb("root", check=False); time.sleep(4)
install("camera.mp4"); adb("root"); time.sleep(4)
data = f"/data/data/{APP}"; S = 1000000
adb("shell", f"am start -W -n {APP}/.MainActivity"); tap("New Video", 90); choose("camera.mp4"); line_up("^Clip 1"); time.sleep(6)
tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")
base = f"{data}/app_flutter/projects"; pid = adb("shell", f"ls {base}").split()[0]; home = f"{base}/{pid}"
first = json.loads(adb("shell", f"cat {home}/draft.json"))
adb("push", "edited.mp4", f"{home}/edited.mp4"); adb("push", "camera.mp4", f"{home}/camera.mp4")


def own(path): adb("shell", f"chown -R $(stat -c %u:%g {base}) {path}; restorecon -R {path}; chcon -R $(stat -c %C {base}) {path}")


def project(video):
    j = json.loads(json.dumps(first)); a = j["tracks"][0]["clips"][0]; a["source"] = f"file://{home}/{video}.mp4"
    b = json.loads(json.dumps(a)); b["id"] = "copy1"; a["transition"] = {"type": "dissolve", "durationUs": 2 * S, "nextId": "copy1", "strength": 1.0}
    b.pop("transition", None); b["startUs"] = a["durationUs"] - 2 * S; j["tracks"][0]["clips"] = [a, b]; j["playheadUs"] = 0
    open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json"); adb("shell", f"rm -f {home}/draft.json.bak"); own(home)


def mark(s): adb("shell", f"log -p i -t CutvexMark {s}")
def since(s):
    log = adb("logcat", "-d", check=False); return log[log.rfind(f"CutvexMark: {s}"):]
def told(name):
    """The longest time without a new frame of the video, over all that was played since the mark."""
    log = since(name); new = [(int(a), int(b), int(c)) for a, b, c in re.findall(r"new frames (\d+), longest without one (\d+) ms at (\d+)", log)]
    stops = [(int(a), int(b)) for a, b in re.findall(r"no new frame for (\d+) ms at (\d+)", log)]
    worst = max(new, key=lambda x: x[1]) if new else (0, -1, 0)
    print(f"gap SEAM {part} {name}: {sum(n[0] for n in new)} new frames, longest stop {worst[1]} ms at {worst[2] / 1000:.1f} s; stops over 0.2 s: {len(stops)}, together {sum(s[0] for s in stops)} ms", stops[:12], flush=True)
    return worst[1]


def play():
    # From the beginning: the button for playing starts again after the end.
    tap("^Play$"); time.sleep(20)
    if [1 for t, _ in nodes() if t == "Pause"]: time.sleep(12)


import phone
for chip in (0, 700):
    adb("shell", f"rm -f {data}/files/one-chip; mkdir -p {data}/files" + (f"; echo {chip} > {data}/files/one-chip" if chip else "")); own(f"{data}/files")
    for video in ("camera", "edited"):
        name = f"{video}{'-chip' if chip else ''}"
        project(video); adb("shell", f"am force-stop {APP}; rm -rf {data}/cache/light"); time.sleep(2)
        adb("shell", f"am start -W -n {APP}/.MainActivity"); time.sleep(6)
        tap("^Open project", 60); wait("^Clip 2", 60)
        if not wait(r"^\d\d:\d\d / ")[0][0].endswith("00:14"): failures.append("the project is not 14 seconds long")
        # At once, before anything could be prepared.
        mark(f"{name}-at-once"); play(); told(f"{name}-at-once")
        time.sleep(45); mark(f"{name}-play"); play(); play(); told(f"{name}-play")
        if not chip and video == "camera": shot("played")
        for _ in range(8):
            seam = [b for t, b in nodes() if t.startswith("Seam 1") and 0 < b[0] < size[0] * .82]
            if seam: break
            at = [b for t, b in nodes() if t.startswith("Clip ")]; y = (at[0][1] + at[0][3]) // 2
            adb("shell", f"input swipe {int(size[0] * .4)} {y} {int(size[0] * .6)} {y} 600"); time.sleep(2)
        if not seam: failures.append("the seam was not found"); continue
        mark(f"{name}-panel"); press(seam[0]); time.sleep(15); shot(f"panel-{name}")
        # Another style while it repeats, as when somebody tries them one after the other.
        for style in ("Fade white", "Fade black"):
            card = [b for t, b in nodes() if t == style]
            if card: press(card[0]); time.sleep(8)
        tap("^Done$"); time.sleep(3); told(f"{name}-panel")
        for l in since(f"{name}-at-once").splitlines():
            if re.search(r"Cutvex\s*: (light|opened)", l): print("gap", l.split("Cutvex", 1)[1][:200])
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
