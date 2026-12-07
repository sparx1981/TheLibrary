#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-46-alpine-cushion-exposure
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum and cellular Voronoi distance adapted from Inigo Quilez (MIT).
// Alpine fellfield periglacial geomorphology, topographic + boulder-lee wind shelter,
// snow-persistence niche filter, crevice cushion placement, clonal flowering rings,
// and windward dieback scour are original derivations.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// High-alpine fellfield (~3000 m): frost-shattered granite/gneiss blockfields (felsenmeer),
// cellular scree gravel pavement, persistent lee-hollow snowbanks, moraine ridges, and distant
// glaciated horn peaks. Local slope, topographic + boulder-lee wind shelter, and snow persistence
// govern deterministic world-space placement of ellipsoid cushion plants (Silene acaulis /
// Saxifraga) inside boulder crevices, complete with clonal flowering rings and windward scour.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the hero frame):
//   uView      : 0 = hero fellfield overlook across blockfield, snowbank & alpine peaks,
//                1 = close-up on boulder-crevice cushion hummocks, clonal flowering rings & scour,
//                2 = reverse view from snowbank rim looking back up the rocky fellfield shoulder
//   uCamMode   : 1 = close-up framing (aliases uView == 1 when uView == 0)
//   uLightMode : 0 = crisp high-alpine morning sun, 1 = strict neutral grayscale (R==G==B),
//                2 = low grazing raking light across boulders & cushions, 3 = backlit alpine glow
//   uLight     : 0 = default sun, 1 = high midday alpine sun, 2 = alternate warm low side sun
//   uOpen      : > 0.5 recedes persistent snowbanks (late-summer melt) to expose snowbed limits
//   uDebug     : 0 = beauty,
//                1 = microclimate niche diagnostic (R = wind scour exposure, B = snow persistence,
//                    G/gold = combined slope/lee/snow cushion habitat suitability),
//                2 = landform & cushion structure diagnostic (blockfield boulders, scree pavement,
//                    snowbanks, cushion vegetative dome / clonal flower ring / wind-scour scar)
//   uSlide     : lateral camera translation in metres
//   uReference : finer terrain/boulder/cushion traversal and micro-rosette detail
//   uTime      : elapsed seconds (seamless 3.0s spindrift & cloud-veil loop; hero at t = 1.2)
//   uEye, uTarget : custom world-space camera when length(uEye - uTarget) > 0.001
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
uniform int uView;
uniform int uLight;
uniform int uDebug;
uniform float uSlide;
uniform bool uReference;
uniform vec3 uEye;
uniform vec3 uTarget;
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
vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}
float hash3(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.zyx + 31.32);
  return fract((p.x + p.y) * p.z);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float vnoise3(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float n00 = mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x);
  float n10 = mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x);
  float n01 = mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x);
  float n11 = mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x);
  return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
}

// Compact 2D Voronoi returning (F1 cell dist, edge dist, cell hash) for scree clasts & map lichen (Quilez, MIT)
vec3 voronoi2(vec2 x) {
  vec2 n = floor(x), f = x - n;
  vec2 mg = vec2(0.0), mr = vec2(0.0);
  float md = 8.0, cid = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash2(n + g);
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; mg = g; cid = hash(n + g + vec2(7.3, 19.1)); }
    }
  }
  float me = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = mg + vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash2(n + g);
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        me = min(me, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }
  return vec3(sqrt(md), me, cid);
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
float fbm4(vec2 p) {
  return 0.52 * vnoise(p) +
         0.26 * vnoise(R2 * p * 2.03 + vec2(17.1, -8.3)) +
         0.14 * vnoise(p * 4.19 + vec2(-8.3, 12.7)) +
         0.08 * vnoise(R2 * p * 8.37 + vec2(3.1, -5.4));
}
float fbm3(vec2 p) {
  return 0.58 * vnoise(p) +
         0.28 * vnoise(R2 * p * 2.05 + vec2(11.2, -4.7)) +
         0.14 * vnoise(p * 4.13 + vec2(-4.7, 9.1));
}
float ridge(vec2 p) {
  float s = 2.0 * fbm4(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.0025);
}

// ---------------------------------------------------------------------------
// Alpine Fellfield Geomorphology, Snow Persistence & Wind Direction (metres)
// ---------------------------------------------------------------------------
const float FAR   = 1120.0;
const float SLOPE = 2.75;
const float HAZE  = 740.0;

// Prevailing alpine wind blowing from west-northwest toward east-southeast
const vec2 WIND_DIR = vec2(0.89443, -0.44721);

const vec3 EYE     = vec3(-2.4, 2.05, -12.4);
const vec3 LOOK    = vec3(1.2, 2.35, 28.0);
// Intimate macro close-up on hero gneiss boulders, lee crevice, clonal rings, wind scour & scree clasts
const vec3 CLOSE   = vec3(1.52, 0.96, -7.25);
const vec3 CLOOK   = vec3(-0.08, 0.24, -4.25);
const vec3 REVERSE = vec3(8.5, 3.6, 26.5);
const vec3 RLOOK   = vec3(-1.2, 1.3, -6.0);
const vec3 SUN_DEF = vec3(-0.68, 0.40, -0.61);

