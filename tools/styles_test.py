"""Draws all effects and transitions once with the graphics driver of the emulated phone: none may be refused, black or raise an error.
Then the new panels: an effect as a block, a second on top, a filter, extracting sound, volume points, Delete all, the timeline's edge."""
from phone import *

ffmpeg("-f", "lavfi", "-i", "testsrc2=s=720x1280:r=30:d=6", "-f", "lavfi", "-i", "sine=440:d=6", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "one.mp4")
ffmpeg("-f", "lavfi", "-i", "gradients=s=720x1280:r=30:d=5:c0=orange:c1=navy:c2=teal:n=3:speed=0.05", "-f", "lavfi", "-i", "sine=220:d=5", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "two.mp4")
install("one.mp4", "two.mp4")
adb("shell", f"am start -W -n {APP}/.MainActivity --ez checkStyles true")
said = ""
for _ in range(120):
    said = "\n".join(l for l in adb("logcat", "-d", check=False).splitlines() if "Cutvex" in l and "styles" in l)
    if "styles tried" in said: break
    time.sleep(5)
print("gap", said[-1500:])
if "styles tried" not in said: failures.append("the styles were not checked")
elif "broken: []" not in said: failures.append("some styles do not work on this phone")
adb("shell", f"am force-stop {APP}"); adb("shell", f"am start -W -n {APP}/.MainActivity")
tap("New Video", 90); choose("one.mp4", "two.mp4"); line_up("^Clip 2"); time.sleep(5); shot("start")

# the edge between video and timeline
def high(): return [b for t, b in nodes() if t.startswith("Clip 1") or t.startswith("Clip 2")][0][1]
grip = wait("^Timeline size$")[0][1]; a = high(); x, y = (grip[0] + grip[2]) // 2, (grip[1] + grip[3]) // 2
adb("shell", f"input swipe {x} {y} {x} {y - 300} 800"); time.sleep(3); b = high(); shot("larger-timeline"); print("gap the clips moved from", a, "to", b)
if a - b < 150: failures.append("the timeline cannot be made larger")
grip = wait("^Timeline size$")[0][1]; y = (grip[1] + grip[3]) // 2; adb("shell", f"input swipe {x} {y} {x} {y + 300} 800"); time.sleep(3); line_up("^Clip")

def have(what): return [t for t, _ in nodes() if re.match(what, t)]
def look(name):
    shot(name)
    return sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{shots_now():02d}-{name}.png", "-vf", f"crop=iw:ih*.3:0:ih*.1,scale=36:36:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
go(1); before = look("before"); tool("Effects"); time.sleep(4); shot("effects"); pick("fireflies", "Fireflies"); time.sleep(2); a = look("effect")
if far(before, a) < 2: failures.append("the effect does not show")
tap("^Add another effect$"); time.sleep(1); pick("polaroid", "Polaroid"); look("two-effects"); tap("^Done$"); time.sleep(2); shot("effect-blocks")
print("gap blocks", have("Layer")); n = len(have("Layer"))
if n < 2: failures.append("effects do not get blocks of their own")
tool("Delete all"); time.sleep(1); shot("ask"); hit = [b for t, b in nodes() if t == "Delete all"]; press(hit[-1]); time.sleep(2)
if have("Layer"): failures.append("Delete all left something")
tap("^Undo$"); time.sleep(2)
if len(have("Layer")) != n: failures.append("Undo does not bring them back")
tap("^Undo$"); time.sleep(2); print("gap after two steps back", have("Clip|Layer"))

none(); go(8); tool("Filters"); time.sleep(3); shot("filters"); a = look("no-filter"); pick("ink", "Ink"); b = look("filter")
if far(a, b) < 2: failures.append("the filter does not show")
tap("^Video quality"); time.sleep(1); shot("quality"); tap("^Improve the picture$"); time.sleep(2); tap("^Presets"); time.sleep(1); shot("presets"); tap("^Filters"); time.sleep(1); tap("^Done$"); time.sleep(1)

# sound: the whole length of a longer sound, points on its volume line
none(); go(2); press([b for t, b in nodes() if t.startswith("Clip 1")][0]); time.sleep(1); tool("Extract audio"); time.sleep(2); shot("extracted"); print("gap after extracting", have("Layer"), have("Clip 1"))
if not have("Layer 1"): failures.append("the sound was not extracted")
tap("^Add volume point$"); time.sleep(2); scroll(-size[0] * .3); tap("^Add volume point$"); time.sleep(3); shot("volume-points"); p = [(t, b) for t, b in nodes() if re.match(r"Volume point \d", t)]; print("gap points", p)
if len(p) != 2: failures.append("two volume points were not made")
else:
    q = p[-1][1]; x, y = (q[0] + q[2]) // 2, (q[1] + q[3]) // 2; adb("shell", f"input swipe {x} {y} {x} {y + 60} 900"); time.sleep(3); shot("volume-dragged"); print("gap dragged", have(r"Volume point \d"))
    if have(r"Volume point \d") == [t for t, _ in p]: failures.append("a volume point cannot be dragged")
none(); tool("Audio"); time.sleep(1); tap("^Sunny walk"); time.sleep(5); shot("long-music"); print("gap length with music", have(r"^\d\d:\d\d / "))
if have(r"^\d\d:\d\d / ")[0][-5:] <= "00:12": failures.append("the music was cut at the end of the video")
tap("^Play$"); time.sleep(6); tap("^Pause$|^Play$"); time.sleep(1)
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
