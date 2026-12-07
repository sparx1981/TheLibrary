#version 300 es
// Study 43: Willow Carr on an Oxbow Bar — Multi-Layer Depth Impostors (Separated Local Depth Slices)
// Hash functions adapted from David Hoskins, Hash without Sine (MIT): https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT): https://github.com/TheRealMJP/BakingLab
// Procedural shader-time analog of layered depth impostors (after Schaufler 1998 & Shade et al. 1998); no baked textures or hardware instancing.
precision highp float;
precision highp int;

// World coordinates in metres; +Y up.
// Uniforms:
//   uResolution : viewport pixels (standalone hero renders when only uResolution is set)
//   uTime       : seconds; seamless 3.0s loop (weeping frond wave, oxbow water ripples, mist; hero at t=1.2)
//   uOpen       : >0.5 splits screen left=7-slice layered impostor / right=14-slice reference stack
//   uView       : 0=hero oxbow bar & reflective water, 1=close-up beneath weeping curtain & trunk, 2=reverse oxbow bend
//   uCamMode    : 1=close-up when uView==0
//   uLight      : 0=luminous misty morning golden sun, 1=high daylight, 2=low dawn grazing light
//   uLightMode  : 0=default, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug      : 0=beauty,
//                 1=depth-slice mechanism (front-to-back spectral ramp cyan->lime->gold->magenta per slice; ivory=3D trunks),
//                 2=placement & landform (oxbow bathymetry/point-bar/bank contours, DDA grid, root rings, slice coverage heatmap)
//   uSlide      : lateral camera translation in metres (demonstrates parallax between front/rear slices and 3D trunks)
//   uReference  : !=0 doubles local depth-slice stack (7->14 slices) & uses finer terrain traversal
//   uEye,uTarget: custom world-space camera when length(uEye - uTarget) > 0.001
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uView, uLight, uDebug, uLightMode, uCamMode, uReference;
uniform float uSlide;
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 580.0;
const float SLOPE = 2.4;
const float HAZE = 300.0;
const float CELL = 8.0;
const float WATER_Y = 0.0;

const vec3 EYE = vec3(1.5, 2.20, -6.2);
const vec3 LOOK = vec3(1.6, 2.45, 22.0);
const vec3 CLOSE_EYE = vec3(-0.8, 1.80, 4.6);
const vec3 CLOSE_LOOK = vec3(-6.4, 2.35, 12.6);
const vec3 REV_EYE = vec3(11.5, 3.2, 47.0);
const vec3 REV_LOOK = vec3(-2.5, 2.2, 12.0);

const vec3 SUN_HERO = vec3(-0.66, 0.36, 0.65);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// David Hoskins, Hash without Sine (MIT)
float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}
vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}
float hash13(vec3 p3) {
  p3 = fract(p3 * 0.1031);
  p3 += dot(p3, p3.zyx + 31.32);
  return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p), f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + 1.0), f.x), f.y);
}
float vnoise3(vec3 p) {
  vec3 i = floor(p), f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float n000 = hash13(i);
  float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
  float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
  float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
  float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
  float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
  float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
  float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
  float nx00 = mix(n000, n100, f.x);
  float nx10 = mix(n010, n110, f.x);
  float nx01 = mix(n001, n101, f.x);
  float nx11 = mix(n011, n111, f.x);
  return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

const mat2 ROT2 = mat2(0.8, 0.6, -0.6, 0.8);
float fbm(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = ROT2 * p * 2.03 + 17.1;
  s += 0.26 * vnoise(p);
  p = ROT2 * p * 2.05 - 9.4;
  s += 0.14 * vnoise(p);
  p = ROT2 * p * 2.07 + 4.3;
  s += 0.08 * vnoise(p);
  return s;
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fbm(p) - 1.0); }

// Sinuous oxbow channel centerline & width
float oxbowCenterX(float z) {
  return 7.8 + 10.5 * sin(z * 0.032 - 0.55) + 4.2 * sin(z * 0.072 + 1.15);
}
float oxbowHalfWidth(float z) {
  return 8.5 + 2.4 * sin(z * 0.044 + 0.8) + 1.4 * (vnoise(vec2(z * 0.05, 4.2)) - 0.5);
}

// True bed/bar substrate elevation (metres; <0 is submerged oxbow channel bed)
// Builds a wide, gently shelving, irregular silty point-bar bench with protruding sand fingers & low submerged shoal bars!
float substrate(vec2 p) {
  float cx = oxbowCenterX(p.y);
  float hw = oxbowHalfWidth(p.y);
  float dx = p.x - cx;
  // Multi-scale organic shoreline scalloping & downstream-angled point-bar sand fingers
  vec2 flowP = vec2(p.x * 0.22 - p.y * 0.09, p.y * 0.13);
  float fingerMacro = fbm(flowP + vec2(4.1, 1.7)) - 0.5;
  float fingerMid = fbm(flowP * 2.4 + vec2(-2.3, 6.8)) - 0.5;
  float bankWarp = 2.8 * fingerMacro + 1.15 * fingerMid;
  float distFromBank = abs(dx) - hw + bankWarp;

  float isPointBar = 1.0 - band(-2.0, 2.0, dx);
  // Gently shelving asymmetric river bed: very shallow shoal apron on point bar side (dx<0), deeper thalweg toward outer bank
  float thalwegShift = (dx - hw * 0.22) / (hw * 1.08);
  float channelDepth = -1.45 * (1.0 - sq(sat(abs(thalwegShift)))) - 0.12;

  // Protruding low sand fingers, braided submerged silt shoals (-0.25m..+0.12m) & shallow embayments along the point bar!
  float shoalZone = band(-6.5, 0.8, distFromBank) * (1.0 - band(1.4, 7.2, distFromBank)) * isPointBar;
  float sandFingers = (0.46 * fingerMacro + 0.28 * fingerMid + 0.09 * (fbm(p * 0.85) - 0.5)) * shoalZone;
  // Secondary submerged/barely-emergent longitudinal point-bar sand bar sitting just offshore (-0.12m..+0.08m)
  float offBar = exp(-sq((distFromBank + 2.4 + 1.8 * fingerMacro) * 0.58)) * (0.42 + 0.32 * fingerMid) * isPointBar;

  // Very gentle shelving silty bench rising gradually inland (NO raised asphalt lip!)
  float benchSlope = band(-3.6, 5.2, distFromBank) * 0.42
                   + band(3.2, 16.0, distFromBank) * (0.95 + 0.24 * sin(distFromBank * 0.48 + 1.8 * fbm(p * 0.07)))
                   + band(12.0, 48.0, distFromBank) * (1.7 + 2.5 * fbm(p * 0.025 + 2.3));
  // Outer cutbank (right bank) keeps a crisp, natural earthen river bank (unblurred, irregular shoreline notches)
  float cutRise = band(-1.4, 5.5, distFromBank) * 1.65
                + band(4.8, 42.0, distFromBank) * (2.3 + 3.0 * fbm(p * 0.028 + 7.1));

  float landH = mix(cutRise, benchSlope, isPointBar);
  float hummock = 0.18 * fbm(p * 0.28 + 3.1) + 0.06 * ridge2(p * 1.25) + 0.024 * fbm(p * 4.0);
  // Broken sedge tussock micro-mounds scattered only above the wettest silt edge
  float sedgeBump = 0.085 * band(0.54, 0.84, fbm(p * 1.9 + 7.4)) * band(0.08, 0.45, landH) * (1.0 - band(1.1, 2.2, landH));
  // Smooth continuous transition across the waterline (zero hard step!)
  float blendW = isPointBar > 0.5 ? band(-4.8, 1.8, distFromBank) : band(-2.2, 1.2, distFromBank);
  float base = mix(channelDepth, landH + hummock + sedgeBump, blendW) + sandFingers + offBar;

  // Soft distant river-valley wooded bluffs on far horizon (broad gentle hills, zero narrow tips)
  float farBluff = band(125.0, 260.0, p.y) + band(68.0, 175.0, abs(dx)) * 0.55;
  if (farBluff > 0.001) {
    float bluffH = 24.0 * sq(fbm(p * 0.0068 + vec2(3.4, 1.2))) + 10.0 * fbm(p * 0.011 + 5.0);
    base += sat(farBluff) * (6.0 + bluffH);
  }
  return base;
}

