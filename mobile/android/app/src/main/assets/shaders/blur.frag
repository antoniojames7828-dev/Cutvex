#version 300 es
precision highp float;
uniform sampler2D image;
uniform vec2 along;   // one texel along the blur direction
uniform float radius;
in vec2 uv;
out vec4 color;
void main() {
  vec4 s = vec4(0.0);
  float total = 0.0;
  for (int i = -12; i <= 12; i++) {
    float x = float(i) / 12.0, w = exp(-x * x * 3.0);
    s += texture(image, uv + along * x * radius) * w;
    total += w;
  }
  color = s / total;
}