// Frost-shattered fellfield ridge + lee glacial hollow + single unified alpine cirque massif
// (connected by broad shoulders, descending lateral spurs, and a wide central glacial saddle).
float rockHeight(vec2 p) {
  float fgShoulder = 2.1 * (1.0 - band(-14.0, 14.0, p.y)) - 0.055 * clamp(p.y, -20.0, 30.0);
  float westCrest = 2.9 * band(-2.0, -20.0, p.x) * (1.0 - band(18.0, 56.0, p.y));
  // One unified sweeping concave lee snow-hollow curving diagonally across midground (no isolated round puddles)
  vec2 hRel = (p - vec2(6.5, 20.5)) / vec2(14.5, 11.5);
  float leeHollow = -2.35 * exp(-dot(hRel, hRel) * 0.85);
  // Connected lee trough tail extending uphill-left along the lee of westCrest
  vec2 hTail = (p - vec2(-8.5, 26.5)) / vec2(11.5, 8.8);
  float leeHollow2 = -1.45 * exp(-dot(hTail, hTail) * 0.88);

  // Mid-far periglacial moraine spurs & glacial valley rim (z in 52..170 m)
  float moraineBand = band(48.0, 95.0, p.y) * (1.0 - band(148.0, 215.0, p.y));
  float moraineSpurs = moraineBand * (5.6 * ridge(p * 0.022 + vec2(2.1, -3.4)) -
                                      4.2 * exp(-sq((p.x - 8.0) / 58.0)));
  // Glacial cirque basin floor cradled in front of the curved headwall
  float cirqueBasin = -8.5 * band(100.0, 175.0, p.y) * (1.0 - band(225.0, 305.0, p.y));

  float undul = 1.60 * fbm4(p * 0.042 + vec2(2.3, -4.1)) + 0.36 * ridge(p * 0.14 + vec2(-1.8, 3.2));
  float gravel = 0.08 * fbm3(p * 0.56);

  // Single unified alpine cirque amphitheater: curved horseshoe headwall connected by broad shoulders,
  // wide central glacial saddle, and descending lateral arête spurs sitting cleanly under alpine sky.
  float arcZ = 355.0 - 0.0016 * clamp(p.x * p.x, 0.0, 52000.0);
  float headwallRise = band(arcZ - 155.0, arcZ + 25.0, p.y);
  // Broad crest profile: wide central saddle (~31 m) rising smoothly to broad left (~52 m) & right (~58 m) shoulders
  float westMassif = 21.0 * exp(-sq((p.x + 152.0) / 140.0));
  float eastMassif = 25.0 * exp(-sq((p.x - 158.0) / 148.0));
  float westShoulder = 13.0 * exp(-sq((p.x + 70.0) / 76.0));
  float eastShoulder = 14.5 * exp(-sq((p.x - 78.0) / 80.0));
  float saddleBase = 30.0 + 3.5 * sin(p.x * 0.011 + 0.6);

  float macroRock = 0.65 * ridge(p * 0.0052 + vec2(1.4, -1.7)) +
                    0.35 * fbm4(p * 0.012 + vec2(-2.8, 3.1));
  float fineCrag  = 0.60 * ridge(p * 0.017 + vec2(4.2, -2.1)) +
                    0.40 * ridge(p * 0.036 - vec2(1.9, 3.4));
  float headwallH = (saddleBase + westMassif + eastMassif + westShoulder + eastShoulder) *
                    (0.76 + 0.28 * macroRock) + 9.5 * fineCrag;
  float crestRoll = 1.0 - 0.35 * band(arcZ + 55.0, arcZ + 220.0, p.y);

  // Descending lateral cirque spurs projecting forward from the left and right shoulders into the basin
  float spurL1 = exp(-sq((p.x + 118.0 + 0.36 * (p.y - 245.0)) / 38.0)) *
                 band(165.0, 275.0, p.y) * (1.0 - band(315.0, 390.0, p.y));
  float spurR1 = exp(-sq((p.x - 125.0 - 0.40 * (p.y - 250.0)) / 42.0)) *
                 band(170.0, 280.0, p.y) * (1.0 - band(320.0, 395.0, p.y));
  float spurMid = exp(-sq((p.x + 28.0 + 0.24 * (p.y - 270.0)) / 34.0)) *
                  band(205.0, 300.0, p.y) * (1.0 - band(335.0, 405.0, p.y));
  float lateralSpurs = (18.0 * spurL1 + 20.0 * spurR1 + 12.0 * spurMid) * (0.72 + 0.42 * fineCrag);

  float cirqueMassif = headwallRise * crestRoll * headwallH + lateralSpurs;

  return fgShoulder + westCrest + leeHollow + leeHollow2 + moraineSpurs + cirqueBasin +
         undul + gravel + cirqueMassif;
}

float snowPersistIndex(vec2 p) {
  // Single wind-sculpted topographic lee snowdrift ribbon tucked into the concave lee hollow
  // (connected lee drift + irregular wind-blown tongues; zero floating isolated ridge blobs!).
  vec2 wUV = vec2(dot(p, WIND_DIR), dot(p, vec2(-WIND_DIR.y, WIND_DIR.x)));
  float windWarp = 3.8 * (fbm3(wUV * vec2(0.065, 0.14) + vec2(2.3, -1.7)) - 0.5);
  vec2 qDrift = p + WIND_DIR * windWarp + vec2(-WIND_DIR.y, WIND_DIR.x) * (2.2 * (fbm3(p * 0.09) - 0.5));

  // Primary lee drift ribbon following the curved hollow from (-9, 27) across (6, 20) to (18, 12)
  vec2 hRel = (qDrift - vec2(6.5, 20.5)) / vec2(14.5, 10.5);
  float h1 = exp(-dot(hRel, hRel) * 0.85);
  vec2 h2 = (qDrift - vec2(-8.2, 26.2)) / vec2(11.5, 8.2);
  float h2v = 0.92 * exp(-dot(h2, h2) * 0.90);
  // Subtle connecting wind-tail bridge between the two hollows so snow reads as one lee snowbank system
  vec2 hBridge = (qDrift - vec2(-1.5, 23.2)) / vec2(8.5, 6.2);
  float hB = 0.78 * exp(-dot(hBridge, hBridge) * 0.95);
  // Lee drift tucked tightly along the far-right slope margin (outside reverse foreground center)
  vec2 h3 = (qDrift - vec2(17.5, 11.5)) / vec2(8.2, 10.0);
  float h3v = 0.82 * exp(-dot(h3, h3) * 0.92);

  float hHere = rockHeight(p);
  float hUp = rockHeight(p - WIND_DIR * 9.0);
  float topoLee = band(0.1, 2.8, hUp - hHere);

  // Multi-scale feathery drift breakup along snow margins
  float driftNoise = 0.62 * fbm3(wUV * vec2(0.075, 0.16) + vec2(5.1, -2.9)) +
                     0.38 * fbm3(p * 0.28 + vec2(-3.4, 6.1));
  float raw = max(max(h1, h2v), max(hB, h3v)) * (0.70 + 0.48 * driftNoise) +
              0.24 * topoLee * driftNoise;
  float windScour = band(-3.5, -14.0, p.x) * (1.0 - band(16.0, 38.0, p.y));
  // Keep distant ridge beyond z = 40..165 and exposed far-west flank clean of floating snow slivers
  float midClean = (1.0 - band(38.0, 56.0, p.y) * (1.0 - band(165.0, 210.0, p.y))) *
                   band(-22.0, -11.0, p.x);
  float alpineSnow = band(175.0, 265.0, p.y) * band(10.0, 52.0, hHere) * (0.48 + 0.52 * driftNoise);
  float meltShift = (uOpen > 0.5) ? 0.17 : 0.0;
  return sat(max((raw - windScour * 0.68) * midClean, alpineSnow * 0.66) - meltShift);
}

float snowDepth(vec2 p) {
  if (p.y > 140.0) return 0.0;
  float sp = snowPersistIndex(p);
  float mask = band(0.50, 0.88, sp);
  if (mask <= 0.001) return 0.0;
  vec2 wUV = vec2(dot(p, WIND_DIR), dot(p, vec2(-WIND_DIR.y, WIND_DIR.x)));
  float sastrugi = 0.065 * (fbm3(wUV * vec2(0.32, 1.15)) - 0.5);
  return max(0.0, mask * (0.62 + 0.48 * sp) + sastrugi * mask);
}

float height(vec2 p) {
  return rockHeight(p) + snowDepth(p);
}

vec3 terrainNormal(vec2 q, float eps) {
  vec2 dx = vec2(eps, 0.0);
  float hx = height(q + dx) - height(q - dx);
  float hz = height(q + dx.yx) - height(q - dx.yx);
  return normalize(vec3(-hx, 2.0 * eps, -hz));
}

// ---------------------------------------------------------------------------
// Explicit Hero Foreground Blockfield Cluster (Zero Grid-Edge Clipping!)
// ---------------------------------------------------------------------------
const int NUM_HERO_BLOCKS = 7;
void getHeroBoulder(int i, out vec2 posXZ, out vec3 rad, out float yaw, out float seed) {
  if (i == 0) { posXZ = vec2(-0.55, -4.45); rad = vec3(0.90, 0.55, 0.72); yaw = 0.45; seed = 0.37; return; }
  if (i == 1) { posXZ = vec2(-2.35, -6.75); rad = vec3(0.76, 0.46, 0.62); yaw = 1.25; seed = 0.71; return; }
  if (i == 2) { posXZ = vec2( 1.85, -3.55); rad = vec3(0.84, 0.50, 0.66); yaw = 2.20; seed = 0.53; return; }
  if (i == 3) { posXZ = vec2(-2.85, -2.15); rad = vec3(0.84, 0.52, 0.68); yaw = 0.88; seed = 0.84; return; }
  if (i == 4) { posXZ = vec2( 0.45, -0.65); rad = vec3(0.74, 0.46, 0.60); yaw = 1.72; seed = 0.24; return; }
  if (i == 5) { posXZ = vec2( 3.65, -5.85); rad = vec3(0.72, 0.44, 0.58); yaw = 2.80; seed = 0.62; return; }
  posXZ = vec2(-0.15, -7.85); rad = vec3(0.64, 0.38, 0.52); yaw = 0.22; seed = 0.91;
}

