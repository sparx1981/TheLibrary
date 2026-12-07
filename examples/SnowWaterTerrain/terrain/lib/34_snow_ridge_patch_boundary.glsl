#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-34-snow-ridge-patch-boundary
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Smooth minimum and tetrahedral SDF normals adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Procedural alpine snow ridge & overhanging cornice crossing an explicit 2:1 LOD patch boundary (z = 0).
// Demonstrates crack-free silhouettes and exact C1-continuous analytic + SDF normals across the seam,
// a traveling grazing alpine light (animated with uTime, emphasized in uLightMode == 2),
// and toggleable patch-boundary / 2:1 stitching diagnostics via uOpen.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = pristine snow ridge; > 0.5 = patch boundary, 2:1 stitching & normal diagnostics
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = ~2.5x Macro close-up along ridge/boundary seam
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

// Quintic C2 value noise (scalar fast path for raymarch/shadow queries)
float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float a = hash(i);
  float b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0));
  float d = hash(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

// Quintic C2 value noise with exact analytic derivatives: (value, d/dx, d/dy)
vec3 noised(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  vec2 du = 30.0 * f * f * (f * (f - 2.0) + 1.0);
  float a = hash(i);
  float b = hash(i + vec2(1.0, 0.0));
  float c = hash(i + vec2(0.0, 1.0));
  float d = hash(i + vec2(1.0, 1.0));
  float k1 = b - a;
  float k2 = c - a;
  float k3 = a - b - c + d;
  return vec3(
    a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
    du.x * (k1 + k3 * u.y),
    du.y * (k2 + k3 * u.x)
  );
}

const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 R2 = mat2(1.624, 1.218, -1.218, 1.624);

float fbm4(vec2 p) {
  float acc = 0.0;
  float amp = 0.52;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    acc += amp * vnoise(q);
    q = R2 * q + vec2(17.1, -8.3);
    amp *= 0.5;
  }
  return acc;
}

float fbm3(vec2 p) {
  float v0 = vnoise(p);
  float v1 = vnoise(R * p * 2.05 + vec2(11.2, -4.7));
  float v2 = vnoise(p * 4.13 - vec2(4.7, 9.1));
  return 0.58 * v0 + 0.28 * v1 + 0.14 * v2;
}

float ridgeS(vec2 p) {
  float s = 2.0 * fbm4(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.0025);
}

vec3 fbm4D(vec2 p) {
  vec3 acc = vec3(0.0);
  float amp = 0.52;
  mat2 m = mat2(1.0, 0.0, 0.0, 1.0);
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    vec3 d = noised(q);
    acc.x += amp * d.x;
    acc.yz += amp * (d.yz * m);
    q = R2 * q + vec2(17.1, -8.3);
    m = R2 * m;
    amp *= 0.5;
  }
  return acc;
}

vec3 fbm3D(vec2 p) {
  vec3 d0 = noised(p);
  vec2 q1 = R * p * 2.05 + vec2(11.2, -4.7);
  vec3 d1 = noised(q1);
  vec2 q2 = p * 4.13 - vec2(4.7, 9.1);
  vec3 d2 = noised(q2);
  vec2 g = 0.58 * d0.yz + 0.28 * 2.05 * (d1.yz * R) + 0.14 * 4.13 * d2.yz;
  return vec3(0.58 * d0.x + 0.28 * d1.x + 0.14 * d2.x, g);
}

vec3 ridgeD(vec2 p) {
  vec3 f = fbm4D(p);
  float s = 2.0 * f.x - 1.0;
  float a = sqrt(s * s + 0.0025);
  float val = 1.0 - a;
  float dr = -2.0 * s / a;
  return vec3(val, dr * f.yz);
}

vec2 smoothstepD(float a, float b, float x) {
  float t = sat((x - a) / (b - a));
  float v = t * t * (3.0 - 2.0 * t);
  float dv = (x > a && x < b) ? (6.0 * t * (1.0 - t) / (b - a)) : 0.0;
  return vec2(v, dv);
}

const float UNIT = 8.0, FAR = 1200.0, SLOPE = 4.2, HAZE = 1550.0;

// Winding alpine divide spine(z) with organic wind-carved meander crossing z = 0 patch boundary
float spine(float z) {
  return 6.2 * sin(z * 0.034) + 2.4 * sin(z * 0.085 + 0.4) + 0.95 * sin(z * 0.19 - 0.8);
}
float dSpine(float z) {
  return 6.2 * 0.034 * cos(z * 0.034) + 2.4 * 0.085 * cos(z * 0.085 + 0.4) + 0.95 * 0.19 * cos(z * 0.19 - 0.8);
}

