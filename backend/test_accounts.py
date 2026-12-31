"""Signing in, shares, free footage and backups, with stand-ins for Google, Pixabay and the storage."""
import base64
import hashlib
import json
import os
import time
from urllib.parse import parse_qs, unquote, urlsplit

import httpx
import pytest
from fastapi.testclient import TestClient

import accounts, cloud, extras, limits, models, studio
from main import app

client = TestClient(app, follow_redirects=False)
OWNER = {"Authorization": "Bearer secretsecret", "X-Device": "phone-1"}
VERIFIER = "v" * 50
CHALLENGE = base64.urlsafe_b64encode(hashlib.sha256(VERIFIER.encode()).digest()).decode().rstrip("=")


@pytest.fixture(autouse=True)
def clean(monkeypatch):
    for k in list(os.environ):
        if k.startswith(("CLOUD", "GOOGLE_CLIENT", "PIXABAY", "PEXELS", "GEMINI", "OPEN_TO", "TESTERS", "ALL_", "ACCOUNT_", "USER_")): monkeypatch.delenv(k)
    monkeypatch.setenv("APP_TOKEN", "secretsecret"); monkeypatch.setenv("SAVE_AFTER", "0"); models.wake_all(); limits.clear(); extras._found.clear()


@pytest.fixture
def google(monkeypatch):
    monkeypatch.setenv("GOOGLE_CLIENT_ID", "cid"); monkeypatch.setenv("GOOGLE_CLIENT_SECRET", "verysecret"); monkeypatch.setenv("TESTERS", "ann@example.com, Bob@example.com")
    who = {"aud": "cid", "iss": "https://accounts.google.com", "exp": time.time() + 600, "email": "ann@example.com", "email_verified": True, "sub": "1"}
    def handler(q):
        form = parse_qs(q.content.decode()); assert form["client_secret"] == ["verysecret"] and form["code"] == ["thecode"]
        return httpx.Response(200, json={"id_token": "h." + base64.urlsafe_b64encode(json.dumps(who).encode()).decode().rstrip("=") + ".s"})
    monkeypatch.setattr(accounts, "http", httpx.AsyncClient(transport=httpx.MockTransport(handler)))
    return who


def sign_in(who, **change):
    r = client.get(f"/v1/signin/start?challenge={CHALLENGE}"); assert r.status_code == 302
    q = {k: v[0] for k, v in parse_qs(urlsplit(r.headers["location"]).query).items()}
    assert "verysecret" not in r.headers["location"] and q["redirect_uri"].endswith("/v1/signin/done")
    who.update({"nonce": q["nonce"]} | change)
    return client.get("/v1/signin/done", params={"state": q["state"], "code": "thecode"}).text


def code_of(page): return page.split("cutvex://signin?code=")[1].split('"')[0]
def session(who, **change): return {"Authorization": "Bearer " + client.post("/v1/signin/token", json={"code": code_of(sign_in(who, **change)), "verifier": VERIFIER}).json()["session"]}


def test_sign_in(google):
    assert client.get("/v1/signin").json() == {"google": True, "works": [], "build": ""}
    code = code_of(sign_in(google))
    assert client.post("/v1/signin/token", json={"code": code, "verifier": "w" * 50}).status_code == 401
    r = client.post("/v1/signin/token", json={"code": code, "verifier": VERIFIER}).json(); me = {"Authorization": "Bearer " + r["session"]}
    assert r["email"] == "ann@example.com"
    m = client.get("/v1/me", headers=me).json(); assert not m["owner"] and m["used"]["picture"] == {"used": 0, "of": 10}
    # Neither a changed session, nor the short-lived code, nor the state opens anything.
    s = r["session"]
    for bad in (s[:-2] + ("AA" if s[-2:] != "AA" else "BB"), "s." + code, "s.", "s.x.y", "s." + accounts.seal("state", 60, u="x", m="ann@example.com")):
        assert client.get("/v1/me", headers={"Authorization": f"Bearer {bad}"}).status_code == 401, bad


