#version 300 es
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Voronoi exact border distance & polynomial smooth min/max adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Desert pavement (reg / gibber plain) cut by an incised episodic wadi:
// interlocked glossy manganese-iron varnished angular clast armor over pale vesicular silt,
// steep stratified alluvial cutbanks, stepped inset banks with sparse rooted wash scrub,
// and bright unvarnished rounded fluvial fresh bar gravels inside the ephemeral channel.
// Implements an explicit dual-tier multi-scale clast representation:
//   - Near tier (t < R_near): deterministic 3D individual clasts (procedural analog of
//     spatial instancing) — interlocking angular polyhedra on the varnished pavement and
//     overlapping rounded cobbles on the wadi gravel bars — with real ray intersection,
//     individual facet normals and micro-shadows.
//   - Far tier (t > R_near): area-matched statistical aggregate relief & effective BRDF proxy
//     preventing far-field aliasing while matching mean elevation, coverage and specular envelope.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = default; > 0.5 = near/far tier boundary & incised cutbank overlay
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up on varnished clast armor & cutbank rim
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default sun, 1 = High daylight, 2 = Low grazing sun
uniform int uDebug;       // 0 = Beauty, 1 = Varnish vs fresh gravel & channel zones, 2 = Near-clast vs far-aggregate tiers
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // extends near individual-clast range & tightens raymarch traversal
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

float hash3(vec3 p) {
  p = fract(p * 0.1031);
  p += dot(p, p.yzx + 33.33);
  return fract((p.x + p.y) * p.z);
}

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

float vnoise3(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  vec3 u = f * f * (3.0 - 2.0 * f);
  float n000 = hash3(i + vec3(0, 0, 0));
  float n100 = hash3(i + vec3(1, 0, 0));
  float n010 = hash3(i + vec3(0, 1, 0));
  float n110 = hash3(i + vec3(1, 1, 0));
  float n001 = hash3(i + vec3(0, 0, 1));
  float n101 = hash3(i + vec3(1, 0, 1));
  float n011 = hash3(i + vec3(0, 1, 1));
  float n111 = hash3(i + vec3(1, 1, 1));
  float nx00 = mix(n000, n100, u.x);
  float nx10 = mix(n010, n110, u.x);
  float nx01 = mix(n001, n101, u.x);
  float nx11 = mix(n011, n111, u.x);
  return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float v0 = vnoise(p);
  float v1 = vnoise(ROT * p * 2.04 + vec2(11.4, -5.2));
  float v2 = vnoise(p * 4.11 - vec2(6.3, 9.7));
  return 0.56 * v0 + 0.29 * v1 + 0.15 * v2;
}

float ridge2(vec2 p) {
  float s = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.004);
}

// World scale constants
const float FAR   = 2200.0;
const float SLOPE = 2.2;
const float HAZE  = 1450.0;

// Sinuous episodic wadi centerline x(z) winding from foreground into the distant alluvial bajada
float wadiCenterX(float z) {
  return 7.5 + 10.5 * sin(z * 0.028 + 0.25) + 3.6 * sin(z * 0.071 - 1.2) + 0.055 * z;
}

float wadiHalfWidth(float z) {
  return 8.8 + 2.4 * sin(z * 0.044 + 0.8) + 1.2 * sin(z * 0.095 - 0.6);
}

// Geomorphic landform classification at world XZ
struct WadiZones {
  float signedOff;
  float normDist;
  float pavementMask; // 1 on upper interlocked varnished desert pavement terrace
  float cutbankMask;  // 1 on steep incised stratified alluvial cutbank walls
  float insetMask;    // 1 on stepped inset flood bench inside the wadi
  float barMask;      // 1 on longitudinal unvarnished fresh gravel bars
  float thalwegMask;  // 1 in the lowest active braided sandy thalweg threads
  float fanMount;     // 0..1 transition into far alluvial bajada & desert mountain range
};

// Organic sinuous mountain-front Z coordinate (eliminates any straight horizontal bajada shadow bar!)
float mountainFrontZ(vec2 p) {
  return 320.0 + 75.0 * sin(p.x * 0.0075 + 0.5) + 58.0 * (fbm3(p * 0.0038 + vec2(2.1, -1.4)) - 0.5);
}

WadiZones queryWadiZones(vec2 p) {
  WadiZones z;
  float cx = wadiCenterX(p.y);
  float hw = wadiHalfWidth(p.y);
  // Natural scalloped bank irregularity & episodic slump embayments along the incised cutbank
  float bankJitter = 1.65 * (fbm3(p * 0.064 + vec2(2.3, -4.1)) - 0.5)
                   + 0.58 * (vnoise(p * 0.22 + vec2(-1.4, 3.2)) - 0.5);
  z.signedOff = p.x - cx + bankJitter;
  float dAbs = abs(z.signedOff);
  z.normDist = dAbs / hw;

  // Fade incised wadi cleanly into broad alluvial bajada fan along the sinuous mountain front
  float frontZ = mountainFrontZ(p);
  float wadiFade = 1.0 - smoothstep(frontZ - 140.0, frontZ - 20.0, p.y);
  z.fanMount = smoothstep(frontZ - 55.0, frontZ + 185.0, p.y);

  // Upper varnished desert pavement terrace terminates cleanly RIGHT AT THE SHARP INCISED RIM (normDist >= 1.00)
  // — zero dark pavement clasts draping down the bright stratified alluvial cutbank wall!
  z.pavementMask = mix(1.0, smoothstep(0.995, 1.045, z.normDist), wadiFade) * (1.0 - z.fanMount);

  // Crisp steep incised stratified alluvial cutbank wall strictly below the sharp pavement rim
  z.cutbankMask = smoothstep(0.82, 0.90, z.normDist) * (1.0 - smoothstep(0.995, 1.045, z.normDist)) * wadiFade;

  // Asymmetric stepped inset flood bench (wider on inner point-bar sides of meanders)
  float meanderBias = sin(p.y * 0.028 + 0.25);
  float insetSide = smoothstep(-0.35, 0.65, sign(z.signedOff) * meanderBias);
  float insetInner = mix(0.68, 0.52, insetSide);
  z.insetMask = smoothstep(insetInner - 0.08, insetInner + 0.08, z.normDist)
              * (1.0 - smoothstep(0.82, 0.90, z.normDist)) * wadiFade;

  // Active braided channel floor: longitudinal mid-channel fresh gravel bars + braided sandy thalweg
  float inFloor = (1.0 - smoothstep(insetInner - 0.08, insetInner + 0.06, z.normDist)) * wadiFade;
  float barWave = sin((z.signedOff / hw) * 4.4 + 1.9 * sin(p.y * 0.052 + 0.6)
                      + 1.6 * fbm3(vec2(z.signedOff * 0.16, p.y * 0.032)));
  float barLong = 0.5 + 0.5 * barWave;
  float braid2 = 0.5 + 0.5 * sin((z.signedOff / hw) * 9.0 - p.y * 0.11 + 2.2 * vnoise(vec2(z.signedOff * 0.24, p.y * 0.055)));
  float barField = 0.68 * barLong + 0.32 * braid2;

  z.barMask = inFloor * smoothstep(0.42, 0.68, barField);
  z.thalwegMask = inFloor * (1.0 - smoothstep(0.36, 0.62, barField));
  return z;
}

