#version 300 es
// Credits: Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Avalanche chute geomorphology, depositional runout lobe, disturbance-age ecological succession
// (pioneer shrubs, young saplings, J-curved bent survivors, old-growth trim-line firs), and
// chronosequence diagnostics derived originally for this study.
precision highp float;
precision highp int;

// Subalpine avalanche chute slicing through old-growth mountain fir forest.
// Corridor age since disturbance drives continuous ecological succession from active scour &
// hummocky boulder/log depositional lobe through flexible pioneer slide-alder shrubs, young
// conifer saplings, and J-curved pistol-butt bent survivors to towering bordering old-growth firs.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // seamless 3.0s loop (hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = mid-succession corridor; > 0.5 = fresher post-avalanche disturbance (-14 yr)
uniform int uView;        // 0 = hero lobe-to-chute view, 1 = close bent survivor & pioneer shrubs, 2 = reverse downhill
uniform int uCamMode;     // 0 = hero framing, 1 = close trim-line macro (aliases uView == 1 when uView == 0)
uniform int uLightMode;   // 0 = crisp afternoon side-light, 1 = strict grayscale (R==G==B), 2 = grazing, 3 = backlit
uniform int uLight;       // 0 = default side-sun, 1 = high alpine midday, 2 = grazing
uniform int uDebug;       // 0 = beauty, 1 = corridor age & succession guild map, 2 = placement/landform/proxy IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & extended proxy LOD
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
float n(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
float fb3(vec2 p) {
  return 0.56 * n(p) + 0.29 * n(R * p * 2.04 + vec2(13.7, -5.2)) +
         0.15 * n(p * 4.17 - vec2(7.1, 11.3));
}
float fb(vec2 p) {
  return 0.52 * n(p) + 0.26 * n(R * p * 2.03 + vec2(17.1, -8.3)) +
         0.14 * n(p * 4.19 - vec2(8.3, 4.1)) + 0.08 * n(R * p * 8.37 + vec2(3.1, 9.7));
}
float ridge(vec2 p) {
  float v = 2.0 * fb(p) - 1.0;
  return 1.0 - sqrt(v * v + 0.0025);
}
// Broad-crested C2 alpine granite massif multifractal (smooths out sawtooth skyline spikes)
float alpineCrag(vec2 p) {
  float acc = 0.0;
  float amp = 0.56;
  float w = 1.0;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    float s = 2.0 * n(q) - 1.0;
    float v = 1.0 - sqrt(s * s + 0.030);
    v = v * (0.45 + 0.55 * v) * w;
    w = sat(0.45 + v * 1.15);
    acc += v * amp;
    q = R * q * 2.04 + vec2(11.3, -7.7);
    amp *= 0.46;
  }
  return acc;
}

const float FAR = 1020.0;
const float SLOPE = 4.5;
const float HAZE = 980.0;
const float CELL = 5.2;

// Camera presets (EYE/LOOK Y are offsets above terrain height when uEye==uTarget)
const vec3 EYE     = vec3(-22.0, 8.8, -50.0);
const vec3 LOOK    = vec3(4.5, 22.0, 92.0);
const vec3 CLOSE   = vec3(-16.5, 3.2, -16.0);
const vec3 CLOOK   = vec3(5.5, 2.8, 12.0);
const vec3 REVERSE = vec3(19.0, 12.5, 118.0);
const vec3 RLOOK   = vec3(-4.0, 2.0, -28.0);
// Crisp late-afternoon alpine side-light raking from left-west across the chute & trim-line
const vec3 SUN_DEF = vec3(-0.74, 0.38, -0.55);

// Sinuous avalanche chute centerline x(z) and tangent
float chuteCenterX(float z) {
  return 11.5 * sin(z * 0.019) + 0.055 * z - 2.0;
}
float chuteSlopeX(float z) {
  return 11.5 * 0.019 * cos(z * 0.019) + 0.055;
}
// Downslope flow direction in XZ (from upper starting zone +Z down onto depositional lobe -Z)
vec2 downslopeDir(vec2 q) {
  return normalize(vec2(-chuteSlopeX(q.y), -1.0));
}

// Half-width of the active avalanche corridor along Z:
// Broad starting funnel high up (>150m), pinched track mid-slope (17..22m), splayed runout lobe (<25m).
float chuteHalfWidth(float z) {
  float lobeSplay = 12.5 * exp(-sq((z + 10.0) / 28.0));
  float startFunnel = 14.0 * band(140.0, 225.0, z);
  return 17.5 + lobeSplay + startFunnel + 2.2 * sin(z * 0.053);
}

// Depositional runout lobe footprint mask in [0, 1] centered around z in [-38, +32]
float lobeMask(vec2 p) {
  float cx = chuteCenterX(p.y);
  float dx = p.x - cx;
  float hw = chuteHalfWidth(p.y) * (0.94 + 0.16 * (n(p * 0.06) - 0.5));
  float lateral = 1.0 - band(0.45, 1.12, abs(dx) / max(hw, 1.0));
  // Rounded lobate toe edge with fingered debris tongues around z ~ -34..-24
  float toeZ = -34.0 + 0.020 * dx * dx + 6.5 * (n(p * 0.075 + vec2(2.1, -1.3)) - 0.5);
  float along = band(toeZ, toeZ + 14.0, p.y) * (1.0 - band(18.0, 44.0, p.y));
  return sat(lateral * along);
}

// Track scour mask along the steep mountain wall (z in [12, 235])
float trackMask(vec2 p) {
  float cx = chuteCenterX(p.y);
  float dx = abs(p.x - cx);
  float hw = chuteHalfWidth(p.y);
  float lat = 1.0 - band(0.55, 1.18, dx / max(hw, 1.0));
  return sat(lat * band(-12.0, 22.0, p.y) * (1.0 - band(215.0, 255.0, p.y)));
}