def test_who_may_not_sign_in(google, monkeypatch):
    for change in ({"email": "eve@example.com"}, {"aud": "other"}, {"iss": "https://evil.example"}, {"exp": 5}, {"email_verified": False}, {"nonce": "x"}):
        assert "cutvex://" not in sign_in(dict_reset(google), **change), change
    assert "cutvex://" not in client.get("/v1/signin/done", params={"state": "made.up", "code": "thecode"}).text
    assert client.get("/v1/signin/start?challenge=short").status_code == 422
    me = session(dict_reset(google)); assert client.get("/v1/me", headers=me).status_code == 200
    monkeypatch.setenv("TESTERS", ""); assert client.get("/v1/me", headers=me).status_code == 403
    monkeypatch.setenv("OPEN_TO_ALL", "yes"); assert client.get("/v1/me", headers=me).status_code == 200


def dict_reset(who):
    who.update({"aud": "cid", "iss": "https://accounts.google.com", "exp": time.time() + 600, "email": "ann@example.com", "email_verified": True, "sub": "1"}); return who


def test_pages(monkeypatch):
    r = client.get("/signing-key"); assert "connect-src 'none'" in r.headers["content-security-policy"] and "http" not in r.text.split("<script>")[1]
    monkeypatch.delenv("OWNER_NAME", raising=False); assert client.get("/privacy").status_code == 404
    monkeypatch.setenv("OWNER_NAME", "A <b>"); monkeypatch.setenv("CONTACT_EMAIL", "a@example.com")
    assert "A &lt;b&gt;" in client.get("/privacy").text and "a@example.com" in client.get("/delete-account").text


def test_only_what_works_is_named(monkeypatch):
    for k in ("CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN", "FAL_KEY", "GROQ_API_KEY", "SAMBANOVA_API_KEY", "OPENROUTER_API_KEY"): monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("GEMINI_API_KEY", "verysecret"); r = client.get("/v1/signin"); assert r.json()["works"] == ["voice"] and "verysecret" not in r.text
    for k in ("CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN"): monkeypatch.setenv(k, "k")
    assert client.get("/v1/signin").json()["works"] == ["idea", "picture", "voice"]


def test_not_set_up():
    assert client.get("/v1/signin").json() == {"google": False, "works": [], "build": ""}
    assert client.get(f"/v1/signin/start?challenge={CHALLENGE}").status_code == 503
    assert client.post("/v1/footage", headers=OWNER, json={"words": "sea"}).status_code == 503
    r = client.get("/v1/cloud", headers=OWNER).json(); assert not r["ready"] and "CLOUD_KEY" in r["missing"]
    assert client.post("/v1/cloud/12345678/start", headers=OWNER, json={"files": []}).status_code == 503
    s = client.get("/v1/status", headers=OWNER).json(); assert not s["footage"] and not s["cloud"]


def pictures(monkeypatch):
    for k in ("CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN"): monkeypatch.setenv(k, "k")
    monkeypatch.setattr(studio, "http", httpx.AsyncClient(transport=httpx.MockTransport(lambda q: httpx.Response(200, json={"result": {"image": "AAAA"}}))))
    return lambda head, n=1: [client.post("/v1/image", headers=head, json={"prompt": "x"}).status_code for _ in range(n)]


def test_shares_of_accounts(google, monkeypatch):
    make = pictures(monkeypatch); monkeypatch.setenv("ACCOUNT_PICTURES_A_DAY", "2")
    ann = session(dict_reset(google)); bob = session(dict_reset(google), email="bob@example.com", sub="2")
    assert make(ann, 3) == [200, 200, 429]
    # Another phone name does not help the same account; another account has its own share.
    assert make(ann | {"X-Device": "new", "X-Forwarded-For": "9.9.9.9"}) == [429] and make(bob) == [200]
    assert client.get("/v1/me", headers=ann).json()["used"]["picture"] == {"used": 2, "of": 2}
    monkeypatch.setenv("ALL_PICTURES_A_DAY", "3"); assert make(OWNER) == [429]


class Storage:
    """The part of S3 that is used, and it checks nothing but the bucket."""
    def __init__(self): self.files = {}
    def __call__(self, q):
        path = unquote(q.url.path); assert path.startswith("/box"); name = path[5:]; ask = dict(q.url.params)
        assert ask["X-Amz-Algorithm"] == "AWS4-HMAC-SHA256" and len(ask["X-Amz-Signature"]) == 64
        if q.method == "PUT": self.files[name] = q.content; return httpx.Response(200)
        if q.method == "DELETE": self.files.pop(name, None); return httpx.Response(204)
        if name: return httpx.Response(200, content=self.files[name]) if name in self.files else httpx.Response(404)
        all_ = sorted(n for n in self.files if n.startswith(ask["prefix"])); at = int(ask.get("continuation-token", 0)); part = all_[at:at + 2]
        return httpx.Response(200, text='<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">' + "".join(f"<Contents><Key>{n}</Key><Size>{len(self.files[n])}</Size></Contents>" for n in part)
                              + (f"<NextContinuationToken>{at + 2}</NextContinuationToken>" if at + 2 < len(all_) else "") + "</ListBucketResult>")


