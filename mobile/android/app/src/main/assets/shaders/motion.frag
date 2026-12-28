#version 300 es
precision highp float;
// How things move between two frames, and what that is used for: frames in between, and motion blur.
uniform sampler2D a, b;       // the frames before and after
uniform sampler2D prior;      // movement found at half the size
uniform sampler2D cut;        // one point: bright when the two frames show different scenes
// MODE is set by the app, so that each task is a small program of its own: one large one kept a graphics chip busy for seconds.
const int mode = MODE;        // 0 shrink, 1 find movement, 2 frame in between, 3 blur along the movement, 4 is this a cut, 5 copy
uniform vec2 texel;           // one point of the pictures being compared
uniform float f;              // where between the two frames, 0 to 1
uniform float first;          // 1 at the smallest size, where nothing is known yet
uniform float amount;
in vec2 uv;
out vec4 color;

vec2 unpack(vec4 c) { c = floor(c * 255.0 + 0.5); return (vec2(c.x * 256.0 + c.y, c.z * 256.0 + c.w) - 32768.0) / 65535.0; }
vec4 pack(vec2 v) { vec2 n = floor(clamp(v, -0.49, 0.49) * 65535.0 + 32768.5); return vec4(floor(n.x / 256.0), mod(n.x, 256.0), floor(n.y / 256.0), mod(n.y, 256.0)) / 255.0; }

vec2 known(vec2 at) {         // packed values cannot be blended by the graphics chip
  ivec2 size = textureSize(prior, 0);
  vec2 p = at * vec2(size) - 0.5; vec2 k = fract(p); ivec2 i = ivec2(floor(p)), top = size - 1;
  vec2 s = vec2(0.0);
  for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++)
    s += unpack(texelFetch(prior, clamp(i + ivec2(x, y), ivec2(0), top), 0)) * (x == 0 ? 1.0 - k.x : k.x) * (y == 0 ? 1.0 - k.y : k.y);
  return s;
}
// How badly the surroundings fit when this place moved by v.
float misfit(vec2 v) {
  const vec2 near[9] = vec2[9](vec2(0.0), vec2(-1.0, -0.6), vec2(0.6, -1.0), vec2(1.0, 0.6), vec2(-0.6, 1.0),
                               vec2(-2.0, 0.7), vec2(-0.7, -2.0), vec2(2.0, -0.7), vec2(0.7, 2.0));
  float s = 0.0;
  for (int i = 0; i < 9; i++) {
    vec2 o = uv + near[i] * texel;
    s += dot(abs(texture(a, o - v * f).rgb - texture(b, o + v * (1.0 - f)).rgb), vec3(1.0)) * (i == 0 ? 2.0 : 1.0);
  }
  return s / 10.0;
}
void main() {
  if (mode == 0) {
    vec4 s = vec4(0.0);
    for (int y = 0; y < 4; y++) for (int x = 0; x < 4; x++) s += texture(a, uv + (vec2(float(x), float(y)) - 1.5) * 0.25 * texel);
    color = s / 16.0;
  } else if (mode == 1) {
    // One loop for all tries keeps the program small: no movement, then what is known (or all places around), then two finer rounds.
    vec2 best = vec2(0.0), middle = vec2(0.0); float least = 1e9;
    int wide = first > 0.5 ? 81 : 5;
    ivec2 size = textureSize(prior, 0), here = ivec2(uv * vec2(size));
    for (int i = 0; i < wide + 17; i++) {
      vec2 v = vec2(0.0); float more = -0.002;
      if (i > wide) {
        int k = i - wide - 1, j = k % 8; float r = k < 8 ? 1.0 : 0.5;
        if (j == 0) middle = best;
        if (j > 3) j++;
        v = middle + vec2(float(j % 3 - 1), float(j / 3 - 1)) * texel * r; more = 0.0004 * r;
      } else if (i > 0 && first > 0.5) {
        vec2 o = vec2(float((i - 1) % 9 - 4), float((i - 1) / 9 - 4));
        v = o * texel; more = 0.0006 * length(o);
      } else if (i > 0) {
        // Neighbours may know better: at the edge of a moving thing one of them is right.
        ivec2 o = i == 1 ? ivec2(0, -1) : i == 5 ? ivec2(0, 1) : ivec2(i - 3, 0);
        v = unpack(texelFetch(prior, clamp(here + o, ivec2(0), size - 1), 0)); more = i == 3 ? 0.0 : 0.001;
      }
      float m = misfit(v) + more;
      if (m < least) { least = m; best = v; }
    }
    color = pack(best);
  } else if (mode == 4) {
    // Movement hardly changes the average of a large area; a new scene does.
    float s = 0.0;
    for (int j = 0; j < 6; j++) for (int i = 0; i < 6; i++) {
      vec3 d = vec3(0.0);
      for (int y = 0; y < 5; y++) for (int x = 0; x < 5; x++) {
        vec2 o = (vec2(float(i), float(j)) + (vec2(float(x), float(y)) + 0.5) / 5.0) / 6.0;
        d += texture(a, o).rgb - texture(b, o).rgb;
      }
      s += dot(abs(d), vec3(1.0)) / 75.0;
    }
    color = vec4(s / 36.0);
  } else if (mode == 5) {
    color = texture(a, uv);
  } else if (texture(cut, vec2(0.5)).r > 0.085) {
    color = mode == 3 || f < 0.5 ? texture(a, uv) : texture(b, uv);
  } else if (mode == 2) {
    vec2 v = known(uv);
    vec4 p = texture(a, uv - v * f), q = texture(b, uv + v * (1.0 - f));
    float differ = smoothstep(0.12, 0.35, distance(p.rgb, q.rgb));
    // Where the two frames do not agree (a cut, or something hidden) the nearer one is shown.
    vec4 near = f < 0.5 ? texture(a, uv - v * f) : texture(b, uv + v * (1.0 - f));
    color = mix(mix(p, q, f), near, differ);
  } else {
    // Things smear over what is next to them, so the strongest movement nearby counts.
    vec2 v = known(uv);
    for (int i = 0; i < 12; i++) {
      float r = 0.035 * sqrt((float(i) + 0.5) / 12.0), t = float(i) * 2.39996;
      vec2 o = known(uv + r * vec2(cos(t), sin(t)));
      if (dot(o, o) > dot(v, v) * 1.3 + 1e-6) v = o;
    }
    v *= amount;
    vec4 s = vec4(0.0);
    for (int i = 0; i < 24; i++) s += texture(a, uv + v * ((float(i) + 0.5) / 24.0 - 0.5));
    color = s / 24.0;
  }
}
