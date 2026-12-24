#version 300 es
precision highp float;
// Mixes the outgoing picture A into the incoming picture B. p runs from 0 to 1.
uniform sampler2D a, b;
uniform float p, aspect;
uniform int type;
in vec2 uv;
out vec4 color;

const float PI = 3.14159265;
float ease(float x) { return x * x * (3.0 - 2.0 * x); }
float hash(vec2 v) { return fract(sin(dot(v, vec2(12.9898, 78.233))) * 43758.5453); }
vec2 mirror(vec2 u) { return 1.0 - abs(1.0 - mod(u, 2.0)); }
vec4 A(vec2 u) { return texture(a, mirror(u)); }
vec4 B(vec2 u) { return texture(b, mirror(u)); }
vec4 pick(vec2 u) { return p < 0.5 ? A(u) : B(u); }
vec2 turn(vec2 u, float r) {
  vec2 c = (u - 0.5) * vec2(aspect, 1.0);
  c = mat2(cos(r), sin(r), -sin(r), cos(r)) * c;
  return c / vec2(aspect, 1.0) + 0.5;
}
vec4 smear(vec2 dir) {
  vec4 s = vec4(0.0);
  for (int i = 0; i < 16; i++) s += pick(uv + dir * (float(i) / 15.0 - 0.5));
  return s / 16.0;
}

