#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-63-ria-drowned-valleys
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Drowned branching river valleys (coastal ria):
// A connected hierarchical dendritic fluvial network (sinuous trunk valley, six
// branching Order-2 tributaries, and Order-3 upland gullies) carved with V-shaped
// valley profiles and alternating interlocking spurs, submerged by a shared horizontal
// tidal datum. Features C1-rooted temperate Atlantic woodland (multi-lobed broadleaf
// oak/beech & wind-sculpted coastal conifers), cleaved slate spur points, rocky vs
// mudflat intertidal shorelines, and an explicit dry-network + flooding diagnostic.
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = flooded ria at shared tidal datum; > 0.5 = drained dry valley network
uniform int uLightMode;   // 0 = Hero/uLight, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero overlook, 1 = Close-up tributary confluence & spur point
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (upper inland ridge looking seaward)
uniform int uLight;       // 0 = Default sun, 1 = High sun, 2 = Grazing sun (when uLightMode == 0)
uniform int uDebug;       // 0 = Beauty, 1 = Dry dendritic network & flooding depth, 2 = Interlocking spurs & canopy/basin map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR     = 1600.0;
const float HAZE    = 1400.0;
const float W_DATUM = 0.0;

// Camera presets (world metres, +Y up) — elevated slightly to reveal three branching drowned tributary arms cleanly
const vec3 EYE     = vec3(-58.0, 68.0, -162.0);
const vec3 LOOK    = vec3(6.0, 3.5, 134.0);
const vec3 CLOSE   = vec3(-28.0, 14.5, -52.0);
const vec3 CLOOK   = vec3(12.0, 2.2, 46.0);
const vec3 REVERSE = vec3(58.0, 64.0, 315.0);
const vec3 RLOOK   = vec3(-8.0, 4.0, -35.0);

// Sun directions
const vec3 SUN_HERO    = vec3(0.76, 0.34, -0.55);
const vec3 SUN_HIGH    = vec3(0.35, 0.86, -0.36);
const vec3 SUN_GRAZING = vec3(0.92, 0.14, -0.36);
const vec3 SUN_BACKLIT = vec3(-0.24, 0.22, 0.94);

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

