"""Shares the free allowance: one person cannot use up everything, and all together cannot use more than the free plans give.

The counts of a day are also kept in the cloud storage when there is one, because the free server forgets everything when it falls asleep.
"""
import asyncio
import hashlib
import logging
import os
import time
from collections import defaultdict, deque

from fastapi import Depends, Header, HTTPException, Request

import cloud
from accounts import User, signed_in

NAMES = {"request": "REQUESTS", "picture": "PICTURES", "search": "SEARCHES"}
A_MINUTE = {"request": 8, "picture": 20, "search": 30}
OWNER = {"request": 60, "picture": 40, "search": 300}      # for each phone of the owner
PERSON = {"request": 20, "picture": 10, "search": 60}      # for each account
ALL = {"request": 600, "picture": 160, "search": 4000}     # everybody together


def _number(name: str, normal: int) -> int:
    try:
        return max(1, int(os.getenv(name, "")))
    except ValueError:
        return normal


_minute: dict[tuple[str, str], deque] = defaultdict(deque)
_day = ""
_counts: dict[str, int] = {}
_loaded = False
_lock = asyncio.Lock()
_saving: asyncio.Task | None = None


def today() -> str:
    return time.strftime("%Y-%m-%d", time.gmtime())


def _hours() -> int:
    return max(1, round((86400 - time.time() % 86400) / 3600))


async def _open_day() -> None:
    global _day, _counts, _loaded
    async with _lock:
        if _day != today():
            _day, _counts, _loaded = today(), {}, False
        if not _loaded:
            _loaded = True
            if not cloud.missing():
                try:
                    for k, n in ((await cloud.read(f"usage/{_day}.json")) or {}).items():
                        _counts[k] = max(_counts.get(k, 0), int(n))
                except (cloud.CloudError, ValueError) as e:
                    logging.warning("the counts of today could not be read: %s", e)


async def _save() -> None:
    await asyncio.sleep(float(os.getenv("SAVE_AFTER", "3")))
    try:
        await cloud.write(f"usage/{_day}.json", dict(_counts))
    except cloud.CloudError as e:
        logging.warning("the counts of today could not be saved: %s", e)


def _keep() -> None:
    global _saving
    if not cloud.missing() and (_saving is None or _saving.done()):
        _saving = asyncio.get_running_loop().create_task(_save())


def _where(request: Request) -> str:
    """The connection somebody comes from, as a fingerprint of today: the address itself is never kept."""
    came = (request.headers.get("x-forwarded-for") or (request.client.host if request.client else "")).split(",")[0].strip()
    return "address " + hashlib.sha256(f"{today()} {os.getenv('APP_TOKEN', '')} {came}".encode()).hexdigest()[:16]


def _shares(user: User, request: Request, device: str, what: str) -> list[tuple[str, int]]:
    """Who is counted, and up to where."""
    came = _where(request)
    if user.owner:
        day = _number(f"USER_{NAMES[what]}_A_DAY", OWNER[what])
        # A made-up device name does not help: the connection is counted too, more loosely because families share one.
        who = [("device " + device[:64], day), (came, day * 3)]
    else:
        day = _number(f"ACCOUNT_{NAMES[what]}_A_DAY", PERSON[what])
        who = [("account " + user.id, day), (came, day * 5)]
    return [*who, ("all", _number(f"ALL_{NAMES[what]}_A_DAY", ALL[what]))]


async def count(what: str, request: Request, device: str, user: User) -> None:
    await _open_day()
    now = time.time()
    who = _shares(user, request, device, what)
    for name, most in who:
        if _counts.get(f"{name}|{what}", 0) >= most:
            whose = "All free AI" if name == "all" else "Your share of AI"
            raise HTTPException(429, f"{whose} {what}s of today {'are' if name == 'all' else 'is'} used up ({most}). It starts again in about {_hours()} h. Editing by hand always works.")
    q = _minute[(who[0][0], what)]
    while q and q[0] < now - 60:
        q.popleft()
    if len(q) >= A_MINUTE[what]:
        raise HTTPException(429, "That was a lot at once. Please wait a minute.")
    q.append(now)
    for name, _ in who:
        _counts[f"{name}|{what}"] = _counts.get(f"{name}|{what}", 0) + 1
    if len(_minute) > 5000:
        for k in [k for k, v in _minute.items() if not v or v[-1] < now - 60]:
            del _minute[k]
    _keep()


async def text(request: Request, x_device: str = Header("unknown"), user: User = Depends(signed_in)) -> None:
    await count("request", request, x_device, user)


async def picture(request: Request, x_device: str = Header("unknown"), user: User = Depends(signed_in)) -> None:
    await count("picture", request, x_device, user)


async def search(request: Request, x_device: str = Header("unknown"), user: User = Depends(signed_in)) -> None:
    await count("search", request, x_device, user)


def used(user: User) -> dict:
    """What an account has used today, and how much it may."""
    if user.owner:
        return {}
    return {w: {"used": _counts.get(f"account {user.id}|{w}", 0) if _day == today() else 0, "of": _number(f"ACCOUNT_{NAMES[w]}_A_DAY", PERSON[w])} for w in ("request", "picture")}


def forget(user: User) -> None:
    for k in [k for k in _counts if k.startswith(f"account {user.id}|")]:
        del _counts[k]
    _keep()


def clear() -> None:
    global _day, _loaded
    _minute.clear(); _counts.clear()
    _day, _loaded = "", False
