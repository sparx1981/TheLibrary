#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-62-raised-beach-staircase
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Postglacial raised beaches on a bare sub-arctic headland (inspired by Jura / Varanger / Svalbard).
// An asymmetric glaciated rocky promontory stepped by four isostatically uplifted wave-cut benches
// at discrete paleo sea levels, each crowned by organic multi-scale strandline cobble storm ridges
// and backed by craggy fractured paleo-cliff risers with talus aprons, transitioning above the
// marine limit into frost-shattered bedrock tors and below into a wet shingle foreshore and
// active foaming swash zone in a seamless 3.0-second loop.
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = present sea level; > 0.5 = Bench 2 paleo-transgression sea level (+8.4 m)
uniform int uLightMode;   // 0 = Hero/uLight, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero coastal panorama, 1 = Close-up swash & lower strandline cobble ridges
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (upper marine-limit shoulder looking seaward)
uniform int uLight;       // 0 = Default sun, 1 = High sun, 2 = Grazing sun (when uLightMode == 0)
uniform int uDebug;       // 0 = Beauty, 1 = Paleo sea-level epochs & strandlines, 2 = Landform/clast process map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 1550.0;
const float HAZE = 1500.0;

// Discrete postglacial paleo sea levels (metres above present MSL)
const float BENCH1_Y = 3.8;
const float BENCH2_Y = 8.4;
const float BENCH3_Y = 13.6;
const float BENCH4_Y = 19.4;

// Camera presets (world metres, +Y up)
const vec3 EYE     = vec3(42.0, 18.0, -58.0);
const vec3 LOOK    = vec3(-12.0, 10.5, 42.0);
const vec3 CLOSE   = vec3(19.0, 4.4, -18.0);
const vec3 CLOOK   = vec3(-9.0, 4.2, 16.0);
const vec3 REVERSE = vec3(-38.0, 26.5, 76.0);
const vec3 RLOOK   = vec3(14.0, 4.5, -24.0);

// Sun directions (low crisp high-latitude cross-light to carve every cobble ridge & fractured cliff riser)
const vec3 SUN_HERO    = vec3(0.76, 0.29, 0.58);
const vec3 SUN_HIGH    = vec3(0.36, 0.85, 0.38);
const vec3 SUN_GRAZING = vec3(0.92, 0.135, 0.37);
const vec3 SUN_BACKLIT = vec3(-0.30, 0.21, 0.93);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

float smax(float a, float b, float k) {
  return -smin(-a, -b, k);
}

// Hash without Sine (David Hoskins, MIT)
float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 R3 = mat2(0.5403, 0.8415, -0.8415, 0.5403);

float fbm(vec2 p) {
  float s = 0.54 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -9.4);
  s += 0.27 * vnoise(p);
  p = R2 * p * 2.05 + vec2(-11.3, 14.7);
  s += 0.13 * vnoise(p);
  p = R2 * p * 2.02 + vec2(5.9, -13.2);
  s += 0.06 * vnoise(p);
  return s;
}

float fbm2(vec2 p) {
  return 0.66 * vnoise(p) + 0.34 * vnoise(R2 * p * 2.07 + vec2(13.2, -7.8));
}

float ridge2(vec2 p) {
  return 1.0 - abs(2.0 * fbm2(p) - 1.0);
}

float ridge3(vec2 p) {
  float r = 0.58 * (1.0 - abs(2.0 * vnoise(p) - 1.0));
  p = R2 * p * 2.08 + vec2(9.1, -5.3);
  r += 0.28 * (1.0 - abs(2.0 * vnoise(p) - 1.0));
  p = R2 * p * 2.04 + vec2(-7.4, 11.8);
  r += 0.14 * (1.0 - abs(2.0 * vnoise(p) - 1.0));
  return r;
}

// Deterministic rounded cobble Voronoi cells with aspect elongation (natural wave-flattened beach pebbles)
vec3 cobbleCells(vec2 p) {
  vec2 b = floor(p);
  float d1 = 8.0, d2 = 9.0, id = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b + vec2(float(i), float(j));
      vec2 h = hash2(g);
      vec2 v = g + 0.14 + 0.72 * h - p;
      // Subtle random oval aspect per cobble so clasts never look like uniform spheres
      float ang = h.y * TAU;
      float ca = cos(ang), sa = sin(ang);
      vec2 vr = vec2(ca * v.x + sa * v.y, -sa * v.x + ca * v.y) * vec2(0.86, 1.16);
      float d = dot(vr, vr);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        id = h.x;
      } else if (d < d2) {
        d2 = d;
      }
    }
  }
  float s1 = sqrt(d1);
  return vec3(s1, sqrt(d2) - s1, id);
}

float animPhase() {
  return fract(uTime / 3.0) * TAU;
}

float seaDatum() {
  return uOpen > 0.5 ? (BENCH2_Y - 0.15) : 0.0;
}

// C1-smooth geological ridge (prevents pinched knife-edge peaks on distant fjord mountains!)
float sridge(float x) {
  float d = 2.0 * x - 1.0;
  return 1.0 - sqrt(d * d + 0.09);
}

float smoothRidge3(vec2 p) {
  float r = 0.58 * sridge(vnoise(p));
  p = R2 * p * 2.04 + vec2(9.1, -5.3);
  r += 0.28 * sridge(vnoise(p));
  p = R2 * p * 2.02 + vec2(-7.4, 11.8);
  r += 0.14 * sridge(vnoise(p));
  return r;
}