@pytest.fixture
def box(monkeypatch):
    for k, v in (("CLOUD_ENDPOINT", "s3.eu-central-003.backblazeb2.com"), ("CLOUD_BUCKET", "box"), ("CLOUD_KEY_ID", "id"), ("CLOUD_KEY", "verysecret")): monkeypatch.setenv(k, v)
    s = Storage(); monkeypatch.setattr(cloud, "http", httpx.AsyncClient(transport=httpx.MockTransport(s))); return s


def test_signature_is_the_one_amazon_describes(monkeypatch):
    # The worked example of AWS for a presigned address ("Authenticating Requests: Using Query Parameters").
    for k, v in (("CLOUD_ENDPOINT", "https://examplebucket.s3.amazonaws.com"), ("CLOUD_REGION", "us-east-1"), ("CLOUD_BUCKET", "x"), ("CLOUD_KEY_ID", "AKIAIOSFODNN7EXAMPLE"), ("CLOUD_KEY", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY")): monkeypatch.setenv(k, v)
    # The example has the bucket in the host name; here it is part of the path, so the bucket stands in for the file.
    monkeypatch.setenv("CLOUD_BUCKET", "test.txt")
    assert cloud.sign("GET", "", 86400, 1369353600).endswith("X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404")


def test_backup(box, google):
    me = session(dict_reset(google)); other = session(dict_reset(google), email="bob@example.com", sub="2"); put = lambda url, data: box(httpx.Request("PUT", url, content=data))
    a, b = {"name": "a" * 40 + ".mp4", "bytes": 5}, {"name": "b" * 40 + ".jpg", "bytes": 3}; path = "/v1/cloud/123456789"
    r = client.post(path + "/start", headers=me, json={"files": [a, b]}); assert "verysecret" not in r.text and "eu-central-003" in r.text
    send = r.json()["send"]; assert [x["name"] for x in send] == [a["name"], b["name"]]
    put(send[0]["url"], b"12345"); body = {"title": "Trip", "edited": "2026-12-30T10:00:00", "draft": {"x": "é"}, "files": [a, b]}
    assert client.post(path + "/finish", headers=me, json=body).status_code == 409 and client.get("/v1/cloud", headers=me).json()["projects"] == []
    assert [x["name"] for x in client.post(path + "/start", headers=me, json={"files": [a, b]}).json()["send"]] == [b["name"]]   # goes on where it stopped
    put(send[1]["url"], b"123"); assert client.post(path + "/finish", headers=me, json=body).status_code == 200
    m = client.get("/v1/cloud", headers=me).json(); assert m["ready"] and m["projects"][0]["title"] == "Trip" and m["projects"][0]["id"] == "123456789" and m["projects"][0]["bytes"] > 8
    got = client.get(path, headers=me).json(); assert got["draft"] == {"x": "é"} and box(httpx.Request("GET", got["files"][0]["url"])).content == b"12345"
    # Nobody else sees it.
    assert client.get("/v1/cloud", headers=other).json()["projects"] == [] and client.get(path, headers=other).status_code == 404
    client.delete(path, headers=other); assert client.get(path, headers=me).status_code == 200
    # A newer version drops what it no longer needs.
    assert client.post(path + "/finish", headers=me, json=body | {"files": [a]}).status_code == 200 and not any(b["name"] in n for n in box.files)
    for bad in ("..", "a", "12/../3"): assert client.get(f"/v1/cloud/{bad}", headers=me).status_code == 404
    assert client.post(path + "/start", headers=me, json={"files": [a | {"name": "../x.mp4"}]}).status_code == 422
    assert client.post(path + "/start", headers=me, json={"files": [a | {"bytes": 600_000_000}]}).status_code == 413
    assert client.delete("/v1/me", headers=me).json() == {"deleted": True} and not any(n.startswith("users/") for n in box.files)


def test_report(box):
    assert client.post("/v1/report", headers=OWNER, json={"text": "A rude picture"}).json() == {"sent": True}
    assert any(n.startswith("reports/") and b"rude" in v for n, v in box.files.items())
    assert client.post("/v1/report", json={"text": "A rude picture"}).status_code == 401


def test_counts_survive_a_restart(box, monkeypatch):
    make = pictures(monkeypatch); monkeypatch.setenv("USER_PICTURES_A_DAY", "2")
    with TestClient(app) as c:
        for _ in range(2): assert c.post("/v1/image", headers=OWNER, json={"prompt": "x"}).status_code == 200; time.sleep(.2)
        kept = json.loads(box.files[f"usage/{limits.today()}.json"]); assert "testclient" not in str(kept) and max(kept.values()) == 2
        limits.clear(); assert c.post("/v1/image", headers=OWNER, json={"prompt": "x"}).status_code == 429


def test_storage_with_a_wrong_key(box, monkeypatch):
    monkeypatch.setattr(cloud, "http", httpx.AsyncClient(transport=httpx.MockTransport(lambda q: httpx.Response(403))))
    r = client.get("/v1/cloud", headers=OWNER); assert r.status_code == 502 and "refused the key" in r.json()["detail"] and "verysecret" not in r.text


FILM = {"id": 7, "duration": 9, "user": "Mia", "pageURL": "https://pixabay.com/videos/id-7/", "videos": {
    "large": {"url": "", "width": 0, "height": 0, "size": 0}, "medium": {"url": "https://cdn.pixabay.com/m.mp4", "width": 1920, "height": 1080, "size": 9},
    "small": {"url": "https://cdn.pixabay.com/s.mp4", "width": 1280, "height": 720, "size": 5, "thumbnail": "https://cdn.pixabay.com/s.jpg"}, "tiny": {"url": "https://cdn.pixabay.com/t.mp4", "width": 640, "height": 360, "size": 1}}}


def test_footage_and_broll(monkeypatch):
    monkeypatch.setenv("PIXABAY_API_KEY", "verysecret"); monkeypatch.setenv("GEMINI_API_KEY", "k"); asked = []
    tall = FILM | {"id": 8, "videos": {"medium": {"url": "https://cdn.pixabay.com/p.mp4", "width": 1080, "height": 1920, "size": 7}}}
    def site(q): asked.append(q.url.params["q"]); assert q.url.params["key"] == "verysecret"; return httpx.Response(200, json={"hits": [FILM, tall]})
    monkeypatch.setattr(extras, "http", httpx.AsyncClient(transport=httpx.MockTransport(site)))
    r = client.post("/v1/footage", headers=OWNER, json={"words": " Sea  waves", "tall": True}); assert "verysecret" not in r.text
    c = r.json()["clips"]; assert [x["id"] for x in c] == ["pixabay-8", "pixabay-7"] and c[1]["url"].endswith("s.mp4") and c[1]["by"] == "Mia"
    client.post("/v1/footage", headers=OWNER, json={"words": "sea waves", "tall": True}); assert asked == ["Sea waves"]   # kept for a day
    plan = [{"start": 2, "seconds": 9, "search": "coffee cup"}, {"start": 3, "seconds": 3, "search": "city street"}, {"start": 19.5, "seconds": 3, "search": "sun"}]
    said = lambda t: httpx.Response(200, json={"choices": [{"message": {"content": t}}]})
    monkeypatch.setattr(studio, "http", httpx.AsyncClient(transport=httpx.MockTransport(lambda q: said("```json\n" + json.dumps({"moments": plan}) + "\n```"))))
    lines = [{"start": 0, "end": 10, "text": "I drink coffee"}, {"start": 10, "end": 20, "text": "in the city"}]
    m = client.post("/v1/broll", headers=OWNER, json={"lines": lines}).json()["moments"]
    assert [(x["start"], x["seconds"]) for x in m] == [(2, 5), (7.5, 3)] and m[0]["clips"][0]["from"] == "Pixabay"   # none on top of another, none past the end
    monkeypatch.setattr(studio, "http", httpx.AsyncClient(transport=httpx.MockTransport(lambda q: said("no idea"))))
    assert client.post("/v1/broll", headers=OWNER, json={"lines": lines}).status_code == 502
    monkeypatch.setattr(extras, "http", httpx.AsyncClient(transport=httpx.MockTransport(lambda q: httpx.Response(400, text="[ERROR 400] Invalid or missing API key"))))
    r = client.post("/v1/footage", headers=OWNER, json={"words": "dog"}); assert r.status_code == 502 and "does not accept the key" in r.json()["detail"]
