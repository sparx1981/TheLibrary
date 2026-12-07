#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-45-beech-gap-recruitment
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum and capsule SDF adapted from Inigo Quilez (MIT).
// Concave slope cove geomorphology, explicit veteran crown canopy-gap openness field,
// gap-driven sapling age/density recruitment, 3D porous beech foliage, and windthrow
// root-plate / mossy nurse-log / bracket-fungi SDFs are original derivations.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Old-growth European beech woodland (Fagus sylvatica) draped across a steep concave cove slope.
// Explicit veteran crowns wall a windthrow canopy gap whose sky-openness field drives sapling
// recruitment density, age, height, and sunlit foliage release. A ray-intersected windthrow
// pit-and-mound, upturned root plate, and mossy decaying nurse log with bracket fungi and
// crest-rooted seedlings anchor the foreground clearing.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the hero frame):
//   uView      : 0 = hero uphill cove & windthrow gap, 1 = close-up on root plate & nurse log,
//                2 = reverse downhill view from upper concave slope through sapling cohort
//   uCamMode   : 1 = close-up framing (aliases uView == 1 when uView == 0)
//   uLightMode : 0 = hero golden-morning woodland sun, 1 = strict neutral grayscale (R==G==B),
//                2 = low grazing raking light across concave slope, 3 = backlit canopy shafts
//   uLight     : 0 = default sun, 1 = high midday sun pouring into gap, 2 = alternate warm side sun
//   uOpen      : > 0.5 lifts upper veteran foliage crowns to expose the full recruitment floor
//   uDebug     : 0 = beauty,
//                1 = recruitment field diagnostic (canopy openness heatmap indigo->teal->gold,
//                    veteran crown footprints, iso-openness contours, saplings colored by age class),
//                2 = representation & feature IDs (veteran trunks/crowns, windthrow root plate,
//                    nurse log, gap saplings, concave slope elevation contours)
//   uSlide     : lateral camera translation in metres
//   uReference : finer terrain/SDF traversal and higher near foliage detail
//   uTime      : elapsed seconds (seamless 3.0s breeze & dappled light loop; hero at t = 1.2)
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

// Isotropic 3D value noise for streak-free beech foliage & bark/moss relief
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

// ---------------------------------------------------------------------------
// Steep concave cove slope + windthrow pit-and-mound geomorphology (metres)
// ---------------------------------------------------------------------------
const float FAR   = 520.0;
const float SLOPE = 2.65;
const float HAZE  = 240.0;

const vec3 EYE     = vec3(-1.1, 2.75, -8.2);
const vec3 LOOK    = vec3(1.0, 4.3, 15.0);
// Macro frames BOTH the craggy upturned root plate and mossy decaying nurse log with fungi & seedlings
const vec3 CLOSE   = vec3(-1.45, 1.85, -3.55);
const vec3 CLOOK   = vec3(0.55, 1.15, 3.05);
const vec3 REVERSE = vec3(-1.8, 4.8, 25.2);
const vec3 RLOOK   = vec3(0.4, 1.6, 2.2);
const vec3 SUN_DEF = vec3(0.54, 0.60, -0.59);

const vec2 PIT_POS   = vec2(-3.2, 1.65);
const vec2 ROOT_BASE = vec2(-2.25, 2.05);

float baseSlope(vec2 p) {
  float zClamped = clamp(p.y, -40.0, 72.0);
  float up = max(0.0, zClamped + 18.0);
  float concaveZ = 0.14 * zClamped + 0.0029 * up * up;
  float lat = clamp(abs(p.x), 0.0, 48.0);
  float concaveX = 0.0048 * lat * lat * band(-24.0, 18.0, p.y);
  float ridgeRoll = -band(56.0, 120.0, p.y) * 14.0;
  float farHills = band(95.0, 240.0, length(p - vec2(0.0, 20.0))) *
                   (24.0 * sq(fbm4(p * 0.009 + vec2(3.1, -1.2))) + 8.0 * fbm3(p * 0.022));
  float micro = 0.68 * fbm4(p * 0.095 + vec2(4.2, -2.7)) + 0.16 * fbm3(p * 0.42);
  return concaveZ + concaveX + ridgeRoll + farHills + micro;
}

float height(vec2 p) {
  float h = baseSlope(p);
  vec2 dp = p - PIT_POS;
  float pitR2 = dot(dp * vec2(0.66, 0.76), dp * vec2(0.66, 0.76));
  float pit = -0.86 * exp(-pitR2 * 0.85);
  vec2 dm = p - (ROOT_BASE + vec2(0.32, -0.30));
  float mound = 0.36 * exp(-dot(dm, dm) * 0.58);
  return h + pit + mound;
}

vec3 terrainNormal(vec2 q, float eps) {
  vec2 dx = vec2(eps, 0.0);
  float hx = height(q + dx) - height(q - dx);
  float hz = height(q + dx.yx) - height(q - dx.yx);
  return normalize(vec3(-hx, 2.0 * eps, -hz));
}

// ---------------------------------------------------------------------------
// Explicit Veteran Beech Trees & Canopy-Gap Openness Field
// ---------------------------------------------------------------------------
const int NUM_VETS = 8;
vec4 getVeteran(int i) {
  // Asymmetric spacing & varied crown radii/heights around the windthrow amphitheater
  if (i == 0) return vec4(-9.6,   2.6, 6.4, 17.2);
  if (i == 1) return vec4(-11.4, 13.4, 7.1, 19.2);
  if (i == 2) return vec4(-6.6,  24.6, 6.8, 18.4);
  if (i == 3) return vec4( 4.1,  26.4, 7.0, 19.6);
  if (i == 4) return vec4(11.9,  21.4, 6.7, 17.8);
  if (i == 5) return vec4(12.2,   9.8, 6.6, 18.2);
  if (i == 6) return vec4( 9.8,  -1.4, 6.0, 16.2);
  return             vec4(-7.8,  -5.8, 5.7, 15.6);
}

float gapOpenness(vec2 p) {
  vec2 gRel = (p - vec2(1.4, 12.0)) / vec2(9.8, 12.2);
  float matrixCanopy = band(0.76, 1.38, length(gRel));
  float open = mix(0.96, 0.14, matrixCanopy);

  for (int i = 0; i < NUM_VETS; i++) {
    vec4 v = getVeteran(i);
    float d2 = dot(p - v.xy, p - v.xy);
    float r2 = v.z * v.z;
    float cover = exp(-d2 / (0.68 * r2));
    open *= (1.0 - 0.84 * cover);
  }
  open = sat(open + 0.06 * (fbm3(p * 0.24 + vec2(2.1, -4.3)) - 0.5));
  return clamp(open, 0.06, 0.96);
}

// ---------------------------------------------------------------------------
// Windthrow Root Plate, Mossy Nurse Log & Bracket Fungi (Exact 3D SDF)
// ---------------------------------------------------------------------------
vec3 logStart() {
  vec2 p = ROOT_BASE + vec2(0.45, 0.18);
  return vec3(p.x, baseSlope(p) + 0.54, p.y);
}
vec3 logEnd() {
  vec2 p = vec2(5.85, 4.65);
  return vec3(p.x, baseSlope(p) + 0.26, p.y);
}

// Tapered capsule SDF (Inigo Quilez, MIT)
vec2 sdTaperCapsule(vec3 p, vec3 a, vec3 b, float ra, float rb) {
  vec3 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
  float r = mix(ra, rb, h);
  return vec2(length(pa - ba * h) - r, h);
}

