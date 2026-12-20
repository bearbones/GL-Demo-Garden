#version 300 es
precision highp float;
precision highp int;

// Initializes the persistent 2D scene textures (N x N):
//   out_emit = (source radiance rgb, reference opacity in [0, 1]; 1.0 = solid)
//   out_mat  = (per-channel extinction weights rgb in [0, 1], diffuse bounce albedo in [0, 0.95])

layout(location = 0) out vec4 out_emit;
layout(location = 1) out vec4 out_mat;

uniform int u_preset;
uniform float u_N;

float sdBox(vec2 p, vec2 c, vec2 halfExt) {
  vec2 d = abs(p - c) - halfExt;
  return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

float sdSegment(vec2 p, vec2 a, vec2 b, float r) {
  vec2 pa = p - a;
  vec2 ba = b - a;
  float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  return length(pa - ba * h) - r;
}

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
    mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
    u.y
  );
}

float fbm(vec2 p) {
  float s = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) {
    s += a * vnoise(p);
    p = p * 2.03 + vec2(17.1, 31.7);
    a *= 0.5;
  }
  return s;
}

void putSolidLight(inout vec4 emit, inout vec4 mat, vec3 radiance) {
  emit = vec4(radiance, 1.0);
  mat = vec4(1.0, 1.0, 1.0, 0.0);
}

void putWall(inout vec4 emit, inout vec4 mat, float albedo, vec3 tint) {
  emit = vec4(0.0, 0.0, 0.0, 1.0);
  mat = vec4(clamp(tint, 0.05, 1.0), albedo);
}

void putMedium(inout vec4 emit, inout vec4 mat, vec3 radiance, float opacity, vec3 extWeights, float albedo) {
  emit = vec4(radiance, clamp(opacity, 0.0, 0.995));
  mat = vec4(clamp(extWeights, 0.01, 1.0), albedo);
}