// ---------------------------------------------------------------------------
// Procedural Blockfield Grid (Strictly Inset Inside 3.4m Cells -> Zero Slicing!)
// ---------------------------------------------------------------------------
const float BLOCK_CELL = 3.40;

bool gridBoulderInCell(vec2 id, out vec2 posXZ, out vec3 rad, out float yaw, out float seed) {
  seed = hash(id + vec2(17.3, -29.1));
  posXZ = (id + 0.30 + 0.40 * hash2(id + vec2(-11.4, 23.8))) * BLOCK_CELL;
  if (length(posXZ - vec2(0.0, -4.6)) < 5.0) return false;
  if (length(posXZ - vec2(-2.4, -12.4)) < 2.6) return false;
  if (length(posXZ - vec2(1.52, -7.25)) < 1.8) return false;
  if (posXZ.y < -15.0 || posXZ.y > 56.0 || abs(posXZ.x) > 38.0) return false;
  if (snowDepth(posXZ) > 0.16) return false;

  float fieldDens = fbm3(posXZ * 0.085 + vec2(3.7, -6.2));
  if (seed > mix(0.36, 0.78, fieldDens)) return false;

  float s2 = hash(id + vec2(41.2, 7.9));
  float s3 = hash(id + vec2(9.8, 63.4));
  float sc = mix(0.42, 0.78, s2);
  rad = vec3(sc * (0.90 + 0.18 * s3), sc * (0.48 + 0.24 * seed), sc * (0.76 + 0.22 * (1.0 - s3)));
  yaw = s3 * TAU;
  return true;
}

// ---------------------------------------------------------------------------
// Three Ecological Niche Drivers: Slope, Lee Shelter, Snow Persistence
// ---------------------------------------------------------------------------
float slopeFactor(vec2 p) {
  float h0 = rockHeight(p);
  float sx = rockHeight(p + vec2(0.7, 0.0)) - h0;
  float sz = rockHeight(p + vec2(0.0, 0.7)) - h0;
  float g = length(vec2(sx, sz)) / 0.7;
  return 1.0 - band(0.32, 0.58, g);
}

float evalBoulderWake(vec2 p, vec2 bp, vec3 br) {
  vec2 windSide = vec2(-WIND_DIR.y, WIND_DIR.x);
  vec2 rel = p - bp;
  float along = dot(rel, WIND_DIR);
  float across = abs(dot(rel, windSide));
  float rHoriz = max(br.x, br.z);
  if (along > -0.25 * rHoriz && along < 2.6 * rHoriz && across < 1.35 * rHoriz) {
    return (1.0 - band(0.35 * rHoriz, 2.5 * rHoriz, max(0.0, along))) *
           (1.0 - band(0.55 * rHoriz, 1.35 * rHoriz, across)) *
           band(0.24, 0.58, br.y + 0.16);
  }
  return 0.0;
}

float leeShelter(vec2 p) {
  float h0 = rockHeight(p);
  float hUp1 = rockHeight(p - WIND_DIR * 5.0);
  float hUp2 = rockHeight(p - WIND_DIR * 14.0);
  float topoShel = sat(0.36 + 0.28 * (hUp1 - h0) + 0.12 * (hUp2 - h0));
  float crestPenalty = band(-3.0, -13.5, p.x) * (1.0 - band(14.0, 34.0, p.y));
  topoShel = sat(topoShel - 0.44 * crestPenalty);

  float boulderShel = 0.0;
  if (length(p - vec2(0.0, -4.6)) < 8.0) {
    for (int i = 0; i < NUM_HERO_BLOCKS; i++) {
      vec2 bp; vec3 br; float by, bs;
      getHeroBoulder(i, bp, br, by, bs);
      boulderShel = max(boulderShel, evalBoulderWake(p, bp, br));
    }
  }
  vec2 c0 = floor(p / BLOCK_CELL);
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      vec2 bp; vec3 br; float by, bs;
      if (gridBoulderInCell(c0 + vec2(float(dx), float(dy)), bp, br, by, bs)) {
        boulderShel = max(boulderShel, evalBoulderWake(p, bp, br));
      }
    }
  }
  return sat(max(topoShel * 0.58, 0.32 * topoShel + 0.80 * boulderShel));
}

float cushionNiche(vec2 p) {
  float sl = slopeFactor(p);
  float sh = leeShelter(p);
  float sp = snowPersistIndex(p);
  float snowWin = band(0.06, 0.22, sp) * (1.0 - band(0.46, 0.62, sp));
  float shelterDrive = band(0.24, 0.76, sh);
  return sat(sl * shelterDrive * mix(snowWin, 1.0 - band(0.48, 0.62, sp), 0.48 * sh));
}

// Ground-contact ambient occlusion anchoring hero blockfields & crevice cushions into scree
float fellfieldContactAO(vec2 q) {
  float ao = 1.0;
  if (length(q - vec2(0.0, -4.6)) < 10.0) {
    vec2 windSide = vec2(-WIND_DIR.y, WIND_DIR.x);
    for (int i = 0; i < NUM_HERO_BLOCKS; i++) {
      vec2 bp; vec3 br; float by, bs;
      getHeroBoulder(i, bp, br, by, bs);
      float rH = max(br.x, br.z);
      ao = min(ao, band(rH * 0.75, rH * 1.45, length(q - bp)));
      vec2 cPos = bp + WIND_DIR * (rH * 0.92 + 0.16) + windSide * (0.22 * rH);
      ao = min(ao, band(0.28, 0.88, length(q - cPos)));
    }
  }
  return mix(0.42, 1.0, ao);
}

// ---------------------------------------------------------------------------
// Angular Frost-Shattered Granite/Gneiss Boulder SDF + Cellular Map Lichen
// ---------------------------------------------------------------------------
float sdAngularBoulder(vec3 p, vec3 rad, float seed) {
  vec3 q = p / rad;
  float k = pow(pow(abs(q.x), 2.8) + pow(abs(q.y), 2.8) + pow(abs(q.z), 2.8), 1.0 / 2.8);
  float d = (k - 0.92) * min(rad.x, min(rad.y, rad.z));
  vec3 n1 = normalize(vec3(0.68, 0.64, 0.35 * sin(seed * 9.0)));
  vec3 n2 = normalize(vec3(-0.58, 0.68, -0.44 * cos(seed * 7.0)));
  vec3 n3 = normalize(vec3(0.22 * cos(seed * 13.0), 0.82, -0.52));
  float p1 = dot(q, n1) - (0.82 + 0.10 * sin(seed * 11.0));
  float p2 = dot(q, n2) - (0.84 + 0.10 * cos(seed * 5.0));
  float p3 = dot(q, n3) - (0.80 + 0.10 * sin(seed * 17.0));
  float planeCut = max(p1, max(p2, p3)) * min(rad.x, min(rad.y, rad.z)) * 0.72;
  d = max(d, planeCut);
  // Crisp gneiss cleavage ridges & crystalline frost pitting
  float strata = 0.012 * sin(dot(p, vec3(11.0, 22.0, -7.0)) + 2.5 * vnoise3(p * 4.5));
  float rough = 0.020 * (vnoise3(p * 6.5 + vec3(seed * 19.0)) - 0.5) + strata;
  return d + rough;
}