// Returns vec2(sdf, partId): 1 = root plate, 2 = nurse log, 3 = bracket polypore fungi
vec2 mapWindthrow(vec3 p) {
  vec3 la = logStart();
  vec3 lb = logEnd();
  vec3 logAxis = normalize(lb - la);
  vec3 logSide = normalize(cross(vec3(0.0, 1.0, 0.0), logAxis));
  vec3 logUp   = cross(logAxis, logSide);

  vec3 qLog = p;
  float tAlong = clamp(dot(p - la, logAxis) / length(lb - la), 0.0, 1.0);
  qLog -= logSide * (0.14 * sin(tAlong * PI));
  vec2 cap = sdTaperCapsule(qLog, la, lb, 0.46, 0.26);
  // Deeply weathered bark cracks & mossy longitudinal furrows along nurse log
  float angL = atan(dot(p - la, logUp), dot(p - la, logSide));
  float barkF = 0.032 * (fbm3(vec2(tAlong * 10.5, angL * 3.2)) - 0.5) +
                0.014 * sin(angL * 9.0 + 2.5 * fbm3(p.xz * 2.2));
  float dLog = cap.x + barkF;

  // Snapped snag limbs jutting from the decaying nurse log
  vec3 stubA = mix(la, lb, 0.56);
  vec3 stubB = stubA + logSide * 0.58 + vec3(0.0, 0.54, 0.14);
  dLog = smin(dLog, sdTaperCapsule(p, stubA, stubB, 0.13, 0.048).x, 0.08);
  vec3 stubC = mix(la, lb, 0.78);
  vec3 stubD = stubC - logSide * 0.46 + vec3(0.0, 0.52, 0.22);
  dLog = smin(dLog, sdTaperCapsule(p, stubC, stubD, 0.11, 0.04).x, 0.07);

  // Bracket/shelf fungi (Fomes fomentarius tinder polypores) tiered along front-facing bark
  float dFungi = 1e5;
  for (int f = 0; f < 4; f++) {
    float fu = 0.26 + float(f) * 0.14 + 0.03 * sin(float(f) * 4.1);
    float fr = mix(0.46, 0.26, fu);
    vec3 fCenter = mix(la, lb, fu) + logSide * (0.14 * sin(fu * PI)) - logSide * (fr * 0.88) +
                   vec3(0.0, -0.06 + 0.08 * sin(float(f) * 2.3), 0.0);
    vec3 fp = (p - fCenter) / vec3(0.11 + 0.03 * float(f & 1), 0.048, 0.12);
    float fEll = (length(fp) - 1.0) * 0.045;
    dFungi = min(dFungi, max(fEll, -(p.y - fCenter.y + 0.025)));
  }

  // Upturned Windthrow Root Plate standing craggily at the pit lip
  vec3 plateCenter = vec3(ROOT_BASE.x, baseSlope(ROOT_BASE) + 1.24, ROOT_BASE.y);
  vec3 pNorm = normalize(-logAxis + vec3(0.0, 0.16, 0.0));
  vec3 pRight = normalize(cross(vec3(0.0, 1.0, 0.0), pNorm));
  vec3 pUp = cross(pNorm, pRight);
  vec3 rel = p - plateCenter;
  vec3 loc = vec3(dot(rel, pRight), dot(rel, pUp), dot(rel, pNorm));
  float ang = atan(loc.y, loc.x);
  float crag = 0.28 * sin(ang * 5.0 + 0.7) + 0.19 * cos(ang * 9.0 - 1.3) +
               0.26 * (fbm3(loc.xy * 1.65 + vec2(3.2, -1.8)) - 0.5);
  vec3 eRad = vec3(1.52 + crag * 0.55, 1.48 + crag * 0.55, 0.44 + 0.16 * fbm3(loc.xy * 2.6));
  vec3 qEll = loc / eRad;
  float dPlate = (length(qEll) - 1.0) * min(eRad.x, min(eRad.y, eRad.z)) * 0.78 +
                 0.035 * (vnoise3(p * 6.5) - 0.5);

  // Radiating gnarly torn buttress roots splaying from the root collar
  vec3 collar = la - logAxis * 0.28;
  float dRoots = 1e5;
  for (int r = 0; r < 7; r++) {
    float ra = -1.15 + float(r) * 0.38 + 0.12 * sin(float(r) * 3.7);
    vec3 rDir = normalize(pRight * sin(ra) * 0.94 + pUp * cos(ra) * 0.95 - pNorm * 0.18);
    vec3 rTip = collar + rDir * (1.38 + 0.42 * hash(vec2(float(r), 4.1)));
    dRoots = min(dRoots, sdTaperCapsule(p, collar, rTip, 0.14, 0.026).x);
  }
  dPlate = smin(dPlate, dRoots, 0.11);

  float dMain = smin(dLog, dPlate, 0.14);
  float dAll = min(dMain, dFungi);
  float pid = (dFungi < dMain - 0.002) ? 3.0 : ((dLog < dPlate + 0.04) ? 2.0 : 1.0);
  return vec2(dAll, pid);
}

vec3 calcWindthrowNormal(vec3 p) {
  const vec2 k = vec2(1.0, -1.0);
  const float e = 0.007;
  return normalize(k.xyy * mapWindthrow(p + k.xyy * e).x +
                   k.yyx * mapWindthrow(p + k.yyx * e).x +
                   k.yxy * mapWindthrow(p + k.yxy * e).x +
                   k.xxx * mapWindthrow(p + k.xxx * e).x);
}

bool rayBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax, out float t0, out float t1) {
  vec3 inv = 1.0 / (rd + vec3(1e-7));
  vec3 s0 = (bMin - ro) * inv;
  vec3 s1 = (bMax - ro) * inv;
  vec3 lo = min(s0, s1), hi = max(s0, s1);
  t0 = max(max(lo.x, lo.y), lo.z);
  t1 = min(min(hi.x, hi.y), hi.z);
  return t1 > max(t0, 0.015);
}