// Craggy rocky offshore skerry reef with broad submerged wave-cut rock apron (no hard cookie-cutter cliff cut)
float headlandCoord(vec2 p, out float promontory, out float farMask, out float isSkerry) {
  float coveCurve = 12.5 * sin(p.y * 0.028 + 0.4) - 8.5 * cos(p.y * 0.055 - 0.6) +
                    10.5 * (fbm2(p * 0.012 + vec2(3.1, -1.7)) - 0.5);
  float tipWrap = max(p.y - 116.0, 0.0);
  float shoreX = 6.0 + coveCurve - 0.011 * tipWrap * tipWrap;
  float dMain = shoreX - p.x;

  // Midground rocky spur promontory jutting into the sound
  float dSpur = 19.5 - length((p - vec2(12.0, 96.0)) * vec2(0.86, 0.55)) +
                4.2 * (fbm2(p * 0.032 + 5.0) - 0.5);
  float dNear = smax(dMain, dSpur, 9.5);

  // Broad connected offshore skerry reef shelf sloping gently beneath clear shallow water
  vec2 skRel = p - vec2(45.0, 48.0);
  float dSkerry = 9.2 - length(skRel * vec2(0.58, 1.05) + vec2(3.8 * (fbm2(p * 0.075) - 0.5), 2.0 * (fbm2(p * 0.09 + 4.0) - 0.5))) +
                  3.2 * (smoothRidge3(p * 0.085) - 0.5);
  isSkerry = band(dNear - 2.0, dNear + 2.0, dSkerry) * band(-6.0, 4.0, dSkerry);
  dNear = smax(dNear, dSkerry, 4.5);

  promontory = band(-6.0, 14.0, coveCurve) * (1.0 - band(130.0, 175.0, p.y));
  farMask = band(235.0, 340.0, p.y);
  return dNear;
}

// Layered receding glacial fjord headlands with broad connected coastal toes & rounded massif shoulders (zero pinched tips!)
float distantFjordHeight(vec2 p) {
  // Nearer fjord cape (~395 m) with broad gently sloping coastal apron into the sound
  float dCape = (p.y - 385.0) - 70.0 * sin(p.x * 0.0065 + 1.4) + 0.16 * max(p.x + 120.0, 0.0) -
                34.0 * (fbm2(p * 0.005) - 0.5);
  float capeFoot = band(-45.0, 85.0, dCape);
  float capeMass = band(10.0, 190.0, dCape);
  float capeH = -7.5 + 8.5 * capeFoot + capeMass * (22.0 * fbm(p * 0.0075 + vec2(4.2, -2.1)) +
                                                     14.0 * smoothRidge3(p * 0.0085));
  // Farther mistier glaciated mountain range (~550 m) with broad rolling shoulders (no pinched triangles!)
  float dFar = (p.y - 540.0) - 115.0 * sin(p.x * 0.0038 + 0.6) - 58.0 * (fbm2(p * 0.0032 + 7.0) - 0.5);
  float farFoot = band(-60.0, 110.0, dFar);
  float farMass = band(25.0, 260.0, dFar);
  float farH = -7.5 + 10.0 * farFoot + farMass * (38.0 * fbm(p * 0.0042 + vec2(1.4, -3.2)) +
                                                  24.0 * smoothRidge3(p * 0.0055));
  return max(capeH, farH);
}

struct StairData {
  float h;
  float benchIdx;     // 0 = active shore/seabed, 1..4 = paleo benches, 5 = above marine limit
  float cliffMask;    // 1 on steep fractured wave-cut paleo-cliff risers
  float talusMask;    // 1 on frost-shattered angular scree fans at riser bases
  float ridgeCrest;   // 1 on concentric strandline cobble ridge crests
  float notchLine;    // 1 along exact paleo-shoreline cliff-foot notch
  float dCoast;
  float isDistant;
  float isSkerry;
};

