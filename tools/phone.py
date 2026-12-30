"""Helpers for the tests that use the finished APK like a person would, on an emulated phone."""
import json, os, re, subprocess, sys, time
import xml.etree.ElementTree as ET

APK, OUT, APP = sys.argv[1], "phone-test", os.environ.get("APP_ID", "com.example.kineo_studio" if "before/" in sys.argv[1] else "com.cutvex.editor.test")
os.makedirs(OUT, exist_ok=True)


def sh(*a, check=True, binary=False):
    try: r = subprocess.run(a, capture_output=True, timeout=300 if a[0] == "adb" else 1500)
    except subprocess.TimeoutExpired:
        try: print("LAST LINES", "\n".join(l[:230] for l in open("/tmp/logcat.txt", errors="replace").read().splitlines()[-90:]))
        except OSError: pass
        raise SystemExit(f"FAILED: the emulator hangs ({' '.join(map(str, a))[:90]})")
    if check and r.returncode:
        raise SystemExit(f"FAILED {' '.join(a)}\n{r.stdout.decode(errors='replace')}{r.stderr.decode(errors='replace')}")
    return r.stdout if binary else r.stdout.decode(errors="replace")


def adb(*a, **k): return sh("adb", *a, **k)


def diagnose():
    """Says what every thread of the app is doing, and why it ended if it did."""
    print("EXIT", adb("shell", f"dumpsys activity exit-info {APP}", check=False)[:2500])
    print("CRASH", adb("logcat", "-b", "crash", "-d", check=False)[-6000:])
    print("LOG", "\n".join(l for l in adb("logcat", "-d", check=False).splitlines() if re.search(r"Cutvex |ANR|AudioTrack|am_kill|MediaCodec: |kineo|flutter ", l))[-6000:])
    pid = adb("shell", f"pidof {APP}", check=False).strip()
    if pid:
        adb("root", check=False); time.sleep(3)
        adb("shell", f"kill -3 {pid}", check=False); time.sleep(6)
        t = adb("shell", "cat $(ls -t /data/anr/* | head -1)", check=False)
        for part in re.split(r"\n\n", t):
            if re.search(r'^"(main|cutvex|\d+\.ui|\d+\.raster)', part, re.M): print(part[-3500:], "\n")


shots = 0
def shot(name):
    global shots
    shots += 1
    with open(f"{OUT}/{shots:02d}-{name}.png", "wb") as f:
        f.write(adb("exec-out", "screencap", "-p", binary=True))
    print("shot", name, flush=True)


def shots_now(): return shots


def moving(a, b):
    """The picture must have changed between two screenshots taken while playing."""
    raw = [sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{n}", "-vf", "crop=iw:ih*0.44:0:ih*0.14,scale=32:32,format=gray", "-f", "rawvideo", "-", binary=True)
           for n in sorted(x for x in os.listdir(OUT) if re.search(f"-({a}|{b})\\.png", x))]
    d = max(abs(x - y) for x, y in zip(*raw))
    print("gap motion", a, b, d)
    if d < 12: diagnose(); failures.append(f"the preview stands still between {a} and {b}")


