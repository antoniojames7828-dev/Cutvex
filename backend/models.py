"""Reads the list of AI models from models.json and knows which of them can be used right now."""
import json
import os
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

_file = Path(os.getenv("MODELS_FILE") or Path(__file__).with_name("models.json"))
_list = json.loads(_file.read_text("utf-8"))
MODELS: list[dict] = _list["models"]
CHECKED: str = _list["checked"]


def key(name: str) -> str:
    v = os.getenv(name, "").strip()
    return "" if v.startswith(("sk-your", "your-")) else v


def missing(m: dict) -> list[str]:
    return [k for k in m["needs"] if not key(k)]


def locked(m: dict) -> bool:
    return bool(m.get("locked"))


# ---- models that need a rest: their free allowance is used up, or they do not answer ----

_rest: dict[str, tuple[float, str]] = {}   # id -> until when, and why


def rest(m: dict, seconds: float, why: str) -> None:
    _rest[m["id"]] = (time.time() + max(5.0, seconds), why)


def awake(m: dict) -> bool:
    return _rest.get(m["id"], (0, ""))[0] <= time.time()


def resting(m: dict) -> dict | None:
    until, why = _rest.get(m["id"], (0, ""))
    return None if until <= time.time() else {"until": datetime.fromtimestamp(until, timezone.utc).isoformat(timespec="minutes"), "why": why}


def wake(m: dict) -> None:
    _rest.pop(m["id"], None)


def wake_all() -> None:
    _rest.clear()


def until_reset(m: dict) -> float:
    """Seconds until the free allowance of this company starts again."""
    zone = ZoneInfo("America/Los_Angeles") if m.get("resets") == "pacific" else timezone.utc
    now = datetime.now(zone)
    if m.get("resets") == "day":
        return 3600   # counted from the first request, so it is simply tried again every hour
    return ((now + timedelta(days=1)).replace(hour=0, minute=1, second=0, microsecond=0) - now).total_seconds()


def public(m: dict) -> dict:
    """What the app may know: never a key, only which setting is still empty."""
    shut = locked(m)
    return {k: m[k] for k in ("id", "kind", "tier", "name", "company", "unit", "usd", "note")} | {
        "still": m.get("still", False), "character": m.get("character", False), "locked": shut, "missing": [] if shut else missing(m),
        "ready": not shut and not missing(m), "resting": resting(m), "checked": CHECKED}


def chain(kind: str, wanted: str = "") -> list[dict]:
    """The open models of a kind in the order of the file. The one that was chosen comes first, the others stand in for it."""
    of = [m for m in MODELS if m["kind"] == kind and not locked(m)]
    return sorted(of, key=lambda m: m["id"] != wanted)


def find(model_id: str) -> dict | None:
    return next((m for m in MODELS if m["id"] == model_id), None)
