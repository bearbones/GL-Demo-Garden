#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

#include "./common.glsl"

// Merge Up pass at interval length L in {2, 4, ..., N/2}.
// Output viewport: width = (N / L) * (2 * L + 1), height = N + 1.
//   out_keptRad   = F for even blocks, B for odd blocks (needed by sibling in Merge Down)
//   out_keptTrans = RGB transmittance T
//   out_otherRad  = B for even blocks, F for odd blocks (needed only by next Merge Up level)

layout(location = 0) out vec4 out_keptRad;
layout(location = 1) out vec4 out_keptTrans;
layout(location = 2) out vec4 out_otherRad;

uniform sampler2D u_leavesRad;
uniform sampler2D u_leavesTrans;
uniform sampler2D u_keptRadIn;
uniform sampler2D u_keptTransIn;
uniform sampler2D u_otherRadIn;
uniform int u_N;
uniform int u_length;
uniform int u_tent;

void fetchHalf(int column, int chordIdx, int row, out vec3 rad, out vec3 T) {
  if (row == u_N) {
    rad = vec3(0.0);
    T = vec3(0.0);
    return;
  }
  ivec2 tc = ivec2(column, chordIdx * u_N + row);
  rad = texelFetch(u_leavesRad, tc, 0).rgb;
  T = texelFetch(u_leavesTrans, tc, 0).rgb;
}

RaySeg leafRay(int column, int rise, int row) {
  int chordIdx = abs(rise);
  vec3 pRad, pT, qRad, qT;
  fetchHalf(column, chordIdx, row, pRad, pT);
  fetchHalf(column, chordIdx, wrapRow(row + rise, u_N + 1), qRad, qT);
  return rayOver(RaySeg(pRad, pRad, pT), RaySeg(qRad, qRad, qT));
}

RaySeg fetchChild(int h, int block, int rise, int row) {
  if (h == 1) {
    return leafRay(block, rise, row);
  }
  ivec2 tc = ivec2(block * (2 * h + 1) + (rise + h), row);
  vec3 kept = texelFetch(u_keptRadIn, tc, 0).rgb;
  vec3 trans = texelFetch(u_keptTransIn, tc, 0).rgb;
  vec3 other = texelFetch(u_otherRadIn, tc, 0).rgb;
  if ((block & 1) == 0) {
    return RaySeg(kept, other, trans);
  }
  return RaySeg(other, kept, trans);
}

void main() {
  ivec2 fc = ivec2(gl_FragCoord.xy);
  int L = u_length;
  int h = L / 2;
  int rows = u_N + 1;
  int rises = 2 * L + 1;

  int row = fc.y;
  int block = fc.x / rises;
  int rise = (fc.x - block * rises) - L;

  RaySeg sum = RaySeg(vec3(0.0), vec3(0.0), vec3(0.0));
  for (int bend = -2; bend <= 2; bend++) {
    float w = joinWeight(L, rise, bend, u_tent);
    if (w == 0.0) {
      continue;
    }
    int a = (rise - bend) / 2;
    RaySeg r = rayOver(
      fetchChild(h, 2 * block, a, row),
      fetchChild(h, 2 * block + 1, rise - a, wrapRow(row + a, rows))
    );
    sum.F += w * r.F;
    sum.B += w * r.B;
    sum.T += w * r.T;
  }

  bool first = ((block & 1) == 0);
  out_keptRad = vec4(first ? sum.F : sum.B, 1.0);
  out_keptTrans = vec4(sum.T, 1.0);
  out_otherRad = vec4(first ? sum.B : sum.F, 1.0);
}