// Zero-preserving smooth maximum: equals exact max(a, b) whenever either input is 0 (no constant floor plinth!)
float smax0(float a, float b, float k) {
  float ke = min(k, min(a, b) * 1.6);
  return ke > 1e-4 ? smax(a, b, ke) : max(a, b);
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

float animPhase() {
  return fract(uTime / 3.0) * TAU;
}

float activeWaterDatum() {
  if (uDebug == 1 || uOpen > 0.5) return -14.0;
  return W_DATUM;
}

// --- Connected Hierarchical Dendritic Fluvial Network ---
float trunkX(float z) {
  return 31.0 * sin(z * 0.019 + 0.42) +
         13.0 * sin(z * 0.037 - 0.85) +
         5.5  * cos(z * 0.0085 + 0.2);
}

float trunkBed(float z) {
  return -7.8 + 0.0135 * (z + 180.0) + 0.0000045 * max(z + 120.0, 0.0) * max(z + 120.0, 0.0);
}

float vValley(float latDist, float bedY, float floorW, float wallSlope) {
  float r = sqrt(latDist * latDist + floorW * floorW) - floorW;
  return bedY + wallSlope * r * (1.0 + 0.16 * band(28.0, 88.0, latDist));
}

void evalTributary(vec2 p, float zJ, vec2 dir, float lengthScale, float meanderSeed,
                   float wallSlope, inout float hCarve,
                   inout float dOrder2, inout float dOrder3, inout float basinId, float thisId) {
  vec2 origin = vec2(trunkX(zJ), zJ);
  float bed0 = trunkBed(zJ);
  vec2 rel = p - origin;
  vec2 perp = vec2(-dir.y, dir.x);

  float s = dot(rel, dir);
  float u = dot(rel, perp);

  float sPos = max(s, 0.0);
  float pin = band(0.0, 32.0, sPos);
  float bend = pin * (12.0 * sin(sPos * 0.036 + meanderSeed) + 5.5 * sin(sPos * 0.075 - meanderSeed * 1.3));
  float lat = u - bend;

  float backDist = max(-s, 0.0);
  float r2 = sqrt(lat * lat + backDist * backDist);

  float bed2 = bed0 + 0.048 * sPos + 0.00018 * sPos * sPos;
  float floorW = mix(8.2, 2.0, band(0.0, 145.0 * lengthScale, sPos));
  float h2 = vValley(r2, bed2, floorW, wallSlope);
  h2 += 0.25 * max(s - 220.0 * lengthScale, 0.0);

  if (h2 < hCarve) {
    basinId = thisId;
  }
  hCarve = smin(hCarve, h2, 7.5);
  dOrder2 = min(dOrder2, r2 + 0.015 * max(s - 210.0 * lengthScale, 0.0));

  // Connected Order-3 side ravine / dry upland gully
  float sFork = 72.0 * lengthScale;
  float bendFork = band(0.0, 32.0, sFork) * (12.0 * sin(sFork * 0.036 + meanderSeed) + 5.5 * sin(sFork * 0.075 - meanderSeed * 1.3));
  vec2 forkOrigin = origin + dir * sFork + perp * bendFork;
  float forkBed0 = bed0 + 0.056 * sFork + 0.00018 * sFork * sFork;
  float forkSide = sin(meanderSeed * 3.7) >= 0.0 ? 1.0 : -1.0;
  vec2 dir3 = normalize(dir * 0.58 + perp * (0.81 * forkSide));
  vec2 perp3 = vec2(-dir3.y, dir3.x);
  vec2 rel3 = p - forkOrigin;
  float s3 = dot(rel3, dir3);
  float u3 = dot(rel3, perp3) - band(0.0, 22.0, max(s3, 0.0)) * 5.0 * sin(max(s3, 0.0) * 0.065 + meanderSeed);
  float r3 = sqrt(u3 * u3 + sq(max(-s3, 0.0)));
  float bed3 = forkBed0 + 0.115 * max(s3, 0.0);
  float h3 = vValley(r3, bed3, 1.5, wallSlope * 1.25) + 0.35 * max(s3 - 115.0, 0.0);
  hCarve = smin(hCarve, h3, 5.5);
  dOrder3 = min(dOrder3, r3 + 0.02 * max(s3 - 110.0, 0.0));
}

struct RiaData {
  float bareH;
  float canopyH;
  float canopyMask;
  float canopyAge;
  float speciesMix;
  float dOrder1;
  float dOrder2;
  float dOrder3;
  float spurRidge;
  float basinId;
  float innerBend;
};

// C1-smooth multi-lobed surface-rooted woodland canopy (eliminates hard density clip & smooth green cones!)
void evalCanopy(vec2 p, float bareH, float slopeApprox, float dNet,
                out float canopyH, out float canopyMask, out float canopyAge, out float speciesMix) {
  canopyH = 0.0;
  canopyMask = 0.0;
  canopyAge = 0.5;
  speciesMix = 0.0;

  float elevSuit = band(2.2, 6.8, bareH) * (1.0 - band(38.0, 58.0, bareH));
  if (elevSuit < 0.001) return;

  float woodPatch = fbm(p * 0.017 + vec2(4.2, -8.7));
  float ravineBoost = 1.0 - band(14.0, 66.0, dNet);
  float slopeOk = 1.0 - band(0.62, 0.94, slopeApprox);
  float density = elevSuit * slopeOk * band(0.30, 0.62, woodPatch + 0.24 * ravineBoost);
  if (density < 0.001) return;

  // Guaranteed C1-continuous fade to zero at density == 0 (completely prevents cliff-step contour lines!)
  float smoothEdge = band(0.0, 0.22, density);

  // Leafy multi-octave domain warp so every crown silhouette is naturally ragged & billowy
  vec2 leafWarp = vec2(fbm2(p * 0.32 + 3.1) - 0.5, fbm2(p * 0.32 - 7.4) - 0.5);
  vec2 pw = p + leafWarp * 2.8;

  // Layer 1: Mature broadleaf Atlantic oak / beech + occasional coastal pine spires (cell 7.6 m)
  vec2 q1 = pw / 7.6;
  vec2 b1 = floor(q1);
  float bestH1 = 0.0;
  float bestId1 = 0.5;
  float bestSp1 = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b1 + vec2(float(i), float(j));
      vec2 h = hash2(g + 19.0);
      // Scale tree presence smoothly by smoothEdge so trees taper gracefully at woodland margins
      float treeExist = smoothEdge * band(0.12, 0.48, density + (h.y - 0.5) * 0.42);
      if (treeExist < 0.002) continue;
      vec2 center = g + 0.14 + 0.72 * h;
      vec2 dv = q1 - center;
      float isConifer = band(0.66, 0.88, h.y + 0.16 * band(18.0, 38.0, bareH));
      // Multi-lobe bough eccentricity for broadleaf oaks (breaks circular symmetry!)
      float ang = atan(dv.y, dv.x);
      float boughLobe = 1.0 + (0.20 * sin(ang * 3.0 + h.x * TAU) + 0.12 * cos(ang * 5.0 - h.y * TAU)) * (1.0 - isConifer * 0.5);
      float r = length(dv) / boughLobe;
      float rad = mix(0.58 + 0.26 * h.x, 0.38 + 0.16 * h.x, isConifer) * (0.70 + 0.30 * density);
      float u = sat(1.0 - r / max(rad, 0.05));
      // Broad ruffled dome for oaks vs tiered whorled spire for pines
      float tier = 0.88 + 0.12 * sin(u * 16.0 + h.x * 6.0);
      float profile = mix(u * u * (2.35 - 1.35 * u), pow(u, 1.55) * tier, isConifer);
      float hTree = profile * mix(3.4 + 3.2 * h.x, 4.6 + 3.4 * h.x, isConifer) * treeExist;
      if (hTree > bestH1) {
        bestId1 = h.x;
        bestSp1 = isConifer;
      }
      bestH1 = smax0(bestH1, hTree, 0.72);
    }
  }

  // Layer 2: Understory hazel / hawthorn / coastal scrub (cell 4.0 m)
  vec2 q2 = (p + leafWarp * 1.6) / 4.0 + vec2(7.3, -3.1);
  vec2 b2 = floor(q2);
  float bestH2 = 0.0;
  float bestId2 = 0.4;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b2 + vec2(float(i), float(j));
      vec2 h = hash2(g + 71.0);
      float r = length(q2 - (g + 0.16 + 0.68 * h));
      float rad = (0.50 + 0.24 * h.x) * (0.65 + 0.35 * density);
      float u = sat(1.0 - r / max(rad, 0.05));
      float hSub = u * u * (2.0 - u) * (1.7 + 1.8 * h.x) * density * smoothEdge;
      if (hSub > bestH2) { bestId2 = h.x; }
      bestH2 = smax0(bestH2, hSub, 0.50);
    }
  }

  // High-frequency botanical leaf-cluster roughness breaking up smooth surfaces up close in macro!
  float foliageTuft = 0.64 + 0.34 * fbm(p * 0.62) + 0.20 * (ridge2(p * 1.45) - 0.5);
  float hComb = smax0(bestH1, bestH2, 0.70) * foliageTuft;

  canopyH = hComb;
  canopyMask = band(0.24, 1.25, hComb);
  canopyAge = bestH1 >= bestH2 ? bestId1 : bestId2 * 0.6;
  speciesMix = bestH1 >= bestH2 ? bestSp1 : 0.0;
}

