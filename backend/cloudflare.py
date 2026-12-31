"""The two Cloudflare settings: cleans what was pasted, and finds out which of the two is wrong.

Nothing here ever returns a value, a part of one, or the words of Cloudflare, which can repeat the account ID. Only lengths and causes.
"""
import os
import re

import httpx

from models import key

URL = os.getenv("CLOUDFLARE_URL", "https://api.cloudflare.com/client/v4")   # changed only for tests
TOKEN, ACCOUNT = "CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID"
WHERE = "Cloudflare, Workers AI, Use REST API"


def tidy(name: str) -> str:
    """What a phone adds when copying does not matter: spaces, line ends, invisible letters, quotes, the word Bearer, the name of the setting."""
    v = re.sub(r"[\s\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff\u00ad]+", "", key(name))
    v = re.sub(rf"^(?:{name}[=:])?[\"'`\u2018-\u201f]*(?:Bearer(?=.{{30}}))?", "", v).strip("\"'`\u2018\u2019\u201c\u201d")
    if name == ACCOUNT and (found := set(re.findall(r"(?<![0-9a-f])[0-9a-f]{32}(?![0-9a-f])", v.lower()))) and len(found) == 1:
        return found.pop()   # also out of the address of the dashboard
    return v


def headers() -> dict:
    return {"Authorization": "Bearer " + tidy(TOKEN).encode("ascii", "ignore").decode()}


def account() -> str:
    """Safe inside an address, whatever was pasted."""
    return re.sub(r"[^0-9A-Za-z_-]", "", tidy(ACCOUNT)) or "none"


def _shape() -> str:
    """What can be seen without asking anybody."""
    t, a = tidy(TOKEN), tidy(ACCOUNT)
    is_id = lambda v: bool(re.fullmatch(r"[0-9a-f]{32}", v))
    is_token = lambda v: bool(re.fullmatch(r"cf[au]t_\w{40,60}|[\w-]{40}", v, re.A)) and not re.fullmatch(r"[0-9a-f]+", v)
    if t == a:
        return "both settings hold the same text. " + ("The API token is missing: put it into CLOUDFLARE_API_TOKEN." if is_id(t) else "Put the Account ID into CLOUDFLARE_ACCOUNT_ID.")
    if is_id(t) and is_token(a):
        return "the two values are swapped. Put the long token into CLOUDFLARE_API_TOKEN and the 32 letters and numbers into CLOUDFLARE_ACCOUNT_ID."
    if is_id(t):
        return "CLOUDFLARE_API_TOKEN is wrong: it holds an ID of 32 letters and numbers, not a token. The token is shown only once, when it is made."
    if t.startswith("cfk_") or re.fullmatch(r"[0-9a-f]{37,45}", t):
        return "CLOUDFLARE_API_TOKEN is wrong: it holds the Global API Key. Make a Workers AI API token instead."
    if not t.isascii() or not re.fullmatch(r"[\w-]+", t, re.A):
        return f"CLOUDFLARE_API_TOKEN is wrong: it has {len(t)} characters and some of them never belong to a token. Copy only the token itself."
    if len(t) < 40 or t.startswith(("cfat_", "cfut_")) and len(t) < 46:
        return f"CLOUDFLARE_API_TOKEN is wrong: it is too short. It has {len(t)} characters, so a part is missing."
    if len(t) > 70:
        return f"CLOUDFLARE_API_TOKEN is wrong: it is too long. It has {len(t)} characters, so more than the token was copied."
    if is_token(a):
        return "CLOUDFLARE_ACCOUNT_ID is wrong: it holds a token, not the Account ID."
    if len(a) != 32:
        return f"CLOUDFLARE_ACCOUNT_ID is wrong: it has {len(a)} characters. The Account ID has exactly 32."
    if not is_id(a):
        return "CLOUDFLARE_ACCOUNT_ID is wrong: it has 32 characters, but the Account ID holds only numbers and the letters a to f."
    return ""


async def problem(http: httpx.AsyncClient) -> str:
    """Empty when pictures can be made. It uses up none of them."""
    async def get(path: str, **kw):
        r = await http.get(f"{URL}/{path}", headers=headers(), timeout=30, **kw)
        try:
            body = r.json()
        except ValueError:
            body = {}
        return r.status_code, body if isinstance(body, dict) else {}

    busy = lambda code: code == 429 or code >= 500
    trouble = lambda code: f"Cloudflare is busy or has a problem (error {code}). Your two values may be right. Try again in a few minutes."
    code, _ = await get(f"accounts/{account()}/ai/models/search", params={"per_page": 1})
    if code < 400:
        return ""
    if busy(code):
        return trouble(code)
    if said := _shape():
        return said
    # Both look right. Is the token alive? One kind belongs to a person, the other to an account.
    state = ""
    for path in ("user/tokens/verify", f"accounts/{account()}/tokens/verify"):
        c, body = await get(path)
        if busy(c):
            return trouble(c)
        if c < 400:
            state = str((body.get("result") or {}).get("status") or "active")
            break
        if any(e.get("code") == 6003 for e in body.get("errors") or [] if isinstance(e, dict)):
            return f"CLOUDFLARE_API_TOKEN is wrong: Cloudflare says it is not a complete token. It has {len(tidy(TOKEN))} characters; a letter may be missing or changed."
    if not state:
        if tidy(TOKEN).startswith("cfat_"):
            return "Cloudflare does not accept the token for this account. Either the token was deleted, or the Account ID is from another account. Make a new token and copy both values from the same page."
        return "CLOUDFLARE_API_TOKEN is wrong: it looks complete, but Cloudflare does not know it. It was deleted, replaced, or a letter is different. Make a new token."
    if state != "active":
        return f"CLOUDFLARE_API_TOKEN is wrong: the token is {'expired' if state == 'expired' else 'switched off'}. Make a new token."
    c, body = await get("accounts")
    ids = {str(x.get("id")) for x in body.get("result") or [] if isinstance(x, dict)} if c < 400 else set()
    if ids and account() not in ids:
        return "CLOUDFLARE_ACCOUNT_ID is wrong: the token is good, but this account was not found among its accounts. Copy the Account ID from the page where you made the token."
    if ids:
        return "the Account ID is right and the token is alive, but it has no permission for Workers AI. Make a new token on the page: " + WHERE + "."
    return "the token is alive, but Cloudflare refuses it for this account. Either the Account ID is from another account, or the token has no permission for Workers AI. Copy both from the same page: " + WHERE + "."
