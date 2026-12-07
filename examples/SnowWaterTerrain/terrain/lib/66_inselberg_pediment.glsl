#version 300 es
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// SDF primitives, smooth minimum, Voronoi edge distance, and tetrahedral normals
// adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Granite bornhardt (domed inselberg) rising above a gently sloping concave pediment
// with peeling concentric exfoliation slabs, isolated spheroidally-weathered jointed tors,
// beveled granite bedrock platforms, braided transported sheetwash gravel fans, and
// sparse xerophytic desert scrub rooted strictly in transported sheetwash rills.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = default; > 0.5 = bedrock-vs-sheetwash contact & contour overlay
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up on jointed tor & bedrock/gravel contact
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default sun, 1 = High daylight, 2 = Low grazing sun
uniform int uDebug;       // 0 = Beauty, 1 = Bedrock vs sheetwash & exfoliation/joints, 2 = Landform & instance IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & tighter SDF precision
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

// 3D ridged multifractal granite crag noise for sharp chiseled rock shoulders & facets
float ridge3(vec3 p) {
  float n0 = 1.0 - abs(2.0 * vnoise3(p) - 1.0);
  float n1 = 1.0 - abs(2.0 * vnoise3(p * 2.13 + vec3(5.2, -3.7, 4.1)) - 1.0);
  float n2 = 1.0 - abs(2.0 * vnoise3(p * 4.41 - vec3(2.9, 6.1, -3.4)) - 1.0);
  return 0.56 * n0 * n0 + 0.29 * n1 * n1 + 0.15 * n2;
}

// Voronoi cell query (Inigo Quilez exact border distance, MIT)
vec3 voronoi2(vec2 p) {
  vec2 n = floor(p);
  vec2 f = p - n;
  vec2 mr = vec2(0.0);
  float md = 8.0;
  float id = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.12 + 0.76 * hash2(n + g);
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) {
        md = d;
        mr = r;
        id = hash(n + g + vec2(7.3, -2.1));
      }
    }
  }
  float me = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.12 + 0.76 * hash2(n + g);
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        me = min(me, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }
  return vec3(sqrt(md), me, id);
}

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

