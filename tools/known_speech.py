"""Speech whose words have known times: a computer voice (eSpeak NG) reports where each word begins. For checking the captions.
known_speech.py text language out.wav out.json   needs: pip install espeakng-loader"""
import array, ctypes as C, json, sys, wave


def make(text, language, wav, speed=150):
    import espeakng_loader
    lib = C.CDLL(espeakng_loader.get_library_path())
    class Event(C.Structure):
        _fields_ = [("type", C.c_int), ("uid", C.c_uint), ("at", C.c_int), ("length", C.c_int), ("ms", C.c_int), ("sample", C.c_int), ("user", C.c_void_p), ("id", C.c_char * 8)]
    sound, words = array.array("h"), []
    @C.CFUNCTYPE(C.c_int, C.POINTER(C.c_short), C.c_int, C.POINTER(Event))
    def got(data, n, e):
        if data and n > 0: sound.extend(data[:n])
        k = 0
        while e[k].type:
            if e[k].type == 1: words.append((e[k].at - 1, e[k].length, e[k].ms / 1000))
            k += 1
        return 0
    rate = lib.espeak_Initialize(1, 0, espeakng_loader.get_data_path().encode(), 0); assert rate > 0
    lib.espeak_SetSynthCallback(got); lib.espeak_SetVoiceByName(language.encode()); lib.espeak_SetParameter(1, speed, 0)
    b = text.encode(); lib.espeak_Synth(b, len(b) + 1, 0, 1, 0, 1, None, None); lib.espeak_Synchronize()
    with wave.open(wav, "wb") as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate); w.writeframes(sound.tobytes())
    loud = max(map(abs, sound)) or 1
    return [{"text": text[a:a + n], "start": round(s, 3)} for a, n, s in words], len(sound) / rate, loud


def compare(known, heard):
    """The words both have, matched in order, and how much later the caption begins than the voice."""
    import difflib, re
    plain = lambda s: re.sub(r"[^\w]", "", s.lower())
    a, b = [plain(w["text"]) for w in known], [plain(w["text"]) for w in heard]
    return [(known[x + k]["text"], known[x + k]["start"], round(heard[y + k]["start"] - known[x + k]["start"], 3)) for x, y, n in difflib.SequenceMatcher(None, a, b, False).get_matching_blocks() for k in range(n)]


def told(pairs, total):
    late = sorted(d for _, _, d in pairs); near = sorted(abs(d) for d in late); n = len(near)
    if not n: return "no word matched", 9, 9, 0
    half, most = near[n // 2], near[min(n - 1, int(n * .9))]
    return f"{n} of {total} words matched; off by {half:.2f} s in the middle, {most:.2f} s for nine of ten, {near[-1]:.2f} s at worst; on average {sum(late) / n:+.2f} s", half, most, n


if __name__ == "__main__":
    w, long, loud = make(sys.argv[1], sys.argv[2], sys.argv[3]); json.dump(w, open(sys.argv[4], "w")); print(w, round(long, 2), loud)
