"""Checks the server without any real key: the AI companies are replaced by a stand-in."""
import base64
import json
import httpx, pytest
from fastapi.testclient import TestClient
import limits, models, studio
from main import app
from models import MODELS

client = TestClient(app)
AUTH = {"Authorization": "Bearer secretsecret", "X-Device": "phone-1"}
TOOLS = [{"name": "splitClip", "description": "Cuts a clip. Long story about it.", "input_schema": {"type": "object", "properties": {"timeSec": {"type": "number", "description": "where"}}}},
         {"name": "pasteClips", "input_schema": {"type": "object"}}]
KEYS = sorted({k for m in MODELS for k in m["needs"]})


@pytest.fixture(autouse=True)
def clean(monkeypatch):
    for k in (*KEYS, "USER_REQUESTS_A_DAY", "USER_PICTURES_A_DAY"): monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("APP_TOKEN", "secretsecret"); models.wake_all(); limits.clear()


def fake(monkeypatch, handler):
    monkeypatch.setattr(studio, "http", httpx.AsyncClient(transport=httpx.MockTransport(handler)))


def post(path, body=None, **head): return client.post(f"/v1/{path}", headers=AUTH | head, json=body)
def answer(content, calls=()): return httpx.Response(200, json={"choices": [{"message": {"content": content, "tool_calls": [{"function": {"name": n, "arguments": a}} for n, a in calls]}}]})
def listed(): return {x["id"]: x for x in client.get("/v1/status", headers=AUTH).json()["models"]}


def test_needs_password(monkeypatch):
    assert client.get("/v1/status").status_code == 401
    assert client.get("/v1/status", headers={"Authorization": "Bearer secretsecres"}).status_code == 401
    monkeypatch.setenv("APP_TOKEN", "short")
    r = client.get("/v1/status", headers={"Authorization": "Bearer short"}); assert r.status_code == 503 and "too short" in r.json()["detail"]
    monkeypatch.delenv("APP_TOKEN")
    assert client.get("/v1/status", headers=AUTH).status_code == 503


def test_list_of_models(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "verysecret")
    assert "verysecret" not in client.get("/v1/status", headers=AUTH).text
    m = listed()
    assert [x["id"] for x in m.values() if x["kind"] == "text"] == ["gemini", "gemini-lite", "groq", "sambanova", "openrouter"]
    assert m["gemini"]["ready"] and not m["groq"]["ready"] and m["groq"]["missing"] == ["GROQ_API_KEY"]
    for x in m.values():
        assert x["note"] and (x["tier"] == "free") == (x["usd"] == 0)
        if x["tier"] == "paid": assert x["locked"] and not x["ready"]
    assert m["moving-pictures"]["still"] and "not real video" in m["moving-pictures"]["note"]


def test_paid_models_are_refused_whatever_the_app_sends(monkeypatch):
    for k in KEYS: monkeypatch.setenv(k, "k")
    fake(monkeypatch, lambda q: pytest.fail("a locked model was asked"))
    for m in MODELS:
        if m.get("locked"):
            for path, body in (("image", {"prompt": "x"}), ("video", {"prompt": "x"}), ("script", {"topic": "x"}), ("storyboard", {"idea": "a boy"}), ("agent", {"messages": [{"role": "user", "text": "x"}], "project": {}, "tools": TOOLS})):
                r = post(path, body | {"model": m["id"]}, **{"X-Device": m["id"] + path, "X-Forwarded-For": m["id"] + path}); assert r.status_code in (403, 422), (m["id"], path, r.text)
    assert post("video", {"prompt": "x"}).status_code == 403
    assert post("video", {"prompt": "x", "image": "data:image/jpeg;base64,AAAA"}).status_code == 403
    assert client.get("/v1/video/tabcd-1234-ef", headers=AUTH).status_code == 403
    assert post("voice").status_code == 403


def test_agent(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "k")
    name = "splitClip"
    def handler(q):
        body = json.loads(q.content)
        assert q.url.host == "generativelanguage.googleapis.com" and q.headers["authorization"] == "Bearer k" and body["model"] == "gemini-3.8-flash"
        assert [t["function"]["name"] for t in body["tools"]] == ["splitClip"]
        assert [m["role"] for m in body["messages"]] == ["system", "user", "assistant", "user"] and "Project now" in body["messages"][-1]["content"]
        return answer("I will split it.", [(name, '{"timeSec": 2}')])
    fake(monkeypatch, handler)
    talk = [{"role": "user", "text": "hi"}, {"role": "assistant", "text": "Hello"}, {"role": "user", "text": "cut"}]
    body = {"messages": talk, "project": {}, "tools": TOOLS}
    assert post("agent", body).json() == {"commands": [{"command": "splitClip", "params": {"timeSec": 2}}], "message": "I will split it.",
                                          "used": {"id": "gemini", "name": "Gemini 3.8 Flash", "company": "Google"}}
    name = "rm"
    assert post("agent", body).status_code == 502


