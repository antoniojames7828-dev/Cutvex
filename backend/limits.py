"""Shares the free allowance: one phone cannot use up everything. Counted in memory; it starts again when the server restarts."""
import os
import time
from collections import defaultdict, deque

from fastapi import Header, HTTPException, Request


def _number(name: str, normal: int) -> int:
    try:
        return max(1, int(os.getenv(name, "")))
    except ValueError:
        return normal


_seen: dict[tuple[str, str], deque] = defaultdict(deque)


def _count(who: str, what: str, a_minute: int, a_day: int) -> None:
    now, q = time.time(), _seen[(who, what)]
    while q and q[0] < now - 86400:
        q.popleft()
    if len(q) >= a_day:
        hours = max(1, round((q[0] + 86400 - now) / 3600))
        raise HTTPException(429, f"You have used your share of AI {what}s for today ({a_day}). It goes on in about {hours} h. Editing by hand always works.")
    if sum(1 for t in q if t > now - 60) >= a_minute:
        raise HTTPException(429, "That was a lot at once. Please wait a minute.")
    q.append(now)
    if len(_seen) > 5000:
        for k in [k for k, v in _seen.items() if not v or v[-1] < now - 86400]:
            del _seen[k]


def share(what: str, request: Request, device: str) -> None:
    text = what == "request"
    day = _number("USER_REQUESTS_A_DAY", 60) if text else _number("USER_PICTURES_A_DAY", 40)
    _count("device " + device[:64], what, 8 if text else 20, day)
    # A made-up device name does not help: the connection is counted too, more loosely because families share one.
    came = (request.headers.get("x-forwarded-for") or (request.client.host if request.client else "")).split(",")[0].strip()
    _count("address " + came, what, 24 if text else 60, day * 3)


def text(request: Request, x_device: str = Header("unknown")) -> None:
    share("request", request, x_device)


def picture(request: Request, x_device: str = Header("unknown")) -> None:
    share("picture", request, x_device)


def clear() -> None:
    _seen.clear()
