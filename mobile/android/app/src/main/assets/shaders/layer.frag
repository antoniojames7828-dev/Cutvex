#version 300 es
precision highp float;
// Places one picture on the canvas: mask, rounded frame, shadow and blend mode. Premultiplied alpha.
uniform sampler2D image, under, maskImage;
uniform float opacity;
uniform vec2 size, canvas;     // of this layer and of the canvas, in pixels
uniform float radius, border, shadow; // in pixels
uniform vec4 borderColor;
uniform int blend, maskType;   // see BLENDS and MASKS in Compositor.kt
uniform vec4 maskPose;         // centre x, y, size, rotation in radians
uniform vec4 maskShape;        // width, height, feather, invert
in vec2 uv;
out vec4 color;

float box(vec2 p, vec2 half_, float r) {
  vec2 q = abs(p) - half_ + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
float mask(vec2 u) {
  if (maskType == 0) return 1.0;
  if (maskType == 7) { float m = texture(maskImage, u).a; return maskShape.w > 0.5 ? 1.0 - m : m; }
  float unit = min(size.x, size.y);
  vec2 p = (u - 0.5 - vec2(maskPose.x, -maskPose.y)) * size / unit;
  p = mat2(cos(maskPose.w), sin(maskPose.w), -sin(maskPose.w), cos(maskPose.w)) * p / maskPose.z;
  vec2 h = maskShape.xy * 0.5;
  float d;
  if (maskType == 1) d = (length(p / h) - 1.0) * min(h.x, h.y);
  else if (maskType == 2) d = box(p, h, 0.04);
  else if (maskType == 3) d = -p.y;
  else if (maskType == 4) d = abs(p.y) - h.y;
  else if (maskType == 5) {                                  // heart
    vec2 q = vec2(abs(p.x) / h.x, p.y / h.y + 0.45) * 0.9;
    d = (q.x + q.y > 1.0 ? length(q - vec2(0.25, 0.75)) - 0.35355
        : sqrt(min(dot(q - vec2(0.0, 1.0), q - vec2(0.0, 1.0)), dot(q - 0.5 * max(q.x + q.y, 0.0), q - 0.5 * max(q.x + q.y, 0.0)))) * sign(q.x - q.y)) * min(h.x, h.y);
  } else {                                                   // star
    float a = atan(p.x / h.x, p.y / h.y), s = 6.2831853 / 5.0;
    a = abs(mod(a + s * 0.5, s) - s * 0.5);
    float r = length(p / h);
    vec2 q = r * vec2(cos(a), sin(a)), t0 = vec2(1.0, 0.0), t1 = 0.42 * vec2(cos(s * 0.5), sin(s * 0.5));
    vec2 n = normalize(vec2(t1.y - t0.y, t0.x - t1.x));
    d = dot(q - t0, n) * min(h.x, h.y);
  }
  float f = max(maskShape.z * 0.5, 1.5 / unit / maskPose.z);
  float m = 1.0 - smoothstep(-f, f, d);
  return maskShape.w > 0.5 ? 1.0 - m : m;
}
float blend1(float b, float s) {
  if (blend == 1) return b < 0.5 ? 2.0 * b * s : 1.0 - 2.0 * (1.0 - b) * (1.0 - s);  // overlay
  if (blend == 2) return 1.0 - (1.0 - b) * (1.0 - s);                                // screen
  if (blend == 3) return b * s;                                                      // multiply
  if (blend == 4) return max(b, s);                                                  // lighten
  if (blend == 5) return min(b, s);                                                  // darken
  if (blend == 6) return s < 0.5 ? b - (1.0 - 2.0 * s) * b * (1.0 - b)               // soft light
                       : b + (2.0 * s - 1.0) * ((b < 0.25 ? ((16.0 * b - 12.0) * b + 4.0) * b : sqrt(b)) - b);
  return s;
}
void main() {
  vec4 c;
  if (shadow > 0.0) {
    // This pass draws only the soft shadow, on a square that is larger by the shadow on every side.
    vec2 p = (uv - 0.5) * (size + 4.0 * shadow);
    float d = box(p, size * 0.5, min(radius, min(size.x, size.y) * 0.5));
    color = vec4(0.0, 0.0, 0.0, 0.6 * opacity * (1.0 - smoothstep(-shadow, shadow * 1.6, d)));
    return;
  }
  c = texture(image, uv) * mask(uv);
  if (radius > 0.0 || border > 0.0) {
    float d = box((uv - 0.5) * size, size * 0.5, min(radius, min(size.x, size.y) * 0.5));
    if (border > 0.0) c = mix(c, vec4(borderColor.rgb, 1.0), smoothstep(-border - 0.75, -border + 0.75, d));
    c *= 1.0 - smoothstep(-0.75, 0.75, d);
  }
  c *= opacity;
  if (blend > 0) {
    vec4 b = texture(under, gl_FragCoord.xy / canvas);
    vec3 s = c.a > 0.0 ? c.rgb / c.a : vec3(0.0), base = b.a > 0.0 ? b.rgb / b.a : vec3(0.0);
    vec3 m = vec3(blend1(base.r, s.r), blend1(base.g, s.g), blend1(base.b, s.b));
    c.rgb = mix(s, m, b.a) * c.a;
  }
  color = c;
}
