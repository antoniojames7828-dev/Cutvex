"""Stands in for the AI companies while testing: fixed answers, no key, no cost. Only the tests use this; the server never does by itself."""
import base64, json, os, re, sys, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
FILES, polls, failed = sys.argv[1], {}, set()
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
    if "effects" in wish:   # some models write their commands down instead of calling the tools
        return 'Sure!\n```json\n[{"command":"appSetEffect","params":{"effect":"vhs","strength":1}}]\n```', []
    if "impossible" in wish or "Automatic check" in wish: return "I will do it.", [("deleteClip", {"clipId": "c999"})]
    return "I cannot do that here.", []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def answer(self, data, code=200):
        b = data if isinstance(data, bytes) else json.dumps(data).encode()
        self.send_response(code); self.send_header("content-length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        p = self.path
        if p.startswith("/files/"): return self.answer(open(os.path.join(FILES, os.path.basename(p)), "rb").read())
        if "/models/search" in p: return self.answer({"result": [], "success": True})
        job = p.split("/requests/")[1].split("/")[0]
        if p.endswith("/status"):
            polls[job] = polls.get(job, 0) + 1
            return self.answer({"status": "COMPLETED" if polls[job] > 1 else "IN_PROGRESS"})
        self.answer({"video": {"url": f"http://10.0.2.2:9001/files/gen{job[-1]}.mp4"}})
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["content-length"])) or b"{}"); p = self.path
        if p.endswith("/chat/completions"):
            if body.get("tools"): said, calls = agent(body)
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