RiaData evalRia(vec2 p, bool withCanopy) {
  RiaData r;
  r.canopyH = 0.0;
  r.canopyMask = 0.0;
  r.canopyAge = 0.5;
  r.speciesMix = 0.0;

  // Broad rounded undulating Atlantic coastal hills (C1-smooth ridge so interlocking spurs have broad natural crests, never pinched tips!)
  float macro = fbm2(p * 0.0038 + vec2(2.1, -1.4));
  float rw = 2.0 * fbm2(p * 0.0046 + vec2(-1.7, 3.3)) - 1.0;
  float hillWave = 1.0 - sqrt(rw * rw + 0.12);
  float med   = fbm2(p * 0.015 + vec2(-3.7, 5.2));
  float upland = 37.0 + 26.0 * hillWave + 18.0 * macro + 8.5 * med + 0.018 * max(p.y + 80.0, 0.0);

  vec2 pw = p + vec2(8.0 * (fbm2(p * 0.011 + 3.0) - 0.5),
                     7.0 * (fbm2(p * 0.011 - 9.0) - 0.5));

  float tx = trunkX(pw.y);
  float d1 = abs(pw.x - tx);
  float bed1 = trunkBed(pw.y);
  float trunkFloorW = mix(17.0, 6.5, band(-160.0, 380.0, pw.y));
  float trunkSlope  = mix(0.45, 0.53, band(-120.0, 320.0, pw.y));
  float hCarve = vValley(d1, bed1, trunkFloorW, trunkSlope);

  float d2 = 999.0;
  float d3 = 999.0;
  float basinId = 0.0;

  evalTributary(pw, -32.0, normalize(vec2(-0.88, 0.47)), 0.95, 0.4,  0.53, hCarve, d2, d3, basinId, 1.0);
  evalTributary(pw,  48.0, normalize(vec2( 0.87, 0.49)), 1.05, 1.9,  0.51, hCarve, d2, d3, basinId, 2.0);
  evalTributary(pw, 132.0, normalize(vec2(-0.84, 0.54)), 1.12, 3.1,  0.52, hCarve, d2, d3, basinId, 3.0);
  evalTributary(pw, 212.0, normalize(vec2( 0.85, 0.53)), 1.08, 4.4,  0.53, hCarve, d2, d3, basinId, 4.0);
  evalTributary(pw, 302.0, normalize(vec2(-0.81, 0.59)), 1.15, 5.6,  0.55, hCarve, d2, d3, basinId, 5.0);
  evalTributary(pw, 392.0, normalize(vec2( 0.82, 0.57)), 1.10, 0.9,  0.55, hCarve, d2, d3, basinId, 6.0);

  float h = smin(upland, hCarve, 11.5);

  // Varied estuarine foreshore shelf geometry:
  // Broad gentle submerged mudflat/silt point-bars on inner bends & creek mouths vs stepped rocky bedrock aprons off spur points
  float dMin = min(d1, d2);
  float innerBend = band(-10.0, 18.0, (pw.x - tx) * sign(sin(pw.y * 0.019 + 0.42)));
  r.innerBend = innerBend;
  float mudShelf = exp(-sq((h - (W_DATUM - 0.15)) / 1.95)) * (0.32 + 0.68 * innerBend);
  h = mix(h, W_DATUM - 0.10 + 0.28 * (med - 0.5), mudShelf * 0.46);

  // Broad submerged & intertidal cleaved-slate rock ledges at spur toes (sloping smoothly underwater, never a sharp cliff cut!)
  float shoreRockApron = exp(-sq((h - (W_DATUM + 0.35)) / 1.85)) * (1.0 - innerBend * 0.60);
  h += shoreRockApron * 0.72 * (ridge2(p * 0.15) - 0.40);

  float aboveWater = band(-1.5, 5.5, h);
  float hillDetail = (3.6 * (fbm(p * 0.040) - 0.5) + 1.85 * (ridge2(p * 0.078) - 0.5)) * aboveWater;
  float bedDetail = 0.55 * (fbm2(p * 0.085) - 0.5) * (1.0 - aboveWater);
  h += hillDetail + bedDetail;

  float spurProximity = (1.0 - band(22.0, 95.0, d1)) * band(20.0, 62.0, d2);
  r.spurRidge = sat(band(10.0, 34.0, h) * spurProximity * band(0.35, 0.72, (h - hCarve + 8.0) / 16.0));

  r.bareH = h;
  r.dOrder1 = d1;
  r.dOrder2 = d2;
  r.dOrder3 = d3;
  r.basinId = basinId;

  if (withCanopy) {
    float approxSlope = sat(abs(h - bed1) / max(dMin, 8.0) * 0.70);
    evalCanopy(p, h, approxSlope, min(dMin, d3), r.canopyH, r.canopyMask, r.canopyAge, r.speciesMix);
  }
  return r;
}

