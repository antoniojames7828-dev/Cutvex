"""Checks the server without any real key: the AI companies are replaced by a stand-in."""
import json
import httpx, pytest
from fastapi.testclient import TestClient
import studio
from main import app

client = TestClient(app)
AUTH = {"Authorization": "Bearer secret"}
TOOLS = [{"name": "splitClip", "description": "", "input_schema": {"type": "object"}}, {"name": "undo", "input_schema": {"type": "object"}}]


@pytest.fixture(autouse=True)
def clean(monkeypatch):
    for k in ("OPENAI_API_KEY", "FAL_KEY", "ELEVENLABS_API_KEY"): monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("APP_TOKEN", "secret")


def fake(monkeypatch, handler):
    monkeypatch.setattr(studio, "http", httpx.AsyncClient(transport=httpx.MockTransport(handler)))


def test_needs_password(monkeypatch):
    assert client.get("/v1/status").status_code == 401
    monkeypatch.delenv("APP_TOKEN")
    assert client.get("/v1/status", headers=AUTH).status_code == 503


def test_says_what_is_missing(monkeypatch):
    s = client.get("/v1/status", headers=AUTH).json()
    assert s["agent"] == {"ready": False, "missing": ["OPENAI_API_KEY"]}
    r = client.post("/v1/script", headers=AUTH, json={"topic": "x"})
    assert r.status_code == 503 and "OPENAI_API_KEY" in r.json()["detail"]
    monkeypatch.setenv("OPENAI_API_KEY", "sk-your-openai-key")
    assert not client.get("/v1/status", headers=AUTH).json()["agent"]["ready"]


def test_agent(monkeypatch):
    monkeypatch.setenv("OPENAI_API_KEY", "k")
    name = "splitClip"
    def handler(q):
        body = json.loads(q.content)
        assert body["model"] == "gpt-6-luna" and body["reasoning_effort"] == "none"
        assert [t["function"]["name"] for t in body["tools"]] == ["splitClip"] and q.headers["authorization"] == "Bearer k"
        return httpx.Response(200, json={"choices": [{"message": {"content": "Split it.", "tool_calls": [{"function": {"name": name, "arguments": "{\"timeSec\": 2}"}}]}}]})
    fake(monkeypatch, handler)
    body = {"instruction": "cut", "project": {}, "tools": TOOLS}
    assert client.post("/v1/agent", headers=AUTH, json=body).json() == {"commands": [{"command": "splitClip", "params": {"timeSec": 2}}], "message": "Split it."}
    name = "rm"
    assert client.post("/v1/agent", headers=AUTH, json=body).status_code == 502


def test_video_job(monkeypatch):
    monkeypatch.setenv("FAL_KEY", "k")
    def handler(q):
        u = str(q.url)
        if q.method == "POST": return httpx.Response(200, json={"request_id": "abcd-1234-ef"})
        assert "/minimax/h3-max-turbo/requests/abcd-1234-ef" in u
        return httpx.Response(200, json={"status": "COMPLETED"} if u.endswith("status") else {"video": {"url": "https://x/v.mp4"}})
    fake(monkeypatch, handler)
    job = client.post("/v1/video", headers=AUTH, json={"prompt": "sea"}).json()["id"]
    assert client.get(f"/v1/video/{job}", headers=AUTH).json() == {"ready": True, "url": "https://x/v.mp4"}
    assert client.get("/v1/video/t..%2Fx", headers=AUTH).status_code == 404


def test_errors_never_show_the_key(monkeypatch):
    monkeypatch.setenv("FAL_KEY", "topsecret")
    fake(monkeypatch, lambda q: httpx.Response(401, text="bad key topsecret"))
    r = client.post("/v1/image", headers=AUTH, json={"prompt": "sea"})
    assert r.status_code == 502 and "topsecret" not in r.text


def test_voice_needs_consent(monkeypatch):
    monkeypatch.setenv("ELEVENLABS_API_KEY", "k")
    r = client.post("/v1/voice", headers=AUTH, data={"consent": "no"}, files={"file": b"x"})
    assert r.status_code == 403
