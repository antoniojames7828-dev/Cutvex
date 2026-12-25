#version 300 es
precision highp float;
// Reshapes one standing person: the picture is bent smoothly around the body, and stays as it is away from it.
uniform sampler2D image;
uniform float aspect;          // width / height
uniform vec2 shoulder, hip;    // the middle of each, y up
uniform float reach;           // how far from the middle of the body the bending ends, in heights of the picture
uniform vec4 levels;           // y of the top of the head, the hips and the ankles, and 1 when the legs are in the picture
uniform float slim, waist, legs, wide;
in vec2 uv;
out vec4 color;

float bell(float d) { d = clamp(d, 0.0, 1.0); float k = 1.0 - d * d; return k * k; }

void main() {
  vec2 p = uv;
  if (levels.w > 0.5 && legs > 0.0) {
    // Longer legs: the part between ankles and hips is stretched. What is above moves up into the space over the head.
    float top = levels.x, h = levels.y, a = levels.z;
    float up = min(legs * 0.22 * (h - a), (1.0 - top) * 0.7), y = p.y;
    if (y > a) {
      if (y < h + up) p.y = a + (y - a) * (h - a) / (h + up - a);
      else if (y < top + up) p.y = y - up;
      else p.y = top + (y - top - up) * (1.0 - top) / max(1.0 - top - up, 0.001);
    }
  }
  vec2 q = vec2(p.x * aspect, p.y), s = vec2(shoulder.x * aspect, shoulder.y), axis = vec2(hip.x * aspect, hip.y) - s;
  float len = max(length(axis), 0.02);
  vec2 along = axis / len, across = vec2(-along.y, along.x);
  float t = dot(q - s, along) / len, d = dot(q - s, across);
  float narrow = slim * 0.22 * smoothstep(-0.25, 0.1, t) * (1.0 - smoothstep(2.2, 3.0, t))
               + waist * 0.30 * exp(-pow((t - 0.68) / 0.34, 2.0))
               - wide * 0.24 * exp(-pow((t - 0.02) / 0.30, 2.0));
  q += across * d * narrow * bell(abs(d) / reach);
  color = texture(image, vec2(q.x / aspect, q.y));
}