float height(vec2 p) { return max(WATER_Y, substrate(p)); }

// Shared silty sand, pebble & current-ripple substrate used seamlessly above AND below the waterline!
vec3 riverSedimentBed(vec2 q, float sub, float fineFade) {
  float f2 = fbm(q * 0.72 - 3.4);
  float fine = fbm(q * 4.4);
  float microGrain = fbm(q * 16.0 + 2.7);
  // Delicate river-current sand ripples angled along channel flow
  float ripple = 0.5 + 0.5 * sin(q.x * 6.8 - q.y * 2.4 + 3.8 * f2);
  vec3 siltyOchre = mix(vec3(0.24, 0.19, 0.12), vec3(0.42, 0.34, 0.21), 0.45 * fine + 0.35 * ripple + 0.20 * microGrain);
  vec3 paleSand = mix(vec3(0.46, 0.38, 0.24), vec3(0.66, 0.56, 0.38), 0.45 * fine + 0.35 * ripple + 0.20 * microGrain);
  // Warm damp sand fingers vs darker organic river silt settled in lower swales
  float sandSpit = band(0.32, 0.72, fbm(q * 0.35 + 1.8) + 0.25 * ripple);
  vec3 bed = mix(siltyOchre, paleSand, sandSpit * band(-0.35, 0.25, sub));
  // Scattered river cobbles & fine shingle pebbles on sand fingers and submerged shoals
  float cobble = band(0.56, 0.80, vnoise(q * 11.5 + 2.1) * vnoise(q * 26.0 - 1.7)) * fineFade;
  float finePeb = band(0.60, 0.84, vnoise(q * 32.0 + 5.1) * vnoise(q * 60.0 - 3.4)) * fineFade;
  vec3 cobbleCol = mix(vec3(0.22, 0.19, 0.14), vec3(0.54, 0.47, 0.36), vnoise(q * 9.5 + 6.4));
  bed = mix(bed, cobbleCol, sat(cobble * 0.62 + finePeb * 0.42));
  // Subtle capillary water-darkening across the damp meniscus (continuous across sub == 0!)
  float dampDark = mix(0.66, 1.0, band(-0.04, 0.22, sub));
  return bed * dampDark;
}

// Rich oxbow point-bar material: irregular silty sand bench, woody driftwood litter, broken sedge tufts & willow leaf wrack
vec3 terrainMaterial(vec3 p, vec3 N, float footprint, float tauPhase, out float rough, out float wetness) {
  vec2 q = p.xz;
  float sub = substrate(q);
  float f1 = fbm(q * 0.18 + 1.9);
  float f2 = fbm(q * 0.72 - 3.4);
  float fine = fbm(q * 4.2);
  float fineFade = 1.0 - band(0.025, 0.30, footprint);

  // Seamless silty/sandy sediment base matching the submerged shoal bed continuously across sub == 0
  vec3 col = riverSedimentBed(q, sub, fineFade);

  // Broken irregular clumps of wetland sedge, mossy turf & golden river reeds (NEVER a continuous flat carpet!)
  vec2 windQ = q + 0.035 * vec2(sin(tauPhase + q.x * 0.85), cos(tauPhase + q.y * 0.75));
  float tuftClump = band(0.46, 0.76, fbm(q * 0.58 + 5.1) + 0.25 * (fbm(q * 1.9) - 0.5));
  float blade = fbm(windQ * 15.0 - 1.3) * fineFade;
  vec3 sedge = mix(vec3(0.062, 0.142, 0.040), vec3(0.24, 0.32, 0.085), 0.62 * fbm(windQ * 3.4 + 5.2) + 0.38 * blade);
  vec3 reedGold = vec3(0.44, 0.35, 0.14) * (0.68 + 0.52 * blade);
  vec3 moss = vec3(0.055, 0.132, 0.040) * (0.68 + 0.60 * fine);

  // Broken pioneer sedge tufts creep onto higher sand fingers (sub > 0.05), filling into carr meadow inland (sub > 0.38)
  float brokenTuft = tuftClump * band(0.04, 0.24, sub);
  float fullVeg = band(0.24, 0.65, sub + 0.24 * (f1 - 0.5));
  float vegMask = sat(max(brokenTuft * 0.88, fullVeg));
  col = mix(col, mix(sedge, moss, band(0.44, 0.76, f1) * 0.58), vegMask * 0.90);

  // Broken golden sedge & dried rush clusters along wrack margin
  float reedPatch = band(0.44, 0.72, f2) * band(0.06, 0.36, sub) * (1.0 - band(0.75, 1.65, sub));
  col = mix(col, reedGold, reedPatch * 0.72);

  // Washed-up woody twig litter, dark peat wrack & golden-brown fallen willow leaves along the wet silty bench!
  float wrackBand = band(0.015, 0.11, sub) * (1.0 - band(0.18, 0.42, sub));
  float litterN = fbm(q * 2.8 + 9.4);
  float twigs = band(0.62, 0.82, ridge2(q * 7.5 + 2.3) * vnoise(q * 14.0 - 1.8)) * fineFade;
  float leafLitter = band(0.54, 0.78, vnoise(q * 18.0 + 4.2)) * fineFade;
  vec3 twigCol = mix(vec3(0.14, 0.10, 0.068), vec3(0.32, 0.26, 0.19), fine);
  vec3 deadLeaf = vec3(0.36, 0.27, 0.11) * (0.7 + 0.5 * fine);
  col = mix(col, twigCol, wrackBand * (twigs * 0.82 + band(0.55, 0.82, litterN) * 0.35));
  col = mix(col, deadLeaf, wrackBand * leafLitter * 0.48 * band(0.38, 0.72, litterN));

  // Exposed loamy river clay on steeper outer cutbanks (right bank)
  float steepBank = 1.0 - band(0.68, 0.92, N.y);
  col = mix(col, vec3(0.18, 0.135, 0.085) * (0.72 + 0.48 * fine), steepBank * 0.78);

  wetness = 1.0 - band(0.0, 0.24, sub);
  rough = mix(0.86, 0.24, wetness);
  return col;
}