// Graceful alpine ridge elevation along z
float crest(float z) {
  float nz = vnoise(vec2(z * 0.040, 9.3));
  return 44.0 + 9.0 * sin(z * 0.024 + 0.15) + 3.2 * cos(z * 0.058) + 6.5 * nz;
}
vec2 crestD(float z) {
  vec3 nz = noised(vec2(z * 0.040, 9.3));
  float h = 44.0 + 9.0 * sin(z * 0.024 + 0.15) + 3.2 * cos(z * 0.058) + 6.5 * nz.x;
  float dh = 9.0 * 0.024 * cos(z * 0.024 + 0.15) - 3.2 * 0.058 * sin(z * 0.058) + 6.5 * 0.040 * nz.y;
  return vec2(h, dh);
}

// Fast distance-only heightfield for raymarching and soft shadows (exact match to heightD().x)
float height(vec2 p) {
  float sp = spine(p.y);
  float d = p.x - sp;
  float ad = sqrt(d * d + 7.5);

  float sideT = band(-5.0, 5.0, d);
  float wInv = mix(1.0 / 54.0, 1.0 / 26.0, sideT);
  float flank = exp(-ad * wInv);
  float hRockBase = crest(p.y) * flank;

  // Distant encircling alpine peaks (skip outer-range FBM when ad <= 60m)
  float ridgelet = 0.0;
  if (ad > 60.0) {
    float rMask = band(60.0, 200.0, ad);
    float rFbm = fbm4(p * 0.0056);
    float rAmp = 52.0 + 88.0 * rFbm * rFbm;
    float rCenter = 230.0 + 52.0 * sin(0.013 * p.y);
    float rArg = (ad - rCenter) / 82.0;
    ridgelet = rMask * rAmp * exp(-rArg * rArg);
  }

  // Steep alpine couloir ribs & fractured granite buttresses on both flanks
  float ribSide = band(-20.0, 2.0, d);
  float ribs = (1.3 + 2.5 * ribSide) * ridgeS(p * vec2(0.11, 0.070));

  float leeFlutes = 0.0;
  if (d > 1.5) {
    float leeSide = band(1.5, 26.0, d);
    leeFlutes = 3.6 * leeSide * ridgeS(p * vec2(0.075, 0.16));
  }

  float hBroad = 13.5 * fbm4(p * 0.0135);

  // Wind-carved sastrugi snow dunes sweeping right up to the cornice crest (d in [-46, 3.2])
  float sastrugi = 0.0;
  float sMicro = 0.0;
  if (d > -46.0 && d < 3.2) {
    float windN = fbm3(p * vec2(0.22, 0.048));
    float sBand = band(0.28, 0.74, windN);
    float sMask = band(-46.0, -6.0, d) * (1.0 - band(-0.8, 3.2, d));
    sastrugi = 0.78 * sBand * sBand * sMask;
    float windMicro = fbm3(p * vec2(0.62, 0.14) + vec2(3.7, -2.1));
    sMicro = 0.24 * band(0.30, 0.72, windMicro) * sMask;
  }

  // Leeward wind-slab pillows
  float leeSlab = 0.0;
  if (d > 4.0) {
    float slabMask = band(4.0, 26.0, d);
    float slabPat = fbm3(p * 0.10) + 0.24 * ridgeS(p * vec2(0.16, 0.075));
    leeSlab = 2.1 * slabMask * slabPat;
  }

  return 0.28 + hRockBase + ridgelet + ribs + leeFlutes + hBroad
       + sastrugi + sMicro + leeSlab;
}

// Exact height along the ridge spine (d == 0), avoiding skipped outer/leeward noise terms
float spineHeight(float z) {
  vec2 p = vec2(spine(z), z);
  float ad = sqrt(7.5);
  float wInv = mix(1.0 / 54.0, 1.0 / 26.0, 0.5);
  float hRockBase = crest(z) * exp(-ad * wInv);
  float ribs = (1.3 + 2.5 * band(-20.0, 2.0, 0.0)) * ridgeS(p * vec2(0.11, 0.070));
  float hBroad = 13.5 * fbm4(p * 0.0135);
  float windN = fbm3(p * vec2(0.22, 0.048));
  float sBand = band(0.28, 0.74, windN);
  float sMask = 1.0 - band(-0.8, 3.2, 0.0);
  float sastrugi = 0.78 * sBand * sBand * sMask;
  float windMicro = fbm3(p * vec2(0.62, 0.14) + vec2(3.7, -2.1));
  float sMicro = 0.24 * band(0.30, 0.72, windMicro) * sMask;
  return 0.28 + hRockBase + ribs + hBroad + sastrugi + sMicro;
}