bool intersectBoulder(vec3 o, vec3 v, vec2 posXZ, vec3 rad, float yaw, float seed, bool shadowOnly,
                      inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int objType) {
  float baseY = rockHeight(posXZ) + rad.y * 0.36;
  vec3 center = vec3(posXZ.x, baseY, posXZ.y);
  float boundR = length(rad) * 1.08;
  vec3 oc = o - center;
  float proj = dot(oc, v);
  float disc = proj * proj - (dot(oc, oc) - boundR * boundR);
  if (disc < 0.0) return false;
  float sqD = sqrt(disc);
  float t0 = max(0.015, -proj - sqD);
  float t1 = min(tBest, -proj + sqD);
  if (t1 <= t0) return false;

  float cs = cos(yaw), sn = sin(yaw);
  mat2 rot = mat2(cs, -sn, sn, cs);
  float t = t0;
  int steps = shadowOnly ? 16 : (uReference ? 36 : 26);
  for (int i = 0; i < 36; i++) {
    if (i >= steps || t > t1) break;
    vec3 lp = (o + v * t) - center;
    lp.xz = rot * lp.xz;
    float d = sdAngularBoulder(lp, rad, seed);
    if (d < 0.004) {
      tBest = t;
      if (!shadowOnly) {
        const vec2 k = vec2(1.0, -1.0);
        const float e = 0.006;
        vec3 nLoc = normalize(k.xyy * sdAngularBoulder(lp + k.xyy * e, rad, seed) +
                              k.yyx * sdAngularBoulder(lp + k.yyx * e, rad, seed) +
                              k.yxy * sdAngularBoulder(lp + k.yxy * e, rad, seed) +
                              k.xxx * sdAngularBoulder(lp + k.xxx * e, rad, seed));
        mat2 invRot = mat2(cs, sn, -sn, cs);
        vec3 baseN = normalize(vec3((invRot * nLoc.xz).x, nLoc.y, (invRot * nLoc.xz).y));

        vec3 wp = o + v * t;
        // High-frequency crystalline granite micro-normal
        vec3 gn = vec3(vnoise3(wp * 22.0 + vec3(0.2, 0, 0)) - vnoise3(wp * 22.0 - vec3(0.2, 0, 0)),
                       vnoise3(wp * 22.0 + vec3(0, 0.2, 0)) - vnoise3(wp * 22.0 - vec3(0, 0.2, 0)),
                       vnoise3(wp * 22.0 + vec3(0, 0, 0.2)) - vnoise3(wp * 22.0 - vec3(0, 0, 0.2)));
        nBest = normalize(baseN + 0.26 * gn);

        float grain = 0.58 * vnoise3(wp * 4.8 + vec3(seed * 7.0)) + 0.42 * vnoise3(wp * 13.5);
        float feldspar = vnoise3(wp * 34.0);
        // Crystalline gneiss/granite with dark biotite bands & warm rust weathering
        float bandG = 0.5 + 0.5 * sin(dot(wp, vec3(7.0, 14.0, -5.0)) + 3.0 * grain);
        vec3 granite = mix(vec3(0.13, 0.14, 0.155), vec3(0.36, 0.355, 0.35), 0.55 * grain + 0.45 * bandG);
        granite = mix(granite, vec3(0.28, 0.20, 0.14), band(0.60, 0.86, vnoise3(wp * 3.2 + seed * 3.0)) * 0.34);
        granite *= 0.80 + 0.38 * feldspar;

        // Fine crusty Rhizocarpon geographicum alpine map lichen mosaic (domain-warped, zero oval dots!)
        vec2 lWarp = 0.22 * vec2(vnoise3(wp * 11.0) - 0.5, vnoise3(wp * 11.0 + vec3(4.2, -3.1, 2.7)) - 0.5);
        vec2 luv = (wp.xz + vec2(wp.y * 0.65, -wp.y * 0.55) + lWarp) * 22.0 + seed * 13.0;
        vec3 lv = voronoi2(luv);
        float colony = band(0.28, 0.72, baseN.y) *
                       band(0.48, 0.72, vnoise3(wp * 3.4 + vec3(seed * 11.0)) + 0.22 * (vnoise3(wp * 8.5) - 0.5));
        float areole = (1.0 - band(0.32, 0.44, lv.x)) * step(0.24, lv.z);
        float prothallus = (1.0 - band(0.02, 0.12, lv.y));
        vec3 mapLichen = mix(vec3(0.22, 0.29, 0.055), vec3(0.38, 0.43, 0.082), feldspar);
        mapLichen = mix(mapLichen, vec3(0.045, 0.045, 0.042), prothallus * 0.78);

        float dLich = band(0.60, 0.78, vnoise3(wp * 5.8 - vec3(seed * 5.0))) * band(0.2, 0.65, baseN.y);
        cBest = mix(granite, vec3(0.068, 0.062, 0.055), dLich * 0.52);
        cBest = mix(cBest, mapLichen, colony * (0.28 + 0.72 * areole) * 0.82);
      }
      objType = 1;
      return true;
    }
    t += max(0.003, d * 0.76);
  }
  return false;
}