StairData evalStaircase(vec2 p, bool detailed) {
  StairData s;
  float prom = 0.0, farM = 0.0, skerryM = 0.0;
  float d = headlandCoord(p, prom, farM, skerryM);
  s.dCoast = d;
  s.isDistant = farM;
  s.isSkerry = skerryM;

  if (farM > 0.995) {
    s.h = distantFjordHeight(p);
    s.benchIdx = s.h > 20.0 ? 5.0 : (s.h > 10.0 ? 3.0 : (s.h > 2.0 ? 1.0 : 0.0));
    s.cliffMask = band(2.0, 18.0, s.h) * 0.45;
    s.talusMask = 0.0;
    s.ridgeCrest = 0.0;
    s.notchLine = 0.0;
    return s;
  }

  float macroN = fbm2(p * 0.020);
  float medN   = detailed ? fbm(p * 0.082) : fbm2(p * 0.082);
  float cliffCrag = ridge3(p * 0.068 + vec2(2.4, -4.1));

  // Vary bench width organically along strike (wider shingle sweeps in embayments, tighter steps on promontories)
  float widthScale = mix(1.12, 0.84, prom) + 0.14 * (macroN - 0.5);
  float dw = d * widthScale + 2.4 * (macroN - 0.5) + 0.72 * (medN - 0.5);

  // Varied foreshore shelf geometry: gentle wave-cut cobble ramp in coves, broad submerged rock-apron shoal around skerry
  float shelfSlope = mix(6.5, 4.8, prom);
  float h = -6.8 + 5.9 * band(-34.0, -4.5, dw) + 2.35 * band(-7.5, 4.8, dw);
  // Broad submerged cobble/boulder shelf extending offshore (prevents sharp cliff drop at shoreline)
  h += 0.55 * exp(-sq((dw + 9.5) / 5.5)) * (0.55 + 0.45 * medN);
  // Active storm shingle berm above swash
  h += (0.62 * (0.72 + 0.45 * vnoise(p * 0.045))) * exp(-sq((dw - 5.6) / 2.2)) * (1.0 - skerryM);
  // Offshore skerry: broad sloping submerged reef apron rising organically to a low craggy rock back
  h += skerryM * (0.65 * band(-5.0, 1.5, dw) + (1.15 + 1.25 * cliffCrag) * band(0.5, 5.2, dw));

  // --- Four isostatically uplifted wave-cut benches with craggy fractured cliff risers ---
  // Modulate riser positions slightly with fracture noise so cliff walls aren't ruler-extruded!
  float cliffJagged = 1.15 * (cliffCrag - 0.5) + 0.85 * (medN - 0.5);
  float rw = mix(3.4, 2.0, prom);
  float s1 = band(9.5  - rw * 0.5, 9.5  + rw * 0.5, dw + cliffJagged * 0.75);
  float s2 = band(23.5 - rw * 0.5, 23.5 + rw * 0.5, dw + cliffJagged * 0.95);
  float s3 = band(38.0 - rw * 0.5, 38.0 + rw * 0.5, dw + cliffJagged * 1.05);
  float s4 = band(53.0 - rw * 0.5, 53.0 + rw * 0.5, dw + cliffJagged * 1.15);
  float s5 = band(67.2, 75.8, dw + cliffJagged * 1.45);

  float tilt1 = 0.62 * band(11.0, 22.0, dw);
  float tilt2 = 0.68 * band(25.0, 36.5, dw);
  float tilt3 = 0.72 * band(39.5, 51.5, dw);
  float tilt4 = 0.74 * band(54.5, 66.5, dw);

  h += s1 * 2.55 + tilt1;
  h += s2 * 4.00 + tilt2;
  h += s3 * 4.55 + tilt3;
  h += s4 * 5.10 + tilt4;

  // Frost-shattered glaciated bedrock massif above the marine limit (broad connected shoulders, no pinched peaks)
  float torRidges = 7.6 * smoothRidge3(p * 0.024 + vec2(1.7, -3.4)) + 4.8 * fbm2(p * 0.052) +
                    0.15 * max(dw - 72.0, 0.0);
  h += s5 * (4.4 + torRidges);

  // Natural meltwater/erosion cross-chutes incising the paleo-cliff risers & dumping scree cones onto the benches below
  float chuteWave = ridge2(vec2(p.y * 0.036 + 0.8 * macroN, p.x * 0.011));
  float chuteCut  = pow(sat(chuteWave - 0.54) / 0.46, 2.0) * band(14.0, 62.0, dw);
  h -= 1.85 * chuteCut * (0.45 + 0.55 * s5);

  float c1 = 4.0 * s1 * (1.0 - s1);
  float c2 = 4.0 * s2 * (1.0 - s2);
  float c3 = 4.0 * s3 * (1.0 - s3);
  float c4 = 4.0 * s4 * (1.0 - s4);
  float c5 = 4.0 * s5 * (1.0 - s5);
  s.cliffMask = sat(c1 + c2 + c3 + c4 + c5 + skerryM * 0.85);

  // Exact paleo-shoreline cliff-foot notches
  float n0 = exp(-sq((dw - 7.8)  / 0.65));
  float n1 = exp(-sq((dw - 21.8) / 0.65));
  float n2 = exp(-sq((dw - 36.2) / 0.65));
  float n3 = exp(-sq((dw - 51.2) / 0.70));
  float n4 = exp(-sq((dw - 66.8) / 0.75));
  s.notchLine = sat(n0 + n1 + n2 + n3 + n4) * (1.0 - skerryM);
  h -= 0.28 * s.notchLine;

  // --- Organic Non-Repetitive Concentric Strandline Cobble Storm Ridges ---
  float b1Mask = band(11.4, 13.4, dw) * (1.0 - band(19.8, 21.8, dw));
  float b2Mask = band(25.4, 27.4, dw) * (1.0 - band(34.2, 36.2, dw));
  float b3Mask = band(39.9, 41.9, dw) * (1.0 - band(49.2, 51.2, dw));
  float b4Mask = band(54.9, 56.9, dw) * (1.0 - band(64.6, 66.6, dw));
  float benchInterior = sat(b1Mask + b2Mask + b3Mask + b4Mask) * (1.0 - skerryM);

  // Variable ridge wavelength, storm-packet modulation, and bifurcating secondary crests (eliminates corduroy repetition!)
  float phaseWarp = 2.1 * (fbm2(p * 0.026 + vec2(5.1, -2.3)) - 0.5) + 0.9 * sin(p.y * 0.048);
  float pMain = dw * 1.85 + phaseWarp;
  float pBif  = dw * 3.15 - phaseWarp * 0.85 + 1.4 * vnoise(p * 0.035);
  float stormEnv = 0.45 + 0.55 * fbm2(vec2(p.y * 0.028, dw * 0.14) + 3.0);
  // Asymmetric storm-berm wave: steeper seaward face, broader shingle crest
  float w1 = pow(sat(0.5 + 0.5 * sin(pMain + 0.32 * cos(pMain))), 1.55);
  float w2 = pow(sat(0.5 + 0.5 * sin(pBif)), 2.2) * band(0.38, 0.76, vnoise(p * 0.032 + 9.0));
  float ridgeProfile = sat(mix(w1, max(w1 * 0.82, w2 * 0.78), 0.42) * (0.55 + 0.65 * stormEnv));

  // Occasional storm overwash gaps / drainage swales interrupting individual berms
  float overwash = 1.0 - 0.55 * band(0.64, 0.86, fbm2(vec2(p.y * 0.062, dw * 0.035)));
  float ridgeAmp = (0.50 * b1Mask + 0.56 * b2Mask + 0.48 * b3Mask + 0.40 * b4Mask) * overwash * (0.76 + 0.24 * medN);
  h += ridgeProfile * ridgeAmp;
  s.ridgeCrest = sat(ridgeProfile * benchInterior * overwash + exp(-sq((dw - 5.4) / 1.45)) * 0.82 * (1.0 - skerryM));

  // Angular frost-shattered bedrock buttresses & vertical cleavage ribs on steep paleo-cliff risers
  float buttress = (0.68 * (cliffCrag - 0.42) + 0.36 * sin(p.y * 0.28 + 3.2 * macroN) * (0.5 + 0.5 * medN)) *
                   sat(s.cliffMask * 1.15 + s5 * 1.10);
  h += buttress;

  // Scree & angular talus fans spilling out below paleo-cliff chutes onto the rear of each bench
  float talusBand = sat(exp(-sq((dw - 20.5) / 2.2)) + exp(-sq((dw - 34.8) / 2.2)) +
                        exp(-sq((dw - 49.8) / 2.2)) + exp(-sq((dw - 65.0) / 2.4)));
  float talusFan = talusBand * (0.35 + 0.85 * band(0.32, 0.78, chuteWave + 0.25 * medN)) * (1.0 - skerryM);
  s.talusMask = sat(talusFan);
  h += s.talusMask * (0.52 + 0.35 * cliffCrag);

  // Multi-scale physical cobble & angular boulder relief on close-up detail pass
  if (detailed) {
    float cobbleZone = sat(benchInterior + band(-2.0, 8.0, dw) * (1.0 - s1)) * (1.0 - skerryM);
    vec3 cb1 = cobbleCells(p * 1.85);
    vec3 cb2 = cobbleCells(R3 * p * 3.65 + vec2(7.3, -4.1));
    float d1 = sq(1.0 - band(0.14, 0.56, cb1.x));
    float d2 = sq(1.0 - band(0.14, 0.56, cb2.x));
    float clastH = mix(d2 * (0.6 + 0.4 * cb2.z), d1 * (0.6 + 0.4 * cb1.z), 0.35 + 0.55 * s.ridgeCrest);
    h += cobbleZone * (0.032 + 0.036 * s.ridgeCrest) * (clastH - 0.25);
    // Crisp fractured rock roughness on cliff risers & talus blocks
    h += sat(s.cliffMask + s.talusMask * 0.7) * 0.16 * (ridge2(p * 1.05) - 0.5);
  }

  if (farM > 0.005) {
    h = mix(h, distantFjordHeight(p), farM);
  }

  s.benchIdx = 0.0;
  if (dw > 9.5)  s.benchIdx = 1.0;
  if (dw > 23.5) s.benchIdx = 2.0;
  if (dw > 38.0) s.benchIdx = 3.0;
  if (dw > 53.0) s.benchIdx = 4.0;
  if (dw > 69.0) s.benchIdx = 5.0;
  s.h = h;
  return s;
}

