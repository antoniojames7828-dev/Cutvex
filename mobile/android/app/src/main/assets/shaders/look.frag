#version 300 es
precision highp float;
precision highp sampler3D;
// Colour work on one picture: detail, green screen, adjustments, HSL, wheels, curves, filter, LUT.
uniform sampler2D image, curves;
uniform sampler3D lut;
uniform vec2 texel;
uniform float adj[13];   // brightness contrast saturation vibrance highlights shadows temperature tint sharpen clarity texture vignette grain
uniform float hsl[24];   // 8 colours x hue, saturation, lightness
uniform float wheels[9]; // shadows rgb, midtones rgb, highlights rgb
uniform float key[6];    // on, r, g, b, reach, softness
uniform int filterId;
uniform float grade[27];  // the numbers of a filter from filters.txt, in the order of Looks.GRADE
uniform float filterMix, curvesOn, lutMix, lutSize, time, spill;
in vec2 uv;
out vec4 color;

const vec3 W = vec3(0.2126, 0.7152, 0.0722);
float luma(vec3 c) { return dot(c, W); }
vec3 rgb2hsv(vec3 c) {
  vec4 p = mix(vec4(c.bg, -1.0, 2.0 / 3.0), vec4(c.gb, 0.0, -1.0 / 3.0), step(c.b, c.g));
  vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
  float d = q.x - min(q.w, q.y);
  return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-6)), d / (q.x + 1e-6), q.x);
}
vec3 hsv2rgb(vec3 c) {
  vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
  return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}
float hash(vec2 v) { return fract(sin(dot(v, vec2(12.9898, 78.233))) * 43758.5453); }
vec3 at(vec2 o) { return texture(image, uv + o * texel).rgb; }
vec3 ring(float r) {
  return (at(vec2(r, 0)) + at(vec2(-r, 0)) + at(vec2(0, r)) + at(vec2(0, -r))
        + at(vec2(r, r) * 0.7) + at(vec2(-r, r) * 0.7) + at(vec2(r, -r) * 0.7) + at(vec2(-r, -r) * 0.7)) / 8.0;
}
vec3 sat(vec3 c, float s) { return mix(vec3(luma(c)), c, s); }
vec3 con(vec3 c, float k) { return (c - 0.5) * k + 0.5; }

vec3 look(vec3 c) {
  float l = luma(c);
  if (filterId == 1) return con(vec3(l), 1.05);                                                    // mono
  if (filterId == 2) return con(vec3(l * 0.92), 1.55);                                             // noir
  if (filterId == 3) return mix(vec3(l), vec3(1.07, 0.86, 0.62) * l + vec3(0.05, 0.03, 0.0), 0.9);  // sepia
  if (filterId == 4) return con(sat(c, 0.72), 0.88) * vec3(1.06, 1.0, 0.86) + vec3(0.05, 0.03, 0.05); // vintage
  if (filterId == 5) return sat(c, 1.08) * vec3(1.12, 1.02, 0.86);                                 // warm
  if (filterId == 6) return sat(c, 0.96) * vec3(0.88, 1.0, 1.14);                                  // cool
  if (filterId == 7) return con(sat(c, 1.45), 1.12);                                               // vivid
  if (filterId == 8) return con(sat(c, 0.8), 0.75) + 0.08;                                         // fade
  if (filterId == 9) return con(sat(c, 1.05), 1.12) + mix(vec3(-0.06, 0.02, 0.07), vec3(0.09, 0.02, -0.08), smoothstep(0.15, 0.8, l)); // cinema
  if (filterId == 10) return con(sat(c, 0.9), 1.08) * vec3(1.02, 1.0, 0.95) + vec3(0.02, 0.03, 0.045) * (1.0 - l); // film
  if (filterId == 11) return mix(c, vec3(1.0, 0.45, 0.25), 0.18) * vec3(1.12, 0.98, 0.9);          // sunset
  if (filterId == 12) return con(c * vec3(0.92, 1.06, 0.9), 1.06) + vec3(0.0, 0.02, 0.0);          // forest
  if (filterId == 13) return sat(c, 1.25) * vec3(1.08, 0.94, 1.06) + vec3(0.04, 0.0, 0.05);        // candy
  if (filterId == 14) return con(c, 1.2) + mix(vec3(0.02, -0.02, 0.18), vec3(0.16, -0.05, 0.08), l); // cyber
  if (filterId == 15) return con(sat(c, 0.35), 1.35);                                              // bleach
  if (filterId == 16) return sat(c, 0.85) * vec3(0.9, 0.86, 1.1) - 0.02;                           // dusk
  return c;
}