bool traceWindthrow(vec3 ro, vec3 rd, float tMax, out float tHit, out vec3 nHit, out vec3 cHit, out int wPart) {
  vec3 la = logStart(), lb = logEnd();
  vec3 bMin = min(la, lb) - vec3(2.4, 1.5, 2.4);
  vec3 bMax = max(la, lb) + vec3(2.4, 3.0, 2.4);
  float t0, t1;
  if (!rayBox(ro, rd, bMin, bMax, t0, t1)) return false;
  t0 = max(t0, 0.02);
  t1 = min(t1, tMax);
  if (t1 <= t0) return false;

  float t = t0;
  int steps = uReference ? 84 : 58;
  for (int i = 0; i < 84; i++) {
    if (i >= steps || t > t1) break;
    vec3 p = ro + rd * t;
    vec2 res = mapWindthrow(p);
    if (res.x < 0.0035) {
      tHit = t;
      nHit = calcWindthrowNormal(p);
      wPart = int(res.y + 0.5);
      // 3D isotropic bark/moss/soil micro-detail
      float f3 = 0.58 * vnoise3(p * 4.5) + 0.42 * vnoise3(p * 11.5 + vec3(3.1, -2.4, 5.2));
      float micro = vnoise3(p * 26.0);
      float mossPatch = band(0.20, 0.66, nHit.y) * band(0.28, 0.68, vnoise3(p * 2.6 + vec3(4.1, 0.0, -3.2)));
      vec3 velvetMoss = mix(vec3(0.048, 0.145, 0.022), vec3(0.165, 0.315, 0.045), micro) * (0.76 + 0.45 * f3);
      if (wPart == 3) {
        // Bracket polypore fungi: warm cream underside, concentric banded charcoal-tan hoof cap
        float bandR = 0.5 + 0.5 * sin(length(p.xz) * 42.0 + f3 * 4.0);
        vec3 capCol = mix(vec3(0.18, 0.14, 0.10), vec3(0.46, 0.38, 0.28), bandR);
        vec3 poreCol = vec3(0.68, 0.62, 0.48);
        cHit = mix(poreCol, capCol, band(-0.15, 0.35, nHit.y));
      } else if (wPart == 2) {
        // Decaying silver-gray beech bark with dark split cracks, exposed amber rot wood & thick velvet moss
        float rotCrack = band(0.54, 0.78, vnoise3(p * vec3(5.0, 12.0, 5.0)));
        vec3 bark = mix(vec3(0.13, 0.125, 0.115), vec3(0.29, 0.28, 0.255), f3);
        vec3 rotWood = vec3(0.28, 0.165, 0.082) * (0.75 + 0.45 * micro);
        float endCut = band(0.91, 1.0, dot(p - la, normalize(lb - la)) / length(lb - la));
        cHit = mix(bark, rotWood, max(rotCrack * 0.42, endCut * 0.85));
        cHit = mix(cHit, velvetMoss, mossPatch * 0.92);
        // Subtle fine normal bump for velvety moss & weathered wood grain
        vec3 bn = vec3(vnoise3(p * 18.0 + vec3(0.2, 0, 0)) - vnoise3(p * 18.0 - vec3(0.2, 0, 0)),
                       vnoise3(p * 18.0 + vec3(0, 0.2, 0)) - vnoise3(p * 18.0 - vec3(0, 0.2, 0)),
                       vnoise3(p * 18.0 + vec3(0, 0, 0.2)) - vnoise3(p * 18.0 - vec3(0, 0, 0.2)));
        nHit = normalize(nHit + 0.38 * bn);
      } else {
        // Upturned root plate: crumbly dark humus, ochre clay clods, pale fibrous torn roots & mossy crest
        vec3 darkSoil = mix(vec3(0.068, 0.048, 0.028), vec3(0.16, 0.112, 0.066), f3);
        vec3 ochreSub = vec3(0.32, 0.21, 0.105);
        vec3 rootWood = vec3(0.30, 0.23, 0.155);
        float clod = band(0.44, 0.74, vnoise3(p * 4.2 + vec3(1.2, 3.4, -2.1)));
        float rootLine = band(0.54, 0.80, vnoise3(p * 8.5));
        cHit = mix(darkSoil, ochreSub, clod * 0.56);
        cHit = mix(cHit, rootWood, rootLine * 0.48);
        cHit = mix(cHit, velvetMoss, mossPatch * 0.72);
        cHit *= 0.84 + 0.32 * micro;
      }
      return true;
    }
    t += max(0.002, res.x * 0.68);
  }
  return false;
}

// ---------------------------------------------------------------------------
// Atmospheric sky (filtered golden morning woodland light)
// ---------------------------------------------------------------------------
vec3 sky(vec3 v, vec3 sun, float loopRad) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = vec3(0.072, 0.205, 0.46);
  vec3 horizon = vec3(0.75, 0.79, 0.78);
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.48));
  col += vec3(0.62, 0.42, 0.18) * pow(s, 4.5) * (1.0 - 0.45 * sat(y));

  vec2 q = v.xz / (y + 0.08) + vec2(0.07 * sin(loopRad), 0.04 * cos(loopRad));
  q = R2 * q * vec2(0.75, 1.28) + vec2(18.0, 9.0);
  float cl = 0.64 * fbm4(q * 0.55) + 0.36 * fbm3(q * 1.85 + vec2(3.2, -2.1));
  float vapor = band(0.48, 0.72, cl) * band(0.02, 0.20, y);
  vec3 cCol = mix(vec3(0.55, 0.60, 0.68), vec3(1.22, 1.12, 0.94), sat(0.45 + 0.55 * sq(s)));
  col = mix(col, cCol, vapor * 0.72);
  col += vec3(0.50, 0.36, 0.18) * pow(s, 20.0) + vec3(1.55, 1.30, 0.96) * band(0.9990, 0.9999, s);
  return col;
}

// ---------------------------------------------------------------------------
// Forest floor materials & contact AO (copper leaf litter, mossy understory, pit mud)
// ---------------------------------------------------------------------------
float floorContactAO(vec2 q) {
  float ao = 1.0;
  // Nurse log ground-contact shadow strip
  vec2 la2 = logStart().xz, lb2 = logEnd().xz;
  vec2 pa = q - la2, ba = lb2 - la2;
  float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
  float dLog = length(pa - ba * h);
  ao = min(ao, band(0.28, 1.25, dLog));
  // Root plate base shadow
  ao = min(ao, band(0.40, 1.95, length(q - ROOT_BASE)));
  // Veteran trunk base buttress shadows
  for (int i = 0; i < NUM_VETS; i++) {
    vec4 vet = getVeteran(i);
    ao = min(ao, band(0.45, 2.35, length(q - vet.xy)));
  }
  return mix(0.38, 1.0, ao);
}

vec3 floorMaterial(vec3 p, vec3 N, float px) {
  vec2 q = p.xz;
  float open = gapOpenness(q);
  float f = fbm4(q * 0.75);
  float detailFade = 1.0 - band(0.022, 0.16, px);
  float leaf1 = vnoise(R2 * q * vec2(12.5, 18.2));
  float leaf2 = vnoise(q * vec2(26.0, 21.5) + vec2(5.2, -3.1));
  float leafFlake = band(0.32, 0.78, 0.62 * leaf1 + 0.38 * leaf2) * detailFade;

  vec3 humus = vec3(0.056, 0.036, 0.020);
  vec3 copperLeaf = mix(vec3(0.22, 0.098, 0.034), vec3(0.36, 0.175, 0.054), f);
  vec3 litter = mix(humus, copperLeaf, 0.42 + 0.50 * leafFlake);
  litter *= 0.88 + 0.24 * leaf2 * detailFade;

  // Lush woodland fern/wood-sorrel & moss carpet in sunlit gap & damp hollows
  vec3 gapMoss = mix(vec3(0.058, 0.145, 0.028), vec3(0.165, 0.255, 0.046), fbm3(q * 2.2));
  float greenFloor = band(0.26, 0.76, open) * band(0.30, 0.68, fbm3(q * 0.34 + vec2(5.1, -3.4)));
  vec3 col = mix(litter, gapMoss, greenFloor * 0.68);

  // Shaded mossy understory fern & bilberry patches clothing the upper concave walls (no bare brown hillside!)
  float upperWall = band(14.0, 38.0, q.y) + band(8.5, 22.0, abs(q.x)) * band(2.0, 18.0, q.y);
  float mossySlope = sat(upperWall) * band(0.28, 0.68, fbm3(q * 0.24 + vec2(-3.2, 6.4)));
  vec3 shadeFern = mix(vec3(0.048, 0.102, 0.028), vec3(0.11, 0.165, 0.042), f);
  col = mix(col, shadeFern, mossySlope * 0.64);

  // Dark damp excavated subsoil inside the windthrow pit
  float inPit = 1.0 - band(0.85, 2.55, length((q - PIT_POS) * vec2(0.80, 0.90)));
  vec3 pitMud = mix(vec3(0.045, 0.032, 0.020), vec3(0.125, 0.085, 0.048), f);
  col = mix(col, pitMud, inPit * 0.88);

  float farSlope = band(36.0, 95.0, length(q - vec2(0.0, 12.0)));
  vec3 farForest = mix(vec3(0.052, 0.098, 0.030), vec3(0.12, 0.155, 0.046), f);
  col = mix(col, farForest, farSlope * 0.78);
  return col;
}

