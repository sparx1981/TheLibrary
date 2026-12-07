#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-57-alluvial-fan-avulsion
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Voronoi clast cells adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Arid piedmont alluvial fan with apex-fed distributary hierarchy, multi-generation avulsion lobes,
// eroded scalloped inset terrace risers, downstream boulder-to-cobble-to-silt grain-size sorting,
// dark manganese desert pavement mosaic on ancient abandoned terraces vs fresh unvarnished braided
// gravel wash, and moisture-clumped rooted arid scrub. World coordinates in metres; +Y up.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = arid baseflow trickle; > 0.5 = desert monsoon flash-flood surge
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero up-fan vista, 1 = Close-up on avulsion node & inset terrace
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
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
float fbm(vec2 p) {
  float v = 0.54 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, 9.3);
  v += 0.27 * vnoise(p);
  p = R2 * p * 2.05 + vec2(-8.4, 13.7);
  v += 0.13 * vnoise(p);
  p = R2 * p * 2.02 + vec2(5.2, -11.1);
  v += 0.06 * vnoise(p);
  return v;
}
float fbm3(vec2 p) {
  float v = 0.58 * vnoise(p);
  p = R2 * p * 2.04 + vec2(11.3, 6.7);
  v += 0.28 * vnoise(p);
  p = R2 * p * 2.02 + vec2(-7.1, 12.2);
  v += 0.14 * vnoise(p);
  return v;
}
// Smooth-crested geological ridging (avoids sharp pinched abs() mountain spikes!)
float ridge(vec2 p) {
  float x = 2.0 * fbm(p) - 1.0;
  return 1.0 - sqrt(x * x + 0.09);
}
float ridge3(vec2 p) {
  float x = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(x * x + 0.07);
}

// Voronoi clast cells for boulder/cobble/pebble downstream sorting (adapted from Inigo Quilez, MIT)
vec3 cells(vec2 p) {
  vec2 b = floor(p);
  float a = 8.0, c = 9.0, k = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      float h = hash(id);
      vec2 v = id + 0.14 + 0.72 * vec2(h, hash(id + 37.0)) - p;
      float d = dot(v, v);
      if (d < a) {
        c = a;
        a = d;
        k = h;
      } else {
        c = min(c, d);
      }
    }
  }
  return vec3(sqrt(a), sqrt(c) - sqrt(a), k);
}

// --- Fan Polar Coordinates & C1-Continuous Apex-Fed Avulsion Hierarchy ---
const vec2 APEX = vec2(0.0, 235.0);

struct FanInfo {
  float r;          // radial distance down-fan from canyon apex (m)
  float theta;      // fan azimuth in radians (0 = due south, + = east/right, - = west/left)
  float activeD;    // distance to nearest active Gen-0 distributary channel (m)
  float recentD;    // distance to nearest recently abandoned Gen-1 paleochannel (m)
  float oldD;       // distance to nearest ancient Gen-2 relict rill (m)
  float age;        // 0.0 = active fresh lobe, 0.5 = intermediate Gen-1 terrace, 1.0 = ancient Q2 varnished terrace
  float riserMask;  // 0..1 eroded inset terrace riser scarp mask
  float avulNode;   // 0..1 proximity to major avulsion bifurcation nodes
  float grainSize;  // 1.0 = coarse proximal boulders -> 0.0 = fine distal sand/silt
  float flowMask;   // 0..1 active wet thalweg / sheetwash channel floor
  float mtnMask;    // 0..1 mountain front bedrock behind fault line
};