// ---------------------------------------------------------------------------
// Ellipsoid Alpine Cushion Hummocks (Clonal Flowering Rings + Bare Wind Scour)
// ---------------------------------------------------------------------------
bool intersectCushion(vec3 o, vec3 v, vec2 posXZ, vec3 rad, float seed, float exposure,
                      bool shadowOnly, inout float tBest, inout vec3 nBest, inout vec3 cBest,
                      inout int objType, inout int cushZone) {
  float gY = height(posXZ);
  vec3 gN = terrainNormal(posXZ, 0.16);
  vec3 center = vec3(posXZ.x, gY + rad.y * 0.26, posXZ.y);
  float boundR = max(rad.x, max(rad.y, rad.z)) * 1.22;
  vec3 oc = o - center;
  float proj = dot(oc, v);
  float disc = proj * proj - (dot(oc, oc) - boundR * boundR);
  if (disc < 0.0) return false;
  float sqD = sqrt(disc);
  float t0 = max(0.015, -proj - sqD);
  float t1 = min(tBest, -proj + sqD);
  if (t1 <= t0) return false;

  vec3 cUp = normalize(mix(vec3(0.0, 1.0, 0.0), gN, 0.62));
  vec3 cRight = normalize(cross(vec3(0.0, 0.0, 1.0), cUp));
  vec3 cFwd = cross(cUp, cRight);

  float t = t0;
  int steps = shadowOnly ? 14 : (uReference ? 36 : 26);
  for (int i = 0; i < 36; i++) {
    if (i >= steps || t > t1) break;
    vec3 wp = o + v * t;
    vec3 rel = wp - center;
    vec3 lp = vec3(dot(rel, cRight), dot(rel, cUp), dot(rel, cFwd));
    vec3 q = lp / rad;
    float az = atan(q.z, q.x);
    // Multi-lobed clonal growth margins + isotropic 3D packed-rosette micro-relief
    float lobe = 0.095 * sin(az * 5.0 + seed * 11.0) + 0.055 * cos(az * 8.0 - seed * 7.0);
    float ros = 0.016 * (vnoise3(lp * 28.0 + vec3(seed * 31.0)) - 0.5) +
                0.010 * (vnoise3(lp * 58.0 - vec3(seed * 17.0)) - 0.5);
    float dEll = (length(q) - (1.0 + lobe)) * min(rad.x, min(rad.y, rad.z)) * 0.80 + ros;
    float d = max(dEll, -(lp.y + rad.y * 0.44));
    if (d < 0.003) {
      tBest = t;
      if (!shadowOnly) {
        vec3 nLoc = normalize(q / rad);
        vec3 nWorld = normalize(cRight * nLoc.x + cUp * nLoc.y + cFwd * nLoc.z);
        // True 3D packed micro-rosette bump normal (zero vertical stretching!)
        vec3 r3 = wp * 38.0 + vec3(seed * 19.0);
        float r0 = vnoise3(r3);
        vec3 rBump = vec3(vnoise3(r3 + vec3(0.32, 0.0, 0.0)) - r0,
                          vnoise3(r3 + vec3(0.0, 0.32, 0.0)) - r0,
                          vnoise3(r3 + vec3(0.0, 0.0, 0.32)) - r0);
        nBest = normalize(nWorld + 1.15 * rBump);

        float rNorm = length(q.xz);
        vec2 horizDir = normalize(rel.xz + vec2(1e-5));
        float intoWind = dot(horizDir, -WIND_DIR);

        // 1. Bare Wind-Scour Dieback Crescent on windward edge (fibrous silver-tan dead stems)
        float scourNoise = vnoise3(wp * 9.5 + vec3(seed * 13.0));
        float scourThresh = mix(0.56, 0.05, exposure);
        float scourMask = band(scourThresh, scourThresh + 0.26, intoWind + 0.32 * (scourNoise - 0.5)) *
                          band(0.22, 0.56, rNorm);

        // 2. Clonal Flowering Ring (annular meristem ring around rNorm ~ 0.36..0.82 on upper dome)
        float ringCenter = 0.58 + 0.08 * (seed - 0.5);
        float ringEnv = band(ringCenter - 0.22, ringCenter - 0.08, rNorm) *
                        (1.0 - band(ringCenter + 0.14, ringCenter + 0.30, rNorm)) *
                        band(0.18, 0.52, nLoc.y);
        float leeWarmth = 0.64 + 0.36 * band(-0.35, 0.45, -intoWind);
        vec2 fUV = (wp.xz + vec2(wp.y * 0.45, -wp.y * 0.38)) * 26.0 + seed * 17.0;
        vec2 fCell = floor(fUV);
        vec2 fLocal = fract(fUV) - (0.24 + 0.52 * hash2(fCell));
        float petalDot = 1.0 - band(0.16, 0.36, length(fLocal));
        float flowerChance = step(0.18, hash(fCell + vec2(3.1, 11.7)));
        float budBase = ringEnv * leeWarmth * (0.26 + 0.74 * petalDot * flowerChance) * (1.0 - scourMask);

        // Natural botanical alpine moss-campion olive-emerald foliage (not neon green!)
        bool isSilene = seed < 0.74;
        float fineRos = vnoise3(wp * 54.0 + vec3(seed * 9.0));
        // Subtle aged olive-bronze senescence in the very center of older clonal cushions
        float oldCore = (1.0 - band(0.0, 0.34, rNorm)) * band(0.45, 0.85, seed);
        vec3 mossDark  = vec3(0.028, 0.068, 0.020);
        vec3 mossFresh = isSilene ? vec3(0.072, 0.165, 0.036) : vec3(0.095, 0.155, 0.042);
        vec3 coreBronze = vec3(0.095, 0.095, 0.038);
        vec3 vegCol = mix(mossDark, mossFresh, 0.32 + 0.68 * fineRos) * (0.76 + 0.36 * sat(nWorld.y));
        vegCol = mix(vegCol, coreBronze, oldCore * 0.52);

        vec3 silenePink = mix(vec3(0.68, 0.075, 0.32), vec3(0.96, 0.28, 0.56), hash(fCell + 5.7));
        vec3 saxIvory   = mix(vec3(0.76, 0.74, 0.56), vec3(0.95, 0.91, 0.74), hash(fCell + 5.7));
        vec3 bloomCol = isSilene ? silenePink : saxIvory;

        vec3 deadScour = mix(vec3(0.22, 0.20, 0.175), vec3(0.40, 0.37, 0.32), fineRos);

        cBest = mix(vegCol, bloomCol, sat(budBase * 1.15));
        cBest = mix(cBest, deadScour, scourMask * 0.94);

        if (scourMask > 0.45) cushZone = 3;
        else if (budBase > 0.26) cushZone = 2;
        else cushZone = 1;
      }
      objType = 2;
      return true;
    }
    t += max(0.0025, d * 0.75);
  }
  return false;
}

