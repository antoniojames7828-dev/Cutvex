#version 300 es
precision highp float;
// Work guided by what was recognised: people, faces, plus noise reduction and a virtual light.
uniform sampler2D image, person;
uniform vec2 texel;
uniform float cutout, soften;        // background removal and its edge
uniform vec4 faces[6];               // centre x, y (up), half width, half height
uniform int faceCount, privacy;      // privacy: 0 off, 1 mosaic, 2 blur
uniform float smoothSkin, brighten, denoise, gain;
uniform vec4 light;                  // x, y (up), strength, size
uniform vec3 lightColor;
in vec2 uv;
out vec4 color;

float face(int i) {
  vec2 d = (uv - faces[i].xy) / max(faces[i].zw, vec2(1e-3));
  return 1.0 - smoothstep(0.82, 1.08, length(d));
}
vec4 even(float radius, float range) {   // smooths flat areas and keeps edges
  vec4 c = texture(image, uv), sum = c;
  float total = 1.0;
  for (int i = 0; i < 20; i++) {
    float r = radius * sqrt((float(i) + 0.5) / 20.0), a = float(i) * 2.39996;
    vec4 s = texture(image, uv + texel * r * vec2(cos(a), sin(a)));
    float d = distance(s.rgb, c.rgb);
    float w = exp(-d * d / range);
    sum += s * w; total += w;
  }
  return sum / total;
}
vec4 calm(float amount) {      // takes noise away: compares small patches instead of single points, so noise does not pass for detail
  vec2 h = texel * 0.5;         // a look between four points gives their average for the price of one
  vec4 around = (texture(image, uv + h) + texture(image, uv - h) + texture(image, uv + vec2(h.x, -h.y)) + texture(image, uv + vec2(-h.x, h.y))) * 0.25;
  vec4 sum = vec4(0.0); float total = 0.0, range = 0.0015 + 0.010 * amount * amount, reach = 3.0 + 4.0 * amount;
  for (int i = 0; i < 28; i++) {
    float r = reach * sqrt((float(i) + 0.5) / 28.0), a = float(i) * 2.39996;
    vec2 at = uv - h + texel * r * vec2(cos(a), sin(a));
    vec4 near = texture(image, (floor(at / texel + 0.5)) * texel);
    vec3 d = near.rgb - around.rgb;
    float w = exp(-dot(d, d) / range);
    sum += near * w; total += w;
  }
  return (sum + around * 0.6) / (total + 0.6);
}
void main() {
  vec4 c = texture(image, uv);
  if (denoise > 0.0) c = mix(c, calm(denoise), min(1.0, denoise * 1.6));
  for (int i = 0; i < faceCount; i++) {
    float f = face(i);
    if (f <= 0.0) continue;
    if (privacy == 1) {
      vec2 cell = faces[i].zw / 2.6;
      vec2 u = faces[i].xy + (floor((uv - faces[i].xy) / cell) + 0.5) * cell;
      c = mix(c, texture(image, u), f);
    } else if (privacy == 2) {
      vec4 s = vec4(0.0);
      for (int k = 0; k < 32; k++) {
        float r = sqrt((float(k) + 0.5) / 32.0), a = float(k) * 2.39996;
        s += texture(image, uv + faces[i].zw * 0.7 * r * vec2(cos(a), sin(a)));
      }
      c = mix(c, s / 32.0, f);
    } else if (smoothSkin > 0.0 || brighten > 0.0) {
      // Skin only: eyes, brows, lips and hair differ in colour or are much darker.
      float y = dot(c.rgb, vec3(0.299, 0.587, 0.114));
      float skin = smoothstep(0.0, 0.06, c.r - c.b) * smoothstep(0.12, 0.28, y) * f;
      float reach = max(faces[i].z / texel.x * 0.09, 2.0);
      c = mix(c, even(reach, 0.012), skin * smoothSkin);
      c.rgb += c.rgb * (1.0 - c.rgb) * brighten * 0.6 * skin;
    }
  }
  c.rgb *= gain;                       // evens out flicker
  if (light.z != 0.0) {
    vec2 d = (uv - light.xy) * vec2(texel.y / texel.x, 1.0) / max(light.w, 0.05);
    float glow = exp(-dot(d, d) * 1.4);
    // Slopes in brightness that face the lamp catch more of it.
    float gx = dot(texture(image, uv + vec2(texel.x * 3.0, 0.0)).rgb - texture(image, uv - vec2(texel.x * 3.0, 0.0)).rgb, vec3(0.333));
    float gy = dot(texture(image, uv + vec2(0.0, texel.y * 3.0)).rgb - texture(image, uv - vec2(0.0, texel.y * 3.0)).rgb, vec3(0.333));
    float facing = 1.0 + clamp(dot(vec2(gx, gy), normalize(light.xy - uv + 1e-4)) * 2.0, -0.4, 0.6);
    vec3 k = 1.0 + light.z * (glow * 1.5 * facing) * lightColor - max(light.z, 0.0) * 0.25 * (1.0 - glow);
    // Bright places keep their drawing instead of burning out to white.
    c.rgb = mix(c.rgb * k, 1.0 - pow(max(1.0 - c.rgb, 0.0), max(k, 1.0)), step(1.0, k));
  }
  if (cutout > 0.0) {
    float m = texture(person, uv).r;
    c *= mix(1.0, smoothstep(0.5 - 0.06 - soften * 0.4, 0.5 + 0.06 + soften * 0.4, m), cutout);
  }
  color = clamp(c, 0.0, 1.0);
}
