"""What was added on 25 December: templates, copy and paste, the AI Agent, a video from an idea, first pictures at once.
The AI companies are replaced by tools/fake_ai.py; app and server are the real ones. Footage: github.com/intel-iot-devkit/sample-videos (CC BY 4.0)."""
import base64, socket, urllib.request
from phone import *
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here); os.makedirs("files", exist_ok=True)
sh(sys.executable, "-m", "pip", "install", "-q", "-r", f"{root}/backend/requirements.txt")
footage("face-demographics-walking", "head-pose-face-detection-female", "car-detection")
for name, src, at in (("walk.mp4", "face-demographics-walking", 4), ("face.mp4", "head-pose-face-detection-female", 20), ("cars.mp4", "car-detection", 3)):
    ffmpeg("-ss", str(at), "-t", "6", "-i", f"files/{src}.mp4", "-f", "lavfi", "-t", "6", "-i", "sine=330", "-vf", "fps=30,scale=1280:720", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-shortest", name)
for i, src in enumerate(("walk.mp4", "cars.mp4", "face.mp4")): ffmpeg("-i", src, "-t", "5.2", "-vf", "crop=405:720,scale=768:1366,setsar=1", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", f"files/gen{i}.mp4")
sh("cp", f"{here}/person.jpg", "person.jpg"); sh("cp", f"{here}/person.jpg", "files/boy.jpg")
# The real server with stand-ins behind it
env = {**os.environ, "APP_TOKEN": "testpassword1", "GEMINI_API_KEY": "x", "FAL_KEY": "x", "CLOUDFLARE_ACCOUNT_ID": "a", "CLOUDFLARE_API_TOKEN": "x",
       "GEMINI_URL": "http://127.0.0.1:9001/openai", "FAL_URL": "http://127.0.0.1:9001/fal", "FAL_QUEUE_URL": "http://127.0.0.1:9001/queue", "CLOUDFLARE_URL": "http://127.0.0.1:9001"}
ai = subprocess.Popen([sys.executable, f"{here}/fake_ai.py", "files"], stdout=open("ai.log", "w"))
server = subprocess.Popen([sys.executable, "-m", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"], cwd=f"{root}/backend", env=env, stdout=open("server.log", "w"), stderr=subprocess.STDOUT)
import atexit; atexit.register(lambda: (ai.kill(), server.kill()))   # or the test would never end
for _ in range(60):
    try: socket.create_connection(("127.0.0.1", 8000), 1).close(); break
    except OSError: time.sleep(1)
PART = sys.argv[2]
install("walk.mp4", "face.mp4", "cars.mp4", "person.jpg")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); wait("New Video", 60); shot("home")
if [t for t, _ in nodes() if "100 tools" in t]: failures.append("the list of tools is still on the first screen")

# 1 --- templates: the previews, then one with real footage
if PART == "templates":
    tap("^Templates"); wait("^Birthday$"); began = time.time()
    for k in range(16):
        time.sleep(24); shot(f"templates-{k}")
        adb("shell", f"input swipe {size[0]//2} {int(size[1]*.88)} {size[0]//2} {int(size[1]*.30)} 1200"); time.sleep(1.5)
    print("gap seeing all previews took", round(time.time() - began), "s")
    adb("root", check=False); time.sleep(4)
    where_ = f"/data/data/{APP}/cache/templates6"
    got = adb("shell", f"ls {where_}", check=False).split(); print("gap previews made:", len(got), got)
    if len([g for g in got if g.endswith(".jpg")]) < 45: failures.append(f"only {len(got)} of 45 previews were made")
    for k in range(0, len(got), 5):   # 8 moments of each, to look at
        for g in got[k:k + 5]: adb("pull", f"{where_}/{g}", f"strip-{g}", check=False)
        part = [g for g in got[k:k + 5] if os.path.exists(f"strip-{g}")]
        if len(part) < 2: continue
        ffmpeg(*sum((["-i", f"strip-{g}"] for g in part), []), "-filter_complex", "".join(f"[{i}]scale=2400:-2,pad=2400:290:0:0[s{i}];" for i in range(len(part))) + "".join(f"[s{i}]" for i in range(len(part))) + f"vstack=inputs={len(part)}", "-q:v", "5", f"sheet{k}.jpg")
        print(f"SHEET strips{k//5} " + base64.b64encode(open(f"sheet{k}.jpg", "rb").read()).decode()); print("gap strips", k // 5, part, flush=True)
    for _ in range(14): adb("shell", f"input swipe {size[0]//2} {int(size[1]*.3)} {size[0]//2} {int(size[1]*.88)} 300")
    time.sleep(2); tap("^Birthday$"); time.sleep(3); shot("template-page"); tap("^Choose photos and videos$"); choose("walk.mp4", "face.mp4", "person.jpg", "cars.mp4")
    wait("^Edit texts$", 120); time.sleep(3); view("template-filled"); time.sleep(3); view("template-playing")
    adb("shell", "input keyevent 111", check=False); tap("^Done$"); time.sleep(1); shot("template-timeline"); line_up("^(Clip|Layer) "); 
    if [t for t, _ in nodes() if t == "Pause"]: tap("^Pause$")
    print("gap template layers:", len([t for t, _ in nodes() if t.startswith("Layer")]))
    f = export("template"); ffmpeg("-i", f, "-vf", "fps=1.5,scale=-2:300,tile=12x2", "-frames:v", "1", f"{OUT}/91-template-film.png")
    tap("^Close project$"); wait("Recent projects"); time.sleep(3); shot("home-after-template")

# 2 --- opening a project: the first picture is there at once, also on the export screen
if PART == "templates":
    tap("^Open project"); time.sleep(.7); first = view("opened-at-once", (0, int(size[1] * .14), size[0], int(size[1] * .4)))
    line_up("^(Clip|Layer) "); time.sleep(6); tap("^Export$"); time.sleep(.6); view("export-at-once", (0, int(size[1] * .12), size[0], int(size[1] * .4))); wait("Frame rate"); tap("^Back to editor$"); time.sleep(1)
    tap("^Close project$"); wait("Recent projects"); time.sleep(1)

def have(what): return [t for t, _ in nodes() if re.match(what, t)]


# 3 --- copy, touch to stop, several at once
if PART == "editing":
    tap("New Video"); choose("walk.mp4", "cars.mp4"); line_up("^Clip 2"); time.sleep(4); go(3)
    def clips(): return [t for t, _ in nodes() if re.match("Clip|Layer", t)]
    hit = [b for t, b in nodes() if t.startswith("Clip 1")][0]; cx, cy = (max(hit[0], size[0] * .2) + size[0] * .5) / 2, (hit[1] + hit[3]) // 2
    adb("shell", f"input swipe {int(cx)} {cy} {int(cx)} {cy} 900"); time.sleep(1.5); shot("held")
    wait("^Select clips$"); total = wait(r"^\d\d:\d\d / ")[0][0][-5:]; tap("^Copy$"); time.sleep(3); shot("copied")
    longer = wait(r"^\d\d:\d\d / ")[0][0][-5:]; print("gap copy: length", total, "->", longer, clips())
    if longer <= total: failures.append("no copy was made")
    tap("^Undo$"); time.sleep(2)
    if wait(r"^\d\d:\d\d / ")[0][0][-5:] != total: failures.append("one undo does not take the copy back")
    # A touch on the timeline while it plays stops it at once.
    none(); go(1); tap("^Play$"); time.sleep(3); adb("shell", f"input tap {int(size[0]*.8)} {cy - 85}"); time.sleep(1.5); a = where(); shot("touched"); time.sleep(3); print("gap after a touch while playing:", a, where(), have("^Play$|^Pause$"))
    if where() != a or not have("^Play$"): failures.append("a touch does not stop the video")
    tap("^Undo$") if len(clips()) > 2 else None
    go(1); tool("Stickers"); tap("🔥|😀"); time.sleep(3); none(); tool("Overlay"); choose("person.jpg"); time.sleep(6); tap("^Select clips$"); time.sleep(1); tap("^Layer 1 clip 1"); time.sleep(1); shot("several"); wait("^2 chosen$")
    tap("^Copy$"); time.sleep(4); shot("several-copied")
    n = len([t for t in clips() if t.startswith("Layer")]); print("gap layers after copying two:", n)
    if n < 4: failures.append("two layers were not copied together")
    tap("^Back to all tools$"); time.sleep(1); shot("many-rows")

# 4 --- the server and the agent
if PART == "agent":
    def clips(): return [t for t, _ in nodes() if re.match("Clip|Layer", t)]
    b = min((q for t, q in wait("^Cutvex$")), key=lambda q: q[2] - q[0]); x, y = (b[0] + b[2]) // 2, (b[1] + b[3]) // 2   # seven taps on the logo: the owner's page
    adb("shell", ";".join([f"input tap {x} {y}"] * 9)); wait("^Owner setup$"); time.sleep(1); tap("^Speed report$"); wait("Speed on this phone"); shot("speed-report"); tap("^Close$"); time.sleep(1); press(reach("^Show the setup steps$", 16)); time.sleep(2); shot("guide-cost"); tap("^Start$"); time.sleep(1)
    for _ in range(3): tap("^Next"); time.sleep(1)
    shot("guide-connect")
    def fill(k, text):
        for _ in range(4):   # a slow emulator can swallow letters
            press([q for t, q in nodes() if t.startswith("FIELD")][k]); time.sleep(2)
            adb("shell", "input keyevent KEYCODE_MOVE_END " + " ".join(["67"] * 40)); time.sleep(1); adb("shell", f"input text '{text}'"); time.sleep(2)
            now = [t for t, _ in nodes() if t.startswith("FIELD")][k][6:].strip(); adb("shell", "input keyevent 111", check=False); time.sleep(1.5)
            if now == text or now == "\u2022" * len(text): return
            print("typed wrong:", repr(now))
    fill(0, "http://10.0.2.2:8000"); fill(1, "testpassword1"); press(reach("^Connect$")); time.sleep(4); press(reach("^Test connection$")); done = wait("models? works?|cannot|does not", 60); shot("models"); print("gap connection:", [t for t, _ in nodes() if "works" in t or "optional" in t]); tap("^Close owner setup$"); time.sleep(1.5)
    tap("New Video"); choose("walk.mp4", "cars.mp4"); line_up("^Clip 2"); time.sleep(4); tap("^AI Agent$"); time.sleep(3); shot("ai-screen"); tap("^Edit my video"); time.sleep(3); shot("agent-ready")
    def ask(text):
        for _ in range(4):
            boxes = [q for t, q in nodes() if t.startswith("FIELD")]; print("gap fields before:", boxes); press(max(boxes, key=lambda q: q[3])); time.sleep(4)      # the panel moves up with the keyboard
            shot("agent-keyboard"); boxes = [q for t, q in nodes() if t.startswith("FIELD")]; print("gap fields with the keyboard:", boxes)
            adb("shell", f"input text '{text.replace(' ', '%s')}'"); time.sleep(3)
            if any(t.startswith("FIELD") and text in t for t, _ in nodes()): break
            print("typing went wrong:", [t for t, _ in nodes()][:12])
        shot("agent-typing"); tap("^Send$")
    before = clips(); ask("Put the last clip first"); tap("^I agree$"); wait("^Undo this$", 120); time.sleep(1); shot("agent-done"); bad = [t for t, _ in nodes() if "command" in t or "{" in t]; failures.extend(["code is shown"] if bad else [])
    ask("Do something impossible"); wait("nothing was changed", 60); shot("agent-honest"); time.sleep(1)
    before_fx = view("agent-before-effect"); ask("add effects to the timeline"); wait(r"[\s\S]*Effect \"", 90); time.sleep(4); after_fx = view("agent-effect"); print("gap the effect changes the picture by", round(far(before_fx, after_fx), 1))
    if [t for t, _ in nodes() if "command" in t or "{" in t]: failures.append("code is shown")
    if far(before_fx, after_fx) < 1: failures.append("the effect of the AI does not show")
    tap("^Undo this$"); time.sleep(3); tap("^Done$"); time.sleep(3); view("agent-result"); now = clips(); print("gap agent: before", before, "after", now, [t for t, _ in nodes() if t.startswith("Seam")])
    tap("^Undo$"); time.sleep(3); back = clips(); print("gap agent undone:", back)
    if [t for t in back if t.startswith("Layer")] or not [t for t in now if t.startswith("Layer")] or wait(r"^\d\d:\d\d / ")[0][0][-5:] != "00:12": failures.append("one undo does not take the plan of the agent back")
    tap("^Close project$"); wait("Recent projects"); time.sleep(1)

# 5 --- a video from an idea
if PART == "agent":
    tap("^AI video"); time.sleep(3); b = [q for t, q in nodes() if t.startswith("FIELD")][0]; press(b); time.sleep(1.5); adb("shell", "input text 'a%sboy%swho%sloves%sto%sdance'"); time.sleep(1); adb("shell", "input keyevent 111", check=False); time.sleep(1.5)
    press(reach("^15 s$")); time.sleep(1); press(reach("^Show me the scenes$")); wait("Leo dances", 60); time.sleep(1); shot("scenes")
    press(reach("^Looks good, make it$", 14)); time.sleep(6); shot("making")
    press(wait("^Try again$", 40)[0][1]); time.sleep(3); shot("retrying"); wait("All scenes are ready", 90); print("gap jobs:", open("ai.log").read().split("\n"))
    press(reach("^Open my video$", 14)); done = wait("^Export$|There is no voice", 240); shot("placed"); print("gap placed:", done[0][0])
    if done[0][0] != "Export": print("gap this emulator has no voice; the rest is placed"); press(reach("^Open my video$", 8))
    time.sleep(3); line_up("^(Clip|Layer) "); print("gap idea on the timeline:", clips(), [t for t, _ in nodes() if t.startswith("Seam")])
    go(1); view("idea-1"); go(6); view("idea-6"); go(11); view("idea-11")
    f = export("idea"); ffmpeg("-i", f, "-vf", "fps=1,scale=-2:300,tile=14x1", "-frames:v", "1", f"{OUT}/92-idea-film.png")
    info = json.loads(sh("ffprobe", "-v", "error", "-show_streams", "-of", "json", f)); print("stream idea:", [(s["codec_name"], s.get("width"), s.get("height"), s["duration"]) for s in info["streams"]])

log = open("server.log").read(); assert "testpassword1" not in log, "the server writes its password into its log"
server.kill(); ai.kill()
crashed = crashes(); print("crashes:", crashed); print("\n".join(l[-170:] for l in adb("logcat", "-d", "-s", "Cutvex", check=False).splitlines()[-25:]))
assert not crashed and not failures, failures
print("PHONE TEST PASSED")