// Luminous misty river-valley morning sky with soft sunlit cumulus (exact 3.0s loop)
vec3 skyColor(vec3 v, vec3 sun, float tauPhase, int lightMode) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = lightMode == 3 ? vec3(0.10, 0.20, 0.40) : vec3(0.10, 0.26, 0.54);
  vec3 horizon = lightMode == 3 ? vec3(0.95, 0.76, 0.48) : vec3(0.82, 0.85, 0.82);
  if (lightMode == 2) {
    zenith = vec3(0.09, 0.19, 0.39);
    horizon = vec3(0.92, 0.74, 0.48);
  }
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.44));
  c += vec3(0.70, 0.48, 0.20) * pow(s, 4.5) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.09);
  vec2 drift = vec2(0.055 * sin(tauPhase), 0.032 * cos(tauPhase));
  vec2 cq = ROT2 * q * vec2(0.60, 1.25) + vec2(31.0, 12.0) + drift;
  float cloud = 0.58 * fbm(cq * 0.70) + 0.28 * fbm(cq * 2.1 + 2.8) + 0.14 * vnoise(cq * 6.5);
  float cLit = 0.58 * fbm((cq + sun.xz * 0.11) * 0.70) + 0.28 * fbm((cq + sun.xz * 0.11) * 2.1 + 2.8);
  float veil = band(0.46, 0.74, cloud) * band(0.02, 0.20, y);
  float lit = sat(0.50 + 1.75 * (cloud - cLit) + 0.36 * s * s);
  vec3 cDark = lightMode == 3 ? vec3(0.56, 0.50, 0.46) : vec3(0.48, 0.56, 0.66);
  vec3 cLight = lightMode == 3 ? vec3(1.24, 0.96, 0.64) : vec3(1.18, 1.12, 0.98);
  c = mix(c, mix(cDark, cLight, lit), veil * 0.72);

  c += vec3(0.46, 0.32, 0.15) * pow(s, 28.0) + vec3(1.80, 1.48, 1.00) * band(0.99945, 0.99992, s);
  if (lightMode == 1) {
    float g = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = vec3(g);
  }
  return c;
}

// --- Deterministic Willow Carr Instance Phenotype ---
struct WillowSpec {
  vec3 root;
  vec3 crownC;
  vec3 crownR;
  float h;
  float trunkR;
  vec2 lean;
  float droop;
  float seed;
  vec3 leafTint;
};

bool getWillow(vec2 id, out WillowSpec sp) {
  vec2 rand = hash22(id + vec2(23.1, 13.7));
  float seed = hash12(id + vec2(51.9, 31.3));
  vec2 root = (id + 0.18 + 0.64 * rand) * CELL;

  // Deterministic hero weeping willows framing the curving oxbow bar & reflective water
  bool isHeroLeft = (abs(id.x + 1.0) < 0.2 && abs(id.y - 1.0) < 0.2);
  bool isHeroMid = (abs(id.x + 0.0) < 0.2 && abs(id.y - 3.0) < 0.2);
  bool isHeroBank = (abs(id.x - 2.0) < 0.2 && abs(id.y - 2.0) < 0.2);
  if (isHeroLeft) {
    root = vec2(-6.5, 12.8);
    seed = 0.88;
    rand = vec2(0.36, 0.64);
  } else if (isHeroMid) {
    root = vec2(-2.2, 24.4);
    seed = 0.76;
    rand = vec2(0.65, 0.38);
  } else if (isHeroBank) {
    root = vec2(15.4, 20.0);
    seed = 0.82;
    rand = vec2(0.48, 0.72);
  }

  if (length(root - EYE.xz) < 7.2 || length(root - REV_EYE.xz) < 6.4 || length(root - CLOSE_EYE.xz) < 4.5)
    return false;
  if (root.y < -16.0 || root.y > 144.0 || abs(root.x) > 85.0)
    return false;

  // Root willows strictly on moist/elevated oxbow bar & river banks (never in shallow water or sand fingers!)
  float sub = substrate(root);
  if (sub < 0.20 || sub > 4.6) return false;

  float cx = oxbowCenterX(root.y);
  float hw = oxbowHalfWidth(root.y);
  float bankDist = abs(root.x - cx) - hw;
  float carrDensity = fbm(root * 0.045 + vec2(6.1, 2.7));
  float prob = (0.34 + 0.50 * band(0.26, 0.68, carrDensity)) * band(34.0, 2.0, bankDist);
  if (!isHeroLeft && !isHeroMid && !isHeroBank && hash12(id + vec2(79.3, 19.1)) > prob)
    return false;

  float h = isHeroLeft ? 8.2 : (isHeroMid ? 9.2 : (isHeroBank ? 8.5 : (5.0 + 5.8 * pow(seed, 1.1))));
  float rx = h * (0.46 + 0.15 * rand.x);
  float ry = h * (0.37 + 0.11 * rand.y);
  float toWater = (cx > root.x) ? 1.0 : -1.0;
  vec2 lean = vec2(toWater * (0.65 + 0.90 * rand.x), (rand.y - 0.5) * 0.80);
  if (isHeroLeft) lean = vec2(1.45, 0.20);

  sp.root = vec3(root.x, sub, root.y);
  sp.h = h;
  sp.trunkR = (0.16 + 0.17 * seed) * clamp(h / 8.5, 0.68, 1.30);
  sp.lean = lean;
  sp.crownR = vec3(rx, ry, rx * (0.88 + 0.22 * rand.y));
  sp.crownC = sp.root + vec3(lean.x, h * 0.60, lean.y);
  sp.droop = 0.62 + 0.28 * seed;
  sp.seed = seed;

  vec3 cChartreuse = vec3(0.24, 0.34, 0.082);
  vec3 cEmerald = vec3(0.105, 0.235, 0.078);
  vec3 cSilver = vec3(0.18, 0.27, 0.155);
  sp.leafTint = mix(mix(cEmerald, cChartreuse, rand.x), cSilver, band(0.48, 0.90, seed) * 0.58);
  return true;
}

// --- Analytical 3D Gnarled Mossy Willow Trunk, Surface Roots & Arching Boughs ---
void intersectLimb3D(vec3 o, vec3 v, vec3 a, vec3 b, float r0, float r1, float seed,
                     inout float tBest, inout vec3 nBest, inout vec3 albBest, inout float aoBest) {
  vec3 axis = b - a;
  float L = length(axis);
  if (L < 0.001) return;
  axis /= L;
  vec3 q = o - a;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float A = dot(dx, dx) - k * k * dy * dy;
  float B = dot(ox, dx) - k * dy * r;
  float C = dot(ox, ox) - r * r;
  float disc = B * B - A * C;
  if (disc <= 0.0 || abs(A) < 1e-6) return;
  float t = (-B - sqrt(disc)) / A;
  float y = oy + dy * t;
  if (t <= 0.05 || t >= tBest || y < -0.05 || y > L + 0.05) return;

  vec3 radial = normalize(ox + dx * t);
  float ang = atan(radial.z, radial.x);
  vec2 bUV = vec2(ang * 5.2 + seed * 9.0, y * 1.9);
  float furrow = 0.55 * vnoise(bUV * 2.6) + 0.30 * vnoise(bUV * 7.2) + 0.15 * vnoise(bUV * 16.0);
  vec3 tang = normalize(cross(axis, radial));
  float df = vnoise(bUV * 2.6 + vec2(0.10, 0.0)) - vnoise(bUV * 2.6 - vec2(0.10, 0.0));
  vec3 nW = normalize(radial - k * axis + tang * df * 2.5);

  vec3 willowBark = mix(vec3(0.095, 0.078, 0.058), vec3(0.24, 0.21, 0.16), furrow);
  float mossMask = band(0.42, 0.78, fbm(bUV * 1.3 + 4.1)) * (1.0 - band(1.8, 4.8, y)) * sat(0.45 + 0.55 * nW.y);
  willowBark = mix(willowBark, vec3(0.075, 0.16, 0.048), mossMask * 0.74);

  tBest = t;
  nBest = nW;
  albBest = willowBark;
  aoBest = 0.40 + 0.60 * furrow;
}

