"""Pages for people: making the signing key, and what an app store asks for."""
import os
from html import escape
from pathlib import Path

from fastapi import APIRouter, HTTPException
from fastapi.responses import HTMLResponse

router = APIRouter()
STYLE = "body{font:17px/1.5 system-ui,sans-serif;max-width:680px;margin:0 auto;padding:24px;background:#fff;color:#14151a}h2{font-size:19px;margin-top:28px}"


@router.get("/signing-key")
def signing_key():
    """Works only inside the browser; the rule below forbids the page every use of the network."""
    return HTMLResponse((Path(__file__).parent / "signing_key.html").read_text(), headers={
        "Content-Security-Policy": "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'none'; form-action 'none'; frame-ancestors 'none'; base-uri 'none'",
        "Cache-Control": "no-store", "Referrer-Policy": "no-referrer"})


def _who() -> tuple[str, str]:
    name, mail = os.getenv("OWNER_NAME", "").strip(), os.getenv("CONTACT_EMAIL", "").strip()
    if not name or not mail:
        raise HTTPException(404, "This page needs OWNER_NAME and CONTACT_EMAIL on the server.")
    return escape(name), escape(mail)


def _page(title: str, body: str) -> HTMLResponse:
    return HTMLResponse(f'<!DOCTYPE html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{title}</title><style>{STYLE}</style><h1>{title}</h1>{body}</html>')


@router.get("/privacy")
def privacy():
    name, mail = _who()
    return _page("Cutvex Editor: privacy", f"""
<p>Cutvex Editor is made by {name}. Questions: <a href="mailto:{mail}">{mail}</a>.</p>
<h2>What stays on your phone</h2><p>Your videos, photos, sounds, projects, captions and speech recognition. Editing needs no account and no internet. The app has no advertising and no tracking.</p>
<h2>What is sent when you use the AI</h2><p>What you write to the AI, and a list of your clips with their times and texts. It goes to our server and from there to the company of the AI model you use: Google for texts and Cloudflare for pictures, and other models that are named in the app. Your videos and sounds are not sent. The app asks you before the first time.</p>
<h2>What is sent when you use the cloud backup</h2><p>The project you choose, with its videos, photos and sounds. It is kept in our storage until you delete it or your account.</p>
<h2>Free footage</h2><p>For B-roll your captions are sent to the AI, which makes search words of them. Only these words go to the site with the footage (Pixabay or Pexels). Your phone then loads the clips from that site.</p>
<h2>Your account</h2><p>If you sign in with Google we get your e-mail address. A fingerprint of your account, today's number of AI requests and a daily changing fingerprint of your internet address are used to share the free allowance fairly.</p>
<h2>Deleting</h2><p>See <a href="/delete-account">how to delete your account</a>. We do not sell data.</p>
<h2>Translation and recognition</h2><p>Translating, finding faces and cutting out people use Google's ML Kit on your phone. It may send Google data about how the tools work on your phone, not your pictures.</p>""")


@router.get("/delete-account")
def delete_account():
    name, mail = _who()
    return _page("Cutvex Editor: delete your account", f"""
<p>In the app: open a project, tap <b>AI</b>, the gear, then <b>Delete my account</b>. Your cloud backups and your counts are deleted at once.</p>
<p>Without the app: write to {name}, <a href="mailto:{mail}?subject=Delete%20my%20Cutvex%20account">{mail}</a>, from the e-mail address of your account.</p>
<p>Projects on your phone are not touched. Nothing else is kept.</p>""")