// Macro terrain elevation (metres, +Y up): gently sloping alluvial terrace + incised wadi + far desert mountains
float heightMacro(vec2 p) {
  WadiZones z = queryWadiZones(p);
  float frontZ = mountainFrontZ(p);
  float wadiFade = 1.0 - smoothstep(frontZ - 140.0, frontZ - 20.0, p.y);

  // Bounded gentle alluvial fan slope (stays strictly below ceiling even at FAR = 2200 m!)
  float fanSlope = 0.011 * min(max(p.y, -80.0), 420.0);
  float terraceUndul = 0.42 * fbm3(p * 0.015 + vec2(3.2, -1.8)) + 0.15 * fbm3(p * 0.052);
  float baseTerrace = 2.6 + fanSlope + terraceUndul;

  // Incised wadi cross-section: crisp cutbank drop -> inset flood terrace -> active braided channel
  float meanderBias = sin(p.y * 0.028 + 0.25);
  float insetSide = smoothstep(-0.35, 0.65, sign(z.signedOff) * meanderBias);
  float insetInner = mix(0.68, 0.52, insetSide);

  // Sharp incised arroyo cutbank drop (normDist 0.89..1.005) separating flat armored pavement from inset wadi!
  float upperDrop = 1.46 * (1.0 - smoothstep(0.89, 1.005, z.normDist));
  float innerDrop = 0.88 * (1.0 - smoothstep(insetInner - 0.08, insetInner + 0.08, z.normDist));
  // Stratified alluvial cutbank ledges & slumped gravel talus cones at bank toe
  float bankRough = (0.18 * (fbm3(vec2(p.y * 0.18, z.signedOff * 0.42)) - 0.5)
                   + 0.08 * sin(z.normDist * 22.0 + 3.0 * fbm3(p * 0.14))) * z.cutbankMask;

  float barLift = 0.36 * z.barMask + 0.09 * sin(p.y * 0.20 + z.signedOff * 0.45) * z.barMask;
  float thalwegScour = -0.10 * z.thalwegMask;

  float wadiH = baseTerrace - (upperDrop + innerDrop) * wadiFade + bankRough + barLift + thalwegScour;

  // Distant Mojave / Death Valley fault-block desert mountain range with organic sinuous bajada fans
  float mMask = smoothstep(frontZ, frontZ + 420.0, p.y);
  float bajada = smoothstep(frontZ - 90.0, frontZ + 170.0, p.y) * 16.0 * (0.65 + 0.35 * fbm3(p * 0.0068));
  float mountains = bajada;
  if (mMask > 0.0001) {
    float r1 = pow(sat(ridge2(p * 0.0020 + vec2(1.7, -2.3))), 1.45) * 146.0;
    float r2 = pow(sat(ridge2(p * 0.0052 - vec2(4.2, 3.1))), 1.50) * 52.0;
    float r3 = pow(sat(ridge2(p * 0.0125 + vec2(-2.1, 6.4))), 1.40) * 18.0;
    float pass = 0.52 + 0.48 * smoothstep(45.0, 220.0, abs(p.x - 42.0));
    mountains += mMask * (r1 + r2 + r3) * pass;
  }

  return wadiH + mountains;
}

// =========================================================================================
// TIER 1: NEAR INDIVIDUAL 3D CLASTS (Procedural analog of spatial rock instancing)
// Two geologically distinct clast morphologies:
//   1) evalPavementClasts: tightly interlocked angular flat-topped Voronoi jigsaw clasts
//      over pale vesicular Av silt mortar (desert pavement / reg armor).
//   2) evalBarCobbles: multi-scale overlapping sub-rounded river-tumbled cobbles & pebbles
//      embedded in coarse bright sand (fresh unvarnished wadi gravel bars).
// =========================================================================================
struct ClastSample {
  float height;      // vertical height above local bed (m)
  float coverage;    // 0 in silt/sand matrix, 1 on solid rock clast
  float edgeDist;    // distance to clast boundary
  float seed;        // deterministic per-clast ID (0..1)
  vec2 facetTilt;    // individual clast facet normal tilt
};

ClastSample evalPavementClasts(vec2 p, float cellSize, float maxH) {
  // Subtle domain warp breaks straight Voronoi edges into authentic fractured angular clast shapes
  vec2 pw = p + (0.14 * cellSize) * vec2(vnoise(p / cellSize * 1.4) - 0.5,
                                         vnoise(p / cellSize * 1.4 + vec2(7.3, -4.1)) - 0.5);
  vec2 q = pw / cellSize;
  vec2 n = floor(q);
  vec2 f = q - n;

  vec2 mr = vec2(0.0);
  vec2 bestId = vec2(0.0);
  float md = 8.0;
  float seed = 0.0;

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = n + g;
      vec2 o = 0.14 + 0.72 * hash2(cid + vec2(3.7, -5.1));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) {
        md = d;
        mr = r;
        bestId = cid;
        seed = hash(cid + vec2(11.3, 4.9));
      }
    }
  }

  float me = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = n + g;
      vec2 o = 0.14 + 0.72 * hash2(cid + vec2(3.7, -5.1));
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        me = min(me, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }

  vec2 tiltRnd = hash2(bestId + vec2(-19.4, 8.2)) - 0.5;
  float hRnd = 0.54 + 0.46 * hash(bestId + vec2(23.1, -13.7));
  float present = step(0.05, hash(bestId + vec2(5.5, 17.3))); // ~95% tightly interlocked mosaic

  // Tight angular desert-pavement jigsaw armor: narrow dusty vesicular Av silt mortar (gap ~0.030)
  float cov = smoothstep(0.028, 0.056, me) * present;
  float shoulder = smoothstep(0.028, 0.145, me);
  vec2 localPos = -mr;
  float facetPlane = dot(localPos, tiltRnd) * 0.26;
  float dome = max(0.0, 1.0 - md * 0.85);
  float h = present * maxH * hRnd * shoulder * (0.74 + 0.26 * dome + facetPlane);

  ClastSample cs;
  cs.height = max(0.0, h);
  cs.coverage = cov;
  cs.edgeDist = me;
  cs.seed = seed;
  cs.facetTilt = tiltRnd * (cov * 0.75);
  return cs;
}