float totalSurfaceY(vec2 p) {
  RiaData r = evalRia(p, uDebug != 1);
  return max(r.bareH + r.canopyH, activeWaterDatum());
}

float bareHeight(vec2 p) {
  return evalRia(p, false).bareH;
}

// Temperate maritime Atlantic sky with sunlit cumulus banks
vec3 skyColor(vec3 rd, vec3 sunDir, vec3 sunCol) {
  float y = max(0.001, rd.y);
  float s = max(dot(rd, sunDir), 0.0);
  float ph = animPhase();

  vec3 zenith  = vec3(0.075, 0.22, 0.49);
  vec3 horizon = mix(vec3(0.60, 0.73, 0.82), vec3(0.98, 0.82, 0.62), pow(s, 2.5));
  if (uLightMode == 2) {
    zenith  = vec3(0.07, 0.16, 0.36);
    horizon = mix(vec3(0.54, 0.62, 0.72), vec3(1.06, 0.70, 0.38), pow(s, 2.0));
  } else if (uLightMode == 3) {
    zenith  = vec3(0.08, 0.19, 0.40);
    horizon = mix(vec3(0.56, 0.66, 0.76), vec3(1.14, 0.78, 0.46), pow(s, 1.9));
  }
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.48));
  col += sunCol * 0.19 * pow(s, 6.0) * (1.0 - 0.55 * sat(y));

  vec2 q = rd.xz / (y + 0.068);
  q = R2 * q * vec2(0.72, 1.28) + vec2(12.0, 24.0);
  vec2 drift = vec2(0.09 * sin(ph), 0.06 * cos(ph));
  float cl = 0.64 * fbm(q * 0.62 + drift) + 0.25 * fbm(q * 2.2 - drift * 1.4) + 0.11 * vnoise(q * 7.2);
  float clMask = band(0.47, 0.73, cl) * band(0.015, 0.17, y);
  float clLit = band(0.45, 0.70, cl + 0.09 * pow(s, 2.0));
  vec3 cShadow = mix(vec3(0.36, 0.45, 0.56), vec3(0.62, 0.58, 0.56), pow(s, 2.2));
  vec3 cBright = mix(vec3(0.98, 0.99, 1.02), sunCol * 0.74, 0.35 + 0.35 * pow(s, 2.0));
  col = mix(col, mix(cShadow, cBright, clLit), clMask * 0.85);

  col += sunCol * (0.26 * pow(s, 22.0) + 0.60 * band(0.9985, 0.9999, s));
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

