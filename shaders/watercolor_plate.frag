#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uRectOrigin;      // Top-left of destination rect in canvas coordinates
uniform vec2 uRectSize;        // Width and height of destination rect
uniform vec3 uPaperColor;      // Underlying cotton backplate RGB color
uniform vec3 uLightColor;      // Diurnal sunlight/moonlight color
uniform float uDaylightFactor; // 0.0 night .. 1.0 daylight
uniform float uOpacity;        // Overall pigment opacity (0.0 .. 1.0)
uniform float uTextReserve;    // Soft cream clarity reserve strength behind centered text (0.0 .. 1.0)
uniform vec2 uReserveCenter;   // Center of typography reserve in normalized [0..1] rect UV
uniform vec2 uReserveRadii;    // Elliptical radii (rx, ry) of typography reserve in rect UV
uniform float uPigmentBoost;   // Extra pigment deepening for very pale paintings (e.g. flower.png)
uniform sampler2D uTexture;

out vec4 fragColor;

float hash(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(
    mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
    mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
    u.y
  );
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 uv = (px - uRectOrigin) / max(uRectSize, vec2(1.0));

  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
    fragColor = vec4(0.0);
    return;
  }

  vec4 tex = texture(uTexture, uv);
  vec3 src = tex.rgb;

  // 1. Chroma-aware black background knockout:
  //    Uses max(R,G,B) + saturation so deep crimson/umber/emerald watercolor edges
  //    stay rich while pure #000000 background drops cleanly to 0.0 alpha.
  float maxC = max(src.r, max(src.g, src.b));
  float minC = min(src.r, min(src.g, src.b));
  float sat = maxC - minC;
  float signal = maxC + sat * 0.35;
  float bgMask = smoothstep(0.045, 0.17, signal);

  // Soft perimeter feather so image edges never show a hard rectangular box.
  vec2 edgeDist = min(uv, vec2(1.0) - uv);
  float edgeFeather = smoothstep(0.0, 0.09, min(edgeDist.x, edgeDist.y));

  // 2. Transform dark-canvas RGB into natural archival watercolor pigment on cream paper:
  //    Boost chroma gently and pull white highlights slightly toward stained pigment
  //    so pale blush petals (flower.png) read warmly on light cream cotton rag.
  float lum = dot(src, vec3(0.299, 0.587, 0.114));
  vec3 chromaBoosted = mix(vec3(lum), src, 1.24 + uPigmentBoost * 0.45);
  chromaBoosted = clamp(chromaBoosted, 0.0, 1.0);

  // Deepen high-key white highlights slightly so watercolor feels absorbed into paper.
  vec3 deepened = pow(chromaBoosted, vec3(1.16 + uPigmentBoost * 0.36));

  // Multiply-inspired translucent watercolor glazing over the warm cotton backplate.
  vec3 paperTinted = deepened * mix(vec3(1.0), uPaperColor * 1.06, 0.48);

  // Subtle cotton paper tooth showing through the watercolor pigment.
  float tooth = noise(px * 0.85) * 0.6 + noise(px * 0.36 + vec2(17.3, 9.1)) * 0.4;
  paperTinted += vec3((tooth - 0.5) * 0.048);

  // Nocturnal moonlight attenuation so the painting harmonizes with night vellum.
  vec3 nightPigment = mix(
    paperTinted * vec3(0.58, 0.64, 0.78),
    uLightColor * (0.28 + lum * 0.45),
    0.22
  );
  vec3 litPigment = mix(nightPigment, paperTinted, smoothstep(0.0, 0.45, uDaylightFactor));

  // 3. Optional gentle cream typography reserve behind the centered title so
  //    dark serif lettering stays effortlessly legible.
  vec2 rDelta = (uv - uReserveCenter) / max(uReserveRadii, vec2(0.001));
  float rDist = length(rDelta);
  float reserveDip = 1.0 - uTextReserve * (1.0 - smoothstep(0.28, 1.0, rDist));

  float alpha = clamp(bgMask * edgeFeather * uOpacity * reserveDip, 0.0, 1.0);
  // Premultiplied alpha output for Flutter runtime shaders.
  fragColor = vec4(clamp(litPigment, 0.0, 1.0) * alpha, alpha);
}
