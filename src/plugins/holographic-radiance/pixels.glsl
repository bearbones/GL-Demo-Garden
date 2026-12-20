#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

#include "./common.glsl"

// Final pixel fluence gather (fluence = ½ ∂E/∂η) for one orientation,
// accumulating orientation 1 onto orientation 0 to yield total 2D fluence (0..2π·S).

out vec4 out_fluence;

uniform sampler2D u_sceneEmit;
uniform sampler2D u_sceneMat;
uniform sampler2D u_bounceTex;
uniform sampler2D u_leavesRad;
uniform sampler2D u_leavesTrans;
uniform sampler2D u_adjG;
uniform sampler2D u_adjH;
uniform sampler2D u_prevOrientFluence;
uniform int u_N;
uniform int u_orientation;
uniform vec3 u_cones1; // (cones[0], cones[1], cones[2]) at length 1
uniform int u_lanternOn;
uniform vec2 u_lanternPos;
uniform float u_lanternRad;
uniform vec3 u_lanternColor;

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

void main() {
  ivec2 wp = ivec2(gl_FragCoord.xy);
  int column = (u_orientation == 0) ? wp.x : wp.y;
  int row = (u_orientation == 0) ? wp.y : wp.x;
  int rows = u_N + 1;

  vec4 emit = texelFetch(u_sceneEmit, wp, 0);
  vec4 mat = texelFetch(u_sceneMat, wp, 0);
  vec3 bounce = texelFetch(u_bounceTex, wp, 0).rgb;

  vec3 sourceRad = emit.rgb + bounce;
  float opacity = emit.a;
  vec3 extWeights = mat.rgb;

  if (u_lanternOn != 0) {
    vec2 cellUV = (vec2(wp) + 0.5) / float(u_N);
    if (length(cellUV - u_lanternPos) <= u_lanternRad) {
      sourceRad = u_lanternColor;
      opacity = 1.0;
      extWeights = vec3(1.0);
    }
  }

  float cellScale = 256.0 / float(u_N);
  HalfSeg mine0 = evalHalf(sourceRad, opacity, extWeights, 0, cellScale);
  HalfSeg mine1 = evalHalf(sourceRad, opacity, extWeights, 1, cellScale);

  vec3 sum = vec3(0.0);
  for (int a = -1; a <= 1; a++) {
    float k = (a == -1) ? u_cones1.x : ((a == 0) ? u_cones1.y : u_cones1.z);
    int chordIdx = abs(a);

    ivec2 mCoord = ivec2(column * 3 + (a + 1), row);
    vec3 mG = texelFetch(u_adjG, mCoord, 0).rgb;
    vec3 mH = texelFetch(u_adjH, mCoord, 0).rgb;
    vec3 nextRad, nextT;
    fetchHalf(column, chordIdx, wrapRow(row + a, rows), nextRad, nextT);
    vec3 left = k * nextRad + nextT * mG + mH;

    int start = wrapRow(row - a, rows);
    ivec2 nCoord = ivec2(column * 3 + (a + 1), start);
    vec3 nG = texelFetch(u_adjG, nCoord, 0).rgb;
    vec3 nH = texelFetch(u_adjH, nCoord, 0).rgb;
    vec3 prevRad, prevT;
    fetchHalf(column, chordIdx, start, prevRad, prevT);
    vec3 right = nG + k * prevRad + prevT * nH;

    vec3 slope = (chordIdx == 0) ? mine0.slope : mine1.slope;
    sum += (left + right) * slope;
  }

  vec3 own = u_cones1.y * 4.0 * (vec3(0.5 * CHORD.x) - mine0.slope)
           + (u_cones1.x + u_cones1.z) * 4.0 * (vec3(0.5 * CHORD.y) - mine1.slope);

  vec3 value = 0.5 * (sum + own * sourceRad);
  if (u_orientation == 1) {
    value += texelFetch(u_prevOrientFluence, wp, 0).rgb;
  }
  out_fluence = vec4(value, dot(value, vec3(0.2126, 0.7152, 0.0722)));
}