// Exact analytic-gradient heightfield evaluated once per pixel at final surface hit
vec3 heightD(vec2 p) {
  float sp = spine(p.y);
  float dsp = dSpine(p.y);
  float d = p.x - sp;
  vec2 gradD = vec2(1.0, -dsp);

  float ad = sqrt(d * d + 7.5);
  vec2 gradAd = (d / ad) * gradD;

  vec2 sideT = smoothstepD(-5.0, 5.0, d);
  float wInv = mix(1.0 / 54.0, 1.0 / 26.0, sideT.x);
  vec2 gradWInv = (1.0 / 26.0 - 1.0 / 54.0) * sideT.y * gradD;

  float u = ad * wInv;
  vec2 gradU = gradAd * wInv + ad * gradWInv;
  float flank = exp(-u);
  vec2 gradFlank = -flank * gradU;

  vec2 cr = crestD(p.y);
  float hRockBase = cr.x * flank;
  vec2 gradRockBase = vec2(0.0, cr.y) * flank + cr.x * gradFlank;

  vec2 rMask = smoothstepD(60.0, 200.0, ad);
  vec3 rFbm = fbm4D(p * 0.0056);
  float rAmp = 52.0 + 88.0 * rFbm.x * rFbm.x;
  vec2 gradRAmp = 88.0 * 2.0 * rFbm.x * 0.0056 * rFbm.yz;
  float rCenter = 230.0 + 52.0 * sin(0.013 * p.y);
  float rArg = (ad - rCenter) / 82.0;
  vec2 gradRArg = (gradAd - vec2(0.0, 52.0 * 0.013 * cos(0.013 * p.y))) / 82.0;
  float rEnv = exp(-rArg * rArg);
  vec2 gradREnv = -2.0 * rArg * rEnv * gradRArg;
  float ridgelet = rMask.x * rAmp * rEnv;
  vec2 gradRidgelet = rMask.y * gradAd * rAmp * rEnv
                    + rMask.x * gradRAmp * rEnv
                    + rMask.x * rAmp * gradREnv;

  vec2 ribSide = smoothstepD(-20.0, 2.0, d);
  vec2 ribScale = vec2(0.11, 0.070);
  vec3 ribN = ridgeD(p * ribScale);
  float ribGain = 1.3 + 2.5 * ribSide.x;
  float ribs = ribGain * ribN.x;
  vec2 gradRibs = (2.5 * ribSide.y * gradD) * ribN.x + ribGain * (ribN.yz * ribScale);

  vec2 leeSide = smoothstepD(1.5, 26.0, d);
  vec2 fluteScale = vec2(0.075, 0.16);
  vec3 fluteN = ridgeD(p * fluteScale);
  float leeFlutes = 3.6 * leeSide.x * fluteN.x;
  vec2 gradFlutes = 3.6 * (leeSide.y * gradD * fluteN.x + leeSide.x * (fluteN.yz * fluteScale));

  vec3 broadN = fbm4D(p * 0.0135);
  float hBroad = 13.5 * broadN.x;
  vec2 gradBroad = 13.5 * 0.0135 * broadN.yz;

  vec2 windScale = vec2(0.22, 0.048);
  vec3 windN = fbm3D(p * windScale);
  vec2 sBand = smoothstepD(0.28, 0.74, windN.x);
  vec2 sWindMask = smoothstepD(-46.0, -6.0, d);
  vec2 sCrestFade = smoothstepD(-0.8, 3.2, d);
  float sMask = sWindMask.x * (1.0 - sCrestFade.x);
  vec2 gradSMask = (sWindMask.y * (1.0 - sCrestFade.x) - sWindMask.x * sCrestFade.y) * gradD;
  float sastrugi = 0.78 * sBand.x * sBand.x * sMask;
  vec2 gradSastrugi = 0.78 * (2.0 * sBand.x * sBand.y * (windN.yz * windScale) * sMask + sBand.x * sBand.x * gradSMask);

  vec2 windMicroScale = vec2(0.62, 0.14);
  vec3 windMicro = fbm3D(p * windMicroScale + vec2(3.7, -2.1));
  vec2 smBand = smoothstepD(0.30, 0.72, windMicro.x);
  float sMicro = 0.24 * smBand.x * sMask;
  vec2 gradSMicro = 0.24 * (smBand.y * (windMicro.yz * windMicroScale) * sMask + smBand.x * gradSMask);

  vec2 slabMask = smoothstepD(4.0, 26.0, d);
  vec3 slabFbm = fbm3D(p * 0.10);
  vec2 slabRScale = vec2(0.16, 0.075);
  vec3 slabR = ridgeD(p * slabRScale);
  float slabPat = slabFbm.x + 0.24 * slabR.x;
  vec2 gradSlabPat = 0.10 * slabFbm.yz + 0.24 * (slabR.yz * slabRScale);
  float leeSlab = 2.1 * slabMask.x * slabPat;
  vec2 gradLeeSlab = 2.1 * (slabMask.y * gradD * slabPat + slabMask.x * gradSlabPat);

  float hTotal = 0.28 + hRockBase + ridgelet + ribs + leeFlutes + hBroad
               + sastrugi + sMicro + leeSlab;
  vec2 gradTotal = gradRockBase + gradRidgelet + gradRibs + gradFlutes + gradBroad
                 + gradSastrugi + gradSMicro + gradLeeSlab;
  return vec3(hTotal, gradTotal);
}

