#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-48-heather-burn-age-mosaic
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// 2D grid traversal follows Amanatides & Woo, "A Fast Voxel Traversal Algorithm for Ray Tracing" (1987).
// Voronoi 2nd-closest border distance follows Inigo Quilez, "Voronoi Edges" (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Rolling gritstone moorland with rotational heather (Calluna vulgaris) burn-age mosaic:
// non-axis-aligned domain-warped Voronoi burn patches using a C-infinity 9-cell soft-Voronoi
// partition of unity (eliminating triple-junction cliffs while producing ragged fire-edge clump
// mixing), angular horizontally bedded Millstone Grit crags, four distinct age-driven canopy
// profiles (charred pioneer regrowth -> compact building cushions -> billowing mature purple-russet
// woody domes -> collapsed senescent mats with pale-lichen & golden Molinia gaps), and an obliquely
// rotated near-field DDA pass intersecting explicit 3D floral heather sprigs, charred stick-stubs,
// and swaying gap grass (extended in uReference).
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless moorland breeze & cloud-dapple loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = late-summer peak purple bloom; > 0.5 = late-autumn russet flush
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up macro on fire-edge mixing & crown profiles
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain march + extended explicit near-field 3D sprig/crown detail
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 680.0;
const float HAZE  = 520.0;
const float CELL  = 1.40; // obliquely rotated near-field 3D crown/sprig DDA cell (m)
const float PATCH_SCALE = 23.0; // mean organic burn-patch span (m)

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 ROT_MOSAIC = mat2(0.8387, 0.5446, -0.5446, 0.8387); // ~33 deg oblique non-axis-aligned frame
const mat2 ROT_DDA     = mat2(0.8910, 0.4540, -0.4540, 0.8910);
const mat2 ROT_DDA_INV = mat2(0.8910, -0.4540, 0.4540, 0.8910);

// Built-in camera presets (Y offsets added to local terrain elevation)
const vec3 EYE     = vec3(-7.0, 3.65, 29.0);
const vec3 LOOK    = vec3(5.5, 4.00, -34.0);
const vec3 CLOSE   = vec3(-1.4, 1.50, 16.4);
const vec3 CLOOK   = vec3(2.6, 0.35, 6.2);
const vec3 REVERSE = vec3(13.5, 6.4, -26.0);
const vec3 RLOOK   = vec3(-4.5, 2.0, 22.0);

const vec3 SUN_HERO = vec3(-0.79, 0.29, -0.54);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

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
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fb2(vec2 p) {
  return 0.67 * vnoise(p) + 0.33 * vnoise(R2 * p * 2.07 + vec2(11.3, -5.1));
}
float fb3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(R2 * p * 2.04 + vec2(13.7, -6.2))
       + 0.15 * vnoise(p * 4.17 - vec2(4.9, 8.3));
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

vec3 cushionVoronoi(vec2 p) {
  vec2 n = floor(p);
  vec2 f = p - n;
  float md1 = 8.0, md2 = 8.0;
  vec2 bestId = n;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = n + g;
      vec2 o = 0.16 + 0.68 * hash22(cid + vec2(13.1, -7.7));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md1) { md2 = md1; md1 = d; bestId = cid; }
      else if (d < md2) { md2 = d; }
    }
  }
  return vec3(sqrt(md1), sqrt(md2) - sqrt(md1), hash12(bestId + vec2(41.7, 19.3)));
}

float beckDist(vec2 p) {
  float axisZ = -20.0 + 7.2 * sin(p.x * 0.044 + 0.6) + 3.0 * cos(p.x * 0.11 - 0.4);
  return abs(p.y - axisZ);
}

// Angular, horizontally bedded & vertically fractured Millstone Grit crags with natural heather-tucked aprons
float gritstoneElevation(vec2 p, out float rockMask, out float jointCrack) {
  vec2 q1 = (p - vec2(-8.2, 15.2)) * vec2(0.84, 1.05);
  float env1 = sat(1.0 - length(q1 + 0.85 * (fb2(p * 0.35) - 0.5)) / 4.2);

  vec2 q2 = (p - vec2(24.0, -56.0)) * vec2(0.45, 0.90);
  float env2 = sat(1.0 - length(q2 + 1.8 * (fb2(p * 0.18) - 0.5)) / 10.5);

  vec2 q3 = (p - vec2(-32.0, -78.0)) * vec2(0.40, 0.92);
  float env3 = sat(1.0 - length(q3 + 2.2 * (fb2(p * 0.16) - 0.5)) / 12.5);

  float rawEnv = max(env1 * 1.65, max(env2 * 3.1, env3 * 3.6));

  vec3 jv = cushionVoronoi(ROT_MOSAIC * p * 0.48 + 0.25 * vec2(fb2(p * 0.7), fb2(p * 0.7 + 5.2)));
  jointCrack = 1.0 - band(0.015, 0.080, jv.y);

  float blockH = rawEnv * (0.78 + 0.32 * jv.z);
  float stepH = 0.48;
  float k = blockH / stepH;
  float terrace = (floor(k) + smoothstep(0.16, 0.84, fract(k))) * stepH;
  float cragRough = (0.17 * fb3(p * 1.65) + 0.10 * ridge2(p * 3.8)) * band(0.14, 0.52, rawEnv);
  // Subtle mossy talus apron lifting the perimeter so the crag merges organically without a recessed moat
  float apron = 0.22 * band(0.04, 0.34, rawEnv) * (1.0 - band(0.42, 0.75, rawEnv));
  float outcropH = max(0.0, terrace + cragRough + apron - 0.22 * jointCrack * band(0.18, 0.62, rawEnv));

  vec2 bCell = floor(p / 10.5);
  vec2 bOff = fract(p / 10.5) - (0.28 + 0.44 * hash22(bCell + vec2(17.1, 3.9)));
  float bProb = band(0.75, 0.86, hash12(bCell + vec2(41.2, -19.5))) * band(4.0, 10.0, beckDist(p));
  vec2 bp = R2 * (bOff * 10.5);
  float bBox = max(abs(bp.x), abs(bp.y) * 1.25) + 0.15 * (fb2(p * 1.5) - 0.5);
  float bRad = 0.52 + 0.48 * hash12(bCell + vec2(9.3, 62.1));
  float boulder = bProb * band(bRad, bRad * 0.38, bBox) * (0.42 + 0.28 * hash12(bCell + 3.0));

  float totalH = outcropH + boulder;
  rockMask = sat(band(0.26, 0.56, outcropH) + band(0.14, 0.30, boulder));
  return totalH;
}