float terrainHeight(vec2 p) {
  return evalStaircase(p, false).h;
}

float terrainHeightHi(vec2 p) {
  return evalStaircase(p, true).h;
}

// Refracted swell + surging active swash sheet (seamless 3.0s loop)
float waterLevel(vec2 p, out float swashPhase, out float swashPulse) {
  float ph = animPhase();
  float datum = seaDatum();
  float prom = 0.0, farM = 0.0, skM = 0.0;
  float d = headlandCoord(p, prom, farM, skM);

  float groupMod = 0.65 + 0.35 * fbm2(p * 0.022 + vec2(0.0, 2.3));
  float arg1 = -d * 0.29 + 0.055 * p.y + 1.8 * vnoise(p * 0.030) + ph;
  float arg2 = -d * 0.50 - 0.095 * p.y + 1.5 * vnoise(p * 0.045 + 7.0) + 2.0 * ph;
  float offshore = 1.0 - band(-16.0, 2.0, d);
  float swell = (0.22 * sin(arg1) + 0.09 * sin(arg2)) * groupMod * (0.32 + 0.68 * offshore);

  swashPulse = 0.5 + 0.5 * sin(ph - d * 0.24 + 1.1 * sin(p.y * 0.075));
  float swashSheet = (0.30 * swashPulse + 0.06) * band(-9.0, 1.5, d) * (1.0 - band(3.6, 7.2, d));
  if (uOpen > 0.5) {
    swashSheet = 0.16 * swashPulse * band(20.0, 24.0, d) * (1.0 - band(27.0, 31.0, d));
  }
  swashPhase = arg1;
  return datum + swell + swashSheet * (1.0 - farM);
}

float waterHeight(vec2 p) {
  float sp, su;
  return waterLevel(p, sp, su);
}

// Crisp sub-arctic North Atlantic sky with layered marine stratocumulus
vec3 skyColor(vec3 rd, vec3 sunDir, vec3 sunCol) {
  float y = max(0.001, rd.y);
  float s = max(dot(rd, sunDir), 0.0);
  float ph = animPhase();

  vec3 zenith  = vec3(0.075, 0.20, 0.45);
  vec3 horizon = mix(vec3(0.58, 0.70, 0.80), vec3(0.95, 0.80, 0.60), pow(s, 2.6));
  if (uLightMode == 2) {
    zenith  = vec3(0.065, 0.15, 0.34);
    horizon = mix(vec3(0.50, 0.58, 0.68), vec3(1.04, 0.68, 0.36), pow(s, 2.1));
  } else if (uLightMode == 3) {
    zenith  = vec3(0.08, 0.17, 0.36);
    horizon = mix(vec3(0.52, 0.63, 0.74), vec3(1.12, 0.76, 0.44), pow(s, 1.9));
  }
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.46));
  col += sunCol * 0.20 * pow(s, 7.0) * (1.0 - 0.55 * sat(y));

  vec2 q = rd.xz / (y + 0.065);
  q = R2 * q * vec2(0.65, 1.35) + vec2(18.0, -7.0);
  vec2 drift = vec2(0.08 * sin(ph), 0.05 * cos(ph));
  float cl = 0.62 * fbm(q * 0.65 + drift) + 0.26 * fbm(q * 2.3 - drift * 1.4) + 0.12 * vnoise(q * 7.6);
  float clMask = band(0.46, 0.72, cl) * band(0.015, 0.17, y);
  float clLit = band(0.44, 0.69, cl + 0.09 * pow(s, 2.0));
  vec3 cShadow = mix(vec3(0.32, 0.40, 0.52), vec3(0.58, 0.54, 0.54), pow(s, 2.4));
  vec3 cBright = mix(vec3(0.96, 0.98, 1.02), sunCol * 0.74, 0.34 + 0.36 * pow(s, 2.0));
  col = mix(col, mix(cShadow, cBright, clLit), clMask * 0.85);

  col += sunCol * (0.26 * pow(s, 24.0) + 0.62 * band(0.9985, 0.9999, s));
  return col;
}

// ACES fitted filmic tonemap (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840,
                       0.35458, 0.90834, 0.13383,
                       0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327,
                      -0.53108,  1.10813, -0.07276,
                      -0.07367, -0.00605,  1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