// Every distributary branch bifurcates smoothly (C1-continuous) from its parent stem.
FanInfo queryFan(vec2 q) {
  FanInfo f;
  vec2 rel = q - APEX;
  f.r = length(rel);
  f.theta = atan(rel.x, -rel.y);

  float w1 = 0.028 * sin(f.r * 0.044 + 0.4) + 0.014 * sin(f.r * 0.105 - 1.2);
  float w2 = 0.026 * sin(f.r * 0.050 - 0.9) + 0.013 * sin(f.r * 0.118 + 0.7);
  float wN = (fbm3(q * 0.016) - 0.5) * 0.052 * band(18.0, 90.0, f.r);

  // Generation 0: Active entrenched fanhead trench + smoothly bifurcating 3-thread braided distributaries
  float tMain = -0.13 * band(58.0, 215.0, f.r) + w1 + wN;
  float b1Off = band(124.0, 265.0, f.r);
  float b2Off = band(178.0, 320.0, f.r);
  float tBr1  = tMain + b1Off * (0.19 + 0.024 * sin(f.r * 0.082));
  float tBr2  = tMain - b2Off * (0.18 + 0.022 * cos(f.r * 0.076));

  float rSafe = max(f.r, 12.0);
  float dA0 = abs(f.theta - tMain) * rSafe;
  float dA1 = abs(f.theta - tBr1) * rSafe;
  float dA2 = abs(f.theta - tBr2) * rSafe;
  f.activeD = min(dA0, min(dA1, dA2));

  // Generation 1: Recently abandoned avulsion lobe splitting smoothly off tMain at Node #1 (r=64 m)
  float r1Off = band(62.0, 225.0, f.r);
  float r2Off = band(146.0, 295.0, f.r);
  float tRec1 = tMain + r1Off * (0.37 + 0.028 * sin(f.r * 0.055 - 0.6)) + w2 * r1Off * 0.6;
  float tRec2 = tRec1 + r2Off * (0.17 - 0.020 * sin(f.r * 0.085));
  f.recentD = min(abs(f.theta - tRec1), abs(f.theta - tRec2)) * rSafe;

  // Generation 2: Ancient abandoned varnished lobes on outer west & east flanks
  float tOldW = -0.54 * band(28.0, 175.0, f.r) - 0.14 * band(160.0, 320.0, f.r) + w2 * 0.7;
  float tOldE =  0.58 * band(28.0, 175.0, f.r) + 0.12 * band(160.0, 320.0, f.r) - w1 * 0.7;
  f.oldD = min(abs(f.theta - tOldW), abs(f.theta - tOldE)) * rSafe;

  // Eroded, naturally scalloped inset terrace boundaries with multi-scale lateral rill nicks (no smooth painted ribbons!)
  float scallop1 = 8.5 * (fbm(q * 0.022) - 0.5) + 4.4 * (fbm3(q * 0.058) - 0.5) + 2.2 * (ridge3(q * 0.115) - 0.5);
  float scallop2 = 8.0 * (fbm(q * 0.020 + 9.1) - 0.5) + 4.2 * (fbm3(q * 0.054 - 4.3) - 0.5) + 2.0 * (ridge3(q * 0.108 + 2.7) - 0.5);

  float activeCorridorW = mix(13.5, 42.5, band(36.0, 275.0, f.r)) + scallop1 * band(22.0, 68.0, f.r);
  float inActive = 1.0 - band(activeCorridorW * 0.80, activeCorridorW * 1.04, f.activeD);

  float recentCorridorW = mix(15.5, 52.5, band(64.0, 275.0, f.r)) + scallop2 * band(55.0, 95.0, f.r);
  float inRecent = (1.0 - band(recentCorridorW * 0.78, recentCorridorW * 1.05, f.recentD)) *
                   band(58.0, 82.0, f.r);

  float baseAge = 1.0;
  baseAge = mix(baseAge, 0.5, inRecent);
  baseAge = mix(baseAge, 0.0, inActive);
  float fanDomain = 1.0 - band(320.0, 405.0, f.r);
  f.age = mix(0.22, baseAge, fanDomain);

  // Crisp eroded erosional terrace risers along lobe contacts
  float rAct = band(activeCorridorW * 0.76, activeCorridorW * 0.92, f.activeD) *
               (1.0 - band(activeCorridorW * 0.92, activeCorridorW * 1.09, f.activeD));
  float rRec = band(recentCorridorW * 0.75, recentCorridorW * 0.92, f.recentD) *
               (1.0 - band(recentCorridorW * 0.92, recentCorridorW * 1.09, f.recentD)) *
               band(62.0, 82.0, f.r) * (1.0 - inActive);
  f.riserMask = sat((rAct * 4.2 + rRec * 3.6) * fanDomain);

  // Avulsion bifurcation nodes (r=66, 128, 184)
  vec2 node1 = APEX + vec2(sin(0.0), -cos(0.0)) * 66.0;
  vec2 node2 = APEX + vec2(sin(-0.07), -cos(-0.07)) * 128.0;
  vec2 node3 = APEX + vec2(sin(-0.12), -cos(-0.12)) * 184.0;
  float n1 = 1.0 - band(4.0, 14.0, length(q - node1));
  float n2 = 1.0 - band(4.0, 14.0, length(q - node2));
  float n3 = 1.0 - band(4.0, 13.0, length(q - node3));
  f.avulNode = sat(max(n1, max(n2, n3)));

  // Downstream grain-size sorting index: 1.0 = proximal boulders -> 0.0 = distal fine sand/silt
  f.grainSize = 1.0 - band(20.0, 315.0, f.r);

  // Active wet braided water-thread broken naturally by partially submerged cobble/gravel islets (zero hard stripe edge!)
  float floodBoost = step(0.5, uOpen);
  float chanW = mix(4.2, 8.8, floodBoost) * (0.72 + 0.48 * band(55.0, 220.0, f.r));
  float braidVar = 0.54 + 0.46 * fbm3(vec2(f.r * 0.14, f.theta * 32.0));
  float rawFlow = (1.0 - band(chanW * 0.22, chanW * braidVar, f.activeD)) *
                  band(6.0, 24.0, f.r) * (1.0 - band(295.0, 360.0, f.r));
  // Partially submerged emergent cobble/gravel shoals breaking up the active water margin organically
  float isletCut = band(0.52, 0.82, fbm3(q * 0.22 + vec2(3.1, -1.9))) * (1.0 - 0.65 * floodBoost);
  f.flowMask = sat(rawFlow * (1.0 - isletCut * 0.72));

  // Mountain-front fault scarp behind z ~ 225 m; distant range behind z > 330 is always bedrock mountain
  float faultZ = 225.0 + 26.0 * sin(q.x * 0.0085) + 18.0 * (fbm3(q * 0.007) - 0.5);
  float rangeExtent = band(-340.0, -140.0, q.x);
  float canyonAxis = 18.0 * sin(max(0.0, q.y - 228.0) * 0.018);
  float canyonSlot = band(12.0, 68.0, abs(q.x - canyonAxis));
  float frontMtn = band(faultZ - 16.0, faultZ + 52.0, q.y) * mix(0.14, 1.0, canyonSlot) * (0.18 + 0.82 * rangeExtent);
  float farMtn = band(330.0, 460.0, q.y) + band(-370.0, -520.0, q.y);
  f.mtnMask = sat(max(frontMtn, farMtn));
  return f;
}