// Map Voronoi cell coordinates to deterministic 4-stage burn age in [0, 1]
int cellStage(vec2 cid) {
  float h = hash12(cid * 1.13 + vec2(27.4, -19.8));
  return int(clamp(floor(h * 4.0), 0.0, 3.0));
}

// Exact C-infinity 9-cell soft-Voronoi partition of unity across all 4 burn-age stages.
// Completely eliminates Voronoi triple-junction height cliffs while creating ragged organic
// fire-edge clump mixing without axis-aligned tiling!
struct BurnMosaic {
  vec4  stageW;    // exact partition-of-unity weights (sum == 1.0) for stages 0, 1, 2, 3
  int   domStage;  // dominant stage (0=pioneer, 1=building, 2=mature, 3=senescent)
  float domId;     // dominant Voronoi patch hash in [0, 1]
  float edgeDist;  // exact 2nd-closest Voronoi border distance (m)
  bool  mixedEdge; // true inside ragged fire-edge mixing zone
};

BurnMosaic sampleBurnMosaic(vec2 p) {
  vec2 pShift = p + vec2(6.5, 4.5);
  vec2 qRot = ROT_MOSAIC * pShift * vec2(1.0, 0.64);
  // Multi-scale domain warp + crisp bush-clump fire-creep tongues along patch margins
  vec2 warp = vec2(
    fb3(p * 0.022 + vec2(3.1, -7.4)) - 0.5,
    fb3(p * 0.022 + vec2(-8.7, 5.2)) - 0.5
  ) * 17.5
  + vec2(
    fb2(p * 0.088 + vec2(11.2, 2.8)) - 0.5,
    fb2(p * 0.088 + vec2(-4.5, 9.6)) - 0.5
  ) * 4.8
  + vec2(
    fb2(p * 0.28 + vec2(-7.1, 14.3)) - 0.5,
    fb2(p * 0.28 + vec2(13.4, -5.8)) - 0.5
  ) * 2.4
  + vec2(
    fb2(p * 0.72 + vec2(5.4, -9.2)) - 0.5,
    fb2(p * 0.72 + vec2(-12.1, 3.7)) - 0.5
  ) * 1.05;

  vec2 q = (qRot + warp) / PATCH_SCALE;
  vec2 nCell = floor(q);
  vec2 f = q - nCell;

  // Pass 1: find closest site & min squared distance
  vec2 mr = vec2(0.0);
  vec2 bestId = nCell;
  float md = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = nCell + g;
      vec2 o = 0.14 + 0.72 * hash22(cid + vec2(5.3, -11.7));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; bestId = cid; }
    }
  }

  // Pass 2: C-infinity softmax partition across all 9 cells + exact Quilez 2nd-closest border distance
  vec4 accW = vec4(0.0);
  float wSum = 0.0;
  float dBorder = 8.0;
  float minD = sqrt(md);

  // Crisp botanical sharpness k eliminates muddy airbrushed gradients while remaining C-infinity smooth
  // at every triple junction; paired with bush-scale fire-creep warp for organic ragged patch mixing!
  const float SOFT_K = 28.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = nCell + g;
      vec2 o = 0.14 + 0.72 * hash22(cid + vec2(5.3, -11.7));
      vec2 r = g + o - f;
      float d2 = dot(r, r);
      float w = exp(-SOFT_K * max(0.0, sqrt(d2) - minD));

      int st = cellStage(cid);
      if (st == 0) accW.x += w;
      else if (st == 1) accW.y += w;
      else if (st == 2) accW.z += w;
      else accW.w += w;
      wSum += w;

      if (dot(cid - bestId, cid - bestId) > 0.01) {
        vec2 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) {
          dBorder = min(dBorder, 0.5 * (d2 - md) * inversesqrt(dr2));
        }
      }
    }
  }

  BurnMosaic M;
  M.stageW = accW / max(wSum, 1e-6);
  M.domStage = cellStage(bestId);
  M.domId = hash12(bestId + vec2(31.4, 17.8));
  M.edgeDist = dBorder * PATCH_SCALE;
  M.mixedEdge = (M.edgeDist < 3.8);
  return M;
}

struct CanopySample {
  float canopyH;
  vec4  stageW;
  int   domStage;
  float domId;
  float cushionRim;
  float senGap;
  float edgeDist;
  bool  mixedEdge;
};