// ---------------------------------------------------------------------------
// Tree & Sapling Geometry (Fluted Buttressed Limbs + 3D Isotropic Beech Foliage)
// ---------------------------------------------------------------------------
bool hitLimb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol, bool flared,
             inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId,
             inout float occl, int hitTag, inout int outTag) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 0.001) return false;
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float A = dot(dx, dx) - k * k * dy * dy;
  float B = dot(ox, dx) - k * dy * r;
  float C = dot(ox, ox) - r * r;
  float disc = B * B - A * C;
  if (disc <= 0.0 || abs(A) < 1e-6) return false;
  float at = (-B - sqrt(disc)) / A;
  float y = oy + dy * at;
  if (at <= 0.015 || at >= tBest || y < 0.0 || y > L) return false;
  vec3 rad = normalize(ox + dx * at + vec3(1e-5));
  float phi = atan(rad.z, rad.x);
  // Smooth elephant-gray beech bark with horizontal lenticels, mossy basal collar & pale lichen patches
  float lenticel = vnoise(vec2(phi * 3.0, y * 11.5));
  float lichen = band(0.62, 0.84, vnoise(vec2(phi * 2.2 + 4.1, y * 1.8)));
  float flute = flared ? (0.5 + 0.5 * cos(phi * 5.0 + 0.6)) * (1.0 - band(0.0, 2.8, y)) : 0.0;
  float mossLow = flared ? (1.0 - band(0.0, 2.6, y)) * band(0.32, 0.68, vnoise(vec2(phi * 3.2, y * 2.8))) : 0.0;
  vec3 tang = cross(axis, rad);
  tBest = at;
  nBest = normalize(rad - axis * k + (0.14 * (lenticel - 0.5) + 0.30 * flute * sin(phi * 5.0 + 0.6)) * tang);
  vec3 bCol = barkCol * (0.80 + 0.32 * lenticel - 0.14 * flute);
  bCol = mix(bCol, vec3(0.30, 0.32, 0.28), lichen * 0.36);
  cBest = mix(bCol, vec3(0.062, 0.155, 0.028), mossLow * 0.68);
  matId = 1;
  occl = flared ? sat(0.52 + 0.36 * (y / max(L, 1.0)) - 0.12 * flute) : 0.88;
  outTag = hitTag;
  return true;
}

// Streak-free 3D isotropic beech leaf spray (crisp leaf clusters + sky cutouts + warm depth)
bool hitBeechSpray(vec3 o, vec3 v, vec3 center, vec3 radii, vec3 leafCol, float seed, bool fineMode,
                   inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId,
                   inout float occl, int hitTag, inout int outTag) {
  vec3 q = (o - center) / radii;
  vec3 d = v / radii;
  float A = dot(d, d);
  float B = dot(q, d);
  float disc = B * B - A * (dot(q, q) - 1.0);
  if (disc <= 0.0) return false;
  float sqD = sqrt(disc);
  float t0 = max(0.015, (-B - sqD) / A);
  float t1 = min(tBest, (-B + sqD) / A);
  if (t1 <= t0) return false;

  int steps = fineMode ? 15 : 10;
  float dt = max(0.020, (t1 - t0) / float(steps));
  float at = t0 + 0.18 * dt;
  bool found = false;
  vec3 rad = vec3(0.0), pos = vec3(0.0);
  float leafVal = 0.0;

  for (int i = 0; i < 15; i++) {
    if (i >= steps || at >= t1) break;
    rad = q + d * at;
    pos = o + v * at;
    float r2 = dot(rad, rad);
    float az = atan(rad.z, rad.x);
    float tier = 0.5 + 0.5 * cos(rad.y * 6.0 + seed * 4.0);
    float lobe = 0.5 + 0.5 * cos(az * 6.0 + seed * 7.7 + 1.6 * rad.y);
    // True 3D isotropic multi-octave foliage breakup (zero oblique streaking!)
    vec3 p3 = pos * 3.8 + vec3(seed * 13.7, -seed * 9.3, seed * 17.1);
    float clump = 0.50 * vnoise3(p3) + 0.34 * vnoise3(p3 * 2.45 + vec3(3.4, -6.1, 2.7)) +
                  (fineMode ? 0.16 * vnoise3(p3 * 5.4 + vec3(-7.2, 2.9, -4.3)) : 0.08);
    float fill = 1.0 - r2 - 0.34 * (1.0 - lobe) * length(rad.xz) - 0.16 * (1.0 - tier);
    if (fill > 0.25 + (clump - 0.48) * 1.42) {
      found = true;
      leafVal = clump;
      break;
    }
    at += dt;
  }
  if (!found) return false;

  vec3 g = normalize(rad / radii);
  vec3 np = pos * 8.5 + vec3(seed * 9.1, -seed * 6.3, seed * 11.7);
  float n0 = vnoise3(np);
  vec3 jN = vec3(vnoise3(np + vec3(0.35, 0.0, 0.0)) - n0,
                 vnoise3(np + vec3(0.0, 0.35, 0.0)) - n0,
                 vnoise3(np + vec3(0.0, 0.0, 0.35)) - n0);
  nBest = normalize(g + vec3(0.0, 0.26, 0.0) + 2.25 * jN);
  float outer = sat(0.40 * length(rad) + 0.60 * (rad.y * 0.5 + 0.5));
  float leafSpeck = vnoise3(pos * 18.0 + vec3(seed * 7.0));
  cBest = mix(leafCol * 0.30, leafCol * vec3(1.30, 1.24, 0.80), outer) *
          (0.52 + 0.74 * sat(leafVal) + 0.26 * leafSpeck);
  occl = sat(0.18 + 0.82 * outer);
  matId = 2;
  tBest = at;
  outTag = hitTag;
  return true;
}

