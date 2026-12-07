#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-56-incised-meander-neck
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum, Voronoi clast cells, and tetrahedral SDF gradient adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Incised bedrock meander neck (Colorado-Plateau gooseneck): signed distance to an explicitly
// winding analytic centerline preserving continuous monotonic flow connectivity around a narrow
// bedrock neck, contrasting sheer 3D-undercut outer cutbank cliffs and basal talus aprons with
// gentle terraced inner slip-off slopes, cobble point-bar scrolls, stratified distant mesas,
// and rooted riparian/rim desert vegetation. World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = normal baseflow; > 0.5 = bankfull snowmelt flood stage
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero overlook, 1 = Close-up on neck & undercut bank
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
float ridge(vec2 p) { return 1.0 - abs(2.0 * fbm(p) - 1.0); }
float ridge3(vec2 p) { return 1.0 - abs(2.0 * fbm3(p) - 1.0); }

// Fast Voronoi cobble & flagstone cells (adapted from Inigo Quilez Voronoi edges, MIT)
vec3 cells(vec2 p) {
  vec2 b = floor(p);
  float a = 8.0, c = 9.0, k = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      float h = hash(id);
      vec2 v = id + 0.12 + 0.76 * vec2(h, hash(id + 37.0)) - p;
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

// --- Explicit Analytic Gooseneck Meander Centerline ---
// Flows from upstream (u < 0, -X) into a tight omega-shaped gooseneck loop around (0, 95)
// and exits downstream (u > 0, +X). Minimum neck separation ~49.9 m between u=-2.11 and u=+2.20.
vec2 curvePos(float u) {
  float u2 = u * u;
  float x = 38.0 * u + 148.0 * sin(1.90 * u) * exp(-0.158 * u2);
  float z = 192.0 * exp(-0.36 * u2) - 18.0 + 10.0 * sin(0.45 * u);
  return vec2(x, z);
}

vec2 curveVel(float u) {
  float u2 = u * u;
  float e1 = exp(-0.158 * u2);
  float e2 = exp(-0.36 * u2);
  float dx = 38.0 + 148.0 * e1 * (1.90 * cos(1.90 * u) - 0.316 * u * sin(1.90 * u));
  float dz = 192.0 * (-0.72 * u) * e2 + 4.5 * cos(0.45 * u);
  return vec2(dx, dz);
}

vec2 curveAcc(float u) {
  float u2 = u * u;
  float e1 = exp(-0.158 * u2);
  float e2 = exp(-0.36 * u2);
  float s1 = sin(1.90 * u), c1 = cos(1.90 * u);
  float ddx = 148.0 * e1 * (
      (-3.61 - 0.316 + 0.099856 * u2) * s1 - 1.2008 * u * c1);
  float ddz = 192.0 * (-0.72 + 0.5184 * u2) * e2 - 2.025 * sin(0.45 * u);
  return vec2(ddx, ddz);
}

// Monotonic downstream water surface elevation (m) strictly coupled to curve parameter u.
// Upstream limb at neck (u=-2.11) sits ~4.1 m higher than downstream limb (u=+2.20): true gradient!
float riverGrade(float u) {
  float stageBoost = step(0.5, uOpen) * 2.8;
  return 6.4 - 0.96 * u + stageBoost;
}

const int NC = 23;
const vec3 CNODES[NC] = vec3[NC](
  vec3(-168.64, -27.16, -4.20),
  vec3(-156.58, -26.84, -3.80),
  vec3(-133.39, -25.00, -3.40),
  vec3( -94.34, -20.24, -3.00),
  vec3( -49.25, -10.37, -2.60),
  vec3( -24.25,   7.26, -2.20),
  vec3( -44.02,  34.56, -1.80),
  vec3(-103.50,  70.92, -1.40),
  vec3(-157.58, 111.60, -1.00),
  vec3(-149.84, 147.99, -0.60),
  vec3( -62.15, 170.36, -0.20),
  vec3(   0.00, 174.00,  0.00),
  vec3(  62.15, 172.15,  0.20),
  vec3( 149.84, 153.33,  0.60),
  vec3( 157.58, 120.30,  1.00),
  vec3( 103.50,  82.70,  1.40),
  vec3(  44.02,  49.05,  1.80),
  vec3(  24.25,  23.98,  2.20),
  vec3(  49.25,   8.05,  2.60),
  vec3(  94.34,  -0.72,  3.00),
  vec3( 133.39,  -5.02,  3.40),
  vec3( 156.58,  -7.04,  3.80),
  vec3( 168.64,  -8.17,  4.20)
);

struct MeanderHit {
  float u;        // closest centerline parameter
  float dist;     // unsigned distance to centerline (m)
  float dSigned;  // signed lateral offset: det(T, q - C(u))
  float kap;      // signed curvature kappa(u) (1/m)
  float outer;    // +1 on outer concave cutbank, -1 on inner convex slip-off slope
  float u2;       // runner-up opposite-limb parameter (across narrow neck)
  float dist2;    // distance to opposite limb
  float outer2;   // outer/inner sign for opposite limb
  float neckProx; // 0..1 proximity to narrow meander neck pinch
};

void refineLimb(vec2 q, float uInit, out float uOut, out float dOut, out float dSig, out float kapOut, out float outerOut) {
  float u = uInit;
  for (int k = 0; k < 3; k++) {
    vec2 cp = curvePos(u);
    vec2 vel = curveVel(u);
    vec2 acc = curveAcc(u);
    vec2 diff = cp - q;
    float f = dot(diff, vel);
    float df = dot(vel, vel) + dot(diff, acc);
    float stepU = clamp(f / max(df, 40.0), -0.35, 0.35);
    u = clamp(u - stepU, -7.5, 7.5);
  }
  vec2 cp = curvePos(u);
  vec2 vel = curveVel(u);
  vec2 acc = curveAcc(u);
  float spd = max(length(vel), 1e-3);
  vec2 T = vel / spd;
  vec2 rel = q - cp;
  dOut = length(rel);
  dSig = T.x * rel.y - T.y * rel.x;
  kapOut = (vel.x * acc.y - vel.y * acc.x) / (spd * spd * spd);
  // Dimensionless turn-rate curvature: C-infinity smooth across entire horseshoe
  float turnRate = (vel.x * acc.y - vel.y * acc.x) / max(spd * spd, 1.0);
  float sideVal = -turnRate * tanh(clamp(dSig * 0.14, -4.0, 4.0));
  outerOut = tanh(clamp(sideVal * 3.2, -4.0, 4.0));
  uOut = u;
}

MeanderHit queryMeander(vec2 q) {
  MeanderHit m;
  // Far-field shortcut ONLY well outside the canyon saturation radius (r > 380 m where canyon wall is already 100% flat plateau!),
  // eliminating any seam across the visible plateau!
  float loopDist = length(q - vec2(0.0, 80.0));
  if (loopDist > 385.0 && abs(q.y + 18.0) > 135.0) {
    float u = clamp(q.x / 38.0, -28.0, 28.0);
    vec2 cp = vec2(38.0 * u, -18.0 + 10.0 * sin(0.45 * u));
    vec2 T = normalize(vec2(38.0, 4.5 * cos(0.45 * u)));
    vec2 rel = q - cp;
    m.u = u;
    m.dist = max(length(rel), 180.0);
    m.dSigned = T.x * rel.y - T.y * rel.x;
    m.kap = 0.0;
    m.outer = 0.0;
    m.u2 = u;
    m.dist2 = 999.0;
    m.outer2 = 0.0;
    m.neckProx = 0.0;
    return m;
  }

  float bestD2 = 1e12;
  int bestI = 0;
  for (int i = 0; i < NC; i++) {
    vec2 d = q - CNODES[i].xy;
    float d2 = dot(d, d);
    if (d2 < bestD2) {
      bestD2 = d2;
      bestI = i;
    }
  }
  float secD2 = 1e12;
  int secI = -1;
  for (int i = 0; i < NC; i++) {
    if (abs(i - bestI) < 5) continue;
    vec2 d = q - CNODES[i].xy;
    float d2 = dot(d, d);
    if (d2 < secD2) {
      secD2 = d2;
      secI = i;
    }
  }

  float u1 = CNODES[bestI].z;
  if (bestI == 0 && q.x < -168.0) u1 = clamp(q.x / 38.0, -7.5, -4.0);
  if (bestI == NC - 1 && q.x > 168.0) u1 = clamp(q.x / 38.0, 4.0, 7.5);
  refineLimb(q, u1, m.u, m.dist, m.dSigned, m.kap, m.outer);

  if (secI >= 0 && secD2 < 210.0 * 210.0) {
    float dummySig, dummyKap;
    refineLimb(q, CNODES[secI].z, m.u2, m.dist2, dummySig, dummyKap, m.outer2);
    float sepMask = band(1.85, 2.85, abs(m.u2 - m.u));
    m.dist2 = mix(999.0, m.dist2, sepMask);
    m.outer2 *= sepMask;
  } else {
    m.u2 = m.u;
    m.dist2 = 999.0;
    m.outer2 = 0.0;
  }

  m.neckProx = (1.0 - band(16.0, 58.0, m.dist)) * (1.0 - band(16.0, 64.0, m.dist2));
  return m;
}

// --- Canyon Bedrock, Basal Talus Aprons & Stratified Escarpment Profile ---
float bedDip(vec2 p) {
  return 0.015 * p.x - 0.010 * p.y + 1.6 * sin(0.010 * p.x + 0.008 * p.y);
}

// Single-limb incised valley cross-section with outer 3D basal undercut & inner terraced slip-off ramp
float limbHeight(vec2 p, float d, float u, float outer, float yEval, bool doUndercut) {
  float wY = riverGrade(u);
  // Organic shoreline micro-bays & gravel toe-shelf indentations so the water margin never looks like a hard CAD cut
  float bankNoise = (fbm3(p * 0.044) - 0.5) * 4.4 + (fbm3(p * 0.17) - 0.5) * 1.9;
  float riverHalfW = 14.2 + 1.8 * sin(u * 2.1) + 0.8 * outer;

  float outer01 = sat(0.5 + 0.5 * outer);
  float inner01 = sat(0.5 - 0.5 * outer);

  // Genuine 3D basal undercut recess carved into the base of concave outer cutbanks
  // Tapered gently right at the narrowest neck pinch (x~0, z~18) so opposing overhangs stay solid bedrock without punching a tunnel!
  float recess = 0.0;
  if (doUndercut && outer > 0.12) {
    float relY = yEval - wY;
    float alcoveBell = exp(-sq((relY - 4.0) / 4.2)) * band(-2.0, 1.0, relY) * (1.0 - band(9.5, 16.0, relY));
    float neckSolidGuard = 1.0 - 0.62 * exp(-dot(p - vec2(0.0, 18.0), p - vec2(0.0, 18.0)) / (28.0 * 28.0));
    recess = 6.2 * sat(outer) * alcoveBell * neckSolidGuard * (0.78 + 0.22 * vnoise(p * 0.16));
  }

  float dEff = max(0.0, d - riverHalfW + bankNoise * band(5.5, 18.0, d) - recess);

  // Dramatic asymmetry: sheer outer cutbank wall (wallScale=13.0 m) vs broad terraced inner slip-off ramp + shoaling toe shelf!
  // Walls rise from monotonic river grade wY up to a SINGLE unified regional plateau elevation (80.5 m + bedDip).
  float dip = bedDip(p);
  float platY = 80.5 + dip;
  float wallScale = mix(82.0, 13.0, outer01);
  // Inner convex bend develops a gentle shoaling cobble toe shelf -> low alluvial floodplain bench
  // before rising cleanly onto the terraced bedrock slip-off slope!
  float floodBenchW = inner01 * 18.5;
  float dBedrock = max(0.0, dEff - floodBenchW * 0.72);
  float wallFrac = 1.0 - exp(-pow(dBedrock / wallScale, mix(1.22, 1.52, outer01)));
  float floodRamp = inner01 * band(0.0, 23.0, dEff) * (1.0 - wallFrac) * 4.0;
  float rawH = (platY - wY) * wallFrac + floodRamp;

  // Pronounced curved cobble/sand point-bar scroll ridges across the inner alluvial floodplain
  float scrollPhase = dEff * 0.46 + 1.5 * fbm3(p * 0.055);
  float scrollBars = inner01 * (1.0 - band(6.0, 44.0, dEff)) * band(0.4, 4.0, dEff) *
                     (0.58 * sin(scrollPhase) + 0.42);
  // Mid-level paleochannel strath terrace preserved on the inner slip-off core
  float strath = inner01 * 7.2 * band(14.0, 24.0, rawH) * (1.0 - band(30.0, 46.0, rawH));
  rawH = rawH - strath * 0.42 + scrollBars * 1.25;

  // Natural cliff-face vertical buttress ribs & fluted talus chutes (irregular warped ridge noise)
  float chuteN = ridge(p * 0.062 + vec2(fbm3(p * 0.028) * 2.4, 0.0));
  float talusRib = (chuteN - 0.48) * band(3.5, 26.0, dBedrock) * (1.0 - band(54.0, 72.0, rawH));
  // Subtle basal talus scree wedges along outer canyon bends where cliffs shed sandstone blocks
  float talusCone = outer01 * (1.0 - band(2.0, 22.0, dEff)) * band(0.48, 0.84, chuteN) * 3.8 *
                    (1.0 - band(16.0, 28.0, rawH));

  // Asymmetric thalweg bed depth with a gentle shoaling cobble toe shelf on the inner point-bar margin!
  float dShore = d + bankNoise * 0.65;
  float channelFrac = sat(dShore / (riverHalfW * 1.15));
  float bedDepth = mix(3.8, 1.35, inner01) * pow(max(0.0, 1.0 - sq(channelFrac)), mix(0.85, 1.45, inner01));
  // Partially submerged cobble shoal stones & emergent bank boulders breaking up the shoreline silhouette!
  float shoreZone = band(riverHalfW * 0.55, riverHalfW * 0.92, dShore) * (1.0 - band(riverHalfW * 1.02, riverHalfW * 1.42, dShore));
  float shoalStones = 0.0;
  if (shoreZone > 0.01) {
    vec3 sc = cells(p / 1.45);
    float dome = max(0.0, 1.0 - sc.x * 2.15);
    shoalStones = shoreZone * (0.35 + 0.65 * inner01) * 0.88 * pow(dome, 0.72) * band(0.32, 0.78, sc.z);
  }
  float bedH = wY - bedDepth + shoalStones;

  // Resistant horizontal sandstone ledges & terraced scarps keyed to absolute regional stratigraphy
  float baseY = wY + rawH;
  float zStrat = baseY - dip;
  float scarps = 4.0 * band(17.0, 20.5, zStrat)
               + 7.4 * band(32.0, 36.2, zStrat)
               + 5.2 * band(50.0, 53.2, zStrat)
               + 7.8 * band(64.0, 68.2, zStrat);
  float scarpFrac = sat(scarps / 24.4);
  float scarpMix = mix(0.14, 0.30, outer01) * band(2.0, 14.0, dBedrock);
  float steppedY = mix(baseY, wY + (platY - wY) * scarpFrac, scarpMix);
  float cliffH = steppedY + talusRib * 2.8 + talusCone + shoalStones * 0.65;

  // Broad shoaling transition on inner point bar vs crisp cliff foot on sheer outer cutbank
  float wallMix = band(riverHalfW * mix(0.70, 0.86, outer01), riverHalfW * mix(1.30, 1.08, outer01), dShore - recess * 0.72);
  return mix(bedH, cliffH, wallMix);
}

// Broad, connected Colorado-Plateau distant stratified tablelands & stepped mesas (zero spiky conical tips!)
float plateauRelief(vec2 p) {
  float rimDist = length(p - vec2(0.0, 85.0));
  float mField = fbm(p * 0.0029 + vec2(3.7, -1.9));
  float mBroad = fbm(p * 0.0018 - vec2(5.1, 2.4));
  // Broad flat-topped stepped mesa benches connected by wide talus saddles (plateau cap clamped cleanly flat!)
  float bench1 = 34.0 * band(0.38, 0.50, mField) * (0.72 + 0.28 * band(0.32, 0.56, mBroad));
  float bench2 = 42.0 * band(0.44, 0.56, mBroad);
  float talusPed = 10.0 * band(0.28, 0.44, mField) * fbm3(p * 0.009);
  return band(300.0, 460.0, rimDist) * (bench1 + talusPed) + band(500.0, 780.0, rimDist) * bench2;
}

float terrainHeightEx(vec2 p, float yEval, bool doUndercut, out MeanderHit m) {
  m = queryMeander(p);
  float h1 = limbHeight(p, m.dist, m.u, m.outer, yEval, doUndercut);
  float h = h1;
  // Wide smooth two-limb blending + smooth C-infinity Gaussian saddle dip right over the narrow meander neck
  // (zero ridge crack on the central promontory and solid bedrock neck core!)
  float w2 = 1.0 - band(105.0, 175.0, m.dist2);
  if (w2 > 0.001) {
    float h2 = limbHeight(p, m.dist2, m.u2, m.outer2, yEval, doUndercut);
    float hBlend = smin(h1, h2, 7.5);
    h = mix(h1, hBlend, w2);
  }
  // Smooth C-infinity eroded neck saddle centered on the narrow bedrock pinch (x=0, z=18)
  vec2 dNeck = p - vec2(0.0, 18.0);
  float neckSaddle = exp(-dot(dNeck, dNeck) / (26.0 * 26.0)) * band(14.5, 22.0, m.dist);
  h -= 13.5 * neckSaddle * (0.88 + 0.12 * fbm3(p * 0.06));

  float rimMask = band(12.5, 28.0, m.dist);
  float slickrock = 2.4 * (fbm(p * 0.052) - 0.5) + 0.65 * (ridge(p * 0.15) - 0.5)
                  + 0.25 * (fbm3(p * 0.45) - 0.5);
  h += slickrock * rimMask + plateauRelief(p);
  return h;
}

float heightOnly(vec2 p) {
  MeanderHit m;
  return terrainHeightEx(p, 50.0, false, m);
}

// 3D Rock SDF (genuine 3D overhanging undercut notches on outer cutbanks; conservative Lipschitz scale)
float mapRock(vec3 p, out MeanderHit m) {
  float h = terrainHeightEx(p.xz, p.y, true, m);
  return (p.y - h) * 0.36;
}

float mapRockFast(vec3 p) {
  MeanderHit m;
  return mapRock(p, m);
}

// --- Deterministic Rooted Riparian & Rim Desert Vegetation ---
// Multi-lobed porous foliage canopies rooted to exact terrain elevation; varied species, age, silhouette.
struct VegHit {
  float t;
  vec3 N;
  vec3 albedo;
  float species; // 0 = gnarled rim juniper/sage, 1 = riparian willow/tamarisk
  float age;
};

bool traceVegCell(vec3 ro, vec3 rd, vec2 cellId, float cellSz, inout VegHit vh) {
  vec2 rnd = hash2(cellId + vec2(19.3, 7.7));
  float spawnRnd = hash(cellId * 1.37 + 3.1);
  vec2 rootXZ = (cellId + 0.18 + 0.64 * rnd) * cellSz;

  vec2 toCol = rootXZ - ro.xz;
  float proj = dot(toCol, rd.xz) / max(dot(rd.xz, rd.xz), 1e-5);
  if (proj < -4.0 || proj > vh.t + 4.0) return false;
  vec2 perp = toCol - rd.xz * proj;
  if (dot(perp, perp) > 22.0) return false;

  MeanderHit m;
  float ry = terrainHeightEx(rootXZ, 50.0, false, m);
  float wY = riverGrade(m.u);
  float aboveW = ry - wY;

  bool isRiparian = (aboveW > 0.35 && aboveW < 7.2 && m.outer < 0.24 && m.dist > 12.6 && m.dist < 50.0);
  bool isRim = (aboveW > 20.0 && m.dist > 24.0);
  if (!isRiparian && !isRim) return false;

  // Natural patchy clumping along point-bar waterlines and rim pockets
  float patchN = fbm3(rootXZ * 0.042 + vec2(2.1, -3.7));
  float density = isRiparian ? (0.76 * band(0.24, 0.66, patchN)) : (0.34 * band(0.32, 0.72, patchN));
  if (spawnRnd > density) return false;

  float hX = heightOnly(rootXZ + vec2(1.4, 0.0));
  float hZ = heightOnly(rootXZ + vec2(0.0, 1.4));
  float slope2 = sq((hX - ry) / 1.4) + sq((hZ - ry) / 1.4);
  if (slope2 > (isRiparian ? 0.26 : 0.18)) return false;

  float age = hash(cellId + vec2(41.2, 13.8));
  float radH = isRiparian ? mix(1.45, 3.25, age) : mix(1.05, 2.55, age);
  float radV = isRiparian ? mix(1.15, 2.75, age) : mix(0.68, 1.85, age);
  vec3 center = vec3(rootXZ.x, ry + radV * 0.50, rootXZ.y);
  vec3 radii = vec3(radH, radV, radH * (0.80 + 0.40 * hash(cellId + 91.0)));

  float phase = fract(uTime / 3.0);
  float sway = sin(TAU * phase + rootXZ.x * 0.17 + rootXZ.y * 0.13) * 0.075;
  vec2 lean = vec2(sway, sway * 0.45);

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

  float stride = max(0.055, (tFar - tNear) / 10.0);
  float at = tNear;
  for (int s = 0; s < 11; s++) {
    if (at >= tFar) break;
    vec3 rad = b + at * a;
    vec3 pos = ro + at * rd;
    float az = atan(rad.z, rad.x);
    float lobe = 0.5 + 0.5 * cos(az * 5.0 + age * 14.0 + rad.y * 2.5);
    float clump = 0.54 * vnoise(pos.xz * 2.8 + pos.y * 2.1 + age * 17.0)
                + 0.46 * vnoise(pos.xy * 7.2 + pos.z * 5.1);
    float fill = 1.0 - dot(rad, rad) - 0.42 * (1.0 - lobe) * length(rad.xz);
    if (fill > 0.28 + (clump - 0.48) * 1.18) {
      vh.t = at;
      vh.N = normalize(rad / radii + 0.56 * vec3(clump - 0.5, 0.34, vnoise(pos.zy * 5.6) - 0.5));
      vec3 ripYoung = vec3(0.088, 0.195, 0.044);
      vec3 ripOld   = vec3(0.155, 0.188, 0.064);
      vec3 rimSage  = vec3(0.140, 0.170, 0.105);
      vec3 rimJunip = vec3(0.062, 0.102, 0.044);
      vec3 col = isRiparian ? mix(ripYoung, ripOld, age) : mix(rimSage, rimJunip, age);
      float outerLit = sat(0.42 + 0.58 * length(rad));
      vh.albedo = col * (0.55 + 0.72 * clump) * (0.52 + 0.48 * sat(rad.y + 0.5)) * outerLit;
      vh.species = isRiparian ? 1.0 : 0.0;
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
  float maxRange = min(maxT, 285.0);
  if (maxRange < 2.0) return;
  const float CELL = 7.4;
  vec3 hitP = ro + rd * maxRange;
  vec2 baseCell = floor(hitP.xz / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      traceVegCell(ro, rd, baseCell + vec2(float(i), float(j)), CELL, vh);
    }
  }
  vec3 fgP = ro + rd * min(maxRange * 0.45, 48.0);
  vec2 fgCell = floor(fgP.xz / CELL);
  if (length(fgCell - baseCell) > 1.5) {
    for (int j = -1; j <= 1; j++) {
      for (int i = -1; i <= 1; i++) {
        traceVegCell(ro, rd, fgCell + vec2(float(i), float(j)), CELL, vh);
      }
    }
  }
}

// --- Physically Inspired Colorado-Plateau Sandstone, Stratified Mesas & Point-Bar Material ---
vec3 rockMaterial(vec3 p, vec3 N, MeanderHit m, float footprint) {
  vec2 q = p.xz;
  float dip = bedDip(q);
  float wY = riverGrade(m.u);
  float aboveW = p.y - wY;
  float z = aboveW - dip;

  // Multi-layered Wingate / Kayenta / Navajo sandstone stratigraphy (works on BOTH canyon cliffs and distant mesas!)
  float bedWave = fbm(vec2(z * 0.23, q.x * 0.014 + q.y * 0.010))
                + 0.16 * sin(z * 1.02) + 0.09 * sin(z * 2.85) + 0.05 * sin(z * 6.5);
  vec3 deepRed  = vec3(0.27, 0.072, 0.035);
  vec3 terra    = vec3(0.54, 0.192, 0.084);
  vec3 warmBuff = vec3(0.71, 0.43, 0.215);
  vec3 paleCap  = vec3(0.74, 0.57, 0.38);

  vec3 col = mix(deepRed, terra, band(0.18, 0.62, bedWave));
  col = mix(col, warmBuff, band(0.56, 0.90, bedWave));
  float marker = band(11.5, 13.8, z) * (1.0 - band(15.2, 17.8, z))
               + band(28.0, 30.8, z) * (1.0 - band(33.2, 36.2, z))
               + band(58.5, 62.8, z) * 0.85
               + band(88.0, 96.0, z) * 0.72;
  col = mix(col, paleCap, sat(marker * 0.66));

  // Manganese-iron desert varnish streaks dripping vertically down steep outer cutbanks & mesa scarps
  float steep = 1.0 - band(0.42, 0.82, N.y);
  float streak = fbm(vec2(q.x * 0.16 + q.y * 0.12, z * 0.016));
  float varnish = steep * band(0.43, 0.73, streak) * band(6.0, 20.0, aboveW);
  col = mix(col, vec3(0.058, 0.044, 0.050), varnish * 0.74);

  // Dark damp alcove patina & iron-oxide seepage inside basal outer undercut overhangs
  float overhang = band(0.05, -0.32, N.y);
  float dampAlcove = (1.0 - band(0.0, 9.0, aboveW)) * sat(m.outer + 0.25) * (0.45 + 0.55 * overhang);
  col = mix(col, col * vec3(0.38, 0.34, 0.32), dampAlcove * 0.74);

  // Rich process-driven material contrast:
  // 1) Active deposition on inner floodplain & point-bar scrolls (damp silt, sorted cobbles, lush sedge/willow understory)
  float inner01 = sat(0.5 - 0.5 * m.outer);
  float floodPlain = inner01 * (1.0 - band(2.8, 12.5, aboveW)) * band(0.56, 0.88, N.y);
  float scrollBand = 0.5 + 0.5 * sin(m.dist * 0.46 + 1.5 * fbm3(q * 0.055));
  vec3 barSand   = vec3(0.62, 0.50, 0.35);
  vec3 barCobble = vec3(0.30, 0.24, 0.19);
  vec3 floodSilt = vec3(0.24, 0.22, 0.14); // damp overbank silt & sparse sedge turf on inner floodplain bench!
  vec3 cobbleCol = mix(barCobble, barSand, 0.30 + 0.48 * scrollBand + 0.22 * fbm(q * 0.45));
  float sedgeBand = band(1.4, 5.5, aboveW) * (1.0 - band(6.5, 11.5, aboveW)) * band(0.32, 0.72, fbm(q * 0.12));
  cobbleCol = mix(cobbleCol, mix(floodSilt, vec3(0.14, 0.21, 0.075), 0.55), sedgeBand * 0.78);
  vec3 cl = cells(q / 0.36);
  float clastFade = 1.0 - band(0.04, 0.48, footprint);
  vec3 clTint = mix(vec3(0.58, 0.52, 0.48), vec3(1.28, 1.20, 1.06), cl.z);
  cobbleCol = mix(cobbleCol, cobbleCol * clTint, (1.0 - band(0.12, 0.44, cl.x)) * 0.62 * clastFade);
  col = mix(col, cobbleCol, floodPlain * 0.94);

  // 2) Active erosion on outer cutbank & thinned meander neck fin: raw freshly spalled red-ochre Wingate rock
  float rawErode = sat(m.outer * 0.7 + m.neckProx * 0.85) * steep;
  col = mix(col, col * vec3(1.12, 0.94, 0.86), rawErode * 0.45);

  // 3) Relict weathered upland slickrock & distant stratified Colorado-Plateau mesas (warm red-ochre mesa slopes, not washed-out white!)
  float flatTop = band(0.76, 0.94, N.y) * band(18.0, 32.0, aboveW);
  vec3 slick = mix(vec3(0.42, 0.23, 0.125), vec3(0.62, 0.42, 0.24), fbm(q * 0.095));
  vec3 flag = cells(q / 3.2);
  float crack = 1.0 - band(0.02, 0.14, flag.y);
  slick = mix(slick, vec3(0.20, 0.11, 0.068), crack * 0.48 * (1.0 - band(0.10, 0.85, footprint)));
  float scrubPatch = band(0.50, 0.76, fbm(q * 0.11 + 5.3));
  slick = mix(slick, vec3(0.14, 0.17, 0.085), scrubPatch * 0.48);
  col = mix(col, slick, flatTop * 0.76);
  // Warm iron-oxide strata tint on distant horizon mesas so they read as Colorado-Plateau redrock
  float farMesaSlope = band(270.0, 420.0, length(q - vec2(0.0, 85.0))) * (1.0 - band(0.78, 0.95, N.y));
  col = mix(col, mix(vec3(0.44, 0.21, 0.11), vec3(0.66, 0.43, 0.25), band(0.25, 0.75, bedWave)), farMesaSlope * 0.62);

  // Capillary wet darkened shoreline & damp silt-cobble fringe (irregular organic height, zero hard cutout edge!)
  float wetMargin = 1.0 - band(-0.10, 1.85 + 0.55 * fbm3(q * 0.32), aboveW);
  col *= mix(1.0, 0.44, wetMargin);

  // Fine sandstone cross-bedding grit
  float fine = (vnoise(q * 4.5 + p.y * 2.3) - 0.5) * (1.0 - band(0.04, 0.48, footprint));
  col *= 0.90 + 0.20 * fbm3(q * 0.42) + 0.18 * fine;
  return col;
}

// --- Sky & Desert Atmosphere ---
vec3 sky(vec3 v, vec3 sun, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.052, 0.18, 0.49);
  vec3 horizon = mix(vec3(0.66, 0.74, 0.82), vec3(0.96, 0.77, 0.55), pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.45));
  c += vec3(0.46, 0.28, 0.12) * pow(s, 6.5) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = R2 * q * vec2(0.65, 1.35) + vec2(18.0, 11.0);
  float drift = 0.08 * sin(TAU * phase);
  float cloud = 0.66 * fbm(q * 0.68 + vec2(drift, 0.0)) + 0.24 * fbm(q * 2.4 - vec2(0.0, drift)) + 0.10 * vnoise(q * 8.0);
  float vapor = band(0.46, 0.72, cloud) * band(0.015, 0.18, y);
  vec3 cDark = mix(vec3(0.56, 0.60, 0.68), vec3(0.84, 0.74, 0.66), pow(s, 2.5));
  vec3 cLit = vec3(1.24, 1.12, 0.94);
  c = mix(c, mix(cDark, cLit, band(0.46, 0.70, cloud) * (0.55 + 0.45 * pow(s, 2.0))), vapor * 0.78);
  c += vec3(0.55, 0.38, 0.18) * pow(s, 26.0) + vec3(2.8, 2.2, 1.5) * band(0.9996, 0.99995, s);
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
  float t = 0.55;
  for (int i = 0; i < 48; i++) {
    vec3 a = p + sun * t;
    if (a.y > 180.0) break;
    float h = mapRockFast(a);
    vis = min(vis, sat(0.5 + 8.5 * h / max(t, 0.5)));
    if (vis < 0.005) break;
    t += clamp(h * 0.78, 0.55 + t * 0.06, 26.0);
    if (t > 440.0) break;
  }
  return vis;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT)
