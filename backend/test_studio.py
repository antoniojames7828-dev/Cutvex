"""Checks the server without any real key: the AI companies are replaced by a stand-in."""
import base64
import json
import httpx, pytest
from fastapi.testclient import TestClient
import studio
from main import app
from models import MODELS

client = TestClient(app)
AUTH = {"Authorization": "Bearer secret"}
TOOLS = [{"name": "splitClip", "description": "", "input_schema": {"type": "object"}}, {"name": "pasteClips", "input_schema": {"type": "object"}}]
KEYS = ("OPENAI_API_KEY", "FAL_KEY", "ELEVENLABS_API_KEY", "GEMINI_API_KEY", "CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN")


@pytest.fixture(autouse=True)
def clean(monkeypatch):
    for k in KEYS: monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("APP_TOKEN", "secret")


def fake(monkeypatch, handler):
    monkeypatch.setattr(studio, "http", httpx.AsyncClient(transport=httpx.MockTransport(handler)))


def post(path, body): return client.post(f"/v1/{path}", headers=AUTH, json=body)
def answer(content, calls=()): return httpx.Response(200, json={"choices": [{"message": {"content": content, "tool_calls": [{"function": {"name": n, "arguments": a}} for n, a in calls]}}]})


def test_needs_password(monkeypatch):
    assert client.get("/v1/status").status_code == 401
    monkeypatch.delenv("APP_TOKEN")
    assert client.get("/v1/status", headers=AUTH).status_code == 503


def test_models_say_what_they_cost_and_what_is_missing(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "verysecret"); monkeypatch.setenv("OPENAI_API_KEY", "sk-your-openai-key")
    r = client.get("/v1/status", headers=AUTH)
    m = {x["id"]: x for x in r.json()["models"]}
    assert "verysecret" not in r.text
    assert m["gemini-free"]["ready"] and m["gemini-free"]["tier"] == "free" and m["gemini-free"]["usd"] == 0
    assert m["openai"]["missing"] == ["OPENAI_API_KEY"] and m["openai"]["tier"] == "paid"
    for x in m.values(): assert (x["tier"] == "free") == (x["usd"] == 0) and x["note"]
    # The free way to make a video says that it is not real video.
    assert m["moving-pictures"]["still"] and "not real video" in m["moving-pictures"]["note"]
    r = post("script", {"topic": "x", "model": "openai"})
    assert r.status_code == 503 and "OPENAI_API_KEY" in r.json()["detail"]


@pytest.mark.parametrize("which,host,key", [("openai", "api.openai.com", "OPENAI_API_KEY"), ("gemini-free", "generativelanguage.googleapis.com", "GEMINI_API_KEY")])
def test_agent(monkeypatch, which, host, key):
    monkeypatch.setenv(key, "k")
    name = "splitClip"
    def handler(q):
        body = json.loads(q.content)
        assert q.url.host == host and q.headers["authorization"] == "Bearer k"
        assert body.get("reasoning_effort") == ("none" if which == "openai" else None)
        assert [t["function"]["name"] for t in body["tools"]] == ["splitClip"]
        assert [m["role"] for m in body["messages"]] == ["system", "user", "assistant", "user"] and "Project now" in body["messages"][-1]["content"]
        return answer("I will split it.", [(name, '{"timeSec": 2}')])
    fake(monkeypatch, handler)
    talk = [{"role": "user", "text": "hi"}, {"role": "assistant", "text": "Hello"}, {"role": "user", "text": "cut"}]
    body = {"messages": talk, "project": {}, "tools": TOOLS, "model": which}
    assert post("agent", body).json() == {"commands": [{"command": "splitClip", "params": {"timeSec": 2}}], "message": "I will split it."}
    name = "rm"
    assert post("agent", body).status_code == 502