bool traceWillowTrunk3D(vec3 o, vec3 v, WillowSpec sp, float limit,
                        out float tTrunk, out vec3 nTrunk, out vec3 albTrunk, out float aoTrunk) {
  tTrunk = limit;
  nTrunk = vec3(0.0, 1.0, 0.0);
  albTrunk = vec3(0.14);
  aoTrunk = 1.0;

  vec3 foot = sp.root - vec3(0.0, 0.38, 0.0);
  vec3 collar = sp.root + vec3(sp.lean.x * 0.14, sp.h * 0.09, sp.lean.y * 0.14);
  vec3 midT = sp.root + vec3(sp.lean.x * 0.40, sp.h * 0.24, sp.lean.y * 0.40);
  vec3 fork = sp.root + vec3(sp.lean.x * 0.68, sp.h * 0.42, sp.lean.y * 0.68);
  vec3 crownHub = sp.root + vec3(sp.lean.x * 0.92, sp.h * 0.56, sp.lean.y * 0.92);

  // Organic flared mossy basal root collar gripping the oxbow bank (replaces skinny tripod root fins)
  intersectLimb3D(o, v, foot, collar, sp.trunkR * 1.95, sp.trunkR * 1.24, sp.seed + 2.3, tTrunk, nTrunk, albTrunk, aoTrunk);
  intersectLimb3D(o, v, collar, midT, sp.trunkR * 1.24, sp.trunkR * 0.92, sp.seed, tTrunk, nTrunk, albTrunk, aoTrunk);
  intersectLimb3D(o, v, midT, fork, sp.trunkR * 0.92, sp.trunkR * 0.68, sp.seed + 0.7, tTrunk, nTrunk, albTrunk, aoTrunk);
  intersectLimb3D(o, v, fork, crownHub, sp.trunkR * 0.66, sp.trunkR * 0.34, sp.seed + 1.4, tTrunk, nTrunk, albTrunk, aoTrunk);

  // 3 shorter, softly-curved internal scaffold boughs nestled inside the upper weeping dome
  for (int i = 0; i < 3; i++) {
    float ang = sp.seed * TAU + float(i) * 2.094 + 0.6;
    vec3 bStart = mix(fork, crownHub, 0.30 + 0.28 * float(i));
    vec3 dirH = vec3(cos(ang), 0.0, sin(ang));
    vec3 bMid = bStart + dirH * (sp.crownR.x * 0.17) + vec3(0.0, sp.crownR.y * 0.28, 0.0);
    vec3 bEnd = bMid + dirH * (sp.crownR.x * 0.14) + vec3(0.0, sp.crownR.y * 0.12, 0.0);
    intersectLimb3D(o, v, bStart, bMid, sp.trunkR * 0.38, sp.trunkR * 0.20, sp.seed + float(i) * 3.7,
                    tTrunk, nTrunk, albTrunk, aoTrunk);
    intersectLimb3D(o, v, bMid, bEnd, sp.trunkR * 0.20, sp.trunkR * 0.08, sp.seed + float(i) * 5.1,
                    tTrunk, nTrunk, albTrunk, aoTrunk);
  }
  return tTrunk < limit;
}

// --- Procedural Weeping Willow Curtain Density & Shading on a Local Depth Slice ---
// Organic billowing multi-lobe dome + domain-warped cascading weeping willow plumes (zero barcode striping!)
void evalWillowSlice(vec3 P, int sliceIdx, int numSlices, WillowSpec sp, vec3 sliceN, vec3 sun, vec3 viewDir,
                     vec3 sunCol, vec3 skyAmb, vec3 bounceCol, float tauPhase,
                     out float alpha, out vec3 shadedCol, out vec3 debugCol) {
  alpha = 0.0;
  shadedCol = vec3(0.0);
  debugCol = vec3(0.0);

  vec3 rel = P - sp.crownC;
  float dropFrac = sat((sp.crownC.y - P.y) / max(sp.h * 0.50, 1.0));
  // Smooth organic wind wave traveling down cascading willow fronds (exact 3.0s loop)
  vec2 sway = vec2(sin(tauPhase + sp.root.x * 0.15 + P.y * 0.48 + sp.seed * TAU),
                   cos(tauPhase + sp.root.z * 0.17 - P.y * 0.42 + sp.seed * 4.1)) * (0.07 + 0.21 * dropFrac);
  vec3 relW = rel - vec3(sway.x, 0.0, sway.y);
  vec3 q = relW / sp.crownR;

  float rH = length(q.xz);
  float bottomLocalY = (sp.root.y + 0.48 + 0.62 * (1.0 - sp.droop) - sp.crownC.y) / sp.crownR.y;
  if (q.y < bottomLocalY - 0.18 || q.y > 1.05 || rH > 1.12) return;

  // Irregular organic multi-lobe billowing willow crown silhouette (breaks uniform cylinder/dome repetition!)
  float az = atan(q.z, q.x);
  float crownLobe = 0.88 + 0.16 * sin(az * 3.0 + sp.seed * 11.0) + 0.10 * cos(az * 5.0 - sp.seed * 17.0);
  vec3 qLobe = vec3(q.x / crownLobe, q.y, q.z / crownLobe);
  float rLobe = length(qLobe.xz);
  float domeEnv = qLobe.y > 0.04
                  ? (1.0 - dot(qLobe, qLobe))
                  : (1.0 - sq(rLobe / (1.02 - 0.09 * sat(-qLobe.y))));
  if (domeEnv < -0.22) return;

  // Hollow vaulted lower interior around the mossy trunk while upper dome drapes organically over the fork!
  float cavity = (1.0 - band(0.24, 0.56, rH)) * band(0.08, -0.34, q.y);
  // Naturally staggered cascading curtain hem lengths around crown perimeter
  float hemWave = 0.28 * sin(az * 4.0 + sp.seed * 13.0) + 0.18 * sin(az * 9.0 - sp.seed * 7.0)
                + 0.12 * (vnoise(vec2(az * 3.0 + sp.seed * 5.0, 2.3)) - 0.5);
  float hemFade = band(bottomLocalY - 0.04 + hemWave * 0.36, bottomLocalY + 0.14 + hemWave * 0.36, q.y);

  // Domain-warped organic cascading weeping willow plumes (100% world-anchored 3D noise, ZERO periodic stripes!)
  vec3 pW = P - vec3(sway.x, 0.0, sway.y);
  vec3 flowWarp = vec3(vnoise3(pW * 0.95 + sp.seed * 11.0) - 0.5,
                       vnoise3(pW * 0.95 + 17.3) - 0.5,
                       vnoise3(pW * 0.95 - 9.1) - 0.5) * 0.52;
  vec3 pFlow = pW + flowWarp;

  float plumeMacro = vnoise3(vec3(pFlow.x * 1.95, pFlow.y * 0.56, pFlow.z * 1.95) + sp.seed * 17.0);
  float plumeMid = vnoise3(vec3(pFlow.x * 4.6, pFlow.y * 1.35, pFlow.z * 4.6) - sp.seed * 9.0 + float(sliceIdx) * 0.45);
  float leafSprig = vnoise3(vec3(pW.x * 11.5, pW.y * 4.8, pW.z * 11.5) + sp.seed * 23.0);
  float leafMicro = vnoise3(vec3(pW.x * 26.0, pW.y * 13.0, pW.z * 26.0) - sp.seed * 13.0);

  // Crisp noise-broken botanical crown boundary against sky (no foggy airbrushed dome halo!)
  float envMask = smoothstep(-0.06, 0.14, domeEnv + (leafSprig - 0.48) * 0.44 + (plumeMid - 0.5) * 0.26)
                * band(1.05, 0.92, q.y) * band(1.12, 0.98, rH);

  // Fuller billowing bough tufts at dome crown, crisp lacy cascading willow tendrils below for sharp slice parallax!
  float domeFull = band(-0.14, 0.52, q.y);
  float tressPlume = smoothstep(0.38 - 0.16 * domeFull, 0.66 - 0.14 * domeFull, 0.54 * plumeMacro + 0.46 * plumeMid);
  float leafCut = smoothstep(0.36 - 0.12 * domeFull, 0.50 - 0.08 * domeFull, 0.60 * leafSprig + 0.40 * leafMicro);
  float rawCov = envMask * hemFade * sat(1.0 - cavity * 0.90) * tressPlume * leafCut;

  // Consistent optical thickness between 7-slice standard & 14-slice reference stacks
  float sliceScale = 7.0 / float(numSlices);
  alpha = sat(1.0 - pow(max(1.0 - rawCov * 0.90, 1e-4), sliceScale));
  if (alpha < 0.03) return;

  // Crisp bumpy lanceolate leaf-cluster 3D normal on this slice
  vec3 outN = normalize(vec3(qLobe.x, max(qLobe.y, 0.14) * 0.85, qLobe.z) + vec3(0.0, 0.18, 0.0));
  vec3 bump = vec3(leafSprig - 0.5, leafMicro - 0.45, plumeMid - 0.5);
  vec3 leafN = normalize(outN + 1.35 * bump);

  // Richer depth contrast between sunlit outer chartreuse weeping tips & shadowed emerald inner slices!
  float sunProj = dot(rel, sun) / max(sp.crownR.x, 0.5);
  float sunTrans = sat(0.14 + 0.86 * band(-0.75, 0.72, sunProj + 0.34 * q.y));
  float outerAO = sat(0.16 + 0.84 * (0.55 * rH + 0.45 * sat(q.y * 0.5 + 0.5)) * (0.52 + 0.48 * plumeMid));

  float wrapDiff = sat((dot(leafN, sun) + 0.28) / 1.28);
  float sss = pow(max(dot(viewDir, sun), 0.0), 3.0) * (0.52 + 0.48 * (1.0 - rH * 0.35));
  vec3 frondAlb = sp.leafTint * (0.38 + 0.76 * plumeMacro + 0.44 * leafSprig + 0.26 * leafMicro);
  frondAlb = mix(frondAlb * vec3(0.54, 0.76, 0.92), frondAlb * vec3(1.46, 1.32, 0.64), sat(sunTrans * 0.78 + 0.22 * q.y));

  vec3 amb = skyAmb * (0.46 + 0.54 * leafN.y) * outerAO + bounceCol * (0.52 - 0.36 * leafN.y) * 0.85;
  shadedCol = frondAlb * (amb + sunTrans * sunCol * (0.12 + 0.88 * wrapDiff) * outerAO)
            + frondAlb * vec3(1.40, 1.44, 0.50) * sunCol * sss * sunTrans * 0.58;

  // Spectral front-to-back slice ramp for uDebug == 1 (cyan -> green -> gold -> orange -> magenta)
  float sf = float(sliceIdx) / max(float(numSlices - 1), 1.0);
  vec3 s0 = vec3(0.06, 0.88, 0.98);
  vec3 s1 = vec3(0.22, 0.92, 0.30);
  vec3 s2 = vec3(0.98, 0.82, 0.14);
  vec3 s3 = vec3(0.96, 0.20, 0.62);
  vec3 ramp = sf < 0.333 ? mix(s0, s1, sf * 3.0) : (sf < 0.666 ? mix(s1, s2, (sf - 0.333) * 3.0) : mix(s2, s3, (sf - 0.666) * 3.0));
  float edgeTick = band(0.75, 0.20, rawCov) * 0.32;
  debugCol = mix(ramp * (0.50 + 0.50 * sunTrans), vec3(1.0), edgeTick);
}

