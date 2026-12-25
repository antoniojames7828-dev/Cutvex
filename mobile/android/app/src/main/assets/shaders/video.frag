#version 300 es
#extension GL_OES_EGL_image_external_essl3 : require
precision highp float;
uniform samplerExternalOES image;
uniform vec2 spread;   // a quarter of an output pixel, for videos much larger than the canvas; 0 otherwise
in vec2 uv;
out vec4 color;
void main() {
  if (spread.x == 0.0 && spread.y == 0.0) { color = vec4(texture(image, uv).rgb, 1.0); return; }
  // Every pixel of the source counts, so fine lines neither flicker nor vanish.
  vec2 d = vec2(spread.x, -spread.y);
  color = vec4((texture(image, uv + spread).rgb + texture(image, uv - spread).rgb + texture(image, uv + d).rgb + texture(image, uv - d).rgb) * 0.25, 1.0);
}