// Terrain & rooted coastal vegetation shading with botanical foliage micro-detail
vec3 shadeLandMaterial(vec3 p, vec3 N, RiaData r, float px, out float wetOut, out vec3 microN) {
  vec2 q = p.xz;
  float macro = fbm(q * 0.025);
  float med   = fbm(q * 0.14);
  float fine  = fbm2(q * 0.85);
  float micro = fbm2(q * 2.6);
  float nearFade = 1.0 - band(0.08, 0.95, px);

  // Dark cleaved Devonian slate outcrops (strata faded smoothly with distance so distant hills never band!)
  float strata = mix(0.5, 0.5 + 0.5 * sin(p.y * 1.45 + q.x * 0.16 + 2.8 * macro), nearFade);
  vec3 slate = mix(vec3(0.075, 0.086, 0.102), vec3(0.22, 0.20, 0.175), 0.58 * med + 0.42 * strata);
  slate *= mix(0.92, 0.78 + 0.34 * ridge2(q * 0.72 + vec2(p.y * 0.4, 0.0)), nearFade);

  // Intertidal estuarine mud, ribbed silt, tidal shingle & rocky foreshore shelves
  vec3 mud = mix(vec3(0.085, 0.074, 0.058), vec3(0.20, 0.17, 0.13), med);
  vec3 gravel = mix(vec3(0.22, 0.21, 0.185), vec3(0.36, 0.33, 0.27), fine);
  float rockForeshore = (1.0 - r.innerBend * 0.72) * band(0.36, 0.74, ridge2(q * 0.22));
  vec3 intertidal = mix(mud, gravel, band(0.35, 0.68, macro + 0.2 * fine));
  intertidal = mix(intertidal, slate * 0.92, rockForeshore * 0.78);

  // Rich textured Atlantic coastal grassland, russet bracken, golden gorse & salt-marsh sedge fringe
  vec3 pasture = mix(vec3(0.080, 0.162, 0.044), vec3(0.175, 0.225, 0.060), 0.6 * med + 0.4 * fine);
  vec3 bracken = mix(vec3(0.22, 0.150, 0.050), vec3(0.33, 0.215, 0.065), fine);
  vec3 gorse   = vec3(0.42, 0.33, 0.058);
  float heathPatch = band(0.42, 0.72, fbm(q * 0.044 + vec2(8.0, -4.0)));
  vec3 meadow = mix(pasture, bracken, heathPatch * 0.60);
  float gorsePatch = band(0.64, 0.82, fbm(q * 0.095 - vec2(5.0, 11.0))) * band(4.0, 26.0, r.bareH);
  meadow = mix(meadow, gorse, gorsePatch * 0.48);
  meadow *= 0.86 + 0.26 * micro * nearFade;

  // Varied shoreline height transition (irregular organic contact between intertidal shelf & upland grass/rock)
  float tideWarp = 0.75 * (fbm(q * 0.18) - 0.5);
  float aboveTide = band(W_DATUM + 0.75, W_DATUM + 2.95, r.bareH + tideWarp);
  float rockSlope = 1.0 - band(0.58, 0.84, N.y);
  float tideCliff = rockSlope * (1.0 + 0.72 * (1.0 - band(2.2, 11.5, r.bareH)));
  float spurRock = r.spurRidge * band(0.60, 0.82, ridge2(q * 0.095)) * 0.68;

  vec3 ground = mix(intertidal, meadow, aboveTide);
  ground = mix(ground, slate, sat(tideCliff + spurRock));

  // Olive-russet salt-marsh sedge & dark fucoid kelp wrack line hugging the shared tidal datum
  float sedge = exp(-sq((r.bareH - (W_DATUM + 1.15)) / 0.52)) * r.innerBend * band(0.38, 0.74, med);
  ground = mix(ground, vec3(0.16, 0.175, 0.065), sedge * 0.55);
  float wrack = exp(-sq((r.bareH - (W_DATUM + 0.42)) / 0.38)) * band(0.36, 0.72, med);
  ground = mix(ground, vec3(0.050, 0.058, 0.028), wrack * 0.62);

  // Surface-rooted Atlantic oak/beech/pine woodland canopy with lush leafy micro-clusters & understory shadow
  vec3 oakDeep   = vec3(0.032, 0.088, 0.028);
  vec3 oakBright = vec3(0.105, 0.170, 0.044);
  vec3 beechWarm = vec3(0.185, 0.150, 0.046);
  vec3 pineDark  = vec3(0.024, 0.065, 0.034);

  vec3 broadCol = mix(oakDeep, oakBright, sat(0.24 + 0.52 * r.canopyAge + 0.28 * (fine - 0.5)));
  broadCol = mix(broadCol, beechWarm, band(0.74, 0.94, r.canopyAge) * 0.50);
  vec3 canopyCol = mix(broadCol, pineDark * (0.85 + 0.35 * fine), r.speciesMix);

  // Multi-scale leaf-cluster light/shadow dappling (crisp foliage texture in macro & hero!)
  float leafFade = 1.0 - band(0.04, 0.78, px);
  float leafCluster = fbm(q * 1.25);
  float leafCavity  = band(0.26, 0.78, leafCluster + 0.22 * (micro - 0.5));
  canopyCol *= mix(0.88, 0.50 + 0.78 * leafCavity, 0.48 + 0.52 * leafFade);
  float crownAO = 0.58 + 0.42 * band(0.35, 3.2, r.canopyH);
  canopyCol *= crownAO;

  // Ground every foreground tree organically with a low gorse/bracken/moss shrub collar around woodland edges
  // (eliminates any disembodied isolated-tree look on open grassy slopes!)
  float shrubCollar = band(0.05, 0.55, r.canopyH) * (1.0 - r.canopyMask);
  vec3 scrubCol = mix(vec3(0.085, 0.130, 0.038), vec3(0.20, 0.155, 0.048), fine);
  ground = mix(ground, scrubCol, shrubCollar * 0.58);

  vec3 col = mix(ground, canopyCol, r.canopyMask);

  // Continuous wet substrate transition across tidal datum (eliminates dark razor-line cut at waterline!)
  float wetBand = 1.0 - band(W_DATUM - 0.30, W_DATUM + 1.55 + 0.55 * (med - 0.5), r.bareH);
  wetOut = wetBand * (1.0 - r.canopyMask);
  col *= mix(1.0, 0.56, wetOut);

  // Crisp leafy bough micro-normals on canopy + cleaved rock / tussock bump on ground
  vec3 bump = vec3(0.0);
  if (r.canopyMask > 0.02) {
    vec2 lp = q * 1.65;
    float l0 = fbm2(lp);
    vec2 lGrad = vec2(fbm2(lp + vec2(0.16, 0.0)) - l0, fbm2(lp + vec2(0.0, 0.16)) - l0);
    bump += vec3(lGrad.x, 0.0, lGrad.y) * (3.2 * r.canopyMask * (0.35 + 0.65 * leafFade));
  }
  if (r.canopyMask < 0.98 && nearFade > 0.01) {
    vec2 bp = q * 1.05;
    float b0 = fbm2(bp);
    bump += vec3(fbm2(bp + vec2(0.14, 0.0)) - b0, 0.0, fbm2(bp + vec2(0.0, 0.14)) - b0) *
            (0.68 * nearFade * (1.0 - r.canopyMask));
  }
  microN = normalize(N + bump);
  return col;
}