def test_switches_to_the_next_free_model_and_back(monkeypatch):
    for k in ("GEMINI_API_KEY", "GROQ_API_KEY", "SAMBANOVA_API_KEY", "OPENROUTER_API_KEY"): monkeypatch.setenv(k, k)
    asked, full = [], {"gemini-3.8-flash", "gemini-3.5-flash-lite"}
    def handler(q):
        m = json.loads(q.content)["model"]; asked.append(m)
        if m in full: return httpx.Response(429, json={"error": {"message": "Quota exceeded: GenerateRequestsPerDayPerProject", "details": [{"retryDelay": "20s"}]}})
        return answer("Hi from " + m)
    fake(monkeypatch, handler)
    r = post("script", {"topic": "sea"}).json()
    assert r["used"]["id"] == "groq" and "Gemini 3.8 Flash (Google): its free limit is used up" in r["used"]["instead"]
    assert asked == ["gemini-3.8-flash", "gemini-3.5-flash-lite", "openai/gpt-oss-120b"]
    # The ones that are used up rest; they are not asked again before their reset at midnight in California.
    asked.clear(); post("script", {"topic": "sea"}); assert asked == ["openai/gpt-oss-120b"]
    assert listed()["gemini"]["resting"]["why"] == "its free limit is used up"
    assert 0 < models.until_reset(models.find("gemini")) <= 90061
    later = studio.time.time() + 90100
    monkeypatch.setattr(models.time, "time", lambda: later); full.clear(); asked.clear()
    assert post("script", {"topic": "sea"}).json()["used"]["id"] == "gemini"
    # Everything used up: said plainly.
    full |= {m["model"] for m in MODELS if m["kind"] == "text"}
    r = post("script", {"topic": "sea"}); assert r.status_code == 429 and "Editing by hand always works" in r.json()["detail"]


def test_a_busy_model_is_passed_over_quietly(monkeypatch):
    monkeypatch.setattr(studio, "PAUSE", 0); asked = []
    for k in ("GEMINI_API_KEY",): monkeypatch.setenv(k, k)
    def handler(q):
        asked.append(json.loads(q.content)["model"])
        return httpx.Response(503, json={"error": {"message": "overloaded"}}) if len(asked) <= busy else answer("ok")
    fake(monkeypatch, handler)
    busy = 1; r = post("script", {"topic": "sea"}); assert r.json()["used"]["id"] == "gemini-lite" and asked == ["gemini-3.8-flash", "gemini-3.5-flash-lite"]
    # Both busy at first: all are asked once more.
    models.wake_all(); asked.clear(); busy = 2; r = post("script", {"topic": "sea"}); assert r.json()["used"]["id"] == "gemini" and len(asked) == 3
    models.wake_all(); asked.clear(); busy = 9; r = post("script", {"topic": "sea"}); assert r.status_code == 502 and len(asked) == 4 and "503" not in r.text


def test_a_short_limit_is_only_a_short_rest(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "k")
    fake(monkeypatch, lambda q: httpx.Response(429, json={"error": {"message": "Too many requests per minute", "details": [{"retryDelay": "20s"}]}}))
    post("script", {"topic": "sea"})
    assert 0 < models._rest["gemini"][0] - models.time.time() < 30


def test_a_short_trouble_does_not_block_the_only_model(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "k")
    def broken(q): raise httpx.ConnectError("no")
    fake(monkeypatch, broken)
    assert post("script", {"topic": "sea"}).status_code == 502
    fake(monkeypatch, lambda q: answer("back"))
    assert post("script", {"topic": "sea"}).json()["text"] == "back"


def test_a_wrong_key_is_named_and_never_shown(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "topsecret")
    fake(monkeypatch, lambda q: httpx.Response(400, text="API key not valid: topsecret"))
    r = post("script", {"topic": "sea"}); assert r.status_code == 502 and "does not accept the key" in r.json()["detail"] and "topsecret" not in r.text