// Subalpine mountain wall + incised sinuous avalanche track + convex hummocky depositional lobe
// + dramatic craggy alpine starting couloirs & across-valley mountain range for reverse horizon.
float height(vec2 p) {
  // Valley floor trough around z in [-95, +5] with gentle drainage grade
  float valleyFloor = 6.5 + 0.045 * clamp(p.y + 45.0, -45.0, 65.0) + 3.2 * fb(p * 0.022 + vec2(1.4, -2.1));
  float wallRamp = band(-4.0, 235.0, p.y);
  float mountainWall = (128.0 + 24.0 * fb(p * 0.011 + vec2(3.2, 1.1))) * pow(wallRamp, 1.38);

  float cx = chuteCenterX(p.y);
  float sideDist = abs(p.x - cx);
  float shoulders = 32.0 * band(26.0, 92.0, sideDist) * band(-10.0, 125.0, p.y) *
                    (0.65 + 0.45 * ridge(p * 0.018 + vec2(-1.7, 2.8)));

  // Broad connected alpine headwall massif, subordinate buttress ribs & U-shaped glacial starting cirque (z > 135m)
  // (broad summit shoulders & realistic cirque cliffs; zero narrow pinched tips or sawtooth teeth!)
  vec2 mp = p + 22.0 * (vec2(fb3(p * 0.005 + vec2(1.8, -2.3)),
                             fb3(p * 0.005 + vec2(-2.7, 1.9))) - 0.5);
  float highMask = band(135.0, 315.0, mp.y);
  float leftShoulder  = 58.0 * exp(-sq((mp.x + 125.0) / 145.0)) * band(165.0, 355.0, mp.y);
  float rightShoulder = 64.0 * exp(-sq((mp.x - 108.0) / 155.0)) * band(170.0, 370.0, mp.y);
  float colConnect    = 36.0 * band(180.0, 345.0, mp.y);
  // U-shaped glacial starting-zone cirque & subordinate rock-rib couloirs funneling into the avalanche chute
  float headCouloirs = -20.0 * band(132.0, 245.0, p.y) *
                       exp(-sq((p.x - cx - 8.0 * sin(p.y * 0.03)) / 36.0)) *
                       (0.58 + 0.42 * ridge(p * vec2(0.028, 0.013) + vec2(1.2, -0.7)));
  float highPeaks = highMask * (
      64.0 * alpineCrag(mp * vec2(0.0042, 0.0048) + vec2(2.4, -1.1)) +
      28.0 * ridge(mp * vec2(0.011, 0.010) - vec2(1.8, 3.4))) +
      colConnect + (leftShoulder + rightShoulder) * (0.62 + 0.38 * alpineCrag(mp * vec2(0.0075, 0.0070) + vec2(3.3, 1.2))) +
      headCouloirs;

  // Across-valley broad forested mountain ridge & distant alpine massif behind camera (z < -105m)
  float acrossMask = band(-95.0, -300.0, mp.y);
  float acrossWall = acrossMask * (
      84.0 * band(-105.0, -350.0, mp.y) +
      48.0 * alpineCrag(mp * vec2(0.0038, 0.0044) + vec2(-3.1, 2.4)) +
      22.0 * ridge(mp * vec2(0.010, 0.0085) + vec2(2.7, -1.5)) +
      42.0 * exp(-sq((mp.x + 120.0) / 175.0)) * band(-185.0, -440.0, mp.y) +
      46.0 * exp(-sq((mp.x - 125.0) / 185.0)) * band(-195.0, -460.0, mp.y));

  float tm = trackMask(p);
  float scourDepth = -8.6 * tm * band(18.0, 95.0, p.y) * (1.0 - 0.25 * band(165.0, 225.0, p.y));

  // Convex hummocky depositional debris lobe piling up where the track hits the valley floor
  float lm = lobeMask(p);
  float lobeMound = 0.0;
  if (lm > 0.001) {
    vec2 flowQ = vec2(p.x - cx, p.y);
    float hummock = fb(flowQ * vec2(0.11, 0.065) + vec2(4.2, -1.8));
    float levees  = band(0.55, 0.92, abs(flowQ.x) / max(chuteHalfWidth(p.y), 1.0)) * 2.5;
    // Rougher churned cobble/talus relief across the depositional fan
    float clastBump = 1.65 * sq(ridge(p * 0.28 + vec2(1.3, 2.7))) + 0.72 * fb3(p * 0.72);
    lobeMound = lm * (2.4 + 4.8 * sq(hummock) + levees + clastBump);
  }

  float ribs = 3.8 * ridge(p * vec2(0.038, 0.030) + vec2(0.9, -2.4)) + 1.2 * fb3(p * 0.14);

  return valleyFloor + mountainWall + shoulders + highPeaks + acrossWall + scourDepth + lobeMound + ribs;
}

// Ecological chronosequence: Corridor Age Since Last Stand-Replacing Avalanche (in years, [0..120]).
float corridorAge(vec2 q, float openShift) {
  float cx = chuteCenterX(q.y);
  float hw = chuteHalfWidth(q.y);
  float curveBias = 2.6 * sin(q.y * 0.019 + 0.7);
  float dx = abs(q.x - cx - curveBias);
  float normDist = dx / max(hw, 1.0);

  float toeReturn = 1.0 - band(-44.0, -24.0, q.y);
  float uEff = max(normDist, toeReturn * 1.45);

  float patchN = (fb3(q * vec2(0.068, 0.045) + vec2(3.7, -2.2)) - 0.5) * 0.22;
  float u = max(0.0, uEff + patchN);

  // Tighter active scree core (u < 0.22), lush wide pioneer shrub corridor (u = 0.22..0.74),
  // distinct young sapling belt (u = 0.74..1.05), towering old-growth trim-line (u > 1.05)
  float age = 2.0 + 18.0 * band(0.14, 0.54, u) +
              36.0 * band(0.56, 0.98, u) +
              64.0 * band(0.94, 1.32, u);

  float lm = lobeMask(q);
  float lobeCore = lm * (1.0 - band(0.24, 0.76, normDist));
  age = mix(age, min(age, 2.2 + 4.8 * fb3(q * 0.14)), lobeCore * 0.86);

  age -= 14.0 * openShift * (1.0 - band(0.95, 1.32, normDist));
  return clamp(age, 0.0, 120.0);
}

// Ground materials: variegated dark-grey gneiss talus & earthy cobbles on depositional lobe,
// localized dirty compacted firn pockets, vivid pioneer slide-alder understory, dark mossy duff,
// and steep dark fractured alpine granite crags contrasting against snow couloirs!
vec3 terrainMaterial(vec3 p, vec3 N, float px, float age, out float snowAmt) {
  vec2 q = p.xz;
  float y = p.y;
  float lm = lobeMask(q);
  float macro = fb(q * 0.055 + vec2(1.9, -2.4));
  float fine  = fb(q * 0.44 + vec2(-3.2, 4.1));
  float scree = fb3(q * 1.65 + vec2(5.4, -1.7));
  float rck   = ridge(q * 0.22 + vec2(2.1, 0.8));

  // Fractured dark alpine slate-granite headwall crags with vertical couloir fracture streaks & bedding
  vec3 rockDark  = vec3(0.052, 0.058, 0.072);
  vec3 rockLight = vec3(0.22, 0.22, 0.215);
  float strata   = 0.5 + 0.5 * sin(y * 0.26 + q.x * 0.05 + 2.8 * fb3(q * 0.04));
  float vCrack   = band(0.54, 0.84, ridge(vec2(q.x * 0.16 + 0.04 * q.y, y * 0.035) + vec2(3.1, -1.2)));
  vec3 rock = mix(rockDark, rockLight, 0.16 + 0.44 * fine + 0.24 * rck + 0.16 * strata);
  rock *= mix(1.0, 0.46, vCrack * band(70.0, 115.0, y));

  // Variegated dark-grey & earthy-ochre churned avalanche scree & angular cobbles on depositional lobe
  float cobble = fb3(q * 2.8 + vec2(-1.4, 3.7));
  vec3 rawScree = mix(vec3(0.095, 0.088, 0.078), vec3(0.28, 0.245, 0.195), 0.22 + 0.48 * scree + 0.30 * cobble);
  rawScree = mix(rawScree, vec3(0.18, 0.135, 0.085), band(0.40, 0.74, macro) * 0.52);
  // Dark mineral scree crevices between hummocks
  rawScree *= mix(1.0, 0.62, band(0.62, 0.88, ridge(q * 0.48 + vec2(2.3, -1.7))));

  // Pioneer herbaceous & slide-alder understory turf: vivid warm chartreuse-olive & russet-ochre
  vec3 pioneerHerb = mix(vec3(0.14, 0.215, 0.052), vec3(0.28, 0.255, 0.074), macro);
  pioneerHerb = mix(pioneerHerb, vec3(0.24, 0.12, 0.048), band(0.52, 0.80, fine) * 0.48);

  vec3 youngFloor = mix(vec3(0.072, 0.130, 0.046), vec3(0.142, 0.178, 0.060), fine);
  vec3 oldDuff    = mix(vec3(0.036, 0.060, 0.032), vec3(0.088, 0.102, 0.044), fine);

  vec3 groundCol = mix(rawScree, pioneerHerb, band(3.0, 9.5, age));
  groundCol = mix(groundCol, youngFloor, band(18.0, 36.0, age));
  groundCol = mix(groundCol, oldDuff, band(46.0, 68.0, age));

  // Steep headwall rock cliffs vs slope-dependent talus/scree aprons fanning at angle of repose (26-38 deg)
  float screeApron = band(72.0, 96.0, y) * (1.0 - band(118.0, 142.0, y)) *
                     band(0.66, 0.80, N.y) * (1.0 - band(0.88, 0.96, N.y));
  vec3 talusCol = mix(vec3(0.16, 0.155, 0.148), vec3(0.30, 0.285, 0.265), 0.35 + 0.65 * scree);
  rock = mix(rock, talusCol, screeApron * 0.78);

  float rockExpose = sat((1.0 - band(0.52, 0.84, N.y)) + band(84.0, 110.0, y));
  vec3 col = mix(groundCol, rock, rockExpose * 0.94);

  // Localized dirty compacted avalanche snow/firn patches in shaded lobe pockets,
  // PLUS crisp high-contrast alpine snowfields & starting couloirs cleanly above the dark rocky chute throat
  // (avoids milky snow-blur smudge where the track enters the starting zone!).
  float lobeSnow = lm * band(0.70, 0.87, fb(q * 0.13 + vec2(2.4, -3.1))) *
                   (1.0 - band(3.5, 9.0, age)) * band(0.72, 0.90, N.y);
  float throatClear = 1.0 - 0.78 * trackMask(q) * (1.0 - band(118.0, 142.0, y));
  float couloirSnow = 0.24 * exp(-sq((q.x - chuteCenterX(q.y)) / 34.0)) * band(124.0, 158.0, y);
  float upperSnow = band(102.0, 132.0, y) * band(0.56, 0.78, N.y + 0.22 * (macro - 0.48) + couloirSnow) * throatClear;
  snowAmt = sat(max(lobeSnow * 0.85, upperSnow));

  vec3 dirtyFirn  = mix(vec3(0.46, 0.47, 0.49), vec3(0.74, 0.76, 0.80), fine);
  vec3 alpineSnow = mix(vec3(0.78, 0.85, 0.94), vec3(0.97, 0.99, 1.0), fine);
  vec3 snowCol = mix(dirtyFirn, alpineSnow, band(64.0, 108.0, y));

  col = mix(col, snowCol, snowAmt);
  return col;
}

