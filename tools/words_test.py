"""Captions against speech whose word times are known: a computer voice that reports where each word begins (tools/known_speech.py).
Two videos, the second cut at its beginning, with English and with Italian. Then: does drawing captions slow the playback down?"""
import statistics
from phone import *
sh(sys.executable, "-m", "pip", "install", "-q", "--break-system-packages", "espeakng-loader", check=False)
import site; sys.path.append(site.getusersitepackages())
import known_speech as ks

TEXT = {"en-us": ("Good morning my friends. Today we drive to the mountains and look for an old house near the river. It is cold outside, so please bring a warm jacket.",
                  "After lunch we walk back through the forest. The children play in the garden while the sun goes down behind the hills. Thank you for watching this video."),
        "it": ("Buongiorno amici miei. Oggi andiamo in montagna e cerchiamo una vecchia casa vicino al fiume. Fuori fa freddo, quindi portate una giacca.",
               "Dopo pranzo torniamo a piedi attraverso il bosco. I bambini giocano in giardino mentre il sole scende dietro le colline. Grazie per aver guardato questo video.")}
known, lens = {}, {}
footage("face-demographics-walking")
for lang, parts in TEXT.items():
    for i, t in enumerate(parts):
        n = f"{lang[:2]}{i}"; known[n], lens[n], _ = ks.make(t, lang, f"{n}.wav", 145)
        ffmpeg("-stream_loop", "-1", "-i", "files/face-demographics-walking.mp4", "-i", f"{n}.wav", "-t", str(lens[n] + .5), "-map", "0:v", "-map", "1:a", "-af", "apad", "-vf", "scale=720:1280:force_original_aspect_ratio=increase,crop=720:1280,fps=30",
               "-c:v", "libx264", "-preset", "veryfast", "-g", "30", "-pix_fmt", "yuv420p", "-ar", "48000", "-c:a", "aac", f"{n}.mp4")
first = begin("en0.mp4"); one = first["tracks"][0]["clips"][0]
SKIP = 1.0


def project(lang):
    a, b = f"{lang}0", f"{lang}1"; clips = []; at = 0
    for i, n in enumerate((a, b)):
        c = json.loads(json.dumps(one)); long = round((lens[n] + .4) * S); start = round(SKIP * S) if i else 0
        c.update(id=f"clip{i}", source=f"file://{home}/{n}.mp4", startUs=at, sourceInUs=start, sourceOutUs=long, durationUs=long - start, sourceDurationUs=round((lens[n] + .5) * S), hasAudio=True, width=720, height=1280); c.pop("transition", None)
        clips.append(c); at += long - start
    truth = [dict(w) for w in known[a]] + [{"text": w["text"], "start": w["start"] - SKIP + clips[1]["startUs"] / S} for w in known[b] if w["start"] > SKIP + .05]
    j = json.loads(json.dumps(first)); j["tracks"] = j["tracks"][:1]; j["tracks"][0]["clips"] = clips
    return j, truth


def heard():
    """Every word of the saved captions with its time on the timeline."""
    out = []
    for c in sorted((c for t in draft()["tracks"] for c in t["clips"] if c.get("style", {}).get("caption")), key=lambda c: c["startUs"]):
        for w, us in zip(c["text"].split(), c["style"]["wordsUs"]): out.append({"text": w, "start": (c["startUs"] + us) / S})
    return out


plain = {}
for lang in ("en", "it"):
    j, truth = project(lang); reopen(j, f"{lang}0.mp4", f"{lang}1.mp4"); time.sleep(20)
    long = sum(c["durationUs"] for c in j["tracks"][0]["clips"]) / S + 2
    plain[lang] = played(f"without-captions-{lang}", long)
    go(0); tool("Captions"); time.sleep(1); tap("^Create captions$"); wait(r"^Edit words|Nobody seems", 900); time.sleep(5); shot(f"captions-{lang}")
    for b in [b for t, b in nodes() if t == "Done"][:1]: press(b)
    time.sleep(4); words = heard(); pairs = ks.compare(truth, words); said, half, most, n = ks.told(pairs, len(truth))
    print(f"gap WORDS {lang}: {said}"); print("gap heard:", " ".join(w["text"] for w in words)); print("gap each:", [(w, d) for w, _, d in pairs])
    # The computer voice speaks Italian badly; real Italian is checked in the speech test.
    if n < len(truth) * (.7 if lang == "en" else .5): failures.append(f"{lang}: only {n} of {len(truth)} words were understood")
    if half > .12 or most > .35: failures.append(f"{lang}: the words light up at the wrong time: {said}")
    many = [c for t in draft()["tracks"] for c in t["clips"] if c.get("style", {}).get("caption")]
    go(0); time.sleep(4); r = played(f"with-captions-{lang}", long); r2 = None
    if r[0] < plain[lang][0] * .85 or r[1] > plain[lang][1] + 250:   # the machine is not always equally fast: once more, both
        go(0); r2 = played(f"with-captions-again-{lang}", long)
        if r2[0] < plain[lang][0] * .85 or r2[1] > plain[lang][1] + 250: failures.append(f"{lang}: playing is slower with captions: {plain[lang]} without, {r} and {r2} with")
    print("gap captions on the timeline:", len(many)); go(4); time.sleep(3); view(f"seen-{lang}")
    f = export(f"film-{lang}"); ffmpeg("-i", f, "-vf", "fps=1,scale=-2:420,tile=10x2", "-frames:v", "1", f"{OUT}/9{0 if lang == 'en' else 1}-film-{lang}.png")
    adb("shell", f"am force-stop {APP}")
crashed = crashes(); print("crashes:", crashed)
if crashed: failures.append("a crash")
assert not failures, failures
print("PHONE TEST PASSED")