// uDebug == 1: Dry Dendritic Network & Flooding Depth Diagnostic
vec3 shadeDebug1(vec3 p, vec3 N, RiaData r) {
  float h = r.bareH;
  float floodDepth = max(0.0, W_DATUM - h);
  float hillshade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(0.62, 0.68, -0.40))));

  vec3 col;
  if (floodDepth > 0.0) {
    vec3 shallow = vec3(0.24, 0.82, 0.80);
    vec3 mid     = vec3(0.12, 0.46, 0.78);
    vec3 deep    = vec3(0.07, 0.16, 0.44);
    col = mix(shallow, mid, band(0.0, 3.8, floodDepth));
    col = mix(col, deep, band(3.5, 8.2, floodDepth));
    float bathyLine = 1.0 - band(0.05, 0.16, abs(fract(floodDepth / 2.0 + 0.5) - 0.5) * 2.0);
    col = mix(col, vec3(0.75, 0.96, 1.0), bathyLine * 0.38);
  } else {
    col = mix(vec3(0.46, 0.44, 0.38), vec3(0.76, 0.72, 0.62), band(0.0, 58.0, h));
    float elevLine = 1.0 - band(0.08, 0.26, abs(fract(h / 10.0 + 0.5) - 0.5) * 10.0);
    col = mix(col, vec3(0.25, 0.24, 0.22), elevLine * 0.32);
  }
  col *= hillshade;

  float trkLine = 1.0 - band(1.8, 4.8, r.dOrder1);
  float br2Line = 1.0 - band(1.4, 3.8, r.dOrder2);
  float br3Line = 1.0 - band(1.1, 3.2, r.dOrder3);
  col = mix(col, vec3(0.98, 0.94, 0.42), br3Line * 0.78);
  col = mix(col, vec3(0.98, 0.54, 0.16), br2Line * 0.88);
  col = mix(col, vec3(1.00, 0.86, 0.18), trkLine * 0.92);

  float datumLine = exp(-sq((h - W_DATUM) / 0.38));
  col = mix(col, vec3(0.92, 1.0, 1.0), datumLine * 0.92);
  return col;
}