// ---------------------------------------------------------------------------
// Organic Veteran Beech Architecture + Rich Multi-Tiered Background Stand
// ---------------------------------------------------------------------------
bool traceVeterans(vec3 o, vec3 v, float tMax, float loopRad, bool shadowOnly,
                   inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId,
                   inout float occl, inout int outTag) {
  bool hit = false;
  vec3 beechBark = vec3(0.21, 0.205, 0.195);

  for (int i = 0; i < NUM_VETS; i++) {
    vec4 vet = getVeteran(i);
    vec2 baseXZ = vet.xy;
    float cRad = vet.z;
    float H = vet.w;
    float gY = height(baseXZ);
    float s1 = hash(vec2(float(i) * 3.7, 11.3));
    float s2 = hash(vec2(float(i) * 7.1, 29.4));
    float s3 = hash(vec2(float(i) * 13.3, 5.7));

    vec3 bC = vec3(baseXZ.x, gY + H * 0.54, baseXZ.y);
    float bR = max(cRad * 1.25, H * 0.66);
    vec3 oc = o - bC;
    float proj = dot(oc, v);
    float disc = proj * proj - (dot(oc, oc) - bR * bR);
    if (disc < 0.0) continue;
    float sqD = sqrt(disc);
    if (-proj - sqD > tBest || -proj + sqD < 0.015) continue;

    // Distinct per-tree sweep toward the sunlit hollow + subtle S-curve organic lean
    vec2 toGap = normalize(vec2(1.4, 11.8) - baseXZ);
    vec2 latDir = vec2(-toGap.y, toGap.x);
    vec2 lean = toGap * (0.65 + 0.55 * s2) + latDir * (0.65 * (s3 - 0.5));

    float forkFrac = 0.40 + 0.13 * s1; // varies 0.40..0.53*H so no uniform pole height!
    vec3 root    = vec3(baseXZ.x, gY - 0.55, baseXZ.y);
    vec3 midBole = vec3(baseXZ.x + lean.x * 0.28, gY + H * (forkFrac * 0.55), baseXZ.y + lean.y * 0.28);
    vec3 topBole = vec3(baseXZ.x + lean.x * 0.72, gY + H * (forkFrac + 0.16), baseXZ.y + lean.y * 0.72);
    float rBase = 0.50 + 0.18 * s1;

    // Integrated organic lower bole with smooth flared base + tapered upper trunk
    vec3 flaredFoot = vec3(baseXZ.x, gY - 0.55, baseXZ.y);
    vec3 collarTop  = vec3(baseXZ.x + lean.x * 0.08, gY + 1.85, baseXZ.y + lean.y * 0.08);
    if (hitLimb(o, v, flaredFoot, collarTop, rBase * 1.68, rBase * 1.06, beechBark, true,
                tBest, nBest, cBest, matId, occl, 10, outTag))
      hit = true;
    if (hitLimb(o, v, collarTop, midBole, rBase * 1.06, rBase * 0.80, beechBark, false,
                tBest, nBest, cBest, matId, occl, 10, outTag))
      hit = true;
    if (hitLimb(o, v, midBole, topBole, rBase * 0.80, rBase * 0.36, beechBark, false,
                tBest, nBest, cBest, matId, occl, 10, outTag))
      hit = true;

    // 5 staggered asymmetric boughs terminating organically INSIDE the layered canopy (zero protruding bare sticks!)
    vec3 upperBark = beechBark * 0.78;
    for (int b = 0; b < 5; b++) {
      float bf = float(b);
      float bh = forkFrac - 0.02 + bf * 0.042 + 0.015 * sin(bf * 3.1 + s2 * 7.0);
      vec3 origin = mix(midBole, topBole, sat((bh - forkFrac * 0.55) / (forkFrac * 0.45 + 0.16)));
      float ba = s1 * TAU + bf * 1.28 + 0.35 * sin(bf * 2.7 + s3 * 5.0);
      vec2 bDir = vec2(cos(ba), sin(ba));
      vec2 bSide = vec2(-bDir.y, bDir.x);
      float reach = cRad * (0.42 + 0.16 * hash(vec2(float(i) * 5.1, bf)));
      float rise1 = H * (0.08 + 0.05 * hash(vec2(bf, float(i) + 9.0)));
      float rise2 = H * (0.06 + 0.05 * hash(vec2(float(i), bf + 3.0)));
      vec3 elbow = origin + vec3(bDir.x * reach * 0.55 + bSide.x * 0.35 * (s2 - 0.5), rise1,
                                 bDir.y * reach * 0.55 + bSide.y * 0.35 * (s2 - 0.5));
      vec3 tip   = elbow  + vec3(bDir.x * reach * 0.45 - bSide.x * 0.25 * (s3 - 0.5), rise2,
                                 bDir.y * reach * 0.45 - bSide.y * 0.25 * (s3 - 0.5));
      float rB = rBase * (0.30 - 0.025 * bf);
      if (hitLimb(o, v, origin, elbow, rB, rB * 0.52, upperBark, false,
                  tBest, nBest, cBest, matId, occl, 10, outTag))
        hit = true;
      if (hitLimb(o, v, elbow, tip, rB * 0.50, rB * 0.14, upperBark, false,
                  tBest, nBest, cBest, matId, occl, 10, outTag))
        hit = true;
    }

    // Wide, layered cathedral beech canopies (5 irregular horizontal-sweeping foliage pads per veteran)
    if (uOpen < 0.5 || shadowOnly) {
      vec3 vetLeaf = mix(vec3(0.062, 0.148, 0.028), vec3(0.115, 0.205, 0.038), s2);
      vec2 sway = vec2(0.11, 0.06) * sin(loopRad + float(i) * 1.3);
      for (int c = 0; c < 5; c++) {
        float cf = float(c);
        float ca = s2 * TAU + cf * 1.56 + 0.25 * s3;
        vec2 cOff = (c == 0) ? vec2(0.0) : vec2(cos(ca), sin(ca)) * cRad * (0.48 + 0.14 * float(c & 1));
        float cy = gY + H * (c == 0 ? 0.85 : (c == 1 ? 0.62 : (c == 2 ? 0.70 : (c == 3 ? 0.76 : 0.66))));
        vec3 cPos = vec3(baseXZ.x + lean.x * 0.8 + cOff.x + sway.x, cy,
                         baseXZ.y + lean.y * 0.8 + cOff.y + sway.y);
        // Wider flatter horizontal beech canopy sprays instead of round balls!
        vec3 cEll = (c == 0) ? vec3(cRad * 0.82, H * 0.17, cRad * 0.76)
                             : vec3(cRad * 0.62, H * 0.135, cRad * 0.58);
        if (hitBeechSpray(o, v, cPos, cEll, vetLeaf, s1 + cf * 0.41, !shadowOnly && uReference,
                          tBest, nBest, cBest, matId, occl, 11, outTag))
          hit = true;
      }
    }
  }

  // Dense multi-tiered background beech woodland clothing the concave cove walls (7.2 m grid)
  if (!shadowOnly) {
    float bgCell = 7.2;
    vec2 dir = v.xz;
    if (length(dir) > 1e-4) {
      vec2 cell = floor(o.xz / bgCell);
      vec2 stepDir = sign(dir);
      vec2 tDelta = bgCell / max(abs(dir), vec2(1e-5));
      vec2 tNext = ((cell + max(stepDir, vec2(0.0))) * bgCell - o.xz) / (dir + vec2(1e-7));
      for (int s = 0; s < 24; s++) {
        float tC = min(tNext.x, tNext.y);
        if (tC > tBest || tC > 135.0) break;
        vec2 pXZ = (cell + 0.18 + 0.64 * hash2(cell + vec2(19.3, -7.1))) * bgCell;
        vec2 gRel = (pXZ - vec2(1.4, 11.8)) / vec2(12.6, 15.8);
        if (length(gRel) > 1.03 && pXZ.y > -8.0 && pXZ.y < 105.0 && abs(pXZ.x) < 75.0) {
          float gY = height(pXZ);
          float sh1 = hash(cell + vec2(4.2, 8.9));
          float sh2 = hash(cell + vec2(12.1, 2.7));
          float hT = 11.5 + 7.5 * sh1;
          float rC = 4.2 + 2.2 * sh2;
          vec3 bC = vec3(pXZ.x, gY + hT * 0.56, pXZ.y);
          vec3 oc = o - bC;
          float proj = dot(oc, v);
          if (proj * proj - (dot(oc, oc) - rC * rC * 1.55) > 0.0) {
            vec2 bLean = (hash2(cell + 7.3) - 0.5) * 1.1;
            hitLimb(o, v, vec3(pXZ.x, gY - 0.35, pXZ.y),
                    vec3(pXZ.x + bLean.x, gY + hT * 0.54, pXZ.y + bLean.y),
                    0.38 + 0.12 * sh1, 0.18, beechBark, false, tBest, nBest, cBest, matId, occl, 10, outTag);
            vec3 bgLeaf = mix(vec3(0.055, 0.132, 0.026), vec3(0.118, 0.188, 0.038), hash(cell + 3.1));
            // Upper crown + lower shade understory skirt so back slopes look richly forested
            if (hitBeechSpray(o, v, vec3(pXZ.x + bLean.x, gY + hT * 0.72, pXZ.y + bLean.y),
                              vec3(rC, hT * 0.24, rC * 0.92),
                              bgLeaf, hash(cell), false, tBest, nBest, cBest, matId, occl, 11, outTag))
              hit = true;
            if (sh2 > 0.45 && hitBeechSpray(o, v, vec3(pXZ.x - bLean.x * 0.5, gY + hT * 0.34, pXZ.y),
                                            vec3(rC * 0.58, hT * 0.16, rC * 0.56),
                                            bgLeaf * 0.85, hash(cell + 9.2), false,
                                            tBest, nBest, cBest, matId, occl, 11, outTag))
              hit = true;
          }
        }
        if (tNext.x < tNext.y) { cell.x += stepDir.x; tNext.x += tDelta.x; }
        else { cell.y += stepDir.y; tNext.y += tDelta.y; }
      }
    }
  }
  return hit;
}

