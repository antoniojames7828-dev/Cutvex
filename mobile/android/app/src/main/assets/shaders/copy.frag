#version 300 es
precision highp float;
// The plain layer: a picture and its opacity. Most layers need no more, and this is several times faster than layer.frag.
uniform sampler2D image;
uniform float opacity;
in vec2 uv;
out vec4 color;
void main() { color = texture(image, uv) * opacity; }