// Physically differentiated materials: dark fractured metamorphic sea-cliffs vs pale bleached sorted quartzite shingle
void evalMaterial(vec3 p, vec3 N, StairData st, float px, float waterY,
                  out vec3 albedo, out float wetMask, out vec3 microN) {
  vec2 q = p.xz;
  float macro = fbm(q * 0.055);
  float med   = fbm(q * 0.30);
  float fine  = fbm2(q * 1.65);

  // Dual-scale rotated non-grid cobbles (boulders on storm crests + sorted medium beach shingle)
  float fadeBig = 1.0 - band(0.032, 0.20, px);
  float fadeMed = 1.0 - band(0.012, 0.09, px);

  // Physically differentiated raised-beach chronosequence:
  // Active shore = clean wet dark/grey shingle -> Bench 1 = bright bleached pale quartzite ->
  // Bench 2 = warm buff-grey + subtle map lichen -> Bench 3 & 4 = olive-moss & russet tundra swales contrasting bright pale storm crests!
  float b1Age = band(1.8, 5.2, p.y);
  float b2Age = band(6.4, 10.2, p.y);
  float b3Age = band(11.6, 16.5, p.y);

  vec3 shingleCrest = mix(vec3(0.42, 0.43, 0.43), vec3(0.64, 0.61, 0.54), b1Age * (0.55 + 0.45 * med));
  // Upper older crests gain subtle warm ivory-buff weathering while staying distinctly pale against dark cliff risers
  shingleCrest = mix(shingleCrest, vec3(0.56, 0.53, 0.44), b2Age * 0.45);
  vec3 shingleSwale = mix(vec3(0.20, 0.22, 0.24), vec3(0.30, 0.29, 0.26), med);
  shingleSwale = mix(shingleSwale, vec3(0.23, 0.25, 0.16), b2Age * 0.55);
  shingleSwale = mix(shingleSwale, vec3(0.16, 0.20, 0.095), b3Age * 0.72);
  vec3 cobbleCol = mix(shingleSwale, shingleCrest, sat(0.16 + 0.78 * st.ridgeCrest + 0.12 * (macro - 0.5)));

  // Sharp geological differentiation computed BEFORE cobble bump so cobble fish-scales NEVER bleed onto steep cliff risers!
  float slopeRock = 1.0 - band(0.74, 0.92, N.y);
  float summitMask = band(BENCH4_Y + 0.6, BENCH4_Y + 4.2, p.y);
  float cobbleCover = (1.0 - sat(slopeRock * 1.45 + st.cliffMask * 0.92 + st.isSkerry * 1.25)) *
                      (1.0 - summitMask) * (1.0 - st.isDistant);
  cobbleCover = sat(cobbleCover + st.ridgeCrest * 0.55 * (1.0 - summitMask) * (1.0 - st.isDistant) * (1.0 - st.cliffMask * 0.95));

  vec3 bump = vec3(0.0);
  if (fadeBig > 0.01 && cobbleCover > 0.05 && st.isDistant < 0.5) {
    vec3 c1 = cobbleCells(q * 2.10);
    vec3 c2 = cobbleCells(R3 * q * 4.25 + vec2(7.3, -4.1));
    float sizeMix = sat(0.26 + 0.54 * st.ridgeCrest + 0.20 * st.talusMask);
    // Natural coastal lithology with softer realistic crevice shading (zero harsh black fish-scale outlines!)
    vec3 col1 = mix(vec3(0.28, 0.30, 0.33), vec3(0.62, 0.58, 0.51), c1.z);
    col1 = mix(col1, vec3(0.46, 0.36, 0.29), band(0.66, 0.90, hash(floor(q * 2.10) + 41.0)) * 0.50);
    vec3 col2 = mix(vec3(0.30, 0.32, 0.35), vec3(0.56, 0.53, 0.47), c2.z);
    float crev1 = 0.80 + 0.20 * band(0.02, 0.16, c1.y);
    float crev2 = 0.84 + 0.16 * band(0.02, 0.18, c2.y);
    vec3 multiClast = mix(col2 * crev2, col1 * crev1, sizeMix);
    cobbleCol = mix(cobbleCol, multiClast, fadeBig * cobbleCover * (0.48 + 0.32 * st.ridgeCrest));

    float e = 0.045;
    float h0 = mix(sq(1.0 - band(0.14, 0.56, c2.x)), sq(1.0 - band(0.14, 0.56, c1.x)), sizeMix);
    float hx = mix(sq(1.0 - band(0.14, 0.56, cobbleCells(R3 * (q + vec2(e, 0.0)) * 4.25 + vec2(7.3, -4.1)).x)),
                   sq(1.0 - band(0.14, 0.56, cobbleCells((q + vec2(e, 0.0)) * 2.10).x)), sizeMix);
    float hz = mix(sq(1.0 - band(0.14, 0.56, cobbleCells(R3 * (q + vec2(0.0, e)) * 4.25 + vec2(7.3, -4.1)).x)),
                   sq(1.0 - band(0.14, 0.56, cobbleCells((q + vec2(0.0, e)) * 2.10).x)), sizeMix);
    bump += vec3(h0 - hx, 0.0, h0 - hz) * (1.25 * fadeBig * cobbleCover);
  }
  if (fadeMed > 0.01 && cobbleCover > 0.05 && st.isDistant < 0.5) {
    vec3 cFine = cobbleCells(R2 * q * 7.2 + vec2(-3.4, 9.1));
    cobbleCol *= mix(1.0, (0.92 + 0.16 * cFine.z) * (0.88 + 0.12 * band(0.02, 0.18, cFine.y)), fadeMed * cobbleCover * 0.55);
  }

  // Dark weathered metamorphic quartzite-slate bedrock on steep paleo-cliff risers, skerry & summit tors
  // Deliberately darker & cooler than the bleached pale shingle benches so every paleo step separates crisply!
  float rockCrack = ridge3(q * 0.32 + vec2(p.y * 0.25, -p.y * 0.14));
  float strata = mix(0.5 + 0.5 * sin(p.y * 1.75 + 3.4 * macro + 0.20 * q.x), 0.5, st.isDistant);
  vec3 cliffCharcoal = vec3(0.052, 0.062, 0.078);
  vec3 cliffOchre    = vec3(0.19, 0.165, 0.138);
  vec3 bedrock = mix(cliffCharcoal, cliffOchre, 0.45 * med + 0.35 * strata + 0.20 * rockCrack);
  bedrock *= mix(0.68 + 0.44 * rockCrack, 0.90 + 0.18 * macro, st.isDistant);
  float ironStain = st.cliffMask * band(0.50, 0.80, fbm(vec2(q.y * 0.18, p.y * 0.08) + 4.0)) * (1.0 - st.isDistant);
  bedrock = mix(bedrock, vec3(0.24, 0.145, 0.080), ironStain * 0.52);

  vec3 base = mix(bedrock, cobbleCol, cobbleCover);
  // Angular frost-shattered scree talus apron darkening the rear bench foot beneath each cliff riser
  vec3 talusCol = mix(bedrock * 1.15, cobbleCol * 0.74, 0.45);
  base = mix(base, talusCol, st.talusMask * 0.72 * (1.0 - st.isDistant));

  // --- Paleo-chronosequence biological weathering patina ---
  float age = band(BENCH1_Y + 1.5, BENCH4_Y + 2.5, p.y);
  float swale = (1.0 - st.ridgeCrest) * band(0.74, 0.95, N.y) * (1.0 - st.cliffMask);
  float mapLichen = age * band(0.42, 0.72, fbm(q * 0.24 + 5.0)) * band(0.55, 0.90, N.y) * (1.0 - st.isDistant);
  vec3 lichenCol = mix(vec3(0.24, 0.26, 0.145), vec3(0.35, 0.32, 0.155), med);
  base = mix(base, lichenCol, mapLichen * 0.46);

  // Sparse wind-clipped sub-arctic crowberry/moss cushions tucked strictly in sheltered upper swales & summit pockets
  float tundraMask = band(BENCH2_Y + 1.5, BENCH4_Y + 3.0, p.y) * sat(swale + summitMask * band(0.72, 0.94, N.y)) *
                     band(0.45, 0.74, fbm(q * 0.14 - 3.0));
  vec3 tundraCol = mix(vec3(0.095, 0.135, 0.056), vec3(0.23, 0.16, 0.068), fbm(q * 0.45));
  base = mix(base, tundraCol, tundraMask * 0.72);

  // Spray-zone orange Xanthoria lichen on rocky ledges 1.8..5.5 m above datum
  float sprayBand = band(waterY + 1.4, waterY + 2.7, p.y) * (1.0 - band(waterY + 4.8, waterY + 6.8, p.y));
  float orangeLichen = sprayBand * (1.0 - cobbleCover * 0.78) * band(0.56, 0.80, fbm(q * 0.75)) * (1.0 - st.isDistant);
  base = mix(base, vec3(0.44, 0.27, 0.070), orangeLichen * 0.50);

  // Dark seaweed/kelp wrack strandline right above the active high-tide swash reach
  float wrack = exp(-sq((p.y - (waterY + 1.15)) / 0.36)) * band(0.44, 0.74, fbm(q * 0.85 + 2.0)) * (1.0 - st.isDistant);
  base = mix(base, vec3(0.060, 0.050, 0.028), wrack * 0.60);

  // Continuous wet substrate transition from submerged cobbles -> glistening wet swash apron -> dry shingle
  float swashReach = waterY + 1.65 + 0.55 * (med - 0.5);
  wetMask = (1.0 - band(waterY - 0.25, swashReach, p.y)) * (1.0 - st.isDistant);
  base *= mix(1.0, 0.48, wetMask);

  // Fractured cliff micro-bump on exposed rock risers & talus
  float rockBumpFade = (1.0 - band(0.04, 0.42, px)) * (1.0 - cobbleCover) * (1.0 - st.isDistant);
  if (rockBumpFade > 0.01) {
    vec2 bp = q * 1.45 + vec2(p.y * 0.85, 0.0);
    float b0 = fbm2(bp);
    bump += vec3(fbm2(bp + vec2(0.14, 0.0)) - b0, 0.0, fbm2(bp + vec2(0.0, 0.14)) - b0) * (1.35 * rockBumpFade);
  }
  microN = normalize(N + bump);
  albedo = base;
}