void main() {
  // Normalized domain coordinate in [-0.5, +0.5]^2, +y up
  vec2 uv = gl_FragCoord.xy / u_N;
  vec2 p = uv - 0.5;
  ivec2 px = ivec2(gl_FragCoord.xy);
  int N = int(u_N + 0.5);

  vec4 emit = vec4(0.0);
  vec4 mat = vec4(1.0, 1.0, 1.0, 0.0);

  if (u_preset == 0) {
    // 0: Stained-glass sanctuary — central lancet screen of non-emissive colored pot-metal
    //    stained glass with dark stone mullions, flanking pillars, and warm/cool side braziers.
    //    The roaming lantern shines white light through the colored panes to cast RGB shafts.
    // Outer stone sanctuary arch & side alcoves (diffuse stone walls, albedo 0.45)
    if (sdBox(p, vec2(0.0, 0.35), vec2(0.34, 0.016)) < 0.0 ||
        sdBox(p, vec2(0.0, -0.35), vec2(0.34, 0.016)) < 0.0) {
      putWall(emit, mat, 0.50, vec3(0.85, 0.82, 0.78));
    }
    if (sdBox(p, vec2(-0.35, 0.19), vec2(0.016, 0.16)) < 0.0 ||
        sdBox(p, vec2(-0.35, -0.19), vec2(0.016, 0.16)) < 0.0 ||
        sdBox(p, vec2(0.35, 0.22), vec2(0.016, 0.13)) < 0.0 ||
        sdBox(p, vec2(0.35, -0.22), vec2(0.016, 0.13)) < 0.0) {
      putWall(emit, mat, 0.50, vec3(0.85, 0.82, 0.78));
    }

    // Central vertical stained-glass screen at x = -0.02 with four jewel panes + lead mullions
    float paneX = -0.01;
    float paneHalfW = 0.022;
    if (abs(p.x - paneX) < paneHalfW && abs(p.y) < 0.255) {
      // Ruby, Amber-Topaz, Emerald, Sapphire Beer-Lambert absorption filters (non-emissive!)
      if (p.y > 0.13) {
        // Ruby glass: passes red, strongly absorbs green & blue
        putMedium(emit, mat, vec3(0.0), 0.38, vec3(0.03, 0.92, 0.90), 0.05);
      } else if (p.y > 0.0) {
        // Imperial amber glass: passes red & green, absorbs blue
        putMedium(emit, mat, vec3(0.0), 0.36, vec3(0.03, 0.24, 0.96), 0.05);
      } else if (p.y > -0.13) {
        // Viridian emerald glass: passes green & cyan, absorbs red
        putMedium(emit, mat, vec3(0.0), 0.38, vec3(0.94, 0.04, 0.42), 0.05);
      } else {
        // Chartres sapphire glass: passes blue, absorbs red & green
        putMedium(emit, mat, vec3(0.0), 0.38, vec3(0.95, 0.72, 0.03), 0.05);
      }
    }
    // Stone mullions separating the four stained-glass panes
    for (int k = -2; k <= 2; k++) {
      float my = float(k) * 0.13;
      if (sdBox(p, vec2(paneX, my), vec2(0.028, 0.011)) < 0.0) {
        putWall(emit, mat, 0.35, vec3(0.7, 0.7, 0.75));
      }
    }

    // Two carved stone columns on the right side catching the colored light shafts
    if (length(p - vec2(0.16, 0.10)) < 0.028 || length(p - vec2(0.16, -0.10)) < 0.028) {
      putWall(emit, mat, 0.65, vec3(0.9, 0.88, 0.84));
    }

    // Warm sun-brazier on upper-left & cool moonlight sconce on lower-right
    if (length(p - vec2(-0.22, 0.06)) < 0.028) {
      putSolidLight(emit, mat, vec3(3.4, 2.7, 2.0));
    }
    if (length(p - vec2(0.28, -0.02)) < 0.016) {
      putSolidLight(emit, mat, vec3(0.85, 1.35, 2.4));
    }

  } else if (u_preset == 1) {
    // 1: Prism pinhole (arXiv:2505.02041 Fig. 9) — seven spectral emitters on the left
    //    projecting an inverted rainbow fan through a narrow aperture onto a white screen.
    vec3 spectrum[7] = vec3[7](
      vec3(3.4, 0.38, 0.38),
      vec3(3.4, 1.45, 0.32),
      vec3(2.9, 2.75, 0.38),
      vec3(0.55, 3.0, 0.85),
      vec3(0.45, 2.65, 2.85),
      vec3(0.55, 0.95, 3.4),
      vec3(2.25, 0.65, 3.3)
    );
    for (int i = 0; i < 7; i++) {
      float cy = (3.0 - float(i)) * 0.042;
      if (sdBox(p, vec2(-0.21, cy), vec2(0.018, 0.017)) < 0.0) {
        putSolidLight(emit, mat, spectrum[i]);
      }
    }
    // Opaque baffle wall at x = -0.01 with a crisp central pinhole aperture
    if (abs(p.x + 0.01) < 0.010 && abs(p.y) > 0.016) {
      putWall(emit, mat, 0.12, vec3(0.5));
    }
    // Curved diffuse projection screen on the right to catch the inverted spectrum
    if (sdBox(p, vec2(0.26, 0.0), vec2(0.014, 0.28)) < 0.0) {
      putWall(emit, mat, 0.88, vec3(0.96));
    }

  } else if (u_preset == 2) {
    // 2: Cornell bounce maze — indirect diffuse global illumination bouncing around baffles.
    //    Left wall: crimson diffuse reflector; Right wall: verdigris-emerald reflector;
    //    Ceiling/floor/baffles: warm alabaster chalk (albedo 0.86).
    float halfSpan = 0.30;
    float wallT = 0.016;
    // Ceiling & floor
    if (sdBox(p, vec2(0.0, halfSpan), vec2(halfSpan + wallT, wallT)) < 0.0 ||
        sdBox(p, vec2(0.0, -halfSpan), vec2(halfSpan + wallT, wallT)) < 0.0) {
      putWall(emit, mat, 0.86, vec3(0.95, 0.93, 0.88));
    }
    // Left scarlet wall (absorbs green/blue on bounce -> reflects crimson)
    if (sdBox(p, vec2(-halfSpan, 0.0), vec2(wallT, halfSpan)) < 0.0) {
      putWall(emit, mat, 0.88, vec3(0.96, 0.18, 0.16));
    }
    // Right emerald-teal wall
    if (sdBox(p, vec2(halfSpan, 0.0), vec2(wallT, halfSpan)) < 0.0) {
      putWall(emit, mat, 0.88, vec3(0.16, 0.86, 0.62));
    }
    // Interlocking interior maze baffles blocking direct line-of-sight
    if (sdBox(p, vec2(-0.10, 0.07), vec2(0.014, 0.22)) < 0.0 ||
        sdBox(p, vec2(0.10, -0.07), vec2(0.014, 0.22)) < 0.0) {
      putWall(emit, mat, 0.88, vec3(0.95, 0.93, 0.90));
    }
    // Recessed ceiling skylight in upper-left bay + small warm ember in lower-right bay
    if (sdBox(p, vec2(-0.20, halfSpan - 0.022), vec2(0.055, 0.010)) < 0.0) {
      putSolidLight(emit, mat, vec3(4.2, 3.9, 3.4));
    }
    if (sdBox(p, vec2(0.21, -halfSpan + 0.024), vec2(0.032, 0.010)) < 0.0) {
      putSolidLight(emit, mat, vec3(1.4, 2.0, 3.4));
    }

  } else if (u_preset == 3) {
    // 3: Luminous nebulae — continuous volumetric participating media (arXiv:2505.02041 Fig. 13)
    //    with glowing bioluminescent filaments, colored absorbing dust lanes, and dark asteroid cores.
    float n1 = fbm(p * 5.2 + vec2(2.3, 1.7));
    float n2 = fbm(p * 8.4 - vec2(4.1, 3.2));
    float radial = smoothstep(0.46, 0.06, length(p));

    // Glowing golden-rose nebula plume on the left, cyan-violet plume on the right
    float wWarm = smoothstep(0.46, 0.78, n1) * smoothstep(0.30, 0.02, length(p - vec2(-0.13, 0.05)));
    float wCool = smoothstep(0.45, 0.77, n2) * smoothstep(0.30, 0.02, length(p - vec2(0.14, -0.06)));
    // Dark absorbing coal-sack dust filament winding across the middle
    float dust = smoothstep(0.50, 0.76, fbm(p * 6.5 + vec2(8.2, 5.4))) * radial;

    float op = clamp(0.008 * radial + 0.055 * (wWarm + wCool) + 0.14 * dust, 0.0, 0.55);
    if (op > 0.002) {
      vec3 glow = wWarm * vec3(2.4, 1.15, 0.45) + wCool * vec3(0.40, 1.55, 2.60);
      vec3 extW = mix(vec3(0.65, 0.78, 0.95), vec3(0.95, 0.72, 0.52), clamp(dust * 1.4, 0.0, 1.0));
      putMedium(emit, mat, glow / max(0.35 + dust * 2.5, 0.35), op, extW, 0.35);
    }

    // Embedded bright protostars & small dark planetesimals casting volumetric shadow cones
    if (length(p - vec2(-0.17, 0.09)) < 0.017) {
      putSolidLight(emit, mat, vec3(4.5, 3.2, 1.8));
    }
    if (length(p - vec2(0.16, -0.10)) < 0.015) {
      putSolidLight(emit, mat, vec3(1.5, 3.2, 4.6));
    }
    if (length(p - vec2(-0.04, 0.03)) < 0.024 ||
        length(p - vec2(0.06, -0.02)) < 0.018 ||
        sdSegment(p, vec2(-0.09, -0.14), vec2(-0.01, -0.10), 0.009) < 0.0) {
      putWall(emit, mat, 0.25, vec3(0.7));
    }

  } else if (u_preset == 4) {
    // 4: Spokes & pin shadows — diagnostic laboratory for comparing Plain HRC vs Tent Filter
    //    and inspecting exact reciprocity & log10 Viridis contours around micro-occluders.
    // Off-center compact emitter + ring of 1..3-pixel pins at rational slopes (0, 1:1, 1:2, 1:3)
    ivec2 lightPx = ivec2(int(0.34 * float(N)), int(0.53 * float(N)));
    int rLight = max(1, N / 128);
    if (abs(px.x - lightPx.x) <= rLight && abs(px.y - lightPx.y) <= rLight) {
      putSolidLight(emit, mat, vec3(3.2, 3.0, 2.7));
    }
    int stepPx = max(6, N / 14);
    ivec2 dirs[6] = ivec2[6](
      ivec2(2, 0), ivec2(2, 2), ivec2(3, 1),
      ivec2(2, -1), ivec2(1, -2), ivec2(-2, -1)
    );
    int pinR = max(0, N / 180);
    for (int i = 0; i < 6; i++) {
      ivec2 pin = lightPx + dirs[i] * stepPx;
      if (abs(px.x - pin.x) <= pinR && abs(px.y - pin.y) <= pinR) {
        putWall(emit, mat, 0.15, vec3(0.8));
      }
    }
    // Thin slit barrier & half-density translucent veil on the right
    if (abs(p.x - 0.14) < 0.007 && abs(p.y) < 0.22 && abs(p.y - 0.02) > 0.015) {
      putWall(emit, mat, 0.20, vec3(0.8));
    }
    if (sdBox(p, vec2(0.24, -0.06), vec2(0.035, 0.11)) < 0.0) {
      putMedium(emit, mat, vec3(0.0), 0.18, vec3(0.10, 0.72, 0.94), 0.10);
    }

  } else {
    // 5: White & fog furnace — exact radiometric conservation test (radiance = 0.7 everywhere).
    //    Closed emissive border of 0.7 + internal solids & glowing media of source radiance 0.7:
    //    every ray terminates on 0.7, so fluence / 2π equals a flat 0.700 across the entire domain.
    float F = 0.7;
    int border = max(2, N / 64);
    if (px.x < border || px.x >= N - border || px.y < border || px.y >= N - border) {
      putSolidLight(emit, mat, vec3(F));
    } else if (sdBox(p, vec2(-0.14, -0.08), vec2(0.06, 0.06)) < 0.0 ||
               sdSegment(p, vec2(0.05, -0.16), vec2(0.18, -0.03), 0.008) < 0.0) {
      putSolidLight(emit, mat, vec3(F));
    } else if (sdBox(p, vec2(-0.08, 0.12), vec2(0.12, 0.08)) < 0.0) {
      putMedium(emit, mat, vec3(F), 0.08, vec3(1.0), 0.0);
    } else if (sdBox(p, vec2(0.12, 0.10), vec2(0.08, 0.10)) < 0.0) {
      putMedium(emit, mat, vec3(F), 0.45, vec3(1.0), 0.0);
    }
  }

  out_emit = emit;
  out_mat = mat;
}
