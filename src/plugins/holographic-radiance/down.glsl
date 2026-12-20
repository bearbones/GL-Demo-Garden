#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

#include "./common.glsl"

// Transpose Merge Down pass at interval length L in {N/2, ..., 2, 1}.
// Carries adjoint sensitivities (g, h) = (∂E/∂F, ∂E/∂B) so light transport
// from p to q equals light transport from q to p identically.
// Output viewport: width = (N / L) * (2 * L + 1), height = N + 1.

layout(location = 0) out vec4 out_adjG;
layout(location = 1) out vec4 out_adjH;

uniform sampler2D u_leavesRad;
uniform sampler2D u_leavesTrans;
uniform sampler2D u_keptRad;
uniform sampler2D u_keptTrans;
uniform sampler2D u_adjGIn;
uniform sampler2D u_adjHIn;
uniform sampler2D u_conesTex;
uniform int u_N;
uniform int u_length;
uniform int u_tent;
uniform int u_top;
uniform int u_coneOffset; // start index of parent level P = 2 * L in u_conesTex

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

void fetchSibling(int L, int block, int rise, int row, out vec3 rad, out vec3 T) {
  if (L == 1) {
    RaySeg r = leafRay(block, rise, row);
    rad = ((block & 1) == 0) ? r.F : r.B;
    T = r.T;
    return;
  }
  ivec2 tc = ivec2(block * (2 * L + 1) + (rise + L), row);
  rad = texelFetch(u_keptRad, tc, 0).rgb;
  T = texelFetch(u_keptTrans, tc, 0).rgb;
}

void fetchParent(int P, int block, int rise, int row, out vec3 g, out vec3 h) {
  if (u_top != 0) {
    g = vec3(0.0);
    h = vec3(0.0);
    return;
  }
  ivec2 tc = ivec2(block * (2 * P + 1) + (rise + P), row);
  g = texelFetch(u_adjGIn, tc, 0).rgb;
  h = texelFetch(u_adjHIn, tc, 0).rgb;
}

float coneVal(int P, int rise) {
  return texelFetch(u_conesTex, ivec2(u_coneOffset + rise + P, 0), 0).r;
}

void main() {
  ivec2 fc = ivec2(gl_FragCoord.xy);
  int L = u_length;
  int P = 2 * L;
  int rows = u_N + 1;
  int rises = 2 * L + 1;

  int row = fc.y;
  int block = fc.x / rises;
  int a = (fc.x - block * rises) - L;

  vec3 outG = vec3(0.0);
  vec3 outH = vec3(0.0);

  if ((block & 1) == 0) {
    for (int bend = -2; bend <= 2; bend++) {
      int rise = 2 * a + bend;
      float w = joinWeight(P, rise, bend, u_tent);
      if (w == 0.0) {
        continue;
      }
      vec3 qRad, qT, mG, mH;
      fetchSibling(L, block + 1, rise - a, wrapRow(row + a, rows), qRad, qT);
      fetchParent(P, block / 2, rise, row, mG, mH);
      outG += w * (coneVal(P, rise) * qRad + qT * mG);
      outH += w * mH;
    }
  } else {
    for (int bend = -2; bend <= 2; bend++) {
      int rise = 2 * a + bend;
      float w = joinWeight(P, rise, bend, u_tent);
      if (w == 0.0) {
        continue;
      }
      int start = wrapRow(row - (rise - a), rows);
      vec3 pRad, pT, mG, mH;
      fetchSibling(L, block - 1, rise - a, start, pRad, pT);
      fetchParent(P, block / 2, rise, start, mG, mH);
      outG += w * mG;
      outH += w * (coneVal(P, rise) * pRad + pT * mH);
    }
  }

  out_adjG = vec4(outG, 1.0);
  out_adjH = vec4(outH, 1.0);
}