// A filter made of numbers.
float near2(float h, float at) { float d = abs(h - at); d = min(d, 1.0 - d); return smoothstep(0.17, 0.04, d); }
vec3 graded(vec3 c) {
  c *= pow(2.0, grade[0]);
  c *= vec3(1.0 + grade[3] * 0.26, 1.0 + grade[3] * 0.03, 1.0 - grade[3] * 0.30);
  c *= vec3(1.0 + grade[4] * 0.12, 1.0 - grade[4] * 0.18, 1.0 + grade[4] * 0.12);
  c = clamp(c, 0.0, 1.0);
  vec3 h = rgb2hsv(c);
  float g = near2(h.x, 0.33), b = near2(h.x, 0.58), r = near2(h.x, 0.0), k = smoothstep(0.04, 0.2, h.y);
  h.x = fract(h.x + k * (g * grade[14] + b * grade[16] + r * grade[18]) + 1.0);
  h.y = clamp(h.y * (1.0 + k * (g * (grade[15] - 1.0) + b * (grade[17] - 1.0) + r * (grade[19] - 1.0))), 0.0, 1.0);
  c = hsv2rgb(h);
  if (grade[20] > 0.5) c = vec3(clamp(dot(c, vec3(grade[21], grade[22], grade[23])), 0.0, 1.0));
  c = clamp(sat(con(c, grade[1]), grade[2]), 0.0, 1.0);
  c = pow(c, 1.0 / vec3(grade[11], grade[12], grade[13]));
  c = vec3(grade[5], grade[6], grade[7]) + c * (vec3(grade[8], grade[9], grade[10]) - vec3(grade[5], grade[6], grade[7]));
  if (grade[26] > 0.0) { vec3 wide = (ring(9.0) + ring(18.0) + ring(30.0)) / 3.0; c = 1.0 - (1.0 - c) * (1.0 - wide * wide * grade[26]); }
  if (grade[25] > 0.0) c += (hash(floor(uv / texel / 1.6) + fract(time) * 61.0) - 0.5) * grade[25] * 0.5;
  return c * (1.0 - grade[24] * smoothstep(0.35, 1.0, length((uv - 0.5) * 1.414)));
}