// --- Piedmont Alluvial Fan & Fault-Faceted Arid Mountain Heightfield ---
float fanHeightEx(vec2 q, out FanInfo f) {
  f = queryFan(q);

  // 1) Concave-upward radial alluvial fan cone sloping from apex (y~45m) down to playa (y~0m)
  float cone = 45.0 * exp(-f.r / 154.0) + 1.8 * (1.0 - band(240.0, 390.0, f.r));
  float dome = 3.4 * exp(-sq(f.theta / 0.96)) * band(20.0, 110.0, f.r) * (1.0 - band(280.0, 385.0, f.r));

  // 2) Inset terraces with subtle eroded riser fluting & slumped basal talus apron
  float trenchTaper = 1.0 - band(135.0, 340.0, f.r);
  float terraceLift = (2.6 * band(0.18, 0.42, f.age) + 3.6 * band(0.62, 0.86, f.age)) *
                      (0.28 + 0.72 * trenchTaper) * band(6.0, 28.0, f.r);
  // Subtle gully nicks carved into the terrace risers so scarp walls look rugged and natural
  float riserFlute = -0.35 * f.riserMask * (ridge3(q * 0.16) - 0.35);

  // Incised active braided distributary channels, sculpted mid-channel gravel bars & proximal boulder levees
  float chanDepth = mix(3.2, 0.72, band(35.0, 285.0, f.r));
  float activeCut = -chanDepth * exp(-sq(f.activeD / mix(5.0, 8.6, band(60.0, 260.0, f.r))));
  float braidBars = 0.82 * band(1.6, 11.0, f.activeD) * (1.0 - band(14.0, 40.0, f.activeD)) *
                    (fbm3(vec2(f.r * 0.095, f.theta * 42.0)) - 0.38) * (1.0 - f.age);
  float levee = 1.65 * exp(-sq((f.activeD - 10.2) / 5.2)) * (1.0 - band(35.0, 175.0, f.r)) * band(6.0, 26.0, f.r);

  // Clearly carved, perched, dry-silted abandoned paleochannels on Gen-1 lobe & beheaded relict rills on Gen-2 terraces!
  float recCut = -1.75 * exp(-sq(f.recentD / 6.4)) * band(60.0, 92.0, f.r) * (1.0 - band(265.0, 355.0, f.r))
                 + 0.45 * exp(-sq((f.recentD - 8.2) / 3.8)) * band(65.0, 105.0, f.r) * (1.0 - band(245.0, 330.0, f.r));
  float oldCut = -1.25 * exp(-sq(f.oldD / 7.8)) * band(42.0, 115.0, f.r) * (1.0 - band(270.0, 360.0, f.r));

  // 4) Downstream clast-size physical relief: angular boulders near apex & levees -> medial cobble bars
  float clastRelief = 0.0;
  if (f.r < 245.0 && f.mtnMask < 0.85) {
    float cluster = band(0.36, 0.74, fbm3(q * 0.052 + vec2(2.3, -1.9)));
    float prox = 1.0 - band(32.0, 175.0, f.r);
    vec3 bc = cells(q / 2.05);
    float bDome = max(0.0, 1.0 - bc.x * 2.15);
    float leveeFocus = 0.40 + 0.60 * exp(-sq((f.activeD - 9.5) / 14.0));
    float boulders = 1.05 * prox * cluster * leveeFocus * pow(bDome, 0.65) * band(0.30, 0.76, bc.z);
    // Medial cobble ridges & slumped riser-foot boulders
    vec3 cc = cells(q / 0.85);
    float cDome = max(0.0, 1.0 - cc.x * 2.1);
    float cobbles = 0.22 * (1.0 - band(120.0, 240.0, f.r)) * pow(cDome, 0.7) * (0.45 + 0.55 * f.riserMask);
    clastRelief = boulders + cobbles;
  }

  float fanTex = 0.52 * (fbm(q * 0.068) - 0.5) * (1.0 - band(280.0, 395.0, f.r))
               + 0.20 * (fbm3(q * 0.25) - 0.5);

  float hFan = cone + dome + terraceLift + riserFlute + activeCut + braidBars + levee + recCut + oldCut + clastRelief + fanTex;

  // 5) Connected, broad-shouldered fault-block desert mountain massif & rocky feeder canyon throat (z > 215 m)
  //    Broad continuous massif spine + smooth-crested spurs (zero isolated pinched spike peaks!)
  float mtnH = 0.0;
  if (q.y > 195.0) {
    float backD = max(0.0, q.y - 216.0);
    vec2 mw = q + 22.0 * vec2(fbm3(q * 0.007) - 0.5, fbm3(q * 0.007 + 7.1) - 0.5);
    float massifSpine = 0.45 + 0.55 * fbm(mw * vec2(0.0038, 0.0030) + vec2(0.8, -1.2));
    float spurRidge = ridge(mw * vec2(0.0058, 0.0044) + vec2(1.4, 0.0));
    float gullyCut = ridge3(mw * vec2(0.020, 0.014) + vec2(3.1, -1.7));
    float cragRibs = ridge3(mw * 0.048 + vec2(-1.3, 4.2));
    float canyonAxis = 18.0 * sin(backD * 0.018);
    float dCanyon = abs(q.x - canyonAxis);
    float feederCarve = band(10.0, 82.0, dCanyon);
    float throatRock = (1.0 - feederCarve) * (4.5 * ridge3(q * 0.065) + 2.2 * (fbm3(q * 0.14) - 0.5)) * band(0.0, 35.0, backD);
    // Broad connected fault-block range profile: strong continuous massif base + moderate eroded ridge facets
    float rangeRise = (48.0 * massifSpine + 56.0 * spurRidge + 18.0 * gullyCut + 5.5 * cragRibs) *
                      (1.0 - exp(-backD / 145.0));
    mtnH = f.mtnMask * rangeRise * (0.14 + 0.86 * feederCarve) + throatRock;
    // Broad connected distant desert skyline massifs behind the front range
    float farMassif = 0.45 + 0.55 * fbm(q * 0.0022 + vec2(-2.3, 4.1));
    float farPeaks = band(380.0, 740.0, q.y) * (66.0 * farMassif + 54.0 * ridge(q * 0.0026 + vec2(-2.3, 4.1)));
    mtnH += farPeaks;
  }

  float southMassif = 0.5 + 0.5 * fbm(q * 0.0025 + vec2(5.2, -3.1));
  float southRange = band(-360.0, -740.0, q.y) * (46.0 * southMassif + 56.0 * ridge(q * 0.0030 + vec2(5.2, -3.1)));

  return hFan + mtnH + southRange;
}

float heightOnly(vec2 q) {
  FanInfo f;
  return fanHeightEx(q, f);
}