float sdEllipsoid(vec3 p, vec3 r) {
  float k0 = length(p / r);
  float k1 = length(p / (r * r));
  return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
  vec3 q = abs(p) - b;
  return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// World constants (metres, +Y up)
const float FAR  = 2300.0;
const float HAZE = 1550.0;
// Bornhardt placed asymmetrically to right-of-center for monumental rule-of-thirds balance
const vec2 DOME_CTR = vec2(18.0, 126.0);

// Three isolated jointed granite tors standing on the gently sloping pediment
const vec2 TOR1_CTR = vec2(-21.0,  16.0); // Hero foreground-left castle kopje tor
const vec2 TOR2_CTR = vec2( 42.0,  38.0); // Midground-right perched corestone tor
const vec2 TOR3_CTR = vec2(-52.0,  68.0); // Mid-left low fractured nubbin tor

// Braided radial sheetwash rill & gravel fan network sweeping downslope from the bornhardt piedmont angle
vec2 sheetwashField(vec2 p) {
  vec2 d = p - DOME_CTR;
  float r = length(d);
  float ang = atan(d.y, d.x + 1e-4);

  vec2 qFlow = vec2(ang * 24.0, r * 0.028);
  float w1 = 1.0 - abs(sin(qFlow.x + 2.8 * fbm3(p * 0.026 + vec2(3.1, -1.7)) + qFlow.y));
  float w2 = 1.0 - abs(sin(qFlow.x * 1.9 - 2.3 * fbm3(p * 0.055 - vec2(4.2, 2.8)) - qFlow.y * 1.6));
  float w3 = 1.0 - abs(sin(qFlow.x * 3.6 + 1.8 * vnoise(p * 0.12)));
  float braid = 0.46 * w1 + 0.34 * w2 + 0.20 * w3;
  float rill = smoothstep(0.56, 0.88, braid);

  float lobe = fbm3(vec2(ang * 3.5, r * 0.015) + vec2(1.4, -2.6));
  float fan = smoothstep(0.28, 0.72, lobe + 0.30 * rill);
  return vec2(rill, fan);
}

// Exposed in-situ beveled granite bedrock pediment mask (0 = transported sheetwash gravel, 1 = beveled granite bedrock)
float pedimentBedrockMask(vec2 p) {
  float rDome = length((p - DOME_CTR) / vec2(86.0, 66.0));
  // Broad beveled rock-pediment apron hugging the sharp piedmont angle (knick) around the bornhardt base
  float nearPiedmont = 1.0 - smoothstep(0.88, 1.46, rDome);

  float t1 = 1.0 - smoothstep(5.5, 14.5, length(p - TOR1_CTR));
  float t2 = 1.0 - smoothstep(4.5, 12.0, length(p - TOR2_CTR));
  float t3 = 1.0 - smoothstep(5.0, 13.0, length(p - TOR3_CTR));

  vec2 sw = sheetwashField(p);
  float rockNoise = fbm3(p * 0.028 + vec2(-2.1, 4.7));
  float pavement = smoothstep(0.56, 0.74, rockNoise - 0.24 * sw.x);

  // Braided sheetwash gravel fans sweeping radially off the pediment apron across the foreground basin
  float washCut = smoothstep(0.42, 0.86, sw.x) * (1.0 - 0.62 * nearPiedmont);
  float raw = max(max(nearPiedmont, max(t1, max(t2, t3))), pavement);
  return sat(raw - 0.60 * washCut);
}

// Identifiable concave-upward sloping pediment + graded bedrock/talus outwash aprons beneath dome & tors
float pedimentHeight(vec2 p) {
  vec2 d = p - DOME_CTR;
  float r = length(d);

  // Classic concave-upward pediment profile: ~4.6 deg ramp rising smoothly to the piedmont angle,
  // easing gently down to ~1.2 deg across the broad foreground sheetwash apron & desert basin!
  float conc = 16.5 * exp(-r * 0.0088) + 0.014 * max(0.0, 195.0 - r) + 0.006 * max(0.0, r - 215.0);
  float gentleUndul = 0.72 * fbm3(p * 0.013 + vec2(2.1, -3.4));

  // Graded piedmont bedrock-and-talus outwash apron fanning irregularly around the bornhardt toe
  // (breaks any straight horizontal cut line and roots the monolith organically into the pediment!)
  float rDomeEll = length((p - DOME_CTR) / vec2(74.0, 56.0));
  float domeAng = atan(d.y, d.x + 1e-4);
  float apronLobes = 0.62 + 0.38 * fbm3(vec2(domeAng * 4.2, r * 0.025) + vec2(1.9, -2.7));
  float domeRamp = 6.5 * exp(-sq(max(0.0, rDomeEll - 0.35) / 0.52)) * apronLobes;

  // Low-angle whaleback bedrock ramps rising organically beneath all three isolated jointed tors
  float torRamp1 = 1.65 * exp(-sq(length(p - TOR1_CTR) / 10.5)) * (0.78 + 0.22 * fbm3(p * 0.14));
  float torRamp2 = 1.35 * exp(-sq(length(p - TOR2_CTR) /  9.0)) * (0.78 + 0.22 * fbm3(p * 0.16 + 3.1));
  float torRamp3 = 1.25 * exp(-sq(length(p - TOR3_CTR) /  8.5)) * (0.78 + 0.22 * fbm3(p * 0.15 - 2.4));

  // Partially embedded outwash talus boulders & coarse spalled scree seated in the piedmont & tor aprons
  float talusZone = sat(exp(-sq((rDomeEll - 0.96) / 0.32))
                  + 0.75 * exp(-sq((length(p - TOR1_CTR) - 7.8) / 4.2))
                  + 0.70 * exp(-sq((length(p - TOR2_CTR) - 6.8) / 3.8))
                  + 0.65 * exp(-sq((length(p - TOR3_CTR) - 6.5) / 3.6)));
  float talusBump = 0.0;
  if (talusZone > 0.03) {
    vec3 tv = voronoi2(p * 0.38 + vec2(2.1, -4.3));
    float blk = (1.0 - smoothstep(0.10, 0.42, tv.x)) * smoothstep(0.32, 0.78, tv.z);
    talusBump = 0.95 * blk * talusZone * (0.65 + 0.35 * vnoise(p * 1.4));
  }

  // Broad, gentle meandering sheetwash rills strictly in gravel fans (no sharp isolated dash-slits!)
  vec2 sw = sheetwashField(p);
  float bedM = pedimentBedrockMask(p);
  float gravelOnly = smoothstep(0.55, 0.08, bedM);
  float rillCut = -0.055 * sw.x * gravelOnly * smoothstep(64.0, 102.0, r);
  float barLift =  0.095 * (1.0 - sw.x) * sw.y * gravelOnly * smoothstep(64.0, 102.0, r);
  float rockLip =  0.08  * smoothstep(0.28, 0.88, bedM);

  // Distant desert inselbergs & arid mountain silhouettes along the far horizon (> 280 m)
  float farMask = smoothstep(260.0, 480.0, r);
  float farKopjes = 0.0;
  if (farMask > 0.0001) {
    float n1 = fbm3(p * 0.0030 + vec2(5.4, -2.8));
    float n2 = fbm3(p * 0.0074 - vec2(4.1, 7.3));
    float domes = pow(sat((n1 - 0.45) * 2.2), 1.65) * 96.0;
    float ridges = pow(sat((n2 - 0.49) * 2.4), 1.45) * 32.0;
    farKopjes = farMask * (domes + ridges);
  }

  return conc + gentleUndul + domeRamp + torRamp1 + torRamp2 + torRamp3 + talusBump
       + rillCut + barLift + rockLip + farKopjes;
}

// True 3D SDF of the asymmetrical granite bornhardt with outward-flared bedrock roots,
// stepped exfoliation slabs, and partially embedded piedmont talus blocks!
// Returns vec2(signedDist, exfoliationEdgeMask)
vec2 sdBornhardt(vec3 p) {
  float pedBase = pedimentHeight(DOME_CTR) - 6.0;
  vec3 q = p - vec3(DOME_CTR.x, pedBase, DOME_CTR.y);

  float boundR = length(q) - 134.0;
  if (boundR > 16.0) return vec2(boundR, 0.0);

  // Outward basal flare so dome walls widen smoothly into rooted graded bedrock ramps (NEVER curving inward!)
  float baseFlare = 1.0 + 0.42 * exp(-max(q.y + 4.0, 0.0) * 0.082);
  float hNorm = sat(max(q.y, 0.0) / 68.0);

  // Asymmetric plutonic whaleback dome (Spitzkoppe-inspired steep sculpted crown + flared basal buttresses)
  vec3 qMain = q;
  qMain.xz = (mat2(0.92, -0.39, 0.39, 0.92) * qMain.xz) / baseFlare;
  vec3 rMain = vec3(50.0 - 14.0 * hNorm, 70.0, 37.0 - 8.0 * hNorm);
  float dMain = sdEllipsoid(qMain - vec3(4.0, 2.0, 0.0), rMain) * baseFlare;

  // Long sweeping left whaleback granite ridge descending into the pediment ramp
  vec3 qLeft = q - vec3(-50.0, -7.0, 14.0);
  qLeft.xz = (mat2(0.84, -0.54, 0.54, 0.84) * qLeft.xz) / (1.0 + 0.35 * exp(-max(q.y + 2.0, 0.0) * 0.095));
  float dLeft = sdEllipsoid(qLeft, vec3(42.0, 35.0, 27.0));

  // Steep craggy right granite buttress nose flaring into right piedmont ramp
  vec3 qRight = q - vec3(46.0, -3.0, -8.0);
  qRight.xz = (mat2(0.82, 0.57, -0.57, 0.82) * qRight.xz) / (1.0 + 0.35 * exp(-max(q.y + 2.0, 0.0) * 0.095));
  float dRight = sdEllipsoid(qRight, vec3(29.0, 46.0, 25.0));

  // Sweeping lower front-left & front-right bedrock buttress spurs anchoring the dome into the pediment
  vec3 qSpurL = q - vec3(-24.0, -6.0, -34.0);
  qSpurL.xz = mat2(0.86, 0.51, -0.51, 0.86) * qSpurL.xz;
  float dSpurL = sdEllipsoid(qSpurL, vec3(22.0, 16.0, 18.0));

  vec3 qSpurR = q - vec3(28.0, -7.0, -32.0);
  qSpurR.xz = mat2(0.84, -0.54, 0.54, 0.84) * qSpurR.xz;
  float dSpurR = sdEllipsoid(qSpurR, vec3(24.0, 14.0, 17.0));

  float dCore = smin(dMain, smin(dLeft, dRight, 11.0), 9.5);
  dCore = smin(dCore, smin(dSpurL, dSpurR, 10.0), 8.5);

  // Crisp granite buttress fluting & ridged rock shoulders
  float flute = 2.6 * (ridge3(q * vec3(0.055, 0.022, 0.055) + vec3(1.2, 0.4, -2.3)) - 0.42);
  float crag  = 1.15 * (ridge3(q * 0.13 - vec3(3.1, 1.7, 2.4)) - 0.45);
  dCore += flute + crag;

  // OVERLAPPING DISCONTINUOUS CONCENTRIC EXFOLIATION SLABS (Spitzkoppe-style peeling granite shells):
  float warpA = 7.5 * (fbm3(q.xz * 0.024 + vec2(1.1, -2.3)) - 0.5) + 2.4 * (ridge3(q * 0.08) - 0.5);
  float warpB = 6.8 * (fbm3(q.xz * 0.028 - vec2(4.2,  3.1)) - 0.5) + 2.0 * (ridge3(q * 0.09 + 3.1) - 0.5);
  float warpC = 5.4 * (fbm3(q.xz * 0.032 + vec2(3.4,  5.2)) - 0.5);

  float arch1 = q.y + 0.0082 * sq(q.x + 20.0) - 33.0 + warpA;
  float arch2 = q.y + 0.0065 * sq(q.x - 22.0) - 21.0 + warpB;
  float arch3 = q.y + 0.0095 * sq(q.x -  4.0) - 48.0 + warpC;

  float az1 = smoothstep(0.32, 0.62, fbm3(q.xz * 0.015 + vec2(2.8, -1.4))) * smoothstep(-48.0, -10.0, q.x) * (1.0 - smoothstep(24.0, 44.0, q.x));
  float az2 = smoothstep(0.28, 0.58, fbm3(q.xz * 0.019 + vec2(-3.2, 2.5))) * smoothstep(-26.0, 8.0, q.x);
  float az3 = smoothstep(0.26, 0.56, fbm3(q.xz * 0.022 + vec2(5.1, -4.3)));

  float slab1 = smoothstep(-0.4, 1.3, arch1) * (1.0 - smoothstep(14.0, 24.0, arch1)) * az1;
  float slab2 = smoothstep(-0.4, 1.2, arch2) * (1.0 - smoothstep(13.0, 22.0, arch2)) * az2;
  float slab3 = smoothstep(-0.4, 1.1, arch3) * az3;

  float dFinal = dCore - (2.15 * slab1 + 1.80 * slab2 + 1.45 * slab3);

  float e1 = exp(-sq(arch1 / 1.1)) * az1;
  float e2 = exp(-sq(arch2 / 1.0)) * az2;
  float e3 = exp(-sq(arch3 / 0.9)) * az3;
  float exEdge = sat(e1 + e2 + e3);

  // Partially embedded spalled exfoliation blocks & talus slabs deeply seated in the piedmont outwash apron
  vec3 t1 = p - vec3(-16.0, pedimentHeight(vec2(-16.0, 74.0)) + 0.7, 74.0);
  t1.xz = mat2(0.84, 0.54, -0.54, 0.84) * t1.xz;
  t1.xy = mat2(0.94, 0.34, -0.34, 0.94) * t1.xy;
  float dTal1 = sdRoundBox(t1, vec3(4.2, 1.5, 2.8), 0.55) + 0.45 * (ridge3(t1 * 0.52) - 0.4);

  vec3 t2 = p - vec3(-9.5, pedimentHeight(vec2(-9.5, 68.0)) + 0.35, 68.0);
  t2.xz = mat2(0.68, -0.73, 0.73, 0.68) * t2.xz;
  float dTal2 = sdRoundBox(t2, vec3(2.6, 1.0, 1.9), 0.42) + 0.36 * (ridge3(t2 * 0.62) - 0.4);

  vec3 t3 = p - vec3(32.0, pedimentHeight(vec2(32.0, 76.0)) + 0.65, 76.0);
  t3.xz = mat2(0.76, -0.65, 0.65, 0.76) * t3.xz;
  t3.yz = mat2(0.95, -0.31, 0.31, 0.95) * t3.yz;
  float dTal3 = sdRoundBox(t3, vec3(3.8, 1.35, 2.5), 0.50) + 0.42 * (ridge3(t3 * 0.55) - 0.4);

  vec3 t4 = p - vec3(12.0, pedimentHeight(vec2(12.0, 72.0)) + 0.30, 72.0);
  t4.xz = mat2(0.91, 0.41, -0.41, 0.91) * t4.xz;
  float dTal4 = sdRoundBox(t4, vec3(3.1, 0.95, 2.2), 0.44) + 0.38 * (ridge3(t4 * 0.60) - 0.4);

  vec3 t5 = p - vec3(-36.0, pedimentHeight(vec2(-36.0, 80.0)) + 0.55, 80.0);
  t5.xz = mat2(0.72, -0.69, 0.69, 0.72) * t5.xz;
  float dTal5 = sdRoundBox(t5, vec3(3.4, 1.25, 2.3), 0.48) + 0.40 * (ridge3(t5 * 0.56) - 0.4);

  vec3 t6 = p - vec3(48.0, pedimentHeight(vec2(48.0, 84.0)) + 0.45, 84.0);
  t6.xz = mat2(0.88, 0.47, -0.47, 0.88) * t6.xz;
  float dTal6 = sdRoundBox(t6, vec3(3.2, 1.15, 2.2), 0.46) + 0.38 * (ridge3(t6 * 0.58) - 0.4);

  float dTal = min(min(dTal1, dTal2), min(min(dTal3, dTal4), min(dTal5, dTal6)));
  dFinal = smin(dFinal, dTal, 1.4);
  return vec2(dFinal * 0.72, exEdge);
}

// Irregular spheroidally-weathered granite corestone block with crisp angular rock cleavage facets
float sdCorestone(vec3 p, vec3 ctr, vec3 halfSize, float roundR, float yaw, float tilt, float seed) {
  vec3 q = p - ctr;
  float cy = cos(yaw), sy = sin(yaw);
  q.xz = mat2(cy, -sy, sy, cy) * q.xz;
  float ct = cos(tilt), st = sin(tilt);
  q.xy = mat2(ct, -st, st, ct) * q.xy;
  float d = sdRoundBox(q, halfSize, roundR);
  // Crisp multi-scale granite rock cleavage facets (never smooth dough!)
  float warp = 0.44 * (ridge3(q * 0.52 + seed * 5.3) - 0.42)
             + 0.16 * (vnoise3(q * 2.1 - seed * 3.1) - 0.5);
  return d + warp;
}

// Isolated spheroidally-weathered jointed granite tor (castle kopje / stacked woolsack corestones)
// Rooted into a flared whaleback granite bedrock plinth surrounded by partially embedded talus corestones!
vec2 sdJointedTor(vec3 p, vec2 ctr, float scale, float rotAng, float seed) {
  float baseY = pedimentHeight(ctr) - 0.65;
  vec3 q = p - vec3(ctr.x, baseY, ctr.y);

  float boundR = length(q - vec3(0.0, 3.8 * scale, 0.0)) - 16.5 * scale;
  if (boundR > 5.0) return vec2(boundR, 0.0);

  float ca = cos(rotAng), sa = sin(rotAng);
  q.xz = mat2(ca, -sa, sa, ca) * q.xz;
  vec3 qs = q / scale;

  // Low-angle flared granite bedrock plinth emerging smoothly out of the pediment
  float plinth = sdEllipsoid(qs - vec3(0.0, -0.65, 0.0), vec3(7.4, 2.25, 6.2))
               + 0.36 * (ridge3(qs * 0.38 + seed * 3.1) - 0.42);

  float b1 = sdCorestone(qs, vec3(-2.1, 1.45,  0.4), vec3(2.2, 1.35, 2.0), 0.58,  0.14,  0.04, seed + 1.0);
  float b2 = sdCorestone(qs, vec3( 1.9, 1.25, -0.3), vec3(2.0, 1.25, 1.8), 0.54, -0.18, -0.05, seed + 2.3);
  float b3 = sdCorestone(qs, vec3(-0.3, 1.05, -2.5), vec3(1.8, 1.05, 1.4), 0.50,  0.32,  0.06, seed + 3.7);

  float m1 = sdCorestone(qs, vec3(-1.4, 3.85,  0.5), vec3(1.85, 1.05, 1.65), 0.62, -0.10,  0.07, seed + 5.1);
  float m2 = sdCorestone(qs, vec3( 1.7, 3.45, -0.4), vec3(1.55, 0.95, 1.45), 0.56,  0.22, -0.08, seed + 6.4);

  float c1 = sdCorestone(qs, vec3(-0.5 + 0.55 * sin(seed * 4.0), 5.95, 0.25),
                         vec3(1.55, 0.92, 1.35), 0.64, 0.16, 0.11, seed + 8.2);

  // Partially embedded outwash/talus corestones half-buried in the flared plinth & pediment apron
  float f1 = sdCorestone(qs, vec3(-5.8, 0.55, -2.1), vec3(1.55, 0.95, 1.25), 0.50, -0.45, -0.14, seed + 9.7);
  float f2 = sdCorestone(qs, vec3( 5.0, 0.45,  1.9), vec3(1.25, 0.80, 1.05), 0.44,  0.52,  0.10, seed + 11.1);
  float f3 = sdCorestone(qs, vec3( 1.6, 0.22, -5.2), vec3(1.45, 0.78, 1.15), 0.46, -0.28,  0.12, seed + 12.8);
  float f4 = sdCorestone(qs, vec3(-2.8, 0.18,  4.8), vec3(1.30, 0.72, 1.10), 0.44,  0.64, -0.10, seed + 14.3);

  float d1 = b1, d2 = 1e5;
  float cand;
  cand = b2; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = b3; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = m1; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = m2; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = c1; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = f1; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = f2; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = f3; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);
  cand = f4; if (cand < d1) { d2 = d1; d1 = cand; } else d2 = min(d2, cand);

  float gap = d2 - d1;
  float crevice = 1.0 - smoothstep(0.02, 0.52, gap);
  float dFinal = smin(d1, plinth, 1.15);
  return vec2(dFinal * scale * 0.74, crevice);
}