// uDebug == 1: Paleo Sea-Level Epochs & Concentric Strandline Chronosequence
vec3 debugPalette1(vec3 p, vec3 N, StairData st, float waterY, float depth) {
  vec3 c;
  if (depth > 0.02) {
    c = mix(vec3(0.14, 0.66, 0.78), vec3(0.06, 0.20, 0.44), band(0.0, 5.5, depth));
  } else if (st.benchIdx < 0.5) {
    c = vec3(0.28, 0.74, 0.76);
  } else if (st.benchIdx < 1.5) {
    c = vec3(0.22, 0.70, 0.52);
  } else if (st.benchIdx < 2.5) {
    c = vec3(0.46, 0.78, 0.30);
  } else if (st.benchIdx < 3.5) {
    c = vec3(0.86, 0.68, 0.22);
  } else if (st.benchIdx < 4.5) {
    c = vec3(0.88, 0.42, 0.24);
  } else {
    c = vec3(0.46, 0.48, 0.56);
  }
  float shade = 0.44 + 0.56 * sat(dot(N, normalize(vec3(0.65, 0.62, 0.44))));
  if (depth <= 0.02) c *= shade;
  c = mix(c, vec3(0.98, 0.92, 0.40), st.ridgeCrest * 0.56 * (1.0 - band(0.0, 0.08, depth)));
  c = mix(c, vec3(0.96, 0.98, 1.0), st.notchLine * 0.80 * (1.0 - band(0.0, 0.08, depth)));
  float shoreLine = exp(-sq((st.h - waterY) / 0.22));
  c = mix(c, vec3(0.96, 1.0, 1.0), shoreLine * 0.90);
  return c;
}

// uDebug == 2: Landform Process & Representation Diagnostic
vec3 debugPalette2(vec3 p, vec3 N, StairData st, float depth, float t) {
  float slopeSteep = 1.0 - band(0.68, 0.92, N.y);
  float rChan = sat(st.cliffMask * 0.85 + slopeSteep * 0.75);
  float gChan = sat((1.0 - rChan) * (0.35 + 0.65 * st.ridgeCrest)) * (1.0 - band(0.0, 0.08, depth));
  float bChan = sat(depth / 4.5 + 0.35 * band(0.0, 0.15, depth));
  vec3 c = vec3(0.14 + 0.78 * rChan, 0.14 + 0.76 * gChan, 0.14 + 0.80 * bChan);
  // Highlight frost-shattered scree talus aprons in warm ochre-orange
  c = mix(c, vec3(0.86, 0.58, 0.22), st.talusMask * 0.55 * (1.0 - band(0.0, 0.08, depth)));
  float shade = 0.52 + 0.48 * sat(dot(N, normalize(vec3(0.55, 0.74, 0.38))));
  if (depth <= 0.02) c *= shade;
  float elevLine = 1.0 - band(0.04, 0.14, abs(fract(st.h / 5.0 + 0.5) - 0.5) * 5.0);
  float gridX = 1.0 - band(0.12, 0.32, abs(fract(p.x / 20.0 + 0.5) - 0.5) * 20.0);
  float gridZ = 1.0 - band(0.12, 0.32, abs(fract(p.z / 20.0 + 0.5) - 0.5) * 20.0);
  float grid = max(gridX, gridZ) * (1.0 - band(160.0, 480.0, t));
  c = mix(c, vec3(0.95, 0.96, 0.98), max(elevLine * 0.55 * (1.0 - band(0.0, 0.08, depth)), grid * 0.25));
  return c;
}

