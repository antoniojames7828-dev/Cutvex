"""Export on a phone with 3 GB and Android 11: 1080p, and 2K and 4K where the app offers them, from a 4K video, a full HD one and a photo,
with a Mix, a filter, captions, a layer and sound. The finished files are measured, and so is the memory while they are made."""
import threading
from phone import *
here = os.path.dirname(os.path.abspath(__file__)); footage("face-demographics-walking", "car-detection")
for name, src, size_ in (("big", "face-demographics-walking", "3840:2160"), ("hd", "car-detection", "1920:1080")):
    ffmpeg("-stream_loop", "-1", "-i", f"files/{src}.mp4", "-f", "lavfi", "-i", "sine=440:r=48000:d=6", "-t", "6", "-map", "0:v", "-map", "1:a", "-vf", f"scale={size_}:force_original_aspect_ratio=increase,crop={size_},fps=30", "-c:v", "libx264", "-preset", "veryfast", "-b:v", "24M" if name == "big" else "12M", "-g", "30", "-pix_fmt", "yuv420p", "-c:a", "aac", f"{name}.mp4")
j = begin("hd.mp4"); one = j["tracks"][0]["clips"][0]
def bare(**k): c = json.loads(json.dumps(one)); c.pop("transition", None); c.update(k); return c
a = bare(id="a", source=f"file://{home}/big.mp4", startUs=0, sourceInUs=0, sourceOutUs=6 * S, durationUs=6 * S, sourceDurationUs=6 * S, width=3840, height=2160, filter="warm", filterIntensity=.6, transition={"type": "dissolve", "durationUs": S, "nextId": "b", "strength": 1.0})
b = bare(id="b", startUs=5 * S, sourceInUs=0, sourceOutUs=6 * S, durationUs=6 * S, sourceDurationUs=6 * S)
cap = bare(id="cap", type="text", source="", text="Good morning my friends", startUs=S, sourceInUs=0, sourceOutUs=3 * S, durationUs=3 * S, sourceDurationUs=0, hasAudio=False, width=0, height=0, props={}, style={"caption": True, "wordsUs": [0, 400000, 800000, 1200000], "font": "asset:Poppins", "size": .07, "color": "#FFFFFF"})
photo = bare(id="photo", type="image", source=f"file://{home}/person.jpg", startUs=2 * S, sourceInUs=0, sourceOutUs=4 * S, durationUs=4 * S, sourceDurationUs=0, hasAudio=False, width=720, height=720, props={"scale": .4, "x": .3, "y": -.2})
kind = j["tracks"][0]["kind"]; j["tracks"] = [{"kind": k, "muted": False, "hidden": False, "clips": c} for k, c in ((kind, [a, b]), ("overlay", [photo]), ("text", [cap]))]
reopen(j, "big.mp4", "hd.mp4", f"{here}/person.jpg"); time.sleep(40); shot("project"); print("gap PHONE", adb("shell", "grep MemTotal /proc/meminfo").strip(), re.findall(r"phone: .*", open("/tmp/logcat.txt", errors="replace").read())[-1:])
memory, busy = [], True
def watch():
    while busy:
        m = re.search(r"TOTAL(?: PSS)?:?\s+(\d+)", subprocess.run(["adb", "shell", f"dumpsys meminfo {APP}"], capture_output=True, text=True).stdout); free = re.search(r"MemAvailable:\s+(\d+)", subprocess.run(["adb", "shell", "cat /proc/meminfo"], capture_output=True, text=True).stdout)
        if m and free: memory.append((int(m[1]) // 1024, int(free[1]) // 1024))
        time.sleep(4)
threading.Thread(target=watch, daemon=True).start(); pictures = {}
for name, short in (("1080p", 1080), ("2K", 1440), ("4K", 2160)):
    tap("^Export$"); wait("Frame rate"); time.sleep(2); tap(f"^{name}"); time.sleep(1); shot(f"choose-{name}"); chosen = [t for t, _ in nodes() if re.search("about .*B|does not|cannot|not support", t)]; print("gap", name, "the screen says", chosen[:3])
    memory.clear(); began = time.time(); tap("about .*B"); done = wait("Saved to your gallery|did not finish|does not|cannot", 2400); shot(f"done-{name}")
    if "Saved" not in done[0][0]:
        print("gap EXPORT", name, "->", done[0][0][:200]); (failures.append(f"{name}: {done[0][0][:120]}") if short == 1080 else None); tap("^Back to editor$"); time.sleep(2); continue
    f = f"{OUT}/{name}.mp4"; adb("pull", adb("shell", "ls -t $(find /sdcard/ -name 'Cutvex_*.mp4')").split()[0], f)
    v = json.loads(sh("ffprobe", "-v", "error", "-count_frames", "-show_streams", "-show_format", "-of", "json", f)); s = next(x for x in v["streams"] if x["codec_type"] == "video"); frames = int(s["nb_read_frames"]); low = min(int(s["width"]), int(s["height"]))
    print(f"gap EXPORT {name}: {s['width']}x{s['height']}, {frames} frames, {float(v['format']['duration']):.2f} s, {int(v['format']['size']) / 1e6:.1f} MB, took {time.time() - began:.0f} s, memory of the app up to {max([m for m, _ in memory] + [0])} MB, free on the phone at least {min([q for _, q in memory] or [0])} MB", flush=True)
    if abs(frames - 330) > 4: failures.append(f"{name}: {frames} frames instead of 330")
    if low < 1080: failures.append(f"{name}: only {low} high")
    elif low < short: print("gap", name, "was made smaller by the app:", low)
    if not any(x["codec_type"] == "audio" for x in v["streams"]): failures.append(f"{name}: no sound")
    pictures[name] = small(f, 96, 54); ffmpeg("-i", f, "-vf", "fps=1,scale=480:-2,tile=6x2", "-frames:v", "1", f"{OUT}/9{len(pictures)}-{name}.png"); os.remove(f)
    if [1 for p in pictures[name] if max(p) < 30]: failures.append(f"{name}: a black picture")
    if name != "1080p":
        d = [far(p, q) for p, q in zip(pictures[name], pictures["1080p"])]; print("gap", name, "against 1080p, largest difference of a frame", round(max(d), 1)); (failures.append(f"{name}: looks different from 1080p") if max(d) > 6 else None)
    tap("^Back to editor$"); time.sleep(3)
busy = False
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