// Sub-rounded fluvial cobble layer for fresh unvarnished wadi gravel bars (NOT flat polygonal pavement tiles!)
ClastSample evalBarCobbles(vec2 p, float cellSize, float maxH) {
  vec2 q = p / cellSize;
  vec2 n = floor(q);
  vec2 f = q - n;

  float bestH = 0.0;
  float bestCov = 0.0;
  float bestEdge = 0.5;
  float bestSeed = 0.5;
  vec2 bestTilt = vec2(0.0);

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = n + g;
      float s0 = hash(cid + vec2(7.1, -3.9));
      if (s0 < 0.16) continue; // loose fluvial scatter with sandy pockets
      vec2 o = 0.18 + 0.64 * hash2(cid + vec2(12.4, 8.3));
      vec2 d = (f - (g + o));
      // Elliptical stream-imbricated rounded river cobble footprint
      float ang = hash(cid + vec2(-5.2, 14.1)) * TAU;
      float ca = cos(ang), sa = sin(ang);
      vec2 dl = mat2(ca, -sa, sa, ca) * d;
      float rx = 0.28 + 0.18 * hash(cid + vec2(2.1, 19.3));
      float ry = rx * (0.62 + 0.34 * hash(cid + vec2(-9.3, 4.7)));
      vec2 dn = dl / vec2(rx, ry);
      float r2 = dot(dn, dn);
      if (r2 < 1.0) {
        float dome = sqrt(max(0.0, 1.0 - r2));
        float h = maxH * (0.52 + 0.48 * s0) * dome;
        if (h > bestH) {
          bestH = h;
          bestCov = smoothstep(1.0, 0.76, r2);
          bestEdge = 1.0 - sqrt(r2);
          bestSeed = s0;
          // Outward curved cobble surface slope
          vec2 gradL = dn / max(dome * vec2(rx, ry), vec2(0.25));
          bestTilt = clamp(mat2(ca, sa, -sa, ca) * gradL * 0.28, vec2(-0.6), vec2(0.6));
        }
      }
    }
  }

  ClastSample cs;
  cs.height = bestH;
  cs.coverage = bestCov;
  cs.edgeDist = bestEdge;
  cs.seed = bestSeed;
  cs.facetTilt = bestTilt;
  return cs;
}

// =========================================================================================
// DUAL-TIER DISPLACEMENT: seamless handoff from Near Individual 3D Clasts -> Far Aggregate
// Matches mean clast height across [0.62*R_near, R_near] so zero vertical step at handoff!
// =========================================================================================
float nearClastRange() {
  return uReference ? 34.0 : 25.0;
}

float heightCombined(vec2 p, float dist, float rNear) {
  float hMacro = heightMacro(p);
  WadiZones z = queryWadiZones(p);

  // Mean clast height matched identically by both near discrete clasts and far aggregate relief
  float pavMeanH = 0.022;
  float barMeanH = 0.034;
  float aggOffset = pavMeanH * z.pavementMask + barMeanH * z.barMask + 0.016 * z.insetMask;

  if (dist >= rNear) {
    return hMacro + aggOffset;
  }

  float nearW = 1.0 - smoothstep(rNear * 0.48, rNear, dist);
  float clastH = aggOffset;

  if (z.pavementMask > 0.02 || z.barMask > 0.02 || z.insetMask > 0.02) {
    float hPav = 0.0;
    if (z.pavementMask > 0.02) {
      // Tightly embedded, flush-seated desert pavement clasts (maxH = 0.034 m — authentic gibber armor, not chunky bricks!)
      ClastSample c1 = evalPavementClasts(p, 0.22, 0.034);
      float fineH = 0.0;
      if (dist < rNear * 0.58) {
        ClastSample c2 = evalPavementClasts(p + vec2(3.1, -1.7), 0.10, 0.016);
        fineH = c2.height * (1.0 - c1.coverage * 0.72);
      }
      hPav = max(c1.height, fineH);
    }
    float hBar = 0.0;
    if (z.barMask > 0.02 || z.insetMask > 0.02) {
      ClastSample b1 = evalBarCobbles(p + vec2(-5.4, 2.9), 0.30, 0.082);
      float fineB = 0.0;
      if (dist < rNear * 0.62) {
        ClastSample b2 = evalBarCobbles(p + vec2(7.3, -4.2), 0.14, 0.036);
        fineB = b2.height;
      }
      hBar = max(b1.height, fineB);
    }
    float discH = hPav * z.pavementMask + hBar * (z.barMask + 0.45 * z.insetMask);
    clastH = mix(aggOffset, discH, nearW);
  }
  return hMacro + clastH;
}

// Sparse xerophytic desert wash scrub rooted strictly on wadi INSET BANKS & BAR MARGINS
struct WashScrubHit {
  bool hit;
  float t;
  vec3 pos;
  vec3 normal;
  vec3 albedo;
  float species;
};

