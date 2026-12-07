#version 300 es
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT), https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT), https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Polynomial smooth minimum adapted from Inigo Quilez (MIT), https://iquilezles.org/articles/smin/
// Geomorphological formulation (curvilinear rock-glacier flow coordinates, parabolic advected
// transverse compression ridges, lobate snout apron, lateral shear levees/furrows, size-sorted
// block field, and analytical convex-polyhedron 3D boulder DDA traversal) is original.
precision highp float;
precision highp int;

// Bare alpine rock glacier tongue descending from an open high-alpine cirque.
// Features a steep freshly-raveled lobate snout, arcuate transverse compression ridges curved to
// viscous creep flow, lateral shear margins, size-sorted angular surface blocks with analytical
// 3D faceted polyhedron boulder ray intersections, and exposed curvilinear flow coordinates (s, n).
// World coordinates in metres; +Y up.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = bare alpine landscape; > 0.5 = subtle flow-coordinate grid overlay
uniform int uLightMode;   // 0 = Hero, 1 = Strict Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up on snout brow, ridges & 3D sorted blocks
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (up-valley down-flow view)
uniform int uLight;       // 0 = Default hero sun, 1 = High daylight, 2 = Grazing, 3 = Backlit
uniform int uDebug;       // 0 = Beauty, 1 = Exposed flow coordinates (s, n) & shear margins, 2 = Block size sorting & 3D proxy hits
uniform float uSlide;     // lateral camera translation in metres
uniform int uReference;   // 0 = Real-time traversal, 1 = Higher precision traversal & wider 3D block field
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 3200.0;
const float SLOPE = 3.1;
const float HAZE  = 2950.0;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash12(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash22(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}

vec3 hash32(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yxz + 33.33);
  return fract((a.xxy + a.yzz) * a.zyx);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R * p * 2.04 + vec2(-11.4, 9.2);
  s += 0.14 * vnoise(p);
  p = R * p * 2.02 + vec2(5.7, 13.6);
  s += 0.08 * vnoise(p);
  return s;
}

float fbm3(vec2 p) {
  float s = 0.58 * vnoise(p);
  p = R * p * 2.05 + vec2(11.3, -4.9);
  s += 0.28 * vnoise(p);
  p = R * p * 2.03 + vec2(-7.2, 8.1);
  s += 0.14 * vnoise(p);
  return s;
}

float ridge(vec2 p) {
  float v = 2.0 * fbm4(p) - 1.0;
  return 1.0 - sqrt(v * v + 0.004);
}

vec3 voronoi2(vec2 p) {
  vec2 b = floor(p);
  float d1 = 8.0, d2 = 9.0, idh = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b + vec2(float(i), float(j));
      vec2 h = hash22(g);
      vec2 v = g + 0.12 + 0.76 * h - p;
      float d = dot(v, v);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        idh = h.x;
      } else {
        d2 = min(d2, d);
      }
    }
  }
  return vec3(sqrt(d1), sqrt(d2) - sqrt(d1), idh);
}

// --- Rock Glacier Curvilinear Flow Coordinate System (s, n, uArc) ---
float rgCenterX(float z) {
  return 22.0 * sin(0.0125 * z - 0.28)
       + 8.5  * sin(0.027  * z + 0.85)
       - 0.06 * z;
}

float rgCenterDX(float z) {
  return 22.0 * 0.0125 * cos(0.0125 * z - 0.28)
       + 8.5  * 0.027  * cos(0.027  * z + 0.85)
       - 0.06;
}

struct FlowCoord {
  float s;          // upslope distance from snout toe along centerline (m)
  float sFront;     // upslope distance behind the curved lobate snout planform (m)
  float n;          // signed lateral offset from centerline (m)
  float nNorm;      // normalized lateral coordinate in [-1, 1] inside tongue
  float halfW;      // local half-width of rock glacier tongue (m)
  float uArc;       // parabolic flow-advected longitudinal phase coordinate (m)
  vec2  tang;       // unit upslope centerline tangent (flow is -tang)
  vec2  norm;       // unit lateral normal (+x side)
  float bodyMask;   // [0, 1] inside rock glacier body
  float snoutFace;  // [0, 1] steep freshly raveled lobate snout apron
  float shearMask;  // [0, 1] lateral shear margin / levee zone
  float ridgeWave;  // [-1, 1] transverse compression ridge wave
  float blockDiam;  // local size-sorted surface block diameter (m)
};