def settle(limit=40):
    """The emulator draws in software; wait until its preview stops changing."""
    last = None
    for _ in range(limit // 2):
        raw = adb("exec-out", "screencap", "-p", binary=True)
        open("/tmp/s.png", "wb").write(raw)
        now = sh("ffmpeg", "-v", "error", "-y", "-i", "/tmp/s.png", "-vf", "crop=iw:ih*0.44:0:ih*0.14,scale=32:32,format=gray", "-f", "rawvideo", "-", binary=True)
        if last is not None and max(abs(a - b) for a, b in zip(now, last)) < 6: return
        last = now; time.sleep(2)


def picture(name):
    """Fails when the preview area is black."""
    shot(name)
    f = f"{OUT}/{shots:02d}-{name}.png"
    px = sh("ffmpeg", "-v", "error", "-i", f, "-vf", "crop=iw:ih*0.44:0:ih*0.14,scale=16:16,format=gray", "-f", "rawvideo", "-", binary=True)
    print("preview brightness", name, max(px))
    if max(px) < 60:
        diagnose()
        failures.append(f"{name}: preview is black")


def yellow_bar(name):
    """The portrait test clip must show its second bar in yellow: right colours, shape and rotation."""
    f = f"{OUT}/{shots:02d}-{name}.png"
    r, g, b = sh("ffmpeg", "-v", "error", "-i", f, "-vf", "crop=8:8:iw*0.41:ih*0.28,scale=1:1,format=rgb24",
                 "-f", "rawvideo", "-", binary=True)[:3]
    print("yellow bar", name, (r, g, b))
    if not (r > 130 and g > 130 and b < 70):
        failures.append(f"{name}: wrong colours {(r, g, b)}")


failures = []
def nodes():
    for _ in range(4):
        adb("shell", "uiautomator dump /sdcard/ui.xml", check=False)
        try:
            root = ET.fromstring(adb("shell", "cat /sdcard/ui.xml", check=False))
        except ET.ParseError:
            time.sleep(1); continue
        found = []
        for n in root.iter("node"):
            x = [int(v) for v in re.findall(r"\d+", n.get("bounds"))]
            name = n.get("text") or n.get("content-desc") or n.get("hint") or ""
            if n.get("class", "").endswith("EditText"): name = "FIELD " + name
            found.append((name, x))
        return found
    return []


def wait(pattern, seconds=30):
    end = time.time() + seconds
    while time.time() < end:
        seen = nodes()
        if any("Launcher isn't responding" in n[0] for n in seen):
            press(next(n for n in seen if n[0] == "Wait")[1]); time.sleep(2); continue
        hit = [n for n in seen if re.search(pattern, n[0], re.S)]
        if hit: return hit
        time.sleep(1)
    shot("missing")
    print("ON SCREEN:", [n[0] for n in nodes() if n[0]])
    diagnose()
    raise SystemExit(f"FAILED: never saw {pattern!r}")


def press(box): adb("shell", f"input tap {(box[0]+box[2])//2} {(box[1]+box[3])//2}")
def tap(pattern, seconds=30): press(wait(pattern, seconds)[0][1])


def footage(*names):
    """Real footage for testing: github.com/intel-iot-devkit/sample-videos (CC BY 4.0)."""
    os.makedirs("files", exist_ok=True)
    for n in names:
        sh("curl", "-sfL", "--retry", "8", "--retry-all-errors", "--retry-delay", "7", "-o", f"files/{n}.mp4", f"https://raw.githubusercontent.com/intel-iot-devkit/sample-videos/master/{n}.mp4")


def ffmpeg(*a): sh("ffmpeg", "-y", "-v", "error", *a)

size = [0, 0]
line = 0   # height of the toolbar on the screen
GENERAL = {"Edit", "Audio", "Text", "Captions", "Stickers", "Adjust all", "Aspect ratio", "Draw", "Add media", "Templates", "Edit texts"}
BOTH = {"Overlay", "Mask", "Keyframe", "Remove BG", "Effects", "Filters", "Split"}   # act on the clip under the playhead when none is chosen


def install(*media):
    adb("shell", "mkdir -p /sdcard/DCIM/Camera")
    for f in media: adb("push", f, "/sdcard/DCIM/Camera/")
    adb("shell", "content call --method scan_volume --uri content://media --arg external_primary")
    adb("shell", "settings put global hide_error_dialogs 1")  # slow emulator launcher, not our app
    adb("install", "-r", APK)
    adb("logcat", "-c")
    p = subprocess.Popen(["adb", "logcat"], stdin=subprocess.DEVNULL, stdout=open("/tmp/logcat.txt", "w"), stderr=subprocess.DEVNULL, start_new_session=True)
    import atexit; atexit.register(p.kill)
    size[:] = [int(v) for v in re.findall(r"\d+", adb("shell", "wm size"))][:2]


def choose(*names):
    """Ticks files in Cutvex's gallery in this order and adds them."""
    end = time.time() + 40
    while time.time() < end:
        seen = nodes()
        ask = [n for n in seen if re.match("^(Allow all|Allow|ALLOW)$", n[0])]
        if ask: press(ask[0][1]); time.sleep(2); continue
        if any(re.match("(Video|Photo) 1,|There are no", n[0]) for n in seen): break
        time.sleep(1)
    for i, name in enumerate(names):
        tap("^Videos" if name.endswith("mp4") else "^Photos"); time.sleep(1.5)
        tap(f"^(Video|Photo) \\d+, {re.escape(name)}"); time.sleep(1)
        if not [n for n in nodes() if re.search(f"{re.escape(name)}.*chosen as number {i + 1}$", n[0])]:
            failures.append(f"gallery: {name} is not number {i + 1}")
    shot("gallery-chosen")
    tap(rf"^Add \({len(names)}\)$")


def none():
    """Nothing is chosen any more."""
    back = [b for t, b in nodes() if t == "Back to all tools"]
    if back: press(back[0]); time.sleep(1.5)


def tool(name):
    """Goes to the right toolbar, scrolls to a button and presses it."""
    seen = nodes()
    back = [n for n in seen if n[0] == "Back to all tools"]
    if name in GENERAL and back: press(back[0][1]); time.sleep(1.5)
    if name not in GENERAL and name not in BOTH and not back: tap("^Edit$"); time.sleep(1.5)
    global line
    if not line: b = wait("^Split$")[0][1]; line = (b[1] + b[3]) // 2
    for _ in range(3): adb("shell", f"input swipe {size[0]//4} {line} {size[0]*4//5} {line} 200")
    time.sleep(1)
    for _ in range(14):
        hit = [n for n in nodes() if re.match(name + "$", n[0]) and n[1][1] > size[1] * .86 and n[1][2] - n[1][0] > 60]
        if hit: press(hit[0][1]); time.sleep(2); return
        adb("shell", f"input swipe {size[0]*3//4} {line} {size[0]//3} {line} 500"); time.sleep(1)
    shot("missing"); print("ON SCREEN:", nodes())
    raise SystemExit(f"FAILED: no tool {name}")


def pick(word, name=None):
    """Finds a filter, effect or transition with the search field and chooses it."""
    if [n for n in nodes() if n[0] == "Clear search"]: tap("^Clear search$"); time.sleep(1)
    if not [1 for t, _ in nodes() if t.startswith("FIELD")]: tap("^Search "); time.sleep(1.5)
    tap("^FIELD"); time.sleep(1.5)
    for _ in range(4):   # a slow emulator can swallow letters
        adb("shell", f"input text {word}"); time.sleep(2.5)
        if [1 for t, _ in nodes() if t.startswith("FIELD") and t[6:].strip().lower().startswith(word.lower())]: break
        adb("shell", "input keyevent KEYCODE_MOVE_END " + " ".join(["67"] * 24)); time.sleep(1)
    hit = [b for t, b in wait(f"^{name or word.capitalize()}$") if b[3] - b[1] > 60]
    press(hit[0] if hit else wait(f"^{name or word.capitalize()}$")[0][1]); time.sleep(3)


def small(f, w=48, h=27):
    raw = sh("ffmpeg", "-v", "error", "-i", f, "-vf", f"scale={w}:{h}:flags=area,format=gray", "-fps_mode", "passthrough", "-f", "rawvideo", "-", binary=True)
    n = w * h
    return [raw[i:i + n] for i in range(0, len(raw) - n + 1, n)]


def far(a, b): return sum(abs(x - y) for x, y in zip(a, b)) / len(a)


def crashes():
    log = adb("logcat", "-d", "-s", "Cutvex", check=False).splitlines()
    print("gap refused shaders:", [l for l in log if "does not work" in l or "ERROR" in l][:12])
    return [l for l in adb("logcat", "-d", check=False).splitlines() if "FATAL EXCEPTION" in l or ("flutter" in l and "Exception" in l)]


# ---- moving along the timeline by time ----
line_y = 0
def line_up(name="^Clip 1"):
    """Remembers how high the main track lies on the screen."""
    global line_y
    b = wait(name, 90)[0][1]; line_y = b[1] + 25
    return b


def where(): t = wait(r"^\d\d:\d\d / ")[0][0]; return int(t[:2]) * 60 + int(t[3:5])


def scroll(px, ms=900):
    a = size[0] * (.80 if px < 0 else .26)
    adb("shell", f"input swipe {int(a)} {line_y} {int(a + px)} {line_y} {ms}"); time.sleep(2); settle(12)


def go(s):
    """Near a second of the video."""
    none()
    for _ in range(24):
        d = s - where()
        if d == 0: return
        scroll(-max(-.5, min(.5, d * .13)) * size[0])
    print("gap could not reach", s, "now at", where())


def region():
    """The part of the screen between the top and the buttons, where the video is."""
    b = [q[1] for t, q in nodes() if t in ("Play", "Pause", "Done")]
    return 0, int(size[1] * .115), size[0], min(b) - 12 - int(size[1] * .115)


def view(name, box=None):
    shot(name); x, t, w, h = box or region()
    raw = sh("ffmpeg", "-v", "error", "-i", f"{OUT}/{shots_now():02d}-{name}.png", "-vf", f"crop={w}:{h}:{x}:{t},scale=36:36:flags=area,format=gray", "-f", "rawvideo", "-", binary=True)
    if max(raw) < 50: failures.append(f"{name}: the video is black")
    return raw


def reach(pattern, tries=10, down=True):
    """Scrolls an open drawer until something can be pressed."""
    for _ in range(tries):
        hit = [b for t, b in nodes() if re.search(pattern, t, re.S) and b[3] < size[1] * .97 and b[3] > b[1]]
        if hit: return hit[0]
        a, b = (.90, .70) if down else (.70, .90)
        adb("shell", f"input swipe {size[0]//2} {int(size[1]*a)} {size[0]//2} {int(size[1]*b)} 500"); time.sleep(1.2)
    shot("missing"); print("ON SCREEN:", [n[0] for n in nodes() if n[0]])
    raise SystemExit(f"FAILED: never reached {pattern!r}")


def export(name="export"):
    """Exports the open project and brings the file here."""
    tap("^Export$"); wait("Frame rate"); time.sleep(1); tap("^720p"); time.sleep(.5); began = time.time(); tap("about .*B")
    done = wait(r"Saved to your gallery|did not finish", 1500)
    if "did not" in done[0][0]: diagnose(); raise SystemExit("FAILED: export")
    newest = adb("shell", "ls -t $(find /sdcard/ -name 'Cutvex_*.mp4')").split()[0]
    adb("pull", newest, f"{OUT}/{name}.mp4"); print("gap", name, "took", round(time.time() - began), "s")
    tap("^Back to editor$"); time.sleep(2)
    return f"{OUT}/{name}.mp4"


# ---- projects written by the test itself: precise clips, without a hundred taps ----
S = 1000000
home = base = ""
def begin(*files):
    """Makes a project with these files from the gallery, closes the app and returns the project as it was saved."""
    global home, base
    adb("root", check=False); time.sleep(4); install(*files); adb("root"); time.sleep(4)
    adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); tap("New Video", 90); choose(*[f for f in files if not f.endswith((".ttf", ".wav"))]); line_up("^Clip "); time.sleep(6)
    tap("^Close project$"); time.sleep(4); adb("shell", f"am force-stop {APP}")
    base = f"/data/data/{APP}/app_flutter/projects"; home = sys.modules["__main__"].home = f"{base}/{adb('shell', f'ls {base}').split()[0]}"; sys.modules["__main__"].base = base
    return draft()