WashScrubHit traceWashScrub(vec3 ro, vec3 rd, float tMax, float animAngle) {
  WashScrubHit best;
  best.hit = false;
  best.t = min(tMax, 120.0);
  best.species = 0.0;

  if (ro.y > 28.0 && rd.y > -0.05) return best;

  const float CELL = 4.2;
  vec2 p0 = ro.xz;
  vec2 d2 = rd.xz;
  if (length(d2) < 1e-4) return best;
  vec2 invD = 1.0 / max(abs(d2), vec2(1e-5));
  vec2 stepSign = sign(d2);
  vec2 cell = floor(p0 / CELL);
  vec2 nextB = ((cell + max(stepSign, 0.0)) * CELL - p0) / (d2 + vec2(1e-7) * (1.0 - abs(stepSign)));
  vec2 tDelta = CELL * invD;

  float tCurr = 0.0;
  for (int iter = 0; iter < 30; iter++) {
    if (tCurr > best.t) break;

    float h0 = hash(cell + vec2(9.1, -6.4));
    if (h0 > 0.34) {
      vec2 jitter = 0.16 + 0.68 * hash2(cell + vec2(4.3, 11.2));
      vec2 rootXZ = (cell + jitter) * CELL;
      WadiZones z = queryWadiZones(rootXZ);
      // Strictly root on inset flood banks & sheltered gravel-bar edges; NEVER on varnished pavement or scoured thalweg!
      float suit = max(z.insetMask * 1.0, z.barMask * smoothstep(0.38, 0.72, z.normDist) * 0.58)
                 * (1.0 - z.pavementMask) * (1.0 - z.thalwegMask) * (1.0 - z.fanMount);
      if (suit > 0.32 && hash(cell + vec2(21.7, 3.3)) < suit * 0.85) {
        float rootY = heightMacro(rootXZ);
        float ageSeed = hash(cell + vec2(37.4, -14.1));
        float species = step(0.42, hash(cell + vec2(-12.3, 19.8)));

        float radXZ = mix(0.34 + 0.38 * ageSeed, 0.62 + 0.82 * ageSeed, species);
        float radY  = mix(0.30 + 0.30 * ageSeed, 0.56 + 0.72 * ageSeed, species);
        vec2 sway = vec2(cos(animAngle + h0 * TAU), sin(animAngle + h0 * TAU)) * (0.048 * radY);
        vec3 ctr = vec3(rootXZ.x + sway.x * 0.45, rootY + radY * 0.56, rootXZ.y + sway.y * 0.45);
        vec3 invR = 1.0 / vec3(radXZ, radY, radXZ);

        vec3 oc = (ro - ctr) * invR;
        vec3 rds = rd * invR;
        float a = dot(rds, rds);
        float b = dot(oc, rds);
        float c = dot(oc, oc) - 1.0;
        float disc = b * b - a * c;
        if (disc > 0.0) {
          float sqd = sqrt(disc);
          float t0 = max(0.05, (-b - sqd) / a);
          float t1 = min(best.t, (-b + sqd) / a);
          if (t0 < t1) {
            float dt = (t1 - t0) / 8.0;
            for (int k = 0; k < 8; k++) {
              float ts = t0 + (float(k) + 0.5) * dt;
              vec3 ps = ro + rd * ts;
              if (ps.y < rootY - 0.02) break;
              vec3 loc = (ps - ctr) * invR;
              float r2 = dot(loc, loc);
              float angS = atan(loc.z, loc.x);
              float stems = 0.5 + 0.5 * sin(angS * (species > 0.5 ? 6.0 : 12.0) + h0 * 19.0 + loc.y * 4.5);
              float twigs = vnoise3(ps * (species > 0.5 ? 7.0 : 12.0) + vec3(h0 * 11.0));
              float fineLeaf = vnoise3(ps * 19.0 - vec3(h0 * 7.0));
              float dens = 0.60 * twigs + 0.40 * fineLeaf + 0.24 * stems;
              float thresh = mix(0.64, 0.71, species) + 0.36 * r2;
              if (dens > thresh) {
                best.hit = true;
                best.t = ts;
                best.pos = ps;
                best.normal = normalize(loc * invR + 0.52 * vec3(vnoise3(ps * 11.0) - 0.5, 0.35, vnoise3(ps * 11.0 + 4.2) - 0.5));
                vec3 grassCol = mix(vec3(0.46, 0.37, 0.19), vec3(0.32, 0.27, 0.16), ageSeed);
                vec3 scrubCol = mix(vec3(0.22, 0.27, 0.16), vec3(0.31, 0.32, 0.22), ageSeed);
                float hFrac = sat((ps.y - rootY) / max(radY * 1.4, 0.1));
                best.albedo = mix(vec3(0.16, 0.13, 0.10), mix(grassCol, scrubCol, species), smoothstep(0.12, 0.52, hFrac));
                best.species = species;
                break;
              }
            }
          }
        }
      }
    }

    if (nextB.x < nextB.y) {
      tCurr = nextB.x;
      nextB.x += tDelta.x;
      cell.x += stepSign.x;
    } else {
      tCurr = nextB.y;
      nextB.y += tDelta.y;
      cell.y += stepSign.y;
    }
  }
  return best;
}

// Mojave / Atacama crisp cobalt arid sky with warm dust horizon & drifting cirrus (3.0s seamless loop)
vec3 skyColor(vec3 v, vec3 sun, float animAngle, bool neutral, float sunDiskScale) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith = vec3(0.050, 0.175, 0.46);
  vec3 midSky = vec3(0.26, 0.47, 0.73);
  vec3 horizon = mix(vec3(0.85, 0.74, 0.58), vec3(0.98, 0.76, 0.48), pow(s, 3.0));
  vec3 c = mix(horizon, midSky, pow(sat(y), 0.42));
  c = mix(c, zenith, pow(sat(y), 0.90));

  c += vec3(0.52, 0.32, 0.13) * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.072);
  q = ROT * q * vec2(0.55, 1.44) + vec2(18.0, -9.0);
  vec2 drift = vec2(0.18 * cos(animAngle), 0.18 * sin(animAngle));
  float w1 = fbm3(q * 0.60 + drift);
  float w2 = fbm3(q * 1.82 - drift * 1.4 + vec2(4.2, -3.5));
  float cloud = band(0.51, 0.76, 0.66 * w1 + 0.34 * w2) * band(0.02, 0.20, y) * (1.0 - band(0.56, 0.94, y));
  vec3 cCol = mix(vec3(0.84, 0.80, 0.75), vec3(1.18, 1.00, 0.80), 0.45 + 0.55 * pow(s, 2.0));
  c = mix(c, cCol, cloud * (neutral ? 0.22 : 0.48));

  float aureole = pow(s, 28.0) * 0.38 * sunDiskScale;
  float disc = band(0.9995, 0.99993, s) * 1.35 * sunDiskScale;
  c += vec3(0.95, 0.68, 0.38) * aureole + vec3(1.80, 1.42, 1.00) * disc;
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