// --- Deterministic Rooted Arid Scrub Vegetation (Creosote Bush & Desert Wash Rabbitbrush) ---
// Returns nearest shrub root proximity (exact density parity with traceVegCell for ground-contact AO!)
float shrubGroundContactAO(vec2 q, FanInfo f) {
  const float CELL = 5.8;
  vec2 cid = floor(q / CELL);
  vec2 rnd = hash2(cid + vec2(31.7, 14.3));
  vec2 rootXZ = (cid + 0.16 + 0.68 * rnd) * CELL;
  float d = length(q - rootXZ);
  if (d > 1.75) return 1.0;
  float spawnRnd = hash(cid * 1.43 + 5.7);
  float patchiness = fbm3(rootXZ * 0.048 + vec2(4.1, -2.7));
  bool isWashBank = (f.activeD > 3.6 && f.activeD < 16.5 && f.age < 0.25);
  // Real-world avulsion ecological signature: shrubs colonize directly inside dry abandoned Gen-1 paleochannels,
  // whereas active hydraulic scour keeps the active Gen-0 thalweg bare!
  bool isAbandChan = (f.recentD < 7.2 && f.age >= 0.25 && f.age < 0.72 && f.r > 72.0);
  bool isMidTerrace = (f.age >= 0.25 && f.age < 0.72);
  float density = isWashBank ? (0.58 * band(0.32, 0.72, patchiness))
                             : (isAbandChan ? (0.64 * band(0.24, 0.66, patchiness))
                             : (isMidTerrace ? (0.20 * band(0.42, 0.78, patchiness)) : 0.035));
  if (spawnRnd > density || f.flowMask > 0.35 || f.riserMask > 0.40) return 1.0;
  return 0.66 + 0.34 * band(0.25, 1.45, d);
}

struct VegHit {
  float t;
  vec3 N;
  vec3 albedo;
  float species; // 0 = dry olive-bronze creosote on Q1/margins, 1 = desert sage/rabbitbrush along active wash banks
  float age;
};

bool traceVegCell(vec3 ro, vec3 rd, vec2 cellId, float cellSz, inout VegHit vh) {
  vec2 rnd = hash2(cellId + vec2(31.7, 14.3));
  float spawnRnd = hash(cellId * 1.43 + 5.7);
  vec2 rootXZ = (cellId + 0.16 + 0.68 * rnd) * cellSz;

  vec2 toCol = rootXZ - ro.xz;
  float proj = dot(toCol, rd.xz) / max(dot(rd.xz, rd.xz), 1e-5);
  if (proj < -3.0 || proj > vh.t + 3.0) return false;
  vec2 perp = toCol - rd.xz * proj;
  if (dot(perp, perp) > 10.0) return false;

  FanInfo f;
  float ry = fanHeightEx(rootXZ, f);
  if (f.mtnMask > 0.22 || f.r < 36.0 || f.r > 320.0 || f.flowMask > 0.35 || f.riserMask > 0.40) return false;

  float patchiness = fbm3(rootXZ * 0.048 + vec2(4.1, -2.7));
  bool isWashBank = (f.activeD > 3.6 && f.activeD < 16.5 && f.age < 0.25);
  bool isAbandChan = (f.recentD < 7.2 && f.age >= 0.25 && f.age < 0.72 && f.r > 72.0);
  bool isMidTerrace = (f.age >= 0.25 && f.age < 0.72);
  float density = isWashBank ? (0.58 * band(0.32, 0.72, patchiness))
                             : (isAbandChan ? (0.64 * band(0.24, 0.66, patchiness))
                             : (isMidTerrace ? (0.20 * band(0.42, 0.78, patchiness)) : 0.035));
  if (spawnRnd > density) return false;

  float hX = heightOnly(rootXZ + vec2(1.0, 0.0));
  float hZ = heightOnly(rootXZ + vec2(0.0, 1.0));
  float slope2 = sq(hX - ry) + sq(hZ - ry);
  if (slope2 > 0.14) return false;

  float age = hash(cellId + vec2(53.1, 19.4));
  float radH = isWashBank ? mix(0.62, 1.68, age) : mix(0.46, 1.18, age);
  float radV = isWashBank ? mix(0.46, 1.22, age) : mix(0.34, 0.88, age);
  vec3 center = vec3(rootXZ.x, ry + radV * 0.42, rootXZ.y);
  vec3 radii = vec3(radH, radV, radH * (0.76 + 0.46 * hash(cellId + 77.0)));

  float phase = fract(uTime / 3.0);
  float sway = sin(TAU * phase + rootXZ.x * 0.21 + rootXZ.y * 0.17) * 0.05;
  vec2 lean = vec2(sway, sway * 0.35);

  vec3 o = ro - center;
  vec3 d = rd;
  o.xz -= lean * o.y;
  d.xz -= lean * d.y;
  vec3 a = d / radii;
  vec3 b = o / radii;
  float aa = dot(a, a), bb = dot(a, b);
  float disc = bb * bb - aa * (dot(b, b) - 1.0);
  if (disc <= 0.0) return false;

  float mid = -bb / aa;
  float halfS = sqrt(disc) / aa;
  float tNear = max(0.05, mid - halfS);
  float tFar = min(vh.t, mid + halfS);
  if (tFar <= tNear) return false;

  float stride = max(0.04, (tFar - tNear) / 9.0);
  float at = tNear;
  for (int s = 0; s < 10; s++) {
    if (at >= tFar) break;
    vec3 rad = b + at * a;
    vec3 pos = ro + at * rd;
    float az = atan(rad.z, rad.x);
    float sprigs = 0.5 + 0.5 * cos(az * 7.0 + age * 15.0 + rad.y * 3.5);
    float clump = 0.52 * vnoise(pos.xz * 4.4 + pos.y * 3.6 + age * 11.0)
                + 0.48 * vnoise(pos.xy * 10.0 + pos.z * 7.6);
    float fill = 1.0 - dot(rad, rad) - 0.52 * (1.0 - sprigs) * length(rad.xz);
    if (fill > 0.38 + (clump - 0.48) * 1.28) {
      vh.t = at;
      vh.N = normalize(rad / radii + 0.60 * vec3(clump - 0.5, 0.32, vnoise(pos.zy * 6.5) - 0.5));
      vec3 washSage  = vec3(0.110, 0.140, 0.068);
      vec3 washDry   = vec3(0.178, 0.162, 0.084);
      vec3 creoDark  = vec3(0.078, 0.086, 0.045);
      vec3 creoBronz = vec3(0.145, 0.120, 0.064);
      vec3 col = isWashBank ? mix(washSage, washDry, age) : mix(creoDark, creoBronz, age);
      vh.albedo = col * (0.52 + 0.74 * clump) * (0.48 + 0.52 * sat(rad.y + 0.5));
      vh.species = isWashBank ? 1.0 : 0.0;
      vh.age = age;
      return true;
    }
    at += stride;
  }
  return false;
}

