"""Creates Cutvex's own music and sound effects from scratch, so nobody else holds rights to them."""
import numpy as np, pathlib, subprocess, wave
out = pathlib.Path(__file__).resolve().parent.parent / "mobile/assets/sounds"; out.mkdir(parents=True, exist_ok=True)
R = 48000; rng = np.random.default_rng(7)
def t(s): return np.arange(int(s * R)) / R
def hz(n): return 440 * 2 ** ((n - 69) / 12)
def env(x, a, d): return np.minimum(1, x / a) * np.exp(-np.maximum(0, x - a) / d)
def low(x, f):
    a = 1 - np.exp(-2 * np.pi * np.asarray(f, float) / R); y = np.empty_like(x); s = 0.0
    a = np.broadcast_to(a, x.shape)
    for i in range(len(x)): s += a[i] * (x[i] - s); y[i] = s
    return y
def kick(): x = t(.35); return np.sin(2 * np.pi * (45 * x + 11 * (1 - np.exp(-x * 28)))) * np.exp(-x * 11)
def snare(): x = t(.22); return (rng.normal(0, .5, len(x)) * np.exp(-x * 22) + np.sin(2 * np.pi * 190 * x) * np.exp(-x * 28) * .6) * .7
def hat(o=False): x = t(.2 if o else .05); n = rng.normal(0, .35, len(x)); return np.diff(n, prepend=0) * np.exp(-x * (18 if o else 80))
def pluck(n, s=.5, b=6): x = t(s); f = hz(n); return sum(np.sin(2 * np.pi * f * k * x) / k * np.exp(-x * b * (1 + .5 * k)) for k in range(1, 7)) * .5
def pad(ns, s):
    x = t(s); y = sum(np.sin(2 * np.pi * hz(n) * (1 + d) * x + n) + .4 * np.sin(4 * np.pi * hz(n) * (1 - d) * x) for n in ns for d in (-.002, .002))
    return y / len(ns) * .22 * np.minimum(1, np.minimum(x / .5, (s - x) / .5))