FlowCoord evalFlowCoord(vec2 p) {
  float z = p.y;
  for (int i = 0; i < 2; i++) {
    float x = rgCenterX(z);
    float dx = rgCenterDX(z);
    float f = (x - p.x) * dx + (z - p.y);
    float df = 1.0 + dx * dx;
    z -= clamp(f / df, -24.0, 24.0);
  }
  float xc = rgCenterX(z);
  float dx = rgCenterDX(z);
  vec2 tang = normalize(vec2(dx, 1.0));
  vec2 norm = vec2(tang.y, -tang.x);
  float nDist = dot(p - vec2(xc, z), norm);

  float s = z + 24.0;
  // Debris supply broadens the lobe on the outer bend and narrows it at the outlet.
  float halfW = 42.0 + 13.0 * band(20.0, 190.0, s) + 7.0 * sin(0.035 * s + 0.5)
              + 4.0 * sin(0.073 * s + 0.8);
  float nNorm = nDist / halfW;
  float an = abs(nNorm);

  // Lobate multi-shoulder snout planform
  float subLobe = -6.2 * exp(-sq((nNorm - 0.42) / 0.34)) - 3.0 * exp(-sq((nNorm + 0.50) / 0.30));
  float snoutCurve = 23.0 * sq(min(an, 1.35)) + 1.85 * subLobe
                   + 6.0 * (fbm3(p * 0.041) - 0.5);
  float sFront = s - snoutCurve;

  // Parabolic creep advection: faster centerline -> downstream-convex arcuate ridges
  float creepBulge = 27.0 * (0.72 + 0.28 * band(0.0, 115.0, s));
  float uArc = s + creepBulge * sq(min(an, 1.2)) + 2.8 * (fbm3(p * 0.028) - 0.5);

  float latEnv = 1.0 - band(0.84, 1.18, an);
  float frontEnv = band(-2.0, 16.5, sFront);
  float rootFade = 1.0 - band(240.0, 340.0, s);
  float bodyMask = latEnv * frontEnv * rootFade;

  float snoutFace = band(-1.5, 4.5, sFront) * (1.0 - band(13.0, 21.0, sFront)) * (1.0 - band(0.88, 1.16, an));
  float shearMask = exp(-sq((an - 0.89) / 0.11)) * band(10.0, 32.0, sFront) * rootFade;

  // Nested asymmetric transverse compression ridges tightening toward the snout
  float compPhase = uArc * 0.245 + 3.6 * exp(-max(0.0, sFront) / 56.0)
                  + 1.9 * sin(s * 0.035 + nNorm) + 1.25 * sin(nNorm * 4.1 - s * 0.046);
  float w1 = sin(compPhase) + 0.38 * sin(2.0 * compPhase - 0.62);
  float w2 = 0.24 * sin(compPhase * 1.92 + 1.1 + 1.8 * fbm3(p * 0.042));
  float plugEnv = (1.0 - band(0.68, 0.88, an)) * band(11.0, 24.0, sFront) * (1.0 - band(220.0, 295.0, s));
  float ridgeWave = clamp((w1 + w2) * 0.78, -1.0, 1.0) * plugEnv;

  // Size-sorted surface block diameter (m)
  float crestFactor = band(-0.25, 0.65, ridgeWave);
  float dCarapace = mix(0.75, 2.35, crestFactor);
  float dShear = 0.65;
  float dSnout = 0.18 + 0.16 * band(9.0, 18.0, sFront);
  float dMoraine = 0.60 + 0.55 * vnoise(p * 0.045);
  float bDiam = mix(dMoraine, dCarapace, bodyMask);
  bDiam = mix(bDiam, dShear, shearMask * 0.80);
  bDiam = mix(bDiam, dSnout, snoutFace * 0.94);

  FlowCoord fc;
  fc.s = s;
  fc.sFront = sFront;
  fc.n = nDist;
  fc.nNorm = nNorm;
  fc.halfW = halfW;
  fc.uArc = uArc;
  fc.tang = tang;
  fc.norm = norm;
  fc.bodyMask = bodyMask;
  fc.snoutFace = snoutFace;
  fc.shearMask = shearMask;
  fc.ridgeWave = ridgeWave;
  fc.blockDiam = bDiam;
  return fc;
}

struct TerrainSample {
  float h;
  float valleyH;
  float tongueH;
  float shearFurrow;
  float snoutChutes;
  float snowMask;
  FlowCoord fc;
};