def test_long_projects_skip_the_small_model(monkeypatch):
    monkeypatch.setenv("GROQ_API_KEY", "g"); monkeypatch.setenv("OPENROUTER_API_KEY", "o"); asked = []
    def handler(q): asked.append(json.loads(q.content)); return answer("ok")
    fake(monkeypatch, handler)
    body = {"messages": [{"role": "user", "text": "cut"}], "project": {"x": "y" * 20000}, "tools": [TOOLS[0] | {"description": "Cuts a clip. " + "z" * 14000}]}
    assert post("agent", body).json()["used"]["id"] == "groq" and "description" not in str(asked[0]["tools"][0]["function"]["parameters"])
    assert post("agent", body | {"project": {"x": "y" * 40000}}).json()["used"]["id"] == "openrouter"


def test_connection_test(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "g"); monkeypatch.setenv("GROQ_API_KEY", "bad")
    monkeypatch.setenv("CLOUDFLARE_ACCOUNT_ID", "a"); monkeypatch.setenv("CLOUDFLARE_API_TOKEN", "t")
    fake(monkeypatch, lambda q: httpx.Response(401) if "groq" in q.url.host else httpx.Response(200, json={"result": []}) if q.method == "GET" else answer("OK"))
    r = {x["id"]: x for x in post("test").json()["results"]}
    assert set(r) == {"gemini", "gemini-lite", "groq", "sambanova", "openrouter", "cloudflare"}
    assert r["gemini"]["works"] and r["cloudflare"]["works"] and not r["groq"]["works"] and r["groq"]["problem"] == "it does not accept the key"
    assert r["openrouter"]["missing"] == ["OPENROUTER_API_KEY"]


GOOD_ID, GOOD = "0123456789abcdef" * 2, "Zq7" * 13 + "x"


@pytest.mark.parametrize("token,account,world,says", [
    (GOOD, GOOD_ID, {}, ""),
    (f' "{GOOD}"\n', f"https://dash.cloudflare.com/{GOOD_ID}/workers-and-pages", {}, ""),     # what a phone copies along
    (f"Bearer {GOOD}\u200b", GOOD_ID.upper(), {}, ""),
    (GOOD_ID, GOOD, {}, "swapped"), (GOOD_ID, GOOD_ID, {}, "same text"), ("f" * 32, GOOD_ID, {}, "holds an ID"),
    ("a1" * 19, GOOD_ID, {}, "Global API Key"), (GOOD[:25], GOOD_ID, {}, "has 25 characters, so a part is missing"),
    (GOOD * 3, GOOD_ID, {}, "too long. It has 120"), ("cfut_" + GOOD, GOOD_ID, {}, "too short"), (GOOD[:-1] + "\u00e9", GOOD_ID, {}, "never belong"),
    (GOOD, GOOD_ID[:30], {}, "CLOUDFLARE_ACCOUNT_ID is wrong: it has 30"), (GOOD, "g" * 32, {}, "letters a to f"), (GOOD, "me@example.com", {}, "exactly 32"),
    ("Xy1" * 13 + "z", GOOD_ID, {}, "does not know it"), ("cfat_" + "Xy1" * 16, GOOD_ID, {}, "for this account"),
    ("cfut_" + "Xy1" * 16, GOOD_ID, {"broken": True}, "not a complete token"),
    (GOOD, "f" * 32, {}, "CLOUDFLARE_ACCOUNT_ID is wrong: the token is good"), (GOOD, "f" * 32, {"list": []}, "refuses it for this account"),
    (GOOD, GOOD_ID, {"allowed": False}, "no permission for Workers AI"), (GOOD, GOOD_ID, {"allowed": False, "status": "expired"}, "expired"),
    (GOOD, GOOD_ID, {"down": 503}, "Cloudflare is busy"), (GOOD, GOOD_ID, {"down": 429}, "Cloudflare is busy"),
])
def test_cloudflare_says_which_value_is_wrong(monkeypatch, token, account, world, says):
    """The stand-in answers like the real one did on 31 December to made-up values."""
    monkeypatch.setenv("CLOUDFLARE_API_TOKEN", token); monkeypatch.setenv("CLOUDFLARE_ACCOUNT_ID", account)
    no = lambda code, n, **more: httpx.Response(code, json={"success": False, "errors": [{"code": n, "message": f"secret {token}", **more}], "result": None})
    def handler(q):
        path, good = q.url.path.removeprefix("/client/v4/"), q.headers["authorization"] == f"Bearer {GOOD}"
        if world.get("down"): return httpx.Response(world["down"])
        if world.get("broken"): return no(400, 6003)
        if path == "user/tokens/verify" or path.endswith("/tokens/verify"): return httpx.Response(200, json={"result": {"status": world.get("status", "active")}}) if good and path.startswith("user") else no(401, 1000)
        if path == "accounts": return httpx.Response(200, json={"result": [{"id": i} for i in world.get("list", [GOOD_ID])]})
        return httpx.Response(200, json={"result": []}) if good and path == f"accounts/{GOOD_ID}/ai/models/search" and world.get("allowed", True) else no(401, 10000)
    fake(monkeypatch, handler)
    r = post("test"); line = next(x for x in r.json()["results"] if x["id"] == "cloudflare")
    assert line["works"] == (says == "") and says in line["problem"], line
    for value in (token.strip(), account.strip(), GOOD, GOOD_ID): assert value not in r.text   # never a value