// Smooth interlocking 4-stage heather canopy profile (100% C-infinity smooth across all borders & triple junctions)
CanopySample sampleCanopy(vec2 p, float rockMask) {
  CanopySample C;
  BurnMosaic M = sampleBurnMosaic(p);
  C.stageW    = M.stageW;
  C.domStage  = M.domStage;
  C.domId     = M.domId;
  C.edgeDist  = M.edgeDist;
  C.mixedEdge = M.mixedEdge;

  float billow1   = fb3(p * 0.72 + vec2(3.4, -2.1));
  float billow2   = fb3(p * 2.15 + vec2(-5.2, 6.8));
  float sprigFine = fb2(p * 7.8 + vec2(1.9, -4.7));

  float growMask = (1.0 - band(0.30, 0.70, rockMask)) * band(1.0, 3.2, beckDist(p));

  // Stage 0: Pioneer regrowth (low charred peat + sparse spiky shoots)
  float tuft0 = band(0.46, 0.78, billow1 * 0.65 + billow2 * 0.35);
  float h0 = 0.14 * tuft0 * (0.65 + 0.35 * billow2);
  float rim0 = tuft0 * (0.55 + 0.45 * sprigFine);

  // Stage 1: Building cushion heather (tight compact rounded olive-rose cushions)
  float rim1 = sat(0.35 + 0.65 * billow2 + 0.22 * (billow1 - 0.5));
  float h1 = 0.18 + 0.20 * rim1 + 0.03 * sprigFine;

  // Stage 2: Mature woody heather (tall billowing plush plum-purple crowns)
  float rim2 = sat(0.28 + 0.52 * billow1 + 0.36 * billow2);
  float h2 = 0.34 + 0.38 * rim2 + 0.06 * sprigFine;

  // Stage 3: Senescent heather (shaggy woody mats sloping naturally into pale-lichen & Molinia gaps)
  float gapNoise = fb3(p * 0.44 + vec2(7.3, -4.1)) + 0.20 * (billow2 - 0.5);
  float rawGap = band(0.55, 0.80, gapNoise) * growMask;
  float rim3 = sat(0.25 + 0.55 * billow1 + 0.34 * billow2) * (1.0 - 0.75 * rawGap);
  float shaggyH = 0.28 + 0.28 * sat(0.25 + 0.55 * billow1 + 0.34 * billow2) + 0.05 * sprigFine;
  float h3 = mix(shaggyH, 0.06, smoothstep(0.08, 0.92, rawGap));

  vec4 hVec = vec4(h0, h1, h2, h3);
  vec4 rVec = vec4(rim0, rim1, rim2, rim3);
  C.canopyH    = dot(M.stageW, hVec) * growMask;
  C.cushionRim = dot(M.stageW, rVec);
  C.senGap     = M.stageW.w * rawGap;
  return C;
}

float substrateHeight(vec2 p, out float rockMask, out float jointCrack) {
  float slopeBack = 0.118 * max(0.0, -p.y - 10.0) + 0.00052 * sq(max(0.0, -p.y - 24.0));
  float foreSlope = 0.052 * max(0.0, p.y - 10.0);
  float broadHills = 10.2 * fb3(p * 0.0115 + vec2(2.4, -1.8))
                   + 4.0 * fb3(p * 0.028 + vec2(-6.1, 4.3))
                   + 1.5 * ridge2(p * 0.018 + vec2(8.2, -3.5));

  float horizonHills = band(110.0, 340.0, length(p - vec2(0.0, 15.0)))
                     * (28.0 * sq(fb3(p * 0.0058 + vec2(-3.2, 5.1))) + 11.0 * ridge2(p * 0.0092));

  float bd = beckDist(p);
  float beckCut = -1.35 * (1.0 - band(1.4, 7.6, bd)) * (0.75 + 0.25 * fb2(p * 0.14));
  float peatMicro = 0.18 * fb2(p * 0.28) * band(2.0, 7.0, bd);

  float rockH = gritstoneElevation(p, rockMask, jointCrack);
  return broadHills + slopeBack + foreSlope + horizonHills + beckCut + peatMicro + rockH;
}

float height(vec2 p) {
  float rockMask, jointCrack;
  float subH = substrateHeight(p, rockMask, jointCrack);
  CanopySample C = sampleCanopy(p, rockMask);
  return subH + C.canopyH;
}

float cloudDapple(vec2 p, float phase) {
  vec2 dir = normalize(vec2(0.75, 0.66));
  float w1 = sin(TAU * phase - dot(p, dir) * 0.028 + 1.8 * fb2(p * 0.012));
  float w2 = sin(TAU * phase - dot(p, dir) * 0.052 + 2.4 * fb2(p * 0.022 + 3.1));
  return mix(0.60, 1.0, band(-0.35, 0.55, 0.65 * w1 + 0.35 * w2));
}
float moorWind(vec2 p, float phase) {
  return 0.22 + 0.18 * sin(TAU * phase - p.x * 0.24 - p.y * 0.18)
              + 0.08 * sin(2.0 * TAU * phase - p.x * 0.48 + p.y * 0.26);
}

