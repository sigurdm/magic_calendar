#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uResolution;
uniform vec3 uBaseColor;
uniform vec3 uLightColor;
uniform vec3 uShadowTint;
uniform vec3 uLightDir;        // Normalized 3D solar/lunar direction (lx, ly, lz)
uniform float uDaylightFactor; // 0.0 night to 1.0 full daylight
uniform float uLayerDepth;     // 0.0 outermost sheet .. 0.8 inner frame .. 1.0 cream backplate
uniform float uSeed;           // Unique offset per paper sheet
uniform float uMoonlightStrength; // 0.0 during day or moonless night .. 1.0 high Full Moon

out vec4 fragColor;

float hash(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

// Analytical 2D value noise returning vec3(value, dVal/dx, dVal/dy) in a single
// 4-corner hash lookup (eliminating finite-difference taps for 4x faster WebGL shading).
vec3 noiseWithDeriv(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  vec2 du = 6.0 * f * (1.0 - f);

  float a = hash(i);
  float b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0));
  float d = hash(i + vec2(1.0, 1.0));

  float k1 = b - a;
  float k2 = c - a;
  float k3 = a - b - c + d;

  float val = a + k1 * u.x + k2 * u.y + k3 * u.x * u.y;
  vec2 grad = du * vec2(k1 + k3 * u.y, k2 + k3 * u.x);
  return vec3(val, grad);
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
  vec2 res = max(uResolution, vec2(1.0));
  vec2 uv = px / res;

  float aspect = res.x / res.y;
  vec2 sheetOffset = vec2(uSeed * 37.3, uSeed * 61.7);

  // 1. Isotropic cold-pressed cotton paper tooth & tuned analytical micro-bump gradient
  //    Evaluated in physical pixel space so grain stays crisp at every viewport width.
  mat2 rot = mat2(0.866, 0.5, -0.5, 0.866);
  vec3 fine = noiseWithDeriv(px * 0.88 + sheetOffset);
  vec3 mid = noiseWithDeriv((rot * px) * 0.36 + sheetOffset * 1.37 + vec2(19.3, 41.7));

  float tooth = fine.x * 0.56 + mid.x * 0.44;
  // Transform rotated octave gradient back to screen space (transpose(rot) * grad).
  vec2 midGrad = vec2(0.866 * mid.y + 0.5 * mid.z, -0.5 * mid.y + 0.866 * mid.z);
  vec2 toothGrad = -(fine.yz * 0.48 + midGrad * 0.38);

  // Broad handmade cotton pulp variation (single smooth octave)
  float pulpCloud = noise(px * 0.018 + sheetOffset * 0.25) - 0.5;

  // 2. Directional solar/lunar raking illumination (pure matte diffuse — zero plastic gloss)
  vec2 light2D = uLightDir.xy;
  float lightLen = max(length(light2D), 0.0001);
  vec2 lightDir2D = light2D / lightLen;

  // Light entry point along the upper perimeter of the shadowbox:
  // Morning (lx < 0) enters near top-left; Noon top-center; Evening (lx > 0) top-right.
  float sunX = clamp(0.5 + uLightDir.x * 0.66, 0.01, 0.99);
  float lowAngle = clamp(1.0 - abs(uLightDir.y), 0.0, 1.0);
  float sunY = 0.04 + lowAngle * 0.20;
  vec2 sunAnchor = vec2(sunX, sunY);

  // Aspect-balanced raking sunlight pool near the sunward corner/crest
  vec2 delta = (uv - sunAnchor) * vec2(mix(1.05, 0.78, clamp((aspect - 1.4) / 3.0, 0.0, 1.0)), 1.05);
  float cornerPool = exp(-dot(delta, delta) * 2.15);

  // Soft diagonal window-sunbeam wash sweeping across the cotton paper face
  vec2 fromAnchor = uv - sunAnchor;
  vec2 beamDir = normalize(vec2(-uLightDir.x, max(0.32, -uLightDir.y)));
  vec2 beamPerp = vec2(-beamDir.y, beamDir.x);
  float acrossBeam = abs(dot(fromAnchor * vec2(min(aspect, 2.3), 1.0), beamPerp));
  float alongBeam = max(0.0, dot(fromAnchor, beamDir));
  float rakingBeam = exp(-acrossBeam * acrossBeam * 2.35) * exp(-alongBeam * 1.25);

  // Continuous directional gradient across the entire width of the card
  vec2 centered = (uv - vec2(0.5, 0.5)) * vec2(1.0, 0.9);
  float directionalSide = clamp(0.5 + dot(centered, lightDir2D) * 0.84, 0.0, 1.0);

  // Micro-bump catches low-angle grazing light right inside the sun/moonlit corner
  float dayMask = smoothstep(0.0, 0.45, uDaylightFactor);
  float rakingBoost = mix(0.24 + 0.76 * uMoonlightStrength, 1.0, dayMask);
  float rakingTooth = dot(toothGrad, lightDir2D) * (0.28 + 0.48 * cornerPool) * rakingBoost;

  // 3. Compose matte cotton paper color (outer stepped sheets vs cream backplate)
  vec3 col = uBaseColor;
  float isBackplate = smoothstep(0.88, 0.96, uLayerDepth);

  // Handmade pulp clouding
  col *= (1.0 + pulpCloud * mix(0.072, 0.042, isBackplate));

  // Crisp cold-pressed tooth micro-relief
  float toothAmp = mix(0.088, 0.048, isBackplate);
  col += vec3((tooth - 0.5) * toothAmp + rakingTooth * mix(0.11, 0.044, isBackplate));

  // Outer stepped paper sheets (depth 0.0 .. 0.8)
  float layerLightScale = mix(1.05, 0.74, uLayerDepth);
  float warmWash = clamp(cornerPool * 0.84 + rakingBeam * 0.40, 0.0, 1.0) * layerLightScale;
  float dayBoost = mix(0.36, 1.0, uDaylightFactor);
  float beamBoost = mix(0.10 + 0.66 * uMoonlightStrength, dayBoost, dayMask);

  // Rich golden-warm sunlight by day, luminous silver-blue moonlight by night
  vec3 sunlitPaper = mix(col * 1.22, uLightColor, mix(0.64, 0.54, dayMask));
  vec3 outerLit = mix(col, sunlitPaper, warmWash * 0.84 * beamBoost);
  outerLit = mix(outerLit * mix(uShadowTint, vec3(1.0), 0.34), outerLit * 1.06, directionalSide);

  // Cream center backplate (depth 1.0)
  float edgeDist = length((uv - vec2(0.5, 0.5)) * vec2(1.42, 1.72));
  float cavityVignette = clamp(edgeDist * edgeDist * 0.13, 0.0, 0.15);
  vec3 backLit = col;
  // Soft sunlit warmth spilling onto the recessed cream stage
  float innerSunPool = clamp(0.40 + dot(centered, -lightDir2D) * 0.55 + rakingBeam * 0.42, 0.0, 1.0);
  backLit = mix(
    backLit * (1.0 - cavityVignette),
    mix(backLit * 1.03, uLightColor, 0.22 * dayBoost),
    innerSunPool * 0.62
  );

  // Moonlit vellum at night (sweeps cool silver moonlight across the recessed
  // stage when the Moon is up, settling to quiet twilight when moonless)
  vec3 nightVellumBase = col * mix(vec3(0.54, 0.59, 0.71), vec3(0.62, 0.67, 0.78), uMoonlightStrength);
  vec3 nightVellum = mix(
    nightVellumBase,
    uLightColor * 0.86,
    innerSunPool * (0.12 + 0.46 * uMoonlightStrength)
  );
  backLit = mix(nightVellum, backLit, dayMask);

  vec3 finalRgb = mix(outerLit, backLit, isBackplate);

  // Nocturnal moonlight shift on outer sheets (keeps element pigment recognizable
  // while letting moving raking moonbeams shimmer along the moonward paper steps)
  vec3 nightOuter = finalRgb * mix(vec3(0.64, 0.70, 0.83), vec3(0.74, 0.80, 0.92), uMoonlightStrength)
      + uLightColor * (warmWash * uMoonlightStrength * 0.10);
  finalRgb = mix(mix(nightOuter, finalRgb, isBackplate), finalRgb, smoothstep(0.0, 0.40, uDaylightFactor));

  // Subtle organic cotton fiber micro-flecks
  float fleck = smoothstep(0.968, 0.996, hash(floor(px * 0.95) + sheetOffset));
  finalRgb -= vec3(fleck * mix(0.016, 0.022, isBackplate));

  fragColor = vec4(clamp(finalRgb, 0.0, 1.0), 1.0);
}