// ---------------------------------------------------------------------------
// Canopy-Gap Driven Beech Sapling Recruitment Field (DDA + Nurse-Log Seedlings)
// ---------------------------------------------------------------------------
const float SAP_CELL = 1.65;

bool saplingAtCell(vec2 id, out vec2 posXZ, out float openVal, out float ageClass) {
  posXZ = (id + 0.16 + 0.68 * hash2(id + vec2(23.1, -14.7))) * SAP_CELL;
  if (length(posXZ - vec2(-1.1, -8.2)) < 3.6) return false;
  if (length(posXZ - vec2(-1.45, -3.55)) < 2.9) return false;
  if (length(posXZ - PIT_POS) < 2.65) return false;

  vec2 la2 = logStart().xz, lb2 = logEnd().xz;
  vec2 pa = posXZ - la2, ba = lb2 - la2;
  float hLog = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
  vec2 closestLog = la2 + ba * hLog;
  if (length(posXZ - closestLog) < 1.65) return false;
  // Keep foreground corridor in front of the mossy nurse log 100% unobstructed in hero & macro views
  if (posXZ.y < closestLog.y + 0.45 && posXZ.x > -2.5 && posXZ.x < 7.8 && posXZ.y > -5.5) return false;

  for (int i = 0; i < NUM_VETS; i++) {
    vec4 vet = getVeteran(i);
    if (length(posXZ - vet.xy) < 2.0) return false;
  }
  if (posXZ.y < -10.0 || posXZ.y > 46.0 || abs(posXZ.x) > 26.0) return false;

  openVal = gapOpenness(posXZ);
  float pRecruit = mix(0.11, 0.88, band(0.16, 0.74, openVal));
  if (hash(id + vec2(9.4, 51.2)) > pRecruit) return false;

  float trait = hash(id + vec2(37.6, 8.3));
  ageClass = sat(pow(openVal, 1.25) * 1.08 - 0.08 + 0.28 * (trait - 0.5));
  return true;
}

bool intersectSapling(vec3 o, vec3 v, vec3 basePos, float ageClass, float seed, float loopRad,
                      bool shadowOnly, inout float tBest, inout vec3 nBest, inout vec3 cBest,
                      inout int matId, inout float occl, inout int outTag, inout float outAge) {
  float H = mix(0.42, 5.75, ageClass * ageClass * 0.55 + ageClass * 0.45) * (0.85 + 0.30 * fract(seed * 7.3));
  float R = mix(0.30, 1.48, sqrt(ageClass));

  float ph = loopRad + basePos.x * 0.35 + basePos.z * 0.28 + seed * TAU;
  vec2 sway = vec2(0.045, 0.028) * H * (sin(ph) + 0.30 * sin(2.0 * ph + 1.2));
  vec2 lean = vec2(cos(seed * 19.3), sin(seed * 19.3)) * (0.08 * H);

  vec3 bC = basePos + vec3(lean.x * 0.5 + sway.x * 0.5, H * 0.55, lean.y * 0.5 + sway.y * 0.5);
  float bR = max(R * 1.18, H * 0.60) + 0.14;
  vec3 oc = o - bC;
  float proj = dot(oc, v);
  float disc = proj * proj - (dot(oc, oc) - bR * bR);
  if (disc < 0.0) return false;
  float sqD = sqrt(disc);
  if (-proj - sqD > tBest || -proj + sqD < 0.015) return false;

  bool hit = false;
  vec3 sapBark = vec3(0.20, 0.185, 0.155);
  if (!shadowOnly) {
    vec3 tip = basePos + vec3(lean.x + sway.x * 0.85, H * 0.82, lean.y + sway.y * 0.85);
    float r0 = mix(0.014, 0.068, ageClass);
    if (hitLimb(o, v, basePos - vec3(0.0, 0.04, 0.0), tip, r0, r0 * 0.22, sapBark, false,
                tBest, nBest, cBest, matId, occl, 20, outTag)) {
      hit = true;
      outAge = ageClass;
    }
    // Delicate forked side branch on taller released saplings
    if (ageClass > 0.35) {
      vec3 mid = mix(basePos, tip, 0.54);
      vec2 brDir = vec2(cos(seed * 27.1), sin(seed * 27.1));
      vec3 brTip = mid + vec3(brDir.x * R * 0.62, H * 0.22, brDir.y * R * 0.62);
      if (hitLimb(o, v, mid, brTip, r0 * 0.48, r0 * 0.14, sapBark, false,
                  tBest, nBest, cBest, matId, occl, 20, outTag)) {
        hit = true;
        outAge = ageClass;
      }
    }
  }

  vec3 shadeLeaf = vec3(0.052, 0.132, 0.026);
  vec3 gapLeaf   = vec3(0.22, 0.34, 0.048);
  vec3 leafCol = mix(shadeLeaf, gapLeaf, sat(ageClass * 1.15)) * (0.86 + 0.28 * fract(seed * 13.1));

  int tiers = (!shadowOnly && ageClass > 0.34) ? 3 : 1;
  for (int k = 0; k < 3; k++) {
    if (k >= tiers) break;
    float kf = float(k);
    float ka = seed * TAU + kf * 2.25;
    vec2 kOff = (tiers == 1 || k == 2) ? vec2(0.0) : vec2(cos(ka), sin(ka)) * R * 0.30;
    vec3 cPos = basePos + vec3(lean.x * (0.6 + 0.2 * kf) + kOff.x + sway.x * (0.72 + 0.14 * kf),
                               H * (tiers == 1 ? 0.68 : (k == 0 ? 0.50 : (k == 1 ? 0.72 : 0.90))),
                               lean.y * (0.6 + 0.2 * kf) + kOff.y + sway.y * (0.72 + 0.14 * kf));
    float aspectY = mix(0.20, 0.32, ageClass);
    float sc = (k == 0 ? 0.82 : (k == 1 ? 0.70 : 0.52));
    vec3 cRad = vec3(R * sc, H * aspectY * sc, R * sc * 0.94);
    if (hitBeechSpray(o, v, cPos, cRad, leafCol, seed + kf * 0.53, !shadowOnly && uReference,
                      tBest, nBest, cBest, matId, occl, 21, outTag)) {
      hit = true;
      outAge = ageClass;
    }
  }
  return hit;
}

