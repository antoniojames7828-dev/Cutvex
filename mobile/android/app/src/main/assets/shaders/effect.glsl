#version 300 es
precision highp float;
// Building blocks for the moving video effects. The effects themselves are data in effects.txt: each is a few lines that use these blocks.
// v is the place in the picture with (0, 0) in the middle; the shorter side runs from -0.5 to 0.5. y points up.
uniform sampler2D image, soft, who, words;   // the picture, a small blurred copy, where people are, drawn words
uniform float clock, dur, power, aspect, speed, size;
uniform vec3 tint;
uniform vec2 texel;
in vec2 uv;
out vec4 color;

const float TAU = 6.2831853;
float secs, opens, shuts;     // time with the chosen speed; 0 to 1 at the start, 1 to 0 at the end
vec2 v, unit;
float hash(vec2 p) { p = fract(p * vec2(0.1031, 0.1030)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x); }
float hash(float n) { return hash(vec2(n, n * 1.7 + 3.1)); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float cloud(vec2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 7.0) * 0.3 + noise(p * 4.3 + 3.0) * 0.15; }
vec4 at(vec2 u) { return texture(image, 1.0 - abs(1.0 - mod(u, 2.0))); }   // mirrored outside, so no edge shows
vec4 blurred(vec2 u) { return texture(soft, 1.0 - abs(1.0 - mod(u, 2.0))); }
float person(vec2 u) { return texture(who, clamp(u, 0.0, 1.0)).r; }
float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
vec2 square(vec2 u) { return (u - 0.5) * vec2(aspect, 1.0); }
vec2 back(vec2 p) { return p / vec2(aspect, 1.0) + 0.5; }
vec2 to(vec2 p) { return p / unit + 0.5; }
vec2 rot(vec2 p, float a) { float k = sin(a), m = cos(a); return vec2(p.x * m - p.y * k, p.x * k + p.y * m); }
vec4 cam(vec2 go, float zoom, float turn) { return at(to(rot(v - go, turn) / zoom)); }
vec4 split(vec2 u, vec2 d) { vec4 g = at(u); return vec4(at(u + d).r, g.g, at(u - d).b, g.a); }
vec4 disc(vec2 u, float r) {   // soft blur with 20 samples on a spiral
  vec4 s = vec4(0.0);
  for (int i = 0; i < 20; i++) { float k = float(i) + 0.5, a = k * 2.39996; s += at(u + vec2(cos(a) / aspect, sin(a)) * r * sqrt(k / 20.0)); }
  return s / 20.0;
}
vec4 smear(vec2 u, vec2 d) { vec4 s = vec4(0.0); for (int i = 0; i < 14; i++) s += at(u + d * (float(i) / 13.0 - 0.5)); return s / 14.0; }
float edges(vec2 u, float w) {
  vec2 e = vec2(w / aspect, w);
  float x = lum(at(u + vec2(e.x, 0)).rgb) - lum(at(u - vec2(e.x, 0)).rgb), y = lum(at(u + vec2(0, e.y)).rgb) - lum(at(u - vec2(0, e.y)).rgb);
  return length(vec2(x, y));
}
vec4 light(vec4 c, vec3 l) { return vec4(c.rgb + l * c.a * (1.0 - 0.45 * c.rgb), c.a); }
vec4 lay(vec4 c, vec3 l, float k) { return vec4(mix(c.rgb, l * c.a, clamp(k, 0.0, 1.0)), c.a); }
vec3 hue(float h) { return clamp(abs(fract(h + vec3(0.0, 0.667, 0.333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0); }
vec3 party(float n) { return hue(hash(n * 7.3 + 1.0)) * 0.75 + 0.25; }
float ease(float x) { x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x); }
float hit(float x) { return exp(-5.0 * fract(x)); }     // a beat that dies away
float bounceOut(float x) { x = clamp(x, 0.0, 1.0); return 1.0 - abs(cos(x * 8.6)) * exp(-5.0 * x) * step(x, 0.999); }
// Shapes give the distance to their edge, below zero inside.
float box(vec2 p, vec2 b) { vec2 d = abs(p) - b; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
float soften(float d, float w) { return smoothstep(w, -w, d); }
float star(vec2 p, float r, float n, float inner) {
  float a = atan(p.x, p.y), k = TAU / n, h = abs(mod(a + k * 0.5, k) - k * 0.5) / (k * 0.5);
  return length(p) - r * mix(1.0, inner, sqrt(h));
}
float heart(vec2 p) { p.y += 0.25; p.x = abs(p.x); p.y = p.y * 1.05 - sqrt(p.x) * 0.55 * smoothstep(0.0, 0.2, p.x + 0.12); return length(p - vec2(0.0, 0.12)) - 0.62; }
float flake(vec2 p, float r) {
  float a = atan(p.y, p.x), k = TAU / 6.0; a = abs(mod(a, k) - k * 0.5); vec2 q = length(p) * vec2(cos(k * 0.5 - a), sin(k * 0.5 - a));
  float d = box(q - vec2(r * 0.5, 0.0), vec2(r * 0.5, r * 0.06));
  d = min(d, box(rot(q - vec2(r * 0.5, 0.0), -0.9) - vec2(r * 0.17, 0.0), vec2(r * 0.17, r * 0.05)));
  return min(d, box(rot(q - vec2(r * 0.76, 0.0), -0.9) - vec2(r * 0.12, 0.0), vec2(r * 0.12, r * 0.05)));
}
float leaf(vec2 p, float r) { p.x = abs(p.x); return length(p + vec2(r * 0.75, 0.0)) - r * 1.25; }
float cross2(vec2 p, float r) { return min(box(p, vec2(r * 0.13, r)), box(p - vec2(0.0, r * 0.35), vec2(r * 0.6, r * 0.13))); }
float wing(vec2 p, float r) { return min(length((p - vec2(0.55, 0.35) * r) * vec2(1.0, 1.25)) - 0.55 * r, length(p - vec2(0.4, -0.4) * r) - 0.38 * r); }
float bird(vec2 p, float flap) {   // a dove seen from the side, about 1 wide; flap runs from -1 (wings down) to 1 (up)
  float d = length(rot(p, 0.12) * vec2(1.0, 2.9)) - 0.30;
  d = min(d, length(p - vec2(0.29, 0.085)) - 0.085);
  d = min(d, max(abs(p.y - 0.075) * 2.2 + p.x - 0.46, 0.30 - p.x));                                // beak
  vec2 t = rot(p - vec2(-0.26, 0.01), -0.20); d = min(d, max(abs(t.y) + t.x * 0.42 - 0.035, max(t.x, -t.x - 0.26)));   // tail
  for (int i = 0; i < 2; i++) {                                                                     // the near and the far wing
    vec2 q = p - vec2(0.10 - 0.09 * float(i), 0.03); float h = 0.20 + 0.36 * abs(flap); q.y *= flap < 0.0 ? -1.0 : 1.0; q.x += q.y * (0.55 + 0.25 * float(i)); q.y /= h;
    float w = max(abs(q.x + 0.05) - 0.17 * (1.0 - 0.75 * q.y * q.y) - 0.02 * sin(q.y * 21.0), max(q.y - 1.0, -q.y)); d = min(d, w * 0.8);
  }
  return d;
}
// Many small things that fall (or rise, with a negative way): MANY(layers, how many across, way down, sway) { ... } }
// Inside: p is the place within one thing (about -0.5 to 0.5), id its number, r and w two random values, k the layer.
#define MANY(n, across, fall, sway) for (int i = 0; i < n; i++) { float k = float(i), z = (across) * (1.0 + k * 0.45) / size; \
  vec2 g = v * z + vec2(k * 3.7, secs * (fall) * z * (0.75 + 0.2 * k)); float column = floor(g.x); g.y += hash(vec2(column, k)) * 9.0; \
  vec2 id = floor(g); float r = hash(id + k * 17.0), w = hash(id.yx + k * 31.0 + 5.0); vec2 p = fract(g) - 0.5; \
  p += vec2(sin(secs * (1.0 + r) + w * TAU) * (sway), 0.0) + (vec2(r, w) - 0.5) * 0.45;
// Things that stay where they are and twinkle.
#define SPOTS(n, across) for (int i = 0; i < n; i++) { float k = float(i), z = (across) * (1.0 + k * 0.6) / size; vec2 g = v * z + k * 5.3, id = floor(g); \
  float r = hash(id + k * 17.0), w = hash(id.yx + k * 31.0 + 5.0); vec2 p = fract(g) - 0.5 + (vec2(r, w) - 0.5) * 0.6;

