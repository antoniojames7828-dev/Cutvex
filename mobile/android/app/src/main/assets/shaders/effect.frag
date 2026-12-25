#version 300 es
precision highp float;
// Moving video effects for one picture. Every style is compiled on its own: the app sets STYLE to its number in Compositor.EFFECTS.
#ifndef STYLE
#define STYLE 0
#endif
uniform sampler2D image;
uniform float secs, power, aspect;   // time, strength from 0 to 1, width divided by height
uniform vec2 texel;
in vec2 uv;
out vec4 color;

const float TAU = 6.2831853;
float hash(vec2 v) { v = fract(v * vec2(0.1031, 0.1030)); v += dot(v, v.yx + 33.33); return fract((v.x + v.y) * v.x); }
float noise(vec2 v) {
  vec2 i = floor(v), f = fract(v); f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float cloud(vec2 v) { return noise(v) * 0.55 + noise(v * 2.1 + 7.0) * 0.3 + noise(v * 4.3 + 3.0) * 0.15; }
vec4 at(vec2 u) { return texture(image, 1.0 - abs(1.0 - mod(u, 2.0))); }   // mirrored outside, so no edge shows
float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
vec2 square(vec2 u) { return (u - 0.5) * vec2(aspect, 1.0); }
vec2 back(vec2 v) { return v / vec2(aspect, 1.0) + 0.5; }
vec4 split(vec2 u, vec2 d) { vec4 g = at(u); return vec4(at(u + d).r, g.g, at(u - d).b, g.a); }
vec4 disc(vec2 u, float r) {   // soft blur with 20 samples on a spiral
  vec4 s = vec4(0.0);
  for (int i = 0; i < 20; i++) { float k = float(i) + 0.5, a = k * 2.39996; s += at(u + vec2(cos(a) / aspect, sin(a)) * r * sqrt(k / 20.0)); }
  return s / 20.0;
}
float edges(vec2 u, float w) {
  vec2 e = vec2(w / aspect, w);
  float x = lum(at(u + vec2(e.x, 0)).rgb) - lum(at(u - vec2(e.x, 0)).rgb), y = lum(at(u + vec2(0, e.y)).rgb) - lum(at(u - vec2(0, e.y)).rgb);
  return length(vec2(x, y));
}
vec4 light(vec4 c, vec3 l) { return vec4(c.rgb + l * c.a * (1.0 - 0.45 * c.rgb), c.a); }

void main() {
  vec4 c = at(uv), o = c;
  float beat = floor(secs * 12.0), tick = floor(secs * 24.0);
#if STYLE == 0          // vhs
  float wob = (noise(vec2(uv.y * 40.0, secs * 7.0)) - 0.5) * 0.012 + (step(0.985, noise(vec2(uv.y * 6.0 - secs * 1.4, 2.0)))) * 0.04;
  vec2 u = uv + vec2(wob * power, 0.0);
  o = split(u, vec2(0.006, 0.0) * power);
  o.rgb = mix(o.rgb, mix(vec3(lum(o.rgb)), o.rgb, 0.8) * vec3(1.05, 1.0, 0.95) + (hash(uv * 900.0 + tick) - 0.5) * 0.12, power);
  o.rgb *= 1.0 - 0.18 * power * step(0.5, fract(uv.y * 240.0));
#elif STYLE == 1        // oldFilm
  float l = lum(c.rgb), jump = (hash(vec2(beat, 1.0)) - 0.5) * 0.008;
  l = lum(at(uv + vec2(0.0, jump * power)).rgb) * (0.92 + 0.12 * hash(vec2(beat, 5.0)));
  float line = smoothstep(0.0012, 0.0, abs(uv.x - hash(vec2(floor(secs * 6.0), 3.0)))) * step(0.5, hash(vec2(floor(secs * 6.0), 9.0)));
  float dust = smoothstep(0.012, 0.004, length(square(uv) - (vec2(hash(vec2(beat, 11.0)), hash(vec2(beat, 13.0))) - 0.5)));
  vec3 f = l * vec3(1.05, 0.9, 0.68) + (hash(uv * 700.0 + beat) - 0.5) * 0.14 + line * 0.35 - dust * 0.6;
  f *= smoothstep(1.05, 0.35, length(uv - 0.5) * 1.25);
  o.rgb = mix(c.rgb, f * c.a, power);
#elif STYLE == 2        // oldTv
  vec2 v = uv - 0.5; vec2 u = v * (1.0 + dot(v, v) * 0.28 * power) + 0.5;
  o = split(u, vec2(0.0025 * power, 0.0));
  float row = 0.5 + 0.5 * sin(u.y * 900.0), roll = smoothstep(0.0, 0.25, fract(u.y + secs * 0.12)) * 0.12;
  o.rgb *= mix(1.0, 0.72 + 0.4 * row, power * 0.8) * (1.0 + roll * power);
  o *= mix(1.0, smoothstep(0.0, 0.012, min(min(u.x, 1.0 - u.x), min(u.y, 1.0 - u.y))), step(0.05, power));
#elif STYLE == 3        // newsprint
  float n = mix(150.0, 60.0, power); vec2 g = square(uv) * n, r = mat2(0.7071, 0.7071, -0.7071, 0.7071) * g;
  float d = length(fract(r) - 0.5), l = lum(at(back(g / n)).rgb), dot1 = smoothstep(0.08, -0.08, d - sqrt(1.0 - clamp(l, 0.0, 1.0)) * 0.68);
  o.rgb = mix(c.rgb, mix(vec3(0.96, 0.94, 0.88), vec3(0.09, 0.09, 0.12), dot1) * c.a, clamp(power * 1.6, 0.0, 1.0));
#elif STYLE == 4        // pixels
  float n = mix(110.0, 20.0, power); o = at(back((floor(square(uv) * n) + 0.5) / n));
#elif STYLE == 5        // glitch
  float burst = step(0.45, noise(vec2(secs * 3.0, 4.0))), row = floor(uv.y * 14.0 + hash(vec2(beat, 2.0)) * 5.0);
  float push = (hash(vec2(row, beat)) - 0.5) * step(0.62, hash(vec2(row + 31.0, beat))) * 0.28 * power * burst;
  o = split(uv + vec2(push, 0.0), vec2(0.012 * power * (0.35 + burst), 0.0));
  o.rgb += step(0.985, hash(vec2(floor(uv.y * 60.0), beat))) * 0.25 * power * burst * o.a;
#elif STYLE == 6        // colourSplit
  float a = secs * 1.7; o = split(uv, vec2(cos(a) / aspect, sin(a)) * 0.022 * power * (0.7 + 0.3 * sin(secs * 5.0)));
#elif STYLE == 7        // slices
  float n = 9.0, row = floor(uv.y * n); o = at(uv + vec2(sin(secs * 2.4 + row * 1.9) * 0.13 * power, 0.0));
#elif STYLE == 8        // badSignal
  float n = hash(floor(uv * vec2(aspect, 1.0) * 220.0) + tick), bar = smoothstep(0.35, 0.8, noise(vec2(uv.y * 5.0 - secs * 2.0, floor(secs * 5.0))));
  o = split(uv + vec2((noise(vec2(uv.y * 90.0, secs * 20.0)) - 0.5) * 0.05 * bar * power, 0.0), vec2(0.004 * power, 0.0));
  o.rgb = mix(o.rgb, vec3(n) * o.a, power * (0.14 + 0.62 * bar));
#elif STYLE == 9        // glow
  vec4 b = disc(uv, 0.035 + 0.02 * power); vec3 h = max(b.rgb - 0.35, 0.0) * 1.7;
  o.rgb = mix(c.rgb, 1.0 - (1.0 - clamp(c.rgb, 0.0, 1.0)) * (1.0 - clamp(h + b.rgb * 0.25, 0.0, 1.0)), power);
  o.rgb = min(o.rgb, vec3(1.0)) ; o.a = c.a; o.rgb = min(o.rgb, vec3(max(o.a, 0.0)));
#elif STYLE == 10       // sunRays
  vec2 sun = vec2(0.2 + 0.05 * sin(secs * 0.5), 0.92); vec3 s = vec3(0.0); vec2 d = (uv - sun) / 22.0, u = uv; float w = 1.0;
  for (int i = 0; i < 22; i++) { u -= d; vec3 q = at(u).rgb; s += q * smoothstep(0.45, 0.95, lum(q)) * w; w *= 0.93; }
  float fan = 0.6 + 0.4 * noise(vec2(atan(uv.y - sun.y, uv.x - sun.x) * 9.0, secs * 0.5));
  o = light(c, (s / 9.0 * vec3(1.0, 0.86, 0.62) + 0.42 * fan * exp(-2.2 * length(square(uv) - square(sun))) * vec3(1.0, 0.8, 0.5)) * power);
#elif STYLE == 11       // lightLeak
  float n = cloud(vec2(uv.x * 1.4 - secs * 0.35, uv.y * 1.1 + secs * 0.2)), e = smoothstep(0.35, 0.95, n + 0.45 * abs(uv.x - 0.5));
  o = light(c, mix(vec3(1.0, 0.25, 0.1), vec3(1.0, 0.75, 0.3), n) * e * 0.95 * power);
#elif STYLE == 12       // neon
  float e = smoothstep(0.06, 0.4, edges(uv, 0.004)), g = smoothstep(0.03, 0.35, edges(uv, 0.012));
  vec3 t = 0.5 + 0.5 * cos(TAU * (uv.x * 0.6 + uv.y * 0.4 + secs * 0.18 + vec3(0.0, 0.33, 0.67)));
  o.rgb = mix(c.rgb, (c.rgb * 0.22 + (t * 1.25 + 0.15) * (e + g * 0.45)) * c.a, power);
#elif STYLE == 13       // bokeh
  vec3 s = vec3(0.0);
  for (int i = 0; i < 16; i++) {
    float k = float(i); vec2 q = vec2(hash(vec2(k, 1.0)), fract(hash(vec2(k, 2.0)) + secs * (0.02 + 0.03 * hash(vec2(k, 3.0)))));
    float r = 0.03 + 0.06 * hash(vec2(k, 4.0)), d = length(square(uv) - square(q * vec2(1.0, 1.2) - vec2(0.0, 0.1)));
    s += (smoothstep(r, r * 0.86, d) * 0.55 + smoothstep(r * 0.14, 0.0, abs(d - r * 0.92)) * 0.4) * (0.5 + 0.5 * sin(secs * 1.3 + k)) * (0.5 + 0.5 * cos(TAU * (hash(vec2(k, 5.0)) * 0.35 + vec3(0.0, 0.1, 0.25))));
  }
  o = light(c, s * 0.75 * power);
#elif STYLE == 14       // strobe
  float f = pow(max(0.0, 1.0 - fract(secs * 2.0) * 2.4), 2.0); o.rgb = mix(c.rgb, vec3(c.a), f * power * 0.85);
#elif STYLE == 15       // sparkle
  vec3 s = vec3(0.0);
  for (int i = 0; i < 18; i++) {
    float k = float(i), life = fract(secs * 0.7 + hash(vec2(k, 8.0))), turn = floor(secs * 0.7 + hash(vec2(k, 8.0)));
    vec2 d = square(uv) - square(vec2(hash(vec2(k, turn + 1.0)), hash(vec2(k + 50.0, turn + 1.0)))); float z = sin(life * 3.14159) * (0.5 + hash(vec2(k, 6.0)));
    s += z * (0.0045 / (abs(d.x) + 0.0025) * exp(-abs(d.y) * 60.0 - abs(d.x) * 16.0) + 0.0045 / (abs(d.y) + 0.0025) * exp(-abs(d.x) * 60.0 - abs(d.y) * 16.0));
  }
  o = light(c, min(s, 1.6) * vec3(1.0, 0.95, 0.8) * power);
#elif STYLE == 16       // softBlur
  o = disc(uv, 0.05 * power);
#elif STYLE == 17       // speedBlur
  vec4 s = vec4(0.0); vec2 v = uv - 0.5;
  for (int i = 0; i < 18; i++) s += at(0.5 + v * (1.0 - 0.32 * power * smoothstep(0.05, 0.7, length(v)) * (float(i) + hash(uv * 500.0)) / 18.0));
  o = s / 18.0;
#elif STYLE == 18       // miniature
  float d = smoothstep(0.1, 0.42, abs(uv.y - 0.45)); o = disc(uv, 0.035 * d * power);
  o.rgb = mix(o.rgb, clamp((mix(vec3(lum(o.rgb)), o.rgb, 1.35) - 0.5) * 1.08 + 0.52, 0.0, 1.0) * o.a, power);
#elif STYLE == 19       // focus
  float d = smoothstep(0.2, 0.6, length(square(uv) / vec2(min(aspect, 1.0), 1.0))); o = disc(uv, 0.05 * d * power); o.rgb *= 1.0 - 0.45 * d * power;
#elif STYLE == 20       // shake
  vec2 s = vec2(noise(vec2(secs * 11.0, 1.0)), noise(vec2(secs * 11.0, 7.0))) - 0.5; float r = (noise(vec2(secs * 9.0, 3.0)) - 0.5) * 0.09 * power;
  o = at(back(mat2(cos(r), sin(r), -sin(r), cos(r)) * square(uv) * (1.0 - 0.1 * power)) + s * 0.09 * power);
#elif STYLE == 21       // heartbeat
  float t = fract(secs * 1.1), z = exp(-t * 7.0) + 0.7 * exp(-fract(t - 0.22) * 9.0) * step(0.22, t);
  vec2 u = (uv - 0.5) * (1.0 - 0.16 * z * power) + 0.5; o = split(u, (uv - 0.5) * 0.035 * z * power);
#elif STYLE == 22       // water
  o = at(uv + vec2(sin(uv.y * 24.0 + secs * 3.0) + sin(uv.y * 11.0 - secs * 2.1), cos(uv.x * 20.0 + secs * 2.6)) * 0.011 * power);
#elif STYLE == 23       // swing
  float r = sin(secs * 2.2) * 0.13 * power; o = at(back(mat2(cos(r), sin(r), -sin(r), cos(r)) * square(uv) * (1.0 - 0.2 * power)));
#elif STYLE == 24       // mirror
  float x = uv.x < 0.5 ? uv.x : 1.0 - uv.x; o = mix(c, at(vec2(x, uv.y)), smoothstep(0.0, 0.3, power));
#elif STYLE == 25       // kaleidoscope
  vec2 v = square(uv); float a = atan(v.y, v.x) + secs * 0.25, n = TAU / 6.0; a = abs(mod(a, n) - n * 0.5);
  o = mix(c, at(back(vec2(cos(a), sin(a)) * length(v) * 0.9)), smoothstep(0.0, 0.4, power));
#elif STYLE == 26       // fourScreens
  vec2 u = fract(uv * 2.0); vec4 q = at(u); vec2 id = floor(uv * 2.0);
  vec3 t = id.x + id.y == 1.0 ? vec3(1.0) : (id.x > 0.5 ? vec3(1.05, 0.88, 1.12) : vec3(0.88, 1.03, 1.12));
  o = mix(c, vec4(q.rgb * t, q.a), smoothstep(0.0, 0.4, power));
#elif STYLE == 27       // threeStrips
  float y = uv.y * 3.0, m = fract(y); vec4 q = at(vec2(uv.x, 0.333 + m * 0.334));
  if (floor(y) != 1.0) q.rgb = vec3(lum(q.rgb));
  o = mix(c, q * smoothstep(0.0, 0.015, min(m, 1.0 - m)), smoothstep(0.0, 0.4, power));
#elif STYLE == 28       // fisheye
  vec2 v = square(uv); float r = length(v) / 0.62; o = at(back(v * mix(1.0, 0.45 + 0.55 * r * r, power * step(r, 1.0))));
#elif STYLE == 29       // ghosts
  o = c * 0.52; for (int i = 1; i < 5; i++) { float k = float(i); o += at((uv - 0.5) * (1.0 - 0.07 * k * power * (1.0 + 0.25 * sin(secs * 2.0))) + 0.5) * (0.12); }
#elif STYLE == 30       // snow
  float s = 0.0;
  for (int i = 0; i < 5; i++) {
    float k = float(i), n = 5.0 + k * 3.5; vec2 g = square(uv) * n + vec2(sin(secs * 0.6 + k) * 0.8, secs * (2.4 + k * 0.3)), id = floor(g);
    vec2 q = fract(g) - 0.5 - (vec2(hash(id + k * 17.0), hash(id + k * 29.0 + 5.0)) - 0.5) * 0.6;
    s += smoothstep(0.13, 0.02, length(q)) * step(0.45, hash(id + k * 7.0 + 2.0)) * (1.0 - k * 0.12);
  }
  o = light(c, vec3(s * power * 1.3)); o.rgb = min(o.rgb, vec3(o.a));
#elif STYLE == 31       // rain
  float s = 0.0;
  for (int i = 0; i < 3; i++) {
    float k = float(i); vec2 g = vec2(square(uv).x * (26.0 + k * 16.0) + uv.y * 2.5, uv.y * (2.4 + k * 0.7) + secs * (4.2 + k)), id = floor(g); g = fract(g);
    s += smoothstep(0.12, 0.0, abs(g.x - 0.2 - 0.6 * hash(id + k))) * smoothstep(0.0, 0.5, g.y) * smoothstep(0.75, 0.5, g.y) * step(0.55, hash(id + 9.0 + k)) * (0.5 - k * 0.1);
  }
  o.rgb = mix(c.rgb, c.rgb * vec3(0.75, 0.82, 0.95), power * 0.7); o = light(o, vec3(0.8, 0.9, 1.0) * s * power);
#elif STYLE == 32       // fog
  float n = cloud(vec2(square(uv).x * 2.0 + secs * 0.22, uv.y * 2.6 - secs * 0.05)); o.rgb = mix(c.rgb, vec3(0.86, 0.89, 0.93) * c.a, clamp(n * 1.5 - 0.35 + (0.5 - uv.y) * 0.5, 0.0, 0.88) * power);
#elif STYLE == 33       // heat
  float l = lum(c.rgb); vec3 h = l < 0.25 ? mix(vec3(0.0, 0.0, 0.25), vec3(0.45, 0.0, 0.7), l * 4.0) : l < 0.5 ? mix(vec3(0.45, 0.0, 0.7), vec3(0.95, 0.15, 0.2), l * 4.0 - 1.0)
    : l < 0.75 ? mix(vec3(0.95, 0.15, 0.2), vec3(1.0, 0.7, 0.0), l * 4.0 - 2.0) : mix(vec3(1.0, 0.7, 0.0), vec3(1.0, 1.0, 0.85), l * 4.0 - 3.0);
  o.rgb = mix(c.rgb, h * c.a, power);
#elif STYLE == 34       // negative
  o.rgb = mix(c.rgb, c.a - c.rgb, step(0.01, power) * (0.72 + 0.28 * power));
#elif STYLE == 35       // comic
  vec3 q = floor(clamp(c.rgb * 1.12, 0.0, 1.0) * 4.0 + 0.5) / 4.0; q = mix(vec3(lum(q)), q, 1.4);
  o.rgb = mix(c.rgb, clamp(q * (1.0 - smoothstep(0.1, 0.28, edges(uv, 0.0028))), 0.0, 1.0) * c.a, power);
#elif STYLE == 36       // pencil
  float e = smoothstep(0.02, 0.3, edges(uv, 0.0024)), l = lum(c.rgb), hatch = smoothstep(0.2, 0.7, sin((uv.x + uv.y) * 420.0 + noise(uv * 60.0) * 2.0)) * smoothstep(0.55, 0.15, l) * 0.35;
  o.rgb = mix(c.rgb, vec3(clamp(0.97 - e * 1.1 - hatch - (hash(uv * 800.0 + floor(secs * 8.0)) - 0.5) * 0.05, 0.0, 1.0)) * c.a, power);
#else                   // twoColours
  float l = smoothstep(0.05, 0.95, lum(c.rgb)); float w = 0.5 + 0.5 * sin(secs * 0.9); vec3 a = mix(vec3(0.42, 0.1, 0.85), vec3(0.05, 0.25, 0.8), w);
  o.rgb = mix(c.rgb, mix(a * 0.45, mix(vec3(1.0, 0.72, 0.62), vec3(1.0, 0.88, 0.6), w), l) * c.a, power);
#endif
  color = vec4(clamp(o.rgb, 0.0, 1.0), clamp(o.a, 0.0, 1.0));
}