vec3 calcRockNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapRockFast(p + k.xyy * eps) +
    k.yyx * mapRockFast(p + k.yyx * eps) +
    k.yxy * mapRockFast(p + k.yxy * eps) +
    k.xxx * mapRockFast(p + k.xxx * eps)
  );
}

// Dual-phase seamless 3.0s flow-advected river normal & fine current foam ribbons in curvilinear (s, d) space
void sampleRiverFlow(vec2 q, MeanderHit m, float phase, float footprint, out vec3 wn, out float foam) {
  float sArc = m.u * 95.0;
  float nLat = m.dSigned;
  float speed = mix(0.65, 1.50, sat(0.5 + 0.5 * m.outer));
  float p0 = fract(phase);
  float p1 = fract(phase + 0.5);
  float wBlend = 1.0 - abs(2.0 * p0 - 1.0);

  vec2 uv0 = vec2(sArc * 0.16 - p0 * 5.8 * speed, nLat * 0.38);
  vec2 uv1 = vec2(sArc * 0.16 - p1 * 5.8 * speed, nLat * 0.38 + 7.3);

  float r0 = fbm3(uv0 * 1.50) - 0.5;
  float r1 = fbm3(uv1 * 1.50) - 0.5;
  float rx0 = fbm3(uv0 * 1.50 + vec2(0.18, 0.0)) - 0.5;
  float rx1 = fbm3(uv1 * 1.50 + vec2(0.18, 0.0)) - 0.5;
  float rz0 = fbm3(uv0 * 1.50 + vec2(0.0, 0.18)) - 0.5;
  float rz1 = fbm3(uv1 * 1.50 + vec2(0.0, 0.18)) - 0.5;

  float gx = mix(rx1 - r1, rx0 - r0, wBlend);
  float gz = mix(rz1 - r1, rz0 - r0, wBlend);
  float wave = 0.028 * cos(sArc * 0.55 - TAU * phase * 2.0 + nLat * 0.45);
  float fade = 1.0 - band(0.08, 0.85, footprint);
  wn = normalize(vec3((gx * 1.65 + wave) * fade, 1.0, gz * 1.65 * fade));

  float st0 = fbm3(vec2(sArc * 0.095 - p0 * 4.4 * speed, nLat * 1.25));
  float st1 = fbm3(vec2(sArc * 0.095 - p1 * 4.4 * speed, nLat * 1.25 + 4.1));
  float streak = mix(st1, st0, wBlend);
  float outerShear = band(0.18, 0.88, sat(0.5 + 0.5 * m.outer)) * band(4.0, 13.5, m.dist);
  float floodFoam = step(0.5, uOpen) * 0.35;
  foam = band(0.58, 0.82, streak) * (0.16 + 0.58 * outerShear + floodFoam) * (1.0 - band(0.28, 1.45, footprint));
}