vec3 sky(vec3 v, vec3 sun, float neutralMix, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.074, 0.170, 0.355);
  vec3 horizon = mix(vec3(0.60, 0.67, 0.74), vec3(0.90, 0.75, 0.56), pow(s, 2.2));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.46));
  c += vec3(0.48, 0.31, 0.14) * pow(s, 5.2) * (1.0 - 0.52 * sat(y));

  vec2 q = v.xz / (y + 0.068);
  q = R2 * q * vec2(0.62, 1.35) + vec2(32.0, -14.0) + vec2(0.028 * sin(TAU * phase), 0.02 * cos(TAU * phase));
  float cl  = 0.60 * fb3(q * 0.75) + 0.26 * fb3(q * 2.2 + vec2(5.1, -3.2)) + 0.14 * vnoise(q * 7.8);
  float clL = 0.60 * fb3((q + sun.xz * 0.14) * 0.75) + 0.26 * fb3((q + sun.xz * 0.14) * 2.2 + vec2(5.1, -3.2));
  float vapor = band(0.42, 0.67, cl) * band(0.01, 0.16, y);
  float lit = sat(0.42 + 2.15 * (cl - clL) + 0.42 * pow(s, 2.0));
  vec3 cDark  = vec3(0.30, 0.36, 0.46);
  vec3 cLight = vec3(1.22, 1.08, 0.88);
  c = mix(c, mix(cDark, cLight, lit), vapor * 0.88);

  if (neutralMix < 0.5) {
    c += vec3(0.56, 0.36, 0.16) * pow(s, 25.0) + vec3(2.8, 2.2, 1.6) * band(0.9995, 0.99994, s);
  } else {
    c = vec3(dot(c, vec3(0.2126, 0.7152, 0.0722)) * 0.92);
  }
  return c;
}

void terrainMaterial(vec3 p, inout vec3 N, float px, float openAmt,
                     out vec3 albedo, out float rough, out float rockM, out CanopySample C) {
  vec2 q = p.xz;
  float jointCrack;
  gritstoneElevation(q, rockM, jointCrack);
  C = sampleCanopy(q, rockM);

  float fine  = fb3(q * 2.1 + vec2(3.1, -4.7));
  float micro = fb3(q * 8.4 + vec2(-1.8, 5.4));
  float sprig = vnoise(q * 24.0 + vec2(1.4, -6.2));
  float mFade = 1.0 - band(0.03, 0.36, px);

  // Stage 0 albedo: charred dark fibrous peat, grey mineral ash grit, vibrant fresh lime-olive young shoots
  vec3 charPeat = mix(vec3(0.028, 0.022, 0.019), vec3(0.082, 0.060, 0.042), fine);
  vec3 youngTip = mix(vec3(0.15, 0.29, 0.052), vec3(0.32, 0.44, 0.095), sprig);
  vec3 c0 = mix(charPeat, vec3(0.24, 0.22, 0.19), band(0.64, 0.88, fine) * 0.44);
  c0 = mix(c0, youngTip, band(0.03, 0.11, C.canopyH) * (0.74 + 0.26 * micro));

  // Stage 1 albedo: lush dense emerald-olive building cushions with crisp rose-magenta buds
  vec3 deepOlive = mix(vec3(0.052, 0.135, 0.040), vec3(0.175, 0.295, 0.075), C.cushionRim);
  vec3 roseBud   = mix(vec3(0.42, 0.135, 0.26), vec3(0.36, 0.17, 0.085), openAmt);
  vec3 c1 = mix(deepOlive, roseBud, band(0.46, 0.86, C.cushionRim * (0.62 + 0.58 * micro)) * 0.46) * (0.72 + 0.48 * sprig);

  // Stage 2 albedo: lush billowing imperial plum-purple & crimson-russet mature woody heather
  vec3 plum   = mix(vec3(0.26, 0.082, 0.235), vec3(0.50, 0.175, 0.375), 0.42 * fine + 0.58 * sprig);
  vec3 russet = mix(vec3(0.30, 0.120, 0.058), vec3(0.48, 0.21, 0.085), fine);
  vec3 crown2 = mix(plum, russet, sat(0.18 + 0.66 * openAmt + 0.18 * (micro - 0.5)));
  vec3 c2 = mix(vec3(0.046, 0.032, 0.028), crown2, band(0.10, 0.72, C.cushionRim)) * (0.76 + 0.46 * sprig);

  // Stage 3 albedo: gnarled dark mahogany-umber woody rim + crisp pale silvery Cladonia lichen & golden Molinia gaps
  vec3 woodyMat = mix(vec3(0.068, 0.044, 0.034), vec3(0.19, 0.102, 0.088), C.cushionRim * (0.6 + 0.4 * sprig));
  vec3 oldMauve = mix(vec3(0.25, 0.115, 0.165), vec3(0.30, 0.155, 0.08), openAmt);
  vec3 outerRim = mix(woodyMat, oldMauve, band(0.48, 0.86, C.cushionRim) * 0.54);
  vec3 lichen   = mix(vec3(0.46, 0.49, 0.41), vec3(0.66, 0.68, 0.58), micro);
  vec3 molinia  = mix(vec3(0.44, 0.34, 0.13), vec3(0.62, 0.49, 0.20), fine);
  vec3 gapFloor = mix(lichen, molinia, band(0.36, 0.74, fb2(q * 1.15 + vec2(-3.2, 1.8))));
  gapFloor = mix(vec3(0.075, 0.056, 0.042), gapFloor, band(0.18, 0.50, micro));
  vec3 c3 = mix(outerRim, gapFloor, band(0.15, 0.58, C.senGap / max(C.stageW.w, 0.15)));

  // Exact partition-of-unity blend with subtle dark charred-litter margin along fire-edge transitions
  vec3 moorCol = C.stageW.x * c0 + C.stageW.y * c1 + C.stageW.z * c2 + C.stageW.w * c3;
  float edgeEntropy = 1.0 - max(max(C.stageW.x, C.stageW.y), max(C.stageW.z, C.stageW.w));
  float charMargin = band(0.12, 0.45, edgeEntropy) * band(0.42, 0.76, micro);
  moorCol = mix(moorCol, vec3(0.055, 0.042, 0.034), charMargin * 0.48);

  // Wet peat beck channel with emerald sphagnum moss margins
  float bd = beckDist(q);
  float beckMask = 1.0 - band(1.0, 4.2, bd);
  vec3 sphagnum = mix(vec3(0.10, 0.21, 0.048), vec3(0.24, 0.34, 0.068), micro);
  vec3 wetPeat  = mix(vec3(0.038, 0.030, 0.024), vec3(0.075, 0.055, 0.038), fine);
  moorCol = mix(moorCol, mix(wetPeat, sphagnum, band(0.75, 2.5, bd)), beckMask * 0.88);

  // Coarse fractured Millstone Grit sandstone: warm buff quartz grit, iron-stained bands, pale lichen crusts
  float strata = ridge2(vec2(q.x * 0.5 + q.y * 0.35, p.y * 4.2 + 0.4 * fb2(q * 0.6)));
  float gritGrain = vnoise(q * 32.0 + vec2(3.4, -7.1));
  vec3 gritDark = vec3(0.095, 0.088, 0.082);
  vec3 gritBuff = mix(vec3(0.29, 0.25, 0.20), vec3(0.47, 0.40, 0.30), 0.55 * fine + 0.45 * gritGrain);
  vec3 gritIron = vec3(0.42, 0.27, 0.15);
  vec3 gritLich = vec3(0.48, 0.53, 0.40);
  vec3 rockCol  = mix(gritDark, gritBuff, 0.32 + 0.68 * band(0.40, 0.84, N.y));
  rockCol       = mix(rockCol, gritIron, band(0.46, 0.80, fb2(q * 0.65 + 4.0)) * 0.46);
  rockCol       = mix(rockCol, gritLich, band(0.56, 0.82, micro) * band(0.65, 0.92, N.y) * 0.62);
  rockCol      *= (0.72 + 0.36 * strata) * (1.0 - 0.65 * jointCrack);

  float s1 = vnoise(q * 15.0) - 0.5;
  float s2 = vnoise(q * 15.0 + vec2(5.1, -3.7)) - 0.5;
  float s3 = vnoise(q * 36.0) - 0.5;
  float rPit1 = fb3(q * 4.2 + vec2(2.3, -1.7)) - 0.5;
  float rPit2 = fb3(q * 9.5 + vec2(-4.1, 3.8)) - 0.5;
  vec3 heathBump = vec3(s1 + 0.55 * s3, 0.0, s2 - 0.55 * s3) * (0.85 * mFade * (1.0 - 0.55 * C.senGap));
  vec3 rockBump  = vec3(strata - 0.5 + 0.5 * jointCrack + 0.6 * rPit1, 0.0, (micro - 0.5) + 0.6 * rPit2) * (0.74 * mFade);
  N = normalize(N + mix(heathBump, rockBump, rockM));

  albedo = mix(moorCol, rockCol, rockM);
  rough  = mix(0.94, 0.62, rockM);
  rough  = mix(rough, 0.32, (1.0 - band(0.2, 1.3, bd)) * (1.0 - rockM));
}