// uDebug == 2: Interlocking Spurs, Sub-Basins & Canopy Representation Diagnostic
vec3 shadeDebug2(vec3 p, vec3 N, RiaData r, float waterDepth, float t) {
  float shade = 0.48 + 0.52 * sat(dot(N, normalize(vec3(0.58, 0.72, -0.38))));
  vec3 col;
  if (waterDepth > 0.02) {
    col = mix(vec3(0.16, 0.62, 0.78), vec3(0.08, 0.24, 0.54), band(0.0, 7.5, waterDepth));
    float dRing = 1.0 - band(0.06, 0.18, abs(fract(waterDepth / 1.5 + 0.5) - 0.5) * 1.5);
    col = mix(col, vec3(0.82, 0.96, 1.0), dRing * 0.35);
  } else {
    vec3 bCol = vec3(0.48, 0.46, 0.44);
    if (r.basinId > 0.5 && r.basinId < 1.5) bCol = vec3(0.62, 0.44, 0.38);
    else if (r.basinId < 2.5) bCol = vec3(0.42, 0.56, 0.46);
    else if (r.basinId < 3.5) bCol = vec3(0.58, 0.52, 0.34);
    else if (r.basinId < 4.5) bCol = vec3(0.46, 0.44, 0.62);
    else if (r.basinId < 5.5) bCol = vec3(0.62, 0.42, 0.54);
    else if (r.basinId >= 5.5) bCol = vec3(0.38, 0.56, 0.58);

    vec3 canCol = mix(vec3(0.16, 0.74, 0.32), vec3(0.08, 0.54, 0.48), r.speciesMix);
    col = mix(bCol, canCol, r.canopyMask * 0.74);
    col = mix(col, vec3(0.95, 0.32, 0.62), r.spurRidge * 0.65);
    float inter = exp(-sq((r.bareH - (W_DATUM + 0.45)) / 0.75));
    col = mix(col, vec3(0.96, 0.74, 0.18), inter * 0.82);
    col *= shade;
  }
  float gx = 1.0 - band(0.18, 0.55, abs(fract(p.x / 25.0 + 0.5) - 0.5) * 25.0);
  float gz = 1.0 - band(0.18, 0.55, abs(fract(p.z / 25.0 + 0.5) - 0.5) * 25.0);
  float grid = max(gx, gz) * (1.0 - band(220.0, 750.0, t));
  col = mix(col, vec3(0.95, 0.96, 0.98), grid * 0.25);
  return col;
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
    float floorY = totalSurfaceY(eye.xz) + 1.8;
    eye.y = max(eye.y, floorY);
  }

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 rd = normalize(fwd + 0.54 * (uv.x * right + uv.y * up));

  vec3 sunDir = normalize(SUN_HERO);
  vec3 sunCol = vec3(2.25, 1.92, 1.50);
  vec3 skyAmb = vec3(0.28, 0.40, 0.56);
  if (uLightMode == 0) {
    if (uLight == 1) {
      sunDir = normalize(SUN_HIGH);
      sunCol = vec3(2.15, 2.08, 1.94);
      skyAmb = vec3(0.32, 0.45, 0.62);
    } else if (uLight == 2) {
      sunDir = normalize(SUN_GRAZING);
      sunCol = vec3(2.60, 1.65, 0.96);
      skyAmb = vec3(0.24, 0.34, 0.50);
    }
  } else if (uLightMode == 1) {
    sunDir = normalize(vec3(0.72, 0.42, -0.55));
    sunCol = vec3(2.05);
    skyAmb = vec3(0.36);
  } else if (uLightMode == 2) {
    sunDir = normalize(SUN_GRAZING);
    sunCol = vec3(2.65, 1.62, 0.94);
    skyAmb = vec3(0.24, 0.34, 0.50);
  } else if (uLightMode == 3) {
    sunDir = normalize(SUN_BACKLIT);
    sunCol = vec3(2.55, 1.80, 1.12);
    skyAmb = vec3(0.26, 0.36, 0.52);
  }

  float ceiling = 104.0;
  float t = 0.0, tPrev = 0.0;
  bool hit = false;
  if (eye.y > ceiling) {
    if (rd.y < -1e-4) t = (ceiling - eye.y) / rd.y;
    else t = FAR + 1.0;
  }

  int maxSteps = uReference ? 480 : 270;
  float stepScale = uReference ? 0.30 : 0.45;
  for (int i = 0; i < 480; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float sy = totalSurfaceY(p.xz);
    float gap = p.y - sy;
    if (gap <= 0.004 * (1.0 + 0.025 * t)) {
      hit = true;
      break;
    }
    tPrev = t;
    float dtMin = (uReference ? 0.06 : 0.14) + t * (uReference ? 0.0020 : 0.0045);
    float dt = max(dtMin, min(gap * stepScale, 14.0));
    t += dt;
  }

  vec3 col = skyColor(rd, sunDir, sunCol);

  if (hit) {
    float lo = tPrev, hi = t;
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (lo + hi);
      vec3 pm = eye + m * rd;
      if (pm.y > totalSurfaceY(pm.xz)) lo = m;
      else hi = m;
    }
    t = hi;
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    float footprint = max(0.001, t / uResolution.y);

    bool useCanopy = (uDebug != 1);
    RiaData r = evalRia(q, useCanopy);
    float wDatum = activeWaterDatum();
    float surfLand = r.bareH + r.canopyH;
    float waterDepth = max(0.0, wDatum - r.bareH);
    bool isWater = (wDatum > surfLand - 0.005) && (waterDepth > 0.002);

    float eps = max(0.16, footprint * 0.92);
    float hx, hz;
    if (useCanopy) {
      RiaData rxp = evalRia(q + vec2(eps, 0.0), true);
      RiaData rxm = evalRia(q - vec2(eps, 0.0), true);
      RiaData rzp = evalRia(q + vec2(0.0, eps), true);
      RiaData rzm = evalRia(q - vec2(0.0, eps), true);
      hx = (rxp.bareH + rxp.canopyH) - (rxm.bareH + rxm.canopyH);
      hz = (rzp.bareH + rzp.canopyH) - (rzm.bareH + rzm.canopyH);
    } else {
      hx = bareHeight(q + vec2(eps, 0.0)) - bareHeight(q - vec2(eps, 0.0));
      hz = bareHeight(q + vec2(0.0, eps)) - bareHeight(q - vec2(0.0, eps));
    }
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    if (uDebug == 1) {
      col = shadeDebug1(p, N, r);
    } else if (uDebug == 2) {
      col = shadeDebug2(p, N, r, isWater ? waterDepth : 0.0, t);
    } else {
      float vis = 1.0;
      float reach = max(0.8, footprint * 2.5);
      for (int i = 0; i < 34; i++) {
        vec3 sp = p + sunDir * reach;
        if (sp.y > ceiling) break;
        float sh = bareHeight(sp.xz) + (r.canopyMask > 0.1 ? 1.8 : 0.0);
        float g = sp.y - sh;
        vis = min(vis, sat(0.5 + g / (0.28 + reach * 0.055)));
        if (vis < 0.005) { vis = 0.0; break; }
        reach += clamp(g * 0.55, 0.65 + reach * 0.08, 8.5 + reach * 0.24);
      }

      float ph = animPhase();
      float cloudSh = 0.85 + 0.15 * band(0.32, 0.72, fbm2(q * 0.0045 + vec2(0.18 * sin(ph), 0.12 * cos(ph))));
      vis *= cloudSh;

      float wet = 0.0;
      vec3 microN = N;
      vec3 albedo = shadeLandMaterial(p, N, r, footprint, wet, microN);

      float ndl = max(dot(microN, sunDir), 0.0);
      float wrapNdl = mix(ndl, sat((dot(microN, sunDir) + 0.30) / 1.30), r.canopyMask * 0.72);
      float hemi = 0.44 + 0.56 * microN.y;
      float valleyAO = 0.76 + 0.24 * band(-4.0, 26.0, r.bareH);
      vec3 illum = skyAmb * hemi * valleyAO + sunCol * wrapNdl * vis;
      vec3 sssLeaf = vec3(0.08, 0.12, 0.02) * r.canopyMask * pow(sat(dot(rd, sunDir)), 2.5) * vis;
      col = albedo * illum + sssLeaf;

      if (wet > 0.02) {
        vec3 H = normalize(sunDir - rd);
        col += sunCol * pow(max(dot(microN, H), 0.0), 64.0) * wet * vis * 0.45;
      }

      if (isWater) {
        // Sheltered estuarine ria water: organic wind cat's-paws + seamless shallow transmission over wet mud/rock
        // (ZERO painted foam dashes along calm estuary banks; smooth footprint-aware shallow edge!)
        float ampNear = 1.0 - band(0.14, 1.35, footprint);
        float ampGust = 1.0 - band(0.40, 3.8, footprint);
        vec2 gustUV = R2 * q * 0.075 + vec2(0.28 * sin(ph), -0.22 * cos(ph));
        float gustMask = 0.35 + 0.65 * band(0.28, 0.76, fbm2(gustUV * 0.45));
        vec2 catPaw = vec2(
          vnoise(q * 0.42 + vec2(sin(ph), cos(ph)) * 0.45) - vnoise(q * 0.42 + vec2(0.18, 0.0) + vec2(sin(ph), cos(ph)) * 0.45),
          vnoise(q * 0.46 + vec2(cos(ph), -sin(ph)) * 0.45) - vnoise(q * 0.46 + vec2(0.0, 0.18) + vec2(cos(ph), -sin(ph)) * 0.45)
        );
        vec2 swellG = vec2(
          fbm2(gustUV + vec2(0.16, 0.0)) - fbm2(gustUV),
          fbm2(gustUV + vec2(0.0, 0.16)) - fbm2(gustUV)
        );
        float depthCalm = band(0.0, 0.38, waterDepth);
        float shelter = (0.35 + 0.65 * band(4.0, 30.0, min(r.dOrder1, r.dOrder2))) * depthCalm;
        vec3 wn = normalize(vec3((0.085 * catPaw.x * ampNear + 0.13 * swellG.x * ampGust) * shelter * gustMask,
                                 1.0,
                                 (0.085 * catPaw.y * ampNear + 0.13 * swellG.y * ampGust) * shelter * gustMask));

        // Continuous shallow transmission: wet mud/slate substrate seamlessly submerges into warm olive-teal -> deep indigo trunk
        vec3 refr = refract(rd, wn, 1.0 / 1.333);
        float pathLen = waterDepth / max(0.35, -refr.y);
        vec3 tr = exp(-pathLen * vec3(0.62, 0.29, 0.25));
        vec3 waterVol = mix(vec3(0.032, 0.135, 0.118), vec3(0.008, 0.044, 0.078), band(0.8, 6.2, pathLen));
        vec3 wetSubstrate = mix(col, albedo * illum * 0.82, band(0.0, 0.55, waterDepth));
        vec3 underCol = wetSubstrate * tr + waterVol * (1.0 - tr);

        vec3 reflDir = reflect(rd, wn);
        vec3 reflCol = skyColor(reflDir, sunDir, sunCol);
        float rt = 2.8;
        for (int j = 0; j < 12; j++) {
          vec3 rp = p + reflDir * rt;
          float rh = bareHeight(rp.xz) + 1.8;
          if (rp.y < rh) {
            vec3 hillRefl = mix(vec3(0.024, 0.056, 0.026), vec3(0.068, 0.105, 0.048), band(4.0, 28.0, rh));
            hillRefl *= (0.52 + 0.48 * vis);
            reflCol = mix(hillRefl, reflCol, band(18.0, 150.0, rt) * 0.42);
            break;
          }
          rt += 5.8 + 0.30 * rt;
        }

        // Smooth Fresnel film ramp over shallow depth & glancing footprint (no hard dark seam!)
        float filmRamp = band(0.0, max(0.32, footprint * 1.15), waterDepth);
        float fres = (0.030 + 0.88 * pow(1.0 - sat(dot(-rd, wn)), 4.6)) * mix(1.08, 0.84, gustMask * 0.65) * filmRamp;
        vec3 wCol = mix(underCol, reflCol, sat(fres));
        wCol += sunCol * pow(max(dot(reflDir, sunDir), 0.0), 280.0) * vis * 1.05 * filmRamp;

        // Wavelength- & footprint-aware edge coverage so mudflat & rocky spurs merge seamlessly into sheltered ria water
        float edgeCov = band(0.0, max(0.18, footprint * 0.85), waterDepth);
        col = mix(col, wCol, edgeCov);
      }

      float haze = 1.0 - exp(-t / HAZE);
      float valleyMist = (1.0 - band(0.0, 34.0, p.y)) * (1.0 - exp(-t / 520.0)) * 0.30;
      vec3 fogCol = mix(vec3(0.48, 0.60, 0.70), skyColor(vec3(rd.x, 0.04, rd.z), sunDir, sunCol) * 0.88, 0.58);
      col = mix(col, fogCol, sat(haze + valleyMist));
    }
  } else if (rd.y < 0.0 && uDebug == 0) {
    float openT = (activeWaterDatum() - eye.y) / rd.y;
    float fres = 0.028 + 0.90 * pow(1.0 - sat(-rd.y), 5.0);
    vec3 deep = mix(vec3(0.012, 0.056, 0.084), skyColor(reflect(rd, vec3(0.0, 1.0, 0.0)), sunDir, sunCol), fres);
    vec3 fogCol = skyColor(vec3(rd.x, 0.035, rd.z), sunDir, sunCol) * 0.88;
    col = mix(deep, fogCol, 1.0 - exp(-openT / HAZE));
  }

  if (uDebug == 0) {
    col = aces(col * 1.10);
  }
  col = pow(max(col, 0.0), vec3(1.0 / 2.2));

  if (uLightMode == 1 && uDebug == 0) {
    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = vec3(lum);
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