// Combined 3D scene distance query: vec4(dist, matClass, exEdge, torJoint)
vec4 mapScene(vec3 p) {
  float pedH = pedimentHeight(p.xz);
  float dPed = (p.y - pedH) * 0.86;

  vec2 born = sdBornhardt(p);
  vec2 t1 = sdJointedTor(p, TOR1_CTR, 1.18,  0.38, 1.3);
  vec2 t2 = sdJointedTor(p, TOR2_CTR, 0.94, -0.82, 2.7);
  vec2 t3 = sdJointedTor(p, TOR3_CTR, 0.86,  1.15, 4.1);

  float dTor = t1.x;
  float jTor = t1.y;
  if (t2.x < dTor) { dTor = t2.x; jTor = t2.y; }
  if (t3.x < dTor) { dTor = t3.x; jTor = t3.y; }

  // Broad concave bedrock fillet grounding bornhardt (k = 4.6 m) & isolated tors (k = 2.0 m) into the pediment!
  float dBornPed = smin(dPed, born.x, 4.6);
  float d = smin(dBornPed, dTor, 2.0);

  float matClass = 0.0;
  if (born.x < dPed + 1.8 && born.x <= dTor + 0.1) matClass = 1.0;
  else if (dTor < dPed + 0.95) matClass = 2.0;

  return vec4(d, matClass, born.y, jTor);
}

