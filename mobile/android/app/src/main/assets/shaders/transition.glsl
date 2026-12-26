#version 300 es
precision highp float;
// Building blocks for the transitions, which are data in transitions.txt. p runs from 0 (picture A) to 1 (picture B).
uniform sampler2D a, b;
uniform float p, aspect, power;   // power: 0 is a soft mix, 1 the full style
in vec2 uv;
out vec4 color;

const float PI = 3.14159265;
vec2 v, unit;
float ease(float x) { x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x); }
float hash(vec2 q) { return fract(sin(dot(q, vec2(12.9898, 78.233))) * 43758.5453); }
float hash(float n) { return hash(vec2(n, n * 1.7 + 3.1)); }
float noise(vec2 q) { vec2 i = floor(q), f = fract(q); f = f * f * (3.0 - 2.0 * f); return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y); }
float cloud(vec2 q) { return noise(q) * 0.55 + noise(q * 2.1 + 7.0) * 0.3 + noise(q * 4.3 + 3.0) * 0.15; }
vec2 mirror(vec2 u) { return 1.0 - abs(1.0 - mod(u, 2.0)); }
vec4 A(vec2 u) { return texture(a, mirror(u)); }
vec4 B(vec2 u) { return texture(b, mirror(u)); }
vec4 pick(vec2 u) { return p < 0.5 ? A(u) : B(u); }
vec2 rot(vec2 q, float r) { float k = sin(r), m = cos(r); return vec2(q.x * m - q.y * k, q.x * k + q.y * m); }
vec2 to(vec2 q) { return q / unit + 0.5; }
vec2 turn(vec2 u, float r) {
  vec2 c = (u - 0.5) * vec2(aspect, 1.0);
  c = mat2(cos(r), sin(r), -sin(r), cos(r)) * c;
  return c / vec2(aspect, 1.0) + 0.5;
}
vec4 smear(vec2 dir) { vec4 s = vec4(0.0); for (int i = 0; i < 16; i++) s += pick(uv + dir * (float(i) / 15.0 - 0.5)); return s / 16.0; }
vec4 smearAt(vec2 u, vec2 dir) { vec4 s = vec4(0.0); for (int i = 0; i < 12; i++) s += pick(u + dir * (float(i) / 11.0 - 0.5)); return s / 12.0; }
bool inside(vec2 u) { return u.x > 0.0 && u.x < 1.0 && u.y > 0.0 && u.y < 1.0; }
float soften(float d, float w) { return smoothstep(w, -w, d); }
float box(vec2 q, vec2 h) { vec2 d = abs(q) - h; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
vec3 hue(float h) { return clamp(abs(fract(h + vec3(0.0, 0.667, 0.333)) * 6.0 - 3.0) - 1.0, 0.0, 1.0); }
vec3 party(float n) { return hue(hash(n * 7.3 + 1.0)) * 0.75 + 0.25; }
float heart(vec2 q) { q.y += 0.25; q.x = abs(q.x); q.y = q.y * 1.05 - sqrt(q.x) * 0.55 * smoothstep(0.0, 0.2, q.x + 0.12); return length(q - vec2(0.0, 0.12)) - 0.62; }
float star(vec2 q, float r) { float t = atan(q.x, q.y), k = PI * 0.4, h = abs(mod(t + k * 0.5, k) - k * 0.5) / (k * 0.5); return length(q) - r * mix(1.0, 0.45, sqrt(h)); }
// Small things that rush over the picture, thickest in the middle of the change.
#define FALLING(n, across, way) for (int i = 0; i < n; i++) { float k = float(i), z = (across) * (1.0 + k * 0.45); vec2 g = v * z + vec2(k * 3.7, p * (way) * z); \
  float column = floor(g.x); g.y += hash(vec2(column, k)) * 9.0; vec2 id = floor(g); float r = hash(id + k * 17.0), w = hash(id.yx + k * 31.0 + 5.0); vec2 q = fract(g) - 0.5 + (vec2(r, w) - 0.5) * 0.45;