bool traceSaplings(vec3 o, vec3 v, float tMax, float loopRad, bool shadowOnly,
                   inout float tBest, inout vec3 nBest, inout vec3 cBest, inout int matId,
                   inout float occl, inout int outTag, inout float outAge) {
  bool hit = false;

  // 1. Organically spaced & sunlit Nurse-Log Crest Seedlings sprouting right along the mossy log spine!
  vec3 la = logStart(), lb = logEnd();
  vec3 logAxis = normalize(lb - la);
  vec3 logSide = normalize(cross(vec3(0.0, 1.0, 0.0), logAxis));
  for (int n = 0; n < 5; n++) {
    float u = (n == 0) ? 0.18 : (n == 1 ? 0.33 : (n == 2 ? 0.50 : (n == 3 ? 0.69 : 0.85)));
    float age = (n == 0) ? 0.34 : (n == 1 ? 0.18 : (n == 2 ? 0.40 : (n == 3 ? 0.26 : 0.16)));
    float rLog = mix(0.46, 0.26, u);
    float sideShift = 0.06 * sin(float(n) * 2.9 + 0.8);
    vec3 pos = mix(la, lb, u) + logSide * (0.14 * sin(u * PI) + sideShift) + vec3(0.0, rLog - 0.02, 0.0);
    if (intersectSapling(o, v, pos, age, 0.23 * float(n) + 0.37, loopRad, shadowOnly,
                         tBest, nBest, cBest, matId, occl, outTag, outAge))
      hit = true;
  }

  // 2. DDA Spatial Grid over the Gap Recruitment Field
  vec2 dir = v.xz;
  if (length(dir) < 1e-4) return hit;
  vec2 cell = floor(o.xz / SAP_CELL);
  vec2 stepDir = sign(dir);
  vec2 tDelta = SAP_CELL / max(abs(dir), vec2(1e-5));
  vec2 tNext = ((cell + max(stepDir, vec2(0.0))) * SAP_CELL - o.xz) / (dir + vec2(1e-7));

  int maxSteps = shadowOnly ? 14 : (uReference ? 48 : 36);
  for (int i = 0; i < 48; i++) {
    if (i >= maxSteps) break;
    float tCell = min(tNext.x, tNext.y);
    vec2 posXZ; float openVal, ageClass;
    if (saplingAtCell(cell, posXZ, openVal, ageClass)) {
      vec3 basePos = vec3(posXZ.x, height(posXZ), posXZ.y);
      if (intersectSapling(o, v, basePos, ageClass, hash(cell + 1.9), loopRad, shadowOnly,
                           tBest, nBest, cBest, matId, occl, outTag, outAge))
        hit = true;
    }
    vec2 sideCell = cell + (tNext.x < tNext.y ? vec2(0.0, stepDir.y) : vec2(stepDir.x, 0.0));
    if (!shadowOnly && saplingAtCell(sideCell, posXZ, openVal, ageClass)) {
      vec3 basePos = vec3(posXZ.x, height(posXZ), posXZ.y);
      if (intersectSapling(o, v, basePos, ageClass, hash(sideCell + 1.9), loopRad, shadowOnly,
                           tBest, nBest, cBest, matId, occl, outTag, outAge))
        hit = true;
    }
    if (tCell > tBest || tCell > (shadowOnly ? 18.0 : 58.0)) break;
    if (tNext.x < tNext.y) { cell.x += stepDir.x; tNext.x += tDelta.x; }
    else { cell.y += stepDir.y; tNext.y += tDelta.y; }
  }
  return hit;
}