void main() {
  vec3 eye = EYE, look = LOOK;
  int viewSel = uView;
  if (viewSel == 0 && uCamMode == 1) viewSel = 1;
  if (viewSel == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (viewSel == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(fwd, abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0)));
  vec3 up = cross(right, fwd);
  eye += uSlide * right;
  if (length(uEye - uTarget) <= 0.001) {
    float floorY = max(terrainHeight(eye.xz), waterHeight(eye.xz)) + 0.85;
    eye.y = max(eye.y, floorY);
  }

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 rd = normalize(fwd + 0.52 * (uv.x * right + uv.y * up));

  vec3 sunDir = normalize(SUN_HERO);
  vec3 sunCol = vec3(2.25, 1.98, 1.62);
  vec3 skyAmb = vec3(0.26, 0.38, 0.54);
  if (uLightMode == 0) {
    if (uLight == 1) {
      sunDir = normalize(SUN_HIGH);
      sunCol = vec3(2.15, 2.08, 1.96);
      skyAmb = vec3(0.30, 0.44, 0.60);
    } else if (uLight == 2) {
      sunDir = normalize(SUN_GRAZING);
      sunCol = vec3(2.55, 1.70, 1.04);
      skyAmb = vec3(0.22, 0.32, 0.48);
    }
  } else if (uLightMode == 1) {
    sunDir = normalize(vec3(0.74, 0.38, 0.55));
    sunCol = vec3(2.05);
    skyAmb = vec3(0.36);
  } else if (uLightMode == 2) {
    sunDir = normalize(SUN_GRAZING);
    sunCol = vec3(2.65, 1.64, 0.95);
    skyAmb = vec3(0.22, 0.31, 0.47);
  } else if (uLightMode == 3) {
    sunDir = normalize(SUN_BACKLIT);
    sunCol = vec3(2.55, 1.82, 1.15);
    skyAmb = vec3(0.24, 0.34, 0.50);
  }

  float ceiling = 115.0;
  float t = 0.0, tPrev = 0.0;
  bool hit = false;
  if (eye.y > ceiling) {
    if (rd.y < -1e-4) t = (ceiling - eye.y) / rd.y;
    else t = FAR + 1.0;
  }

  int maxSteps = uReference ? 500 : 280;
  float stepScale = uReference ? 0.30 : 0.45;
  for (int i = 0; i < 500; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float surfY = max(terrainHeight(p.xz), waterHeight(p.xz));
    float gap = p.y - surfY;
    if (gap <= 0.0025 * (1.0 + 0.025 * t)) {
      hit = true;
      break;
    }
    tPrev = t;
    float dtMin = (uReference ? 0.04 : 0.09) + t * (uReference ? 0.0018 : 0.0042);
    float dt = max(dtMin, min(gap * stepScale, 12.0));
    t += dt;
  }

  vec3 col = skyColor(rd, sunDir, sunCol);

  if (hit) {
    float lo = tPrev, hi = t;
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (lo + hi);
      vec3 pm = eye + m * rd;
      if (pm.y > max(terrainHeight(pm.xz), waterHeight(pm.xz))) lo = m;
      else hi = m;
    }
    t = hi;
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / uResolution.y);

    StairData st = evalStaircase(q, true);
    float swashPhase = 0.0, swashPulse = 0.0;
    float wY = waterLevel(q, swashPhase, swashPulse);
    float depth = max(0.0, wY - st.h);

    float eps = max(0.055, footprint * 0.88);
    float hx = terrainHeightHi(q + vec2(eps, 0.0)) - terrainHeightHi(q - vec2(eps, 0.0));
    float hz = terrainHeightHi(q + vec2(0.0, eps)) - terrainHeightHi(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    if (uDebug == 1) {
      col = debugPalette1(p, N, st, wY, depth);
    } else if (uDebug == 2) {
      col = debugPalette2(p, N, st, depth, t);
    } else {
      float vis = 1.0;
      float reach = max(0.28, footprint * 2.0);
      for (int i = 0; i < 36; i++) {
        vec3 sp = p + sunDir * reach;
        if (sp.y > ceiling) break;
        float g = sp.y - terrainHeight(sp.xz);
        vis = min(vis, sat(0.5 + g / (0.14 + reach * 0.055)));
        if (vis < 0.005) { vis = 0.0; break; }
        reach += clamp(g * 0.55, 0.28 + reach * 0.08, 5.5 + reach * 0.22);
      }

      vec3 albedo, microN;
      float wet = 0.0;
      evalMaterial(vec3(q.x, st.h, q.y), N, st, footprint, wY, albedo, wet, microN);

      float ndl = max(dot(microN, sunDir), 0.0);
      float hemi = 0.44 + 0.56 * microN.y;
      float ao = 1.0 - 0.30 * st.notchLine - 0.16 * st.cliffMask * (1.0 - microN.y);
      vec3 bounce = vec3(0.14, 0.16, 0.19) * sat(-microN.y * 0.5 + 0.5) * 0.34;
      vec3 illum = (skyAmb * hemi + bounce) * ao + sunCol * ndl * vis;
      col = albedo * illum;

      vec3 H = normalize(sunDir - rd);
      float specPow = mix(18.0, 96.0, wet);
      float specGain = mix(0.05, 0.62, wet);
      col += sunCol * pow(max(dot(microN, H), 0.0), specPow) * specGain * vis;
      if (wet > 0.05) {
        float fresWet = 0.03 + 0.35 * pow(1.0 - sat(dot(-rd, microN)), 4.0) * wet;
        col = mix(col, skyColor(reflect(rd, microN), sunDir, sunCol) * 0.68, fresWet * 0.42);
      }

      if (depth > 0.001) {
        float ph = animPhase();
        // Multi-scale glancing-angle wind-chop & swell normals (zero horizontal grating in mid-sound!)
        float ampNear = 1.0 - band(0.10, 0.95, footprint);
        float ampWind = 1.0 - band(0.35, 3.2, footprint);
        vec2 wuv = q * 0.48;
        vec2 capGrad = vec2(
          vnoise(wuv * 3.1 + vec2(sin(ph), cos(ph)) * 0.45) - vnoise(wuv * 3.1 + vec2(0.18, 0.0) + vec2(sin(ph), cos(ph)) * 0.45),
          vnoise(wuv * 3.4 + vec2(cos(ph), -sin(ph)) * 0.45) - vnoise(wuv * 3.4 + vec2(0.0, 0.18) + vec2(cos(ph), -sin(ph)) * 0.45)
        );
        vec2 windUV = R2 * q * 0.14 + vec2(0.35 * sin(ph), -0.25 * cos(ph));
        vec2 windGrad = vec2(
          fbm2(windUV + vec2(0.15, 0.0)) - fbm2(windUV),
          fbm2(windUV + vec2(0.0, 0.15)) - fbm2(windUV)
        );
        // Damp wave slope cleanly right at the thin film edge so water-to-wet-cobble contact has zero normal pop
        float depthCalm = band(0.0, 0.28, depth);
        float swellTilt = 0.055 * cos(swashPhase) * ampNear * depthCalm;
        vec3 wn = normalize(vec3(swellTilt + (0.12 * capGrad.x * ampNear + 0.18 * windGrad.x * ampWind) * depthCalm,
                                 1.0,
                                 0.028 * cos(swashPhase * 1.4) * ampNear * depthCalm + (0.12 * capGrad.y * ampNear + 0.18 * windGrad.y * ampWind) * depthCalm));

        // Physical shallow transmission over continuous wet cobbles (no abrupt jump at depth = 0!)
        vec3 refr = refract(rd, wn, 1.0 / 1.333);
        float pathLen = depth / max(0.35, -refr.y);
        vec3 tr = exp(-pathLen * vec3(0.58, 0.22, 0.17));
        vec3 waterBody = mix(vec3(0.022, 0.130, 0.142), vec3(0.009, 0.042, 0.078), band(0.9, 7.0, pathLen));
        float sss = pow(sat(dot(rd, sunDir)), 3.0) * (0.35 + 0.65 * vis);
        waterBody += vec3(0.03, 0.16, 0.15) * sss * (1.0 - band(1.5, 8.0, depth));

        // At depth -> 0, refracted wet bed matches dry-side wet substrate (col) continuously!
        vec3 underCol = mix(col, albedo * illum * 0.85, band(0.0, 0.45, depth)) * tr + waterBody * (1.0 - tr);
        vec3 reflDir = reflect(rd, wn);
        vec3 reflSky = skyColor(reflDir, sunDir, sunCol);
        float windStreak = 0.78 + 0.22 * fbm2(q * vec2(0.022, 0.065) + vec2(0.2 * sin(ph), 0.0));
        // Ramp Fresnel reflection smoothly across shallow film depth & glancing view angle (eliminates hard waterline cut!)
        float filmRamp = band(0.0, max(0.22, footprint * 0.90), depth);
        float fres = (0.025 + 0.84 * pow(1.0 - sat(dot(-rd, wn)), 4.6)) * windStreak * filmRamp;
        vec3 waterCol = mix(underCol, reflSky * (0.66 + 0.34 * vis), fres);
        waterCol += sunCol * pow(max(dot(reflDir, sunDir), 0.0), 260.0) * vis * 0.92 * filmRamp;

        // Scale-dependent, wave-surge-driven foam ONLY where incoming swell crests actively break
        // (ZERO universal painted foam line around the shoreline or skerry!)
        float foamCells = ridge2(q * 1.45 + vec2(0.5 * sin(ph), 0.5 * cos(ph)));
        float foamWeb   = fbm(q * 0.82 - vec2(0.35 * cos(ph), 0.35 * sin(ph)));
        float wavePatch = band(0.34, 0.82, fbm2(q * 0.055 + vec2(0.2 * sin(ph), 0.2 * cos(ph))));
        // Scale-dependent fade so tiny distant shores/skerries never get thick painted white rings
        float surfScale = (1.0 - st.isDistant) * (1.0 - band(0.28, 1.40, footprint));
        // Active swash surge tongue only during positive wave-surge phase (not continuous!)
        float surgeAct  = band(0.22, 0.78, swashPulse) * wavePatch;
        float swashLace = band(0.04, 0.22, depth) * (1.0 - band(0.26, 1.05, depth)) *
                          pow(sat(foamCells), 1.9) * band(0.36, 0.72, foamWeb) * surgeAct * 0.85;
        // Patchy offshore shoaling breaker crest (depth ~0.55..1.1 m) where waves steepen
        float breaker   = exp(-sq((depth - 0.82) / 0.30)) * band(0.46, 0.78, foamWeb + 0.32 * sin(swashPhase)) *
                          wavePatch * (1.0 - st.isSkerry * 0.65);
        float foamMask  = sat((swashLace + breaker * 0.82) * surfScale);

        vec3 foamCol = vec3(0.86, 0.90, 0.93) * (skyAmb * 0.68 + sunCol * 0.40 * vis);
        waterCol = mix(waterCol, foamCol, foamMask);

        // Wavelength- & footprint-aware shallow edge coverage (eliminates razor-sharp land/water seams!)
        float edgeCoverage = band(0.0, max(0.14, footprint * 0.75), depth);
        col = mix(col, waterCol, edgeCoverage);
      }

      // Layered cool maritime atmospheric depth
      float haze = 1.0 - exp(-t / HAZE);
      float lowMist = (1.0 - band(-1.0, 18.0, p.y)) * (1.0 - exp(-t / 520.0)) * 0.22;
      vec3 fogCol = mix(vec3(0.48, 0.60, 0.70), skyColor(vec3(rd.x, 0.04, rd.z), sunDir, sunCol) * 0.88, 0.58);
      col = mix(col, fogCol, sat(haze + lowMist));
    }
  } else if (rd.y < 0.0 && uDebug == 0) {
    float openT = (seaDatum() - eye.y) / rd.y;
    float fres = 0.025 + 0.90 * pow(1.0 - sat(-rd.y), 5.0);
    vec3 deepSea = mix(vec3(0.011, 0.050, 0.088), skyColor(reflect(rd, vec3(0.0, 1.0, 0.0)), sunDir, sunCol), fres);
    vec3 fogCol = skyColor(vec3(rd.x, 0.035, rd.z), sunDir, sunCol) * 0.88;
    col = mix(deepSea, fogCol, 1.0 - exp(-openT / HAZE));
  }

  if (uDebug == 0) {
    col = aces(col * 1.08);
  }
  col = pow(max(col, 0.0), vec3(1.0 / 2.2));

  if (uLightMode == 1 && uDebug == 0) {
    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = vec3(lum);
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