TerrainSample evalTerrainFull(vec2 p) {
  FlowCoord fc = evalFlowCoord(p);
  float an = abs(fc.nNorm);

  // --- Open Sunlit High-Alpine Glacial Valley & Jagged Dark Granite Horizon Peaks ---
  // Broad valley floor rising gently up-valley so sunlight floods the entire rock glacier tongue!
  float floorSlope = 0.088 * max(0.0, p.y + 70.0) + 0.00010 * sq(max(0.0, p.y - 80.0));
  float moraineBench = 3.0 * fbm4(p * 0.015) + 1.15 * fbm3(p * 0.052);

  // Wide flanking valley slopes starting 88m outside the tongue margins; moderate height so cobalt sky opens above!
  float wallClear = fc.halfW + 88.0;
  float wallDist = max(0.0, abs(fc.n) - wallClear);
  float sideScale = (fc.n < 0.0) ? 0.36 : 0.62;
  float wallRise = sideScale * pow(wallDist * 0.0036, 1.38)
                 * (82.0 + 115.0 * ridge(p * 0.0032 + vec2(1.7, -0.9)));

  // Dramatic jagged alpine cirque headwall & horizon peaks set well back (z > 320m)
  // Capped cleanly so jagged granite arêtes silhouette against deep cobalt alpine sky & clouds!
  float headDist = max(0.0, p.y - 310.0);
  float peakArret = ridge(p * 0.0020 + vec2(2.3, -1.1))
                  + 0.45 * ridge(R * p * 0.0046 + vec2(5.1, 1.9))
                  + 0.20 * ridge(p * 0.0096 - vec2(1.7, 3.8));
  float headEnv = sat(headDist / 520.0);
  float headRise = pow(headEnv, 1.25) * (55.0 + 185.0 * pow(sat(peakArret * 0.64), 1.35));
  // Subtle cirque talus feeder cones spilling into the upper rock glacier root zone (s > 175m)
  float couloir = ridge(vec2(fc.s * 0.032, wallDist * 0.018));
  float wallCouloir = band(30.0, 180.0, wallDist) * 10.0 * (couloir - 0.5) * sideScale;
  float rootTalus = band(165.0, 275.0, fc.s) * exp(-sq(max(0.0, abs(fc.n) - fc.halfW * 0.75) / 68.0))
                  * (10.0 + 14.0 * fbm3(p * 0.022));

  // Low outwash bars and incised braids continue around the depositional toe.
  float apron = exp(-sq((fc.s + 8.0) / 95.0));
  float braidX = fc.n + 20.0 * sin(0.021 * fc.s + 0.4) + 8.0 * sin(0.052 * fc.s);
  float braid = exp(-sq((braidX - 53.0) / 6.0)) + 0.75 * exp(-sq((braidX + 49.0) / 7.0));
  float valleyH = floorSlope + moraineBench + wallRise + headRise + wallCouloir + rootTalus
                + apron * (2.1 * fbm3(p * 0.037) - 2.5 * braid);

  // --- Bare Rock Glacier Tongue ---
  // Several coalescing debris lobes share a low flank skirt. Differential runout
  // leaves local shoulders and aprons instead of a constant-height lateral wall.
  float side = fc.nNorm;
  float runout = 1.0 + 0.22 * sin(fc.s * 0.053 + side * 2.6)
                     + 0.13 * sin(fc.s * 0.087 - side * 1.7);
  float flankNoise = fbm3(p * 0.040) - 0.5;
  float flank = max(0.0, 1.0 - pow(clamp(an / (1.30 + 0.13 * flankNoise), 0.0, 1.0), 1.7));
  float front = band(-12.0 * runout, 28.0, fc.sFront + 6.0 * flankNoise);
  float upper = 1.0 - band(215.0, 325.0, fc.s);
  float baseThickness = (12.0 + 7.0 * band(12.0, 150.0, fc.s)) * front * flank * upper;
  float spur = exp(-sq((side - 0.65 * sin(fc.s * 0.031)) / 0.51));
  float crestGain = (3.3 + 2.5 * spur) * (0.78 + 0.22 * sin(fc.s * 0.064));
  float heapBreak = 2.8 * (fbm3(p * 0.065) - 0.5) * fc.bodyMask;
  float ridgesH = fc.ridgeWave * crestGain + heapBreak;

  float shearLevee = 2.1 * fc.shearMask;
  float shearFurrow = exp(-sq((an - 0.76) / 0.078)) * band(15.0, 40.0, fc.sFront) * (1.0 - band(225.0, 300.0, fc.s));
  float furrowCut = -2.65 * shearFurrow;

  // Natural irregular raveled scree chutes on the steep lobate snout
  float chuteWarp = 1.4 * (fbm3(p * 0.055) - 0.5);
  float snoutChutes = fc.snoutFace * (1.0 - ridge(vec2(fc.n * 0.14 + chuteWarp, fc.sFront * 0.045)));
  float chuteRelief = -1.55 * snoutChutes;

  // Angular multi-scale talus roughness baked into heightfield
  float microScale = mix(0.26, 0.88, sat(fc.blockDiam / 2.2));
  float blockRelief = (0.45 + 0.65 * fc.bodyMask) * (fbm3(p * (0.44 / microScale)) - 0.45);

  float tongueH = max(0.0, baseThickness + ridgesH + shearLevee + furrowCut + chuteRelief) + blockRelief;

  // Crisp perennial alpine snow strips nestled in deep arcuate compression furrows, shear troughs & cirque gullies
  float furrowSnow = band(-0.18, -0.74, fc.ridgeWave) * band(14.0, 42.0, fc.sFront) * (0.52 + 0.48 * fbm3(p * 0.075));
  float shearSnow  = shearFurrow * band(0.38, 0.76, fbm3(p * 0.065 + 3.1)) * 0.66;
  float cirqueSnow = band(128.0, 235.0, valleyH + 38.0 * (fbm3(p * 0.009) - 0.5)) * band(0.48, 0.82, fbm3(p * 0.016 + 5.2));
  float snowMask = sat(max(max(furrowSnow * (0.34 + 0.63 * band(0.39, 0.67, fbm3(p * 0.055))), shearSnow), cirqueSnow * 0.88));

  TerrainSample ts;
  ts.h = valleyH + tongueH;
  ts.valleyH = valleyH;
  ts.tongueH = tongueH;
  ts.shearFurrow = shearFurrow;
  ts.snoutChutes = snoutChutes;
  ts.snowMask = snowMask;
  ts.fc = fc;
  return ts;
}

float height(vec2 p) {
  return evalTerrainFull(p).h;
}

// --- Deterministic 3D Faceted Angular Rock Boulders (Procedural Instancing Analog) ---
// Bounded 2D grid DDA intersecting exact analytical 12-plane beveled convex rock polyhedra
// deeply embedded in the terrain surface and sized directly by flow-sorted blockDiam.
const float BLK_CELL = 3.1;

struct BlockInfo {
  bool exists;
  vec3 center;
  float groundY;
  float radius;
  float diam;
  float seed;
  vec2 alignDir;
  float lichen;
  float onBody;
};

BlockInfo getBlockInCell(vec2 cid) {
  BlockInfo bi;
  bi.exists = false;
  vec3 h = hash32(cid * 1.19 + vec2(11.7, 37.3));
  vec2 xz = (cid + 0.14 + 0.72 * h.xy) * BLK_CELL;

  if (length(xz - vec2(-78.0, -104.0)) < 6.0) return bi;
  if (length(xz - vec2(-28.0,   -4.0)) < 4.5) return bi;

  TerrainSample ts = evalTerrainFull(xz);
  // Natural boulder-field clustering on foreground moraine; dense megablocks on carapace crests & lateral levees
  float moraineCluster = band(0.36, 0.74, fbm3(xz * 0.048 + vec2(2.3, -4.1)));
  float baseProb = mix(0.44 * moraineCluster, 0.86, ts.fc.bodyMask);
  float prob = baseProb * band(0.34, 0.86, ts.fc.blockDiam) * (1.0 - 0.88 * ts.fc.snoutFace) * (1.0 - 0.84 * ts.snowMask);
  if (h.z > prob) return bi;

  bi.exists = true;
  bi.diam = ts.fc.blockDiam * (0.72 + 0.56 * hash12(cid + vec2(53.1, 19.4)));
  bi.radius = clamp(bi.diam * 0.48, 0.24, 1.32);
  bi.groundY = ts.h;
  // Embed deeply into the talus carapace (only upper angular half protrudes -> zero floating!)
  bi.center = vec3(xz.x, ts.h + bi.radius * 0.14, xz.y);
  bi.seed = h.z * 41.0 + h.x * 17.0;
  float randAng = h.y * TAU;
  vec2 randDir = vec2(cos(randAng), sin(randAng));
  bi.alignDir = normalize(mix(randDir, ts.fc.tang, ts.fc.shearMask * 0.84));
  bi.lichen = sat((0.45 + 0.55 * ts.fc.bodyMask) * (1.0 - ts.fc.snoutFace) * (0.45 + 0.55 * h.x));
  bi.onBody = ts.fc.bodyMask;
  return bi;
}

