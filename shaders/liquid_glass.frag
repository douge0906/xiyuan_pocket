#version 460 core
#include <flutter/runtime_effect.glsl>

// Inspired by 0kzh/glisse (iOS 26 Liquid Glass optics):
//  - Widget-exact global screen rect SDF (u_rect in physical px)
//  - Circular-bevel refractive pull: bend * (1 - sqrt((2 - x) * x))
//  - 5-tap smooth chromatic dispersion along inward bevel normal
//  - Dual-ring Gaussian optical frost
//  - Luminance-preserving saturation lift + brightness gain + tint
//  - Directional dual-angle specular rim (key upper-left + fill lower-right)
//    and horizontal along-rim mode for floating tab bars / pills
//  - Interactive pointer-following radial specular glow

uniform vec2 u_size;        // 0, 1   (auto-bound backdrop texture size in physical px)
uniform vec4 u_rect;        // 2..5   (widget global rect: left, top, width, height in physical px)
uniform float u_radius;     // 6      (corner radius in physical px)
uniform float u_depth;      // 7      (bevel width in physical px)
uniform float u_bend;       // 8      (refraction pull at edge in physical px)
uniform float u_split;      // 9      (chromatic dispersion share 0..0.5)
uniform float u_zoom;       // 10     (optical center magnification >= 1.0)
uniform float u_blur;       // 11     (frost blur radius in physical px)
uniform float u_saturation; // 12     (color saturation multiplier, e.g. 1.6..1.95)
uniform float u_gain;       // 13     (brightness gain, e.g. 1.02..1.10)
uniform vec4 u_tint;        // 14..17 (glass tint r, g, b, alpha)
uniform float u_rim_shine;  // 18     (specular rim intensity 0..1)
uniform float u_rim_mode;   // 19     (0.0 = diagonal key/fill, 1.0 = top/bottom bar)
uniform float u_dpr;        // 20     (device pixel ratio)
uniform float u_is_dark;    // 21     (0.0 = light, 1.0 = dark)
uniform vec3 u_pointer;     // 22..24 (pointer normX, normY, pressStrength 0..1)

uniform sampler2D u_texture_input;

out vec4 frag_color;

vec3 sampleBackdrop(vec2 screenPx, float flipY) {
  vec2 safeSize = max(u_size, vec2(1.0));
  vec2 margin = vec2(0.5) / safeSize;
  vec2 uv = screenPx / safeSize;
  uv.y = mix(uv.y, 1.0 - uv.y, flipY);
  uv = clamp(uv, margin, vec2(1.0) - margin);
  return texture(u_texture_input, uv).rgb;
}

// Smooth 13-tap dual-ring optical frost kernel (fast single-pass GPU blur).
vec3 sampleFrost(vec2 screenPx, float blurPx, float flipY) {
  if (blurPx < 0.45) {
    return sampleBackdrop(screenPx, flipY);
  }
  vec3 sum = sampleBackdrop(screenPx, flipY) * 0.20;

  // Inner ring (4 taps rotated 45 deg)
  float r1 = blurPx * 0.46;
  sum += sampleBackdrop(screenPx + vec2( r1,  r1) * 0.7071, flipY) * 0.10;
  sum += sampleBackdrop(screenPx + vec2(-r1,  r1) * 0.7071, flipY) * 0.10;
  sum += sampleBackdrop(screenPx + vec2( r1, -r1) * 0.7071, flipY) * 0.10;
  sum += sampleBackdrop(screenPx + vec2(-r1, -r1) * 0.7071, flipY) * 0.10;

  // Outer ring (8 taps around circle)
  float r2 = blurPx;
  float d = r2 * 0.7071;
  sum += sampleBackdrop(screenPx + vec2( r2, 0.0), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2(-r2, 0.0), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2(0.0,  r2), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2(0.0, -r2), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2(  d,   d), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2( -d,   d), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2(  d,  -d), flipY) * 0.05;
  sum += sampleBackdrop(screenPx + vec2( -d,  -d), flipY) * 0.05;

  return sum;
}

