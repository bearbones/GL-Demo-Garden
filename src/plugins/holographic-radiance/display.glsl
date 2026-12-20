#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

// Full-viewport display pass for Reciprocal HRC:
//   - Aspect-preserving centered square projection (circles stay round on any screen)
//   - Wall-aware bilinear filtering of fluence / 2π (prevents dark wall bleed & leaks)
//   - Smooth filmic exposure rolloff (1 - exp(-E * L)) or Viridis 0.1-decade log10 contours

in vec2 v_uv;
out vec4 fragColor;

uniform sampler2D u_fluenceTex;
uniform sampler2D u_sceneEmit;
uniform sampler2D u_sceneMat;
uniform sampler2D u_bounceTex;
uniform vec2 u_resolution;
uniform int u_N;
uniform float u_exposure;
uniform int u_viewMode; // 0 = tone-mapped radiance, 1 = Viridis log10 bands
uniform int u_lanternOn;
uniform vec2 u_lanternPos;
uniform float u_lanternRad;
uniform vec3 u_lanternColor;

const float TWO_PI = 6.28318530718;

const vec3 VIRIDIS[17] = vec3[17](
  vec3(0.2670, 0.0049, 0.3294), vec3(0.2823, 0.0950, 0.4173), vec3(0.2788, 0.1755, 0.4834),
  vec3(0.2590, 0.2515, 0.5247), vec3(0.2297, 0.3224, 0.5457), vec3(0.1994, 0.3876, 0.5546),
  vec3(0.1727, 0.4488, 0.5579), vec3(0.1490, 0.5081, 0.5573), vec3(0.1276, 0.5669, 0.5506),
  vec3(0.1206, 0.6258, 0.5335), vec3(0.1579, 0.6838, 0.5017), vec3(0.2461, 0.7389, 0.4520),
  vec3(0.3692, 0.7889, 0.3829), vec3(0.5160, 0.8312, 0.2943), vec3(0.6785, 0.8637, 0.1895),
  vec3(0.8456, 0.8873, 0.0997), vec3(0.9932, 0.9062, 0.1439)
);

vec3 viridis(float t) {
  float s = clamp(t, 0.0, 1.0) * 16.0;
  int i = min(int(floor(s)), 15);
  return mix(VIRIDIS[i], VIRIDIS[i + 1], s - float(i));
}

vec3 srgbEncode(vec3 c) {
  vec3 lo = 12.92 * c;
  vec3 hi = 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055;
  return vec3(
    c.r <= 0.0031308 ? lo.r : hi.r,
    c.g <= 0.0031308 ? lo.g : hi.g,
    c.b <= 0.0031308 ? lo.b : hi.b
  );
}

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

bool isCellOpaque(ivec2 c) {
  if (c.x < 0 || c.y < 0 || c.x >= u_N || c.y >= u_N) {
    return true;
  }
  if (u_lanternOn != 0) {
    vec2 cellUV = (vec2(c) + 0.5) / float(u_N);
    if (length(cellUV - u_lanternPos) <= u_lanternRad) {
      return true;
    }
  }
  return texelFetch(u_sceneEmit, c, 0).a >= 0.999;
}

vec3 sampleSmoothFluence(vec2 gridPos) {
  vec2 shifted = gridPos - 0.5;
  ivec2 base = ivec2(floor(shifted));
  vec2 f = shifted - floor(shifted);
  vec3 sum = vec3(0.0);
  float weight = 0.0;
  for (int k = 0; k < 4; k++) {
    ivec2 off = ivec2(k & 1, k >> 1);
    ivec2 p = base + off;
    if (p.x < 0 || p.y < 0 || p.x >= u_N || p.y >= u_N) {
      continue;
    }
    if (isCellOpaque(p)) {
      continue;
    }
    float wx = (off.x == 1) ? f.x : (1.0 - f.x);
    float wy = (off.y == 1) ? f.y : (1.0 - f.y);
    float w = wx * wy;
    sum += w * texelFetch(u_fluenceTex, p, 0).rgb;
    weight += w;
  }
  if (weight > 1e-5) {
    return sum / weight;
  }
  ivec2 clamped = clamp(ivec2(floor(gridPos)), ivec2(0), ivec2(u_N - 1));
  return texelFetch(u_fluenceTex, clamped, 0).rgb;
}