// Analytical ray vs 12-plane (6-slab) beveled irregular angular gneiss polyhedron (zero cube silhouettes!)
bool intersectRockBlock(vec3 ro, vec3 rd, BlockInfo bi, float tMax,
                        out float hitT, out vec3 hitN) {
  hitT = tMax;
  vec3 oc = ro - bi.center;
  float b = dot(oc, rd);
  float rBound = bi.radius * 1.42;
  float disc = b * b - (dot(oc, oc) - rBound * rBound);
  if (disc < 0.0) return false;
  float sqd = sqrt(disc);
  float tNear = max(0.05, -b - sqd);
  float tFar = min(tMax, -b + sqd);
  if (tNear >= tFar) return false;

  vec2 d0 = bi.alignDir;
  vec2 d1 = vec2(-d0.y, d0.x);
  float tiltX = 0.34 * sin(bi.seed * 1.7);
  float tiltZ = 0.34 * cos(bi.seed * 2.3);

  // 6 slab pairs: 1 flattened top/bottom cleavage + 3 asymmetric fracture walls + 2 upper shoulder bevels
  vec3 axes[6];
  axes[0] = normalize(vec3(tiltX, 1.0, tiltZ));
  axes[1] = normalize(vec3(d0.x, 0.30 * sin(bi.seed * 3.1), d0.y));
  axes[2] = normalize(vec3(d1.x * 0.84 + d0.x * 0.54, 0.32 * cos(bi.seed * 4.3), d1.y * 0.84 + d0.y * 0.54));
  axes[3] = normalize(vec3(d1.x * 0.78 - d0.x * 0.62, -0.30 * sin(bi.seed * 5.7), d1.y * 0.78 - d0.y * 0.62));
  axes[4] = normalize(vec3(d0.x * 0.70 + d1.x * 0.25, 0.66, d0.y * 0.70 + d1.y * 0.25));
  axes[5] = normalize(vec3(-d0.x * 0.32 + d1.x * 0.68, 0.64, -d0.y * 0.32 + d1.y * 0.68));

  float ext[6];
  ext[0] = bi.radius * (0.34 + 0.18 * fract(bi.seed * 0.71)); // flattened platy gneiss slab
  ext[1] = bi.radius * (0.94 + 0.34 * fract(bi.seed * 0.37));
  ext[2] = bi.radius * (0.78 + 0.28 * fract(bi.seed * 0.53));
  ext[3] = bi.radius * (0.74 + 0.30 * fract(bi.seed * 0.89));
  ext[4] = bi.radius * (0.62 + 0.18 * fract(bi.seed * 0.29)); // angled upper shoulder chamfer
  ext[5] = bi.radius * (0.60 + 0.20 * fract(bi.seed * 0.61)); // second cross-shoulder chamfer

  float t0 = tNear, t1 = tFar;
  vec3 bestN = vec3(0.0, 1.0, 0.0);
  bool hitSlab = false;

  for (int i = 0; i < 6; i++) {
    vec3 ax = axes[i];
    float denom = dot(rd, ax);
    float num = dot(oc, ax);
    float e = ext[i];
    if (abs(denom) < 1e-5) {
      if (abs(num) > e) return false;
      continue;
    }
    float invD = 1.0 / denom;
    float ta = (-e - num) * invD;
    float tb = ( e - num) * invD;
    vec3 nNear = -ax;
    if (ta > tb) {
      float tmp = ta; ta = tb; tb = tmp;
      nNear = ax;
    }
    if (ta > t0) {
      t0 = ta;
      bestN = nNear;
      hitSlab = true;
    }
    t1 = min(t1, tb);
    if (t0 >= t1) return false;
  }

  if (!hitSlab || t0 <= 0.05 || t0 >= tMax) return false;
  hitT = t0;
  hitN = bestN;
  return true;
}

bool traceRockBlocks(vec3 ro, vec3 rd, float maxT, int maxCells, float maxDist,
                     out float outT, out vec3 outN, out BlockInfo outBi) {
  outT = min(maxT, maxDist);
  outN = vec3(0.0, 1.0, 0.0);
  outBi.exists = false;
  if (outT <= 0.1) return false;

  vec2 invDir = 1.0 / (abs(rd.xz) + vec2(1e-6));
  vec2 stepDir = vec2(rd.x >= 0.0 ? 1.0 : -1.0, rd.z >= 0.0 ? 1.0 : -1.0);
  vec2 pos = ro.xz / BLK_CELL;
  vec2 cell = floor(pos);
  vec2 tDelta = BLK_CELL * invDir;
  vec2 tSide = vec2(
    (rd.x >= 0.0 ? (cell.x + 1.0 - pos.x) : (pos.x - cell.x)) * BLK_CELL * invDir.x,
    (rd.z >= 0.0 ? (cell.y + 1.0 - pos.y) : (pos.y - cell.y)) * BLK_CELL * invDir.y
  );

  bool hitAny = false;
  float tCell = 0.0;
  for (int i = 0; i < 52; i++) {
    if (i >= maxCells || tCell > outT) break;
    vec3 pApprox = ro + rd * (tCell + 0.5 * BLK_CELL);
    BlockInfo bi = getBlockInCell(cell);
    if (bi.exists && abs(pApprox.y - bi.center.y) < bi.radius * 3.4 + 2.8) {
      float ht; vec3 hn;
      if (intersectRockBlock(ro, rd, bi, outT, ht, hn)) {
        outT = ht;
        outN = hn;
        outBi = bi;
        hitAny = true;
      }
    }
    if (tSide.x < tSide.y) {
      tCell = tSide.x;
      tSide.x += tDelta.x;
      cell.x += stepDir.x;
    } else {
      tCell = tSide.y;
      tSide.y += tDelta.y;
      cell.y += stepDir.y;
    }
  }
  return hitAny;
}

