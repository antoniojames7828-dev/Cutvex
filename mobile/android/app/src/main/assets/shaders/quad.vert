#version 300 es
// A unit square placed by a matrix; uv has its origin at the bottom left.
layout(location = 0) in vec2 corner;
uniform mat4 place;
uniform mat4 texMatrix;
out vec2 uv;
void main() {
  uv = (texMatrix * vec4(corner, 0.0, 1.0)).xy;
  gl_Position = place * vec4(corner - 0.5, 0.0, 1.0);
}