vec3 mapRadiance(vec3 scaledL) {
  if (u_viewMode == 1) {
    float lum = dot(max(scaledL, vec3(0.0)), vec3(0.2126, 0.7152, 0.0722));
    float band = clamp(floor((log2(max(lum, 1e-12)) * 0.30103 + 2.2) * 10.0), 0.0, 21.0);
    return viridis(band / 21.0);
  }
  return srgbEncode(1.0 - exp(-max(scaledL, vec3(0.0))));
}

void main() {
  float maxDim = max(u_resolution.x, u_resolution.y);
  vec2 scale = u_resolution / max(maxDim, 1.0);
  vec2 domainUV = clamp((v_uv - 0.5) * scale + 0.5, vec2(0.0), vec2(0.999999));

  vec2 gridPos = domainUV * float(u_N);
  ivec2 cell = clamp(ivec2(floor(gridPos)), ivec2(0), ivec2(u_N - 1));

  vec4 emit = texelFetch(u_sceneEmit, cell, 0);
  vec4 mat = texelFetch(u_sceneMat, cell, 0);
  vec3 bounce = texelFetch(u_bounceTex, cell, 0).rgb;

  // Sub-pixel smooth lantern disc check for crisp circular display silhouette
  if (u_lanternOn != 0) {
    float dLantern = length(domainUV - u_lanternPos);
    float pxSize = 1.0 / max(maxDim, 1.0);
    if (dLantern <= u_lanternRad + pxSize) {
      float edge = 1.0 - smoothstep(u_lanternRad - pxSize, u_lanternRad + pxSize, dLantern);
      vec3 freeRad = sampleSmoothFluence(gridPos) / TWO_PI;
      vec3 bgCol = mapRadiance(freeRad * u_exposure);
      vec3 lampCol = mapRadiance(u_lanternColor * u_exposure);
      vec3 mixed = mix(bgCol, lampCol, edge);
      float dither = (hash12(gl_FragCoord.xy) - 0.5) / 255.0;
      fragColor = vec4(clamp(mixed + dither, 0.0, 1.0), 1.0);
      return;
    }
  }

  vec3 color;
  if (emit.a >= 0.999) {
    // Opaque emitter or solid wall
    vec3 surfaceL = emit.rgb + bounce;
    if (any(greaterThan(emit.rgb, vec3(1e-4)))) {
      color = mapRadiance(surfaceL * u_exposure);
    } else if (u_viewMode == 1) {
      color = any(greaterThan(bounce, vec3(1e-4))) ? mapRadiance(bounce * u_exposure) : vec3(0.08, 0.085, 0.10);
    } else {
      // Subtle architectural surface shading from gathered bounce + stone albedo
      vec3 stoneBase = vec3(0.055, 0.060, 0.072) + 0.045 * mat.rgb * mat.a;
      vec3 bounceShown = srgbEncode(1.0 - exp(-max(bounce * u_exposure, vec3(0.0))));
      color = clamp(stoneBase + 0.72 * bounceShown, 0.0, 1.0);
    }
  } else {
    vec3 meanRadiance = sampleSmoothFluence(gridPos) / TWO_PI;
    color = mapRadiance(meanRadiance * u_exposure);

    // Subtle glass-pane rim accent on non-emissive colored stained glass in tone-map view
    if (u_viewMode == 0 && emit.a > 0.12 && all(lessThanEqual(emit.rgb, vec3(1e-4)))) {
      vec3 glassTrans = clamp(1.0 - mat.rgb, vec3(0.05), vec3(1.0));
      color = mix(color, clamp(color * (0.78 + 0.45 * glassTrans) + 0.035 * glassTrans, 0.0, 1.0), clamp(emit.a * 0.85, 0.0, 0.45));
    }
  }

  float dither = (hash12(gl_FragCoord.xy) - 0.5) / 255.0;
  fragColor = vec4(clamp(color + dither, 0.0, 1.0), 1.0);
}
