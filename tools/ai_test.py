"""The AI screen as a new user meets it: a wish, then a video is chosen, and the preview shows it. Then a voiceover text that goes into a video.
The server is the real one; the AI company is replaced by tools/fake_ai.py."""
import socket
from phone import *
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here); os.makedirs("files", exist_ok=True)
sh(sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", "-r", f"{root}/backend/requirements.txt")
footage("face-demographics-walking"); sh("cp", f"{here}/person.jpg", "files/boy.jpg")
ffmpeg("-ss", "4", "-t", "8", "-i", "files/face-demographics-walking.mp4", "-f", "lavfi", "-t", "8", "-i", "sine=330", "-vf", "fps=30,scale=1280:720", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-shortest", "walk.mp4")
env = {**os.environ, "APP_TOKEN": "testpassword1", "GEMINI_API_KEY": "x", "GEMINI_URL": "http://127.0.0.1:9001/openai"}
ai = subprocess.Popen([sys.executable, f"{here}/fake_ai.py", "files"], stdout=open("ai.log", "w"), stderr=subprocess.STDOUT)
server = subprocess.Popen([sys.executable, "-m", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"], cwd=f"{root}/backend", env=env, stdout=open("server.log", "w"), stderr=subprocess.STDOUT)
import atexit; atexit.register(lambda: (print("SERVER", open("server.log").read()[-1500:]), ai.kill(), server.kill()))
for _ in range(60):
    try: socket.create_connection(("127.0.0.1", 8000), 1).close(); break
    except OSError: time.sleep(1)
print("gap name of the app:", adb("shell", "true"), [l.strip() for l in sh(sorted(__import__("glob").glob(os.environ["ANDROID_HOME"] + "/build-tools/*/aapt2"))[-1], "dump", "badging", APK).splitlines() if l.startswith(("package:", "application-label:"))])
import phone
begin("walk.mp4"); base = phone.base; where_ = f"/data/data/{APP}/app_flutter/settings.json"; first = set(adb("shell", f"ls {base}").split())
m = {"white": False, "server": "http://10.0.2.2:8000", "password": "testpassword1", "shares": True}
open("settings.json", "w").write(json.dumps(m)); adb("push", "settings.json", where_); adb("shell", f"chown $(stat -c %u:%g {base}) {where_}; restorecon {where_}; chcon $(stat -c %C {base}) {where_}")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); wait("New Video", 90)


def write(text):
    for _ in range(4):   # a slow emulator can swallow letters
        press([q for t, q in nodes() if t.startswith("FIELD")][0]); time.sleep(2); adb("shell", "input keyevent KEYCODE_MOVE_END " + " ".join(["67"] * 40)); adb("shell", f"input text '{text.replace(' ', '%s')}'"); time.sleep(3)
        ok = any(t.startswith("FIELD") and text in t for t, _ in nodes()); adb("shell", "input keyevent 111", check=False); time.sleep(1.5)
        if ok: return


def newest():
    d = sorted(set(adb("shell", f"ls {base}").split()) - first)[-1]; return json.loads(adb("shell", f"cat {base}/{d}/draft.json"))


# --- edit my video: no video is open, so one is chosen; then it is seen
tap("^Make with AI"); wait("What do you want to make"); time.sleep(2); shot("ai-screen"); write("Put the last clip first"); tap("^Edit my video"); wait("Choose the video to edit"); shot("choose-title"); choose("walk.mp4")
time.sleep(6); settle(); view("video-under-the-ai"); wait("^Undo this$", 120); time.sleep(6); settle(); a = view("video-after-the-change")
press(wait("^Play$")[0][1]); time.sleep(1.5); b = view("playing-1"); time.sleep(1.5); c = view("playing-2"); print("gap the preview moves by", round(far(b, c), 1)); (failures.append("the preview stands still") if far(b, c) < 1 else None)
[press(q) for t, q in nodes() if t == "Pause"]; time.sleep(1); tap("^Done$"); time.sleep(3); view("editor"); tap("^Close project$"); wait("Recent projects"); time.sleep(3)

# --- a text for the voice goes into a video
tap("^Make with AI"); wait("What do you want to make"); time.sleep(2); write("A walk through my town"); press(reach("^Voiceover text")); time.sleep(2); tap("^Write my text$"); wait("Copy the text", 90); time.sleep(1); shot("voice-text")
press(reach("^Add to my video$")); got = wait("Choose the video for the voice|voice could not be made", 120); print("gap voice:", got[0][0]); shot("voice-made")
if got[0][0].startswith("Choose"):
    choose("walk.mp4"); wait("The voice is added", 60); shot("voice-added"); time.sleep(4); settle(); view("voice-editor"); j = newest(); s = [c for t in j["tracks"] for c in t["clips"] if c["type"] == "audio"]; print("gap spoken:", [(c["startUs"], c["durationUs"]) for c in s])
    if len(s) != 1 or s[0]["startUs"] != 0 or s[0]["durationUs"] < 1500000: failures.append("the voice is not in the video")
    else:
        d = sorted(set(adb("shell", f"ls {base}").split()) - first)[-1]; adb("pull", s[0]["source"].replace("file://", ""), "voice.wav")
        print("gap loudness of the voice:", re.findall(r"RMS level dB: \S+", subprocess.run(["ffmpeg", "-i", "voice.wav", "-af", "astats=metadata=0:measure_perchannel=none", "-f", "null", "-"], capture_output=True, text=True).stderr))
else: print("gap this emulator has no voice")
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
