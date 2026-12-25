#version 300 es
precision highp float;
// Enlarges small videos and photos. Along an edge the picture is smoothed, across it it stays sharp, so lines do not become stairs.
uniform sampler2D image;
uniform vec2 size;             // of the picture that is enlarged
uniform float detail;          // extra crispness, 0 to 1
in vec2 uv;
out vec4 color;
const vec3 LUMA = vec3(0.299, 0.587, 0.114);

float wave(float x) {          // Lanczos with two lobes
  x = abs(x);
  if (x < 1e-4) return 1.0;
  if (x >= 2.0) return 0.0;
  float a = 3.14159265 * x;
  return 2.0 * sin(a) * sin(a * 0.5) / (a * a);
}

void main() {
  vec2 at = uv * size - 0.5, base = floor(at), f = at - base;
  ivec2 b = ivec2(base), last = ivec2(size) - 1;
  vec4 c[16]; float y[16];
  for (int i = 0; i < 16; i++) { c[i] = texelFetch(image, clamp(b + ivec2(i % 4 - 1, i / 4 - 1), ivec2(0), last), 0); y[i] = dot(c[i].rgb, LUMA); }
  // The direction of the edge here, mixed from the four pixels around the point.
  vec2 g = vec2(0.0); float strength = 0.0;
  for (int k = 0; k < 4; k++) {
    int n = 5 + k % 2 + (k / 2) * 4;
    float w = (k % 2 == 0 ? 1.0 - f.x : f.x) * (k / 2 == 0 ? 1.0 - f.y : f.y);
    vec2 e = vec2(y[n + 1] - y[n - 1], y[n + 4] - y[n - 4]);
    if (dot(e, g) < 0.0) e = -e;
    g += e * w; strength += length(e) * w;
  }
  float len = length(g), edge = smoothstep(0.03, 0.22, len) * smoothstep(0.55, 0.95, len / max(strength, 1e-4));
  vec2 n = len > 1e-4 ? g / len : vec2(1.0, 0.0);
  vec4 sum = vec4(0.0); float total = 0.0;
  for (int i = 0; i < 16; i++) {
    vec2 d = vec2(float(i % 4 - 1), float(i / 4 - 1)) - f;
    float w = mix(wave(d.x) * wave(d.y), wave(dot(d, n)) * exp(-1.1 * pow(dot(d, vec2(-n.y, n.x)), 2.0)), edge);
    sum += c[i] * w; total += w;
  }
  vec4 lo = min(min(c[5], c[6]), min(c[9], c[10])), hi = max(max(c[5], c[6]), max(c[9], c[10]));
  vec4 r = sum / max(total, 1e-3), room = (hi - lo) * (0.06 + 0.30 * detail);
  r = clamp(r, lo - room, hi + room);
  vec4 soft = (c[5] + c[6] + c[9] + c[10]) * 0.25;
  r += clamp((r - soft) * detail * 0.55, vec4(-0.10), vec4(0.10));
  color = vec4(clamp(r.rgb, 0.0, 1.0), clamp(r.a, 0.0, 1.0));
}