void traceVegetation(vec3 ro, vec3 rd, float maxT, inout VegHit vh) {
  vh.t = maxT;
  vh.species = -1.0;
  float maxRange = min(maxT, 240.0);
  if (maxRange < 2.0) return;
  const float CELL = 5.8;
  vec3 hitP = ro + rd * maxRange;
  vec2 baseCell = floor(hitP.xz / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      traceVegCell(ro, rd, baseCell + vec2(float(i), float(j)), CELL, vh);
    }
  }
  vec3 midP = ro + rd * min(maxRange * 0.52, 62.0);
  vec2 midCell = floor(midP.xz / CELL);
  if (length(midCell - baseCell) > 1.5) {
    for (int j = -1; j <= 1; j++) {
      for (int i = -1; i <= 1; i++) {
        traceVegCell(ro, rd, midCell + vec2(float(i), float(j)), CELL, vh);
      }
    }
  }
}

// --- Material Response: Age-Graded Varnish Mosaic, Downstream Clast Sorting, Conglomerate Risers & Range ---
vec3 fanMaterial(vec3 p, vec3 N, FanInfo f, float footprint, float phase) {
  vec2 q = p.xz;
  float macro = fbm(q * 0.046);
  float med   = fbm3(q * 0.24);
  float fine  = fbm3(q * 0.85);

  // 1) Age-graded alluvial fan chronosequence:
  //    Gen-0 (active fresh wash): warm buff/cream granitic-dolomite gravel bars & darker braided scour threads
  vec3 freshSand   = vec3(0.57, 0.49, 0.38);
  vec3 freshGravel = vec3(0.36, 0.30, 0.235);
  vec3 freshCol = mix(freshGravel, freshSand, 0.30 + 0.45 * macro + 0.25 * fine);

  //    Gen-1 (recently abandoned intermediate lobe): ochre-sienna oxidized cobble alluvium
  vec3 recentLobe = mix(vec3(0.32, 0.215, 0.140), vec3(0.54, 0.38, 0.24), macro * 0.55 + med * 0.45);

  //    Gen-2 (ancient abandoned Q2 terrace): dark manganese-iron varnished desert pavement stone mosaic!
  vec3 ancientPave = mix(vec3(0.105, 0.075, 0.058), vec3(0.225, 0.158, 0.112), macro * 0.52 + med * 0.48);

  vec3 fanCol = mix(freshCol, recentLobe, band(0.14, 0.50, f.age));
  fanCol = mix(fanCol, ancientPave, band(0.58, 0.90, f.age));

  // Clear process-driven channel differentiation:
  // - Abandoned Gen-1 paleochannels: oxidized rust-silt infill & stranded warm-tan gravel bars (dry, perched, colonized by scrub)
  float recChanMask = (1.0 - band(2.0, 8.2, f.recentD)) * band(62.0, 88.0, f.r) *
                      band(0.20, 0.45, f.age) * (1.0 - band(0.62, 0.85, f.age));
  vec3 abandSilt = mix(vec3(0.29, 0.175, 0.105), vec3(0.46, 0.30, 0.18), med);
  fanCol = mix(fanCol, abandSilt, recChanMask * 0.82);

  // - Beheaded ancient Gen-2 relict rills: pale windblown aeolian silt trapped in dark varnished stone troughs
  float oldChanMask = (1.0 - band(1.8, 7.8, f.oldD)) * band(45.0, 110.0, f.r) * band(0.62, 0.88, f.age);
  vec3 aeolianSilt = vec3(0.32, 0.245, 0.185);
  fanCol = mix(fanCol, aeolianSilt, oldChanMask * 0.65);

  // Rich radial braided gravel-bar streaks & relict rill veins across ALL lobes (stronger on Gen-0/1, subtle ghosts on Q2!)
  float braidTex = fbm3(vec2(f.r * 0.105, f.theta * 52.0 + fbm3(q * 0.036) * 4.2));
  float fineRill = fbm3(vec2(f.r * 0.28, f.theta * 115.0));
  float braidStrength = mix(0.95, 0.32, band(0.52, 0.92, f.age));
  fanCol *= mix(1.0, 0.72 + 0.46 * braidTex + 0.16 * (fineRill - 0.5), braidStrength);

  // 2) Crisp multi-scale downstream grain-size sorting (proximal boulders -> medial sorted cobbles -> desert pavement mosaic -> distal silt!)
  float clastFade = 1.0 - band(0.03, 0.72, footprint);
  if (clastFade > 0.01 && f.mtnMask < 0.72) {
    float prox = band(0.48, 0.96, f.grainSize);
    float medG = band(0.14, 0.70, f.grainSize) * (1.0 - prox * 0.48);
    vec3 cB = cells(q / 1.65);
    vec3 cC = cells(q / 0.46);
    vec3 cP = cells(q / 0.18);
    float boulderMask = (1.0 - band(0.12, 0.44, cB.x)) * band(0.32, 0.74, fbm3(q * 0.058));
    float cobbleMask  = (1.0 - band(0.12, 0.46, cC.x));
    float mosaicMask  = (1.0 - band(0.06, 0.24, cP.y));
    float pebbleGrain = (vnoise(q * 6.0) - 0.5);

    // Mixed desert lithology: dark basaltic clasts + warm granite + pale dolomite cobbles!
    vec3 clastTint = mix(vec3(0.52, 0.47, 0.43), vec3(1.32, 1.24, 1.12), cC.z);
    vec3 bouldTint = mix(vec3(0.45, 0.39, 0.34), vec3(1.24, 1.14, 0.98), cB.z);
    float varnishDark = mix(1.0, 0.65, band(0.55, 0.90, f.age));
    fanCol = mix(fanCol, fanCol * bouldTint * varnishDark, sat(prox * boulderMask * 0.68 * clastFade));
    fanCol = mix(fanCol, fanCol * clastTint * varnishDark, sat(medG * cobbleMask * 0.52 * clastFade));
    // Interlocking pebble desert-pavement mosaic texture on ancient Q2 terraces!
    fanCol *= 1.0 - band(0.58, 0.90, f.age) * mosaicMask * 0.22 * clastFade;
    fanCol *= 1.0 + (1.0 - f.grainSize) * pebbleGrain * 0.18 * clastFade;
  }

  // 3) Rugged conglomerate inset terrace riser cliffs: irregular cross-bedded pebbly strata + dark slumped cobble scree (no uniform stripes!)
  float steep = 1.0 - band(0.52, 0.88, N.y);
  float congNoise = fbm3(vec2(q.x * 0.18 + q.y * 0.15, p.y * 1.45));
  float cobbleWall = 1.0 - band(0.14, 0.46, cells(vec2(q.x + q.y, p.y * 2.4) * 1.6).x);
  vec3 congDark = vec3(0.28, 0.20, 0.135);
  vec3 congBuff = vec3(0.62, 0.49, 0.36);
  vec3 conglomCol = mix(congDark, congBuff, band(0.25, 0.78, congNoise)) * (0.82 + 0.34 * cobbleWall * clastFade);
  fanCol = mix(fanCol, conglomCol, sat(steep * (0.48 + 0.52 * f.riserMask)) * (1.0 - f.mtnMask));

  // 4) Distal bright evaporitic alkali playa flats (r > 320 m, strictly outside mountain ranges)
  float playaMask = band(310.0, 390.0, f.r) * (1.0 - band(0.08, 0.35, f.mtnMask));
  vec3 playaCol = mix(vec3(0.66, 0.61, 0.52), vec3(0.83, 0.79, 0.71), fbm(q * 0.032));
  float poly = 1.0 - band(0.02, 0.12, cells(q / 2.4).y);
  playaCol = mix(playaCol, vec3(0.52, 0.46, 0.37), poly * 0.22 * clastFade);
  fanCol = mix(fanCol, playaCol, playaMask);

  // 5) Eroded arid fault-block mountain range (oxidized granite, dark metamorphic buttresses, fractured talus chutes)
  if (f.mtnMask > 0.02) {
    float lith = fbm(q * 0.015 + vec2(p.y * 0.009, -p.y * 0.005));
    float fracture = ridge3(q * 0.042 + vec2(p.y * 0.024, 0.0));
    vec3 darkSlate   = vec3(0.155, 0.122, 0.106);
    vec3 burntOchre  = vec3(0.45, 0.285, 0.180);
    vec3 warmGranite = vec3(0.57, 0.445, 0.335);
    vec3 mtnCol = mix(darkSlate, burntOchre, band(0.24, 0.68, lith));
    mtnCol = mix(mtnCol, warmGranite, band(0.48, 0.84, fracture) * 0.56);
    mtnCol = mix(mtnCol, vec3(0.095, 0.075, 0.070), steep * band(0.38, 0.74, fbm(q * 0.068)) * 0.58);
    vec3 scree = vec3(0.42, 0.32, 0.23);
    mtnCol = mix(mtnCol, scree, band(0.62, 0.88, N.y) * 0.52);
    fanCol = mix(fanCol, mtnCol, band(0.08, 0.50, f.mtnMask));
  }

  // 6) Broad capillary damp gravel halo around the active wash + submerged dark cobbles (soft organic transition!)
  float dampHalo = (1.0 - band(1.5, 9.5 + 3.0 * fbm3(q * 0.18), f.activeD)) *
                   band(6.0, 26.0, f.r) * (1.0 - band(295.0, 365.0, f.r)) * (1.0 - f.mtnMask);
  float damp = max(f.flowMask, dampHalo * 0.55);
  if (damp > 0.01) {
    float p0 = fract(phase);
    float p1 = fract(phase + 0.5);
    float wb = 1.0 - abs(2.0 * p0 - 1.0);
    float s0 = vnoise(vec2(f.r * 0.28 - p0 * 5.2, f.theta * 88.0));
    float s1 = vnoise(vec2(f.r * 0.28 - p1 * 5.2, f.theta * 88.0 + 5.7));
    float rippleTex = mix(s1, s0, wb);
    vec3 wetWash = mix(fanCol * 0.44, fanCol * 0.62, rippleTex);
    fanCol = mix(fanCol, wetWash, sat(damp * (0.82 + 0.16 * step(0.5, uOpen))));
  }

  // Root-shadow contact AO under desert scrub so shrubs sit naturally in the gravel
  if (f.mtnMask < 0.2 && f.r > 34.0 && f.r < 322.0) {
    fanCol *= shrubGroundContactAO(q, f);
  }

  float microG = (vnoise(q * 6.2) - 0.5) * (1.0 - band(0.03, 0.48, footprint));
  return fanCol * (0.92 + 0.20 * microG);
}