// Wind-sculpted overhanging snow cornice lip with organic scalloped flutes across z = 0
float clearance(vec3 p) {
  float ground = p.y - height(p.xz);
  float d = p.x - spine(p.z);
  if (d < -4.5 || d > 9.8 || p.y > 88.0 || ground > 3.6 || ground < -2.8) return ground;
  float top = spineHeight(p.z);
  float scallop = 0.72 + 0.44 * fbm3(vec2(p.z * 0.13, 2.7)) + 0.14 * sin(p.z * 0.34);
  float reach = 3.65 * scallop;
  float lipWave = 0.42 + 0.12 * sin(p.z * 0.25 + 1.1);
  vec2 a = vec2((d - reach * 0.44) / (reach * 0.58),
                (p.y - top + lipWave + 0.07 * d) / (0.64 * (0.90 + 0.12 * scallop)));
  float lip = (length(a) - 1.0) * 0.72;
  return smin(ground, lip, 0.44);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT)
vec3 corniceNormal(vec3 p, float e) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * clearance(p + k.xyy * e) +
    k.yyx * clearance(p + k.yyx * e) +
    k.yxy * clearance(p + k.yxy * e) +
    k.xxx * clearance(p + k.xxx * e)
  );
}

// Continuous surface normal & smooth cornice blend factor (zero hard boolean seams or blotches)
vec3 surfaceNormal(vec3 p, float footprint, out float lipWeight) {
  vec3 hd = heightD(p.xz);
  vec3 analyticN = normalize(vec3(-hd.y, 1.0, -hd.z));
  float groundGap = p.y - hd.x;
  float d = p.x - spine(p.z);
  float inBand = band(-0.5, 1.2, d) * (1.0 - band(6.5, 8.5, d));
  lipWeight = band(0.02, 0.36, groundGap) * inBand;
  if (lipWeight <= 0.001) return analyticN;
  float e = max(0.035, footprint * 0.9);
  vec3 sdfN = corniceNormal(p, e);
  return normalize(mix(analyticN, sdfN, lipWeight));
}