// --- Composite One Willow Instance: Intersect 3D Trunk + K Separated Local Depth Slices Sorted Front-to-Back ---
void compositeWillowInstance(vec3 o, vec3 v, WillowSpec sp, float tLimit, int numSlices,
                             vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 bounceCol, float tauPhase,
                             int debugMode, bool fastRefl,
                             inout vec3 accumCol, inout float trans, inout float firstHitT, inout float sliceHitCount) {
  if (trans < 0.025) return;

  float tTrunk = tLimit;
  vec3 nTrunk = vec3(0.0, 1.0, 0.0);
  vec3 albTrunk = vec3(0.14);
  float aoTrunk = 1.0;
  bool hitTrunk = !fastRefl && traceWillowTrunk3D(o, v, sp, tLimit, tTrunk, nTrunk, albTrunk, aoTrunk);

  vec3 trunkCol = vec3(0.0);
  if (hitTrunk) {
    vec3 hitP = o + v * tTrunk;
    float ndl = max(dot(nTrunk, sun), 0.0);
    float canopySh = mix(0.24, 0.78, sat((sp.crownC.y - hitP.y) / max(sp.h * 0.65, 1.0)));
    vec3 amb = skyAmb * (0.48 + 0.52 * nTrunk.y) * aoTrunk + bounceCol * (0.52 - 0.38 * nTrunk.y) * 0.85;
    trunkCol = albTrunk * (amb + canopySh * sunCol * (0.14 + 0.86 * ndl));
    float haze = 1.0 - exp(-tTrunk / HAZE);
    vec3 fogC = mix(vec3(0.64, 0.72, 0.76), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.55);
    if (uLightMode == 1) fogC = vec3(dot(fogC, vec3(0.2126, 0.7152, 0.0722)));
    trunkCol = mix(trunkCol, fogC, haze);

    if (debugMode == 1) {
      trunkCol = vec3(0.96, 0.96, 0.94) * (0.42 + 0.58 * ndl) * (0.60 + 0.40 * aoTrunk);
    } else if (debugMode == 2) {
      trunkCol = vec3(0.95, 0.90, 0.82) * (0.45 + 0.55 * ndl);
    }
  }

  vec3 toCam = o - sp.crownC;
  vec3 sliceN = length(toCam.xz) > 0.15 ? normalize(vec3(toCam.x, 0.0, toCam.z)) : normalize(toCam);
  float denom = dot(v, sliceN);
  bool trunkDone = false;

  if (abs(denom) > 0.08) {
    for (int k = 0; k < 14; k++) {
      if (k >= numSlices || trans < 0.025) break;
      float frac = (float(k) + 0.5) / float(numSlices);
      float zOff = mix(0.88, -0.88, frac) * sp.crownR.x;
      vec3 planeP = sp.crownC + sliceN * zOff;
      float tSlice = dot(planeP - o, sliceN) / denom;

      // Explicit front-to-back depth interleaving against solid 3D trunk!
      if (hitTrunk && !trunkDone && tTrunk < tSlice) {
        accumCol += trans * trunkCol;
        firstHitT = min(firstHitT, tTrunk);
        trans = 0.0;
        trunkDone = true;
        break;
      }

      if (tSlice <= 0.05 || tSlice >= tLimit) continue;

      vec3 hitS = o + v * tSlice;
      float sAlpha;
      vec3 sCol, sDbg;
      evalWillowSlice(hitS, k, numSlices, sp, sliceN, sun, v, sunCol, skyAmb, bounceCol, tauPhase, sAlpha, sCol, sDbg);
      if (sAlpha > 0.02) {
        vec3 useCol = sCol;
        if (debugMode == 0) {
          float haze = 1.0 - exp(-tSlice / HAZE);
          vec3 fogC = mix(vec3(0.64, 0.72, 0.76), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.55);
          if (uLightMode == 1) fogC = vec3(dot(fogC, vec3(0.2126, 0.7152, 0.0722)));
          useCol = mix(sCol, fogC, haze);
        } else if (debugMode == 1) {
          useCol = sDbg;
        } else if (debugMode == 2) {
          float heat = sat((sliceHitCount + 0.5) / max(float(numSlices) * 0.75, 1.0));
          useCol = heat < 0.5 ? mix(vec3(0.14, 0.42, 0.94), vec3(0.96, 0.76, 0.14), heat * 2.0)
                              : mix(vec3(0.96, 0.76, 0.14), vec3(0.92, 0.16, 0.34), (heat - 0.5) * 2.0);
        }
        accumCol += trans * sAlpha * useCol;
        trans *= (1.0 - sAlpha);
        firstHitT = min(firstHitT, tSlice);
        sliceHitCount += (sAlpha > 0.04 ? 1.0 : 0.0);
      }
    }
  }

  if (hitTrunk && !trunkDone && trans > 0.02) {
    accumCol += trans * trunkCol;
    firstHitT = min(firstHitT, tTrunk);
    trans = 0.0;
  }
}