void main() {
  vec4 src = texture(image, uv);
  float alpha = src.a;
  vec3 c = alpha > 0.0 ? src.rgb / alpha : src.rgb;

  if (key[0] > 0.5) {
    // Compares colour only (not brightness), so shadows on the screen disappear too.
    vec3 k = vec3(key[1], key[2], key[3]);
    mat2x3 t = mat2x3(vec3(-0.1146, -0.3854, 0.5), vec3(0.5, -0.4542, -0.0458));
    vec2 a = c * t, b = k * t;
    float d = distance(a, b);
    float keep = smoothstep(key[4], key[4] + max(key[5], 0.002), d);
    // Green or blue light reflected onto the subject is taken back out.
    float edge = 1.0 - smoothstep(key[4], key[4] + key[5] + 0.25, d);
    if (k.g >= k.b) c.g = mix(c.g, min(c.g, max(c.r, c.b)), max(edge, 0.6) * spill);
    else c.b = mix(c.b, min(c.b, max(c.r, c.g)), max(edge, 0.6) * spill);
    alpha *= keep;
  }

  if (adj[8] != 0.0) c += (c - ring(1.0)) * adj[8] * 1.6;
  if (adj[10] != 0.0) c += (c - ring(3.0)) * adj[10] * 0.9;
  if (adj[9] != 0.0) {
    vec3 wide = (ring(9.0) + ring(18.0) + ring(30.0)) / 3.0;
    float mid = 1.0 - abs(luma(c) * 2.0 - 1.0);
    c += (luma(c) - luma(wide)) * adj[9] * 0.9 * mid;
  }

  c *= pow(2.0, adj[0]);
  c = con(c, adj[1] >= 0.0 ? 1.0 + adj[1] : 1.0 + adj[1] * 0.7);
  float l = clamp(luma(c), 0.0, 1.0);
  c += c * (adj[4] * 0.55 * smoothstep(0.35, 1.0, l));
  c += (1.0 - l) * (1.0 - l) * adj[5] * 0.45 * (0.25 + c);
  c *= vec3(1.0 + adj[6] * 0.28, 1.0 + adj[6] * 0.03, 1.0 - adj[6] * 0.28);
  c *= vec3(1.0 + adj[7] * 0.12, 1.0 - adj[7] * 0.18, 1.0 + adj[7] * 0.12);
  c = sat(c, 1.0 + adj[2]);
  float most = max(c.r, max(c.g, c.b)), least = min(c.r, min(c.g, c.b));
  c = sat(c, 1.0 + adj[3] * (1.0 - clamp(most - least, 0.0, 1.0)));
  c = clamp(c, 0.0, 1.0);

  float used = 0.0;
  for (int i = 0; i < 24; i++) used += abs(hsl[i]);
  if (used > 0.0) {
    float centre[8] = float[8](0.0, 30.0, 60.0, 120.0, 180.0, 230.0, 275.0, 320.0);
    vec3 h = rgb2hsv(c);
    float deg = h.x * 360.0;
    vec3 add = vec3(0.0);
    float total = 0.0;
    for (int i = 0; i < 8; i++) {
      float d = abs(deg - centre[i]);
      d = min(d, 360.0 - d);
      float w = exp(-d * d / 700.0);
      total += w;
      add += w * vec3(hsl[i * 3], hsl[i * 3 + 1], hsl[i * 3 + 2]);
    }
    add *= smoothstep(0.03, 0.2, h.y) / max(total, 1e-3);
    h.x = fract(h.x + add.x / 6.0);
    h.y = clamp(h.y * (1.0 + add.y), 0.0, 1.0);
    h.z = clamp(h.z * (1.0 + add.z * 0.6), 0.0, 1.0);
    c = hsv2rgb(h);
  }

  l = luma(c);
  vec3 lift = vec3(wheels[0], wheels[1], wheels[2]), mid = vec3(wheels[3], wheels[4], wheels[5]), high = vec3(wheels[6], wheels[7], wheels[8]);
  float dark = (1.0 - l) * (1.0 - l), light = l * l;
  c += lift * dark * 0.45 + mid * (1.0 - dark - light) * 0.6 + high * light * 0.45;
  c = clamp(c, 0.0, 1.0);

  if (curvesOn > 0.5) c = vec3(texture(curves, vec2((c.r * 255.0 + 0.5) / 256.0, 0.5)).r,
                               texture(curves, vec2((c.g * 255.0 + 0.5) / 256.0, 0.5)).g,
                               texture(curves, vec2((c.b * 255.0 + 0.5) / 256.0, 0.5)).b);
  if (filterId > 0) c = clamp(mix(c, filterId == 99 ? graded(c) : look(c), filterMix), 0.0, 1.0);
  if (lutMix > 0.0) c = mix(c, texture(lut, (c * (lutSize - 1.0) + 0.5) / lutSize).rgb, lutMix);

  if (adj[11] != 0.0) {
    float d = length((uv - 0.5) * 1.414);
    float v = smoothstep(0.35, 1.0, d);
    c = adj[11] > 0.0 ? c * (1.0 - v * adj[11] * 0.9) : c + v * -adj[11] * 0.7;
  }
  if (adj[12] > 0.0) {
    vec2 g = floor(uv / texel / 1.6);
    float n = hash(g + fract(time) * 61.0) + hash(g * 1.7 + fract(time * 1.3) * 37.0) - 1.0;
    c += n * adj[12] * 0.22 * (1.0 - abs(luma(c) - 0.45));
  }
  color = vec4(clamp(c, 0.0, 1.0) * alpha, alpha);
}
