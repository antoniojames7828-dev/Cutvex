"""The AI models the server can use. Prices and free allowances were checked on 25 December 2026; they can change."""
import os

CHECKED = "2026-12-25"
GEMINI, CLOUDFLARE, OPENAI, FAL = ["GEMINI_API_KEY"], ["CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN"], ["OPENAI_API_KEY"], ["FAL_KEY"]

# A model is only called free when its provider has a free allowance today.
# usd is the price of one unit; unit is "request", "picture" or "second".
MODELS = [
    dict(id="gemini-free", kind="text", tier="free", name="Gemini 3.8 Flash", company="Google", needs=GEMINI,
         model=os.getenv("FREE_TEXT_MODEL", "gemini-3.8-flash"), unit="request", usd=0,
         note="Free up to a daily limit set by Google. For your own use: Google asks for its paid tier once you give the app to other people in Europe."),
    dict(id="openai", kind="text", tier="paid", name="GPT-6 Luna", company="OpenAI", needs=OPENAI,
         model=os.getenv("TEXT_MODEL", "gpt-6-luna"), unit="request", usd=.01, note="Less than 1 cent for most requests."),
    dict(id="cloudflare-free", kind="image", tier="free", name="FLUX.1 schnell", company="Cloudflare", needs=CLOUDFLARE,
         model="@cf/black-forest-labs/flux-1-schnell", unit="picture", usd=0,
         note="Free for about 170 pictures a day. The pictures are square."),
    dict(id="fal-flux", kind="image", tier="paid", name="FLUX.1 schnell", company="fal", needs=FAL,
         model=os.getenv("IMAGE_MODEL", "fal-ai/flux/schnell"), unit="picture", usd=.003, note="Pictures in the shape of your video."),
    dict(id="moving-pictures", kind="video", tier="free", name="Moving pictures", company="Cloudflare + your phone", needs=CLOUDFLARE,
         model="@cf/black-forest-labs/flux-1-schnell", unit="picture", usd=0, still=True,
         note="AI pictures with a moving camera, not real video. No video company we checked has a free allowance for apps."),
    dict(id="fal-h3-turbo", kind="video", tier="paid", name="MiniMax H3 Max Turbo", company="fal", needs=FAL,
         model=os.getenv("VIDEO_MODEL", "minimax/h3-max-turbo/text-to-video"), unit="second", usd=.04,
         note="Real video with sound, 768p. The character is only described in words and can look a little different in each clip."),
    dict(id="fal-h3-character", kind="video", tier="paid", name="MiniMax H3 Max Turbo, same character", company="fal", needs=FAL,
         model=os.getenv("CHARACTER_MODEL", "minimax/h3-max-turbo/reference-to-video"), unit="second", usd=.08, character=True,
         note="First makes one picture of the character and shows it to the model for every clip."),
    dict(id="fal-h3-animate", kind="animate", tier="paid", name="MiniMax H3 Max Turbo", company="fal", needs=FAL,
         model=os.getenv("ANIMATE_MODEL", "minimax/h3-max-turbo/image-to-video"), unit="second", usd=.04, note="Brings a photo to life."),
]


def key(name: str) -> str:
    v = os.getenv(name, "").strip()
    return "" if v.startswith(("sk-your", "your-")) else v


def missing(m: dict) -> list[str]:
    return [k for k in m["needs"] if not key(k)]


def public(m: dict) -> dict:
    """What the app may know: never a key, only which setting is still empty."""
    return {k: m[k] for k in ("id", "kind", "tier", "name", "company", "unit", "usd", "note")} | {
        "still": m.get("still", False), "character": m.get("character", False), "missing": missing(m), "ready": not missing(m), "checked": CHECKED}


def pick(kind: str, wanted: str = "") -> dict | None:
    """The chosen model, or the first one of its kind that is set up (free ones first)."""
    of = [m for m in MODELS if m["kind"] == kind]
    if wanted:
        return next((m for m in of if m["id"] == wanted), None)
    return next((m for m in of if not missing(m)), of[0])