// 2:1 balanced quadtree patch & edge-stitching overlay (uOpen > 0.5)
vec4 patchOverlay(vec2 q, float px, vec3 p) {
  float lineW = max(0.045, 1.55 * px);

  // Primary LOD transition boundary at z = 0.0 (Fine LOD z < 0 | Coarse LOD z > 0)
  float seamDist = abs(q.y);
  float seamCore = 1.0 - smoothstep(lineW * 0.85, lineW * 2.15, seamDist);
  float seamGlow = exp(-sq(seamDist / max(0.28, 3.2 * px))) * 0.52;

  // 2:1 balanced quadtree patch macro-grid: 12m patches on fine side (z < 0), 24m on coarse side (z > 0)
  float patchSize = (q.y < 0.0) ? 12.0 : 24.0;
  vec2 gp = abs(fract(q / patchSize + 0.5) - 0.5) * patchSize;
  float patchDist = min(gp.x, gp.y);
  float patchFade = 1.0 - band(40.0, 160.0, length(q));
  float patchLine = (1.0 - smoothstep(lineW * 0.70, lineW * 1.70, patchDist)) * patchFade;

  // Underlying vertex mesh wireframe: 1.5m quads (z < 0) -> 2:1 stitching strip [-1.5, 0] -> 3.0m quads (z > 0)
  float fineCell = 1.5;
  float coarseCell = 3.0;
  float meshW = max(0.028, 1.25 * px);

  float meshDist;
  if (q.y >= 0.0) {
    vec2 gc = abs(fract(q / coarseCell + 0.5) - 0.5) * coarseCell;
    meshDist = min(gc.x, gc.y);
  } else if (q.y <= -fineCell) {
    vec2 gf = abs(fract(q / fineCell + 0.5) - 0.5) * fineCell;
    meshDist = min(gf.x, gf.y);
  } else {
    float fx = fract(q.x / coarseCell);
    float fz = -q.y / fineCell;
    float dX = min(fx, 1.0 - fx) * coarseCell;
    float dZ = min(fz, 1.0 - fz) * fineCell;
    float dDiag = abs(fz - (1.0 - abs(2.0 * fx - 1.0))) * (fineCell * 0.7071);
    meshDist = min(min(dX, dZ), dDiag);
  }
  float meshFade = 1.0 - band(16.0, 68.0, length(q));
  float meshLine = (1.0 - smoothstep(meshW * 0.55, meshW * 1.45, meshDist)) * 0.55 * meshFade;

  // Continuous iso-elevation contours crossing z = 0 to prove unbroken slope & height
  float elevRing = abs(fract(p.y * 0.25 + 0.5) - 0.5) * 4.0;
  float elevLine = (1.0 - smoothstep(meshW * 0.6, meshW * 1.5, elevRing)) * exp(-sq(q.y / 9.0)) * 0.40;

  vec3 fineTint = vec3(0.10, 0.46, 0.82);
  vec3 coarseTint = vec3(0.86, 0.46, 0.12);
  vec3 zoneTint = (q.y < 0.0) ? fineTint : coarseTint;
  vec3 wireCol = (q.y < 0.0) ? vec3(0.10, 0.32, 0.58) : vec3(0.55, 0.28, 0.08);

  vec3 col = zoneTint * 0.48;
  float alpha = 0.12 * meshFade;

  col = mix(col, wireCol, meshLine);
  alpha = max(alpha, meshLine * 0.78);

  col = mix(col, vec3(0.88, 0.68, 0.14), elevLine);
  alpha = max(alpha, elevLine * 0.85);

  col = mix(col, vec3(0.95, 0.48, 0.08), patchLine);
  alpha = max(alpha, patchLine * 0.90);

  vec3 seamCol = vec3(0.06, 0.86, 0.96);
  col = mix(col, seamCol, sat(seamCore + seamGlow));
  alpha = max(alpha, sat(seamCore * 0.98 + seamGlow));

  return vec4(col, sat(alpha));
}

vec3 material(vec3 p, vec3 N, float px, out float rockMask) {
  vec2 q = p.xz;
  float d = q.x - spine(q.y);
  float steep = 1.0 - N.y;
  // Windward snow slope & crest stay pure wind-sculpted snow; exposed granite ribs emerge on steep leeward couloirs & distant peak faces
  float snowEdgeNoise = 0.10 * fbm3(q * 0.52) + 0.045 * fbm3(q * 1.85) + 0.02 * vnoise(q * 5.2);
  float leeSignal = band(2.2, 9.5, d) * steep + snowEdgeNoise - 0.34;
  float distSignal = band(65.0, 140.0, abs(d)) * steep + snowEdgeNoise * 0.6 - 0.39;

  float ribNoise = ridgeS(q * vec2(0.18, 0.11));
  float leeCrag = band(0.025, 0.065, leeSignal) * band(0.36, 0.50, ribNoise);
  float distCrag = band(0.03, 0.085, distSignal) * band(0.36, 0.54, ribNoise);
  rockMask = sat(max(leeCrag, distCrag));

  // Tilted, distance-faded granite bedding (zero horizontal stripes on distant peaks)
  float strataFade = 1.0 - band(0.06, 0.16, px);
  float strata = 0.5 + 0.5 * sin(p.y * 1.35 + q.x * 0.14 - q.y * 0.09 + 4.2 * fbm3(q * 0.18));
  float rockGrain = fbm4(q * 0.52);
  vec3 slateDark = vec3(0.068, 0.074, 0.090);
  vec3 graniteWarm = vec3(0.22, 0.20, 0.19);
  vec3 granite = mix(slateDark, graniteWarm, 0.68 * rockGrain + 0.32 * strata) * (0.84 + 0.20 * mix(0.5, strata, strataFade));
  vec3 snowCol = mix(vec3(0.82, 0.89, 0.96), vec3(0.96, 0.97, 0.99), fbm3(q * 0.16));
  return mix(snowCol, granite, rockMask);
}

