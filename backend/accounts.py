"""Who is asking: the owner with the password of the server, or a person who signed in with Google.

Signing in happens in the browser. The app makes up a secret, sends only its fingerprint, and afterwards changes the short-lived code for a
session by showing the secret: whoever catches the code alone can do nothing with it. Sessions are signed, so nothing has to be stored.
"""
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import time
from dataclasses import dataclass
from html import escape
from urllib.parse import urlencode

import httpx
from fastapi import APIRouter, Depends, Header, HTTPException, Request
from fastapi.responses import HTMLResponse, RedirectResponse
from pydantic import BaseModel, Field

from models import key

router = APIRouter(prefix="/v1")
http = httpx.AsyncClient(timeout=30)
GOOGLE_AUTH = os.getenv("GOOGLE_AUTH_URL", "https://accounts.google.com/o/oauth2/v2/auth")
GOOGLE_TOKEN = os.getenv("GOOGLE_TOKEN_URL", "https://oauth2.googleapis.com/token")
SESSION = 60 * 86400


@dataclass(frozen=True)
class User:
    id: str
    owner: bool = False
    email: str = ""


def _secret() -> bytes:
    own = key("SESSION_SECRET") or key("APP_TOKEN")
    if len(own) < 10:
        raise HTTPException(503, "Set APP_TOKEN on the server first, with at least 10 letters and numbers.")
    return hashlib.sha256(b"cutvex session " + own.encode()).digest()


def _b64(b: bytes) -> str:
    return base64.urlsafe_b64encode(b).decode().rstrip("=")


def seal(kind: str, seconds: int, **what) -> str:
    body = _b64(json.dumps(what | {"k": kind, "e": int(time.time()) + seconds}, separators=(",", ":")).encode())
    return f"{body}.{_b64(hmac.new(_secret(), body.encode(), hashlib.sha256).digest())}"


def unseal(kind: str, text: str) -> dict | None:
    body, _, sign = text.partition(".")
    if not hmac.compare_digest(_b64(hmac.new(_secret(), body.encode(), hashlib.sha256).digest()).encode(), sign.encode()):
        return None
    m = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
    return m if m.get("k") == kind and m.get("e", 0) > time.time() else None


def signed_in(authorization: str = Header("")) -> User:
    """Without this anyone who finds the address could use up the free allowance."""
    token = key("APP_TOKEN")
    if not token:
        raise HTTPException(503, "Set APP_TOKEN on the server first.")
    if len(token) < 10:
        raise HTTPException(503, "The password on the server (APP_TOKEN) is too short. Use at least 10 letters and numbers.")
    if hmac.compare_digest(authorization.encode(), f"Bearer {token}".encode()):
        return User("owner", True)
    if authorization.startswith("Bearer s."):
        m = unseal("session", authorization[9:])
        if m is None:
            raise HTTPException(401, "You are signed out. Please sign in again.")
        if not allowed(m["m"]):
            raise HTTPException(403, "This account is not open yet.")
        return User(m["u"], False, m["m"])
    raise HTTPException(401, "The server password in the app is wrong.")


def allowed(email: str) -> bool:
    """Only the people on the list, until the owner opens the server for everybody. The free AI plans are for his own use."""
    if key("OPEN_TO_ALL").lower() == "yes":
        return True
    return email.lower() in {x.strip().lower() for x in key("TESTERS").split(",") if x.strip()}


def _ready() -> list[str]:
    return [k for k in ("GOOGLE_CLIENT_ID", "GOOGLE_CLIENT_SECRET") if not key(k)]


def _home(request: Request) -> str:
    return (key("PUBLIC_URL") or key("RENDER_EXTERNAL_URL") or str(request.base_url)).rstrip("/")


@router.get("/signin")
def signin():
    """What the app asks before anybody has signed in: whether that is open, and which tools work, so that it shows no others."""
    from models import MODELS, locked, missing
    has = {m["kind"] for m in MODELS if not locked(m) and not missing(m)}
    works = [n for n, needs in (("idea", {"text", "video"}), ("picture", {"image"}), ("voice", {"text"})) if needs <= has]
    return {"google": not _ready() and len(key("APP_TOKEN")) >= 10, "works": works, "build": os.getenv("RENDER_GIT_COMMIT", "")[:7]}