// --- Sky & Warm Desert Atmosphere ---
vec3 sky(vec3 v, vec3 sun, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.052, 0.18, 0.49);
  vec3 horizon = mix(vec3(0.70, 0.74, 0.80), vec3(0.98, 0.79, 0.56), pow(s, 2.3));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.45));
  c += vec3(0.48, 0.30, 0.13) * pow(s, 6.0) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = R2 * q * vec2(0.68, 1.38) + vec2(22.0, 7.0);
  float drift = 0.085 * sin(TAU * phase);
  float cloud = 0.65 * fbm(q * 0.66 + vec2(drift, 0.0)) + 0.25 * fbm(q * 2.3 - vec2(0.0, drift)) + 0.10 * vnoise(q * 8.5);
  float vapor = band(0.46, 0.74, cloud) * band(0.015, 0.18, y);
  vec3 cDark = mix(vec3(0.58, 0.62, 0.68), vec3(0.84, 0.75, 0.66), pow(s, 2.4));
  vec3 cLit = vec3(1.24, 1.13, 0.96);
  c = mix(c, mix(cDark, cLit, band(0.46, 0.72, cloud) * (0.55 + 0.45 * pow(s, 2.0))), vapor * 0.75);
  c += vec3(0.56, 0.38, 0.18) * pow(s, 26.0) + vec3(2.8, 2.2, 1.5) * band(0.9996, 0.99995, s);
  return c;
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