vec3 sky(vec3 v, vec3 sun, float sIntensity) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.030, 0.122, 0.37);
  vec3 horizon = vec3(0.68, 0.78, 0.89);
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.46));
  c += vec3(0.48, 0.30, 0.14) * sIntensity * pow(max(s, 1e-6), 7.0) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.062);
  q = R * q * vec2(0.70, 1.55) + vec2(56.0, 2.0);
  float cloud = 0.66 * fbm4(q * 0.78) + 0.22 * fbm4(q * 2.7) + 0.12 * vnoise(q * 10.5);
  float vapor = band(0.50, 0.68, cloud) * band(0.01, 0.16, y);
  vec3 cloudCol = mix(vec3(0.52, 0.62, 0.75), vec3(1.22, 1.15, 1.04), band(0.48, 0.68, cloud));
  c = mix(c, cloudCol, vapor * 0.80);
  c += vec3(0.52, 0.34, 0.16) * sIntensity * pow(max(s, 1e-6), 28.0)
     + vec3(2.8, 2.3, 1.8) * sIntensity * band(0.99965, 0.99995, s);
  return c;
}

vec3 spindrift(vec3 eye, vec3 v, float maxT, vec3 sun, float beamZ, float beamBoost) {
  float tStart = 18.0;
  float endT = min(maxT, 175.0);
  if (endT <= tStart) return vec3(0.0);
  float cosT = dot(v, sun);
  float forward = 0.35 + 1.35 * pow(max(sat(cosT), 1e-6), 4.0);
  vec3 acc = vec3(0.0);
  const int STEPS = 8;
  float dt = (endT - tStart) / float(STEPS);
  for (int i = 0; i < STEPS; i++) {
    float s = tStart + (float(i) + 0.5) * dt;
    vec3 p = eye + v * s;
    float d = p.x - spine(p.z);
    if (d > -1.0 && d < 22.0) {
      float top = height(vec2(spine(p.z), p.z));
      float dy = p.y - (top + 1.1 + 0.13 * d);
      float plume = exp(-sq(dy / (2.0 + 0.15 * d))) * band(-0.8, 3.8, d) * (1.0 - band(7.5, 22.0, d));
      float wisps = band(0.38, 0.78, fbm3(vec2(p.z * 0.08, p.x * 0.16 - p.y * 0.12)));
      float beam = 0.50 + beamBoost * exp(-sq((p.z - beamZ) / 13.0));
      acc += vec3(1.04, 1.01, 0.97) * forward * plume * wisps * beam * 0.0075 * dt;
    }
  }
  return acc;
}