void main() {
  float phase = fract(uTime / 3.0);
  float animAngle = TAU * phase;

  int camMode = (uView != 0) ? uView : ((uCamMode == 1) ? 1 : 0);
  int lightMode = (uLightMode != 0) ? uLightMode : ((uLight == 2) ? 2 : (uLight == 1 ? 4 : 0));
  bool neutral = (lightMode == 1);

  float rNear = nearClastRange();

  // World-space camera presets (metres, +Y up):
  // Hero: standing ON TOP OF the left desert pavement terrace (~4 m back from the incised rim),
  // showing a rich foreground expanse of dark glossy interlocked varnished clasts (Tier 1 individual 3D clasts!)
  // dropping sharply over the stratified cutbank into bright unvarnished rounded bar gravels,
  // stepped inset wash scrub, opposite dark pavement terrace, and craggy distant Mojave mountains!
  vec2 heroPos = vec2(-8.2, -16.0);
  vec3 eye = vec3(heroPos.x, heightMacro(heroPos) + 2.65, heroPos.y);
  vec3 look = vec3(11.0, heightMacro(vec2(11.0, 26.0)) + 1.4, 26.0);

  if (camMode == 1) {
    // Close/Macro: low oblique close-up squarely on the dark interlocked varnished clast armor rim,
    // looking across individual glossy dark clasts & vesicular silt mortar right over the cutbank edge into bright wadi gravels!
    vec2 cp = vec2(-6.8, -8.0);
    eye = vec3(cp.x, heightMacro(cp) + 1.05, cp.y);
    look = vec3(3.2, heightMacro(vec2(3.2, 4.0)) + 0.15, 4.0);
  } else if (camMode == 2) {
    // Reverse: elevated right-bank vista looking back downstream along the incised wadi meanders & dark varnished plain
    vec2 rp = vec2(27.0, 58.0);
    eye = vec3(rp.x, heightMacro(rp) + 5.6, rp.y);
    look = vec3(6.5, heightMacro(vec2(6.5, 4.0)) + 0.6, 4.0);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y = max(eye.y, heightMacro(eye.xz) + 0.75);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(fwd + 0.56 * (uv.x * right + uv.y * up));

  vec3 sun;
  if (lightMode == 1) {
    sun = normalize(vec3(-0.82, 0.36, 0.44));
  } else if (lightMode == 2) {
    // Ultra-low grazing golden sun raking right across varnished clast facets & incised cutbanks
    sun = normalize(vec3(-0.94, 0.16, 0.30));
  } else if (lightMode == 3) {
    // Backlit rim sun over the distant desert range making glossy varnished pavement clasts glint!
    sun = normalize(vec3(0.24, 0.22, 0.94));
  } else if (lightMode == 4) {
    // uLight == 1 alternate high desert sun
    sun = normalize(vec3(0.34, 0.89, -0.30));
  } else {
    // Hero late-afternoon cross-back raking light carving cutbank shadows & glossy clast varnish speculars!
    sun = normalize(vec3(-0.76, 0.28, 0.58));
  }

  // Primary ray-terrain intersection (guaranteed convergence to FAR = 2200 m with zero horizon gap!)
  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 265.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 1300 : 760;
  float stepMul = uReference ? 0.46 : 0.86;
  for (int i = 0; i < 1300; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.5 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float h = heightCombined(p.xz, t, rNear);
    gap = p.y - h;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    // Tight stepping in Tier 1 (t < rNear) for crisp 3D individual clasts; progressive far step so FAR is always reached cleanly!
    float minS = (t < rNear) ? max(0.005, t * (uReference ? 0.0007 : 0.0014))
                             : max(0.025, t * (uReference ? 0.0022 : 0.0045));
    float slopeBound = (t < rNear) ? (SLOPE * 1.45) : (t > 240.0 ? 1.45 : SLOPE);
    float bound = gap / (0.18 + max(0.0, -v.y) + (uReference ? slopeBound * 1.30 : slopeBound) * length(v.xz));
    t += max(minS, min(bound * stepMul, FAR * 0.025));
  }

  float terrainT = FAR;
  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > heightCombined(pm.xz, m, rNear)) lo = m;
      else t = m;
    }
    terrainT = t;
  }

  WashScrubHit scrub = traceWashScrub(eye, v, terrainT, animAngle);

  vec3 sunCol = neutral        ? vec3(1.62)
              : lightMode == 2 ? vec3(2.65, 1.48, 0.74)
              : lightMode == 3 ? vec3(2.40, 1.62, 0.92)
              : lightMode == 4 ? vec3(1.74, 1.64, 1.46)
                               : vec3(2.45, 1.66, 0.96);
  vec3 skyAmb = neutral        ? vec3(0.32)
              : lightMode == 2 ? vec3(0.18, 0.28, 0.48)
              : lightMode == 3 ? vec3(0.22, 0.34, 0.56)
                               : vec3(0.19, 0.31, 0.55);
  vec3 bounceCol = neutral ? vec3(0.22) : vec3(0.52, 0.36, 0.21);

  float sunDiskScale = neutral ? 0.15 : (lightMode == 3 ? 0.52 : 0.85);
  vec3 color = skyColor(v, sun, animAngle, neutral, sunDiskScale);

  if (scrub.hit) {
    vec3 p = scrub.pos;
    float vis = 1.0;
    float reach = 0.22;
    vec3 shOrig = p + vec3(0.0, 0.10, 0.0);
    for (int i = 0; i < 40; i++) {
      vec3 a = shOrig + sun * reach;
      float g = a.y - heightMacro(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 10.0 * g / reach);
      if (vis < 0.005 || reach > 120.0) break;
      reach += clamp(g * 0.58, 0.14 + 0.025 * reach, 1.8 + 0.16 * reach);
    }
    vis = sat(vis);
    float nd = max(dot(scrub.normal, sun), 0.0);
    float wrap = sat((dot(scrub.normal, sun) + 0.35) / 1.35);
    float backSSS = pow(max(dot(v, sun), 0.0), 3.0) * (0.28 + 0.35 * float(lightMode == 3)) * vis;
    vec3 illum = skyAmb * (0.45 + 0.55 * scrub.normal.y) + bounceCol * 0.35
               + sunCol * (0.70 * nd + 0.30 * wrap) * vis;
    color = scrub.albedo * illum + scrub.albedo * sunCol * backSSS * 0.55;

    float haze = 1.0 - exp(-scrub.t / HAZE);
    vec3 dustCol = mix(vec3(0.76, 0.64, 0.49), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.90, 0.48);
    color = mix(color, dustCol, haze);

    if (uDebug == 1) color = vec3(0.28, 0.82, 0.44) * (0.55 + 0.45 * nd);
    if (uDebug == 2) color = mix(vec3(0.68, 0.95, 0.22), vec3(0.18, 0.88, 0.34), scrub.species) * (0.55 + 0.45 * nd);
  } else if (hit) {
    vec3 p = eye + terrainT * v;
    vec2 q = p.xz;
    float footprint = max(0.0002, terrainT / max(1.0, uResolution.y));

    WadiZones z = queryWadiZones(q);

    float nearW = 1.0 - smoothstep(rNear * 0.48, rNear, terrainT);
    float transBand = smoothstep(rNear * 0.46, rNear * 0.72, terrainT) * (1.0 - smoothstep(rNear * 0.78, rNear * 1.04, terrainT));

    float e = (nearW > 0.01) ? max(0.007, footprint * (uReference ? 0.45 : 0.70))
                             : max(0.025, footprint * (uReference ? 0.65 : 0.95));
    vec2 dx = vec2(e, 0.0);
    float hx = heightCombined(q + dx, terrainT, rNear) - heightCombined(q - dx, terrainT, rNear);
    float hz = heightCombined(q + dx.yx, terrainT, rNear) - heightCombined(q - dx.yx, terrainT, rNear);
    vec3 geomN = normalize(vec3(-hx, 2.0 * e, -hz));

    float mx = heightMacro(q + vec2(0.18, 0.0)) - heightMacro(q - vec2(0.18, 0.0));
    float mz = heightMacro(q + vec2(0.0, 0.18)) - heightMacro(q - vec2(0.0, 0.18));
    vec3 macroN = normalize(vec3(-mx, 0.36, -mz));

    float cosInc = max(0.16, abs(dot(v, macroN)));
    float groundPx = footprint / cosInc;
    float fNearMicro = 1.0 - band(0.010, 0.09, groundPx);
    float fMid = 1.0 - band(0.05, 0.45, groundPx);

    ClastSample pavC;
    pavC.height = 0.044; pavC.coverage = 0.86; pavC.edgeDist = 0.25; pavC.seed = 0.5; pavC.facetTilt = vec2(0.0);
    ClastSample barC = pavC;
    barC.coverage = 0.62;

    if (nearW > 0.005) {
      if (z.pavementMask > 0.01) {
        // Multi-scale flush-seated interlocked desert pavement clasts (0.22 m primary + 0.10 m interstitial)
        ClastSample p1 = evalPavementClasts(q, 0.22, 0.034);
        ClastSample p2 = evalPavementClasts(q + vec2(3.1, -1.7), 0.10, 0.016);
        float splitMask = step(0.68, hash(floor(q / 0.22) + vec2(17.1, -9.3)));
        if (splitMask > 0.5 || p1.coverage < 0.35) {
          pavC = p2;
          pavC.height = max(p1.height * 0.5, p2.height);
        } else {
          pavC = p1;
        }
      }
      if (z.barMask > 0.01 || z.insetMask > 0.01) {
        ClastSample b1 = evalBarCobbles(q + vec2(-5.4, 2.9), 0.30, 0.082);
        ClastSample b2 = evalBarCobbles(q + vec2(7.3, -4.2), 0.14, 0.036);
        if (b2.height > b1.height) barC = b2;
        else barC = b1;
      }
    }

    // 1. INTERLOCKED VARNISHED DESERT PAVEMENT ARMOR (calibrated seamlessly between Tier 1 & Tier 2!):
    vec3 clastDark   = vec3(0.080, 0.056, 0.042); // deep manganese-iron desert varnish
    vec3 clastBronze = vec3(0.162, 0.100, 0.064); // iron-oxide mahogany-bronze patina
    vec3 clastChar   = vec3(0.118, 0.094, 0.078); // burnished gunmetal basaltic clast
    vec3 vesSilt     = vec3(0.42,  0.34,  0.24);  // authentic warm dusty-khaki vesicular Av silt mortar

    float pavVar = fbm3(q * 0.075 + vec2(3.1, -2.4));
    vec3 nearPavRock = mix(mix(clastDark, clastBronze, pavC.seed), clastChar, smoothstep(0.55, 0.92, fract(pavC.seed * 7.3)));
    nearPavRock *= (0.86 + 0.24 * vnoise(q * 18.0) * fNearMicro);
    vec3 nearPavCol = mix(vesSilt * (0.86 + 0.20 * vnoise(q * 14.0)), nearPavRock, pavC.coverage);
    nearPavCol *= (0.80 + 0.20 * smoothstep(0.025, 0.11, pavC.edgeDist));

    // Area-matched Tier 2 aggregate pavement color + high-frequency Nyquist-filtered clast-grain variance (silky handoff!)
    float aggClastTex = 0.55 * fbm3(q * 5.2) + 0.45 * vnoise(q * 12.5);
    vec3 aggPavRock = mix(clastDark, clastBronze, 0.40 + 0.26 * pavVar);
    vec3 aggPavCol = mix(vesSilt * 0.82, aggPavRock, 0.89) * 0.88;
    aggPavCol *= (0.72 + 0.52 * aggClastTex * fMid + 0.16 * (pavVar - 0.5));
    vec3 pavAlbedo = mix(aggPavCol, nearPavCol, nearW);

    // 2. INCISED STRATIFIED ALLUVIAL CUTBANK WALLS:
    float strata = sin(p.y * 15.0 + 2.0 * fbm3(vec2(q.y * 0.25, p.y * 2.4)));
    float cobbleLens = smoothstep(0.45, 0.82, vnoise(vec2(q.y * 1.8, p.y * 6.5)));
    vec3 cutSilt = mix(vec3(0.52, 0.39, 0.25), vec3(0.66, 0.52, 0.36), 0.5 + 0.5 * strata);
    vec3 cutCobble = mix(vec3(0.36, 0.29, 0.23), vec3(0.58, 0.48, 0.38), vnoise(q * 6.5 + p.y * 4.0));
    vec3 cutAlbedo = mix(cutSilt, cutCobble, cobbleLens * 0.55);

    // 3. FRESH UNVARNISHED WADI BAR GRAVELS (rounded multi-toned fluvial cobbles in bright coarse sand):
    vec3 barLight  = vec3(0.74, 0.67, 0.56);
    vec3 barWarm   = vec3(0.64, 0.49, 0.36);
    vec3 barGrey   = vec3(0.46, 0.43, 0.39);
    vec3 barSand   = vec3(0.68, 0.57, 0.42);

    vec3 nearBarRock = mix(mix(barGrey, barWarm, barC.seed), barLight, smoothstep(0.50, 0.86, fract(barC.seed * 5.7)));
    vec3 nearBarCol = mix(barSand * (0.90 + 0.16 * vnoise(q * 14.0) * fNearMicro), nearBarRock, barC.coverage);
    nearBarCol *= (0.84 + 0.16 * smoothstep(0.04, 0.22, barC.edgeDist));

    vec3 aggBarCol = mix(barSand, mix(barGrey, barLight, 0.55 + 0.25 * fbm3(q * 0.30)), 0.62);
    aggBarCol *= (0.90 + 0.16 * fbm3(q * 0.90) * fMid);
    vec3 barAlbedo = mix(aggBarCol, nearBarCol, nearW);

    // 4. ACTIVE BRAIDED SANDY THALWEG (crisp flood-current ripples, sorted pale braid streaks & fine sandy-pebble grit — no blocky blobs!)
    float braidStreak = fbm3(vec2(z.signedOff * 0.95, q.y * 0.095) + vec2(1.7, -3.2));
    float flowRip = 0.5 + 0.5 * sin(q.y * 6.8 + 2.4 * fbm3(q * 0.45));
    float fineGrit = (0.55 * vnoise(q * 19.0) + 0.45 * vnoise(q * 38.0)) * fNearMicro;
    float sortedPeb = smoothstep(0.68, 0.88, fbm3(q * 5.4 + vec2(2.1, -1.7))) * (1.0 - band(0.06, 0.36, groundPx));
    vec3 thalwegAlb = mix(vec3(0.58, 0.48, 0.35), vec3(0.75, 0.64, 0.48), 0.28 + 0.44 * braidStreak + 0.28 * flowRip * fMid);
    thalwegAlb = mix(thalwegAlb, vec3(0.47, 0.40, 0.32), sortedPeb * 0.30);
    thalwegAlb *= (0.92 + 0.16 * (fineGrit - 0.5));

    // 5. STEPPED INSET FLOOD BENCH
    vec3 insetAlb = mix(vec3(0.56, 0.45, 0.31), barAlbedo, 0.46);

    // 6. DISTANT ALLUVIAL BAJADA & CRAGGY STRATIFIED DESERT MOUNTAINS (smooth organic transition, ZERO dark bar!)
    float mStrata = 0.5 + 0.5 * sin(p.y * 0.32 + 2.8 * fbm3(q * 0.014));
    float mGully = ridge2(q * 0.022 + vec2(1.1, -3.4));
    vec3 bajadaAlb = mix(vec3(0.28, 0.21, 0.15), vec3(0.42, 0.32, 0.22), fbm3(q * 0.012));
    vec3 mtnAlb = mix(vec3(0.34, 0.24, 0.17), vec3(0.56, 0.40, 0.27), mStrata)
                * (0.82 + 0.30 * mGully);
    float mtnBlend = smoothstep(10.0, 32.0, p.y) * z.fanMount;

    float wSum = z.pavementMask + z.cutbankMask + z.insetMask + z.barMask + z.thalwegMask + 1e-4;
    vec3 wadiLocalAlb = (pavAlbedo  * z.pavementMask
                       + cutAlbedo  * z.cutbankMask
                       + insetAlb   * z.insetMask
                       + barAlbedo  * z.barMask
                       + thalwegAlb * z.thalwegMask) / wSum;
    vec3 albedo = mix(wadiLocalAlb, bajadaAlb, z.fanMount * 0.72);
    albedo = mix(albedo, mtnAlb, mtnBlend);

    // Micro-normal enrichment:
    vec2 nearTilt = pavC.facetTilt * z.pavementMask + barC.facetTilt * (z.barMask + 0.45 * z.insetMask);
    vec2 aggBump = vec2(
      fbm3(q * 5.2 + vec2(0.08, 0.0)) - fbm3(q * 5.2 - vec2(0.08, 0.0)),
      fbm3(q * 5.2 + vec2(0.0, 0.08)) - fbm3(q * 5.2 - vec2(0.0, 0.08))
    );
    // Subtle stratified gravel-lens relief on incised cutbanks + crisp current ripples & pebble micro-relief in thalweg
    float cutBump = cos(p.y * 15.0 + 2.0 * fbm3(vec2(q.y * 0.25, p.y * 2.4))) * z.cutbankMask * fMid * 0.18;
    float ripG = cos(q.y * 6.5 + 2.4 * fbm3(q * 0.45)) * z.thalwegMask * fMid * 0.16;
    vec3 normal = normalize(geomN
      + vec3(nearTilt.x, 0.0, nearTilt.y) * (0.24 * nearW)
      + vec3(aggBump.x, cutBump, aggBump.y) * (0.42 * fMid * (1.0 - 0.68 * nearW))
      + vec3(0.0, 0.0, ripG));

    // Soft terrain, cutbank & near-clast micro-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = (nearW > 0.1) ? 0.035 : 0.24;
    vec3 shOrig = p + macroN * ((nearW > 0.1) ? 0.015 : 0.07);
    float shK = (lightMode == 2) ? 14.0 : 10.5;
    for (int i = 0; i < 64; i++) {
      vec3 a = shOrig + sun * reach;
      float g = a.y - ((reach < 3.5 && nearW > 0.1) ? heightCombined(a.xz, terrainT, rNear) : heightMacro(a.xz));
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, shK * g / reach);
      if (vis < 0.004 || reach > 260.0) break;
      reach += clamp(g * 0.55, (reach < 2.5 && nearW > 0.1) ? 0.032 : (0.16 + 0.025 * reach), 1.8 + 0.16 * reach);
    }
    vis = sat(vis);

    // Seamless 3.0s drifting arid cloud-shadow modulation
    vec2 cloudProj = q * 0.0050 + vec2(0.18 * cos(animAngle), 0.18 * sin(animAngle));
    float cloudShade = 0.87 + 0.13 * band(0.32, 0.72, fbm3(cloudProj + vec2(4.1, -2.8)));

    float nd = max(dot(normal, sun), 0.0);
    float directGate = band(0.0, 0.08, max(dot(macroN, sun), 0.0));
    float shadowTerm = vis * directGate;

    // Cutbank-toe broad contact AO grounding the steep incised walls into the inset flood bench + clast seam AO
    float cutToe = exp(-sq((z.normDist - 0.86) / 0.08)) * (1.0 - z.fanMount);
    float ao = 1.0 - 0.22 * z.cutbankMask - 0.20 * cutToe
             - 0.18 * nearW * (1.0 - smoothstep(0.04, 0.14, pavC.edgeDist)) * z.pavementMask;
    // Warm reflected sunlight bouncing off the sunlit eastern cutbank into the shaded sandy wadi floor
    float wadiBounce = 0.22 * (z.thalwegMask + z.barMask + z.insetMask) * (1.0 - vis);
    vec3 illum = skyAmb * (0.38 + 0.62 * normal.y) * ao
               + bounceCol * ((0.62 - 0.38 * normal.y) * (0.48 + 0.52 * vis) + wadiBounce) * ao
               + sunCol * nd * vis * cloudShade;
    color = albedo * illum;

    // SEPARATE MATERIAL SPECULAR RESPONSES:
    // Glossy manganese-iron DESERT VARNISH on interlocked pavement clasts vs matte dusty FRESH WADI GRAVELS!
    vec3 hv = normalize(sun - v);
    float nh = max(dot(normal, hv), 0.0);
    float nv = max(dot(normal, -v), 0.0);
    float fres = 0.04 + 0.54 * pow(1.0 - nv, 4.0);

    float varnishCov = z.pavementMask * mix(0.86, pavC.coverage, nearW) * (1.0 - z.fanMount);
    // Area-matched aggregate specular broadening in Tier 2 so transition across R_near is visually seamless!
    float varnishExp = mix(22.0, 56.0, nearW);
    float varnishGain = mix(0.28, 0.52, nearW);
    float varnishSpec = pow(nh, varnishExp) * varnishGain * varnishCov * shadowTerm;
    vec3 varnishSkyRefl = skyColor(reflect(v, normal), sun, animAngle, neutral, 0.2) * fres * varnishCov * 0.34;

    float freshSpec = pow(nh, 16.0) * 0.055 * (1.0 - varnishCov) * shadowTerm;
    color += sunCol * (varnishSpec + freshSpec) + varnishSkyRefl;

    if (uOpen > 0.5 && uDebug == 0) {
      vec3 ov = mix(vec3(0.98, 0.72, 0.12), vec3(0.18, 0.92, 0.88), z.cutbankMask);
      float maskOv = max(transBand * 0.75, z.cutbankMask * 0.45);
      color = mix(color, ov * (0.60 + 0.40 * nd), maskOv);
    }

    float haze = 1.0 - exp(-terrainT / HAZE);
    vec3 dustCol = mix(vec3(0.76, 0.64, 0.49), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.90, 0.48);
    color = mix(color, dustCol, haze);

    // Diagnostic Mode 1 (Mechanism-specific: Varnished Clast Armor vs Fresh Bar Gravels & Wadi Incision):
    if (uDebug == 1) {
      vec3 pavD = mix(vec3(0.95, 0.88, 0.30), vec3(0.26, 0.14, 0.68), mix(0.86, pavC.coverage, nearW));
      vec3 cutD = vec3(0.94, 0.26, 0.14);
      vec3 insD = vec3(0.16, 0.76, 0.54);
      vec3 barD = mix(vec3(0.94, 0.72, 0.16), vec3(1.00, 0.86, 0.36), mix(0.62, barC.coverage, nearW));
      vec3 thaD = vec3(0.14, 0.74, 0.94);
      vec3 mtnD = vec3(0.46, 0.38, 0.44);
      vec3 localD = (pavD * z.pavementMask + cutD * z.cutbankMask + insD * z.insetMask
                   + barD * z.barMask + thaD * z.thalwegMask) / wSum;
      vec3 diag = mix(localD, mtnD, z.fanMount);
      color = diag * (0.48 + 0.52 * sat(dot(geomN, normalize(vec3(-0.65, 0.68, 0.35)))));
    }

    // Diagnostic Mode 2 (Representation / Proxy Tier & Placement Diagnostic):
    // Tier 1 Individual Near 3D Clasts = vivid cyan-teal with per-clast ID & boundaries;
    // Transition Band = bright amber-gold (shifts outward in uReference mode!);
    // Tier 2 Aggregate Far Relief Proxy = slate-violet (pavement) / warm tan (wadi) + 2 m contours!
    if (uDebug == 2) {
      float cSeed = mix(barC.seed, pavC.seed, z.pavementMask);
      float cEdge = mix(barC.edgeDist, pavC.edgeDist, z.pavementMask);
      vec3 tier1Col = mix(vec3(0.06, 0.35, 0.42), vec3(0.12, 0.86, 0.94), 0.35 + 0.65 * cSeed)
                    * smoothstep(0.03, 0.10, cEdge);
      vec3 tier2Col = mix(vec3(0.36, 0.34, 0.56), vec3(0.62, 0.46, 0.34), z.barMask + z.thalwegMask + z.insetMask);
      tier2Col = mix(tier2Col, vec3(0.48, 0.42, 0.52), z.fanMount);

      vec3 repCol = mix(tier2Col, tier1Col, nearW);
      repCol = mix(repCol, vec3(1.0, 0.72, 0.10), transBand * 0.92);

      float cont = 1.0 - smoothstep(0.0, max(0.04, groundPx * 1.1), abs(fract(p.y * 0.5) - 0.5) * 2.0);
      repCol = mix(repCol, vec3(0.98), cont * 0.55 * (1.0 - 0.5 * nearW));
      color = repCol * (0.50 + 0.50 * sat(dot(geomN, normalize(vec3(-0.65, 0.68, 0.35)))));
    }
  } else if (uDebug == 1) {
    color = vec3(0.10, 0.12, 0.16);
  } else if (uDebug == 2) {
    color = vec3(float(steps) / float(maxSteps), 0.12, 0.22);
  }

  if (uDebug == 0) {
    color = aces(color * 1.04);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
