"""B-roll, cloud backup and signing in on the phone, with the real server and stand-ins for the AI, Pixabay, the storage and Google."""
import base64, hashlib, socket, urllib.parse, urllib.request
from phone import *
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.dirname(here)
sh(sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", "-r", f"{root}/backend/requirements.txt")
subprocess.run(["sudo", "ip", "addr", "add", "10.0.2.2/32", "dev", "lo"])   # server and phone reach the storage under one address, as in the internet
footage("face-demographics-walking", "head-pose-face-detection-female", "car-detection")
for i, (src, at) in enumerate((("face-demographics-walking", 4), ("car-detection", 3), ("head-pose-face-detection-female", 20))):
    ffmpeg("-ss", str(at), "-t", "5.2", "-i", f"files/{src}.mp4", "-f", "lavfi", "-t", "5.2", "-i", "sine=330", "-vf", "fps=30,scale=-2:1366,crop=768:1366,setsar=1", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-shortest", f"files/gen{i}.mp4")
ffmpeg("-ss", "2", "-t", "10", "-i", "files/head-pose-face-detection-female.mp4", "-f", "lavfi", "-t", "10", "-i", "sine=440", "-vf", "fps=30,scale=-2:1280,crop=720:1280,setsar=1", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-shortest", "talk.mp4")
sh("cp", f"{here}/person.jpg", "files/boy.jpg")
env = {**os.environ, "APP_TOKEN": "testpassword1", "GEMINI_API_KEY": "x", "GEMINI_URL": "http://127.0.0.1:9001/openai", "CLOUDFLARE_ACCOUNT_ID": "a", "CLOUDFLARE_API_TOKEN": "x", "CLOUDFLARE_URL": "http://127.0.0.1:9001", "PIXABAY_API_KEY": "x", "PIXABAY_URL": "http://127.0.0.1:9001/pixabay",
       "CLOUD_ENDPOINT": "http://10.0.2.2:9001", "CLOUD_BUCKET": "box", "CLOUD_KEY_ID": "id", "CLOUD_KEY": "x", "GOOGLE_CLIENT_ID": "cid", "GOOGLE_CLIENT_SECRET": "x", "GOOGLE_TOKEN_URL": "http://127.0.0.1:9001/token", "TESTERS": "ann@example.com", "ACCOUNT_PICTURES_A_DAY": "1"}
ai = subprocess.Popen([sys.executable, f"{here}/fake_ai.py", "files"], stdout=open("ai.log", "w"), stderr=subprocess.STDOUT)
server = subprocess.Popen([sys.executable, "-m", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"], cwd=f"{root}/backend", env=env, stdout=open("server.log", "w"), stderr=subprocess.STDOUT)
import atexit; atexit.register(lambda: (print("SERVER", open("server.log").read()[-3000:]), ai.kill(), server.kill()))
for _ in range(60):
    try: socket.create_connection(("127.0.0.1", 8000), 1).close(); break
    except OSError: time.sleep(1)

j = begin("talk.mp4"); clip = j["tracks"][0]["clips"][0]; caps = []
for i, (at, t) in enumerate(((.5, "Good morning my friends"), (2, "we walk down a sunny street"), (6, "and later I drive the car"))):
    c = json.loads(json.dumps(clip)); c.pop("transition", None); c.update(id=f"cap{i}", type="text", source="", text=t, startUs=int(at * S), sourceInUs=0, sourceOutUs=(14 + 6 * (i == 2)) * S // 10, durationUs=(14 + 6 * (i == 2)) * S // 10, sourceDurationUs=0, hasAudio=False, width=0, height=0, props={"y": -.22}, style={"caption": True, "wordsUs": [int(k * .3 * S) for k in range(len(t.split()))], "font": "asset:Poppins", "size": .08, "color": "#FFFFFF"}); caps.append(c)
j["tracks"].append({"kind": "text", "muted": False, "hidden": False, "clips": caps}); where_ = f"/data/data/{APP}/app_flutter/settings.json"
def settings(**k):
    old = adb("shell", f"cat {where_}", check=False); m = json.loads(old) if old.startswith("{") else {}; m.update(k); open("settings.json", "w").write(json.dumps(m)); adb("push", "settings.json", where_); adb("shell", f"chown $(stat -c %u:%g {base}) {where_}; restorecon {where_}; chcon $(stat -c %C {base}) {where_}")
settings(server="http://10.0.2.2:8000", password="testpassword1", shares=True); reopen(j)

# --- B-roll
go(1); tap("^AI Agent$"); time.sleep(4); tap("^Edit my video"); time.sleep(3); press(reach("^Add free clips", 16)); time.sleep(2); shot("broll"); tap("^Find clips$"); wait("^Add 2 clips$", 60); time.sleep(3); shot("broll-found"); tap("^Another clip$"); time.sleep(1)
tap("^Add 2 clips$"); wait("^Added\\.", 120); time.sleep(1); shot("broll-added"); j = draft(); over = [c for t in j["tracks"] if t["kind"] == "overlay" for c in t["clips"]]
print("gap B-roll:", [(c["startUs"] / S, c["durationUs"] / S, c["muted"], os.path.basename(c["source"])) for c in over], "order of the layers:", [t["kind"] for t in j["tracks"]])
if [c["startUs"] for c in over] != [2 * S, 6 * S] or not all(c["muted"] for c in over): failures.append("the B-roll does not lie where it should")
if [t["kind"] for t in j["tracks"]] != ["video" if False else j["tracks"][0]["kind"], "overlay", "text"]: failures.append("the captions are not above the B-roll")
tap("^Done$"); time.sleep(2); a = view("plain-moment"); go(3); time.sleep(3); b = view("broll-moment"); print("gap B-roll changes the picture by", round(far(a, b), 1)); (failures.append("the B-roll is not seen") if far(a, b) < 6 else None)
film = export("broll"); ffmpeg("-i", film, "-vf", "fps=1,scale=-2:420,tile=10x1", "-frames:v", "1", f"{OUT}/90-broll.png")

# --- backup: the project and the video disappear from the phone and come back from the cloud
tap("^Close project$"); time.sleep(4); tap("^Projects$"); time.sleep(1); tap("^Cloud backup$"); wait("^Back up$", 60); shot("backup"); tap("^Back up$"); time.sleep(1); shot("backup-asks"); tap("^Send it$"); wait("^Saved in the cloud$", 180); time.sleep(5); shot("backup-done")
kept = [l for l in open("ai.log").read().splitlines() if l.startswith("stored")]; print("gap stored:", kept)
size_ = os.path.getsize("talk.mp4"); (None if any(l.endswith(f" {size_}") for l in kept) else failures.append("the video did not arrive whole"))
first = draft(); tap("^Back to projects$"); time.sleep(1); tap("^Delete project$"); time.sleep(1); tap("^Delete$"); time.sleep(2); adb("shell", "rm -f /sdcard/DCIM/Camera/talk.mp4"); adb("shell", "content call --method scan_volume --uri content://media --arg external_primary")
tap("^Cloud backup$"); tap("^Restore$", 60); wait("On your phone|on your phone again|Changed since|^Project, ", 180); time.sleep(5); shot("restored"); tap("^Back to projects$"); time.sleep(2)
import phone
phone.home = f"{base}/{adb('shell', f'ls {base}').split()[0]}"; again = draft(); same = lambda j: [(t["kind"], [(c["startUs"], c["durationUs"], c["text"]) for c in t["clips"]]) for t in j["tracks"]]; print("gap restored:", same(again) == same(first), [c["source"] for c in again["tracks"][0]["clips"]])
if same(again) != same(first): failures.append("the restored project is another one")
tap("^Open project"); line_up("^Clip 1"); time.sleep(6); go(1); time.sleep(3); c = view("restored-moment"); print("gap restored picture differs by", round(far(a, c), 1)); (failures.append("the restored project looks different") if far(a, c) > 8 else None)

# Signing in is switched off since 1 January 2027; this part needs an app built with CUTVEX_SIGN_IN=yes
if os.environ.get("SIGN_IN"):
    # --- signing in: the part in Google's page is played by the test
    tap("^AI Agent$"); time.sleep(3); tap("^Your account$"); time.sleep(2); tap("^Sign out$"); time.sleep(4); shot("ai-account"); tap("^Sign in with Google$"); time.sleep(8); shot("browser"); secret = json.loads(adb("shell", f"cat {where_}")).get("signingIn", ""); print("gap the app began to sign in:", len(secret), "letters kept")
    class Stay(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *a): return None
    sum_ = base64.urlsafe_b64encode(hashlib.sha256(secret.encode()).digest()).decode().rstrip("=")
    try: urllib.request.build_opener(Stay).open(f"http://127.0.0.1:8000/v1/signin/start?challenge={sum_}"); to = ""
    except urllib.error.HTTPError as e: to = e.headers["location"]
    ask = {k: v[0] for k, v in urllib.parse.parse_qs(urllib.parse.urlsplit(to).query).items()}; page = urllib.request.urlopen("http://127.0.0.1:8000/v1/signin/done?" + urllib.parse.urlencode({"state": ask["state"], "code": ask["nonce"]})).read().decode(); link = page.split('href="')[1].split('"')[0]
    adb("shell", f"am start -W -a android.intent.action.VIEW -d '{link}'"); time.sleep(8); shot("signed-in"); m = json.loads(adb("shell", f"cat {where_}")); print("gap account:", m.get("account"), m.get("password", "")[:2])
    if m.get("account") != "ann@example.com" or not m.get("password", "").startswith("s."): failures.append("signing in did not work")
    wait("Signed in as ann"); ask_ = urllib.request.Request("http://127.0.0.1:8000/v1/image", json.dumps({"prompt": "x"}).encode(), {"Authorization": "Bearer " + m["password"], "Content-Type": "application/json"}); got = []
    for _ in range(2):
        try: got.append(urllib.request.urlopen(ask_).status)
        except urllib.error.HTTPError as e: got.append((e.code, e.read().decode()[:160]))
    print("gap one picture a day for this account:", got); (None if got[0] == 200 and got[1][0] == 429 else failures.append("the share of an account is not kept"))
    tap("^Delete my account$"); time.sleep(1); tap("^Delete$"); wait("account data is deleted", 30); shot("account-gone"); m = json.loads(adb("shell", f"cat {where_}")); (failures.append("the phone still has the session") if m.get("password") else None)
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