// ---------------------------------------------------------------------------
// Trace Hero Foreground Blockfield + Coupled Procedural DDA Blockfield & Cushions
// ---------------------------------------------------------------------------
bool traceFellfieldObjects(vec3 o, vec3 v, float tMax, bool shadowOnly,
                           out float tBest, out vec3 nBest, out vec3 cBest,
                           out int objType, out int cushZone) {
  tBest = min(tMax, shadowOnly ? 18.0 : 66.0);
  nBest = vec3(0.0, 1.0, 0.0);
  cBest = vec3(0.2);
  objType = 0;
  cushZone = 0;
  bool hit = false;
  vec2 windSide = vec2(-WIND_DIR.y, WIND_DIR.x);

  // 1. Explicit Hero Foreground Blockfield Boulders & Distinct Crevice Cushions (Zero Grid Clipping!)
  for (int i = 0; i < NUM_HERO_BLOCKS; i++) {
    vec2 bp; vec3 br; float by, bs;
    getHeroBoulder(i, bp, br, by, bs);
    if (intersectBoulder(o, v, bp, br, by, bs, shadowOnly, tBest, nBest, cBest, objType))
      hit = true;

    float rH = max(br.x, br.z);
    // Vary cushion count (1 or 2) and species/size asymmetry per boulder to avoid spatial repetition
    int nCush = (i == 1 || i == 4) ? 1 : 2;
    for (int k = 0; k < 2; k++) {
      if (k >= nCush) break;
      float kf = float(k);
      float cSeed = fract(bs * 1.91 + kf * 0.47 + float(i) * 0.13);
      float leeOff  = rH * (k == 0 ? (0.88 + 0.10 * bs) : (0.68 + 0.12 * cSeed)) + 0.15;
      float sideOff = (k == 0 ? (0.16 + 0.24 * (bs - 0.5)) : (-0.42 - 0.16 * bs)) * rH;
      vec2 cPos = bp + WIND_DIR * leeOff + windSide * sideOff;
      float vigor = (k == 0 ? (0.98 + 0.28 * bs) : (0.62 + 0.26 * cSeed));
      vec3 cRad = vec3(0.46, 0.22, 0.36) * vigor * vec3(0.90 + 0.24 * cSeed, 0.88 + 0.26 * bs, 0.88 + 0.24 * (1.0 - cSeed));
      float expHere = (k == 1 || i == 1 || i == 3) ? 0.70 : 0.38;
      if (intersectCushion(o, v, cPos, cRad, cSeed, expHere, shadowOnly,
                           tBest, nBest, cBest, objType, cushZone))
        hit = true;
    }
  }

  // 2. Procedural Blockfield & Crevice Cushion DDA Grid (strictly inset inside 3.4m cells)
  vec2 dir = v.xz;
  if (length(dir) < 1e-4) return hit;
  vec2 cell = floor(o.xz / BLOCK_CELL);
  vec2 stepDir = sign(dir);
  vec2 tDelta = BLOCK_CELL / max(abs(dir), vec2(1e-5));
  vec2 tNext = ((cell + max(stepDir, vec2(0.0))) * BLOCK_CELL - o.xz) / (dir + vec2(1e-7));

  int maxSteps = shadowOnly ? 10 : (uReference ? 28 : 22);
  for (int i = 0; i < 28; i++) {
    if (i >= maxSteps) break;
    float tCell = min(tNext.x, tNext.y);

    vec2 bp; vec3 br; float byaw, bseed;
    if (gridBoulderInCell(cell, bp, br, byaw, bseed)) {
      if (intersectBoulder(o, v, bp, br, byaw, bseed, shadowOnly, tBest, nBest, cBest, objType))
        hit = true;

      float rHoriz = max(br.x, br.z);
      for (int k = 0; k < 2; k++) {
        float kf = float(k);
        float cSeed = hash(cell + vec2(27.3 + kf * 11.7, -9.4 + kf * 19.1));
        float sideOff = (k == 0 ? 0.28 : -0.42) * rHoriz;
        float leeOff  = rHoriz * (k == 0 ? 0.90 : 0.72) + 0.14;
        vec2 cPos = bp + WIND_DIR * leeOff + windSide * sideOff;
        vec2 cellMin = (cell + vec2(0.14)) * BLOCK_CELL;
        vec2 cellMax = (cell + vec2(0.86)) * BLOCK_CELL;
        cPos = clamp(cPos, cellMin, cellMax);
        float niche = cushionNiche(cPos);
        if (niche > 0.22 && cSeed < mix(0.28, 0.94, niche)) {
          float vigor = mix(0.55, 1.05, niche * 0.65 + 0.35 * cSeed);
          vec3 cRad = vec3(0.42, 0.20, 0.34) * vigor;
          float expHere = sat((1.0 - leeShelter(cPos)) * 1.25 + (k == 1 ? 0.22 : 0.10));
          if (intersectCushion(o, v, cPos, cRad, cSeed, expHere, shadowOnly,
                               tBest, nBest, cBest, objType, cushZone))
            hit = true;
        }
      }
    } else if (!shadowOnly) {
      vec2 cPos = (cell + 0.28 + 0.44 * hash2(cell + vec2(43.1, 12.9))) * BLOCK_CELL;
      if (cPos.y > -12.0 && cPos.y < 44.0 && abs(cPos.x) < 28.0 && length(cPos - vec2(0.0, -4.6)) > 5.0) {
        float niche = cushionNiche(cPos);
        float cSeed = hash(cell + vec2(61.2, -3.7));
        if (niche > 0.42 && cSeed < (niche - 0.30) * 1.15) {
          vec3 cRad = vec3(0.32, 0.14, 0.28) * mix(0.65, 1.05, cSeed);
          float expHere = sat(1.0 - leeShelter(cPos) + 0.24);
          if (intersectCushion(o, v, cPos, cRad, cSeed, expHere, false,
                               tBest, nBest, cBest, objType, cushZone))
            hit = true;
        }
      }
    }

    if (tCell > tBest + 0.9) break;
    if (tNext.x < tNext.y) { cell.x += stepDir.x; tNext.x += tDelta.x; }
    else { cell.y += stepDir.y; tNext.y += tDelta.y; }
  }
  return hit;
}

// ---------------------------------------------------------------------------
// High-Alpine Thin Cobalt Sky & Wind-Sheared Mountain Banner Clouds
// ---------------------------------------------------------------------------
vec3 sky(vec3 v, vec3 sun, float loopRad) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = vec3(0.026, 0.122, 0.39);
  vec3 horizon = vec3(0.66, 0.76, 0.87);
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.44));
  col += vec3(0.50, 0.36, 0.18) * pow(s, 5.5) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.075);
  vec2 drift = WIND_DIR * (0.14 * sin(loopRad)) + vec2(-WIND_DIR.y, WIND_DIR.x) * (0.06 * cos(loopRad));
  q = R2 * q * vec2(0.46, 1.65) + vec2(26.0, -11.0) + drift;
  float cl = 0.60 * fbm4(q * 0.52) + 0.28 * fbm3(q * 1.75 + vec2(3.1, -1.8)) + 0.12 * vnoise(q * 6.8);
  float clSun = 0.60 * fbm4((q + sun.xz * 0.12) * 0.52) + 0.28 * fbm3((q + sun.xz * 0.12) * 1.75 + vec2(3.1, -1.8));
  float vapor = band(0.52, 0.74, cl) * band(0.02, 0.20, y);
  float lit = sat(0.48 + 1.9 * (cl - clSun) + 0.36 * sq(s));
  vec3 cShadow = vec3(0.42, 0.50, 0.64);
  vec3 cSun    = vec3(1.26, 1.18, 1.06);
  col = mix(col, mix(cShadow, cSun, lit), vapor * 0.80);
  col += vec3(0.46, 0.34, 0.18) * pow(s, 22.0) + vec3(1.50, 1.32, 1.05) * band(0.9992, 0.99992, s);
  return col;
}

