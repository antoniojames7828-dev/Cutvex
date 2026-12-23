#version 300 es
precision highp float;
// Draws one upright picture into the canvas (premultiplied alpha).
uniform sampler2D image;
uniform float opacity;
in vec2 uv;
out vec4 color;
void main() { color = texture(image, uv) * opacity; }