@router.get("/signin/start")
def start(challenge: str, request: Request):
    if _ready():
        raise HTTPException(503, "Signing in is not set up yet.")
    if not re.fullmatch(r"[A-Za-z0-9_-]{43}", challenge):
        raise HTTPException(422, "Please begin in the app.")
    nonce = secrets.token_urlsafe(16)
    return RedirectResponse(GOOGLE_AUTH + "?" + urlencode({
        "client_id": key("GOOGLE_CLIENT_ID"), "redirect_uri": _home(request) + "/v1/signin/done", "response_type": "code", "scope": "openid email",
        "state": seal("state", 900, c=challenge, n=nonce), "nonce": nonce, "prompt": "select_account"}), 302)


def _page(title: str, text: str, link: str = "") -> HTMLResponse:
    go = f'<p><a href="{escape(link)}">Back to Cutvex</a></p><script>location.href={json.dumps(link)}</script>' if link else ""
    return HTMLResponse(f'<!DOCTYPE html><html lang="en"><meta name="viewport" content="width=device-width"><title>Cutvex</title>'
                        f'<body style="font:17px sans-serif;background:#111;color:#eee;padding:2em"><h2>{escape(title)}</h2><p>{escape(text)}</p>{go}</body></html>',
                        headers={"Cache-Control": "no-store", "Referrer-Policy": "no-referrer"})


@router.get("/signin/done")
async def done(request: Request, state: str = "", code: str = "", error: str = ""):
    m = unseal("state", state)
    if m is None or error or not code:
        return _page("Not signed in", "Please go back to Cutvex and try again.")
    try:
        r = await http.post(GOOGLE_TOKEN, data={"code": code, "client_id": key("GOOGLE_CLIENT_ID"), "client_secret": key("GOOGLE_CLIENT_SECRET"),
                                                "redirect_uri": _home(request) + "/v1/signin/done", "grant_type": "authorization_code"})
        r.raise_for_status()
        # It comes straight from Google over a safe connection, so its signature does not have to be checked again.
        part = r.json()["id_token"].split(".")[1]
        who = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))
    except (httpx.HTTPError, KeyError, ValueError, IndexError):
        return _page("Not signed in", "Google did not answer as expected. Please try again.")
    if who.get("aud") != key("GOOGLE_CLIENT_ID") or who.get("iss") not in ("https://accounts.google.com", "accounts.google.com") \
            or who.get("exp", 0) < time.time() or who.get("nonce") != m["n"] or not who.get("email_verified"):
        return _page("Not signed in", "This sign-in cannot be used. Please try again.")
    if not allowed(who["email"]):
        return _page("Not open yet", "Cutvex AI is not open for this account yet. Editing works without signing in.")
    # Only a fingerprint of the Google account is used as a name.
    user = hashlib.sha256(b"cutvex user " + who["sub"].encode()).hexdigest()[:24]
    return _page("Signed in", "You can go back to Cutvex now.", "cutvex://signin?code=" + seal("code", 300, u=user, m=who["email"], c=m["c"]))


class Exchange(BaseModel):
    code: str = Field(max_length=2000)
    verifier: str = Field(min_length=43, max_length=128)


@router.post("/signin/token")
def token(req: Exchange):
    m = unseal("code", req.code)
    if m is None or not hmac.compare_digest(_b64(hashlib.sha256(req.verifier.encode()).digest()), m["c"]):
        raise HTTPException(401, "This sign-in is too old. Please try again.")
    return {"session": "s." + seal("session", SESSION, u=m["u"], m=m["m"]), "email": m["m"]}


@router.get("/me")
def me(user: User = Depends(signed_in)):
    import limits
    return {"email": user.email, "owner": user.owner, "used": limits.used(user)}