bool rayEllipsoid(vec3 ro, vec3 rd, vec3 center, vec3 rad, out float t0, out float t1) {
  vec3 oc = (ro - center) / rad;
  vec3 dv = rd / rad;
  float a = dot(dv, dv);
  float b = dot(oc, dv);
  float c = dot(oc, oc) - 1.0;
  float disc = b * b - a * c;
  if (disc <= 0.0) return false;
  float sqD = sqrt(disc);
  t0 = (-b - sqD) / a;
  t1 = (-b + sqD) / a;
  return t1 > 0.0;
}

bool rayTwig(vec3 ro, vec3 rd, vec3 a, vec3 b, float r0, float r1, float lo, float hi,
             inout float bestT, inout vec3 bestN) {
  vec3 ba = b - a;
  float L = length(ba);
  if (L < 1e-4) return false;
  vec3 ax = ba / L;
  vec3 oc = ro - a;
  float rdAx = dot(rd, ax);
  float ocAx = dot(oc, ax);
  vec3 rdP = rd - rdAx * ax;
  vec3 ocP = oc - ocAx * ax;
  float A = dot(rdP, rdP);
  if (A < 1e-6) return false;
  float B = dot(ocP, rdP);
  float rMid = 0.5 * (r0 + r1);
  float C = dot(ocP, ocP) - rMid * rMid;
  float disc = B * B - A * C;
  if (disc < 0.0) return false;
  float at = (-B - sqrt(disc)) / A;
  if (at < lo || at >= min(hi, bestT)) return false;
  float h = ocAx + at * rdAx;
  if (h < 0.0 || h > L) return false;
  vec3 pt = ro + rd * at;
  vec3 cp = a + ax * h;
  if (length(pt - cp) > mix(r0, r1, h / L) * 1.18) return false;
  bestT = at;
  bestN = normalize(pt - cp);
  return true;
}

// Explicit near-field 3D heather crown plumes, burnt pioneer sticks & golden Molinia gap-grass
// on an obliquely rotated DDA lattice so foreground silhouettes read as rich woody moorland bushes!
struct SprigHit {
  bool  hit;
  float t;
  vec3  normal;
  vec3  albedo;
  float occl;
  int   stage;
  bool  isGapGrass;
  bool  isMixedEdge;
  float lodW;
};