def draft(): return json.loads(adb("shell", f"cat {home}/draft.json"))


def reopen(j=None, *files):
    """Puts a changed project, and files it needs, on the phone and opens it."""
    adb("shell", f"am force-stop {APP}")
    for f in files: adb("push", f, f"{home}/{os.path.basename(f)}")
    if j is not None:
        j["playheadUs"] = 0; open("draft.json", "w").write(json.dumps(j)); adb("push", "draft.json", f"{home}/draft.json"); adb("shell", f"rm -f {home}/draft.json.bak")
    adb("shell", f"chown -R $(stat -c %u:%g {base}) {home}; restorecon -R {home}; chcon -R $(stat -c %C {base}) {home}")
    adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); time.sleep(5); tap("^Open project", 60); line_up("^Clip "); time.sleep(8)


def played(name, seconds):
    """Plays from the beginning and says how many new frames were shown and how long the picture stood."""
    adb("shell", f"log -p i -t CutvexMark {name}"); tap("^Play$"); time.sleep(seconds)
    for b in [b for t, b in nodes() if t == "Pause"]: press(b)
    time.sleep(3); log = adb("logcat", "-d", check=False); log = log[log.rfind(f"CutvexMark: {name}"):]
    new = [(int(a), int(b)) for a, b in re.findall(r"new frames (\d+), longest without one (\d+) ms", log)]
    stops = [(int(a), round(int(b) / 1000, 1)) for a, b in re.findall(r"no new frame for (\d+) ms at (\d+)", log)]
    out = sum(a for a, _ in new), max([b for _, b in new] + [0])
    print(f"gap PLAYED {name}: {out[0]} new frames, longest stop {out[1]} ms; over 0.2 s: {stops[:12]}", flush=True)
    return out
