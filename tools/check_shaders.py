"""Checks every shader more strictly than most phones do, so that no graphics chip refuses one.

1. No name may repeat a built-in function or a reserved word (Mali chips refuse that; others allow it).
2. The Khronos reference compiler must accept it (set GLSLANG to its path if it is not installed).
3. With --browser, Chrome's compiler must accept it too.
"""
import os, pathlib, re, shutil, subprocess, sys

ROOT = pathlib.Path(sys.argv[-1] if len(sys.argv) > 1 and not sys.argv[-1].startswith("-") else
                    pathlib.Path(__file__).resolve().parent.parent / "mobile/android/app/src/main/assets/shaders")
BUILT_IN = set("""radians degrees sin cos tan asin acos atan sinh cosh tanh asinh acosh atanh pow exp log exp2 log2 sqrt
inversesqrt abs sign floor trunc round roundEven ceil fract mod modf min max clamp mix step smoothstep isnan isinf
floatBitsToInt floatBitsToUint intBitsToFloat uintBitsToFloat packSnorm2x16 unpackSnorm2x16 packUnorm2x16 unpackUnorm2x16
packHalf2x16 unpackHalf2x16 length distance dot cross normalize faceforward reflect refract matrixCompMult outerProduct
transpose determinant inverse lessThan lessThanEqual greaterThan greaterThanEqual equal notEqual any all not textureSize
texture textureProj textureLod textureOffset texelFetch texelFetchOffset textureProjOffset textureLodOffset textureProjLod
textureGrad dFdx dFdy fwidth fma ldexp frexp bitCount findLSB findMSB texture2D textureCube textureGather
packUnorm4x8 unpackUnorm4x8 packSnorm4x8 unpackSnorm4x8 bitfieldExtract bitfieldInsert bitfieldReverse
imageLoad imageStore imageSize barrier memoryBarrier""".split())
RESERVED = set("""attribute varying coherent volatile restrict readonly writeonly resource atomic_uint noperspective patch sample
subroutine common partition active asm class union enum typedef template this goto inline noinline volatile public static
extern external interface long short double half fixed unsigned superp input output hvec2 hvec3 hvec4 dvec2 dvec3 dvec4
fvec2 fvec3 fvec4 sampler3DRect filter sizeof cast namespace using buffer shared image1D image2D image3D imageCube precise""".split())
TYPE = r"(?:float|int|uint|bool|vec[234]|ivec[234]|uvec[234]|bvec[234]|mat[234](?:x[234])?|sampler\w+|void)"


def names(code):
    code = re.sub(r"//.*|/\*.*?\*/", "", code, flags=re.S if "/*" in code else 0)
    for line in re.split(r"[;{}]|\bfor\s*\(|\n(?=#)", code):
        for m in re.finditer(rf"\b{TYPE}\b\s+(\w+)((?:\s*\[[^\]]*\])?\s*(?:=[^=]|,|\(|\)|$).*)", line.strip(), re.S):
            yield m[1]
            depth, rest = 0, m[2]
            if rest.lstrip().startswith("("): continue
            for i, ch in enumerate(rest):             # float a = 1.0, b = 2.0
                depth += ch in "([" ; depth -= ch in ")]"
                if depth < 0: break
                if ch == "," and depth == 0:
                    n = re.match(r"\s*(\w+)", rest[i + 1:])
                    if n and not re.fullmatch(TYPE, n[1]): yield n[1]


bad = []
files = sorted(p for p in ROOT.iterdir() if p.suffix in (".frag", ".vert"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import styles
made = [(e["id"], styles.effect_code(e)) for e in styles.entries("effects.txt")] + [(e["id"], styles.transition_code(e)) for e in styles.entries("transitions.txt")]
for id, code in made:
    for n in set(names(code)):
        if n in BUILT_IN: bad.append(f"{id}: '{n}' is the name of a built-in function")
        if n in RESERVED or "__" in n or n.startswith("gl_"): bad.append(f"{id}: '{n}' is a reserved word")
for p in files:
    for n in set(names(p.read_text())):
        if n in BUILT_IN: bad.append(f"{p.name}: '{n}' is the name of a built-in function")
        if n in RESERVED or "__" in n or n.startswith("gl_"): bad.append(f"{p.name}: '{n}' is a reserved word")
glslang = os.environ.get("GLSLANG") or shutil.which("glslangValidator")
if not glslang: sys.exit("glslangValidator is missing")
def versions(p):
    """The file as the app compiles it: transitions once for every style."""
    code = p.read_text()
    if "= MODE;" in code: return [(f" mode {n}", code.replace("\n", f"\n#define MODE {n}\n", 1)) for n in range(6)]
    styles = [int(n) for n in re.findall(r"STYLE == (\d+)", code)]
    if not styles: return [("", code)]
    return [(f" style {n}", code.replace("\n", f"\n#define STYLE {n}\n", 1)) for n in range(max(styles) + 2 if '#else' in code.split('STYLE ==')[-1] else max(styles) + 1)]


for p in files:
    for name, code in versions(p):
        r = subprocess.run([glslang, "--stdin", "-S", p.suffix[1:]], input=code, capture_output=True, text=True)
        if r.returncode: bad.append(f"{p.name}{name}: {r.stdout.strip()}")
from concurrent.futures import ThreadPoolExecutor
styles.GL = glslang
with ThreadPoolExecutor(4) as pool: bad += [f"{id}: {r}" for (id, _), r in zip(made, pool.map(lambda m: styles.strict(m[1]), made)) if r]
if "--browser" in sys.argv:
    from playwright.sync_api import sync_playwright
    with sync_playwright() as pw:
        page = pw.chromium.launch(args=["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"]).new_page()
        for p in files:
            if "samplerExternalOES" in p.read_text(): continue    # only exists on Android
            for name, code in versions(p):
              log = page.evaluate("""([src, frag]) => { const g = document.createElement('canvas').getContext('webgl2');
                const s = g.createShader(frag ? g.FRAGMENT_SHADER : g.VERTEX_SHADER); g.shaderSource(s, src); g.compileShader(s);
                return g.getShaderParameter(s, g.COMPILE_STATUS) ? '' : g.getShaderInfoLog(s) }""", [code, p.suffix == ".frag"])
              if log: bad.append(f"{p.name}{name}: Chrome: {log}")
print("\n".join(bad) or f"{len(files)} shaders and {len(made)} styles are clean")
sys.exit(bool(bad))