// ---------------------------------------------------------------------------
// Alpine Fellfield Surface Materials (Cellular Frost-Shattered Scree & Snow)
// ---------------------------------------------------------------------------
vec3 fellfieldMaterial(vec3 p, vec3 N, float px, out int surfClass, out float clastBump) {
  vec2 q = p.xz;
  float sd = snowDepth(q);
  float sp = snowPersistIndex(q);
  float fine = fbm4(q * 1.55);
  float detailFade = 1.0 - band(0.016, 0.13, px);
  clastBump = 0.0;

  // 1. Frost-shattered gneiss gravel pavement with sharp cellular stone clasts (zero blurry dots!)
  vec3 dryScree = mix(vec3(0.17, 0.168, 0.172), vec3(0.32, 0.31, 0.295), fine);
  vec3 rustGneiss = vec3(0.28, 0.21, 0.155);
  vec3 gravel = mix(dryScree, rustGneiss, band(0.44, 0.78, fbm3(q * 0.24 + vec2(-2.3, 5.1))) * 0.42);

  if (detailFade > 0.02 && sd < 0.06) {
    // Domain-warped loose frost-shattered scree gravel & irregular stone chips (zero tiled cobblestone seams!)
    vec2 wq = q + 0.14 * vec2(fbm3(q * 2.8) - 0.5, fbm3(q * 2.8 + vec2(5.2, -3.7)) - 0.5);
    vec3 vc1 = voronoi2(wq * 11.5);
    vec3 vc2 = voronoi2(R2 * wq * 27.0 + vec2(4.3, -7.1));
    float stone1 = (1.0 - band(0.14, 0.34, vc1.x)) * step(0.42, vc1.z);
    float stone2 = (1.0 - band(0.16, 0.36, vc2.x)) * step(0.32, vc2.z);
    float fineGrit = vnoise(q * 48.0);
    vec3 chipCol1 = mix(vec3(0.13, 0.135, 0.145), vec3(0.45, 0.44, 0.42), hash(floor(wq * 11.5) + 9.1));
    vec3 chipCol2 = mix(vec3(0.16, 0.155, 0.150), vec3(0.42, 0.38, 0.33), vc2.z);
    gravel = mix(gravel, chipCol1, stone1 * 0.52 * detailFade);
    gravel = mix(gravel, chipCol2, stone2 * 0.40 * detailFade);
    gravel *= 0.88 + 0.24 * fineGrit * detailFade;
    clastBump = (stone1 * 0.65 + stone2 * 0.45 + (fineGrit - 0.5) * 0.35) * detailFade;

    // Subtle wind-scour sand-grit streaks aligned with WIND_DIR
    vec2 wUV = vec2(dot(q, WIND_DIR), dot(q, vec2(-WIND_DIR.y, WIND_DIR.x)));
    float scourLine = vnoise(vec2(wUV.x * 1.2, wUV.y * 5.8 + 0.6 * fbm3(q * 0.6)));
    gravel *= 0.93 + 0.14 * scourLine * detailFade;
  }

  // Sheltered boulder-crevice humus & alpine moss trap (visually anchors cushions in wind-sheltered pockets!)
  float sh = leeShelter(q);
  float creviceSoil = band(0.56, 0.86, sh) * (1.0 - band(0.44, 0.60, sp));
  float turfMask = creviceSoil * band(0.32, 0.68, fbm3(q * 0.52));
  vec3 dampCrevice = vec3(0.085, 0.080, 0.068);
  vec3 alpineTurf = mix(vec3(0.082, 0.115, 0.042), vec3(0.165, 0.165, 0.068), fine);
  gravel = mix(gravel, dampCrevice, creviceSoil * 0.36);
  gravel = mix(gravel, alpineTurf, turfMask * 0.54);

  // 2. Dark damp snowbed meltwater gravel rim feathering softly around wind-drifted snowbanks
  float edgeFeather = 0.16 * (fbm3(q * 0.65) - 0.5) + 0.08 * (fine - 0.5);
  float meltRim = band(0.34, 0.54, sp + edgeFeather) * (1.0 - band(0.54, 0.72, sp + edgeFeather)) *
                  (1.0 - band(100.0, 180.0, q.y));
  gravel *= mix(1.0, 0.54, meltRim);

  // 3. Distant unified alpine cirque massif: fractured dark metamorphic granite headwall & spurs
  float mtnMask = band(155.0, 240.0, q.y);
  float rockRib = ridge(q * 0.024 + vec2(0.0, p.y * 0.022));
  vec3 cliffRock = mix(vec3(0.068, 0.088, 0.132), vec3(0.22, 0.24, 0.285), rockRib);
  gravel = mix(gravel, cliffRock, mtnMask * 0.94);

  // 4. Feathered wind-drifted snowbanks (lacy rock-and-snow melt edges, zero hard floating puddles!)
  // Thin snow feathers break organically over angular scree clasts at the margin
  float lacyBreak = 0.12 * (fbm3(q * 0.72) - 0.5) + 0.06 * clastBump;
  float snowMask = band(0.008, 0.16, sd + lacyBreak) * band(0.46, 0.66, sp + edgeFeather);
  // Subtle dirty/wind-dusted firn rim where snow meets wet gravel so transition is completely natural
  float rimDust = band(0.02, 0.35, snowMask) * (1.0 - band(0.45, 0.88, snowMask));
  float macroSnowN = fbm3(q * 0.014 + vec2(1.4, -2.1));
  // Cirque headwall & spurs: steep cliff ribs shed snow, broad saddle/couloirs/cirque floor hold glacier snow
  float warpedElev = p.y + 34.0 * (macroSnowN - 0.5) - 18.0 * rockRib;
  float slopeSnow = band(0.68, 0.89, N.y + 0.16 * (macroSnowN - 0.45));
  float couloirSnow = (1.0 - band(0.32, 0.68, rockRib)) * band(0.54, 0.80, N.y);
  float valleyGlacier = band(162.0, 230.0, q.y) * (1.0 - band(10.0, 48.0, warpedElev)) * band(0.64, 0.86, N.y);
  float peakSnow = mtnMask * max(max(slopeSnow, couloirSnow * 0.92), valleyGlacier);
  // Wind strips the exposed rock ribs. Snow persists in their lee and in
  // the valley floor, so the saddle and its supporting spurs read at distance.
  float crossSlope = dot(N.xz, normalize(vec2(-0.86, 0.52)));
  float ribField = fbm3(vec2(q.x * 0.026 + q.y * 0.009, q.y * 0.011))
                 + 0.26 * rockRib + 0.30 * crossSlope;
  float stripped = band(0.50, 0.72, ribField) * band(18.0, 61.0, p.y);
  snowMask = sat(mix(snowMask, max(peakSnow, snowMask) * (1.0 - 0.91 * stripped), mtnMask));

  vec3 snowCol = mix(vec3(0.68, 0.77, 0.89), vec3(0.85, 0.87, 0.90), 0.55 + 0.45 * fine);
  // Subtle mineral dust/grit patina right on the thinning snowbank fringe
  snowCol = mix(snowCol, vec3(0.42, 0.44, 0.47), rimDust * 0.42);
  vec3 col = mix(gravel, snowCol, snowMask);

  if (snowMask > 0.5) surfClass = 2;
  else if (meltRim > 0.45) surfClass = 1;
  else surfClass = 0;
  return col;
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  float loopPhase = fract(uTime / 3.0);
  float loopRad = TAU * loopPhase;

  int viewMode = (uView == 0 && uCamMode == 1) ? 1 : uView;
  vec3 eye = EYE, look = LOOK;
  if (viewMode == 1) { eye = CLOSE; look = CLOOK; }
  else if (viewMode == 2) { eye = REVERSE; look = RLOOK; }

  bool customCam = length(uEye - uTarget) > 0.001;
  if (customCam) { eye = uEye; look = uTarget; }
  else { eye.y += height(eye.xz); look.y += height(look.xz); }

  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  if (!customCam) eye.y = max(eye.y, height(eye.xz) + 0.55);

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = (viewMode == 1) ? 0.44 : 0.50;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_DEF);
  vec3 sunCol = vec3(2.15, 1.98, 1.72);
  vec3 skyAmb = vec3(0.24, 0.36, 0.58);
  vec3 bounceCol = vec3(0.20, 0.21, 0.23);

  if (uLightMode == 2) {
    sun = normalize(vec3(0.92, 0.16, -0.36));
    sunCol = vec3(2.45, 1.68, 1.06);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(-0.22, 0.20, 0.95));
    sunCol = vec3(2.50, 1.66, 1.02);
    skyAmb = vec3(0.24, 0.36, 0.56);
  } else if (uLight == 1) {
    sun = normalize(vec3(0.24, 0.92, -0.31));
    sunCol = vec3(1.65, 1.62, 1.56);
  } else if (uLight == 2) {
    sun = normalize(vec3(0.78, 0.24, 0.58));
    sunCol = vec3(2.30, 1.68, 1.10);
  }
  sunCol *= (1.0 + 0.045 * sin(loopRad));

  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 148.0;
  if (eye.y > ceiling) t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  int maxSteps = uReference ? 480 : 300;
  float slopeBound = uReference ? SLOPE * 1.45 : SLOPE;
  for (int i = 0; i < 480; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float minS = (uReference ? 0.010 : 0.022) + t * (uReference ? 0.0012 : 0.0022);
    float safeS = gap / (0.18 + max(0.0, -v.y) + slopeBound * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.015));
  }

  vec3 color = sky(v, sun, loopRad);
  float tTerrain = hit ? t : FAR;

  if (hit) {
    int refSteps = uReference ? 8 : 6;
    for (int i = 0; i < 8; i++) {
      if (i >= refSteps) break;
      float m = 0.5 * (t + lo);
      if ((eye + m * v).y > height((eye + m * v).xz)) lo = m;
      else t = m;
    }
    tTerrain = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / uResolution.y);
    vec3 N = terrainNormal(q, max(0.016, footprint * 0.72));

    int surfClass = 0;
    float clastBump = 0.0;
    vec3 albedo = fellfieldMaterial(p, N, footprint, surfClass, clastBump);

    float bumpFade = 1.0 - band(0.05, 0.42, footprint);
    vec2 bq = (surfClass == 2) ? (q * vec2(1.4, 3.2)) : (q * 11.5);
    float bAmp = (surfClass == 2) ? 0.09 : 0.28;
    N = normalize(N + bumpFade * bAmp * vec3(vnoise(bq + vec2(0.12, 0.0)) - vnoise(bq - vec2(0.12, 0.0)),
                                             0.0,
                                             vnoise(bq + vec2(0.0, 0.12)) - vnoise(bq - vec2(0.0, 0.12))));

    float vis = 1.0;
    float reach = 0.14;
    for (int i = 0; i < 42; i++) {
      vec3 sp = p + sun * reach;
      float g = sp.y - height(sp.xz);
      vis = min(vis, sat(0.5 + g / (0.04 + reach * 0.055)));
      if (vis < 0.005 || reach > 200.0) break;
      reach += clamp(g * 0.58, reach * 0.11 + 0.05, reach * 0.26 + 2.0);
    }

    if (vis > 0.02 && t < 55.0) {
      float sT; vec3 sN, sC; int sType, sZone;
      if (traceFellfieldObjects(p + N * 0.04, sun, 12.0, true, sT, sN, sC, sType, sZone)) {
        vis *= 0.22;
      }
    }

    float nd = max(dot(N, sun), 0.0);
    float ao = fellfieldContactAO(q);
    vec3 ambScale = (surfClass == 2) ? vec3(0.84, 1.04, 1.30) : vec3(1.0);
    float diffGain = (surfClass == 2) ? 0.72 : 1.0;
    vec3 illum = skyAmb * ambScale * (0.46 + 0.54 * N.y) * ao +
                 bounceCol * (0.50 - 0.50 * N.y) +
                 sunCol * nd * vis * diffGain * (0.94 + 0.16 * clastBump);
    color = albedo * illum;

    if (uDebug == 0 && t < 85.0) {
      vec2 wUV = vec2(dot(q, WIND_DIR), dot(q, vec2(-WIND_DIR.y, WIND_DIR.x)));
      float spin = band(0.52, 0.86, fbm3(vec2(wUV.x * 0.26 - 1.2 * sin(loopRad), wUV.y * 0.95 + 0.35 * cos(loopRad))));
      float spinZone = band(0.42, 0.74, snowPersistIndex(q)) * (1.0 - band(32.0, 75.0, t));
      color = mix(color, vec3(0.88, 0.92, 0.98) * (0.55 + 0.45 * vis), spin * spinZone * 0.22);
    }

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.50, 0.63, 0.80), sky(vec3(v.x, 0.05, v.z), sun, loopRad) * 0.86, 0.62);
    color = mix(color, fogCol, haze);

    if (uDebug == 1) {
      float sh = leeShelter(q);
      float sp = snowPersistIndex(q);
      float niche = cushionNiche(q);
      float expWind = 1.0 - sh;
      vec3 diag = vec3(0.88 * expWind * (1.0 - 0.6 * sp), 0.14 + 0.84 * niche, 0.92 * sp);
      diag = mix(diag, vec3(0.98, 0.86, 0.18), band(0.52, 0.85, niche) * 0.68);
      float contour = 1.0 - band(0.03, 0.09, abs(fract(sp * 4.0) - 0.5));
      color = mix(diag * (0.46 + 0.54 * sat(dot(N, sun))), vec3(0.96), contour * 0.25);
    } else if (uDebug == 2) {
      vec3 clsCol = (surfClass == 2) ? vec3(0.58, 0.88, 0.98) :
                    (surfClass == 1) ? vec3(0.28, 0.38, 0.56) : vec3(0.52, 0.46, 0.38);
      float contour = 1.0 - band(0.03, 0.10, abs(fract(p.y * 0.5) - 0.5));
      color = mix(clsCol * (0.44 + 0.56 * sat(dot(N, sun))), vec3(0.96), contour * 0.30);
    }
  } else if (uDebug != 0) {
    color = vec3(0.10, 0.13, 0.18);
  }

  float objT; vec3 objN, objC; int objType = 0, cushZone = 0;
  if (traceFellfieldObjects(eye, v, tTerrain, false, objT, objN, objC, objType, cushZone)) {
    vec3 op = eye + v * objT;
    float shVis = 1.0;
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 0.9;
      if ((op + sun * r).y < height((op + sun * r).xz)) { shVis = 0.22; break; }
    }
    if (objType == 2 && shVis > 0.05) {
      float sT; vec3 sN, sC; int sType, sZone;
      if (traceFellfieldObjects(op + objN * 0.03, sun, 6.0, true, sT, sN, sC, sType, sZone)) {
        if (sType == 1) shVis *= 0.28;
      }
    }

    float diff = max(0.0, dot(objN, sun));
    float wrap = sat((dot(objN, sun) + 0.32) / 1.32);
    float dTerm = (objType == 2) ? wrap : diff;
    float rim = pow(sat(1.0 - abs(dot(objN, -v))), 2.6) * (objType == 2 ? 0.26 : 0.06);
    float back = pow(sat(dot(v, sun)), 3.0) * (objType == 2 ? 0.45 : 0.0);
    vec3 amb = skyAmb * (0.48 + 0.52 * objN.y) + bounceCol * (0.50 - 0.50 * objN.y) * 0.85;
    vec3 oCol = objC * (amb + sunCol * shVis * (0.10 + 0.90 * dTerm)) +
                objC * vec3(1.22, 1.18, 1.10) * (rim + back * (0.35 + 0.65 * shVis));

    float haze = 1.0 - exp(-objT / HAZE);
    vec3 fogCol = mix(vec3(0.50, 0.63, 0.80), sky(vec3(v.x, 0.05, v.z), sun, loopRad) * 0.86, 0.62);
    color = mix(oCol, fogCol, haze);

    if (uDebug == 1) {
      if (objType == 1) {
        color = vec3(0.32, 0.34, 0.42) * (0.42 + 0.58 * diff);
      } else {
        vec3 cTag = (cushZone == 3) ? vec3(0.98, 0.32, 0.14) :
                    (cushZone == 2) ? vec3(0.98, 0.82, 0.22) : vec3(0.14, 0.90, 0.44);
        color = cTag * (0.46 + 0.54 * wrap);
      }
    } else if (uDebug == 2) {
      if (objType == 1) {
        color = vec3(0.46, 0.40, 0.56) * (0.42 + 0.58 * diff);
      } else {
        vec3 zCol = (cushZone == 3) ? vec3(0.96, 0.84, 0.22) :
                    (cushZone == 2) ? vec3(0.96, 0.18, 0.58) : vec3(0.14, 0.86, 0.38);
        color = zCol * (0.46 + 0.54 * wrap);
      }
    }
  }

  if (uDebug == 0) color = aces(color * 1.04);
  vec3 outCol = pow(clamp(color, 0.0, 1.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(g);
  }
  fragColor = vec4(outCol, 1.0);
}