SprigHit traceHeatherSprigs(vec3 ro, vec3 rd, float maxT, float phase, float openAmt, bool refMode) {
  SprigHit S;
  S.hit = false; S.t = maxT; S.normal = vec3(0.0, 1.0, 0.0); S.albedo = vec3(0.0);
  S.occl = 1.0; S.stage = 0; S.isGapGrass = false; S.isMixedEdge = false; S.lodW = 0.0;

  float lodNear = refMode ? 40.0 : 20.0;
  float lodFar  = refMode ? 68.0 : 38.0;
  float tLim = min(maxT, lodFar);
  if (tLim <= 0.05) return S;

  vec2 roR = ROT_DDA * (ro.xz + rd.xz * 0.05);
  vec2 rdR = ROT_DDA * rd.xz;

  vec2 cell = floor(roR / CELL);
  vec2 stepDir = sign(rdR);
  vec2 invRd = 1.0 / (abs(rdR) + vec2(1e-6));
  vec2 tDelta = CELL * invRd;
  vec2 nextBnd = (cell + step(0.0, rdR)) * CELL;
  vec2 tMax = (nextBnd - roR) / (rdR + vec2(sign(rdR.x + 1e-7) * 1e-6, sign(rdR.y + 1e-7) * 1e-6));
  if (abs(rdR.x) < 1e-5) tMax.x = 1e6;
  if (abs(rdR.y) < 1e-5) tMax.y = 1e6;

  float tCell = 0.05;
  int maxCells = refMode ? 64 : 44;

  for (int stepIdx = 0; stepIdx < 64; stepIdx++) {
    if (stepIdx >= maxCells || tCell >= min(tLim, S.t)) break;

    vec3 h = hash32(cell + vec2(23.1, -17.9));
    vec2 gridPos = (cell + 0.30 + 0.40 * h.xy) * CELL;
    vec2 rootXZ = ROT_DDA_INV * gridPos;

    float rockM, jointC;
    float subH = substrateHeight(rootXZ, rockM, jointC);
    if (rockM < 0.32 && beckDist(rootXZ) > 1.2) {
      CanopySample C = sampleCanopy(rootXZ, rockM);
      float rootY = subH + C.canopyH;
      vec3 rootPos = vec3(rootXZ.x, rootY, rootXZ.y);
      float wind = moorWind(rootXZ, phase);

      // Stochastic stage pick weighted by C.stageW so explicit 3D sprigs mix naturally across fire edges!
      float pick = hash12(cell * 1.91 + vec2(41.2, -13.7));
      int st = (pick < C.stageW.x) ? 0
             : (pick < C.stageW.x + C.stageW.y) ? 1
             : (pick < C.stageW.x + C.stageW.y + C.stageW.z) ? 2 : 3;

      bool inGap = (st == 3 && C.senGap > 0.30);
      float hSpan = (st == 0) ? 0.30 : inGap ? 0.46 : (st == 2) ? 0.38 : 0.28;
      float rSpan = 0.44;
      float e0, e1;
      if (rayEllipsoid(ro, rd, rootPos + vec3(0.0, 0.40 * hSpan, 0.0), vec3(rSpan, 0.68 * hSpan, rSpan), e0, e1)) {
        float tNear = max(0.05, e0);
        float tFar  = min(min(tLim, S.t), e1);
        if (tFar > tNear) {
          float bestT = tFar;
          vec3 bestN = vec3(0.0, 1.0, 0.0), bestC = vec3(0.2);
          float bestO = 0.7;
          bool found = false;
          bool gapGrass = false;

          int nElems = (st == 0) ? 8 : (refMode ? 18 : 14);
          for (int j = 0; j < 18; j++) {
            if (j >= nElems) break;
            float J = float(j);
            float k1 = hash12(vec2(h.z * 43.1 + J * 1.7, cell.x));
            float k2 = hash12(vec2(h.z * 79.3 - J * 2.3, cell.y));
            float phi = h.z * TAU * 5.0 + 2.39996 * J + 0.45 * k1;
            vec2 dir = vec2(cos(phi), sin(phi));

            if (st == 0) {
              // Pioneer regrowth: mix of blackened burnt sticks + bright lime-green young shoots
              bool isShoot = (j >= 4);
              vec3 a = rootPos + vec3(dir.x * (0.04 + 0.28 * k1), -0.05, dir.y * (0.04 + 0.28 * k1));
              vec3 b = a + vec3(dir.x * (0.06 + 0.14 * k2) + (isShoot ? wind * 0.06 : 0.0),
                                isShoot ? (0.10 + 0.12 * k1) : (0.16 + 0.20 * k1),
                                dir.y * (0.06 + 0.14 * k2));
              if (rayTwig(ro, rd, a, b, isShoot ? 0.014 : 0.011, 0.005, tNear, bestT, bestT, bestN)) {
                found = true;
                bestC = isShoot
                      ? mix(vec3(0.15, 0.28, 0.055), vec3(0.30, 0.40, 0.10), k2)
                      : mix(vec3(0.050, 0.044, 0.040), vec3(0.32, 0.29, 0.25), k2 * 0.72);
                bestO = 0.44 + 0.56 * k1;
              }
            } else if (inGap) {
              // Swaying golden Molinia moor-grass plumes & gnarled rim twigs inside collapsed senescent gaps
              vec3 a = rootPos + vec3(dir.x * (0.03 + 0.26 * k1), -0.04, dir.y * (0.03 + 0.26 * k1));
              vec3 b = a + vec3(dir.x * (0.14 + 0.20 * k2) + wind * 0.18, 0.22 + 0.24 * k1,
                                dir.y * (0.14 + 0.20 * k2) + wind * 0.10);
              if (rayTwig(ro, rd, a, b, 0.012, 0.003, tNear, bestT, bestT, bestN)) {
                found = true;
                gapGrass = true;
                bestC = mix(vec3(0.44, 0.34, 0.14), vec3(0.66, 0.54, 0.25), k2);
                bestO = 0.50 + 0.50 * k1;
              }
            } else {
              // Lush bushy Calluna floral sprig clusters bristling off the interlocking crown domes
              // Distinct crown height & fullness by stage (compact building vs tall billowing mature vs scraggy senescent)
              float stH = (st == 2) ? (0.18 + 0.20 * k1) : (st == 1) ? (0.11 + 0.12 * k1) : (0.14 + 0.16 * k1);
              float stW = (st == 2) ? 0.022 : (st == 1) ? 0.018 : 0.016;
              vec3 a = rootPos + vec3(dir.x * (0.03 + 0.30 * k1), -0.08, dir.y * (0.03 + 0.30 * k1));
              vec3 b = a + vec3(dir.x * (0.08 + 0.14 * k2) + wind * 0.10, stH,
                                dir.y * (0.08 + 0.14 * k2) + wind * 0.06);
              if (rayTwig(ro, rd, a, b, stW, stW * 0.42, tNear, bestT, bestT, bestN)) {
                found = true;
                if (st == 1) {
                  bestC = mix(vec3(0.11, 0.23, 0.065), vec3(0.40, 0.14, 0.25), k2 * 0.55);
                } else if (st == 2) {
                  vec3 pFlower = mix(vec3(0.30, 0.10, 0.25), vec3(0.50, 0.19, 0.38), k2);
                  vec3 rFlower = mix(vec3(0.36, 0.14, 0.07), vec3(0.50, 0.23, 0.10), k2);
                  bestC = mix(pFlower, rFlower, openAmt * 0.72);
                } else {
                  bestC = mix(vec3(0.12, 0.080, 0.060), vec3(0.26, 0.13, 0.14), k2 * 0.65);
                }
                bestO = 0.44 + 0.56 * k1;
              }
            }
          }

          if (found && bestT < S.t) {
            S.hit = true; S.t = bestT; S.normal = bestN; S.albedo = bestC; S.occl = bestO;
            S.stage = st; S.isGapGrass = gapGrass; S.isMixedEdge = C.mixedEdge;
            S.lodW = band(lodNear, lodFar, bestT);
          }
        }
      }
    }

    if (tMax.x < tMax.y) {
      tCell = tMax.x; tMax.x += tDelta.x; cell.x += stepDir.x;
    } else {
      tCell = tMax.y; tMax.y += tDelta.y; cell.y += stepDir.y;
    }
  }
  return S;
}