vec3 opennessHeatmap(float o) {
  vec3 c0 = vec3(0.09, 0.07, 0.24);
  vec3 c1 = vec3(0.08, 0.45, 0.56);
  vec3 c2 = vec3(0.32, 0.78, 0.34);
  vec3 c3 = vec3(0.98, 0.82, 0.22);
  vec3 col = mix(c0, c1, band(0.08, 0.32, o));
  col = mix(col, c2, band(0.32, 0.60, o));
  col = mix(col, c3, band(0.60, 0.90, o));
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
  if (!customCam) eye.y = max(eye.y, height(eye.xz) + 0.65);

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / uResolution.y;
  float fovScale = (viewMode == 1) ? 0.52 : 0.56;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_DEF);
  vec3 sunCol = vec3(2.48, 2.02, 1.38);
  vec3 skyAmb = vec3(0.26, 0.36, 0.42);
  vec3 bounceCol = vec3(0.24, 0.14, 0.06);

  if (uLightMode == 2) {
    sun = normalize(vec3(-0.90, 0.22, -0.37));
    sunCol = vec3(2.55, 1.66, 0.94);
  } else if (uLightMode == 3) {
    sun = normalize(vec3(0.18, 0.34, 0.92));
    sunCol = vec3(2.70, 1.72, 0.95);
    skyAmb = vec3(0.24, 0.34, 0.44);
  } else if (uLight == 1) {
    sun = normalize(vec3(0.15, 0.94, -0.30));
    sunCol = vec3(1.85, 1.80, 1.65);
  } else if (uLight == 2) {
    sun = normalize(vec3(-0.76, 0.32, 0.56));
    sunCol = vec3(2.45, 1.72, 1.02);
  }
  sunCol *= (1.0 + 0.05 * sin(loopRad));

  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 110.0;
  if (eye.y > ceiling) t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  int maxSteps = uReference ? 440 : 280;
  float slopeBound = uReference ? SLOPE * 1.4 : SLOPE;
  for (int i = 0; i < 440; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float minS = (uReference ? 0.012 : 0.025) + t * (uReference ? 0.0012 : 0.0024);
    float safeS = gap / (0.18 + max(0.0, -v.y) + slopeBound * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, loopRad);
  float tHit = hit ? t : FAR;
  vec3 hitPos = eye + tHit * v;
  vec3 hitN = vec3(0.0, 1.0, 0.0);
  int surfaceType = 0; // 1 = floor, 2 = root plate, 3 = nurse log / polypores

  if (hit) {
    int refSteps = uReference ? 8 : 6;
    for (int i = 0; i < 8; i++) {
      if (i >= refSteps) break;
      float m = 0.5 * (t + lo);
      if ((eye + m * v).y > height((eye + m * v).xz)) lo = m;
      else t = m;
    }
    tHit = t;
    hitPos = eye + tHit * v;
    float footprint = max(0.0005, tHit / uResolution.y);
    hitN = terrainNormal(hitPos.xz, max(0.018, footprint * 0.72));
    surfaceType = 1;
  }

  float wT; vec3 wN, wC; int wPart = 0;
  if (traceWindthrow(eye, v, tHit, wT, wN, wC, wPart)) {
    tHit = wT;
    hitPos = eye + tHit * v;
    hitN = wN;
    surfaceType = (wPart == 1) ? 2 : 3;
  }

  if (surfaceType > 0) {
    vec2 q = hitPos.xz;
    float open = gapOpenness(q);
    float footprint = max(0.0005, tHit / uResolution.y);
    vec3 albedo = (surfaceType == 1) ? floorMaterial(hitPos, hitN, footprint) : wC;

    if (surfaceType == 1) {
      float bumpFade = 1.0 - band(0.06, 0.45, footprint);
      vec2 bq = q * 4.8;
      hitN = normalize(hitN + bumpFade * 0.24 * vec3(vnoise(bq + vec2(0.14, 0.0)) - vnoise(bq - vec2(0.14, 0.0)),
                                                     0.0,
                                                     vnoise(bq + vec2(0.0, 0.14)) - vnoise(bq - vec2(0.0, 0.14))));
    }

    float vis = 1.0;
    float reach = 0.16;
    for (int i = 0; i < 36; i++) {
      vec3 sp = hitPos + sun * reach;
      float g = sp.y - height(sp.xz);
      vis = min(vis, sat(0.5 + g / (0.04 + reach * 0.06)));
      if (vis < 0.01 || reach > 110.0) break;
      reach += clamp(g * 0.58, reach * 0.12 + 0.06, reach * 0.26 + 1.5);
    }

    vec2 sunProj = q + sun.xz * (8.5 / max(sun.y, 0.28));
    float openSun = gapOpenness(sunProj);
    float fleck = vnoise(sunProj * 1.15 + vec2(0.32 * sin(loopRad), 0.24 * cos(loopRad)));
    float canopyTrans = sat(openSun * 1.18 + 0.22 * (fleck - 0.5));
    if (surfaceType == 1 && vis > 0.05 && length(q - ROOT_BASE) < 12.0) {
      float swT; vec3 swN, swC; int swP;
      if (traceWindthrow(hitPos + hitN * 0.06, sun, 10.0, swT, swN, swC, swP)) vis *= 0.20;
    }
    vis *= mix(0.16, 1.0, band(0.14, 0.72, canopyTrans));

    float nd = max(dot(hitN, sun), 0.0);
    float ao = (surfaceType == 1) ? floorContactAO(q) : 1.0;
    vec3 ambCol = mix(skyAmb * 0.72, skyAmb * vec3(1.12, 1.18, 0.96), open);
    vec3 illum = ambCol * (0.48 + 0.52 * hitN.y) * ao + bounceCol * (0.50 - 0.50 * hitN.y) + sunCol * nd * vis;
    color = albedo * illum;

    float haze = 1.0 - exp(-tHit / HAZE);
    vec3 fogCol = mix(vec3(0.46, 0.52, 0.48), sky(vec3(v.x, 0.05, v.z), sun, loopRad) * 0.85, 0.55);
    color = mix(color, fogCol, haze);

    if (uDebug == 1) {
      vec3 hCol = opennessHeatmap(open);
      float iso = 1.0 - band(0.03, 0.09, abs(fract(open * 5.0) - 0.5));
      float vetRing = 0.0;
      for (int i = 0; i < NUM_VETS; i++) {
        vec4 vet = getVeteran(i);
        vetRing = max(vetRing, 1.0 - band(0.07, 0.18, abs(length(q - vet.xy) - vet.z)));
      }
      color = hCol * (0.48 + 0.52 * sat(dot(hitN, sun)));
      color = mix(color, vec3(0.98), iso * 0.35 + vetRing * 0.75);
      if (surfaceType == 2) color = vec3(0.95, 0.32, 0.18) * (0.45 + 0.55 * sat(dot(hitN, sun)));
      if (surfaceType == 3) color = vec3(0.98, 0.68, 0.16) * (0.45 + 0.55 * sat(dot(hitN, sun)));
    } else if (uDebug == 2) {
      float contour = 1.0 - band(0.03, 0.10, abs(fract(hitPos.y * 0.5) - 0.5));
      vec3 idCol = (surfaceType == 2) ? vec3(0.92, 0.28, 0.18) :
                   (surfaceType == 3) ? vec3(0.96, 0.66, 0.14) : vec3(0.32, 0.38, 0.30);
      color = mix(idCol * (0.42 + 0.58 * sat(dot(hitN, sun))), vec3(0.96), contour * (surfaceType == 1 ? 0.32 : 0.0));
    }
  } else if (uDebug != 0) {
    color = vec3(0.10, 0.12, 0.15);
  }

  float vegT = tHit;
  vec3 vegN = vec3(0.0, 1.0, 0.0), vegC = vec3(0.2);
  int vegMat = 0, vegTag = 0;
  float vegOcc = 1.0, sapAge = 0.0;
  bool hitVeg = false;

  if (traceVeterans(eye, v, tHit, loopRad, false, vegT, vegN, vegC, vegMat, vegOcc, vegTag)) hitVeg = true;
  if (traceSaplings(eye, v, vegT, loopRad, false, vegT, vegN, vegC, vegMat, vegOcc, vegTag, sapAge)) hitVeg = true;

  if (hitVeg) {
    vec3 vp = eye + v * vegT;
    float shVis = 1.0;
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 1.1;
      if ((vp + sun * r).y < height((vp + sun * r).xz)) { shVis = 0.22; break; }
    }
    if (vegTag >= 20) {
      float openHere = gapOpenness(vp.xz + sun.xz * 2.5);
      shVis *= mix(0.26, 1.0, band(0.18, 0.68, openHere));
    }
    float diff = max(0.0, dot(vegN, sun));
    float wrap = sat((dot(vegN, sun) + 0.44) / 1.44);
    float dTerm = (vegMat == 2) ? wrap : diff;
    float back = pow(sat(dot(v, sun)), 2.8) * (vegMat == 2 ? (vegTag >= 20 ? 1.15 : 0.78) : 0.0);
    vec3 sss = vegC * vec3(1.55, 1.65, 0.55) * back * (0.35 + 0.65 * shVis);
    vec3 amb = skyAmb * (0.52 + 0.48 * vegN.y) * vegOcc + bounceCol * (0.50 - 0.50 * vegN.y) * 0.85;
    vec3 vCol = vegC * (amb + sunCol * shVis * (0.12 + 0.88 * dTerm) * vegOcc) + sss;

    float haze = 1.0 - exp(-vegT / HAZE);
    vec3 fogCol = mix(vec3(0.46, 0.52, 0.48), sky(vec3(v.x, 0.05, v.z), sun, loopRad) * 0.85, 0.55);
    color = mix(vCol, fogCol, haze);

    if (uDebug == 1) {
      if (vegTag >= 20) {
        vec3 ageCol = mix(vec3(0.16, 0.48, 0.92), vec3(0.22, 0.86, 0.36), band(0.05, 0.52, sapAge));
        ageCol = mix(ageCol, vec3(1.0, 0.84, 0.16), band(0.52, 0.92, sapAge));
        color = ageCol * (0.45 + 0.55 * wrap);
      } else {
        color = vec3(0.18, 0.22, 0.28) * (0.42 + 0.58 * wrap);
      }
    } else if (uDebug == 2) {
      vec3 idCol = (vegTag == 10) ? vec3(0.52, 0.56, 0.64) :
                   (vegTag == 11) ? vec3(0.10, 0.42, 0.26) : vec3(0.32, 0.90, 0.42);
      color = idCol * (0.42 + 0.58 * wrap);
    }
  }

  if (uDebug == 0) color = aces(color * 1.10);
  vec3 outCol = pow(clamp(color, 0.0, 1.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(g);
  }
  fragColor = vec4(outCol, 1.0);
}
