#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

// Computes single-step isotropic diffuse re-emission (arXiv:2505.02041 §4.2):
//   - Translucent scattering volumes re-emit ownFluence * albedo / 2π.
//   - Opaque diffuse walls gather mean fluence from non-opaque cardinal neighbors
//     and re-emit extFluence * surfaceTint * albedo / 2π.

out vec4 out_bounce;

uniform sampler2D u_prevFluence;
uniform sampler2D u_sceneEmit;
uniform sampler2D u_sceneMat;
uniform int u_enabled;

const float TWO_PI = 6.28318530718;

void main() {
  if (u_enabled == 0) {
    out_bounce = vec4(0.0);
    return;
  }

  ivec2 p = ivec2(gl_FragCoord.xy);
  ivec2 dim = textureSize(u_sceneEmit, 0);
  ivec2 pMax = dim - ivec2(1);

  float opacity = texelFetch(u_sceneEmit, p, 0).a;
  vec4 mat = texelFetch(u_sceneMat, p, 0);
  float albedo = mat.a;
  if (albedo <= 0.001 || opacity <= 0.0005) {
    out_bounce = vec4(0.0);
    return;
  }

  vec3 ownFluence = texelFetch(u_prevFluence, p, 0).rgb;

  vec3 extFluence = vec3(0.0);
  float extWeight = 0.0;
  const ivec2 OFF[4] = ivec2[4](ivec2(-1, 0), ivec2(1, 0), ivec2(0, -1), ivec2(0, 1));
  for (int i = 0; i < 4; i++) {
    ivec2 ni1 = clamp(p + OFF[i], ivec2(0), pMax);
    ivec2 ni2 = clamp(p + OFF[i] * 2, ivec2(0), pMax);
    float nOp = texelFetch(u_sceneEmit, ni1, 0).a;
    float w = max(0.0, 1.0 - nOp);
    vec3 nFl = 0.5 * (texelFetch(u_prevFluence, ni1, 0).rgb + texelFetch(u_prevFluence, ni2, 0).rgb);
    extFluence += nFl * w;
    extWeight += w;
  }
  if (extWeight > 0.001) {
    extFluence /= extWeight;
  }

  float solidMask = smoothstep(0.95, 1.0, opacity);
  vec3 fluence = mix(ownFluence, extFluence, solidMask);
  // For opaque diffuse walls, mat.rgb carries the wall's reflectance tint;
  // for translucent media, mat.rgb is extinction so scattering uses white * albedo.
  vec3 reflectanceTint = mix(vec3(1.0), mat.rgb, solidMask);
  out_bounce = vec4(fluence * reflectanceTint * (albedo / TWO_PI), 0.0);
}
