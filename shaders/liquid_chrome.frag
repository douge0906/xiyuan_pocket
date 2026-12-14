#version 460 core
#include <flutter/runtime_effect.glsl>

// Liquid Chrome Phase Pill — Impeller GLSL port of liquid-chrome-phase-pill.tsx
// Preserves exact reflection harmonics, pearl/cream/steel/slate/peach/void palette,
// Fresnel hairline rim, frosted micro-grain, tap ripple, and press dimple.

uniform vec4 u_res;     // 0..3:  w, h (pt), theta (rad), dpr
uniform vec4 u_pill;    // 4..7:  cx, cy, halfW, halfH (pt)
uniform vec4 u_touch;   // 8..11: rippleX, rippleY (pt), age (s), press (0..1)
uniform vec4 u_touch2;  // 12..15: touchX, touchY (pt), cornerRadius (pt), mode (0=halo pill, 1=clipped surface)

out vec4 frag_color;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float lobe(float a, float sharp) {
  return pow(cos(a) * 0.5 + 0.5, sharp);
}

float sq(float x) {
  return x * x;
}

void main() {
  // FlutterFragCoord().xy is in logical coordinates when painted with FragmentShader,
  // normalized against u_res.xy.
  vec2 xy = FlutterFragCoord().xy;
  vec2 frag = xy * max(u_res.w, 1.0);
  float th = u_res.z;
  float hb = max(u_pill.w, 1.0);
  float hw = max(u_pill.z, 1.0);
  float aspect = hw / hb;
  vec2 q = (xy - u_pill.xy) / hb; // pill-local, half-height = 1

  // --- ripple (tap) ---
  float age = u_touch.z;
  vec2 rq = (u_touch.xy - u_pill.xy) / hb;
  vec2 rd = q - rq;
  float rl = length(rd) + 1e-4;
  float wave = 0.0;
  if (age >= 0.0 && age < 3.0) {
    float front = age * 3.6;
    float env = exp(-age * 1.9) * smoothstep(0.0, 0.12, age);
    wave = sin((rl - front) * 5.5) * exp(-sq((rl - front) * 0.9)) * env;
  }
  vec2 rdir = rd / rl;

  // --- press dimple ---
  float press = u_touch.w;
  vec2 tq = (u_touch2.xy - u_pill.xy) / hb;
  vec2 td = q - tq;
  float dimple = press * exp(-dot(td, td) * 1.6);

  // --- rounded-rect / capsule SDF ---
  float cr = clamp(u_touch2.z / hb, 0.15, 1.0);
  vec2 bExt = vec2(max(aspect - cr, 0.0), max(1.0 - cr, 0.0));
  vec2 aq = abs(q) - bExt;
  vec2 mq = max(aq, vec2(0.0));
  float d = length(mq) + min(max(aq.x, aq.y), 0.0) - cr;
  float px = 1.0 / (hb * max(u_res.w, 1.0));

  // --- surface normal ---
  float bevel = 0.62;
  float t = clamp(-d / bevel, 0.0, 1.0);
  float z = sqrt(max(1.0 - (1.0 - t) * (1.0 - t), 0.0));
  vec2 g = (length(mq) > 1e-5) ? normalize(mq) * sign(q) : vec2(0.0);
  vec3 n = vec3(g * (1.0 - t), z);

  // liquid wobble on normal (integer harmonics of theta -> seamless loop)
  vec2 wob = vec2(
    sin(1.9 * q.x + 1.3 * q.y + th * 2.0) + 0.6 * sin(3.1 * q.x - 2.2 * q.y - th * 3.0 + 1.7),
    cos(1.4 * q.x - 1.8 * q.y - th * 2.0 + 0.6) + 0.6 * sin(2.7 * q.x + 2.9 * q.y + th * 3.0)
  );
  n.xy += wob * 0.085 * z;
  n.xy += rdir * wave * 0.55;
  n.xy += td * dimple * 0.9;
  n = normalize(n);

  // --- warped reflection coordinates ---
  vec2 w = q;
  w.x += 0.34 * sin(1.7 * q.y + 0.8 * q.x + th) + 0.20 * sin(2.3 * q.y - 1.1 * q.x - 2.0 * th + 1.0);
  w.y += 0.30 * sin(1.1 * q.x - th + 2.0) + 0.16 * cos(1.9 * q.x + 2.0 * th);
  w += rdir * wave * 0.5;

  float A = 0.90 * w.x + 1.9 * n.x + th;
  float v = 0.90 * w.y + 1.5 * n.y;

  float s2 = sin(th) * sin(th); // 0 at phase 0, 1 at phase +-inf
  float dAmt = smoothstep(0.32, 0.96, s2);

  // exact frosted chrome palette from liquid-chrome-phase-pill.tsx
  vec3 cream = vec3(0.800, 0.770, 0.745);
  vec3 pearl = vec3(0.900, 0.885, 0.870);
  vec3 steel = vec3(0.520, 0.600, 0.720);
  vec3 slate = vec3(0.300, 0.350, 0.430);
  vec3 peach = vec3(0.880, 0.590, 0.480);
  vec3 voidc = vec3(0.012, 0.015, 0.024);

  vec3 col = mix(cream, pearl, 0.5 + 0.5 * sin(A * 2.0 + v * 1.6 + 0.8));
  col = mix(col, vec3(0.70, 0.69, 0.70), 0.35 * (0.5 + 0.5 * sin(A * 3.0 - v * 2.3 + th)));

  // peach bounce light
  float pv = exp(-sq((v - 0.35 * sin(A * 0.5 + th)) * 0.95));
  float pe = lobe(A - 0.55, 5.0) * pv;
  float pe2 = lobe(A * 2.0 + v * 1.2 - 2.4 - th, 7.0) * 0.35 * exp(-sq((v + 0.5) * 1.2));
  col = mix(col, peach, clamp(pe * 0.50 + pe2 * 0.8, 0.0, 0.7));

  // steel blue halo around the void
  float bl = lobe(A - 3.37 + 0.55 * sin(v * 1.4 + th), 2.2);
  col = mix(col, steel, bl * (0.22 + 0.55 * dAmt));
  float sl = lobe(A - 3.37 + 0.3 * sin(v * 1.9 - th), 4.5);
  col = mix(col, slate, sl * dAmt * 0.60);

  // black chrome void
  float dk = lobe(A - 3.37 + 0.26 * sin(v * 1.5 + th * 2.0) + 0.10 * sin(v * 2.6 - th), 6.5);
  dk = smoothstep(0.06, 0.92, dk) * dAmt;
  col = mix(col, voidc, dk * 0.95);

  // secondary thin blue streak inside void (chrome double reflection)
  float st = lobe(A - 3.37 - 0.25 + 0.3 * sin(v * 2.0), 60.0) * dAmt * (0.5 + 0.5 * sin(v * 2.0 + th));
  col += steel * st * 0.35;

  // lighting: soft top light + key specular
  float top = -n.y;
  col *= 0.93 + 0.13 * top;
  vec3 L = normalize(vec3(-0.35, -0.75, 0.55));
  float spec = pow(max(dot(n, L), 0.0), 18.0);
  col += vec3(1.0, 0.98, 0.95) * spec * 0.22 * (1.0 - dk * 0.5);

  // Fresnel bright hairline rim
  float rim = smoothstep(-0.20, -0.03, d);
  float rimLight = 0.55 + 0.45 * sin(atan(q.y, q.x * 0.35) - th + 1.2);
  col = mix(col, vec3(0.96, 0.95, 0.94), rim * (0.30 + 0.38 * rimLight));
  float inner = smoothstep(-0.42, -0.20, d) * (1.0 - rim);
  col *= 1.0 - inner * 0.10 * (1.0 + dk);

  // ripple glint + press shade
  col += vec3(0.9, 0.95, 1.0) * max(wave, 0.0) * 0.35;
  col *= 1.0 - dimple * 0.18;

  // frosted micro-grain
  float gr = hash21(frag + floor(th * 9.5493) * 17.0) - 0.5;
  col += gr * 0.022;

  float alpha = 1.0 - smoothstep(-px, px, d);

  if (u_touch2.w > 0.5) {
    // Clipped surface mode (transparent outside capsule)
    vec3 safeCol = max(col, vec3(0.0));
    frag_color = vec4(safeCol * alpha, alpha);
    return;
  }

  // Halo pill mode (subtle chrome halo & floor hint)
  vec3 haloTint = mix(vec3(0.80, 0.76, 0.72), vec3(0.45, 0.55, 0.75), dAmt);
  float dd = max(d, 0.0);
  float halo = exp(-dd * 2.4) * 0.055 + exp(-dd * 9.0) * 0.07;
  vec3 bg = haloTint * halo * (1.0 - alpha);
  vec2 fq = vec2(q.x, q.y - 2.9);
  float fl = exp(-sq(fq.y * 1.6)) * exp(-sq(fq.x / max(aspect * 0.8, 0.1)));
  bg += haloTint * fl * 0.020;
  bg += (hash21(frag * 1.3) - 0.5) * 0.004;

  vec3 outc = mix(bg, col, alpha);
  frag_color = vec4(max(outc, vec3(0.0)), 1.0);
}