void main() {
  vec2 fragPx = FlutterFragCoord().xy;
  // Auto-detect Impeller OpenGLES (bottom-up rasterizer -> dFdy < 0) vs
  // Impeller Vulkan/Metal (top-down rasterizer -> dFdy > 0) with zero native code.
  float flipY = step(dFdy(fragPx.y), 0.0);
  vec2 boxOrigin = u_rect.xy;
  vec2 boxSize = max(u_rect.zw, vec2(1.0));
  vec2 localPt = fragPx - boxOrigin;
  vec2 halfSize = boxSize * 0.5;
  vec2 from = localPt - halfSize;

  float minHalf = min(halfSize.x, halfSize.y);
  float r = clamp(u_radius, 0.0, minHalf);

  // Exact signed distance to this widget's rounded rectangle (negative inside)
  vec2 q = abs(from) - halfSize + r;
  float edge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;

  // Smooth outward bezel normal turned cleanly around corners (glisse optics.ts)
  float effDepth = clamp(u_depth, 2.0, max(minHalf * 0.68, 2.0));
  float turn = clamp(max(r, effDepth), 1.0, max(minHalf, 1.0));
  vec2 roundQ = abs(from) - halfSize + turn;
  vec2 outDir;
  if (roundQ.x > 0.0 && roundQ.y > 0.0) {
    outDir = sign(from) * normalize(roundQ);
  } else if (roundQ.x > roundQ.y) {
    outDir = vec2(sign(from.x), 0.0);
  } else {
    outDir = vec2(0.0, sign(from.y));
  }

  // Circular-bevel refractive displacement (iOS 26 / glisse formula)
  float depthIn = max(0.0, -edge);
  float x = clamp(depthIn / max(effDepth, 0.001), 0.0, 1.0);
  float pull = u_bend * (1.0 - sqrt(max(0.0, (2.0 - x) * x)));

  vec2 boxCenter = boxOrigin + halfSize;
  vec2 basePx = boxCenter + from / max(u_zoom, 0.5) - outDir * pull;
  vec2 spread = outDir * pull * u_split;
  float spreadLen = length(spread);

  // Extra optical softening right on the curved bevel edge
  float bevelBlur = u_blur + pull * 0.14;

  vec3 rgb;
  if (spreadLen < 0.35 * max(u_dpr, 1.0)) {
    rgb = sampleFrost(basePx, bevelBlur, flipY);
  } else {
    // 5-tap smooth chromatic dispersion along bevel normal (red further out, blue nearer)
    float chromaBlur = max(bevelBlur, spreadLen * 0.35);
    vec3 cFar  = sampleFrost(basePx + spread, chromaBlur, flipY);
    vec3 cMidP = sampleFrost(basePx + spread * 0.5, chromaBlur, flipY);
    vec3 cCen  = sampleFrost(basePx, chromaBlur, flipY);
    vec3 cMidN = sampleFrost(basePx - spread * 0.5, chromaBlur, flipY);
    vec3 cNear = sampleFrost(basePx - spread, chromaBlur, flipY);

    rgb = vec3(
      cFar.r * 0.55 + cMidP.r * 0.35 + cCen.r * 0.10,
      cMidP.g * 0.20 + cCen.g * 0.60 + cMidN.g * 0.20,
      cCen.b * 0.10 + cMidN.b * 0.35 + cNear.b * 0.55
    );
  }

  // Brightness gain + luminance-preserving saturation lift
  rgb = clamp(rgb * u_gain, 0.0, 1.0);
  float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
  rgb = clamp(mix(vec3(luma), rgb, u_saturation), 0.0, 1.0);

  // Subtle internal vertical sheen so glass has gentle optical depth
  float vGrad = clamp(localPt.y / boxSize.y, 0.0, 1.0);
  float topSheen = (1.0 - vGrad) * (u_is_dark > 0.5 ? 0.05 : 0.09);
  rgb = mix(rgb, vec3(1.0), topSheen);

  // Glass surface tint
  rgb = mix(rgb, u_tint.rgb, u_tint.a);

  // Subtle outer hairline edge contour under the specular rim (refraction.ts)
  float dpr = max(u_dpr, 1.0);
  float contour = clamp(1.0 - depthIn / (0.85 * dpr), 0.0, 1.0);
  vec3 contourColor = u_is_dark > 0.5 ? vec3(1.0) : vec3(0.06, 0.09, 0.14);
  float contourAlpha = (u_is_dark > 0.5 ? 0.12 : 0.09) * contour;
  rgb = mix(rgb, contourColor, contourAlpha);

  // Directional specular rim highlight + soft inner bevel glow
  if (u_rim_shine > 0.001) {
    float lineW = 1.55 * dpr;
    float glowW = 9.0 * dpr;
    float line = clamp(1.0 - depthIn / lineW, 0.0, 1.0);
    float glow = clamp(1.0 - depthIn / glowW, 0.0, 1.0);

    float facing;
    if (u_rim_mode > 0.5) {
      // Horizontal along-rim lighting (TabBar / floating pills)
      float topBottom = abs(outDir.y);
      float diag = abs(outDir.x + outDir.y) * 0.38;
      facing = clamp(max(topBottom, diag), 0.0, 1.0);
    } else {
      // Studio diagonal key (upper-left) + reflective fill echo (lower-right)
      float key = clamp(dot(outDir, vec2(-0.7071, -0.7071)), 0.0, 1.0);
      float fill = clamp(dot(outDir, vec2(0.7071, 0.7071)), 0.0, 1.0);
      facing = max(key, 0.64 * fill);
    }

    float lit = u_rim_shine * (0.26 + 0.74 * pow(facing, 1.15))
      * max(line * line, 0.40 * glow * glow);
    rgb = mix(rgb, vec3(1.0), clamp(lit, 0.0, 0.94));
  }

  // Interactive pointer spotlight glow when pressed
  if (u_pointer.z > 0.001) {
    vec2 ptrPx = u_pointer.xy * boxSize;
    float radiusPx = max(min(boxSize.x, boxSize.y) * 1.15, 72.0 * dpr);
    float dist = length(localPt - ptrPx);
    float spot = pow(clamp(1.0 - dist / radiusPx, 0.0, 1.0), 1.8) * u_pointer.z;
    float spotStrength = u_is_dark > 0.5 ? 0.22 : 0.28;
    rgb = mix(rgb, vec3(1.0), spot * spotStrength);
  }

  frag_color = vec4(rgb, 1.0);
}
