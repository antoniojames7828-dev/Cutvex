"""Stands in for the AI companies while testing: fixed answers, no key, no cost. Only the tests use this; the server never does by itself."""
import base64, json, os, re, sys, time, uuid
from urllib.parse import parse_qs, unquote, urlsplit
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
FILES, polls, failed = sys.argv[1], {}, set()
BOX = {}   # what the cloud storage holds
SCENES = [("Morning", "The main character wakes up in a sunny room and starts to dance", "Leo wakes up and dances."),
          ("Street", "The main character dances down a street full of people", "The whole street watches him."),
          ("Stage", "An empty stage with one bright lamp", "And tonight the stage is his.")]


def agent(body):
    text = body["messages"][-1]["content"]; project = json.loads(re.search(r"Project now:\n(\{.*?\})\n\n", text, re.S)[1]); wish = text.split("\n\n")[-1]
    main = project["tracks"][0]["clips"]; last = main[-1]["id"]
    if "first" in wish:
        return "I will put the last clip first, add a title, transitions and music.", [
            ("moveClip", {"clipId": last, "index": 0}), ("setTransitionAll", {"type": "zoom", "durationSec": .6}),
            ("appAddText", {"text": "MY DAY", "atSec": .5, "seconds": 2.5, "look": "headline", "size": .16}), ("appSetFilter", {"filter": "warm", "strength": .5}), ("appAddMusic", {"song": "sunny_walk"})]
    if "effects" in wish.lower():   # some models write their commands down instead of calling the tools
        return 'Sure!\n```json\n[{"command":"appSetEffect","params":{"effect":"vhs","strength":1}}]\n```', []
    if "impossible" in wish or "Automatic check" in wish: return "I will do it.", [("deleteClip", {"clipId": "c999"})]
    return "I cannot do that here.", []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def answer(self, data, code=200):
        b = data if isinstance(data, bytes) else json.dumps(data).encode()
        self.send_response(code); self.send_header("content-length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def stored(self):
        """The few things of the S3 language that the server and the app use."""
        u = urlsplit(self.path); name = unquote(u.path)[5:]; ask = {k: v[0] for k, v in parse_qs(u.query).items()}
        if "X-Amz-Signature" not in ask: return self.answer({}, 403)
        if self.command == "PUT": BOX[name] = self.rfile.read(int(self.headers["content-length"])); print("stored", name, len(BOX[name]), flush=True); return self.answer(b"")
        if self.command == "DELETE": BOX.pop(name, None); print("gone", name, flush=True); return self.answer(b"", 204)
        if name: return self.answer(BOX[name]) if name in BOX else self.answer(b"", 404)
        return self.answer(("<ListBucketResult>" + "".join(f"<Contents><Key>{n}</Key><Size>{len(v)}</Size></Contents>" for n, v in sorted(BOX.items()) if n.startswith(ask["prefix"])) + "</ListBucketResult>").encode())
    def do_PUT(self): self.stored()
    def do_DELETE(self): self.stored()
    def do_GET(self):
        p = self.path
        if p.startswith("/box"): return self.stored()
        if p.startswith("/pixabay"):
            film = lambda n: {"id": n, "duration": 5, "user": f"Maker {n}", "pageURL": f"https://pixabay.com/videos/id-{n}/", "videos": {"small": {"url": f"http://10.0.2.2:9001/files/gen{n % 3}.mp4", "width": 768, "height": 1366, "size": 9, "thumbnail": "http://10.0.2.2:9001/files/boy.jpg"}}}
            return self.answer({"hits": [film(len(p) % 3), film(len(p) % 3 + 1)]})
        if p.startswith("/files/"): return self.answer(open(os.path.join(FILES, os.path.basename(p)), "rb").read())
        if "/models/search" in p: return self.answer({"result": [], "success": True})
        job = p.split("/requests/")[1].split("/")[0]
        if p.endswith("/status"):
            polls[job] = polls.get(job, 0) + 1
            return self.answer({"status": "COMPLETED" if polls[job] > 1 else "IN_PROGRESS"})
        self.answer({"video": {"url": f"http://10.0.2.2:9001/files/gen{job[-1]}.mp4"}})
    def do_POST(self):
        raw = self.rfile.read(int(self.headers["content-length"])); p = self.path
        if p == "/token":   # Google after signing in; the test hands the nonce over as the code
            who = {"aud": "cid", "iss": "https://accounts.google.com", "exp": time.time() + 600, "nonce": parse_qs(raw.decode())["code"][0], "email": "ann@example.com", "email_verified": True, "sub": "1"}
            return self.answer({"id_token": "h." + base64.urlsafe_b64encode(json.dumps(who).encode()).decode().rstrip("=") + ".s"})
        body = json.loads(raw or b"{}")
        if p.endswith("/chat/completions"):
            if body.get("tools"): said, calls = agent(body)
            elif "You choose B-roll" in body["messages"][0]["content"]:
                said, calls = json.dumps({"moments": [{"start": 2, "seconds": 2.5, "search": "sunny street"}, {"start": 6, "seconds": 3, "search": "driving car"}]}), []
            elif "storyboard" not in body["messages"][0]["content"].lower() and not re.search(r"Exactly (\d+)", body["messages"][0]["content"]) and "word OK" not in body["messages"][-1]["content"]:
                said, calls = "Today I walk through my town. The sun is out and the streets are full.", []   # words for a voice
            elif "word OK" in body["messages"][-1]["content"]: said, calls = "OK", []
            else:
                said, calls = json.dumps({"title": "Leo dances", "character": "a boy of eight with curly brown hair, a red shirt and blue trousers", "style": "warm light, hand-held camera", "music": "big_energy",
                                          "language": "en", "scenes": [{"seconds": 5, "title": t, "picture": q, "voice": v} for t, q, v in SCENES[:int(re.search(r"Exactly (\d+)", body["messages"][0]["content"])[1])]]}), []
            return self.answer({"choices": [{"message": {"content": said, "tool_calls": [{"function": {"name": n, "arguments": json.dumps(a)}} for n, a in calls]}}]})
        if "/ai/run/" in p:
            # The app describes the character in the middle of the sentence, so its end is compared.
            n = next((i for i, (_, q, _) in enumerate(SCENES) if q[-24:] in body["prompt"]), 0); print("picture of scene", n, flush=True)
            if n == 1 and n not in failed: failed.add(n); return self.answer({"errors": ["busy"]}, 500)   # one picture fails the first time
        if "/ai/run/" in p: return self.answer({"result": {"image": base64.b64encode(open(os.path.join(FILES, "boy.jpg"), "rb").read()).decode()}})
        if p.startswith("/fal/"): return self.answer({"images": [{"url": "data:image/jpeg;base64," + base64.b64encode(open(os.path.join(FILES, "boy.jpg"), "rb").read()).decode()}]})
        n = next((i for i, (_, q, _) in enumerate(SCENES) if q[:40] in body["prompt"]), 0)
        print("job", p, "scene", n, "character", bool(body.get("reference_image_urls")), body["duration"], flush=True)
        if n == 1 and n not in failed: failed.add(n); return self.answer({"detail": "busy"}, 500)   # one clip fails the first time
        self.answer({"request_id": f"{uuid.uuid4()}-{n}"})


ThreadingHTTPServer(("0.0.0.0", 9001), Handler).serve_forever()
