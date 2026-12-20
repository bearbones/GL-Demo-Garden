#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

#include "./common.glsl"

// Computes pre-integrated pixel half-chords for the active orientation (0 or 1).
// Output viewport: width = N (column 0..N-1), height = 2 * N (chord * N + row).
//   out_rad   = half-chord emitted radiance (rgb)
//   out_trans = half-chord RGB transmittance (rgb)

layout(location = 0) out vec4 out_rad;
layout(location = 1) out vec4 out_trans;

uniform sampler2D u_sceneEmit;
uniform sampler2D u_sceneMat;
uniform sampler2D u_bounceTex;
uniform int u_N;
uniform int u_orientation;
uniform int u_lanternOn;
uniform vec2 u_lanternPos;    // domain UV [0, 1]^2
uniform float u_lanternRad;   // domain UV radius
uniform vec3 u_lanternColor;  // linear radiance

void main() {
  ivec2 fc = ivec2(gl_FragCoord.xy);
  int column = fc.x;
  int chordIdx = fc.y / u_N;
  int row = fc.y - chordIdx * u_N;

  ivec2 wp = (u_orientation == 0) ? ivec2(column, row) : ivec2(row, column);
  vec4 emit = texelFetch(u_sceneEmit, wp, 0);
  vec4 mat = texelFetch(u_sceneMat, wp, 0);
  vec3 bounce = texelFetch(u_bounceTex, wp, 0).rgb;

  vec3 sourceRad = emit.rgb + bounce;
  float opacity = emit.a;
  vec3 extWeights = mat.rgb;

  if (u_lanternOn != 0) {
    vec2 cellUV = (vec2(wp) + 0.5) / float(u_N);
    float d = length(cellUV - u_lanternPos);
    if (d <= u_lanternRad) {
      sourceRad = u_lanternColor;
      opacity = 1.0;
      extWeights = vec3(1.0);
    }
  }

  float cellScale = 256.0 / float(u_N);
  HalfSeg h = evalHalf(sourceRad, opacity, extWeights, chordIdx, cellScale);
  out_rad = vec4(h.radiance, 1.0);
  out_trans = vec4(h.T, 1.0);
}