vec3 sky(vec3 v, vec3 sun, int lightMode, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.055, 0.165, 0.42);
  vec3 horizon = vec3(0.70, 0.79, 0.86);
  vec3 sunGlow = vec3(0.64, 0.42, 0.20);

  if (lightMode == 1) {
    zenith = vec3(0.14);
    horizon = vec3(0.74);
    sunGlow = vec3(0.28);
  } else if (lightMode == 2) {
    zenith = vec3(0.045, 0.125, 0.32);
    horizon = vec3(0.78, 0.64, 0.52);
    sunGlow = vec3(0.90, 0.46, 0.18);
  } else if (lightMode == 3) {
    zenith = vec3(0.055, 0.135, 0.34);
    horizon = vec3(0.84, 0.68, 0.52);
    sunGlow = vec3(1.05, 0.54, 0.22);
  }

  vec3 c = mix(horizon, zenith, pow(sat(y), 0.48));
  c += sunGlow * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  float wAng = TAU * phase;
  vec2 q = v.xz / (y + 0.075) + vec2(0.14 * sin(wAng), 0.07 * cos(wAng));
  vec2 qw = R * q * vec2(0.70, 1.35) + vec2(42.0, 14.0);
  float cl = 0.62 * fb(qw * 0.66) + 0.26 * fb(qw * 2.2 + vec2(3.1, -1.7)) + 0.12 * n(qw * 7.2);
  float cLit = 0.62 * fb((qw + vec2(-0.10, 0.06)) * 0.66) + 0.26 * fb((qw + vec2(-0.10, 0.06)) * 2.2 + vec2(3.1, -1.7));
  float vapor = band(0.48, 0.74, cl) * band(0.02, 0.20, y);
  float lit = sat(0.46 + 1.8 * (cl - cLit) + 0.4 * pow(s, 2.0));

  vec3 cShadow = (lightMode == 1) ? vec3(0.42) : vec3(0.40, 0.48, 0.60);
  vec3 cSun = (lightMode == 1) ? vec3(0.95) : vec3(1.20, 1.08, 0.94);
  c = mix(c, mix(cShadow, cSun, lit), vapor * 0.80);

  vec3 discCol = (lightMode == 1) ? vec3(1.6) : vec3(2.4, 1.9, 1.35);
  c += sunGlow * 0.72 * pow(s, 26.0) + discCol * band(0.9994, 0.99992, s);
  return c;
}

// Foliage cluster proxy supporting both conifer needle boughs (guild 3,4,5) and
// broadleaf subalpine slide-alder / willow shrub canopies (guild 2).
void foliageProxy(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 leanXZ, vec3 leafBase,
                  float seed, bool isBroadleaf, int guildCode,
                  inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                  inout float occl, inout int hitGuild) {
  vec3 p = o - center;
  vec3 dir = v;
  p.xz -= leanXZ * p.y;
  dir.xz -= leanXZ * dir.y;

  vec3 invR = 1.0 / max(radii, vec3(0.05));
  vec3 a = dir * invR;
  vec3 b = p * invR;
  float aa = dot(a, a);
  float bb = dot(a, b);
  float disc = bb * bb - aa * (dot(b, b) - 1.0);
  if (disc <= 0.0) return;

  float halfSpan = sqrt(disc) / aa;
  float mid = -bb / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT  = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  float at = nearT;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  float leaves = 0.0;
  bool found = false;
  float stride = max(0.024, (mid + halfSpan - nearT) / 10.0);

  for (int j = 0; j < 11; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 fCoord = pos.xz * (isBroadleaf ? 1.85 : 1.50) + pos.y * vec2(0.45, -0.68);
    float clump = 0.56 * n(fCoord * 2.2 + seed * 12.3) +
                  0.44 * n((pos.xy + pos.z * 0.45) * 5.6 + seed * 3.1);
    float micro = (1.0 - band(35.0, 105.0, at)) * (n(fCoord * 12.8) - 0.5);
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = 0.5 + 0.5 * cos(az * (isBroadleaf ? 5.0 : 7.0) + seed * 6.28 + 1.6 * radial.y);
    float droop = isBroadleaf ? (radial.y - 0.08) : (radial.y + 0.28 * rH * rH - 0.06);
    float fill = 1.0 - rH * rH - (isBroadleaf ? 1.25 : 1.65) * droop * droop - 0.38 * (1.0 - fan) * rH;
    if (fill > (isBroadleaf ? 0.22 : 0.26) + (clump - 0.44) * 1.40 + micro * 0.48) {
      found = true;
      leaves = clump + 0.48 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 g = radial * invR;
  g.y -= dot(leanXZ, g.xz);
  vec3 gN = normalize(g + vec3(1e-6));
  vec2 nf = pos.xz + pos.y * vec2(0.47, -0.71);
  norm = normalize(gN + 1.9 * vec3(n(nf * 5.4 + 7.0) - 0.5,
                                   n(pos.xy * 5.5 + 2.0) - 0.45,
                                   n(nf * 4.9 + 17.0) - 0.5));
  float outer = sat(0.55 * length(radial) + 0.45 * (radial.y * 0.5 + 0.5));
  vec3 col = leafBase * (0.48 + 0.90 * sat(leaves) + 0.22 * n(pos.xy * 11.2 + pos.z * 2.2));
  // Subtle sunlit russet/amber autumn-alpine leaf tips on pioneer alder shrubs
  if (isBroadleaf) {
    float tipWarm = band(0.52, 0.92, outer) * band(0.44, 0.78, leaves);
    col = mix(col, vec3(0.32, 0.24, 0.06), tipWarm * 0.34);
  }
  pigment = col;
  occl = sat(0.28 + 0.72 * outer);
  matId = isBroadleaf ? 3 : 2;
  hitGuild = guildCode;
  t = at;
}

// Tapered trunk / curved J-stem / shattered pale avalanche log cylinder intersection.
void woodCyl(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol,
             float scarAmt, vec2 scarDir, int guildCode, int customMat,
             inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
             inout float occl, inout int hitGuild) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;

  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy;
  float b = dot(ox, dx) - k * dy * r;
  float c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0.0 || abs(a) < 1e-6) return;

  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  if (at <= 0.015 || at >= t || y < 0.0 || y > L) return;

  vec3 az = normalize(ox + dx * at + vec3(1e-6));
  vec3 pos = o + v * at;
  float ang = atan(az.z, az.x);
  vec2 rings = vec2(ang * 15.0, dot(pos - foot, axis) * 0.55);
  float furrow = band(0.35, 0.67, 0.62 * n(rings) + 0.38 * n(rings * 2.8));
  vec3 tang = normalize(cross(axis, az) + vec3(1e-6));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(0.08, 0.0)) - n(rings - vec2(0.08, 0.0))) * 3.5);

  // Upslope avalanche impact bark stripping (exposes pale splintered sapwood)
  float upslopeHit = band(-0.1, 0.65, -dot(az.xz, scarDir));
  float stripped = sat(scarAmt * (0.35 + 0.80 * upslopeHit));
  vec3 sapwood = vec3(0.48, 0.41, 0.32) * (0.74 + 0.38 * furrow);
  vec3 darkBark = barkCol * (0.38 + 0.78 * furrow + 0.18 * n(pos.xy * 4.2 + pos.z));

  pigment = mix(darkBark, sapwood, stripped);
  occl = 0.54 + 0.46 * furrow;
  matId = customMat;
  hitGuild = guildCode;
  t = at;
}