// ACES fitted transform (Stephen Hill / Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  int camMode = (uCamMode != 0) ? uCamMode : uView;
  int lightMode = (uLightMode != 0) ? uLightMode : uLight;
  float openDiag = smoothstep(0.15, 0.50, max(uOpen, (uDebug == 1) ? 1.0 : 0.0));
  bool neutral = (lightMode == 1);

  // Seamless 3.0-second loop: phase = 0.4 at hero uTime = 1.2 -> animAngle = 0.0
  float phase = fract(uTime / 3.0);
  float animAngle = TAU * (phase - 0.4);

  float seamCrestY = crest(0.0);

  // Three-quarter alpine vantage on the sweeping windward snow slope looking across the
  // corniced crest and the z = 0 patch boundary. Macro frames the sastrugi, crest & seam cleanly.
  vec3 eye, look;
  if (camMode == 1) {
    eye = vec3(-9.5, seamCrestY + 2.4, -10.2);
    look = vec3(1.6, seamCrestY - 0.65, 0.5);
  } else if (camMode == 2) {
    eye = vec3(24.0, seamCrestY + 8.5, 40.0);
    look = vec3(-1.0, seamCrestY - 2.5, -2.0);
  } else {
    eye = vec3(-22.0, seamCrestY + 8.0, -35.0);
    look = vec3(2.8, seamCrestY - 2.0, 5.5);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(f + 0.50 * (uv.x * right + uv.y * up));

  // Traveling grazing light: sun azimuth sweeps smoothly across the ridge while a cloud-gap
  // grazing light corridor glides from z = -22m through z = 0.0 (at t=1.2) to z = +22m.
  float sweepSin = sin(animAngle);
  float sweepCos = cos(animAngle);
  float beamZ = 22.0 * sweepSin;
  vec3 sun;
  float baseSunWeight = 0.55;
  float beamBoost = 0.78;
  if (lightMode == 1) {
    sun = normalize(vec3(-0.78, 0.36, -0.51));
    baseSunWeight = 1.0;
    beamBoost = 0.0;
  } else if (lightMode == 2) {
    // Grazing mode: ultra-low raking winter sun sweeping right across sastrugi & patch seam
    float az = -2.15 + 0.65 * sweepSin;
    float el = 0.16 + 0.03 * sweepCos;
    sun = normalize(vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el)));
    baseSunWeight = 0.28;
    beamBoost = 1.45;
  } else if (lightMode == 3) {
    // Backlit silhouette / rim mode: sun behind the ridge illuminating cornice SSS & spindrift
    sun = normalize(vec3(0.54 + 0.22 * sweepSin, 0.20, 0.81));
    baseSunWeight = 0.75;
    beamBoost = 0.55;
  } else {
    // Hero mode: low crisp winter sun raking windward sastrugi & crest + traveling sunbeam
    float az = -2.36 + 0.52 * sweepSin;
    float el = 0.24 + 0.03 * sweepCos;
    sun = normalize(vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el)));
    baseSunWeight = 0.45;
    beamBoost = 0.90;
  }

  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 155.0;
  float rise = v.y;
  float above = eye.y - ceiling;
  if (above > 0.0) {
    t = rise < 0.0 ? above / -rise : FAR + 1.0;
  }

  int maxSteps = uReference ? 1800 : 1000;
  float stepMul = uReference ? 0.42 : 0.90;
  for (int i = 0; i < 1800; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && rise >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    gap = clearance(p);
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float hitEps = max(0.004, t * 0.0008);
    float minStep = 0.40 * hitEps;
    float boundStep = gap / (0.22 + max(0.0, -v.y) + (uReference ? SLOPE * 1.65 : SLOPE) * length(v.xz));
    t += max(minStep, min(boundStep * stepMul, FAR * 0.012));
  }

  vec3 sunCol = lightMode == 1 ? vec3(1.52)
              : lightMode == 2 ? vec3(2.45, 1.62, 0.94)
              : lightMode == 3 ? vec3(2.10, 1.72, 1.30)
                               : vec3(2.05, 1.68, 1.24);
  vec3 skyAmb = lightMode == 1 ? vec3(0.32)
              : lightMode == 2 ? vec3(0.13, 0.24, 0.48)
                               : vec3(0.15, 0.29, 0.56);
  vec3 bounceCol = lightMode == 1 ? vec3(0.24) : vec3(0.20, 0.27, 0.38);

  float skySunGain = neutral ? 0.25 : 1.0;
  vec3 color = sky(v, sun, skySunGain);
  float primaryT = FAR;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (clearance(pm) > 0.0) lo = m;
      else t = m;
    }
    primaryT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0001, t / max(1.0, uResolution.y));

    float lipWeight = 0.0;
    vec3 normal = surfaceNormal(p, footprint, lipWeight);
    float rockMask = 0.0;
    vec3 baseAlb = material(p, normal, footprint, rockMask);
    vec3 albedo = mix(baseAlb, vec3(0.93, 0.96, 0.99), lipWeight * (1.0 - 0.7 * rockMask));
    float isSnow = 1.0 - rockMask;

    // Multi-band Nyquist-filtered world-space micro-normals (crisp wind-ripples + stratified rock fractures)
    float s1 = 0.44;
    float s2 = 0.13;
    float s3 = 0.038;
    float f1 = 1.0 - band(0.12, 0.78, footprint / s1);
    float f2 = 1.0 - band(0.12, 0.78, footprint / s2);
    float f3 = 1.0 - band(0.10, 0.72, footprint / s3);

    vec3 nBand1 = noised(q / s1 + vec2(p.y * 0.35, 0.0));
    vec3 nBand2 = noised(q / s2 + vec2(p.y * 0.65, 1.7));
    vec3 nBand3 = noised(q / s3 + vec2(3.1, -2.4));

    vec2 snowPerturb = f1 * 0.16 * nBand1.yz + f2 * 0.12 * nBand2.yz + f3 * 0.075 * nBand3.yz;

    // Angular stratified granite cleavage & joint fractures on exposed rock outcrops
    vec3 rockJointD = ridgeD(q * 0.90 + vec2(0.0, p.y * 0.45));
    vec3 rockFineD = fbm3D(q * 2.8 + vec2(p.y * 0.8, 4.2));
    vec2 rockPerturb = f1 * 0.36 * rockJointD.yz + f2 * 0.26 * rockFineD.yz + f3 * 0.14 * nBand3.yz;

    vec2 microPerturb = mix(snowPerturb, rockPerturb, rockMask);
    normal = normalize(normal + vec3(microPerturb.x, 0.0, microPerturb.y));

    float grainMod = 0.91 + 0.13 * nBand1.x + 0.07 * (nBand2.x - 0.5) * f2 + 0.06 * (nBand3.x - 0.5) * f3;
    float rockCrevice = 1.0 - 0.30 * rockMask * (1.0 - rockJointD.x) * f1;
    albedo *= grainMod * rockCrevice;

    // Soft self-shadowing (prompt.md H.4: res = min(res, k*g/reach); open-air step scales with reach)
    float vis = 1.0;
    float reach = 0.08;
    vec3 shadowOrigin = p + normal * 0.04;
    float shadowK = (lightMode == 2) ? 11.0 : 8.5;
    for (int i = 0; i < 48; i++) {
      vec3 a = shadowOrigin + sun * reach;
      float g = clearance(a);
      if (g <= 0.0) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shadowK * g / reach);
      if (vis < 0.005 || reach > 95.0) break;
      reach += clamp(g * 0.50, 0.04 + 0.015 * reach, 0.45 + 0.14 * reach);
    }
    vis = sat(vis);

    // Traveling grazing sunbeam sweeping across the z = 0 patch boundary
    float beamEnvelope = exp(-sq((q.y - beamZ) / 12.0));
    float beamCross = exp(-sq((q.x - spine(q.y)) / 42.0));
    float grazingGain = baseSunWeight + beamBoost * beamEnvelope * beamCross;

    float nd = max(dot(normal, sun), 0.0);
    float directGate = band(0.0, 0.12, nd);
    float shadowTerm = vis * directGate;
    vec3 illum = skyAmb * (0.44 + 0.56 * normal.y)
               + bounceCol * (0.50 - 0.50 * normal.y)
               + sunCol * nd * vis * grazingGain;

    // Physical thickness-attenuated glacial-blue SSS through thin snow crests & cornice overhangs
    float dCrest = q.x - spine(q.y);
    float thinWindward = exp(-max(0.0, 1.4 - dCrest) * 0.48);
    float thinLeeward = exp(-max(0.0, dCrest - 2.6) * 0.58);
    float reliefThick = 0.65 + 0.35 * fbm3(vec2(q.y * 0.24, q.x * 0.38));
    float crestCurve = band(0.15, 0.92, normal.y * 0.5 + 0.5) * (0.45 + 0.55 * lipWeight);
    float backPhase = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 2.6);
    float sssGain = (lightMode == 3) ? 0.56 : 0.26;
    float sssLip = thinWindward * thinLeeward * reliefThick * crestCurve * backPhase * (1.0 - 0.40 * shadowTerm) * sssGain * isSnow;
    color = albedo * illum + (neutral ? vec3(0.24) : vec3(0.09, 0.31, 0.56)) * sssLip;

    // Direct sun specular & crisp snow crystal sparkle strictly gated by N.L > 0
    vec3 halfV = normalize(sun - v);
    float specPow = mix(22.0, 46.0, isSnow);
    float specGain = mix(0.10, 0.38, isSnow);
    float spec = pow(max(dot(normal, halfV), 0.0), specPow) * shadowTerm * grazingGain * specGain;
    float glintMask = band(0.72, 0.92, vnoise(q * 13.5)) * (1.0 - band(0.04, 0.28, footprint));
    float glint = pow(max(dot(normal, halfV), 0.0), 96.0) * glintMask * isSnow * shadowTerm * grazingGain * 0.72;
    color += sunCol * (spec + glint);

    if (openDiag > 0.001) {
      vec4 ov = patchOverlay(q, footprint, p);
      float lightShade = 0.58 + 0.42 * sat(nd * shadowTerm * grazingGain + 0.25);
      color = mix(color, ov.rgb * lightShade, ov.a * openDiag);
    }

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.56, 0.68, 0.82), sky(vec3(v.x, 0.03, v.z), sun, skySunGain) * 0.90, 0.65);
    color = mix(color, fogCol, haze);

    if (uDebug == 2) {
      color = normal * 0.5 + 0.5;
    }
  } else if (uDebug == 2) {
    color = vec3(0.0);
  }

  if (uDebug != 2) {
    if (!neutral) {
      color += spindrift(eye, v, primaryT, sun, beamZ, beamBoost);
    }
    color = aces(color * 1.02);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }

  fragColor = vec4(outCol, 1.0);
}