// --- Front-to-Back Sorted Willow Carr Ray Traversal ---
void insertSortedCandidate(vec2 cid, float tNear, inout vec2 ids[5], inout float dists[5], inout int count) {
  for (int i = 0; i < 5; i++) {
    if (i < count && abs(ids[i].x - cid.x) < 0.2 && abs(ids[i].y - cid.y) < 0.2) return;
  }
  if (count < 5) {
    ids[count] = cid;
    dists[count] = tNear;
    count++;
  } else if (tNear < dists[4]) {
    ids[4] = cid;
    dists[4] = tNear;
  } else {
    return;
  }
  for (int i = 4; i > 0; i--) {
    if (i < count && dists[i] < dists[i - 1]) {
      float td = dists[i - 1]; dists[i - 1] = dists[i]; dists[i] = td;
      vec2 ti = ids[i - 1]; ids[i - 1] = ids[i]; ids[i] = ti;
    }
  }
}

void checkWillowCandidate(vec3 o, vec3 v, vec2 cid, float limit, inout vec2 ids[5], inout float dists[5], inout int count) {
  WillowSpec sp;
  if (!getWillow(cid, sp)) return;

  vec2 rel = sp.crownC.xz - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float bR = sp.crownR.x * 1.40 + 1.1;
  vec2 perp = rel - proj * v.xz;
  float ds = bR * bR - dot(perp, perp);
  if (ds < 0.0) return;
  float halfR = sqrt(ds / max(vv, 1e-6));
  float tStart = max(0.05, proj - halfR);
  float tEnd = min(limit, proj + halfR);
  if (tStart > tEnd || tStart > 160.0) return;

  float y0 = o.y + v.y * tStart;
  float y1 = o.y + v.y * tEnd;
  if (min(y0, y1) > sp.crownC.y + sp.crownR.y * 1.25 || max(y0, y1) < sp.root.y - 0.5) return;

  insertSortedCandidate(cid, tStart, ids, dists, count);
}

void traceWillows(vec3 o, vec3 v, float limit, int numSlices,
                  vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 bounceCol, float tauPhase,
                  int debugMode, bool fastRefl,
                  out vec3 accumCol, out float trans, out float firstHitT, out float sliceHitCount) {
  accumCol = vec3(0.0);
  trans = 1.0;
  firstHitT = limit;
  sliceHitCount = 0.0;

  vec2 ids[5];
  float dists[5];
  int count = 0;
  for (int i = 0; i < 5; i++) { ids[i] = vec2(0.0); dists[i] = 1e9; }

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 nextT = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 deltaT = CELL / abs(dir);

  for (int j = -1; j <= 1; j++)
    for (int k = -1; k <= 1; k++)
      checkWillowCandidate(o, v, id + vec2(float(k), float(j)), limit, ids, dists, count);

  int maxSteps = fastRefl ? 20 : 44;
  for (int stepIdx = 0; stepIdx < 44; stepIdx++) {
    if (stepIdx >= maxSteps) break;
    float entry = min(nextT.x, nextT.y);
    if (entry >= min(limit, 160.0)) break;
    if (count == 5 && entry > dists[4] + 10.0) break;
    if (nextT.x < nextT.y) {
      id.x += sg.x;
      nextT.x += deltaT.x;
      for (int k = -1; k <= 1; k++)
        checkWillowCandidate(o, v, id + vec2(sg.x, float(k)), limit, ids, dists, count);
    } else {
      id.y += sg.y;
      nextT.y += deltaT.y;
      for (int k = -1; k <= 1; k++)
        checkWillowCandidate(o, v, id + vec2(float(k), sg.y), limit, ids, dists, count);
    }
  }

  // Foreground stranded weathered driftwood branches resting along the silty sand fingers & wrack margin
  float tLimitWillows = limit;
  if (!fastRefl) {
    float tDrift = limit;
    vec3 nDrift = vec3(0.0, 1.0, 0.0), albDrift = vec3(0.24);
    float aoDrift = 1.0;
    vec2 d1a = vec2(-4.4, 3.2), d1b = vec2(-2.2, 5.4);
    vec2 d2a = vec2(-2.8, 4.9), d2b = vec2(-1.4, 4.5);
    vec2 d3a = vec2(-4.0, 9.4), d3b = vec2(-2.1, 11.2);
    intersectLimb3D(o, v, vec3(d1a.x, height(d1a) + 0.05, d1a.y), vec3(d1b.x, height(d1b) + 0.03, d1b.y),
                    0.075, 0.032, 3.1, tDrift, nDrift, albDrift, aoDrift);
    intersectLimb3D(o, v, vec3(d2a.x, height(d2a) + 0.04, d2a.y), vec3(d2b.x, height(d2b) + 0.02, d2b.y),
                    0.038, 0.016, 6.7, tDrift, nDrift, albDrift, aoDrift);
    intersectLimb3D(o, v, vec3(d3a.x, height(d3a) + 0.05, d3a.y), vec3(d3b.x, height(d3b) + 0.03, d3b.y),
                    0.068, 0.028, 9.4, tDrift, nDrift, albDrift, aoDrift);
    if (tDrift < limit) {
      tLimitWillows = tDrift;
    }
    for (int i = 0; i < 5; i++) {
      if (i >= count || trans < 0.025) break;
      WillowSpec sp;
      if (getWillow(ids[i], sp)) {
        compositeWillowInstance(o, v, sp, tLimitWillows, numSlices, sun, sunCol, skyAmb, bounceCol, tauPhase,
                                debugMode, fastRefl, accumCol, trans, firstHitT, sliceHitCount);
      }
    }
    if (tDrift < limit && trans > 0.025) {
      float ndl = max(dot(nDrift, sun), 0.0);
      vec3 driftCol = mix(albDrift * 1.35, vec3(0.36, 0.33, 0.27), 0.55) * (skyAmb * (0.50 + 0.50 * nDrift.y) + sunCol * (0.14 + 0.86 * ndl)) * aoDrift;
      if (debugMode == 1) driftCol = vec3(0.88, 0.86, 0.82) * (0.45 + 0.55 * ndl);
      else if (debugMode == 2) driftCol = vec3(0.86, 0.62, 0.28) * (0.45 + 0.55 * ndl);
      accumCol += trans * driftCol;
      firstHitT = min(firstHitT, tDrift);
      trans = 0.0;
    }
    return;
  }

  for (int i = 0; i < 5; i++) {
    if (i >= count || trans < 0.025) break;
    WillowSpec sp;
    if (getWillow(ids[i], sp)) {
      compositeWillowInstance(o, v, sp, limit, numSlices, sun, sunCol, skyAmb, bounceCol, tauPhase,
                              debugMode, fastRefl, accumCol, trans, firstHitT, sliceHitCount);
    }
  }
}