// Angular fractured gneiss boulder proxy: plane-cut polyhedron SDF marched inside bounding ellipsoid
void boulderProxy(vec3 o, vec3 v, vec3 center, vec3 radii, float seed,
                  inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                  inout float occl, inout int hitGuild) {
  vec3 invR = 1.0 / max(radii, vec3(0.08));
  vec3 a = v * invR;
  vec3 b = (o - center) * invR;
  float aa = dot(a, a), bb = dot(a, b);
  float disc = bb * bb - aa * (dot(b, b) - 1.0);
  if (disc <= 0.0) return;

  float halfSpan = sqrt(disc) / aa;
  float mid = -bb / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT  = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  // Rotated cleavage planes create sharp fractured alpine gneiss block facets (never oval eggs!)
  float ang = seed * TAU;
  float ca = cos(ang), sa = sin(ang);
  mat2 rot = mat2(ca, -sa, sa, ca);

  float at = nearT;
  float stride = max(0.020, (mid + halfSpan - nearT) / 11.0);
  bool found = false;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  vec3 fNorm = vec3(0.0, 1.0, 0.0);

  for (int j = 0; j < 12; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec3 q = radial;
    q.xz = rot * q.xz;
    // 6-plane faceted angular block intersection + sharp fracture chip displacement
    float p1 = abs(q.x) * 1.18 + 0.28 * q.y - 0.72;
    float p2 = abs(q.z) * 1.15 - 0.24 * q.y - 0.70;
    float p3 = abs(q.y) * 1.25 + 0.22 * q.x - 0.74;
    float p4 = (q.x * 0.72 + q.y * 0.68 + q.z * 0.55) - 0.68;
    float p5 = (-q.x * 0.65 + q.y * 0.72 - q.z * 0.58) - 0.66;
    float chip = (fb3(pos.xz * 2.4 + pos.y * 1.6 + seed * 7.0) - 0.5) * 0.24;
    float dBlock = max(max(max(p1, p2), max(p3, p4)), p5) + chip;
    if (dBlock <= 0.0) {
      found = true;
      // Pick dominant cleavage plane normal for crisp rock facets
      vec3 locN = vec3(0.0, 1.0, 0.0);
      if (p1 >= p2 && p1 >= p3 && p1 >= p4 && p1 >= p5) locN = vec3(sign(q.x) * 1.18, 0.28, 0.0);
      else if (p2 >= p3 && p2 >= p4 && p2 >= p5)        locN = vec3(0.0, -0.24, sign(q.z) * 1.15);
      else if (p3 >= p4 && p3 >= p5)                    locN = vec3(0.22, sign(q.y) * 1.25, 0.0);
      else if (p4 >= p5)                                locN = vec3(0.72, 0.68, 0.55);
      else                                              locN = vec3(-0.65, 0.72, -0.58);
      locN.xz = mat2(ca, sa, -sa, ca) * locN.xz;
      fNorm = normalize(locN * invR + vec3(1e-6));
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec2 nf = pos.xz * 3.8 + pos.y * 2.1;
  norm = normalize(fNorm + 0.45 * vec3(n(nf + vec2(0.15, 0.0)) - n(nf - vec2(0.15, 0.0)),
                                       n(pos.xy * 4.2) - 0.5,
                                       n(nf + vec2(0.0, 0.15)) - n(nf - vec2(0.0, 0.15))));
  float grain = fb3(pos.xz * 2.4 + pos.y * 1.4);
  vec3 col = mix(vec3(0.11, 0.115, 0.125), vec3(0.36, 0.345, 0.315), grain);
  col = mix(col, vec3(0.44, 0.41, 0.36), band(0.50, 0.88, norm.y) * 0.32);
  pigment = col;
  occl = sat(0.48 + 0.52 * (radial.y * 0.5 + 0.5));
  matId = 5;
  hitGuild = 1;
  t = at;
}

// Ecological Guilds determined deterministically from corridorAge(root):
//   1 = Active debris (angular boulders & downslope-aligned shattered logs in depositional lobe, age < 7 yr)
//   2 = Pioneer subalpine shrubs (downslope-swept multi-stemmed slide alder & willow, age 4..24 yr)
//   3 = Young conifer saplings (bright warm-emerald pole-stage spruce/pine regeneration, age 20..52 yr)
//   4 = Bent survivors (J-curved pistol-butt conifers bent downslope along chute margins & lobe islands)
//   5 = Old-growth bordering firs (towering dark cathedral trim-line conifers, age > 50 yr)
struct PatchSpec {
  vec2 root;
  float baseH;
  float age;
  int guild;
  float height;
  float width;
  float seed;
  vec2 flowDir;
  bool valid;
};

PatchSpec evalPatchCell(vec2 id, float openShift) {
  PatchSpec s;
  s.valid = false;
  vec2 rnd = hash2(id + vec2(31.7, 17.9));
  float seed = hash(id + vec2(67.3, 41.1));
  vec2 root = (id + 0.15 + 0.70 * rnd) * CELL;

  // Keep camera overlooks unobstructed
  float camClear = band(8.5, 14.5, length(root - EYE.xz)) *
                   band(4.8, 8.5, length(root - CLOSE.xz)) *
                   band(7.5, 13.0, length(root - REVERSE.xz));
  if (camClear < 0.15) return s;

  // Deterministic hero ecological showcase placements in foreground/lower-midground:
  // (-1,-1) & (2, 1): dramatic J-curved pistol-butt BENT SURVIVORS standing at the lobe/chute margin!
  // (-2,-3) & (0,-3): foreground depositional boulders & shattered downslope avalanche logs!
  // (0, 0), (-1, 2): lush flexible pioneer slide-alder shrub clusters!
  bool isHeroSurvivor = (id == vec2(-1.0, -1.0) || id == vec2(2.0, 1.0) || id == vec2(-2.0, 3.0));
  bool isHeroDebris   = (id == vec2(-2.0, -3.0) || id == vec2(0.0, -3.0) || id == vec2(-1.0, -4.0));
  bool isHeroShrub    = (id == vec2(0.0, 0.0)   || id == vec2(-1.0, 1.0));

  if (id == vec2(-1.0, -1.0)) { root = (id + vec2(0.45, 0.52)) * CELL; seed = 0.76; }
  if (id == vec2( 2.0,  1.0)) { root = (id + vec2(0.40, 0.48)) * CELL; seed = 0.64; }
  if (id == vec2(-2.0,  3.0)) { root = (id + vec2(0.58, 0.45)) * CELL; seed = 0.82; }
  if (id == vec2(-2.0, -3.0)) { root = (id + vec2(0.52, 0.55)) * CELL; seed = 0.72; }
  if (id == vec2( 0.0, -3.0)) { root = (id + vec2(0.44, 0.46)) * CELL; seed = 0.62; }
  if (id == vec2(-1.0, -4.0)) { root = (id + vec2(0.48, 0.54)) * CELL; seed = 0.85; }
  if (id == vec2( 0.0,  0.0)) { root = (id + vec2(0.50, 0.48)) * CELL; seed = 0.68; }
  if (id == vec2(-1.0,  1.0)) { root = (id + vec2(0.46, 0.56)) * CELL; seed = 0.58; }

  float h0 = height(root);
  // Alpine treeline ceiling around y ~ 94m (above this: bare rock & snow starting couloirs)
  if (!isHeroSurvivor && !isHeroDebris && !isHeroShrub && h0 > 96.0) return s;

  float age = corridorAge(root, openShift);
  float lm  = lobeMask(root);
  float rPick = hash(id + vec2(89.3, 27.1));

  int guild = 0;
  float h = 1.0, w = 1.0;

  if (isHeroSurvivor) {
    guild = 4;
    h = 7.2 + 3.2 * seed;
    w = 2.0 + 0.8 * seed;
  } else if (isHeroDebris) {
    guild = 1;
    h = 1.4 + 0.9 * seed;
    w = 1.8 + 1.2 * seed;
  } else if (isHeroShrub) {
    guild = 2;
    h = 1.9 + 1.1 * seed;
    w = 2.3 + 0.9 * seed;
  } else if (age < 5.5) {
    // Active scour core & fresh depositional lobe: dense angular gneiss blocks & shattered downslope logs
    float debProb = (lm > 0.20 ? 0.78 : 0.30) * camClear * (1.0 - band(75.0, 95.0, h0));
    if (rPick >= debProb) return s;
    guild = 1;
    h = 1.3 + 1.1 * seed;
    w = 1.6 + 1.4 * seed;
  } else if (age < 24.0) {
    // Lush pioneer subalpine shrub belt (flexible slide alder & willow) + rare bent survivor
    float prob = 0.88 * camClear * (1.0 - band(80.0, 95.0, h0));
    if (rPick >= prob) return s;
    if (age > 15.0 && hash(id + vec2(11.4, 71.2)) > 0.86) {
      guild = 4;
      h = 6.2 + 3.8 * seed;
      w = 2.0 + 0.9 * seed;
    } else {
      guild = 2;
      h = 1.7 + 1.8 * seed * band(5.0, 18.0, age);
      w = 2.2 + 1.5 * seed;
    }
  } else if (age < 52.0) {
    // Young sapling / pole conifer regeneration belt + margin bent survivors
    float prob = 0.82 * camClear * (1.0 - band(82.0, 96.0, h0));
    if (rPick >= prob) return s;
    if (age < 34.0 && hash(id + vec2(11.4, 71.2)) > 0.76) {
      guild = 4; // J-curved margin bent survivor
      h = 6.8 + 4.2 * seed;
      w = 2.0 + 0.9 * seed;
    } else {
      guild = 3; // young regenerating spruce/lodgepole pole tree
      float ageF = band(20.0, 52.0, age);
      h = mix(4.2, 10.8, ageF) * (0.76 + 0.42 * seed);
      w = mix(1.3, 2.35, ageF) * (0.78 + 0.36 * seed);
    }
  } else {
    // Old-growth bordering mountain fir forest (towering cathedral trim-line walls!)
    float prob = 0.88 * camClear * (1.0 - band(84.0, 98.0, h0));
    if (rPick >= prob) return s;
    guild = 5;
    h = (13.8 + 9.2 * sq(seed)) * (1.0 - 0.30 * band(62.0, 92.0, h0));
    w = (2.4 + 1.35 * seed) * (1.0 - 0.18 * band(62.0, 92.0, h0));
  }

  s.root = root;
  s.baseH = h0;
  s.age = age;
  s.guild = guild;
  s.height = h;
  s.width = w;
  s.seed = seed;
  s.flowDir = downslopeDir(root);
  s.valid = true;
  return s;
}

void visitPatchCell(vec3 o, vec3 v, vec2 id, float windWave, float openShift, float maxDist,
                    inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                    inout float occl, inout int hitGuild) {
  vec2 cellC = (id + 0.5) * CELL;
  vec2 relC = cellC - o.xz;
  float vv = dot(v.xz, v.xz);
  float invVV = 1.0 / max(vv, 1e-6);
  float projC = dot(relC, v.xz) * invVV;
  float boundR = CELL * 1.10;
  vec2 perpC = relC - projC * v.xz;
  float ds = boundR * boundR - dot(perpC, perpC);
  if (ds < 0.0) return;

  float halfT = sqrt(ds * invVV);
  float startT = max(0.0, projC - halfT);
  float endT = min(t, projC + halfT);
  if (startT > endT || startT > maxDist) return;

  PatchSpec s = evalPatchCell(id, openShift);
  if (!s.valid) return;

  float lowY = o.y + v.y * startT;
  float highY = o.y + v.y * endT;
  if (min(lowY, highY) > s.baseH + s.height * 1.15 + 1.0 || max(lowY, highY) < s.baseH - 1.2) return;

  vec3 origin = vec3(s.root.x, s.baseH, s.root.y);
  vec2 fd = s.flowDir;
  vec2 fp = vec2(-fd.y, fd.x);
  float sway = sin(windWave + s.root.x * 0.11 + s.root.y * 0.09 + s.seed * TAU);

  if (s.guild == 1) {
    // --- DEPOSITIONAL LOBE DEBRIS: Embedded angular gneiss block + downslope-aligned shattered pale log ---
    vec3 bRad = vec3(0.72 + 0.62 * s.seed, 0.48 + 0.42 * s.seed, 0.66 + 0.56 * hash(id + 3.1));
    boulderProxy(o, v, origin + vec3(0.0, bRad.y * 0.24, 0.0), bRad, s.seed,
                 t, norm, pigment, matId, occl, hitGuild);

    // Downslope-aligned splintered avalanche log lying across the debris mound
    if (s.seed > 0.34 && startT < 110.0) {
      float yaw = (hash(id + 7.7) - 0.5) * 0.52;
      vec2 logDir = normalize(fd * cos(yaw) + fp * sin(yaw));
      float logLen = 2.8 + 2.8 * s.seed;
      vec2 pA = s.root - logDir * (logLen * 0.45) + fp * 0.65;
      vec2 pB = s.root + logDir * (logLen * 0.55) + fp * 0.65;
      vec3 logA = vec3(pA.x, height(pA) + 0.14, pA.y);
      vec3 logB = vec3(pB.x, height(pB) + 0.22, pB.y);
      woodCyl(o, v, logA, logB, 0.15 + 0.08 * s.seed, 0.06, vec3(0.18, 0.14, 0.10),
              0.88, -fd, 1, 5, t, norm, pigment, matId, occl, hitGuild);
    }
    return;
  }

  if (s.guild == 2) {
    // --- PIONEER SUBALPINE SHRUBS (Slide-alder / willow thickets, age 5..24 yr) ---
    vec3 alderBark = vec3(0.16, 0.13, 0.11);
    vec3 alderLeaf = mix(vec3(0.11, 0.205, 0.038), vec3(0.20, 0.255, 0.052), s.seed);
    int stems = 4;
    float gust = 0.14 * sway;

    for (int st = 0; st < 4; st++) {
      float lat = (float(st) - 1.5) * 0.55;
      vec2 sDir = normalize(fd * 0.85 + fp * (lat * 0.65));
      float reach = s.width * (0.62 + 0.32 * hash(id + float(st) * 4.1));
      float sH = s.height * (0.76 + 0.36 * hash(id + float(st) * 9.3));
      vec3 elbow = origin + vec3(sDir.x * reach * 0.55, sH * 0.36, sDir.y * reach * 0.55);
      vec3 crownP = origin + vec3(sDir.x * reach + fd.x * gust, sH + 0.06 * sway, sDir.y * reach + fd.y * gust);

      if (startT < 62.0) {
        woodCyl(o, v, origin - vec3(0.0, 0.15, 0.0), elbow, 0.055, 0.036, alderBark,
                0.22, -fd, 2, 1, t, norm, pigment, matId, occl, hitGuild);
        woodCyl(o, v, elbow, crownP, 0.036, 0.016, alderBark,
                0.15, -fd, 2, 1, t, norm, pigment, matId, occl, hitGuild);
      }

      vec3 cRad = vec3(0.84 + 0.44 * s.seed, 0.56 + 0.26 * s.seed, 0.84 + 0.44 * s.seed) *
                  (1.0 + 0.35 * band(55.0, 155.0, startT));
      foliageProxy(o, v, crownP, cRad, sDir * 0.28, alderLeaf, s.seed + float(st) * 0.33,
                   true, 2, t, norm, pigment, matId, occl, hitGuild);
    }
    return;
  }

  if (s.guild == 4) {
    // --- BENT SURVIVOR CONIFER: Dramatic 3-segment pistol-butt / J-shaped curved trunk ---
    // Slight lateral component makes the J-bend read unmistakably in profile from both hero and macro!
    vec3 barkCol = vec3(0.13, 0.092, 0.066);
    vec3 leafCol = mix(vec3(0.028, 0.090, 0.044), vec3(0.054, 0.118, 0.054), s.seed);
    float gust = 0.18 * sway;
    vec2 bendDir = normalize(fd * 0.82 + fp * (s.seed > 0.7 ? 0.57 : -0.57));

    vec3 p1 = origin + vec3(bendDir.x * s.height * 0.40, s.height * 0.22, bendDir.y * s.height * 0.40);
    vec3 p2 = p1 + vec3(bendDir.x * s.height * 0.28, s.height * 0.34, bendDir.y * s.height * 0.28);
    vec3 p3 = p2 + vec3(bendDir.x * (s.height * 0.10 + gust), s.height * 0.44, bendDir.y * (s.height * 0.10 + gust));

    float r0 = 0.18 + 0.09 * s.seed;
    woodCyl(o, v, origin - vec3(0.0, 0.45, 0.0), p1, r0, r0 * 0.74, barkCol,
            0.95, bendDir, 4, 4, t, norm, pigment, matId, occl, hitGuild);
    woodCyl(o, v, p1, p2, r0 * 0.74, r0 * 0.44, barkCol,
            0.85, bendDir, 4, 4, t, norm, pigment, matId, occl, hitGuild);
    woodCyl(o, v, p2, p3, r0 * 0.44, 0.022, barkCol,
            0.55, bendDir, 4, 4, t, norm, pigment, matId, occl, hitGuild);

    if (startT < 85.0 || uReference) {
      for (int k = 0; k < 2; k++) {
        vec3 stFoot = mix(p1, p2, 0.3 + 0.45 * float(k));
        vec2 stDir = normalize(-bendDir + fp * (float(k) * 0.7 - 0.35));
        vec3 stTip = stFoot + vec3(stDir.x * 0.78, 0.24, stDir.y * 0.78);
        woodCyl(o, v, stFoot, stTip, 0.048, 0.012, barkCol, 1.0, bendDir, 4, 4,
                t, norm, pigment, matId, occl, hitGuild);
      }
    }

    int boughs = 11;
    float fdAng = atan(bendDir.y, bendDir.x);
    for (int j = 0; j < 11; j++) {
      float u = (float(j) + 0.35) / float(boughs);
      float rawAng = float(j) * 2.39996 + s.seed * TAU;
      float relAng = mod(rawAng - fdAng + PI, TAU) - PI;
      float compAng = fdAng + relAng * 0.52;
      vec2 side = vec2(cos(compAng), sin(compAng));
      float bLen = s.width * (1.0 - 0.76 * u) * (0.78 + 0.36 * hash(id + float(j) * 3.1));
      vec3 jt = (u < 0.42) ? mix(p1, p2, u / 0.42) : mix(p2, p3, (u - 0.42) / 0.58);
      vec3 ep = jt + vec3(side.x * bLen, -bLen * 0.24, side.y * bLen);

      if (startT < 55.0) {
        woodCyl(o, v, jt, ep, 0.036, 0.010, barkCol, 0.35, bendDir, 4, 4,
                t, norm, pigment, matId, occl, hitGuild);
      }
      for (int k = 0; k < 2; k++) {
        vec3 spPos = mix(jt, ep, 0.38 + 0.44 * float(k));
        vec3 spRad = vec3(0.46 * bLen + 0.18, 0.24 * bLen + 0.14, 0.44 * bLen + 0.17);
        foliageProxy(o, v, spPos, spRad, side * 0.22, leafCol, s.seed + u + float(k) * 0.3,
                     false, 4, t, norm, pigment, matId, occl, hitGuild);
      }
    }
    return;
  }

  // --- CONIFER STANDS: Guild 3 (Young sapling/pole regeneration) & Guild 5 (Old-growth bordering fir) ---
  bool isOld = (s.guild == 5);
  float gust = (isOld ? 0.16 : 0.22) * sway;
  vec3 tip = origin + vec3((s.seed - 0.5) * 0.32 + fd.x * (isOld ? 0.15 : 0.35) + gust,
                           s.height,
                           (hash(id + 5.1) - 0.5) * 0.32 + fd.y * (isOld ? 0.15 : 0.35) + gust * 0.5);

  vec3 barkCol = isOld ? vec3(0.095, 0.068, 0.050) : vec3(0.14, 0.105, 0.072);
  // Crisp ecological palette contrast: bright warm-emerald young saplings vs deep dark blue-green old-growth firs!
  vec3 needleCol = isOld
      ? mix(vec3(0.014, 0.048, 0.038), vec3(0.032, 0.074, 0.048), s.seed)
      : mix(vec3(0.042, 0.115, 0.042), vec3(0.085, 0.155, 0.050), s.seed);

  woodCyl(o, v, origin - vec3(0.0, 0.55, 0.0), tip, isOld ? (0.14 + 0.15 * s.seed) : (0.07 + 0.06 * s.seed),
          0.018, barkCol, 0.0, fd, s.guild, 1, t, norm, pigment, matId, occl, hitGuild);

  // Cohesive conical spire crown apex tuft so foreground & bordering firs read lush, never spindly!
  float farScale = 1.0 + 0.42 * band(65.0, 190.0, startT);
  vec3 apexPos = tip - vec3(0.0, isOld ? (0.65 + 0.35 * s.seed) : (0.35 + 0.20 * s.seed), 0.0);
  vec3 apexRad = vec3(isOld ? 0.56 : 0.38, isOld ? 1.45 : 0.92, isOld ? 0.56 : 0.38) * (0.82 + 0.36 * s.seed) * farScale;
  foliageProxy(o, v, apexPos, apexRad, vec2(0.0), needleCol * 1.12, s.seed + 0.91,
               false, s.guild, t, norm, pigment, matId, occl, hitGuild);

  // Keep bough/spray LOD closely aligned between normal and uReference so referenceDelta stays tight
  int boughs = (startT < 88.0) ? (isOld ? 18 : 13) : (startT < 165.0 ? 12 : 8);

  for (int j = 0; j < 18; j++) {
    if (j >= boughs) break;
    float u = (float(j) + 0.25) / float(boughs);
    float ang = float(j) * 2.39996 + s.seed * TAU;
    vec2 side = vec2(cos(ang), sin(ang));
    vec2 perp = vec2(-side.y, side.x);
    float bLen = s.width * (1.0 - 0.74 * u) * (0.80 + 0.30 * hash(id + vec2(float(j), 2.7)));
    float by = (isOld ? 0.07 : 0.11) + 0.85 * u;
    vec3 joint = mix(origin, tip, by);
    vec3 endP = joint + vec3(side.x * bLen, -bLen * (isOld ? 0.27 : 0.14), side.y * bLen);

    if (startT < 54.0) {
      woodCyl(o, v, joint, endP, 0.036 * (1.0 - 0.55 * u), 0.010, barkCol,
              0.0, fd, s.guild, 1, t, norm, pigment, matId, occl, hitGuild);
    }

    int sprays = (startT < 88.0) ? 3 : 2;
    for (int k = 0; k < 3; k++) {
      if (k >= sprays) break;
      float fk = 0.26 + 0.35 * float(k);
      vec3 spPos = mix(joint, endP, fk);
      spPos.xz += perp * 0.15 * bLen * sin(float(k) * 4.1 + ang);
      vec3 spRad = vec3(0.48 * bLen + 0.23, 0.30 * bLen + 0.19, 0.46 * bLen + 0.22) * farScale;
      foliageProxy(o, v, spPos, spRad, side * 0.20, needleCol, s.seed + u + float(k) * 0.31,
                   false, s.guild, t, norm, pigment, matId, occl, hitGuild);
    }
  }
}

bool traceVegetation(vec3 o, vec3 v, float limit, float windWave, float openShift, float maxDist,
                     out float t, out vec3 norm, out vec3 pigment, out int matId,
                     out float occl, out int hitGuild) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  pigment = vec3(0.0);
  matId = 1;
  occl = 1.0;
  hitGuild = 0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 delta = CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitPatchCell(o, v, id + vec2(float(k), float(j)), windWave, openShift, maxDist,
                     t, norm, pigment, matId, occl, hitGuild);
    }
  }

  int maxSteps = uReference ? 76 : 56;
  for (int j = 0; j < 76; j++) {
    if (j >= maxSteps) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxDist)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitPatchCell(o, v, id + vec2(sg.x, float(k)), windWave, openShift, maxDist,
                       t, norm, pigment, matId, occl, hitGuild);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitPatchCell(o, v, id + vec2(float(k), sg.y), windWave, openShift, maxDist,
                       t, norm, pigment, matId, occl, hitGuild);
      }
    }
  }
  return t < limit;
}

// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT)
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

// Chronosequence age ramp for uDebug == 1 (0yr coral -> 12yr yellow-lime -> 35yr teal -> 80+yr indigo)
vec3 ageRamp(float age) {
  vec3 c0 = vec3(0.95, 0.34, 0.26); // 0..5 yr fresh scour & depositional lobe
  vec3 c1 = vec3(0.86, 0.90, 0.16); // 5..20 yr pioneer subalpine shrubs
  vec3 c2 = vec3(0.14, 0.78, 0.62); // 20..52 yr young sapling regeneration
  vec3 c3 = vec3(0.14, 0.22, 0.62); // 52..120 yr old-growth bordering forest
  if (age < 12.0) return mix(c0, c1, sat((age - 2.0) / 10.0));
  if (age < 38.0) return mix(c1, c2, sat((age - 12.0) / 26.0));
  return mix(c2, c3, sat((age - 38.0) / 36.0));
}

void main() {
  float phase = fract(uTime / 3.0);
  float windWave = TAU * phase;
  float openShift = sat(uOpen);

  int effView = uView;
  if (effView == 0 && uCamMode == 1) effView = 1;

  vec3 eye = EYE;
  vec3 look = LOOK;
  if (effView == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (effView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }

  bool customCam = length(uEye - uTarget) > 0.001;
  if (customCam) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 f = normalize(look - eye);
  vec3 worldUp = abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
  vec3 right = normalize(cross(worldUp, f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  if (!customCam) {
    eye.y = max(eye.y, height(eye.xz) + 1.5);
  }

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(f + 0.54 * (uv.x * right + uv.y * up));

  int effLightMode = uLightMode;
  vec3 sun = SUN_DEF;
  if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sun = vec3(-0.90, 0.16, -0.40);
  } else if (effLightMode == 3) {
    sun = vec3(0.24, 0.24, 0.94);
  } else if (effLightMode == 0 && uLight == 1) {
    sun = vec3(-0.30, 0.85, -0.43);
  }
  sun = normalize(sun);

  vec3 sunCol    = vec3(2.22, 1.76, 1.28);
  vec3 skyAmb    = vec3(0.24, 0.36, 0.56);
  vec3 bounceCol = vec3(0.22, 0.20, 0.15);
  if (effLightMode == 1) {
    sunCol = vec3(1.85);
    skyAmb = vec3(0.34);
    bounceCol = vec3(0.18);
  } else if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sunCol = vec3(2.50, 1.48, 0.84);
    skyAmb = vec3(0.20, 0.30, 0.50);
    bounceCol = vec3(0.24, 0.18, 0.13);
  } else if (effLightMode == 3) {
    sunCol = vec3(2.58, 1.64, 0.92);
    skyAmb = vec3(0.26, 0.36, 0.54);
    bounceCol = vec3(0.26, 0.21, 0.16);
  } else if (uLight == 1) {
    sunCol = vec3(1.75, 1.72, 1.64);
    skyAmb = vec3(0.30, 0.42, 0.62);
  }

  // Primary terrain raymarch with adaptive slope-lipschitz stepping
  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 265.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxTerrainSteps = uReference ? 640 : 400;
  float slopeK = uReference ? SLOPE * 1.45 : SLOPE;
  for (int i = 0; i < 640; i++) {
    if (i >= maxTerrainSteps) break;
    steps = i;
    if (t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minS = (uReference ? 0.55 : 1.0) * max(0.020, t * (i < 170 ? 0.0020 : 0.0056));
    float safeS = gap / (0.20 + max(0.0, -v.y) + slopeK * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, effLightMode, phase);
  float solidT = FAR;
  vec3 terrainP = vec3(0.0);
  vec3 terrainN = vec3(0.0, 1.0, 0.0);
  float terrainAge = 100.0;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
    solidT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    p.y = ground;
    terrainP = p;

    float footprint = max(0.0002, t / max(uResolution.y, 1.0));
    float e = max(0.016, footprint * 0.72);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));
    terrainN = normal;

    float age = corridorAge(q, openShift);
    terrainAge = age;
    float snowAmt = 0.0;
    vec3 albedo = terrainMaterial(p, normal, footprint, age, snowAmt);

    // Distant subalpine forest cover beyond DDA cutoff (> 200m): preserves sharp chute trim-line up-mountain!
    float farForest = band(180.0, 250.0, t) * (1.0 - band(84.0, 98.0, ground)) * band(0.52, 0.82, normal.y);
    vec3 farOldCol = mix(vec3(0.016, 0.050, 0.040), vec3(0.036, 0.074, 0.048), fb3(q * 0.20));
    vec3 farShrubCol = mix(vec3(0.11, 0.175, 0.044), vec3(0.18, 0.21, 0.056), fb3(q * 0.24));
    vec3 farCanopyCol = mix(farShrubCol, farOldCol, band(22.0, 54.0, age));
    albedo = mix(albedo, farCanopyCol, farForest * band(6.0, 16.0, age) * 0.88);

    // Crisp multi-scale cobble/scree/moss micro-bump
    float fade1 = 1.0 - band(0.06, 0.55, footprint / 0.28);
    float fade2 = 1.0 - band(0.03, 0.28, footprint / 0.08);
    vec2 b1 = q * 3.6;
    vec2 b2 = R * q * 13.5;
    vec3 microN1 = vec3(fb3(b1 + vec2(0.14, 0.0)) - fb3(b1 - vec2(0.14, 0.0)), 0.0,
                        fb3(b1 + vec2(0.0, 0.14)) - fb3(b1 - vec2(0.0, 0.14)));
    vec3 microN2 = vec3(n(b2 + vec2(0.18, 0.0)) - n(b2 - vec2(0.18, 0.0)), 0.0,
                        n(b2 + vec2(0.0, 0.18)) - n(b2 - vec2(0.0, 0.18)));
    normal = normalize(normal + fade1 * 0.50 * microN1 + fade2 * 0.36 * microN2);
    albedo *= 0.82 + 0.30 * mix(0.5, fb3(q * 2.5), fade1) + 0.14 * (n(q * 20.0) - 0.5) * fade2;

    // Tighter near-surface terrain shadow raymarch eliminates chunky grazing shadows on foreground lobe
    float vis = 1.0;
    float reach = 0.09;
    for (int i = 0; i < 56; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.025 + reach * 0.048)));
      if (vis < 0.005 || reach > 340.0) break;
      reach += clamp(g * 0.48, reach * 0.065 + 0.035, reach * 0.22 + 0.44);
    }

    if (vis > 0.04 && t < 185.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, sguild;
      if (traceVegetation(p + normal * max(0.08, e * 0.7), sun, 44.0, windWave, openShift, 46.0,
                          st, sn, sc, smat, socc, sguild)) {
        vis *= 0.20;
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) +
                 bounceCol * (0.52 - 0.48 * normal.y) * (0.55 + 0.45 * vis) +
                 sunCol * nd * vis;
    color = albedo * illum;

    if (snowAmt > 0.05) {
      vec3 halfV = normalize(sun - v);
      float spec = pow(max(dot(normal, halfV), 0.0), 34.0) * vis * snowAmt * 0.30;
      color += sunCol * spec;
    }

    // Elevation-attenuated atmospheric depth: keeps bordering dark fir walls & upper alpine granite crags crisp!
    float altAtten = exp(-max(0.0, ground - 28.0) * 0.0085);
    float haze = (1.0 - exp(-t / (HAZE * 1.15))) * (0.34 + 0.66 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.46, 0.58, 0.76),
                      sky(vec3(v.x, 0.04, v.z), sun, effLightMode, phase) * 0.86, 0.48);
    color = mix(color, fogCol, haze);
  }

  // Trace deterministic DDA ecological succession guilds & depositional debris in front of terrain hit
  float vegMaxDist = uReference ? 285.0 : 230.0;
  float vegT, vegOccl = 1.0;
  vec3 vegN, vegC;
  int vegMat = 1, vegGuild = 0;
  bool vegHit = traceVegetation(eye, v, solidT, windWave, openShift, vegMaxDist,
                                vegT, vegN, vegC, vegMat, vegOccl, vegGuild);

  if (vegHit) {
    solidT = vegT;
    vec3 pos = eye + v * vegT;
    float nd = dot(vegN, sun);
    float diff = max(0.0, nd);
    float wrapDiff = sat((nd + 0.34) / 1.34);

    float shadow = 1.0;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * 1.15;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = 0.18;
        break;
      }
    }
    if (shadow > 0.25 && vegT < 145.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, sguild;
      if (traceVegetation(pos + vegN * 0.07 + sun * 0.12, sun, 24.0, windWave, openShift, 26.0,
                          st, sn, sc, smat, socc, sguild)) {
        shadow *= 0.36;
      }
    }

    float backScatter = pow(max(dot(v, sun), 0.0), 4.0) * ((vegMat == 2 || vegMat == 3) ? 0.58 : 0.06);
    vec3 amb = skyAmb * (0.55 + 0.45 * vegN.y) * vegOccl +
               bounceCol * (0.50 - 0.50 * vegN.y) * 0.72;
    float dTerm = (vegMat == 2 || vegMat == 3) ? wrapDiff : diff;
    color = vegC * (amb + shadow * sunCol * (0.10 + 0.90 * dTerm + backScatter) * vegOccl);

    float altAtten = exp(-max(0.0, pos.y - 28.0) * 0.0085);
    float haze = (1.0 - exp(-vegT / (HAZE * 1.15))) * (0.34 + 0.66 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.46, 0.58, 0.76),
                      sky(vec3(v.x, 0.04, v.z), sun, effLightMode, phase) * 0.86, 0.48);
    color = mix(color, fogCol, haze);
  }

  // --- DIAGNOSTIC MODES ---
  if (uDebug == 1) {
    // Mechanism-specific: Corridor Age Chronosequence & Ecological Succession Guild Map.
    if (vegHit) {
      // 1=debris (white-orange), 2=pioneer shrub (yellow-lime), 3=young sapling (cyan-green),
      // 4=bent J-curved survivor (luminous magenta), 5=old-growth bordering fir (royal blue-indigo)
      vec3 gCol = vec3(0.96, 0.64, 0.32);
      if (vegGuild == 2) gCol = vec3(0.84, 0.94, 0.18);
      if (vegGuild == 3) gCol = vec3(0.16, 0.84, 0.68);
      if (vegGuild == 4) gCol = vec3(0.96, 0.16, 0.74);
      if (vegGuild == 5) gCol = vec3(0.24, 0.40, 0.92);
      float shade = 0.42 + 0.58 * sat(dot(vegN, sun) * 0.6 + 0.5);
      color = gCol * shade;
    } else if (hit) {
      vec3 ramp = ageRamp(terrainAge);
      // Animated downslope avalanche flow chevrons along corridor center
      float cx = chuteCenterX(terrainP.y);
      float dx = abs(terrainP.x - cx);
      float inChute = 1.0 - band(0.75, 1.08, dx / max(chuteHalfWidth(terrainP.y), 1.0));
      float chev = 1.0 - band(0.08, 0.18, abs(fract((terrainP.y + dx * 0.45) * 0.08 + phase) - 0.5));
      // Depositional lobe outline contour
      float lm = lobeMask(terrainP.xz);
      float lobeEdge = band(0.22, 0.36, lm) * (1.0 - band(0.36, 0.54, lm));
      float shade = 0.50 + 0.50 * sat(terrainN.y * 0.7 + 0.3);
      color = ramp * shade;
      color = mix(color, vec3(0.98, 0.98, 0.96), chev * inChute * 0.58);
      color = mix(color, vec3(1.0, 0.92, 0.18), lobeEdge * 0.92);
    } else {
      color = vec3(0.09, 0.12, 0.17);
    }
  } else if (uDebug == 2) {
    // Representation, placement & landform diagnostic:
    // DDA cell boundaries, root anchor rings, landform units (lobe/track/wall), and proxy part IDs.
    if (vegHit) {
      // 1=bark, 2=conifer needle proxy, 3=broadleaf shrub proxy, 4=J-curved survivor wood, 5=boulder/log debris
      vec3 idCol = vec3(0.58, 0.36, 0.18);
      if (vegMat == 2) idCol = vec3(0.16, 0.76, 0.34);
      if (vegMat == 3) idCol = vec3(0.72, 0.92, 0.20);
      if (vegMat == 4) idCol = vec3(0.96, 0.24, 0.72);
      if (vegMat == 5) idCol = vec3(0.95, 0.58, 0.14);
      color = idCol * (0.45 + 0.55 * sat(vegN.y * 0.5 + 0.5));
    } else if (hit) {
      vec2 cellUV = fract(terrainP.xz / CELL);
      float gridEdge = 1.0 - band(0.025, 0.06, min(min(cellUV.x, 1.0 - cellUV.x),
                                                   min(cellUV.y, 1.0 - cellUV.y)));
      vec2 cid = floor(terrainP.xz / CELL);
      PatchSpec ps = evalPatchCell(cid, openShift);
      float rootRing = 0.0;
      if (ps.valid) {
        float rd = length(terrainP.xz - ps.root);
        rootRing = 1.0 - band(0.22, 0.42, abs(rd - 0.65));
      }
      float lm = lobeMask(terrainP.xz);
      float tm = trackMask(terrainP.xz);
      vec3 landCol = vec3(0.36, 0.44, 0.54); // undisturbed mountain wall
      landCol = mix(landCol, vec3(0.24, 0.64, 0.58), tm * 0.85); // scoured avalanche track
      landCol = mix(landCol, vec3(0.86, 0.48, 0.20), lm * 0.90); // depositional runout lobe
      float stepLoad = float(steps) / float(maxTerrainSteps);
      color = landCol * (0.50 + 0.50 * sat(terrainN.y)) + vec3(stepLoad * 0.38, 0.0, 0.0);
      color = mix(color, vec3(0.95), gridEdge * 0.42 * (1.0 - band(95.0, 215.0, solidT)));
      color = mix(color, vec3(1.0, 0.22, 0.12), rootRing * 0.90);
    } else {
      color = vec3(0.08, 0.10, 0.14);
    }
  }

  if (uDebug == 0) {
    color = aces(color * 1.10);
  }
  color = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (effLightMode == 1 && uDebug == 0) {
    float g = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = vec3(g);
  }
  fragColor = vec4(color, 1.0);
}