def bass(n, s): x = t(s); f = hz(n); return np.tanh(1.6 * (np.sin(2 * np.pi * f * x) + .3 * np.sin(4 * np.pi * f * x))) * np.minimum(1, (s - x) / .03) * np.minimum(1, x / .005) * .45
def song(name, bpm, chords, bars, drums, lead, pads=True, swing=0, bright=1.0):
    beat = 60 / bpm; total = np.zeros((int((bars * 4 * beat + 1.5) * R), 2))
    def put(y, at, g=1, pan=0):
        i = int(at * R); y = y[:len(total) - i]; total[i:i + len(y), 0] += y * g * (1 - max(0, pan)); total[i:i + len(y), 1] += y * g * (1 + min(0, pan))
    for b in range(bars):
        c = chords[b % len(chords)]; z = b * 4 * beat; full = b >= 2 or bars < 6
        if pads: put(pad(c, 4 * beat), z, .9)
        for k in range(8):
            at = z + k * beat / 2 + (swing * beat / 2 if k % 2 else 0)
            if full and drums[0][k] == "x": put(kick(), at, .85)
            if full and drums[1][k] == "x": put(snare(), at, .5)
            if drums[2][k] != ".": put(hat(drums[2][k] == "o"), at, .35, .3)
            if full and drums[3][k] == "x": put(bass(c[0] - 24, beat * .45), at, .7)
            if lead[k] >= 0: put(pluck(c[lead[k] % len(c)] + 12 * (1 + lead[k] // len(c)), .6), at, .34 * bright, -.35 if k % 2 else .35)
    save(name, total)
def save(name, y):
    if y.ndim == 1: y = np.stack([y, y], 1)
    n = min(len(y), int(.02 * R)); y = y.copy(); y[-n:] *= np.linspace(1, 0, n)[:, None]
    y = np.tanh(y / np.abs(y).max() * 1.15) * .82
    w = f"/tmp/{name}.wav"
    with wave.open(w, "wb") as f: f.setnchannels(2); f.setsampwidth(2); f.setframerate(R); f.writeframes((y * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", w, "-c:a", "aac", "-b:a", "128k", str(out / f"{name}.m4a")], check=True)
C, Am, F, G, Dm, Em, Bb = (60, 64, 67), (57, 60, 64), (53, 57, 60), (55, 59, 62), (50, 53, 57), (52, 55, 59), (58, 62, 65)
song("music_sunny_walk", 112, [C, G, Am, F], 16, ("x...x...", "..x...x.", "xxxxxxxo", "x..xx..x"), [0, 2, 1, 3, 2, 4, 1, 3])
song("music_night_drive", 96, [Am, F, C, G], 14, ("x..x.x..", "..x...x.", "x.x.x.xo", "xxxxxxxx"), [0, -1, 2, -1, 1, 3, -1, 4], bright=.8)
song("music_soft_morning", 76, [F, C, Dm, Bb], 10, ("........", "........", "........", "x......."), [0, 1, 2, 3, 4, 3, 2, 1])
song("music_lofi_desk", 82, [(57, 60, 64, 67), (50, 53, 57, 60), (55, 59, 62, 65), (60, 64, 67, 71)], 12, ("x....x..", "..x...x.", "xxxxxxxx", "x..x...."), [-1, 2, -1, 3, 1, -1, 2, -1], swing=.3, bright=.7)
song("music_big_energy", 128, [Am, Am, F, G], 18, ("x.x.x.x.", "..x...x.", ".o.o.o.o", ".x.x.x.x"), [0, 3, 1, 4, 2, 5, 1, 3])
song("music_tension", 100, [Em, Em, C, (54, 57, 60)], 12, ("x.......", "......x.", "x.x.x.x.", "xx.xx.xx"), [0, -1, -1, 1, -1, -1, 2, -1], bright=.6)
x = t(.7); save("sfx_whoosh", low(rng.normal(0, 1, len(x)), 300 + 5000 * np.exp(-((x - .35) / .13) ** 2)) * np.exp(-((x - .36) / .15) ** 2))
x = t(.18); save("sfx_pop", np.sin(2 * np.pi * (300 * x + 1500 * x * x * 4)) * env(x, .004, .03))
x = t(.06); save("sfx_click", rng.normal(0, 1, len(x)) * np.exp(-x * 250) + np.sin(2 * np.pi * 2200 * x) * np.exp(-x * 150))
x = t(1.6); save("sfx_ding", sum(np.sin(2 * np.pi * 1318 * k * x) * np.exp(-x * 3 * k) / k for k in (1, 2.76, 5.4)))
x = t(1.8); save("sfx_boom", np.sin(2 * np.pi * (38 * x + 9 * (1 - np.exp(-x * 9)))) * np.exp(-x * 2.4) + low(rng.normal(0, 1, len(x)), 200) * np.exp(-x * 4) * 2)
x = t(2.4); save("sfx_riser", (low(rng.normal(0, 1, len(x)), 200 + 6000 * (x / 2.4) ** 3) * 1.5 + np.sin(2 * np.pi * (180 * x + 160 * x ** 2)) * .4) * (x / 2.4) ** 2)
x = t(.45); g = np.sign(np.sin(2 * np.pi * 60 * x * (1 + np.floor(x * 24) % 5))) * rng.integers(0, 2, len(x) // 1200 + 1).repeat(1200)[:len(x)]; save("sfx_glitch", g * .6)
s = np.zeros(int(.5 * R)); k1, k2 = rng.normal(0, 1, int(.03 * R)) * np.exp(-t(.03) * 160), rng.normal(0, 1, int(.05 * R)) * np.exp(-t(.05) * 90); s[1000:1000 + len(k1)] += k1; s[7500:7500 + len(k2)] += k2; save("sfx_shutter", s)
s = np.zeros(int(1.2 * R));
for i in range(9): c = rng.normal(0, 1, int(.03 * R)) * np.exp(-t(.03) * 200); j = int(i * .12 * R); s[j:j + len(c)] += c
save("sfx_typing", s)
s = np.zeros((int(2.6 * R), 2))
for i in range(420):
    n = int(.02 * R); c = low(rng.normal(0, 1, n), 2500) * np.exp(-t(.02) * 260); j = int(rng.beta(1.6, 2.6) * 2.4 * R); p = rng.random(); s[j:j + n, 0] += c[:len(s) - j] * p; s[j:j + n, 1] += c[:len(s) - j] * (1 - p)
save("sfx_applause", s)