// --- High-Alpine Cobalt Sky & Cirrus/Lenticular Clouds (Seamless 3.0s Loop) ---
vec3 skyColor(vec3 v, vec3 sun, float loopAng, bool neutral, float skySunGain) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = neutral ? vec3(0.22) : vec3(0.048, 0.155, 0.42);
  vec3 horizon = neutral ? vec3(0.74) : mix(vec3(0.58, 0.70, 0.84), vec3(0.96, 0.80, 0.60), pow(max(s, 1e-6), 2.4));
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.45));
  if (!neutral) {
    col += vec3(0.42, 0.27, 0.13) * pow(max(s, 1e-6), 5.5) * (1.0 - 0.55 * sat(y)) * skySunGain;
  }

  vec2 drift = vec2(0.105 * cos(loopAng), 0.055 * sin(loopAng));
  vec2 q = v.xz / (y + 0.082) + drift;
  q = R * q * vec2(0.58, 1.52) + vec2(21.0, 7.0);
  float cloud = 0.64 * fbm4(q * 0.72) + 0.24 * fbm3(q * 2.5 + 3.2) + 0.12 * vnoise(q * 8.4);
  float cLit = 0.64 * fbm4((q + sun.xz * 0.10) * 0.72) + 0.24 * fbm3((q + sun.xz * 0.10) * 2.5 + 3.2);
  float vapor = band(0.49, 0.72, cloud) * band(0.02, 0.17, y);
  float lit = sat(0.52 + 1.9 * (cloud - cLit) + 0.35 * sq(s));
  vec3 cShadow = neutral ? vec3(0.46) : vec3(0.42, 0.52, 0.66);
  vec3 cBright = neutral ? vec3(0.86) : vec3(1.16, 1.05, 0.92);
  col = mix(col, mix(cShadow, cBright, lit), vapor * 0.85);

  if (!neutral) {
    col += vec3(0.38, 0.28, 0.16) * pow(max(s, 1e-6), 28.0) * skySunGain;
    col += vec3(1.30, 1.12, 0.86) * band(0.9994, 0.99995, s) * skySunGain;
  }
  return col;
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

// Size-sorted angular talus clast mosaic & cleavage normals (Nyquist-faded)
vec4 angularClasts(vec2 q, float diam, float px) {
  float dEff = max(diam, 0.08);
  float fade = 1.0 - band(0.12, 0.82, px / dEff);
  if (fade <= 0.001) return vec4(0.0);
  vec3 v = voronoi2(q / dEff);
  float crevice = 1.0 - band(0.02, 0.17, v.y);
  float facet = (v.z - 0.5) * 1.05 + 0.40 * (vnoise(q / dEff * 3.1) - 0.5);
  // Per-cell faceted tilt direction
  float ang = v.z * TAU;
  vec2 tilt = vec2(cos(ang), sin(ang)) * (1.0 - crevice) * fade;
  return vec4(facet * fade, crevice * fade, tilt.x, tilt.y);
}