void main() {
  float e = ease(p), peak = 1.0 - abs(2.0 * p - 1.0), hill = ease(peak);
  if (type == 0) color = mix(A(uv), B(uv), p);                                   // dissolve
  else if (type == 1) color = vec4(pick(uv).rgb * (1.0 - hill), 1.0);            // fadeBlack
  else if (type == 2) color = vec4(mix(pick(uv).rgb, vec3(1.0), hill), 1.0);     // fadeWhite
  else if (type == 3) color = uv.x > 1.0 - e ? B(vec2(uv.x - 1.0 + e, uv.y)) : A(uv); // slide
  else if (type == 4) color = uv.x > 1.0 - e ? B(vec2(uv.x - 1.0 + e, uv.y)) : A(vec2(uv.x + e, uv.y)); // push
  else if (type == 5) color = mix(B(uv), A(uv), smoothstep(e * 1.1 - 0.1, e * 1.1, uv.x)); // wipe
  else if (type == 6) {                                                          // whipPan
    vec4 s = vec4(0.0);
    for (int i = 0; i < 24; i++) {
      float x = uv.x + e * 3.0 + hill * 0.55 * (float(i) / 23.0 - 0.5);
      s += x < 1.5 ? A(vec2(x, uv.y)) : B(vec2(x + 1.0, uv.y));
    }
    color = s / 24.0;
  } else if (type == 7) {                                                        // zoom
    float z = p < 0.5 ? 1.0 / (1.0 + 2.5 * ease(p * 2.0)) : 1.0 + 0.6 * ease((1.0 - p) * 2.0);
    vec4 s = vec4(0.0);
    for (int i = 0; i < 16; i++) s += pick((uv - 0.5) * z * (1.0 - 0.22 * hill * float(i) / 15.0) + 0.5);
    color = mix(s / 16.0, B(uv), smoothstep(0.42, 0.58, p) * p);
  } else if (type == 8) {                                                        // spin
    float r = p < 0.5 ? ease(p * 2.0) * PI * 0.5 : (ease(p * 2.0 - 1.0) - 1.0) * PI * 0.5;
    vec4 s = vec4(0.0);
    for (int i = 0; i < 16; i++) s += pick(turn(uv, r + 0.45 * hill * (float(i) / 15.0 - 0.5)));
    color = s / 16.0;
  } else if (type == 9) {                                                        // shake
    float k = floor(p * 14.0);
    vec2 o = (vec2(hash(vec2(k, 1.0)), hash(vec2(k, 2.0))) - 0.5) * 0.16 * hill;
    vec2 u = (uv - 0.5) * (1.0 - 0.12 * hill) + 0.5 + o;
    color = mix(pick(u), pick(u + o * 0.5), 0.5);
  } else if (type == 10) {                                                       // glitch
    float k = floor(p * 18.0), row = floor(uv.y * 24.0);
    float on = step(1.0 - 0.75 * hill, hash(vec2(row, k)));
    float dx = (hash(vec2(k, row)) - 0.5) * 0.35 * on * hill;
    vec2 u = uv + vec2(dx, 0.0);
    float s = 0.03 * hill;
    bool swap = hash(vec2(row * 0.7, k + 3.0)) < smoothstep(0.2, 0.8, p);
    vec4 c0 = swap ? B(u) : A(u), c1 = swap ? B(u + vec2(s, 0.0)) : A(u + vec2(s, 0.0)), c2 = swap ? B(u - vec2(s, 0.0)) : A(u - vec2(s, 0.0));
    color = vec4(c1.r, c0.g, c2.b, 1.0) + (hash(uv + k) - 0.5) * 0.18 * hill;
  } else if (type == 11) {                                                       // rgbSplit
    float s = 0.12 * hill;
    vec4 l = mix(A(uv + vec2(s, 0.0)), B(uv + vec2(s, 0.0)), e), m = mix(A(uv), B(uv), e), r = mix(A(uv - vec2(s, 0.0)), B(uv - vec2(s, 0.0)), e);
    color = vec4(l.r, m.g, r.b, 1.0);
  } else if (type == 12) {                                                       // lightLeak
    vec2 q = (uv - vec2(mix(-0.4, 1.4, p), 0.6)) * vec2(aspect, 1.0);
    float glow = exp(-dot(q, q) * 2.2) * 1.6 + exp(-abs(q.x + q.y * 0.5) * 3.5) * 0.7;
    vec3 leak = mix(vec3(1.0, 0.35, 0.08), vec3(1.0, 0.85, 0.5), clamp(glow, 0.0, 1.0)) * glow * hill;
    vec3 c = mix(A(uv), B(uv), smoothstep(0.35, 0.65, p)).rgb;
    color = vec4(1.0 - (1.0 - c) * (1.0 - clamp(leak, 0.0, 1.0)), 1.0);
  } else if (type == 14) {                                                       // wipeUp
    color = mix(A(uv), B(uv), 1.0 - smoothstep(e * 1.1 - 0.1, e * 1.1, uv.y));
  } else if (type == 15) {                                                       // diagonal
    float d = (uv.x + 1.0 - uv.y) * 0.5;
    color = mix(A(uv), B(uv), 1.0 - smoothstep(e * 1.1 - 0.1, e * 1.1, d));
  } else if (type == 16) {                                                       // blinds
    float x = fract(uv.x * 7.0);
    color = mix(A(uv), B(uv), 1.0 - smoothstep(e * 1.15 - 0.15, e * 1.15, x));
  } else if (type == 17) {                                                       // iris
    float r = length((uv - 0.5) * vec2(aspect, 1.0)), full = length(vec2(aspect, 1.0)) * 0.5;
    float reach = e * full * 1.08;
    vec3 c = mix(B(uv), A(uv), smoothstep(reach - 0.012, reach, r)).rgb;
    color = vec4(mix(c, vec3(1.0), (1.0 - smoothstep(0.0, 0.012, abs(r - reach))) * hill), 1.0);
  } else if (type == 18) {                                                       // clock
    vec2 q = (uv - 0.5) * vec2(aspect, 1.0);
    float t = atan(q.x, q.y) / (2.0 * PI);
    color = mix(A(uv), B(uv), 1.0 - smoothstep(e * 1.03 - 0.02, e * 1.03, fract(t)));
  } else if (type == 19) {                                                       // doors
    float side = uv.x < 0.5 ? -1.0 : 1.0, gap = e * 0.5;
    if (abs(uv.x - 0.5) < gap) {
      vec2 u = (uv - 0.5) * (1.15 - 0.15 * e) + 0.5;
      color = vec4(B(u).rgb * (0.45 + 0.55 * e), 1.0);
    } else color = A(vec2(uv.x - side * gap, uv.y));
  } else if (type == 20) {                                                       // drop
    float t = clamp(p * 1.15, 0.0, 1.0), y;                                      // falls and bounces once
    y = t < 0.6 ? 1.0 - (t / 0.6) * (t / 0.6) : 0.35 * (1.0 - pow(abs(t - 0.8) / 0.2, 2.0)) * 0.4;
    color = uv.y > y ? B(vec2(uv.x, uv.y - y)) : vec4(A(uv).rgb * (0.55 + 0.45 * y), 1.0);
  } else if (type == 21) {                                                       // squeeze
    color = uv.x < 1.0 - e ? A(vec2(uv.x / max(1.0 - e, 0.001), uv.y)) : B(vec2((uv.x - 1.0 + e) / max(e, 0.001), uv.y));
  } else if (type == 22) {                                                       // pixelate
    float n = mix(160.0, 9.0, hill);
    vec2 grid = vec2(n * aspect, n);
    vec2 u = peak < 0.02 ? uv : (floor(uv * grid) + 0.5) / grid;
    color = mix(A(u), B(u), smoothstep(0.35, 0.65, p));
  } else if (type == 23) {                                                       // tiles
    vec2 grid = vec2(max(3.0, floor(6.0 * aspect + 0.5)), 6.0), cell = floor(uv * grid), q = fract(uv * grid) - 0.5;
    float k = clamp(p * 2.0 - hash(cell + 3.0), 0.0, 1.0);
    color = max(abs(q.x), abs(q.y)) < 0.5 * ease(k) + (k >= 1.0 ? 0.1 : 0.0) ? B(uv) : A(uv);
  } else if (type == 24) {                                                       // ripple
    vec2 q = (uv - 0.5) * vec2(aspect, 1.0);
    float r = length(q);
    vec2 u = uv + q / max(r, 0.001) * sin(r * 34.0 - p * 22.0) * 0.035 * hill;
    color = mix(A(u), B(u), smoothstep(0.25, 0.75, p));
  } else if (type == 25) {                                                       // swirl
    float r = length((uv - 0.5) * vec2(aspect, 1.0)), k = max(0.0, 1.0 - r / 0.85);
    vec2 u = turn(uv, k * k * 7.0 * hill);
    color = mix(A(u), B(u), smoothstep(0.35, 0.65, p));
  } else if (type == 26) {                                                       // burn
    vec2 g = uv * vec2(aspect, 1.0) * 5.0, i = floor(g), f = fract(g);
    f = f * f * (3.0 - 2.0 * f);
    float n = mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + 1.0), f.x), f.y);
    float k = e * 1.3 - 0.15 - (n * 0.75 + uv.x * 0.25);
    vec3 c = k > 0.0 ? B(uv).rgb : A(uv).rgb * (1.0 - 0.85 * smoothstep(-0.2, -0.03, k));
    float rim = 1.0 - smoothstep(0.0, 0.07, abs(k));
    color = vec4(p <= 0.0 ? A(uv).rgb : p >= 1.0 ? B(uv).rgb : c + vec3(1.0, 0.42, 0.08) * rim * hill, 1.0);
  } else if (type == 27) {                                                       // flash
    float k = pow(peak, 3.0), z = 1.0 - 0.12 * hill;
    vec2 u = (uv - 0.5) * z + 0.5;
    color = vec4(pick(u).rgb * (1.0 + 2.5 * k) + k * 0.8, 1.0);
  } else {                                                                       // blur
    vec4 s = vec4(0.0);
    for (int i = 0; i < 40; i++) {
      float f = float(i) + 0.5, r = sqrt(f / 40.0) * 0.07 * hill, t = f * 2.39996;
      vec2 u = uv + r * vec2(cos(t) / aspect, sin(t));
      s += mix(A(u), B(u), smoothstep(0.3, 0.7, p));
    }
    color = s / 40.0;
  }
  color = vec4(clamp(color.rgb, 0.0, 1.0), 1.0);
}