def test_one_person_cannot_use_up_everything(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "k"); monkeypatch.setenv("USER_REQUESTS_A_DAY", "3")
    fake(monkeypatch, lambda q: answer("ok"))
    codes = [post("script", {"topic": "x"}).status_code for _ in range(4)]; assert codes == [200, 200, 200, 429]
    assert post("script", {"topic": "x"}, **{"X-Device": "phone-2"}).status_code == 200
    # Inventing new device names does not go on for ever.
    codes = [post("script", {"topic": "x"}, **{"X-Device": f"made-up-{i}"}).status_code for i in range(12)]; assert codes[-1] == 429


def test_storyboard(monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "k")
    for total in range(5, 181):
        l = studio.lengths(total); assert sum(l) == total and all(5 <= x <= 10 for x in l), (total, l)
    good = {"title": "Leo dances", "character": "A boy of eight with curly brown hair and a red shirt", "style": "warm", "music": "big_energy", "language": "en",
            "scenes": [{"seconds": 9, "title": f"Part {i}", "picture": "The main character dances", "voice": "He loves it."} for i in range(8)]}
    answers = ["not json", "```json\n" + json.dumps(good) + "\n```"]
    fake(monkeypatch, lambda q: answer(answers.pop(0)))
    s = post("storyboard", {"idea": "Make a 1 minute video of a boy who loves to dance.", "seconds": 60}).json()
    assert sum(x["seconds"] for x in s["scenes"]) == 60 and s["music"] == "big_energy" and s["used"]["id"] == "gemini"
    answers = ["{}", "{}"]
    r = post("storyboard", {"idea": "a boy dances", "seconds": 60}); assert r.status_code == 502 and "scene list" in r.json()["detail"]


def test_pictures(monkeypatch):
    monkeypatch.setenv("CLOUDFLARE_ACCOUNT_ID", "acc"); monkeypatch.setenv("CLOUDFLARE_API_TOKEN", "t")
    pic = base64.b64encode(b"jpeg").decode()
    def handler(q):
        assert str(q.url) == "https://api.cloudflare.com/client/v4/accounts/acc/ai/run/@cf/black-forest-labs/flux-1-schnell"
        return httpx.Response(200, json={"result": {"image": pic}, "success": True})
    fake(monkeypatch, handler)
    for m in ("", "cloudflare", "moving-pictures"): assert post("image", {"prompt": "sea", "model": m}).json()["url"] == f"data:image/jpeg;base64,{pic}"
    fake(monkeypatch, lambda q: httpx.Response(429))
    r = post("image", {"prompt": "sea"}); assert r.status_code == 429 and "midnight" in r.json()["detail"]
    fake(monkeypatch, lambda q: pytest.fail("asked again before the reset"))
    assert post("image", {"prompt": "sea", "model": "moving-pictures"}).status_code == 429


def test_video_jobs_once_the_owner_opens_them(monkeypatch):
    for m in MODELS:
        if m["id"].startswith("fal"): monkeypatch.setitem(m, "locked", False)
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
    assert r["usd"] == .4 and sent[-1][1]["reference_image_urls"] == ["https://x/boy.jpg"] and "Image 1" in sent[-1][1]["prompt"]
    assert post("video", {"prompt": "a street", "model": "fal-h3-character"}).json()["usd"] == .2   # nobody in this scene: the cheaper model
    assert post("video", {"prompt": "x", "model": "moving-pictures"}).status_code in (422, 503)
    assert client.get("/v1/video/t..%2Fx", headers=AUTH).status_code == 404