void main() {
  int camMode = (uCamMode != 0) ? uCamMode : uView;
  bool neutral = (uLightMode == 1);
  bool refMode = (uReference != 0);

  // Exact seamless 3.0s loop
  float phase = mod(uTime, 3.0) / 3.0;
  float loopAng = TAU * phase;

  // --- Camera Presets (world metres, +Y up) ---
  vec3 eye, look;
  if (camMode == 1) {
    // Close-up: perched above the left shoulder of the snout brow looking directly across
    // 3D faceted carapace megablocks, lateral shear furrow, first curved compression ridges & snout drop
    vec2 eXZ = vec2(-28.0, -4.0);
    vec2 lXZ = vec2( 16.0, 48.0);
    eye  = vec3(eXZ.x, height(eXZ) + 19.5, eXZ.y);
    look = vec3(lXZ.x, height(lXZ) +  1.5, lXZ.y);
  } else if (camMode == 2) {
    // Reverse vantage: high up-valley looking down-flow over the entire curved rock glacier tongue & snout
    vec2 eXZ = vec2(32.0, 195.0);
    vec2 lXZ = vec2(-4.0,  -8.0);
    eye  = vec3(eXZ.x, height(eXZ) + 46.0, eXZ.y);
    look = vec3(lXZ.x, height(lXZ) +  4.0, lXZ.y);
  } else {
    // Hero 3/4 panoramic alpine vantage framing the FULL lobate snout toe contact against the moraine ->
    // bold sunlit downstream-curving transverse compression ridges & snow-accented furrows ->
    // lateral shear margins -> jagged dark granite alpine cirque peaks & crisp cobalt sky!
    vec2 eXZ = vec2(-78.0, -104.0);
    vec2 lXZ = vec2( 10.0,   62.0);
    eye  = vec3(eXZ.x, max(height(eXZ) + 44.0, 54.0), eXZ.y);
    look = vec3(lXZ.x, height(lXZ) + 11.0, lXZ.y);
  }

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  vec3 rd = normalize(fwd + 0.50 * (uv.x * right + uv.y * up));

  // --- Lighting Modes (sun raking cleanly across the open sunlit alpine valley!) ---
  int effLight = (uLightMode != 0) ? uLightMode : uLight;
  vec3 sun, sunCol, skyAmb, bounceCol;
  if (neutral) {
    sun = normalize(vec3(-0.74, 0.46, -0.49));
    sunCol = vec3(1.58);
    skyAmb = vec3(0.32);
    bounceCol = vec3(0.22);
  } else if (effLight == 2) {
    // Grazing low afternoon alpine sun raking sharply across every compression ridge crest!
    sun = normalize(vec3(-0.84, 0.26, -0.48));
    sunCol = vec3(2.48, 1.62, 0.92);
    skyAmb = vec3(0.17, 0.29, 0.52);
    bounceCol = vec3(0.19, 0.17, 0.14);
  } else if (effLight == 3) {
    // Backlit cirque rim light glowing over the distant alpine peaks
    sun = normalize(vec3(0.28, 0.34, 0.90));
    sunCol = vec3(2.26, 1.72, 1.18);
    skyAmb = vec3(0.19, 0.30, 0.52);
    bounceCol = vec3(0.18, 0.18, 0.17);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(-0.34, 0.85, -0.40));
    sunCol = vec3(1.88, 1.84, 1.76);
    skyAmb = vec3(0.22, 0.34, 0.56);
    bounceCol = vec3(0.19, 0.19, 0.18);
  } else {
    // Hero crisp golden-afternoon alpine light raking sharply across every compression ridge & lobate snout
    sun = normalize(vec3(-0.78, 0.38, -0.50));
    sunCol = vec3(2.38, 1.82, 1.24);
    skyAmb = vec3(0.16, 0.28, 0.54);
    bounceCol = vec3(0.18, 0.16, 0.14);
  }

  // --- Primary Terrain Raymarch ---
  float t = 0.0, lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 620.0;
  if (eye.y > ceiling) {
    t = (rd.y < 0.0) ? (eye.y - ceiling) / -rd.y : FAR + 1.0;
  }

  int maxSteps = refMode ? 960 : 480;
  float stepMul = refMode ? 0.52 : 0.90;
  for (int i = 0; i < 960; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minSt = max(0.02, t * (refMode ? 0.0012 : 0.0022));
    float bound = gap / (0.18 + max(0.0, -rd.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(rd.xz));
    t += max(minSt, min(bound * stepMul, FAR * 0.014));
  }

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * rd;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
  }

  // --- 3D Faceted Surface Blocks DDA Pass (procedural instancing analog, clamped by terrain hit) ---
  float blkT;
  vec3 blkN;
  BlockInfo blkInfo;
  bool blkHit = false;
  float blkMaxRange = refMode ? 175.0 : 130.0;
  int blkMaxCells = refMode ? 52 : 38;
  if (uDebug != 1) {
    blkHit = traceRockBlocks(eye, rd, hit ? t : FAR, blkMaxCells, blkMaxRange, blkT, blkN, blkInfo);
  }

  // Seamless 3.0s drifting high-altitude cloud shadow sweep across the sunlit alpine valley
  vec2 cloudShift = vec2(34.0 * cos(loopAng), 22.0 * sin(loopAng));

  vec3 color = skyColor(rd, sun, loopAng, neutral, neutral ? 0.25 : 1.0);

  if (blkHit) {
    vec3 p = eye + blkT * rd;
    vec2 q = p.xz;
    float footprint = max(0.0005, blkT / max(1.0, uResolution.y));

    float grain = fbm3(p.xz * 2.4 + p.y * 2.1 + blkInfo.seed);
    float vein = 1.0 - abs(2.0 * vnoise(p.xz * 4.8 - p.y * 3.4 + blkInfo.seed) - 1.0);
    // Match rock glacier gneiss carapace & dark alpine moraine palette (zero bright white cubes!)
    vec3 moraineRock = mix(vec3(0.115, 0.125, 0.145), vec3(0.24, 0.24, 0.245), grain);
    vec3 weathRock   = mix(vec3(0.125, 0.110, 0.100), vec3(0.27, 0.20, 0.145), grain);
    vec3 alb = mix(moraineRock, weathRock, sat(blkInfo.onBody * 0.85 + blkInfo.lichen * 0.35));
    float topFace = band(0.32, 0.76, blkN.y);
    vec3 lichenCol = mix(vec3(0.26, 0.22, 0.115), vec3(0.21, 0.23, 0.125), fract(blkInfo.seed * 0.43));
    alb = mix(alb, lichenCol, topFace * blkInfo.lichen * band(0.38, 0.78, grain) * 0.58);
    alb *= 0.84 + 0.28 * vein;

    // Strong basal talus-contact ambient occlusion where boulder meets terrain surface
    float baseAO = 0.52 + 0.48 * band(-0.12, 0.45 * blkInfo.radius, p.y - blkInfo.groundY);

    float fFade = 1.0 - band(0.06, 0.58, footprint / 0.18);
    vec3 N = normalize(blkN + fFade * 0.24 * vec3(
      fbm3(p.xz * 6.5 + blkInfo.seed) - 0.5,
      0.0,
      fbm3(p.xz * 6.5 + 7.3 + blkInfo.seed) - 0.5
    ));

    float vis = 1.0;
    float reach = 0.22;
    vec3 sOrig = p + N * 0.06;
    for (int i = 0; i < 40; i++) {
      vec3 a = sOrig + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.0 * g / reach);
      if (vis < 0.005 || reach > 220.0) break;
      reach += clamp(g * 0.55, 0.12 + 0.05 * reach, 1.6 + 0.20 * reach);
    }
    vis = sat(vis);
    float cShad = 0.76 + 0.24 * band(0.28, 0.74, fbm3((q + cloudShift) * 0.0052));
    float nd = max(dot(N, sun), 0.0);
    vec3 halfV = normalize(sun - rd);
    float spec = pow(max(dot(N, halfV), 0.0), 32.0) * vis * nd * 0.18 * baseAO;

    vec3 surfAlb = neutral ? vec3(dot(alb, vec3(0.2126, 0.7152, 0.0722))) : alb;
    vec3 illum = skyAmb * (0.44 + 0.56 * N.y) * baseAO
               + bounceCol * (0.50 - 0.50 * N.y) * baseAO
               + sunCol * nd * vis * cShad * (0.65 + 0.35 * baseAO);
    color = surfAlb * illum + sunCol * spec * cShad;

    float haze = 1.0 - exp(-blkT / HAZE);
    vec3 fogCol = mix(skyColor(vec3(rd.x, 0.04, rd.z), sun, loopAng, neutral, 0.65),
                      neutral ? vec3(0.58) : vec3(0.50, 0.61, 0.76), 0.28);
    color = mix(color, fogCol, haze);

    if (uDebug == 2) {
      float shade = 0.45 + 0.55 * sat(dot(N, sun) * 0.7 + 0.3);
      float sNorm = sat((blkInfo.diam - 0.2) / 2.2);
      vec3 szCol = mix(vec3(0.95, 0.75, 0.12), vec3(0.98, 0.18, 0.14), sNorm);
      color = mix(szCol, vec3(1.0), 0.24) * shade;
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    TerrainSample ts = evalTerrainFull(q);
    FlowCoord fc = ts.fc;
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float eps = max(0.036, footprint * (refMode ? 0.52 : 0.82));

    float hx = height(q + vec2(eps, 0.0)) - height(q - vec2(eps, 0.0));
    float hz = height(q + vec2(0.0, eps)) - height(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    float nBroad = fbm4(q * 0.015);
    float nMed   = fbm3(q * 0.078);

    // --- Distinct Bare High-Alpine Rock Materials ---
    // 1. Cirque Bedrock & Moraine Scree (rich dark charcoal-indigo granodiorite + warm iron-oxide gneiss bands)
    float strata = ridge(vec2(q.x * 0.018 + p.y * 0.014, p.y * 0.036 + 1.5 * nBroad));
    float ironBand = band(0.48, 0.82, fbm3(q * 0.014 + vec2(-3.2, 4.7)));
    vec3 bedrock = mix(vec3(0.072, 0.088, 0.122), vec3(0.22, 0.225, 0.24), 0.50 * nBroad + 0.50 * strata);
    bedrock = mix(bedrock, vec3(0.23, 0.165, 0.115), ironBand * 0.44);
    // Warm sunlit ochre-slate outwash cobble streaks on the proglacial valley floor
    float floorZone = 1.0 - band(18.0, 75.0, p.y);
    bedrock = mix(bedrock, vec3(0.19, 0.175, 0.155), floorZone * band(0.38, 0.74, nMed) * 0.45);

    // 2. Rock Glacier Weathered Megablock Carapace (warm iron-oxide gneiss + olive-gold alpine lichen patina)
    vec3 caraDark = vec3(0.135, 0.125, 0.12);
    vec3 caraRust = vec3(0.35, 0.245, 0.165);
    vec3 caraLich = vec3(0.28, 0.28, 0.15);
    vec3 carapace = mix(caraDark, caraRust, band(0.24, 0.76, nMed));
    carapace = mix(carapace, caraLich, band(0.40, 0.78, fbm3(q * 0.11 + 4.1)) * band(0.42, 0.85, N.y) * 0.52);
    // Darker shaded fine-gravel crevices in deep compression furrows
    float furrowDark = band(0.0, -0.78, fc.ridgeWave) * fc.bodyMask;
    carapace *= 1.0 - 0.34 * furrowDark;

    // 3. Lateral Shear Margins (crushed blue-gray aligned granite slabs)
    vec3 shearRock = mix(vec3(0.17, 0.18, 0.205), vec3(0.31, 0.285, 0.25), nMed);
    carapace = mix(carapace, shearRock, fc.shearMask * 0.65);

    // 4. Steep Lobate Snout Apron (distinct freshly raveled cool granite-gray/buff talus, damp toe seepage)
    vec3 snoutFresh = mix(vec3(0.21, 0.22, 0.24), vec3(0.36, 0.33, 0.29), nMed);
    snoutFresh *= 0.78 + 0.30 * (1.0 - ts.snoutChutes);
    float toeDamp = (1.0 - band(0.5, 6.2, fc.sFront)) * fc.snoutFace;
    snoutFresh *= 1.0 - 0.28 * toeDamp;

    vec3 albedo = mix(bedrock, carapace, band(0.01, 0.78, fc.bodyMask + 0.16 * (nMed - 0.5)));
    albedo = mix(albedo, snoutFresh, band(0.05, 0.85, fc.snoutFace) * (0.52 + 0.32 * nMed));

    // Size-sorted multi-scale angular Voronoi clast mosaic & faceted normal tilt!
    vec4 cl1 = angularClasts(q, fc.blockDiam, footprint);
    vec4 cl2 = angularClasts(q + 5.7, fc.blockDiam * 0.45, footprint);
    float clStrength = mix(0.55, 1.0, max(fc.bodyMask, fc.snoutFace));
    albedo *= 0.90 + (0.26 * cl1.x + 0.13 * cl2.x) * clStrength;
    albedo *= 1.0 - 0.36 * max(cl1.y, 0.62 * cl2.y) * clStrength * (1.0 - 0.65 * ts.snowMask);

    // Crisp perennial alpine snow patches in deep arcuate furrows & high cirque benches
    vec3 snowCol = vec3(0.86, 0.90, 0.96);
    float snowFlat = ts.snowMask * mix(band(0.60, 0.84, N.y), band(0.45, 0.76, N.y), fc.bodyMask);
    albedo = mix(albedo, snowCol, snowFlat);

    // Combine faceted angular clast tilt + fine rock fracture micro-normals (calm on proglacial valley floor)
    float bScale = clamp(fc.blockDiam * 0.52, 0.16, 0.90);
    float bFade = 1.0 - band(0.10, 0.78, footprint / bScale);
    vec2 clTilt = (0.34 * cl1.zw + 0.18 * cl2.zw) * (1.0 - snowFlat) * mix(0.32, 1.0, max(fc.bodyMask, fc.snoutFace));
    if (bFade > 0.001) {
      vec2 bp = q / bScale;
      float bx = vnoise(bp + vec2(0.14, 0.0)) - vnoise(bp - vec2(0.14, 0.0));
      float bz = vnoise(bp + vec2(0.0, 0.14)) - vnoise(bp - vec2(0.0, 0.14));
      float bAmp = mix(0.36, 0.10, snowFlat) * mix(0.55, 1.0, max(fc.bodyMask, fc.snoutFace)) * bFade;
      N = normalize(N + vec3(bx * bAmp + clTilt.x, 0.0, bz * bAmp + clTilt.y));
    }

    // Soft terrain self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.28;
    vec3 sOrig = p + N * 0.09;
    for (int i = 0; i < 52; i++) {
      vec3 a = sOrig + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.5 * g / reach);
      if (vis < 0.005 || reach > 340.0) break;
      reach += clamp(g * 0.52, 0.14 + 0.045 * reach, 1.8 + 0.20 * reach);
    }
    vis = sat(vis);

    float cShad = 0.76 + 0.24 * band(0.28, 0.74, fbm3((q + cloudShift) * 0.0052));
    float nd = max(dot(N, sun), 0.0);
    vec3 halfV = normalize(sun - rd);
    float specPow = mix(24.0, 48.0, snowFlat);
    float specGain = mix(0.16, 0.36, snowFlat);
    float spec = pow(max(dot(N, halfV), 0.0), specPow) * vis * nd * specGain * cShad;

    vec3 surfAlb = neutral ? vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))) : albedo;
    vec3 illum = skyAmb * (0.45 + 0.55 * N.y)
               + bounceCol * (0.50 - 0.50 * N.y)
               + sunCol * nd * vis * cShad;
    color = surfAlb * illum + sunCol * spec;

    // Optional uOpen subtle flow-coordinate contour overlay
    float openAmt = band(0.2, 0.6, uOpen);
    if (openAmt > 0.001 && uDebug == 0) {
      float arcLine = 1.0 - band(0.0, 0.08, abs(fract(fc.uArc / 16.0) - 0.5));
      float strLine = 1.0 - band(0.0, 0.07, abs(fract(fc.nNorm * 5.0) - 0.5));
      float inTongue = band(0.10, 0.38, fc.bodyMask);
      vec3 ov = mix(color, vec3(0.98, 0.58, 0.14), arcLine * inTongue * 0.62 * openAmt);
      ov = mix(ov, vec3(0.18, 0.85, 0.96), strLine * inTongue * 0.45 * openAmt);
      ov = mix(ov, vec3(0.96, 0.22, 0.62), fc.shearMask * 0.50 * openAmt);
      color = ov;
    }

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(skyColor(vec3(rd.x, 0.04, rd.z), sun, loopAng, neutral, 0.65),
                      neutral ? vec3(0.58) : vec3(0.50, 0.61, 0.76), 0.28);
    color = mix(color, fogCol, haze);

    // --- Diagnostics ---
    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * sat(dot(N, sun) * 0.75 + 0.25);
      float inTongue = band(0.06, 0.30, fc.bodyMask);
      float arcLine = 1.0 - band(0.0, 0.09, abs(fract(fc.uArc / 16.0) - 0.5));
      float strLine = 1.0 - band(0.0, 0.08, abs(fract(fc.nNorm * 4.0) - 0.5));
      float sNorm = sat(fc.s / 230.0);

      vec3 outsideCol = vec3(0.24, 0.27, 0.33);
      vec3 flowBase = mix(vec3(0.92, 0.38, 0.10), vec3(0.14, 0.62, 0.78), sNorm);
      flowBase = mix(flowBase, vec3(0.22, 0.95, 1.00), strLine * 0.62);
      flowBase = mix(flowBase, vec3(1.00, 0.88, 0.25), arcLine * 0.72);
      flowBase = mix(flowBase, vec3(0.96, 0.16, 0.68), fc.shearMask * 0.85);
      flowBase = mix(flowBase, vec3(1.00, 0.94, 0.52), fc.snoutFace * 0.75);

      color = mix(outsideCol, flowBase, inTongue) * shade;
    } else if (uDebug == 2) {
      float shade = 0.45 + 0.55 * sat(dot(N, sun) * 0.7 + 0.3);
      float dNorm = sat((fc.blockDiam - 0.18) / 2.1);
      vec3 szCol = mix(vec3(0.16, 0.46, 0.88), vec3(0.28, 0.78, 0.38), band(0.0, 0.45, dNorm));
      szCol = mix(szCol, vec3(0.94, 0.68, 0.16), band(0.35, 0.78, dNorm));
      szCol = mix(szCol, vec3(0.90, 0.22, 0.14), band(0.68, 1.0, dNorm));
      if (snowFlat > 0.45) szCol = vec3(0.80, 0.90, 0.98);
      float distRing = 1.0 - band(0.0, 0.04, abs(fract(t / 40.0) - 0.5));
      szCol = mix(szCol, vec3(0.96), distRing * 0.28);
      color = szCol * shade;
    }
  } else if (uDebug == 1) {
    color = vec3(0.14, 0.18, 0.26);
  } else if (uDebug == 2) {
    color = vec3(0.10, 0.14, 0.20);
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