float mapDist(vec3 p) {
  return mapScene(p).x;
}

// Multi-scale 5-tap 3D SDF ambient occlusion for broad grounded contact shadows around dome, talus & tor bases
float calcContactAO(vec3 p, vec3 n) {
  float occ = 0.0;
  float w = 1.0;
  const float radii[5] = float[5](0.55, 1.45, 3.2, 6.5, 12.0);
  for (int i = 0; i < 5; i++) {
    float h = radii[i];
    float d = mapDist(p + n * h);
    occ += sat((h - d) / h) * w;
    w *= 0.62;
  }
  return sat(1.0 - 0.62 * occ);
}

// Tetrahedral SDF normals (Inigo Quilez, MIT — unit-sign k)
vec3 calcNormal(vec3 p, float e) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapDist(p + k.xyy * e) +
    k.yyx * mapDist(p + k.yyx * e) +
    k.yxy * mapDist(p + k.yxy * e) +
    k.xxx * mapDist(p + k.xxx * e)
  );
}

// Sparse xerophytic desert scrub & dry bunchgrass strictly rooted in transported sheetwash gravel!
// Airy multi-stem branching silhouette with sky/gravel gaps between twigs (never solid green lumps).
struct ScrubHit {
  bool hit;
  float t;
  vec3 pos;
  vec3 normal;
  vec3 albedo;
  float species;
};