void main() {
  float phase = fract(uTime / 3.0);

  // Camera contract:
  // Hero: Elevated south-rim overlook framing sandstone rim slabs in foreground corners,
  // BOTH gleaming river limbs pinching the razor-narrow bedrock meander neck, the full asymmetric
  // horseshoe loop (terraced slip-off core & cobble scroll bars vs sheer outer cutbanks), and stratified mesas!
  vec3 EYE     = vec3(-14.0, 132.0, -54.0);
  vec3 LOOK    = vec3(  4.0,  46.0, 114.0);
  // Close: Elevated canyon-bench view framing the lowered meander neck saddle, overhanging 3D basal
  // undercut cutbank alcove, flowing river, and terraced inner alluvial floodplain with cobble scrolls & shrubs!
  vec3 CLOSE   = vec3(-62.0,  32.0,  26.0);
  vec3 CLOOK   = vec3( 14.0,  13.0,  26.0);
  // Reverse: Far north outer-rim overlook looking back over the horseshoe promontory and narrow neck
  vec3 REVERSE = vec3( 42.0, 142.0, 238.0);
  vec3 RLOOK   = vec3( -4.0,  42.0,  28.0);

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
  float fovScale = wantClose ? 0.56 : 0.64;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  // Lighting modes
  vec3 sunHero = normalize(vec3(-0.78, 0.42, -0.46));
  vec3 sun = sunHero;
  vec3 sunCol = vec3(2.40, 1.74, 1.14);
  vec3 skyAmb = vec3(0.24, 0.35, 0.52);

  if (uLightMode == 2 || (uLightMode == 0 && uLight == 2)) {
    sun = normalize(vec3(0.88, 0.18, -0.44));
    sunCol = vec3(2.58, 1.54, 0.88);
    skyAmb = vec3(0.20, 0.28, 0.44);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(0.18, 0.25, 0.95));
    sunCol = vec3(2.45, 1.65, 1.02);
    skyAmb = vec3(0.26, 0.36, 0.54);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(0.26, 0.92, -0.28));
    sunCol = vec3(1.88, 1.78, 1.58);
    skyAmb = vec3(0.28, 0.38, 0.54);
  }

  const float FAR = 1850.0;
  float t = 0.2, tPrev = 0.2;
  bool hit = false;
  bool hitWater = false;
  int maxSteps = uReference ? 480 : 320;
  float stepMul = uReference ? 0.50 : 0.72;

  float ceiling = 190.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  }

  MeanderHit mHit;
  for (int i = 0; i < 480; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 2.0 && rd.y > 0.02) {
      t = FAR + 1.0;
      break;
    }
    float dRock = mapRock(p, mHit);
    float wLevel = riverGrade(mHit.u);
    // Wider water plane envelope (dist < 26 m) ensures unbroken water-level continuity across shoaling inner coves!
    float dWater = (mHit.dist < 26.0) ? (p.y - wLevel) : 999.0;
    float dScene = min(dRock, dWater);
    float hitEps = max(0.018, t * (uReference ? 0.0004 : 0.0009));
    if (dScene <= hitEps) {
      hit = true;
      hitWater = (dWater < dRock);
      break;
    }
    tPrev = t;
    float localMul = mix(0.45, stepMul, band(30.0, 110.0, t));
    float minStep = max(0.025, t * (uReference ? 0.0006 : 0.0012));
    float maxStep = min(18.0, FAR * 0.011);
    t += clamp(dScene * localMul, minStep, maxStep);
  }

  if (hit) {
    float a = tPrev, b = t;
    for (int k = 0; k < 5; k++) {
      float mid = 0.5 * (a + b);
      vec3 pm = eye + mid * rd;
      float dR = mapRock(pm, mHit);
      float dW = (mHit.dist < 26.0) ? (pm.y - riverGrade(mHit.u)) : 999.0;
      if (min(dR, dW) > 0.0) a = mid;
      else b = mid;
    }
    t = b;
    vec3 pf = eye + t * rd;
    float dR = mapRock(pf, mHit);
    float dW = (mHit.dist < 26.0) ? (pf.y - riverGrade(mHit.u)) : 999.0;
    hitWater = (dW <= dR + 0.02);
  }

  VegHit vh;
  traceVegetation(eye, rd, hit ? t : FAR, vh);
  bool hitVeg = (vh.species >= 0.0 && vh.t < (hit ? t : FAR));

  vec3 color = sky(rd, sun, phase);

  if (hitVeg) {
    vec3 p = eye + vh.t * rd;
    float vis = calcShadow(p + vec3(0.0, 0.35, 0.0), sun);
    float nd = sat(dot(vh.N, sun));
    float backLit = pow(sat(dot(rd, sun)), 3.0) * 0.45 * vis;
    vec3 lit = vh.albedo * (skyAmb * (0.55 + 0.45 * vh.N.y) + sunCol * (nd * vis + backLit));
    float haze = 1.0 - exp(-vh.t / 1550.0);
    color = mix(lit, sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90, haze);

    if (uDebug == 1) {
      color = mix(vec3(0.55, 0.72, 0.22), vec3(0.10, 0.88, 0.52), vh.species) * (0.5 + 0.5 * nd);
    } else if (uDebug == 2) {
      color = vec3(0.18, 0.92, 0.32) * (0.55 + 0.45 * vh.age);
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.001, t / uResolution.y);
    float wLevel = riverGrade(mHit.u);
    float bedH = terrainHeightEx(p.xz, wLevel - 0.5, false, mHit);
    float waterDepth = max(0.0, wLevel - bedH);

    if (hitWater && waterDepth > 0.01) {
      vec3 wn;
      float foam;
      sampleRiverFlow(p.xz, mHit, phase, footprint, wn, foam);
      float vis = calcShadow(p + vec3(0.0, 0.25, 0.0), sun);
      vec3 refl = reflect(rd, wn);
      vec3 reflected = sky(refl, sun, phase);

      float rt = 1.2;
      for (int ri = 0; ri < 36; ri++) {
        vec3 rp = p + refl * rt;
        if (rp.y > 145.0) break;
        MeanderHit rm;
        float dr = mapRock(rp, rm);
        if (dr < 0.25) {
          vec3 rn = calcRockNormal(rp, 0.65);
          vec3 rAlb = rockMaterial(rp, rn, rm, footprint * 3.0);
          reflected = rAlb * (skyAmb * (0.45 + 0.55 * rn.y) + sunCol * max(0.0, dot(rn, sun)) * 0.85);
          break;
        }
        rt += clamp(dr * 0.85, 0.8, 16.0);
        if (rt > 260.0) break;
      }

      float fres = 0.03 + 0.88 * pow(1.0 - sat(dot(-rd, wn)), 5.0);
      // Wavelength-dependent Beer-Lambert shallow-water attenuation revealing submerged cobble/sand toe shelf!
      vec3 baseWater = mix(vec3(0.034, 0.162, 0.158), vec3(0.24, 0.145, 0.085), step(0.5, uOpen));
      vec3 bedP = vec3(p.x, bedH, p.z);
      vec3 bedAlb = rockMaterial(bedP, vec3(0.0, 1.0, 0.0), mHit, footprint);
      // Subtle refracted underwater sun caustics on shallow cobbles (< 1.5 m depth)
      float caust = 0.85 + 0.25 * vnoise(p.xz * 2.2 + wn.xz * 4.0) * (1.0 - band(0.3, 1.8, waterDepth));
      vec3 shallowBed = bedAlb * (skyAmb * 0.80 + sunCol * 0.62 * vis * caust);
      vec3 transCol = exp(-waterDepth * mix(vec3(1.45, 0.58, 0.50), vec3(2.4, 2.1, 1.9), step(0.5, uOpen)));
      vec3 deepCol = baseWater * (skyAmb * 1.25 + sunCol * (0.30 + 0.55 * vis));
      vec3 waterBody = shallowBed * transCol + deepCol * (1.0 - transCol);
      float spec = pow(max(dot(refl, sun), 0.0), 340.0) * vis * 1.55;
      // Fresnel fades smoothly to damp rock specular at ultra-shallow zero-depth edge (eliminating hard water cutout!)
      float edgeSoft = band(0.0, 0.35, waterDepth);
      color = mix(waterBody, reflected * (0.68 + 0.32 * vis), fres * (0.35 + 0.65 * edgeSoft)) + sunCol * spec * edgeSoft;
      vec3 foamCol = vec3(0.88, 0.86, 0.80) * (skyAmb * 0.9 + sunCol * (0.35 + 0.65 * vis));
      // Keep foam strictly inside turbulent mid-channel/outer-bend shear (never a bright shoreline outline!)
      color = mix(color, foamCol, sat(foam * 0.38 * band(0.18, 0.75, waterDepth)));
      color = mix(shallowBed, color, band(0.0, 0.18, waterDepth));

      if (uDebug == 1) {
        float sFlow = mHit.u * 4.5 - fract(phase) * 2.0;
        float chevron = band(0.72, 0.92, cos((sFlow - abs(mHit.dSigned) * 0.18) * PI));
        float progress = sat((mHit.u + 3.6) / 7.2);
        vec3 flowCol = mix(vec3(0.05, 0.45, 0.95), vec3(0.05, 0.95, 0.65), progress);
        color = mix(flowCol, vec3(1.0, 0.98, 0.75), chevron * 0.75);
      } else if (uDebug == 2) {
        float cl = 1.0 - band(0.4, 1.8, mHit.dist);
        color = mix(vec3(0.06, 0.32, 0.72) * (0.4 + 0.6 * sat(waterDepth / 3.2)), vec3(1.0, 1.0, 1.0), cl);
      }
    } else {
      float eps = max(0.08, footprint * 0.85);
      vec3 N = calcRockNormal(p, eps);
      vec3 albedo = rockMaterial(p, N, mHit, footprint);

      float fade = 1.0 - band(0.06, 0.58, footprint);
      if (fade > 0.01) {
        vec2 b = p.xz * 0.48 + vec2(p.y * 0.34, 0.0);
        vec3 bump = vec3(vnoise(b + vec2(0.15, 0.0)) - vnoise(b - vec2(0.15, 0.0)),
                         0.0,
                         vnoise(b + vec2(0.0, 0.15)) - vnoise(b - vec2(0.0, 0.15)));
        N = normalize(N + fade * 0.30 * bump);
      }

      float vis = calcShadow(p + N * 0.35, sun);
      float nd = max(dot(N, sun), 0.0);
      float gorgeBounce = (1.0 - band(0.0, 52.0, p.y - wLevel)) * (0.35 + 0.65 * (1.0 - abs(N.y)));
      vec3 bounceCol = vec3(0.36, 0.16, 0.072) * gorgeBounce * 0.52;
      float ao = sat(0.45 + 0.55 * N.y) * (1.0 - 0.36 * band(0.05, -0.35, N.y));
      vec3 illum = skyAmb * ao + bounceCol + sunCol * nd * vis;
      color = albedo * illum;

      float wet = 1.0 - band(0.0, 1.5, p.y - wLevel);
      vec3 hv = normalize(sun - rd);
      color += sunCol * pow(max(dot(N, hv), 0.0), 48.0) * (0.04 + 0.38 * wet) * vis;

      if (uDebug == 1) {
        float shade = 0.45 + 0.55 * max(dot(N, sun), 0.0);
        vec3 outerC = vec3(0.95, 0.22, 0.10);
        vec3 innerC = vec3(0.10, 0.72, 0.82);
        vec3 neutC  = vec3(0.42, 0.42, 0.44);
        vec3 mech = mHit.outer > 0.0 ? mix(neutC, outerC, sat(mHit.outer))
                                     : mix(neutC, innerC, sat(-mHit.outer));
        mech = mix(mech, vec3(1.0, 0.84, 0.12), sat(mHit.neckProx * 1.35));
        float isOverhang = band(0.02, -0.22, N.y);
        mech = mix(mech, vec3(1.0, 0.15, 0.85), isOverhang);
        color = mech * shade;
      } else if (uDebug == 2) {
        float elevLine = 1.0 - band(0.0, 0.22, abs(fract(p.y / 5.0) - 0.5) * 5.0);
        float distLine = 1.0 - band(0.0, 0.45, abs(fract(mHit.dist / 15.0) - 0.5) * 15.0);
        vec3 normCol = N * 0.5 + 0.5;
        color = mix(normCol * 0.78, vec3(0.05, 0.05, 0.06), elevLine * 0.65);
        color = mix(color, vec3(1.0, 0.88, 0.25), distLine * 0.62);
      }
    }

    if (uDebug == 0) {
      float haze = 1.0 - exp(-t / 1700.0);
      vec3 fogCol = mix(sky(vec3(rd.x, 0.04, rd.z), sun, phase) * 0.90,
                        vec3(0.76, 0.66, 0.56), 0.26);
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
