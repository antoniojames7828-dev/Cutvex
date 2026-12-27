"""Reads the lists of effects, transitions and filters and builds the shader of each entry exactly as Styles.kt does."""
import os, pathlib, re, shutil, subprocess
ROOT = pathlib.Path(__file__).resolve().parent.parent; ASSETS = ROOT / "mobile/android/app/src/main/assets/shaders"; SCENES = ROOT / "tools/scenes"; PHOTOS = ROOT / "assets/preview_photos"

def entries(name):
    out = []
    for part in re.split(r"^@ ", (ASSETS / name).read_text(), flags=re.M)[1:]:
        head, body = part.split("\n", 1); body = "\n".join(l for l in body.splitlines() if not l.startswith("#"))
        id, title, cat, *rest = [x.strip() for x in head.split("|")]; opt = {}
        rest = rest[0] if rest else ""
        for m in re.finditer(r"(\w+)=(.*?)(?= \w+=|$)", rest): opt[m[1]] = m[2].strip()
        for w in re.sub(r"\w+=.*?(?= \w+=|$)", "", rest).split(): opt[w] = True
        # flags can also stand between options
        for w in ("own", "body", "still"):
            if re.search(rf"(^| ){w}( |$)", rest): opt[w] = True
        for k, v in list(opt.items()):
            if isinstance(v, str) and k != "words": opt[k] = v.split(" ")[0]
        out.append(dict(id=id, title=title, cat=cat, opt=opt, body=body))
    return out

def effect_code(e):
    b = e["body"]
    return (ASSETS / "effect.glsl").read_text() + """
void main() {
  secs = clock * speed; opens = clamp(clock * speed / 1.3, 0.0, 1.0); shuts = clamp((dur - clock) * speed / 1.3, 0.0, 1.0);
  unit = vec2(aspect, 1.0) / min(aspect, 1.0); v = (uv - 0.5) * unit;
  vec4 c = at(uv), o = c;
""" + b + "\n  " + ("" if "own" in e["opt"] else "o = mix(c, o, power);") + "\n  if (power < 0.01) o = c;\n  color = vec4(clamp(o.rgb, 0.0, 1.0), clamp(o.a, 0.0, 1.0));\n}\n"

def uses(e, word): return re.search(rf"\b{word}\b", e["body"] + (" size secs" if re.search(r"\b(MANY|SPOTS)\(", e["body"]) else "")) is not None

GL = os.environ.get("GLSLANG") or shutil.which("glslangValidator")
def strict(code):
    r = subprocess.run([GL, "--stdin", "-S", "frag"], input=code, capture_output=True, text=True); return "" if r.returncode == 0 else r.stdout.strip()

def colour(h): return tuple(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5))

def transition_code(e):
    return (ASSETS / "transition.glsl").read_text() + """
void main() {
  unit = vec2(aspect, 1.0) / min(aspect, 1.0); v = (uv - 0.5) * unit;
  float e = ease(p), peak = 1.0 - abs(2.0 * p - 1.0), hill = ease(peak);
""" + e["body"] + "\n  color = vec4(clamp(color.rgb, 0.0, 1.0), 1.0);\n  if (p <= 0.0) color = A(uv);\n  if (p >= 1.0) color = B(uv);\n  color = mix(mix(A(uv), B(uv), p), color, power);\n}\n"

GRADE = "ev con sat temp tint lo hi mid green blue red bw vig grain mist".split()
def grade(o):
    """The 27 numbers of one filter, as in Looks.kt."""
    f = lambda k, d: [float(x) for x in o.get(k, d).split(",")]
    c = lambda k, d: list(colour(o.get(k, d)))
    return f("ev", "0") + f("con", "1") + f("sat", "1") + f("temp", "0") + f("tint", "0") + c("lo", "#000000") + c("hi", "#FFFFFF") + f("mid", "1,1,1") + f("green", "0,1") + f("blue", "0,1") + f("red", "0,1") + [1. if "bw" in o else 0.] + f("bw", "0,0,0") + f("vig", "0") + f("grain", "0") + f("mist", "0")