ScrubHit tracePedimentScrub(vec3 ro, vec3 rd, float tMax, float animAngle) {
  ScrubHit best;
  best.hit = false;
  best.t = min(tMax, 110.0);
  best.species = 0.0;

  if (ro.y > 46.0 && rd.y > -0.05) return best;

  const float CELL = 5.4;
  vec2 p0 = ro.xz;
  vec2 d2 = rd.xz;
  if (length(d2) < 1e-4) return best;
  vec2 invD = 1.0 / max(abs(d2), vec2(1e-5));
  vec2 stepSign = sign(d2);
  vec2 cell = floor(p0 / CELL);
  vec2 nextB = ((cell + max(stepSign, 0.0)) * CELL - p0) / (d2 + vec2(1e-7) * (1.0 - abs(stepSign)));
  vec2 tDelta = CELL * invD;

  float tCurr = 0.0;
  for (int iter = 0; iter < 24; iter++) {
    if (tCurr > best.t) break;

    float h0 = hash(cell + vec2(13.7, -4.2));
    if (h0 > 0.44) {
      vec2 jitter = 0.16 + 0.68 * hash2(cell + vec2(3.1, 9.4));
      vec2 rootXZ = (cell + jitter) * CELL;
      float bedM = pedimentBedrockMask(rootXZ);
      float rDome = length(rootXZ - DOME_CTR);
      float rT1 = length(rootXZ - TOR1_CTR);
      float rT2 = length(rootXZ - TOR2_CTR);
      float rT3 = length(rootXZ - TOR3_CTR);
      vec2 sw = sheetwashField(rootXZ);
      float suit = smoothstep(0.42, 0.10, bedM) * smoothstep(0.20, 0.64, sw.x + 0.42 * sw.y)
                 * smoothstep(66.0, 80.0, rDome)
                 * smoothstep(9.0, 14.0, rT1) * smoothstep(8.0, 12.5, rT2) * smoothstep(7.5, 11.5, rT3);
      if (suit > 0.24 && hash(cell + vec2(27.3, 1.9)) < suit * 0.80) {
        float rootY = pedimentHeight(rootXZ);
        float ageSeed = hash(cell + vec2(41.2, -17.5));
        float species = step(0.45, hash(cell + vec2(-9.1, 22.8))); // 0 = dry desert stipa grass, 1 = gnarled creosote scrub

        float radXZ = mix(0.42 + 0.44 * ageSeed, 0.78 + 0.92 * ageSeed, species);
        float radY  = mix(0.32 + 0.30 * ageSeed, 0.64 + 0.72 * ageSeed, species);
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
              // Radiating wispy blades / irregular gnarly desert branches with airy gaps
              float stems = 0.5 + 0.5 * sin(angS * (species > 0.5 ? 6.0 : 13.0) + h0 * 21.0 + loc.y * 5.0);
              float twigs = vnoise3(ps * (species > 0.5 ? 6.8 : 11.5) + vec3(h0 * 11.0));
              float fineLeaf = vnoise3(ps * 18.0 - vec3(h0 * 7.0));
              float dens = 0.62 * twigs + 0.38 * fineLeaf + 0.24 * stems;
              float thresh = mix(0.64, 0.72, species) + 0.36 * r2;
              if (dens > thresh) {
                best.hit = true;
                best.t = ts;
                best.pos = ps;
                best.normal = normalize(loc * invR + 0.55 * vec3(vnoise3(ps * 11.0) - 0.5, 0.35, vnoise3(ps * 11.0 + 4.2) - 0.5));
                vec3 grassCol = mix(vec3(0.46, 0.36, 0.17), vec3(0.30, 0.25, 0.14), ageSeed);
                vec3 scrubCol = mix(vec3(0.17, 0.20, 0.11), vec3(0.27, 0.25, 0.16), ageSeed);
                float heightFrac = sat((ps.y - rootY) / max(radY * 1.4, 0.1));
                // Weathered grey-brown woody base transitioning to muted sage/straw tips
                best.albedo = mix(vec3(0.16, 0.13, 0.10), mix(grassCol, scrubCol, species), smoothstep(0.12, 0.52, heightFrac));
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

// Arid Namib / Mojave sky with deep cobalt zenith, golden dust horizon & drifting cirrus (3.0s seamless loop)
vec3 skyColor(vec3 v, vec3 sun, float animAngle, bool neutral, float sunDiskScale) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith = vec3(0.048, 0.168, 0.45);
  vec3 midSky = vec3(0.24, 0.44, 0.71);
  vec3 horizon = mix(vec3(0.84, 0.73, 0.58), vec3(0.98, 0.75, 0.48), pow(s, 3.0));
  vec3 c = mix(horizon, midSky, pow(sat(y), 0.42));
  c = mix(c, zenith, pow(sat(y), 0.90));

  c += vec3(0.54, 0.32, 0.13) * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.070);
  q = ROT * q * vec2(0.56, 1.42) + vec2(24.0, 11.0);
  vec2 drift = vec2(0.18 * cos(animAngle), 0.18 * sin(animAngle));
  float w1 = fbm3(q * 0.58 + drift);
  float w2 = fbm3(q * 1.80 - drift * 1.4 + vec2(3.8, -5.1));
  float cloud = band(0.50, 0.75, 0.66 * w1 + 0.34 * w2) * band(0.02, 0.20, y) * (1.0 - band(0.58, 0.95, y));
  vec3 cCol = mix(vec3(0.82, 0.78, 0.74), vec3(1.18, 1.00, 0.80), 0.45 + 0.55 * pow(s, 2.0));
  c = mix(c, cCol, cloud * (neutral ? 0.22 : 0.50));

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

  // Camera presets (metres, +Y up):
  // Hero: intentional elevated 3/4 oblique pediment vantage revealing the unmistakable concave-upward
  // sloping pediment ramp sweeping radially down from the sharp piedmont angle beneath the granite bornhardt,
  // exposing the beveled granite bedrock apron & tor pedestals against braided golden-ochre sheetwash gravel fans!
  vec3 eye = vec3(-34.0, 22.0, -52.0);
  vec3 look = vec3(12.0, 21.0, 96.0);
  if (camMode == 1) {
    // Close/Macro: tight framing on Tor 1's stacked corestones, beveled granite bedrock plinth,
    // and sharp contact with braided sheetwash gravel & rooted xerophytic scrub
    float ty = pedimentHeight(TOR1_CTR);
    eye = vec3(-5.0, ty + 3.6, -2.5);
    look = vec3(-21.0, ty + 3.5, 17.0);
  } else if (camMode == 2) {
    // Reverse: elevated eastern vista looking across the bornhardt whaleback down the broad pediment & tors
    eye = vec3(124.0, 48.0, 198.0);
    look = vec3(-12.0, 16.0, 36.0);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y = max(eye.y, pedimentHeight(eye.xz) + 2.0);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(fwd + 0.56 * (uv.x * right + uv.y * up));

  // Dramatic side-raking desert sunlight carving half-lit/half-shadowed sculptural granite relief
  vec3 sun;
  if (lightMode == 1) {
    sun = normalize(vec3(-0.92, 0.34, 0.18));
  } else if (lightMode == 2) {
    // Ultra-low raking late-afternoon sun
    sun = normalize(vec3(-0.96, 0.15, 0.24));
  } else if (lightMode == 3) {
    // Backlit rim sun behind the bornhardt crown
    sun = normalize(vec3(0.18, 0.24, 0.95));
  } else if (lightMode == 4) {
    // uLight == 1 alternate high desert sun
    sun = normalize(vec3(0.32, 0.90, -0.29));
  } else {
    // Hero warm golden side-raking sun: left half of bornhardt & tors blaze gold, right half deep cool shadow!
    sun = normalize(vec3(-0.94, 0.25, 0.23));
  }

  float t = 0.0, lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 154.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  // Progressive far stepping guarantees grazing pediment rays reach FAR = 2300 m with ZERO white horizon slivers!
  int maxSteps = uReference ? 880 : 580;
  float stepMul = uReference ? 0.48 : 0.74;
  vec4 hitInfo = vec4(0.0);
  for (int i = 0; i < 880; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.5 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    vec4 res = mapScene(p);
    float hitEps = max(0.004, t * (uReference ? 0.0005 : 0.00085));
    if (res.x <= hitEps) {
      hit = true;
      hitInfo = res;
      break;
    }
    lo = t;
    float minS = (t > 190.0) ? max(0.10, t * (uReference ? 0.0024 : 0.0048)) : (0.42 * hitEps);
    float farBoost = (t > 210.0) ? 1.15 : 1.0;
    t += max(minS, min(res.x * stepMul * farBoost, FAR * 0.030));
  }

  float terrainT = FAR;
  if (hit) {
    float hi = t;
    if (mapDist(eye + hi * v) > 0.0) hi = min(FAR, t + max(0.02, t * 0.0025));
    if (mapDist(eye + hi * v) <= 0.0) {
      for (int i = 0; i < 5; i++) {
        float m = 0.5 * (lo + hi);
        if (mapDist(eye + m * v) > 0.0) lo = m;
        else hi = m;
      }
      t = hi;
    }
    terrainT = t;
    hitInfo = mapScene(eye + t * v);
  }

  ScrubHit scrub = tracePedimentScrub(eye, v, terrainT, animAngle);

  vec3 sunCol = neutral        ? vec3(1.62)
              : lightMode == 2 ? vec3(2.62, 1.46, 0.72)
              : lightMode == 3 ? vec3(2.38, 1.62, 0.94)
              : lightMode == 4 ? vec3(1.72, 1.64, 1.48)
                               : vec3(2.48, 1.62, 0.92);
  vec3 skyAmb = neutral        ? vec3(0.30)
              : lightMode == 2 ? vec3(0.18, 0.28, 0.48)
              : lightMode == 3 ? vec3(0.22, 0.34, 0.56)
                               : vec3(0.18, 0.30, 0.54);
  vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.50, 0.32, 0.17);

  float sunDiskScale = neutral ? 0.15 : (lightMode == 3 ? 0.52 : 0.85);
  vec3 color = skyColor(v, sun, animAngle, neutral, sunDiskScale);

  if (scrub.hit) {
    vec3 p = scrub.pos;
    float vis = 1.0;
    float reach = 0.35;
    vec3 shOrig = p + vec3(0.0, 0.15, 0.0);
    for (int i = 0; i < 40; i++) {
      vec3 a = shOrig + sun * reach;
      float g = mapDist(a);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.0 * g / reach);
      if (vis < 0.005 || reach > 180.0) break;
      reach += clamp(g * 0.65, 0.18 + 0.025 * reach, 2.2 + 0.18 * reach);
    }
    vis = sat(vis);
    float nd = max(dot(scrub.normal, sun), 0.0);
    float wrap = sat((dot(scrub.normal, sun) + 0.35) / 1.35);
    float backSSS = pow(max(dot(v, sun), 0.0), 3.0) * (0.28 + 0.35 * float(lightMode == 3)) * vis;
    vec3 illum = skyAmb * (0.45 + 0.55 * scrub.normal.y) + bounceCol * 0.35
               + sunCol * (0.70 * nd + 0.30 * wrap) * vis;
    color = scrub.albedo * illum + scrub.albedo * sunCol * backSSS * 0.55;

    float haze = 1.0 - exp(-scrub.t / HAZE);
    vec3 dustCol = mix(vec3(0.76, 0.64, 0.48), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.90, 0.48);
    color = mix(color, dustCol, haze);

    if (uDebug == 1) color = vec3(0.38, 0.78, 0.26) * (0.55 + 0.45 * nd);
    if (uDebug == 2) color = mix(vec3(0.72, 0.95, 0.20), vec3(0.18, 0.85, 0.32), scrub.species) * (0.55 + 0.45 * nd);
  } else if (hit) {
    vec3 p = eye + terrainT * v;
    vec2 q = p.xz;
    float footprint = max(0.0002, terrainT / max(1.0, uResolution.y));
    float ne = max(0.014, footprint * (uReference ? 0.55 : 0.88));
    vec3 macroN = calcNormal(p, ne);

    float cosInc = max(0.18, abs(dot(v, macroN)));
    float groundPx = footprint / cosInc;

    float matClass = hitInfo.y;
    float exEdge = hitInfo.z;
    float torJoint = hitInfo.w;

    vec2 sw = sheetwashField(q);
    float pedBedMask = pedimentBedrockMask(q);
    float isRock = (matClass > 0.5) ? 1.0 : pedBedMask;
    float isGravel = 1.0 - isRock;

    float fMed = 1.0 - band(0.06, 0.46, groundPx);
    float fFine = 1.0 - band(0.012, 0.14, groundPx);

    // Natural discontinuous conjugate tectonic hairline joints on beveled granite bedrock pavement
    // (two FBM-warped structural fault azimuths — eliminates cobblestone-like Voronoi tiles in hero & reverse!)
    vec2 jDir1 = vec2(0.86, 0.51);
    vec2 jDir2 = vec2(-0.42, 0.91);
    float jW1 = 1.85 * fbm3(q * 0.065 + vec2(3.1, -2.4));
    float jW2 = 1.65 * fbm3(q * 0.075 - vec2(4.7,  1.9));
    float f1 = abs(fract((dot(q, jDir1) + jW1) * 0.13) - 0.5) * 2.0;
    float f2 = abs(fract((dot(q, jDir2) + jW2) * 0.10) - 0.5) * 2.0;
    float cW = max(0.006, groundPx * 0.085);
    float crack1 = (1.0 - smoothstep(cW * 0.4, cW * 1.8, f1)) * smoothstep(0.36, 0.68, fbm3(q * 0.08 + vec2(6.1, -1.2)));
    float crack2 = (1.0 - smoothstep(cW * 0.4, cW * 1.8, f2)) * smoothstep(0.42, 0.72, fbm3(q * 0.09 - vec2(2.8,  5.4)));
    float pedCrack = sat(max(crack1, crack2)) * pedBedMask * (1.0 - band(0.18, 0.65, groundPx));

    float rockJoint = (matClass > 1.5) ? torJoint : (matClass > 0.5 ? 0.0 : pedCrack);

    // Rich multi-scale granite crystal, exfoliation cleavage & lichen/mineral mottle
    float gMacro = ridge3(p * 0.24 + vec3(1.4, -0.8, 2.2));
    float gMed   = fbm3(p.xz * 0.45 + vec2(p.y * 0.36, -p.y * 0.24));
    float gFine  = vnoise3(p * 4.2);
    float micaSparkle = vnoise3(p * 18.0);

    // Transported sheetwash gravel & sub-angular feldspathic grus cobble texture
    vec2 radDir = normalize(q - DOME_CTR + vec2(1e-4));
    vec2 crossDir = vec2(-radDir.y, radDir.x);
    float flowU = dot(q, crossDir);
    float flowV = dot(q, radDir);
    float washStreak = fbm3(vec2(flowU * 0.72, flowV * 0.13));

    vec3 cobbleV = (fMed > 0.01 && isGravel > 0.01) ? voronoi2(q * 1.75) : vec3(0.5, 0.5, 0.5);
    float cobbleH = (1.0 - smoothstep(0.16, 0.42, cobbleV.x)) * step(0.40, cobbleV.z) * (1.0 - 0.65 * sw.x);
    float pebble = vnoise(q * 5.2 + vec2(washStreak * 1.6, 0.0));
    float fineGrus = vnoise(q * 15.0);

    // Crisp angular granite rock normal perturbation (transforms smooth SDF into rough fractured granite!)
    vec3 rockBump = vec3(
      ridge3(p * 0.55 + vec3(0.15, 0.0, 0.0)) - ridge3(p * 0.55 - vec3(0.15, 0.0, 0.0)),
      ridge3(p * 0.55 + vec3(0.0, 0.15, 0.0)) - ridge3(p * 0.55 - vec3(0.0, 0.15, 0.0)),
      ridge3(p * 0.55 + vec3(0.0, 0.0, 0.15)) - ridge3(p * 0.55 - vec3(0.0, 0.0, 0.15))
    ) * 0.85 + vec3(
      vnoise3(p * 2.6 + vec3(0.08, 0.0, 0.0)) - vnoise3(p * 2.6 - vec3(0.08, 0.0, 0.0)),
      vnoise3(p * 2.6 + vec3(0.0, 0.08, 0.0)) - vnoise3(p * 2.6 - vec3(0.0, 0.08, 0.0)),
      vnoise3(p * 2.6 + vec3(0.0, 0.0, 0.08)) - vnoise3(p * 2.6 - vec3(0.0, 0.0, 0.08))
    ) * 0.45 * fFine;

    vec3 gravelBump = vec3(
      vnoise(q * 3.8 + vec2(0.10, 0.0)) - vnoise(q * 3.8 - vec2(0.10, 0.0)),
      0.0,
      vnoise(q * 3.8 + vec2(0.0, 0.10)) - vnoise(q * 3.8 - vec2(0.0, 0.10))
    ) + 0.72 * vec3(
      vnoise(q * 12.5 + vec2(0.07, 0.0)) - vnoise(q * 12.5 - vec2(0.07, 0.0)),
      0.0,
      vnoise(q * 12.5 + vec2(0.0, 0.07)) - vnoise(q * 12.5 - vec2(0.0, 0.07))
    ) * fFine;

    vec3 normal = normalize(macroN + rockBump * (0.42 * fMed) * isRock + gravelBump * (0.38 * fMed) * isGravel);

    // ALBEDO PALETTE:
    // 1. In-situ plutonic granite bedrock (warm Spitzkoppe rose-buff feldspar, pale fresh spall, dark water runnels)
    vec3 freshGranite = vec3(0.75, 0.62, 0.50);
    vec3 weatheredGranite = mix(vec3(0.56, 0.35, 0.23), vec3(0.42, 0.29, 0.22), 0.55 * gMed + 0.45 * gMacro);
    // Brighten freshly spalled granite right along peeling exfoliation lips (NO dark painted bands!)
    vec3 rockAlb = mix(weatheredGranite, freshGranite, sat(exEdge * 0.56 + 0.20 * (gFine - 0.5)));

    // Vertical dark manganese-iron water-runnel streaks (Tintenstriche) running down steep bornhardt flanks
    float domeAng = atan(q.y - DOME_CTR.y, q.x - DOME_CTR.x);
    float runnelN = fbm3(vec2(domeAng * 24.0, p.y * 0.016) + vec2(2.1, 0.4)) * 0.65
                  + 0.35 * vnoise(vec2(domeAng * 64.0, p.y * 0.028));
    float steepFace = smoothstep(0.78, 0.22, macroN.y) * float(matClass > 0.5 && matClass < 1.5);
    float runnelMask = smoothstep(0.48, 0.76, runnelN) * steepFace * smoothstep(5.0, 20.0, p.y - pedimentHeight(DOME_CTR));
    rockAlb = mix(rockAlb, vec3(0.14, 0.12, 0.13), runnelMask * 0.72);

    // Rich copper-ochre weathered granite patina on isolated tor corestones
    if (matClass > 1.5) {
      vec3 torPatina = mix(vec3(0.48, 0.29, 0.18), vec3(0.68, 0.44, 0.27), smoothstep(0.32, 0.85, macroN.y));
      rockAlb = mix(rockAlb, torPatina, 0.58);
      rockAlb *= (1.0 - 0.62 * torJoint);
    }
    // Cooler silver-rose beveled bedrock pediment pavement with crisp hairline fractures & grus-filled seams
    if (matClass < 0.5) {
      vec3 pavCol = mix(vec3(0.38, 0.35, 0.34), vec3(0.55, 0.48, 0.43), 0.60 * gMed + 0.40 * gMacro);
      rockAlb = mix(pavCol, vec3(0.24, 0.20, 0.17), pedCrack * 0.78);
    }
    rockAlb *= (0.90 + 0.18 * (micaSparkle - 0.5) * fFine + 0.10 * (gMacro - 0.5));

    // 2. Transported sheetwash gravel & feldspathic grus: warm ochre-tan braided gravel bars & bright sandy rills
    float rDome = length(q - DOME_CTR);
    float proxCoarse = 1.0 - smoothstep(60.0, 160.0, rDome);
    vec3 gravelBar = mix(vec3(0.44, 0.31, 0.19), vec3(0.64, 0.46, 0.28), 0.30 + 0.70 * pebble);
    vec3 rillSand  = mix(vec3(0.70, 0.56, 0.38), vec3(0.80, 0.66, 0.47), washStreak);
    vec3 gravelAlb = mix(gravelBar, rillSand, smoothstep(0.36, 0.80, sw.x));
    vec3 cobbleCol = mix(vec3(0.28, 0.22, 0.18), vec3(0.66, 0.52, 0.38), cobbleV.z);
    gravelAlb = mix(gravelAlb, cobbleCol, cobbleH * fMed * 0.74);
    gravelAlb = mix(gravelAlb, vec3(0.52, 0.37, 0.24), proxCoarse * 0.24 * (1.0 - sw.x));
    gravelAlb *= (0.86 + 0.22 * (fineGrus - 0.5) * fFine + 0.10 * (washStreak - 0.5));

    vec3 albedo = mix(gravelAlb, rockAlb, isRock);

    // Soft terrain & tor self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.28;
    vec3 shOrig = p + macroN * 0.09;
    float shK = (lightMode == 2) ? 14.0 : 10.5;
    for (int i = 0; i < 64; i++) {
      vec3 a = shOrig + sun * reach;
      float g = mapDist(a);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, shK * g / reach);
      if (vis < 0.004 || reach > 290.0) break;
      reach += clamp(g * 0.58, 0.18 + 0.025 * reach, 2.0 + 0.18 * reach);
    }
    vis = sat(vis);

    // Seamless 3.0s drifting arid cloud-shadow modulation
    vec2 cloudProj = q * 0.0048 + vec2(0.18 * cos(animAngle), 0.18 * sin(animAngle));
    float cloudShade = 0.87 + 0.13 * band(0.32, 0.72, fbm3(cloudProj + vec2(5.2, -3.1)));

    // Broad multi-scale SDF contact AO grounding bornhardt buttresses, talus blocks & tor plinths into the pediment!
    float contactAO = calcContactAO(p, macroN);
    float ao = contactAO * (1.0 - 0.46 * torJoint * float(matClass > 1.5) - 0.08 * exEdge);
    ao *= (0.78 + 0.22 * smoothstep(-0.2, 0.8, macroN.y));

    float nd = max(dot(normal, sun), 0.0);
    float directGate = band(0.0, 0.08, max(dot(macroN, sun), 0.0));
    float shadowTerm = vis * directGate;

    // Modulate direct-to-ambient balance cleanly so broad contact shadows anchor every rock base naturally
    float contactShade = mix(0.62, 1.0, contactAO);
    vec3 illum = skyAmb * (0.38 + 0.62 * normal.y) * ao
               + bounceCol * (0.62 - 0.38 * normal.y) * (0.45 + 0.55 * vis) * ao
               + sunCol * nd * vis * cloudShade * contactShade;
    color = albedo * illum;

    // Distinct specular response: crystalline granite feldspar & dark water-runnel sheen vs matte sheetwash gravel
    vec3 hv = normalize(sun - v);
    float nh = max(dot(normal, hv), 0.0);
    float rockSpec = pow(nh, 34.0) * (0.14 + 0.24 * runnelMask) * isRock * shadowTerm;
    float micaGlint = pow(nh, 110.0) * band(0.70, 0.90, micaSparkle) * fFine * isRock * 0.62 * shadowTerm;
    float gravelSpec = pow(nh, 14.0) * 0.045 * isGravel * shadowTerm;
    color += sunCol * (rockSpec + micaGlint + gravelSpec);

    if (uOpen > 0.5 && uDebug == 0) {
      float cont = 1.0 - smoothstep(0.0, max(0.08, groundPx * 1.1), abs(fract(p.y * 0.2) - 0.5) * 5.0);
      float contact = 1.0 - smoothstep(0.0, 0.18, abs(pedBedMask - 0.5));
      vec3 ov = mix(vec3(0.95, 0.90, 0.72), vec3(0.25, 0.92, 0.85), contact);
      color = mix(color, ov * (0.65 + 0.35 * nd), 0.50 * max(cont, contact * (1.0 - float(matClass > 0.5))));
    }

    float haze = 1.0 - exp(-terrainT / HAZE);
    vec3 dustCol = mix(vec3(0.76, 0.64, 0.48), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.90, 0.48);
    color = mix(color, dustCol, haze);

    // Diagnostic Mode 1 (Mechanism-specific: Bedrock vs Transported Sheetwash Gravel + Exfoliation & Joints):
    if (uDebug == 1) {
      vec3 rockCol = mix(vec3(0.24, 0.44, 0.78), vec3(0.98, 0.76, 0.16), exEdge);
      rockCol = mix(rockCol, vec3(0.92, 0.18, 0.72), sat(rockJoint * 1.4));
      vec3 washCol = mix(vec3(0.54, 0.62, 0.26), vec3(0.95, 0.84, 0.38), sw.x);
      vec3 diag = mix(washCol, rockCol, isRock);
      color = diag * (0.48 + 0.52 * sat(dot(macroN, normalize(vec3(-0.65, 0.68, -0.35)))));
    }

    // Diagnostic Mode 2 (Landform & Representation Segmentation + 5 m Contours):
    if (uDebug == 2) {
      vec3 seg = vec3(0.68, 0.56, 0.34);
      if (matClass > 1.5) seg = vec3(0.16, 0.76, 0.92);
      else if (matClass > 0.5) seg = vec3(0.90, 0.34, 0.22);
      else seg = mix(vec3(0.66, 0.54, 0.30), vec3(0.62, 0.56, 0.78), pedBedMask);
      float cont = 1.0 - smoothstep(0.0, max(0.08, groundPx * 1.1), abs(fract(p.y * 0.2) - 0.5) * 5.0);
      seg = mix(seg, vec3(0.98), cont * 0.70);
      color = seg * (0.50 + 0.50 * sat(dot(macroN, normalize(vec3(-0.65, 0.68, -0.35)))));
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
