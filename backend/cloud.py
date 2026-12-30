"""A place for backups that speaks the S3 language: Backblaze B2 (10 GB free, without a card), Cloudflare R2 and others.

The phone sends and fetches the big files itself with addresses that are valid for a short time; the server only signs them.
"""
import hashlib
import hmac
import json
import os
import re
import time
from datetime import datetime, timezone
from urllib.parse import quote, urlsplit
from xml.etree import ElementTree

import httpx

NEEDS = ("CLOUD_ENDPOINT", "CLOUD_BUCKET", "CLOUD_KEY_ID", "CLOUD_KEY")
http = httpx.AsyncClient(timeout=60)


class CloudError(Exception):
    """Safe to show."""


def missing() -> list[str]:
    return [k for k in NEEDS if not os.getenv(k, "").strip()]


def _place() -> tuple[str, str, str]:
    end = os.environ["CLOUD_ENDPOINT"].strip().rstrip("/")
    if "://" not in end:
        end = "https://" + end
    host = urlsplit(end).netloc
    found = re.match(r"s3[.-]([a-z0-9-]+)\.", host)
    return end, host, os.getenv("CLOUD_REGION", "").strip() or (found[1] if found else "auto")


def _hash(key: bytes, text: str) -> bytes:
    return hmac.new(key, text.encode(), hashlib.sha256).digest()


def sign(method: str, name: str, seconds: int = 3600, now: float | None = None, **query: str) -> str:
    """An address with which one thing may be done with one file, for some time (AWS Signature Version 4)."""
    end, host, region = _place()
    at = datetime.fromtimestamp(now or time.time(), timezone.utc)
    day, stamp = at.strftime("%Y%m%d"), at.strftime("%Y%m%dT%H%M%SZ")
    scope = f"{day}/{region}/s3/aws4_request"
    path = "/" + quote(os.environ["CLOUD_BUCKET"].strip(), safe="") + ("/" + quote(name, safe="/-_.~") if name else "")
    asked = {**query, "X-Amz-Algorithm": "AWS4-HMAC-SHA256", "X-Amz-Credential": f"{os.environ['CLOUD_KEY_ID'].strip()}/{scope}",
             "X-Amz-Date": stamp, "X-Amz-Expires": str(seconds), "X-Amz-SignedHeaders": "host"}
    line = "&".join(f"{quote(k, safe='-_.~')}={quote(v, safe='-_.~')}" for k, v in sorted(asked.items()))
    whole = "\n".join([method, path, line, f"host:{host}\n", "host", "UNSIGNED-PAYLOAD"])
    text = "\n".join(["AWS4-HMAC-SHA256", stamp, scope, hashlib.sha256(whole.encode()).hexdigest()])
    key = ("AWS4" + os.environ["CLOUD_KEY"].strip()).encode()
    for part in (day, region, "s3", "aws4_request"):
        key = _hash(key, part)
    return f"{end}{path}?{line}&X-Amz-Signature={_hash(key, text).hex()}"


async def _do(method: str, name: str, data: bytes | None = None, **query: str) -> httpx.Response:
    try:
        r = await http.request(method, sign(method, name, 300, **query), content=data)
    except httpx.HTTPError as e:
        raise CloudError("The cloud storage could not be reached.") from e
    if r.status_code in (401, 403):
        raise CloudError("The cloud storage refused the key. Check the four CLOUD settings on the server.")
    if r.status_code >= 400 and r.status_code != 404:
        raise CloudError(f"The cloud storage answered with error {r.status_code}.")
    return r


async def names(start: str) -> dict[str, int]:
    """All files whose name begins like this, and how large they are."""
    out, more = {}, ""
    while True:
        query = {"list-type": "2", "prefix": start} | ({"continuation-token": more} if more else {})
        r = await _do("GET", "", **query)
        if r.status_code == 404:
            raise CloudError("The bucket does not exist. Check CLOUD_BUCKET on the server.")
        tree = ElementTree.fromstring(r.content)
        space = tree.tag.split("}")[0] + "}" if tree.tag.startswith("{") else ""
        for c in tree.iter(space + "Contents"):
            out[c.findtext(space + "Key")] = int(c.findtext(space + "Size") or 0)
        more = tree.findtext(space + "NextContinuationToken") or ""
        if not more:
            return out


async def read(name: str) -> dict | None:
    r = await _do("GET", name)
    return None if r.status_code == 404 else json.loads(r.content)


async def write(name: str, what: dict) -> None:
    await _do("PUT", name, json.dumps(what, ensure_ascii=False).encode())


async def delete(name: str) -> None:
    await _do("DELETE", name)