def test_storyboard(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "k")
    for total in range(5, 181):
        l = studio.lengths(total); assert sum(l) == total and all(5 <= x <= 10 for x in l), (total, l)
    good = {"title": "Leo dances", "character": "A boy of eight with curly brown hair and a red shirt", "style": "warm", "music": "big_energy", "language": "en",
            "scenes": [{"seconds": 9, "title": f"Part {i}", "picture": "The main character dances", "voice": "He loves it."} for i in range(8)]}
    answers = ["not json", "```json\n" + json.dumps(good) + "\n```"]
    fake(monkeypatch, lambda q: answer(answers.pop(0)))
    s = post("storyboard", {"idea": "Make a 1 minute video of a boy who loves to dance.", "seconds": 60}).json()
    assert sum(x["seconds"] for x in s["scenes"]) == 60 and s["music"] == "big_energy"
    answers = ["{}", "{}"]
    r = post("storyboard", {"idea": "a boy dances", "seconds": 60}); assert r.status_code == 502 and "scene list" in r.json()["detail"]


def test_pictures(monkeypatch):
    monkeypatch.setenv("CLOUDFLARE_ACCOUNT_ID", "acc"); monkeypatch.setenv("CLOUDFLARE_API_TOKEN", "t")
    pic = base64.b64encode(b"jpeg").decode()
    def handler(q):
        assert str(q.url) == "https://api.cloudflare.com/client/v4/accounts/acc/ai/run/@cf/black-forest-labs/flux-1-schnell"
        return httpx.Response(200, json={"result": {"image": pic}, "success": True})
    fake(monkeypatch, handler)
    for m in ("", "cloudflare-free", "moving-pictures"): assert post("image", {"prompt": "sea", "model": m}).json()["url"] == f"data:image/jpeg;base64,{pic}"
    fake(monkeypatch, lambda q: httpx.Response(429))
    r = post("image", {"prompt": "sea"}); assert r.status_code == 502 and "allowance" in r.json()["detail"]


def test_video_jobs(monkeypatch):
    monkeypatch.setenv("FAL_KEY", "k"); sent = []
    def handler(q):
        u = str(q.url)
        if q.method == "POST": sent.append((u, json.loads(q.content))); return httpx.Response(200, json={"request_id": "abcd-1234-ef"})
        assert "/minimax/h3-max-turbo/requests/abcd-1234-ef" in u
        return httpx.Response(200, json={"status": "COMPLETED"} if u.endswith("status") else {"video": {"url": "https://x/v.mp4"}})
    fake(monkeypatch, handler)
    r = post("video", {"prompt": "sea", "seconds": 7}).json()
    assert r["usd"] == .28 and sent[-1][1]["duration"] == 7 and sent[-1][1]["aspect_ratio"] == "9:16"
    assert client.get(f"/v1/video/{r['id']}", headers=AUTH).json() == {"ready": True, "url": "https://x/v.mp4"}
    r = post("video", {"prompt": "he dances", "seconds": 5, "model": "fal-h3-character", "character": "https://x/boy.jpg"}).json()
    assert r["usd"] == .4 and sent[-1][0].endswith("reference-to-video") and sent[-1][1]["reference_image_urls"] == ["https://x/boy.jpg"] and "Image 1" in sent[-1][1]["prompt"]
    assert client.get(f"/v1/video/{r['id']}", headers=AUTH).json()["ready"]
    assert post("video", {"prompt": "a street", "model": "fal-h3-character"}).json()["usd"] == .2   # nobody in this scene: the cheaper model
    assert post("video", {"prompt": "x", "model": "moving-pictures"}).status_code in (422, 503)
    assert post("video", {"prompt": "x", "seconds": 60}).status_code == 422
    assert client.get("/v1/video/t..%2Fx", headers=AUTH).status_code == 404


def test_errors_never_show_the_key(monkeypatch):
    monkeypatch.setenv("FAL_KEY", "topsecret")
    fake(monkeypatch, lambda q: httpx.Response(401, text="bad key topsecret"))
    r = post("image", {"prompt": "sea", "model": "fal-flux"})
    assert r.status_code == 502 and "topsecret" not in r.text


def test_voice_needs_consent(monkeypatch):
    monkeypatch.setenv("ELEVENLABS_API_KEY", "k")
    r = client.post("/v1/voice", headers=AUTH, data={"consent": "no"}, files={"file": b"x"})
    assert r.status_code == 403
