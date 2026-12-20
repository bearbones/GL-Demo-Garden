// Shared Reciprocal HRC helpers (GLSL ES 3.00)
// Foundational algorithm: Holographic Radiance Cascades for 2D Global Illumination
//   Rouli Freeman, Alexander Sannikov, Adrian Margel (arXiv:2505.02041, 2025).
// Reciprocal / adjoint energy formulation & tent slope-variance equalization:
//   Orion Reed (Reciprocal HRC), extended here to 3-channel RGB Beer-Lambert extinction.

const vec2 CHORD = vec2(0.96043387, 1.3582586);
const float TWO_PI = 6.28318530718;

struct HalfSeg {
  vec3 radiance;
  vec3 T;
  vec3 slope;
};

struct RaySeg {
  vec3 F;
  vec3 B;
  vec3 T;
};

int wrapRow(int row, int rows) {
  return (row + 2 * rows) % rows;
}

float joinWeight(int len, int rise, int bend, int tent) {
  int ar = abs(rise);
  if (ar > len || (((rise - bend) & 1) != 0)) {
    return 0.0;
  }
  bool tented = (tent != 0) && (ar >= 2) && (ar <= len - 2);
  int k = abs(bend);
  if (k == 0) {
    return tented ? 0.75 : 1.0;
  }
  if (k == 1) {
    return 0.5;
  }
  if (k == 2 && tented) {
    return 0.125;
  }
  return 0.0;
}

float extinctionScalar(float opacity) {
  float o = clamp(opacity, 0.0, 0.9997);
  if (o < 0.05) {
    return o * (1.0 + o * (0.5 + o * ((1.0 / 3.0) + o * (0.25 + o * (0.2 + o / 6.0)))));
  }
  return -log(1.0 - o);
}

vec3 extinctionRGB(vec3 opacity) {
  return vec3(
    extinctionScalar(opacity.r),
    extinctionScalar(opacity.g),
    extinctionScalar(opacity.b)
  );
}

HalfSeg evalHalf(vec3 sourceRadiance, float baseOpacity, vec3 extWeights, int chordIdx, float cellScale) {
  if (baseOpacity >= 0.999) {
    return HalfSeg(sourceRadiance, vec3(0.0), vec3(0.0));
  }
  float l = 0.5 * (chordIdx == 0 ? CHORD.x : CHORD.y);
  vec3 opRGB = clamp(baseOpacity * extWeights, vec3(0.0), vec3(0.9997));
  vec3 x = extinctionRGB(opRGB) * (cellScale * l);
  vec3 T = exp(-x);
  vec3 g;
  for (int c = 0; c < 3; c++) {
    float xc = x[c];
    if (xc < 0.1) {
      g[c] = 1.0 - (xc * 0.5) * (1.0 - (xc / 3.0) * (1.0 - (xc * 0.25) * (1.0 - (xc * 0.2) * (1.0 - xc / 6.0))));
    } else {
      g[c] = (1.0 - T[c]) / xc;
    }
  }
  return HalfSeg(sourceRadiance * (x * g), T, vec3(l) * g);
}

RaySeg rayOver(RaySeg p, RaySeg q) {
  return RaySeg(
    q.F + q.T * p.F,
    p.B + p.T * q.B,
    p.T * q.T
  );
}