float willowGroundShadow(vec3 p, vec3 sun) {
  vec2 id = floor(p.xz / CELL);
  float sh = 1.0;
  for (int j = -2; j <= 2; j++) {
    for (int k = -2; k <= 2; k++) {
      WillowSpec sp;
      if (!getWillow(id + vec2(float(k), float(j)), sp)) continue;
      vec3 qO = (p - sp.crownC) / sp.crownR;
      vec3 qV = sun / sp.crownR;
      float qa = dot(qV, qV);
      float qb = dot(qO, qV);
      float qd = qb * qb - qa * (dot(qO, qO) - 1.0);
      if (qd > 0.0 && (-qb + sqrt(qd)) > 0.0) {
        float depthFrac = sat(sqrt(qd) / max(qa * 0.65, 0.1));
        sh = min(sh, mix(1.0, 0.24, depthFrac * 0.88));
      }
    }
  }
  return sh;
}

// Stephen Hill ACES fitted curve (MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  float phase = fract(uTime / 3.0);
  float tauPhase = TAU * phase;

  vec3 eye = EYE, look = LOOK;
  bool useClose = (uView == 1) || (uView == 0 && uCamMode == 1);
  if (useClose) {
    eye = CLOSE_EYE;
    look = CLOSE_LOOK;
  } else if (uView == 2) {
    eye = REV_EYE;
    look = REV_LOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = useClose ? 0.42 : 0.52;
  vec3 v = normalize(fwd + fovScale * (uv.x * right + uv.y * up));
  float pxScale = fovScale / max(uResolution.y, 1.0);

  vec3 sun = normalize(SUN_HERO);
  if (uLight == 1) sun = normalize(vec3(-0.30, 0.88, 0.36));
  if (uLight == 2 || uLightMode == 2) sun = normalize(vec3(-0.92, 0.15, 0.35));
  if (uLightMode == 3) sun = normalize(vec3(0.14, 0.20, 0.97));
  if (uLightMode == 1) sun = normalize(vec3(-0.60, 0.54, 0.59));

  vec3 sunCol = vec3(2.12, 1.70, 1.14);
  vec3 skyAmb = vec3(0.27, 0.40, 0.57);
  vec3 bounceCol = vec3(0.20, 0.26, 0.17);
  if (uLight == 1) {
    sunCol = vec3(1.68, 1.65, 1.56);
    skyAmb = vec3(0.30, 0.43, 0.58);
  }
  if (uLightMode == 2) {
    sunCol = vec3(2.38, 1.54, 0.84);
    skyAmb = vec3(0.24, 0.34, 0.50);
  } else if (uLightMode == 3) {
    sunCol = vec3(2.26, 1.58, 0.88);
    skyAmb = vec3(0.26, 0.36, 0.52);
  } else if (uLightMode == 1) {
    sunCol = vec3(1.56);
    skyAmb = vec3(0.40);
    bounceCol = vec3(0.24);
  }

  bool splitOpen = (uOpen > 0.5 && uDebug == 0);
  int numSlices = (uReference != 0 || (splitOpen && gl_FragCoord.x > uResolution.x * 0.5)) ? 14 : 7;

  // 1. Ray-Terrain & Oxbow Water Intersection
  float t = 0.0, lo = 0.0;
  bool hitTerrain = false;
  bool refMode = (uReference != 0);
  float ceiling = 65.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = refMode ? 480 : 300;
  for (int i = 0; i < 480; i++) {
    if (i >= maxTerrainSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.5 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) {
      hitTerrain = true;
      break;
    }
    lo = t;
    float stepMin = (refMode ? 0.5 : 1.0) * max(0.014, t * (i < 140 ? 0.003 : 0.010));
    float stepEst = gap / (0.18 + max(0.0, -v.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(v.xz));
    t += max(stepMin, min(stepEst, FAR * 0.022));
  }
  if (hitTerrain) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (lo + t);
      vec3 p = eye + m * v;
      if (p.y > height(p.xz)) lo = m; else t = m;
    }
  }

  vec3 bgColor = skyColor(v, sun, tauPhase, uLightMode);
  vec3 terrainP = eye + t * v;

  if (hitTerrain) {
    vec2 q = terrainP.xz;
    float sub = substrate(q);
    bool isWater = (sub < 0.005);
    float footprint = max(0.002, t * pxScale);

    if (isWater) {
      vec2 wq1 = q * 2.2 + vec2(0.24 * sin(tauPhase), 0.17 * cos(tauPhase));
      vec2 wq2 = ROT2 * q * 5.0 - vec2(0.18 * cos(tauPhase), 0.23 * sin(tauPhase));
      float rFade = 1.0 - band(0.03, 0.34, footprint);
      float nx = (vnoise(wq1 + vec2(0.12, 0.0)) - vnoise(wq1 - vec2(0.12, 0.0))) * 0.048
               + (vnoise(wq2 + vec2(0.12, 0.0)) - vnoise(wq2 - vec2(0.12, 0.0))) * 0.024 * rFade;
      float nz = (vnoise(wq1 + vec2(0.0, 0.12)) - vnoise(wq1 - vec2(0.0, 0.12))) * 0.048
               + (vnoise(wq2 + vec2(0.0, 0.12)) - vnoise(wq2 - vec2(0.0, 0.12))) * 0.024 * rFade;
      vec3 wN = normalize(vec3(nx, 1.0, nz));
      vec3 reflV = reflect(v, wN);
      reflV.y = max(reflV.y, 0.02);

      vec3 reflSky = skyColor(reflV, sun, tauPhase, uLightMode);
      vec3 rCol; float rT, rHit, rCnt;
      traceWillows(terrainP + vec3(0.0, 0.08, 0.0), reflV, 95.0, 4, sun, sunCol, skyAmb, bounceCol, tauPhase,
                   0, true, rCol, rT, rHit, rCnt);
      vec3 envCol = rCol + rT * reflSky;

      // Refracted underwater ray projection to actual submerged silty sand bar & pebble bed!
      vec3 refrV = refract(v, wN, 0.75);
      float downRate = max(-refrV.y, 0.20);
      float d0 = max(0.0, -sub);
      vec3 bedP1 = terrainP + refrV * (d0 / downRate);
      float d1 = max(0.0, -substrate(bedP1.xz));
      vec3 bedP = terrainP + refrV * (0.5 * (d0 + d1) / downRate);
      float bedDepth = max(0.0, -substrate(bedP.xz));
      float optLen = bedDepth / downRate;

      // Shade submerged sand fingers, rippled silt shoals & pebbles with exact C0 lighting continuity across sub == 0!
      float bFineFade = 1.0 - band(0.025, 0.30, footprint);
      vec3 bedAlb = riverSedimentBed(bedP.xz, -bedDepth, bFineFade);
      float bedSh = willowGroundShadow(vec3(bedP.x, -bedDepth, bedP.z), sun);
      float bedNdl = max(sun.y, 0.0);
      float caust = (0.5 + 0.5 * sin(bedP.x * 7.5 + bedP.z * 5.2 + 2.5 * vnoise(wq1 * 1.4))) * exp(-bedDepth * 2.8) * band(0.01, 0.14, bedDepth) * bedSh;
      vec3 bedLit = bedAlb * (skyAmb + sunCol * (bedNdl + 0.18 * caust) * bedSh);

      // Beer-Lambert wavelength absorption + warm sunlit suspended river sediment in-scattering (zero mirror-black water!)
      vec3 waterTrans = exp(-optLen * vec3(1.85, 1.18, 0.92));
      float wSh = willowGroundShadow(terrainP, sun);
      vec3 sedimentScatter = vec3(0.115, 0.145, 0.095) * (skyAmb * 0.90 + sunCol * 0.56 * wSh);
      vec3 waterBody = bedLit * waterTrans + sedimentScatter * (1.0 - waterTrans);

      // C0 continuous Fresnel meniscus: matches wet-sand glaze right at bedDepth==0, rises cleanly into reflections offshore!
      float depthRamp = band(0.0, 0.28, bedDepth);
      float baseFres = 0.04 + 0.84 * pow(1.0 - sat(abs(dot(v, wN))), 4.2);
      float fres = baseFres * mix(0.28, 0.92, depthRamp);
      vec3 sunGlint = sunCol * pow(max(dot(reflV, sun), 0.0), 115.0) * 0.80 * wSh * depthRamp;
      bgColor = mix(waterBody, envCol, fres) + sunGlint;
    } else {
      float e = max(0.015, footprint * 0.85);
      vec2 dx = vec2(e, 0.0);
      float hx = height(q + dx) - height(q - dx);
      float hz = height(q + dx.yx) - height(q - dx.yx);
      vec3 terrainN = normalize(vec3(-hx, 2.0 * e, -hz));

      float rough, wetness;
      vec3 albedo = terrainMaterial(terrainP, terrainN, footprint, tauPhase, rough, wetness);

      // Multi-scale river-sand ripple, pebble & sedge-tuft normal detail
      float bFade = 1.0 - band(0.035, 0.34, footprint);
      vec2 bp1 = q * 4.4;
      vec2 bp2 = q * 16.0;
      vec3 bump1 = vec3(fbm(bp1 + vec2(0.12, 0.0)) - fbm(bp1 - vec2(0.12, 0.0)), 0.0,
                        fbm(bp1 + vec2(0.0, 0.12)) - fbm(bp1 - vec2(0.0, 0.12)));
      vec3 bump2 = vec3(vnoise(bp2 + vec2(0.25, 0.0)) - vnoise(bp2 - vec2(0.25, 0.0)), 0.0,
                        vnoise(bp2 + vec2(0.0, 0.25)) - vnoise(bp2 - vec2(0.0, 0.25)));
      terrainN = normalize(terrainN + bFade * (0.24 * bump1 + 0.14 * bump2));

      float vis = 1.0;
      float rT = 0.18;
      for (int i = 0; i < 28; i++) {
        vec3 a = terrainP + sun * rT;
        float g = a.y - height(a.xz);
        vis = min(vis, sat(0.5 + g / (0.04 + rT * 0.065)));
        if (vis < 0.01) break;
        rT += clamp(g * 0.55, rT * 0.15 + 0.09, rT * 0.32 + 0.50);
      }
      vis *= willowGroundShadow(terrainP, sun);

      float ndl = max(dot(terrainN, sun), 0.0);
      vec3 halfV = normalize(sun - v);
      float spec = pow(max(dot(terrainN, halfV), 0.0), mix(18.0, 64.0, wetness)) * (1.0 - rough) * 0.45 * vis;
      vec3 illum = skyAmb * (0.48 + 0.52 * terrainN.y) +
                   bounceCol * (0.52 - 0.48 * terrainN.y) +
                   sunCol * (ndl * vis + spec);
      bgColor = albedo * illum;
      // Wet shoreline sky-glaze sheen matched cleanly to shallow-water meniscus Fresnel
      if (wetness > 0.05) {
        vec3 wetEnv = skyColor(reflect(v, terrainN), sun, tauPhase, uLightMode);
        float wFres = 0.04 + 0.84 * pow(1.0 - sat(abs(dot(v, terrainN))), 4.2);
        bgColor = mix(bgColor, wetEnv, wetness * wFres * 0.28);
      }
    }

    // Both branches converge on one lit exposed-silt sample as film thickness
    // goes to zero. The transition follows bed elevation in metres on either
    // side of the moving camera, and retains spatial detail in the sediment.
    float filmWidth = mix(0.15, 0.26, vnoise(q * 0.57));
    float contactWeight = 1.0 - band(0.0, isWater ? filmWidth : filmWidth * 0.64, abs(sub));
    if (contactWeight > 0.0) {
      float eBed = max(0.035, footprint);
      vec2 tap = vec2(eBed, 0.0);
      vec3 siltNormal = normalize(vec3(substrate(q - tap) - substrate(q + tap), 2.0 * eBed,
                                       substrate(q - tap.yx) - substrate(q + tap.yx)));
      float shade = willowGroundShadow(vec3(q.x, sub, q.y), sun);
      float detail = 1.0 - band(0.025, 0.30, footprint);
      vec3 silt = riverSedimentBed(q, sub, detail);
      vec3 siltLight = skyAmb * (0.48 + 0.52 * siltNormal.y)
                     + bounceCol * (0.52 - 0.48 * siltNormal.y)
                     + sunCol * max(0.0, dot(siltNormal, sun)) * shade;
      bgColor = mix(bgColor, silt * siltLight, contactWeight);
    }

    // Keep distant banks crisp and unblurred; apply only gentle distance aerial perspective
    float haze = 1.0 - exp(-t / (HAZE * 1.15));
    float riverMist = (1.0 - exp(-t / 195.0)) * exp(-max(0.0, terrainP.y) * 0.28) * 0.22;
    vec3 fogCol = mix(vec3(0.64, 0.72, 0.76), skyColor(vec3(v.x, 0.05, v.z), sun, tauPhase, uLightMode) * 0.90, 0.56);
    if (uLightMode == 1) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    bgColor = mix(bgColor, fogCol, sat(haze + riverMist));

    if (uDebug == 1) {
      float rel = isWater ? 0.16 : (0.22 + 0.18 * sat(sub * 0.4));
      bgColor = isWater ? vec3(0.12, 0.16, 0.22) : vec3(rel, rel * 1.01, rel * 0.98);
    } else if (uDebug == 2) {
      vec3 landC;
      if (isWater) {
        float bath = exp(-abs(fract(-sub * 2.0) - 0.5) * 24.0);
        landC = mix(vec3(0.10, 0.22, 0.48), vec3(0.28, 0.65, 0.88), bath * 0.65 + (1.0 - sat(-sub)));
      } else {
        landC = sub < 0.35 ? vec3(0.24, 0.72, 0.76) : (sub < 1.8 ? vec3(0.76, 0.64, 0.36) : vec3(0.42, 0.56, 0.34));
        float contour = exp(-abs(fract(sub * 1.25) - 0.5) * 28.0);
        landC = mix(landC, vec3(0.96, 0.94, 0.86), contour * 0.45);
      }
      vec2 cellF = abs(fract(q / CELL) - 0.5);
      float gridL = band(0.475, 0.495, max(cellF.x, cellF.y));
      landC = mix(landC, vec3(0.18, 0.90, 0.95), gridL * 0.40);
      vec2 cid = floor(q / CELL);
      WillowSpec spD;
      if (getWillow(cid, spD)) {
        float rd = length(q - spD.root.xz);
        float ring = exp(-abs(rd - 0.65) * 14.0);
        landC = mix(landC, vec3(1.0, 0.88, 0.14), ring * 0.92);
      }
      bgColor = landC;
    }
  } else if (uDebug == 1) {
    bgColor = vec3(0.14, 0.16, 0.20);
  } else if (uDebug == 2) {
    bgColor = vec3(0.18, 0.22, 0.30);
  }

  // 2. Ray-Willow Multi-Layer Depth Impostor Traversal (front-to-back sorted slices + 3D trunks)
  vec3 wAccum;
  float wTrans, wFirstT, wSlices;
  traceWillows(eye, v, hitTerrain ? t : FAR, numSlices, sun, sunCol, skyAmb, bounceCol, tauPhase,
               uDebug, false, wAccum, wTrans, wFirstT, wSlices);

  vec3 color = wAccum + wTrans * bgColor;

  if (splitOpen && abs(gl_FragCoord.x - uResolution.x * 0.5) < 1.5) {
    color = vec3(1.0, 0.95, 0.85);
  }

  if (uDebug == 0) {
    color = aces(color * 1.06);
  }
  color = pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(g);
  }
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
