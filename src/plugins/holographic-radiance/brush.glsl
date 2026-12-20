#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;

// Paints a smooth capsule brush stroke in square domain UV [0, 1]^2
// onto the persistent (sceneEmit, sceneMat) texture pair.

layout(location = 0) out vec4 out_emit;
layout(location = 1) out vec4 out_mat;

uniform sampler2D u_prevEmit;
uniform sampler2D u_prevMat;
uniform vec2 u_from;       // domain UV [0, 1]^2
uniform vec2 u_to;         // domain UV [0, 1]^2
uniform float u_radius;    // domain UV radius
uniform int u_mode;        // 1=light, 2=glass, 3=wall, 4=diffuse, 5=fog, 6=erase, -1=clear all
uniform vec3 u_color;      // linear RGB of selected swatch
uniform float u_intensity; // emitter brightness

void main() {
  ivec2 coord = ivec2(gl_FragCoord.xy);
  if (u_mode == -1) {
    out_emit = vec4(0.0);
    out_mat = vec4(1.0, 1.0, 1.0, 0.0);
    return;
  }

  vec4 emit = texelFetch(u_prevEmit, coord, 0);
  vec4 mat = texelFetch(u_prevMat, coord, 0);

  vec2 dim = vec2(textureSize(u_prevEmit, 0));
  vec2 uv = gl_FragCoord.xy / dim;

  vec2 pa = uv - u_from;
  vec2 ba = u_to - u_from;
  float lenSq = dot(ba, ba);
  float t = lenSq > 1e-8 ? clamp(dot(pa, ba) / lenSq, 0.0, 1.0) : 0.0;
  float dist = length(pa - ba * t);

  if (dist <= u_radius) {
    if (u_mode == 1) {
      // Solid glowing emitter
      emit = vec4(u_color * u_intensity, 1.0);
      mat = vec4(1.0, 1.0, 1.0, 0.0);
    } else if (u_mode == 2) {
      // Chromatic stained-glass filter: passes u_color channels, absorbs complements!
      vec3 peak = u_color / max(max(u_color.r, max(u_color.g, u_color.b)), 0.05);
      vec3 extWeights = clamp(1.0 - 0.96 * peak, vec3(0.025), vec3(0.98));
      emit = vec4(0.0, 0.0, 0.0, 0.40);
      mat = vec4(extWeights, 0.06);
    } else if (u_mode == 3) {
      // Dark opaque occluder wall
      emit = vec4(0.0, 0.0, 0.0, 1.0);
      mat = vec4(1.0, 1.0, 1.0, 0.06);
    } else if (u_mode == 4) {
      // Diffuse reflector wall (bounces tinted light in multi-bounce mode)
      vec3 peak = mix(vec3(0.94), u_color / max(max(u_color.r, max(u_color.g, u_color.b)), 0.1), 0.72);
      emit = vec4(0.0, 0.0, 0.0, 1.0);
      mat = vec4(clamp(peak, 0.08, 0.98), 0.88);
    } else if (u_mode == 5) {
      // Soft glowing & scattering participating fog
      float falloff = smoothstep(u_radius, u_radius * 0.2, dist);
      vec3 fogGlow = u_color * (0.45 * u_intensity);
      float newOp = clamp(max(emit.a < 0.99 ? emit.a : 0.0, 0.075 * falloff), 0.01, 0.45);
      emit = vec4(mix(emit.rgb, fogGlow, 0.65 * falloff), newOp);
      mat = vec4(0.75, 0.82, 0.92, 0.35);
    } else if (u_mode == 6) {
      // Erase back to vacuum
      emit = vec4(0.0);
      mat = vec4(1.0, 1.0, 1.0, 0.0);
    }
  }

  out_emit = emit;
  out_mat = mat;
}