vec3 idColor(float id) {
  float a = TAU * fract(id * 7.618034);
  return 0.52 + 0.42 * cos(a + vec3(0.0, 2.094, 4.188));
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
  float openAmt = sat(uOpen);
  int lightMode = (uLightMode != 0) ? uLightMode : (uLight == 2 ? 2 : 0);
  bool neutral = (lightMode == 1);

  vec3 eye = EYE, look = LOOK;
  int camSel = uView;
  if (camSel == 0 && uCamMode == 1) camSel = 1;
  if (camSel == 1) { eye = CLOSE;   look = CLOOK; }
  if (camSel == 2) { eye = REVERSE; look = RLOOK; }

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y  += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 f = normalize(look - eye);
  vec3 right = normalize(cross(abs(f.y) > 0.999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f));
  vec3 up = cross(f, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  float fovScale = (camSel == 1) ? 0.44 : 0.52;
  vec3 v = normalize(f + fovScale * (uv.x * right + uv.y * up));

  vec3 sun = normalize(SUN_HERO);
  if (lightMode == 1)      sun = normalize(vec3(-0.60, 0.58, -0.55));
  else if (lightMode == 2) sun = normalize(vec3(-0.88, 0.14, -0.45));
  else if (lightMode == 3) sun = normalize(vec3(0.20, 0.20, -0.96));
  else if (uLight == 1)    sun = normalize(vec3(-0.30, 0.88, -0.36));

  vec3 sunCol = neutral          ? vec3(1.55)
              : lightMode == 2   ? vec3(2.45, 1.50, 0.82)
              : lightMode == 3   ? vec3(2.25, 1.66, 1.12)
              : uLight == 1      ? vec3(1.88, 1.84, 1.76)
                                 : vec3(2.26, 1.74, 1.18);
  vec3 skyAmb = neutral          ? vec3(0.32)
              : lightMode == 2   ? vec3(0.18, 0.26, 0.42)
                                 : vec3(0.24, 0.32, 0.46);
  vec3 bounceCol = neutral ? vec3(0.18) : vec3(0.22, 0.15, 0.14);

  // Robust terrain raymarch (sufficient budget & adaptive far minimum step so grazing valley rays never leak sky)
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 98.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 740 : 540;
  float stepMul = uReference ? 0.46 : 0.82;
  for (int i = 0; i < 740; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float hitEps = max(0.004, t * 0.0009);
    float minStep = max(0.42 * hitEps, t * 0.0026 * band(24.0, 85.0, t) * band(0.06, 0.28, gap));
    float bound = gap / (0.22 + max(0.0, -v.y) + (uReference ? 2.4 : 1.75) * length(v.xz));
    t += max(minStep, min(bound * stepMul, max(0.28, t * 0.036)));
  }

  vec3 color = sky(v, sun, neutral ? 1.0 : 0.0, phase);
  float terrainT = FAR;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m; else t = m;
    }
    terrainT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float e = max(0.014, footprint * 0.72);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    vec3 albedo;
    float rough, rockM;
    CanopySample C;
    terrainMaterial(p, normal, footprint, openAmt, albedo, rough, rockM, C);

    float vis = 1.0;
    float reach = 0.07;
    vec3 shOrg = p + normal * 0.04;
    for (int i = 0; i < 42; i++) {
      vec3 a = shOrg + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 7.5 * g / reach);
      if (vis < 0.01 || reach > 95.0) break;
      reach += clamp(g * 0.52, 0.05 + 0.02 * reach, 0.50 + 0.16 * reach);
    }
    vis = sat(vis);
    float dapple = neutral ? 1.0 : cloudDapple(q, phase);

    float cushionAO = mix(0.58 + 0.42 * C.cushionRim, 1.0, sat(rockM + C.senGap));
    float nd = max(dot(normal, sun), 0.0);
    float wrapNd = mix(sat((dot(normal, sun) + 0.25) / 1.25), nd, rockM);

    vec3 illum = (skyAmb * (0.45 + 0.55 * normal.y) + bounceCol * (0.50 - 0.50 * normal.y)) * cushionAO
               + sunCol * wrapNd * vis * dapple * (0.72 + 0.28 * cushionAO);
    vec3 groundCol = albedo * illum;

    vec3 hV = normalize(sun - v);
    float specPow = mix(48.0, 16.0, rough);
    float specGain = mix(0.34, 0.06, rough);
    groundCol += sunCol * pow(max(dot(normal, hV), 0.0), specPow) * vis * dapple * band(0.0, 0.12, nd) * specGain;

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.4);
    float sssGain = (lightMode == 3) ? 0.85 : 0.28;
    groundCol += albedo * (neutral ? vec3(0.30) : vec3(1.25, 0.80, 0.92)) * backLit * vis * dapple * sssGain * (1.0 - rockM) * C.cushionRim;

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.54, 0.61, 0.70), sky(vec3(v.x, 0.035, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.88, 0.62);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(groundCol, fogCol, haze);

    if (uDebug == 1) {
      // Mechanism-specific diagnostic: exact soft-Voronoi stage weights + cyan senescent gaps + white organic fire edges
      vec3 sCol = C.stageW.x * vec3(0.92, 0.28, 0.12)
                + C.stageW.y * vec3(0.22, 0.82, 0.28)
                + C.stageW.z * vec3(0.72, 0.18, 0.86)
                + C.stageW.w * vec3(0.92, 0.74, 0.16);
      sCol = mix(sCol, vec3(0.08, 0.94, 0.96), sat(C.senGap * 1.45) * 0.92);
      sCol = mix(sCol, vec3(0.42, 0.45, 0.50), rockM * 0.92);
      float edgeBand = 1.0 - band(0.0, 0.95, C.edgeDist);
      sCol = mix(sCol, vec3(0.98, 0.98, 0.98), edgeBand * 0.65);
      color = sCol * (0.50 + 0.50 * sat(nd + 0.25)) * (0.75 + 0.25 * cushionAO);
    } else if (uDebug == 2) {
      vec3 pCol = idColor(C.domId) * 0.78;
      float edgeLine = 1.0 - band(0.0, 0.70, C.edgeDist);
      float contour = 1.0 - band(0.0, 0.055, abs(fract(p.y * 0.5) - 0.5));
      pCol = mix(pCol, vec3(0.98, 0.98, 0.98), edgeLine * 0.85);
      pCol = mix(pCol, vec3(0.10, 0.12, 0.15), contour * 0.45);
      pCol = mix(pCol, vec3(0.95, 0.42, 0.14), rockM * 0.82);
      color = pCol * (0.55 + 0.45 * sat(nd + 0.25));
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.06, 0.08, 0.11);
  }

  SprigHit S = traceHeatherSprigs(eye, v, terrainT, phase, openAmt, uReference);
  if (S.hit) {
    vec3 pos = eye + v * S.t;
    float wrapDiff = sat((dot(S.normal, sun) + 0.42) / 1.42);
    float dapple = neutral ? 1.0 : cloudDapple(pos.xz, phase);

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.2);
    float sssGain = (lightMode == 3) ? 1.15 : 0.48;
    vec3 sss = S.albedo * (neutral ? vec3(0.35) : vec3(1.30, 0.95, 0.82)) * backLit * sssGain;

    vec3 amb = skyAmb * (0.50 + 0.50 * S.normal.y) * S.occl + bounceCol * 0.40;
    vec3 spCol = S.albedo * (amb + sunCol * dapple * (0.18 + 0.82 * wrapDiff) * S.occl) + sss;

    float haze = 1.0 - exp(-S.t / HAZE);
    vec3 fogCol = mix(vec3(0.54, 0.61, 0.70), sky(vec3(v.x, 0.035, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.88, 0.62);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    spCol = mix(spCol, fogCol, haze);

    if (uDebug == 1) {
      vec3 sCol = S.isGapGrass ? vec3(0.10, 0.96, 0.96)
                : (S.stage == 0) ? vec3(0.98, 0.34, 0.14)
                : (S.stage == 1) ? vec3(0.24, 0.92, 0.32)
                : (S.stage == 2) ? vec3(0.80, 0.24, 0.96)
                                 : vec3(0.98, 0.80, 0.20);
      spCol = sCol * (0.52 + 0.48 * S.occl);
    } else if (uDebug == 2) {
      vec3 lodC = mix(vec3(0.14, 0.95, 0.36), vec3(0.94, 0.22, 0.84), S.lodW);
      if (S.isMixedEdge) lodC = mix(lodC, vec3(0.98, 0.92, 0.16), 0.50);
      spCol = lodC * (0.52 + 0.48 * S.occl);
    }

    color = mix(color, spCol, 1.0 - smoothstep(0.68, 1.0, S.lodW));
  }

  if (uDebug == 0) {
    color = aces(color * 1.08);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }

  fragColor = vec4(outCol, 1.0);
}