float calcShadow(vec3 p, vec3 sun) {
  float vis = 1.0;
  float t = 0.6;
  for (int i = 0; i < 52; i++) {
    vec3 a = p + sun * t;
    if (a.y > 250.0) break;
    float g = a.y - heightOnly(a.xz);
    vis = min(vis, sat(0.5 + 8.0 * g / max(t, 0.6)));
    if (vis < 0.004) break;
    t += clamp(g * 0.62, 0.45 + t * 0.065, 28.0);
    if (t > 650.0) break;
  }
  return vis;
}

void main() {
  float phase = fract(uTime / 3.0);

  vec3 EYE     = vec3(114.0,  62.0, -68.0);
  vec3 LOOK    = vec3(-18.0,  32.0, 148.0);
  vec3 CLOSE   = vec3( 40.0,  31.0,  40.0);
  vec3 CLOOK   = vec3(-16.0,  21.0, 132.0);
  vec3 REVERSE = vec3(-16.0,  94.0, 224.0);
  vec3 RLOOK   = vec3( 10.0,  10.0, -35.0);

  vec3 eye = EYE, look = LOOK;
  bool wantClose = (uView == 1) || (uView == 0 && uCamMode == 1);
  if (wantClose) {
    eye = CLOSE;
    look = CLOOK;
  }
  if (uView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = wantClose ? 0.46 : 0.56;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  vec3 sunHero = normalize(vec3(-0.82, 0.34, -0.46));
  vec3 sun = sunHero;
  vec3 sunCol = vec3(2.42, 1.74, 1.12);
  vec3 skyAmb = vec3(0.24, 0.34, 0.50);

  if (uLightMode == 2 || (uLightMode == 0 && uLight == 2)) {
    sun = normalize(vec3(0.88, 0.16, -0.44));
    sunCol = vec3(2.60, 1.50, 0.86);
    skyAmb = vec3(0.20, 0.28, 0.44);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(-0.22, 0.26, 0.94));
    sunCol = vec3(2.45, 1.66, 1.02);
    skyAmb = vec3(0.25, 0.35, 0.52);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(0.25, 0.92, -0.30));
    sunCol = vec3(1.88, 1.78, 1.56);
    skyAmb = vec3(0.28, 0.38, 0.54);
  }

  const float FAR = 1850.0;
  float t = 0.2, lo = 0.2;
  bool hit = false;
  int maxSteps = uReference ? 520 : 320;
  float slopeBound = uReference ? 5.0 : 3.2;

  float ceiling = 260.0;
  if (eye.y > ceiling && rd.y >= 0.0) t = FAR + 1.0;

  FanInfo fHit;
  for (int i = 0; i < 520; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 4.0 && rd.y > 0.02) {
      t = FAR + 1.0;
      break;
    }
    float h = fanHeightEx(p.xz, fHit);
    float gap = p.y - h;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minStep = max(0.035, t * (uReference ? 0.0007 : 0.0014));
    float safeStep = gap / (0.20 + max(0.0, -rd.y) + slopeBound * length(rd.xz));
    t += max(minStep, min(safeStep, 20.0));
  }

  if (hit) {
    for (int k = 0; k < 7; k++) {
      float mid = 0.5 * (lo + t);
      vec3 pm = eye + mid * rd;
      if (pm.y > heightOnly(pm.xz)) lo = mid;
      else t = mid;
    }
  }

  VegHit vh;
  traceVegetation(eye, rd, hit ? t : FAR, vh);
  bool hitVeg = (vh.species >= 0.0 && vh.t < (hit ? t : FAR));

  vec3 color = sky(rd, sun, phase);

  if (hitVeg) {
    vec3 p = eye + vh.t * rd;
    float vis = calcShadow(p + vec3(0.0, 0.25, 0.0), sun);
    float nd = sat(dot(vh.N, sun));
    float backLit = pow(sat(dot(rd, sun)), 3.0) * 0.42 * vis;
    vec3 lit = vh.albedo * (skyAmb * (0.55 + 0.45 * vh.N.y) + sunCol * (nd * vis + backLit));
    float haze = 1.0 - exp(-vh.t / 1550.0);
    color = mix(lit, sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90, haze);

    if (uDebug == 1) {
      color = mix(vec3(0.65, 0.78, 0.18), vec3(0.10, 0.92, 0.45), vh.species) * (0.5 + 0.5 * nd);
    } else if (uDebug == 2) {
      color = vec3(0.15, 0.96, 0.32) * (0.55 + 0.45 * vh.age);
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    float ground = fanHeightEx(q, fHit);
    float footprint = max(0.001, t / uResolution.y);
    float e = max(0.06, footprint * 0.78);
    float hx = heightOnly(q + vec2(e, 0.0)) - heightOnly(q - vec2(e, 0.0));
    float hz = heightOnly(q + vec2(0.0, e)) - heightOnly(q - vec2(0.0, e));
    vec3 N = normalize(vec3(-hx, 2.0 * e, -hz));

    vec3 albedo = fanMaterial(vec3(q.x, ground, q.y), N, fHit, footprint, phase);

    // Rich cobble/gravel micro-normal perturbation scaling with downstream grain size!
    float fade = 1.0 - band(0.04, 0.62, footprint);
    if (fade > 0.01) {
      float gFreq = mix(3.4, 1.05, fHit.grainSize);
      vec2 b = q * gFreq;
      vec3 bump = vec3(fbm3(b + vec2(0.18, 0.0)) - fbm3(b - vec2(0.18, 0.0)),
                       0.0,
                       fbm3(b + vec2(0.0, 0.18)) - fbm3(b - vec2(0.0, 0.18)));
      N = normalize(N + fade * mix(0.24, 0.52, fHit.grainSize) * bump);
    }

    float vis = calcShadow(p + N * 0.25, sun);
    float nd = max(dot(N, sun), 0.0);
    vec3 bounce = vec3(0.26, 0.18, 0.11) * (0.35 + 0.65 * (1.0 - N.y)) * 0.35;
    vec3 illum = skyAmb * (0.45 + 0.55 * N.y) + bounce + sunCol * nd * vis;
    color = albedo * illum;

    // Subtle specular sheen on dark manganese-varnished desert pavement pebbles
    float varnishGloss = band(0.60, 0.90, fHit.age) * (1.0 - fHit.mtnMask) * 0.20;
    vec3 hv = normalize(sun - rd);
    color += sunCol * pow(max(dot(N, hv), 0.0), 38.0) * varnishGloss * vis;

    // Seamless 3.0s animated glistening shallow braided water-thread over submerged gravel/cobbles
    // Uses smooth depth-weighted Fresnel & substrate visibility so there is ZERO cutout edge!
    float wet = fHit.flowMask * (1.0 - fHit.mtnMask);
    if (wet > 0.02) {
      float p0 = fract(phase);
      float p1 = fract(phase + 0.5);
      float wb = 1.0 - abs(2.0 * p0 - 1.0);
      vec2 fuv0 = vec2(fHit.r * 0.42 - p0 * 6.5, fHit.theta * 110.0);
      vec2 fuv1 = vec2(fHit.r * 0.42 - p1 * 6.5, fHit.theta * 110.0 + 7.1);
      float r0 = vnoise(fuv0) - 0.5;
      float r1 = vnoise(fuv1) - 0.5;
      float rx0 = vnoise(fuv0 + vec2(0.2, 0.0)) - 0.5;
      float rx1 = vnoise(fuv1 + vec2(0.2, 0.0)) - 0.5;
      float rz0 = vnoise(fuv0 + vec2(0.0, 0.2)) - 0.5;
      float rz1 = vnoise(fuv1 + vec2(0.0, 0.2)) - 0.5;
      vec3 wn = normalize(vec3(mix(rx1 - r1, rx0 - r0, wb) * 0.85, 1.0, mix(rz1 - r1, rz0 - r0, wb) * 0.85));
      vec3 refl = reflect(rd, wn);
      vec3 skyRefl = sky(refl, sun, phase);
      // Smooth shallow-film transition: cobble bed stays visible through thin water edges!
      float filmWeight = band(0.05, 0.78, wet);
      float fres = (0.06 + 0.82 * pow(1.0 - sat(dot(-rd, wn)), 4.0)) * filmWeight;
      float spec = pow(max(dot(refl, sun), 0.0), 140.0) * vis * 1.65 * filmWeight;
      float floodMul = mix(0.76, 0.94, step(0.5, uOpen));
      vec3 subBed = color * (0.68 + 0.14 * (1.0 - filmWeight));
      vec3 runCol = mix(subBed + vec3(0.02, 0.045, 0.06) * skyAmb * filmWeight,
                        vec3(0.32, 0.23, 0.15) * (skyAmb + sunCol * 0.55 * vis), step(0.5, uOpen) * 0.65 * filmWeight);
      vec3 wetCol = mix(runCol, skyRefl * (0.72 + 0.28 * vis), fres * floodMul) + sunCol * spec * floodMul;
      color = mix(color, wetCol, sat(filmWeight * floodMul));
    }

    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * max(dot(N, sun), 0.0);
      vec3 cAct = vec3(0.06, 0.86, 0.92);
      vec3 cRec = vec3(0.96, 0.64, 0.12);
      vec3 cOld = vec3(0.58, 0.16, 0.68);
      vec3 mech = mix(cAct, cRec, band(0.15, 0.52, fHit.age));
      mech = mix(mech, cOld, band(0.56, 0.90, fHit.age));
      mech = mix(mech, vec3(0.45, 0.42, 0.40), band(0.15, 0.55, fHit.mtnMask));
      float flowPulse = 0.55 + 0.45 * cos(fHit.r * 0.45 - TAU * phase * 2.0);
      mech = mix(mech, vec3(0.95, 1.0, 1.0) * (0.7 + 0.3 * flowPulse), fHit.flowMask * 0.85);
      mech = mix(mech, vec3(1.0, 0.96, 0.82), sat(fHit.riserMask * 0.88 + fHit.avulNode * 0.85));
      float grainBand = 1.0 - band(0.0, 1.2, abs(fract(fHit.r / 60.0) - 0.5) * 60.0);
      mech = mix(mech, vec3(0.08, 0.08, 0.10), grainBand * 0.55 * (1.0 - fHit.mtnMask));
      color = mech * shade;
    } else if (uDebug == 2) {
      float elevLine = 1.0 - band(0.0, 0.18, abs(fract(ground / 5.0) - 0.5) * 5.0);
      float radArc   = 1.0 - band(0.0, 0.65, abs(fract(fHit.r / 40.0) - 0.5) * 40.0);
      float skelAct  = 1.0 - band(0.8, 2.6, fHit.activeD);
      float skelRec  = (1.0 - band(0.8, 2.6, fHit.recentD)) * band(62.0, 76.0, fHit.r);
      vec3 normCol = N * 0.5 + 0.5;
      color = mix(normCol * 0.78, vec3(0.05, 0.05, 0.06), elevLine * 0.62);
      color = mix(color, vec3(1.0, 0.88, 0.20), radArc * 0.58 * (1.0 - fHit.mtnMask));
      color = mix(color, vec3(0.08, 0.95, 1.0), skelAct * 0.90);
      color = mix(color, vec3(1.0, 0.52, 0.10), skelRec * 0.82);
    }

    if (uDebug == 0) {
      float haze = 1.0 - exp(-t / 1550.0);
      vec3 fogCol = mix(sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90,
                        vec3(0.78, 0.69, 0.58), 0.30);
      color = mix(color, fogCol, haze);
    }
  } else if (uDebug == 2) {
    color = vec3(0.14, 0.16, 0.20);
  }

  if (uDebug == 0) {
    color = aces(color * 1.02);
  }

  if (uLightMode == 1) {
    float lum = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(lum);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1) {
    outCol = vec3(outCol.r);
  }
  fragColor = vec4(outCol, 1.0);
}
