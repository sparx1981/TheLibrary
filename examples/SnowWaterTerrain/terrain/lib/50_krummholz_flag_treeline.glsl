#version 300 es
// Credits: Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Topographic wind-exposure treeline krummholz, flag-crown procedural proxy instancing,
// and spindrift atmospheric scattering derived originally for this study.
precision highp float;
precision highp int;

// Wind-pruned krummholz along a high alpine mountain saddle.
// Exposure-aligned flag crowns, stripped silvered windward snags, and prostrate layering mats
// transition continuously with elevation, convexity, and leeward aspect into tall sheltered spruce.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // seamless 3.0s loop (hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = crisp afternoon alpine breeze; > 0.5 = gale gust & denser spindrift
uniform int uView;        // 0 = hero saddle view, 1 = close flag-tree & prostrate mat, 2 = reverse from spruce basin
uniform int uCamMode;     // 0 = hero framing, 1 = macro close-up (aliases uView == 1 when uView == 0)
uniform int uLightMode;   // 0 = hero cross-light, 1 = strict grayscale (R==G==B), 2 = grazing, 3 = backlit
uniform int uLight;       // 0 = default sun, 1 = high alpine midday, 2 = grazing
uniform int uDebug;       // 0 = beauty, 1 = wind-exposure & phenotype map, 2 = DDA placement/landform/proxy IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary terrain traversal & higher proxy LOD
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
// Broad-crested C2 alpine massif multifractal (geologically plausible ridges, never skinny sawtooth tips)
float alpineMassif(vec2 p) {
  float acc = 0.0;
  float amp = 0.56;
  float w = 1.0;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    float s = 2.0 * n(q) - 1.0;
    // Softened C2 ridge crest avoids artificial pinched knife-spikes while preserving real cirque walls
    float v = 1.0 - sqrt(s * s + 0.032);
    v = v * (0.45 + 0.55 * v) * w;
    w = sat(0.45 + v * 1.15);
    acc += v * amp;
    q = R * q * 2.04 + vec2(11.3, -7.7);
    amp *= 0.46;
  }
  return acc;
}

// Prevailing west-southwest katabatic gale sweeping across the saddle from left to right.
const vec2 WIND_DIR  = vec2(0.9285, 0.3714);
const vec2 WIND_PERP = vec2(-0.3714, 0.9285);

const float UNIT = 5.0;
const float FAR = 920.0;
const float SLOPE = 4.2;
const float HAZE = 720.0;
const float CELL = 5.8;

// Camera presets (EYE/LOOK Y are offsets above terrain height when uEye==uTarget)
// Hero frames the full wind-exposure treeline gradient: foreground lichen-crusted granite &
// prostrate krummholz mats -> iconic wind-pruned flag trees with tattered downwind banners on the
// saddle lip -> continuous descent into taller upright sheltered Engelmann spruce on the right flank ->
// crisp high-contrast glaciated alpine peaks behind.
const vec3 EYE     = vec3(-16.0, 6.2, -29.5);
const vec3 LOOK    = vec3(20.5, 0.2, 35.0);
const vec3 CLOSE   = vec3(-11.5, 2.7, -4.5);
const vec3 CLOOK   = vec3(-0.6, 2.1, 11.5);
const vec3 REVERSE = vec3(46.0, 16.5, 58.0);
const vec3 RLOOK   = vec3(-12.0, 5.2, 4.0);
// Crisp late-afternoon alpine cross-light raking from front-right across the granite & flag crowns
const vec3 SUN_DEF = vec3(0.72, 0.35, -0.60);

// Domain-warped fractured alpine granite ledges, tabular exfoliation slabs & bedded bedrock ribs
float graniteLedges(vec2 p) {
  vec2 w = vec2(fb3(p * 0.14 + vec2(3.1, -1.7)), fb3(p * 0.14 + vec2(-5.4, 2.9))) - 0.5;
  vec2 q = p + 2.6 * w;
  float joint1 = ridge(q * vec2(0.14, 0.26) + vec2(1.7, 4.2));
  float joint2 = ridge(R * q * vec2(0.30, 0.18) - vec2(2.3, 0.9));
  // Terraced tabular granite slabs (flat upper faces, crisp frost-split edges, never cones!)
  float rawBench = fb3(q * vec2(0.22, 0.34) + vec2(5.1, -2.3));
  float tabular = band(0.46, 0.62, rawBench) * (0.65 + 0.35 * ridge(q * 0.72 + vec2(1.4, 3.1)));
  return 0.38 * joint1 + 0.24 * joint2 + 0.38 * tabular;
}

// Clustered low tabular granite outcrop mask (natural flat-topped alpine bedrock benches)
float graniteOutcropMask(vec2 p) {
  vec2 w = vec2(fb3(p * 0.15 + vec2(1.2, -3.4)), fb3(p * 0.15 + vec2(-2.8, 2.1))) - 0.5;
  vec2 q = p + 2.2 * w;
  float cluster = band(0.44, 0.72, fb3(q * 0.085 + vec2(4.1, -1.7)));
  float slab = band(0.48, 0.66, fb3(q * vec2(0.28, 0.42) + vec2(2.3, 6.1)));
  return cluster * slab;
}

// Alpine mountain saddle (col) with windward rocky crest on left, curved col across center,
// sheltered leeward basin dropping steadily to the right, and a broad connected glaciated massif behind
// with subordinate buttress spurs, intervening cirque drainages, and sweeping saddles (zero narrow spikes!).
float height(vec2 p) {
  float crestZ = 10.0 + 11.0 * sin(p.x * 0.024) - 0.10 * p.x;
  float dz = p.y - crestZ;

  float colArch = 20.5 * exp(-sq(dz / 58.0));
  float leftCrag = 32.0 * band(-14.0, -72.0, p.x) * (0.58 + 0.42 * exp(-sq((dz - 8.0) / 76.0)));
  float leeBasin = -18.0 * band(3.0, 48.0, p.x) * (1.0 - 0.62 * band(85.0, 175.0, p.y));
  float farRightFlank = 22.0 * band(95.0, 215.0, p.x) * band(15.0, 120.0, p.y);

  // Broad intervening glacial trough valley separating our foreground saddle from the distant massif
  float trough = -13.0 * exp(-sq((p.y - 122.0) / 56.0)) * band(-90.0, 60.0, p.x);

  // Broad connected distant alpine granite massif (z > 165m):
  // Continuous undulating divide ridge with broad shoulders, wide high col (x ~ -15..+35),
  // subordinate descending buttress ridges, and carved U-shaped cirque drainages — realistic ~30-40 deg flanks!
  vec2 mp = p + 28.0 * (vec2(fb3(p * 0.0045 + vec2(1.9, -2.4)),
                             fb3(p * 0.0045 + vec2(-3.1, 1.7))) - 0.5);
  float divideZ = 355.0 + 48.0 * sin(mp.x * 0.0085 + 0.6) - 0.14 * mp.x;
  float distDivide = (mp.y - divideZ) / 145.0;
  float rangeEnvelope = band(155.0, 320.0, mp.y) * exp(-0.42 * sq(max(0.0, distDivide - 0.35)));
  // Connected summit shoulders along the main divide (wide horizontal scale ~180-240m, never narrow cones!)
  float westShoulder = 42.0 * exp(-sq((mp.x + 110.0) / 175.0) - sq((mp.y - 340.0) / 145.0));
  float eastShoulder = 46.0 * exp(-sq((mp.x - 115.0) / 195.0) - sq((mp.y - 395.0) / 155.0));
  float farRange     = 34.0 * band(340.0, 560.0, mp.y) * (0.55 + 0.45 * fb3(mp * 0.0038 + vec2(4.1, 1.3)));
  // Subordinate buttress spurs descending obliquely into the valley trough with intervening cirque drainages
  float spurs = rangeEnvelope * (
      18.0 * sin(mp.x * 0.022 + mp.y * 0.008) * exp(-sq((mp.y - 265.0) / 110.0)) +
      44.0 * alpineMassif(mp * vec2(0.0036, 0.0042) + vec2(2.1, -0.8)) +
      20.0 * ridge(mp * vec2(0.0095, 0.0085) + vec2(-1.4, 3.2)));
  // Gentle U-shaped glacial cirque bowl carved into the central massif saddle
  float cirqueDrain = -16.0 * exp(-sq((mp.x - 12.0) / 72.0) - sq((mp.y - 285.0) / 78.0));
  float massif = rangeEnvelope * 42.0 + westShoulder + eastShoulder + farRange + spurs + cirqueDrain;

  float macroRelief = 4.6 * fb(p * 0.019 + vec2(3.1, -1.7)) +
                      1.8 * alpineMassif(p * vec2(0.030, 0.024) + vec2(1.2, 2.7));
  float rockZone = band(15.0, 27.0, 7.5 + colArch + leftCrag + leeBasin) * (1.0 - band(105.0, 155.0, p.y));
  float ledges = rockZone * (1.85 * graniteLedges(p) + 0.45 * fb(p * 0.55) + 0.52 * graniteOutcropMask(p));

  return 7.5 + colArch + leftCrag + leeBasin + farRightFlank + trough + massif + macroRelief + ledges;
}

// Physical topographic wind-exposure field in [0, 1]:
// Integrates treeline elevation, ridge convexity (TPI), and windward-vs-leeward slope aspect.
float windExposure(vec2 q, out float hOut, out vec2 gradOut) {
  float h0 = height(q);
  hOut = h0;
  float d = 4.0;
  float hxP = height(q + vec2(d, 0.0));
  float hxM = height(q - vec2(d, 0.0));
  float hzP = height(q + vec2(0.0, d));
  float hzM = height(q - vec2(0.0, d));
  gradOut = vec2(hxP - hxM, hzP - hzM) / (2.0 * d);

  float r = 14.0;
  float hAvg = 0.25 * (height(q + vec2(r, 0.0)) + height(q - vec2(r, 0.0)) +
                       height(q + vec2(0.0, r)) + height(q - vec2(0.0, r)));
  float tpi = h0 - hAvg;

  float elevTerm   = band(11.5, 30.5, h0);
  // Slopes rising downwind face into the wind (windward = high exposure; leeward drop = low exposure)
  float aspectWind = dot(gradOut, WIND_DIR);
  float aspectTerm = band(-0.32, 0.22, aspectWind);
  float convexTerm = band(-2.2, 2.2, tpi);
  float microGust  = (fb3(q * 0.042 + vec2(4.1, 1.9)) - 0.5) * 0.12;

  return sat(0.45 * elevTerm + 0.35 * aspectTerm + 0.22 * convexTerm + microGust);
}

struct TreeSpec {
  vec2 root;
  float baseH;
  float expVal;
  float height;
  float width;
  float flagFactor;
  float prostrate;
  float lean;
  float seed;
  vec2 slopeGrad;
  bool valid;
};

TreeSpec evalTreeCell(vec2 id) {
  TreeSpec s;
  s.valid = false;
  vec2 rnd = hash2(id + vec2(17.3, 41.9));
  float seed = hash(id + vec2(73.1, 19.7));
  vec2 root = (id + 0.16 + 0.68 * rnd) * CELL;

  // Keep camera lanes cleanly open (hero, close, reverse) and avoid cropping a tree right next to EYE
  float camClear = band(12.5, 18.5, length(root - EYE.xz)) *
                   band(4.2, 7.5, length(root - CLOSE.xz)) *
                   band(7.5, 13.0, length(root - REVERSE.xz));
  if (camClear < 0.15) return s;

  // Deterministic museum hero placements on the foreground/saddle lip:
  // (-2,-2) & (-2,-1): foreground prostrate krummholz layering mats hugging the wind-scoured granite lip
  // (-1, 1), (0, 2), (1, 1): sculptural wind-pruned flag trees in clean profile along the col
  bool isHeroMat  = (id == vec2(-2.0, -2.0) || id == vec2(-2.0, -1.0));
  bool isHeroFlag = (id == vec2(-1.0, 1.0)  || id == vec2(0.0, 2.0) || id == vec2(1.0, 1.0));
  // Open wind-scoured granite sightline across center-right foreground so the sheltered tall spruce
  // forest down on the right leeward flank reads clearly in continuous transition behind the flag trees!
  if (id == vec2(-1.0, -2.0) || id == vec2(0.0, -2.0) || id == vec2(0.0, -1.0) ||
      id == vec2(1.0, -1.0)  || id == vec2(1.0, -2.0) || id == vec2(2.0, -1.0) ||
      id == vec2(-3.0, -3.0) || id == vec2(-3.0, -2.0)) {
    return s;
  }

  if (id == vec2(-2.0, -2.0)) { root = (id + vec2(0.45, 0.58)) * CELL; seed = 0.80; }
  if (id == vec2(-2.0, -1.0)) { root = (id + vec2(0.42, 0.48)) * CELL; seed = 0.66; }
  if (id == vec2(-1.0,  1.0)) { root = (id + vec2(0.42, 0.55)) * CELL; seed = 0.84; }
  if (id == vec2( 0.0,  2.0)) { root = (id + vec2(0.48, 0.58)) * CELL; seed = 0.62; }
  if (id == vec2( 1.0,  1.0)) { root = (id + vec2(0.54, 0.44)) * CELL; seed = 0.73; }

  float h0;
  vec2 grad;
  float ex = windExposure(root, h0, grad);
  float slopeSteep = length(grad);
  if (!isHeroMat && !isHeroFlag && (h0 > 37.5 || slopeSteep > 0.76)) return s;

  // Dense sheltered spruce stand in low-exposure lee basin; sparser sculptural flags & mats on col
  float prob = mix(0.86, 0.36, band(0.32, 0.84, ex)) *
               (1.0 - band(31.5, 37.5, h0)) *
               (1.0 - band(0.50, 0.74, slopeSteep)) * camClear;
  if (!isHeroMat && !isHeroFlag && hash(id + vec2(91.7, 53.3)) >= prob) return s;

  float flagF = band(0.24, 0.66, ex);
  float prost = band(0.64, 0.84, ex);
  if (isHeroMat) {
    ex = max(ex, 0.82);
    flagF = 0.94;
    prost = 0.90;
  } else if (isHeroFlag) {
    ex = mix(0.50, 0.64, seed);
    flagF = mix(0.76, 0.92, seed);
    prost = 0.08;
  }

  // Continuous morphology spectrum:
  // 11..18.5m tall upright sheltered spruce -> 3.8..7.2m gnarled flag tree -> 0.85..1.8m prostrate mat
  float hSpruce = 11.0 + 7.5 * sq(seed);
  float hFlag   = 3.8 + 3.4 * seed;
  float hMat    = 0.85 + 0.90 * seed;
  float treeH   = mix(mix(hSpruce, hFlag, flagF), hMat, prost);
  float treeW   = mix(mix(2.2 + 1.1 * seed, 2.5 + 1.15 * seed, flagF), 2.4 + 1.25 * seed, prost);

  s.root = root;
  s.baseH = h0;
  s.expVal = ex;
  s.height = treeH;
  s.width = treeW;
  s.flagFactor = flagF;
  s.prostrate = prost;
  s.lean = mix(0.03, 0.38, flagF) + 0.28 * prost;
  s.seed = seed;
  s.slopeGrad = grad;
  s.valid = true;
  return s;
}

// Ground terrain materials: fractured alpine granite with Rhizocarpon map lichen,
// tawny sedge & russet heather fellfield, dark mossy spruce duff, and couloir snowfields.
vec3 terrainMaterial(vec3 p, vec3 N, float px, float ex, out float snowAmt) {
  vec2 q = p.xz;
  float y = p.y;
  float macro = fb(q * 0.055 + vec2(1.4, -2.2));
  float fine  = fb(q * 0.42 + vec2(-3.1, 4.7));
  float scree = fb3(q * 1.45 + vec2(6.3, -2.1));
  float crk   = ridge(q * 0.24 + vec2(2.0, 1.1));
  float ledge = graniteLedges(q);

  // Fractured alpine granite: pale quartz-grey faces, dark joint crevices, warm iron weathering
  vec3 granLight = vec3(0.42, 0.40, 0.37);
  vec3 granDark  = vec3(0.075, 0.082, 0.098);
  float outcrop  = graniteOutcropMask(q);
  vec3 granite   = mix(granDark, granLight, 0.18 + 0.50 * fine + 0.24 * scree + 0.24 * outcrop);
  granite = mix(granite, vec3(0.28, 0.22, 0.15), band(0.48, 0.80, crk) * 0.50);
  // Crisp dark fracture crevices between rock ribs
  granite *= mix(1.0, 0.52, band(0.68, 0.90, ridge(q * 0.55 + vec2(1.3, 3.7))) * (1.0 - outcrop * 0.5));
  // Steep upper cirque cliff faces vs slope-dependent talus/scree aprons fanning at angle of repose (26-38 deg)
  float highCliff = band(42.0, 82.0, y) * (1.0 - band(0.56, 0.80, N.y));
  vec3 darkSlate = mix(vec3(0.055, 0.068, 0.092), vec3(0.19, 0.205, 0.23), fine);
  granite = mix(granite, darkSlate, highCliff * 0.90);
  // Slope-dependent talus/scree apron carpeting moderate lower massif flanks (N.y in [0.72, 0.90], y in [34, 85])
  float screeApron = band(32.0, 56.0, y) * (1.0 - band(74.0, 102.0, y)) *
                     band(0.66, 0.80, N.y) * (1.0 - band(0.88, 0.96, N.y));
  vec3 screeCol = mix(vec3(0.20, 0.20, 0.19), vec3(0.35, 0.34, 0.31), 0.35 + 0.65 * scree);
  granite = mix(granite, screeCol, screeApron * 0.72);

  // Crustose yellow-green Rhizocarpon map lichen colonizing wind-scoured foreground granite slabs
  float lichen = band(0.48, 0.72, fb3(q * 0.72 + vec2(8.1, -3.4)) + 0.18 * outcrop) *
                 band(0.42, 0.84, N.y) * band(0.36, 0.86, ex) * (1.0 - band(38.0, 54.0, y));
  granite = mix(granite, vec3(0.30, 0.34, 0.10), lichen * 0.68);

  // Alpine fellfield sedge / golden-russet crowberry & dark heather cushions across the col
  float tuft = fb3(q * 3.8 + vec2(-2.1, 5.4));
  vec3 sedge   = mix(vec3(0.13, 0.125, 0.052), vec3(0.26, 0.19, 0.075), fine);
  vec3 heather = mix(vec3(0.11, 0.062, 0.038), vec3(0.22, 0.105, 0.052), macro);
  vec3 turf    = mix(sedge, heather, band(0.30, 0.70, macro)) * (0.72 + 0.48 * tuft);

  // Sheltered subalpine forest floor: mossy needle duff & dark bilberry under tall spruce
  vec3 duff = mix(vec3(0.040, 0.072, 0.034), vec3(0.100, 0.128, 0.048), fine);

  float soilMask    = band(0.56, 0.86, N.y) * (1.0 - band(32.0, 44.0, y)) * (1.0 - outcrop * 0.90);
  float forestFloor = (1.0 - band(0.18, 0.48, ex)) * soilMask;
  float tundraFloor = band(0.16, 0.56, ex) * (1.0 - band(0.68, 0.90, ex)) * soilMask *
                      (1.0 - 0.62 * band(0.46, 0.78, ledge));

  vec3 col = mix(granite, turf, tundraFloor * 0.88);
  col = mix(col, duff, forestFloor * 0.92);

  // Selective snowdrifts: sheltered leeward snowbanks & high alpine couloirs/benches,
  // leaving steep dark slate-granite crags crisply contrasted against sunlit white snow!
  float leeHollow = (1.0 - band(0.25, 0.68, ex)) * band(0.68, 0.90, N.y);
  float localPatch = band(0.64, 0.84, fb(q * vec2(0.05, 0.08) + vec2(3.3, 1.2)) + 0.18 * leeHollow) *
                     band(22.0, 35.0, y) * band(0.62, 0.86, N.y);
  float alpineSnow = band(48.0, 86.0, y) * band(0.58, 0.84, N.y + 0.18 * (macro - 0.5));
  snowAmt = sat(max(localPatch * 0.82, alpineSnow));

  float sastrugi = n(vec2(dot(q, WIND_DIR) * 0.35, dot(q, WIND_PERP) * 1.15));
  vec3 snowCol = mix(vec3(0.74, 0.81, 0.90), vec3(0.95, 0.97, 1.0), 0.35 + 0.65 * sastrugi);
  col = mix(col, snowCol, snowAmt);
  return col;
}

// High alpine sky with thin wind-sculpted lenticular / cirrus mountain-wave clouds.
vec3 sky(vec3 v, vec3 sun, int lightMode, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.048, 0.145, 0.37);
  vec3 horizon = vec3(0.68, 0.77, 0.85);
  vec3 sunGlow = vec3(0.68, 0.42, 0.20);

  if (lightMode == 1) {
    zenith  = vec3(0.14);
    horizon = vec3(0.74);
    sunGlow = vec3(0.30);
  } else if (lightMode == 2) {
    zenith  = vec3(0.042, 0.12, 0.30);
    horizon = vec3(0.76, 0.64, 0.54);
    sunGlow = vec3(0.88, 0.45, 0.18);
  } else if (lightMode == 3) {
    zenith  = vec3(0.055, 0.135, 0.33);
    horizon = vec3(0.84, 0.69, 0.52);
    sunGlow = vec3(1.05, 0.54, 0.22);
  }

  vec3 c = mix(horizon, zenith, pow(sat(y), 0.46));
  c += sunGlow * pow(s, 5.0) * (1.0 - 0.52 * sat(y));

  float wAng = TAU * phase;
  vec2 drift = vec2(0.16 * sin(wAng), 0.08 * cos(wAng));
  vec2 q = v.xz / (y + 0.075);
  vec2 qw = vec2(dot(q, WIND_DIR) * 0.52, dot(q, WIND_PERP) * 1.48) + vec2(18.0, 5.0) + drift;
  float cloud = 0.62 * fb(qw * 0.62) + 0.26 * fb(qw * 2.1 + vec2(3.1, -1.4)) + 0.12 * n(qw * 6.8);
  float cLit  = 0.62 * fb((qw + vec2(0.11, -0.05)) * 0.62) +
                0.26 * fb((qw + vec2(0.11, -0.05)) * 2.1 + vec2(3.1, -1.4));
  float vapor = band(0.49, 0.74, cloud) * band(0.02, 0.20, y);
  float lit   = sat(0.46 + 1.9 * (cloud - cLit) + 0.42 * pow(s, 2.0));

  vec3 cShadow = lightMode == 1 ? vec3(0.42) : vec3(0.38, 0.46, 0.58);
  vec3 cSun    = lightMode == 1 ? vec3(0.95) : (lightMode == 3 ? vec3(1.36, 1.02, 0.72) : vec3(1.18, 1.06, 0.92));
  c = mix(c, mix(cShadow, cSun, lit), vapor * 0.80);

  vec3 discCol = lightMode == 1 ? vec3(1.6) : vec3(2.4, 1.9, 1.35);
  c += sunGlow * 0.72 * pow(s, 28.0) + discCol * band(0.9994, 0.99992, s);
  return c;
}

// Feathery conifer needle-spray volumetric proxy (ray-stepped inside sheared ellipsoid bound).
void boughSpray(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 leanXZ, vec3 needleBase,
                float seed, float frostAmt, int phenoCode,
                inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                inout float occl, inout int hitPheno) {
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
  float foliage = 0.0;
  bool found = false;
  float stride = max(0.022, (mid + halfSpan - nearT) / 11.0);

  for (int j = 0; j < 12; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 fCoord = pos.xz * 1.65 + pos.y * vec2(0.48, -0.72);
    float clump = 0.56 * n(fCoord * 2.3 + seed * 11.7) +
                  0.44 * n((pos.xy + pos.z * 0.45) * 5.8 + seed * 3.1);
    float micro = (1.0 - band(35.0, 105.0, at)) * (n(fCoord * 13.5) - 0.5);
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = 0.5 + 0.5 * cos(az * 7.0 + seed * 6.28 + 1.8 * radial.y);
    float droop = radial.y + 0.28 * rH * rH - 0.05;
    float fill = 1.0 - rH * rH - 1.65 * droop * droop - 0.46 * (1.0 - fan) * rH;
    if (fill > 0.30 + (clump - 0.44) * 1.48 + micro * 0.54) {
      found = true;
      foliage = clump + 0.50 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 g = radial * invR;
  g.y -= dot(leanXZ, g.xz);
  vec3 gN = normalize(g + vec3(1e-6));
  vec2 nf = pos.xz + pos.y * vec2(0.47, -0.71);
  norm = normalize(gN + 2.0 * vec3(n(nf * 5.6 + 7.0) - 0.5,
                                   n(pos.xy * 5.7 + 2.0) - 0.45,
                                   n(nf * 5.1 + 17.0) - 0.5));
  float outer = sat(0.56 * length(radial) + 0.44 * (radial.y * 0.5 + 0.5));
  vec3 col = needleBase * (0.46 + 0.90 * sat(foliage) + 0.24 * n(pos.xy * 11.5 + pos.z * 2.3));

  float rime = frostAmt * band(0.32, 0.78, 0.72 * gN.y + 0.28 * norm.y + 0.22 * (foliage - 0.48)) *
               band(0.38, 0.85, outer);
  col = mix(col, vec3(0.84, 0.89, 0.94), rime * 0.72);

  pigment = col;
  occl = sat(0.28 + 0.72 * outer);
  matId = (rime > 0.48) ? 3 : 2;
  hitPheno = phenoCode;
  t = at;
}

// Tapered woody trunk / gnarled branch / wind-abraded silvered deadwood snag cylinder intersection.
void woodSegment(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol,
                 float stripBark, int phenoCode,
                 inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                 inout float occl, inout int hitPheno) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;

  vec3 q = o - foot;
  float oy = dot(q, axis);
  float dy = dot(v, axis);
  vec3 ox = q - oy * axis;
  vec3 dx = v - dy * axis;
  float k = (r1 - r0) / L;
  float r = r0 + k * oy;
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
  vec2 rings = vec2(ang * 14.0 + pos.y * 1.4 * stripBark, pos.y * 0.55);
  float furrow = band(0.34, 0.68, 0.62 * n(rings) + 0.38 * n(rings * 2.7));
  vec3 tang = normalize(cross(axis, az) + vec3(1e-6));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(0.08, 0.0)) - n(rings - vec2(0.08, 0.0))) * 3.4);

  // Windward ice-abraded pale silver-grey strip-bark deadwood on the -WIND_DIR side
  float windwardFace = band(-0.15, 0.65, -dot(az.xz, WIND_DIR));
  float bleached = sat(stripBark * (0.35 + 0.85 * windwardFace));
  vec3 silverDeadwood = vec3(0.46, 0.44, 0.40) * (0.72 + 0.42 * furrow);
  vec3 darkBark = barkCol * (0.38 + 0.78 * furrow + 0.18 * n(pos.xy * 4.2 + pos.z));

  pigment = mix(darkBark, silverDeadwood, bleached);
  occl = 0.54 + 0.46 * furrow;
  matId = (bleached > 0.55) ? 4 : 1;
  hitPheno = (bleached > 0.62) ? 4 : phenoCode;
  t = at;
}

float contactShadow(vec2 q) {
  vec2 id = floor(q / CELL);
  TreeSpec s = evalTreeCell(id);
  if (!s.valid) return 0.0;
  vec2 canopyCenter = s.root + WIND_DIR * (s.width * (0.28 * s.flagFactor + 0.55 * s.prostrate));
  float reach = s.width * (0.78 + 0.32 * s.prostrate);
  float d = length(q - canopyCenter);
  return (1.0 - band(0.15 * reach, reach, d)) * (0.76 + 0.24 * n(q * 1.4));
}

void visitTreeCell(vec3 o, vec3 v, vec2 id, float windWave, float galeBoost, float maxDist,
                   inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                   inout float occl, inout int hitPheno) {
  vec2 cellCenter = (id + 0.5) * CELL;
  vec2 relC = cellCenter - o.xz;
  float vv = dot(v.xz, v.xz);
  float invVV = 1.0 / max(vv, 1e-6);
  float projC = dot(relC, v.xz) * invVV;
  float boundR = CELL * 1.15;
  vec2 perpC = relC - projC * v.xz;
  float ds = boundR * boundR - dot(perpC, perpC);
  if (ds < 0.0) return;

  float halfT = sqrt(ds * invVV);
  float startT = max(0.0, projC - halfT);
  float endT = min(t, projC + halfT);
  if (startT > endT || startT > maxDist) return;

  TreeSpec s = evalTreeCell(id);
  if (!s.valid) return;

  float lowY = o.y + v.y * startT;
  float highY = o.y + v.y * endT;
  if (min(lowY, highY) > s.baseH + s.height * 1.18 + 0.9 || max(lowY, highY) < s.baseH - 1.4) return;

  vec3 origin = vec3(s.root.x, s.baseH, s.root.y);
  float gustPhase = windWave - dot(s.root, WIND_DIR) * 0.13 + s.seed * TAU;
  float gust = (0.5 + 0.5 * sin(gustPhase)) * (0.55 + 0.45 * sin(2.0 * windWave + s.seed * 19.3));
  float swayAmt = (0.05 + 0.12 * s.flagFactor + 0.06 * galeBoost) * gust;

  int phenoCode = s.prostrate > 0.45 ? 3 : (s.flagFactor > 0.36 ? 2 : 1);

  vec3 barkCol = mix(vec3(0.11, 0.078, 0.058), vec3(0.18, 0.145, 0.115), s.flagFactor);
  // Deep cool spruce-emerald in sheltered basin; warmer hardy olive-pine on windswept saddle
  vec3 needleCol = mix(vec3(0.020, 0.068, 0.048), vec3(0.038, 0.074, 0.034),
                       0.55 * s.flagFactor + 0.45 * s.seed);
  float frostAmt = band(0.45, 0.86, s.expVal) * (0.28 + 0.42 * galeBoost);

  if (s.prostrate > 0.55) {
    // --- PROSTRATE KRUMMHOLZ LAYERING MAT ---
    // Deeply rooted twisted windward root-buttress + varied low bent deadwood + dense slope-hugging cushions!
    float slopeAlongWind = clamp(dot(s.slopeGrad, WIND_DIR), -0.45, 0.45);
    vec3 creepDir = normalize(vec3(WIND_DIR.x, slopeAlongWind + 0.04, WIND_DIR.y));
    // Varied twisted windward deadwood root/elbow (breaks any visual repetition between neighboring mats)
    float twistYaw = (s.seed - 0.5) * 0.85;
    vec2 snagDir = normalize(-WIND_DIR * cos(twistYaw) + WIND_PERP * sin(twistYaw));
    vec3 snagMid = origin + vec3(snagDir.x * 0.35, 0.20 + 0.12 * s.seed, snagDir.y * 0.35);
    vec3 snagTip = snagMid + vec3(WIND_DIR.x * 0.25 + snagDir.x * 0.28, 0.26 + 0.22 * hash(id + 4.1),
                                  WIND_DIR.y * 0.25 + snagDir.y * 0.28);
    woodSegment(o, v, origin - vec3(0.0, 0.32, 0.0), snagMid, 0.13, 0.075,
                barkCol, 0.90, phenoCode, t, norm, pigment, matId, occl, hitPheno);
    woodSegment(o, v, snagMid, snagTip, 0.075, 0.022,
                barkCol, 0.96, phenoCode, t, norm, pigment, matId, occl, hitPheno);

    for (int r = 0; r < 2; r++) {
      float side = (r == 0) ? -1.0 : 1.0;
      vec2 lat = WIND_PERP * side * (0.42 + 0.38 * hash(id + float(r) * 6.3));
      vec3 midP = origin + creepDir * (s.width * 0.54) + vec3(lat.x, 0.10, lat.y);
      vec3 tipP = origin + creepDir * (s.width * 1.18) + vec3(lat.x * 1.35, 0.20 + swayAmt * 0.35, lat.y * 1.35);
      // Sample actual ground elevation at mid/tip so prostrate runners genuinely hug uneven terrain!
      midP.y = height(midP.xz) + 0.16;
      tipP.y = height(tipP.xz) + 0.26 + swayAmt * 0.30;
      if (startT < 82.0) {
        woodSegment(o, v, origin - vec3(0.0, 0.08, 0.0), midP, 0.095, 0.045,
                    barkCol, 0.78, phenoCode, t, norm, pigment, matId, occl, hitPheno);
      }
      int pads = (startT < 68.0 || uReference) ? 4 : 3;
      for (int k = 0; k < 4; k++) {
        if (k >= pads) break;
        float fu = (float(k) + 0.32) / float(pads);
        vec3 padPos = mix(origin + vec3(0.0, 0.16, 0.0), tipP, fu);
        padPos.xz += WIND_DIR * (swayAmt * 0.50 * fu) + WIND_PERP * sin(float(k) * 2.7 + s.seed * 6.0) * 0.34;
        padPos.y = height(padPos.xz) + 0.18 + 0.14 * fu;
        vec3 padR = vec3(0.82 + 0.42 * fu, 0.36 + 0.14 * (1.0 - fu * 0.3), 0.78 + 0.38 * fu) * (0.76 + 0.32 * s.seed);
        boughSpray(o, v, padPos, padR, WIND_DIR * 0.34, needleCol * 1.10,
                   s.seed + float(r) * 0.37 + float(k) * 0.21, frostAmt, phenoCode,
                   t, norm, pigment, matId, occl, hitPheno);
      }
    }
    return;
  }

  // --- UPRIGHT SHELTERED SPRUCE TO WIND-PRUNED FLAG TREE CONTINUUM ---
  vec2 leanVec = WIND_DIR * (s.lean + swayAmt * 0.32) + WIND_PERP * ((s.seed - 0.5) * 0.08);
  vec3 midTrunk = origin + vec3(leanVec.x * s.height * 0.35, s.height * 0.52, leanVec.y * s.height * 0.35);
  vec3 tipTrunk = origin + vec3(leanVec.x * s.height * (0.92 + 0.22 * s.flagFactor),
                                s.height * (1.0 - 0.08 * s.flagFactor),
                                leanVec.y * s.height * (0.92 + 0.22 * s.flagFactor));

  float rBase = mix(0.16 + 0.14 * s.seed, 0.13 + 0.09 * s.seed, s.flagFactor);
  float rMid  = rBase * 0.56;
  float rTip  = 0.022;
  float stripBark = band(0.30, 0.74, s.expVal);

  woodSegment(o, v, origin - vec3(0.0, 0.45, 0.0), midTrunk, rBase, rMid,
              barkCol, stripBark * 0.85, phenoCode, t, norm, pigment, matId, occl, hitPheno);
  woodSegment(o, v, midTrunk, tipTrunk, rMid, rTip,
              barkCol, stripBark, phenoCode, t, norm, pigment, matId, occl, hitPheno);

  if (s.flagFactor > 0.38 && (startT < 95.0 || uReference)) {
    for (int st = 0; st < 3; st++) {
      float su = 0.40 + 0.22 * float(st);
      vec3 jt = (su < 0.52) ? mix(origin, midTrunk, su / 0.52)
                            : mix(midTrunk, tipTrunk, (su - 0.52) / 0.48);
      vec2 stubDir = normalize(-WIND_DIR + WIND_PERP * (float(st - 1) * 0.48));
      float stubLen = (0.48 + 0.38 * hash(id + float(st) * 7.1)) * s.flagFactor;
      vec3 stubEnd = jt + vec3(stubDir.x * stubLen, 0.14 - 0.14 * float(st), stubDir.y * stubLen);
      woodSegment(o, v, jt, stubEnd, 0.044, 0.010, barkCol, 1.0, phenoCode,
                  t, norm, pigment, matId, occl, hitPheno);
    }
  }

  // Tiered boughs: full conical sheltered spruce spire -> ragged tattered leeward flag banners + basal cushion skirt
  int boughCount = (startT < 68.0) ? 18 : (startT < 135.0 ? 13 : 9);
  float windAng = atan(WIND_DIR.y, WIND_DIR.x);
  float farBoost = 1.0 + 0.36 * band(65.0, 145.0, startT) * (1.0 - s.flagFactor * 0.45);

  // Cohesive conical spire crown apex for upright sheltered spruces (eliminates thin bare tips!)
  if (s.flagFactor < 0.55) {
    float spireMix = 1.0 - band(0.18, 0.55, s.flagFactor);
    vec3 apexPos = tipTrunk - vec3(0.0, 0.45 + 0.35 * s.seed, 0.0);
    vec3 apexRad = vec3(0.45 + 0.22 * s.seed, 0.95 + 0.45 * s.seed, 0.45 + 0.22 * s.seed) * spireMix * farBoost;
    boughSpray(o, v, apexPos, apexRad, leanVec * 0.25, needleCol * 1.08,
               s.seed + 0.91, frostAmt * 0.7, phenoCode, t, norm, pigment, matId, occl, hitPheno);
  }

  for (int j = 0; j < 18; j++) {
    if (j >= boughCount) break;
    float u = (float(j) + 0.30) / float(boughCount);
    // Low snowpack-protected basal cushion skirt stays fuller around base (u < 0.24)
    float basalShelter = 1.0 - band(0.12, 0.28, u);
    float localFlag = s.flagFactor * (1.0 - 0.76 * basalShelter);

    // On strong flag trees, prune selective mid-upper wind-abraded gaps so banners read as ragged plumes, not domes!
    float gapHash = hash(id + vec2(float(j) * 3.7, 11.3));
    if (localFlag > 0.58 && u > 0.26 && u < 0.86 && gapHash < 0.26) continue;

    float rawAng = float(j) * 2.39996 + s.seed * TAU;
    float relAng = mod(rawAng - windAng + PI, TAU) - PI;
    // Compress azimuths tightly downwind (+WIND_DIR) on exposed flag trees
    float compAng = windAng + relAng * mix(1.0, 0.16, localFlag);
    vec2 dirXZ = vec2(cos(compAng), sin(compAng));
    vec2 perpXZ = vec2(-dirXZ.y, dirXZ.x);

    // Full conical spire on sheltered spruce vs asymmetric elongated ragged banner streamers on flag trees
    float spireTaper = 1.0 - 0.74 * u;
    float bannerPlume = (0.34 + 0.66 * sin(u * PI * 0.88 + 0.28)) * (0.58 + 0.72 * gapHash);
    float bLen = s.width * mix(spireTaper, bannerPlume, localFlag * 0.92) * (0.82 + 0.30 * hash(id + vec2(float(j), 9.1)));
    bLen *= mix(1.08, 1.48, localFlag);

    float by = 0.08 + 0.88 * u;
    vec3 joint = (by < 0.52) ? mix(origin, midTrunk, by / 0.52)
                             : mix(midTrunk, tipTrunk, (by - 0.52) / 0.48);

    float tipGust = swayAmt * (0.35 + 1.40 * u) * (1.0 + 0.6 * sin(windWave * 2.0 + float(j)));
    float droopY = mix(-bLen * (0.24 + 0.14 * s.seed), -bLen * 0.02 + 0.16 * localFlag, localFlag);
    vec3 endP = joint + vec3(dirXZ.x * bLen + WIND_DIR.x * tipGust,
                             droopY,
                             dirXZ.y * bLen + WIND_DIR.y * tipGust);

    if (startT < 58.0) {
      woodSegment(o, v, joint, endP, 0.044 * (1.0 - 0.5 * u), 0.011, barkCol,
                  stripBark * 0.55, phenoCode, t, norm, pigment, matId, occl, hitPheno);
    }

    int sprays = (startT < 76.0) ? 3 : 2;
    for (int k = 0; k < 3; k++) {
      if (k >= sprays) break;
      float fk = 0.30 + 0.34 * float(k);
      vec3 spPos = mix(joint, endP, fk);
      spPos.xz += perpXZ * (0.14 * bLen * sin(float(k) * 3.9 + rawAng));
      vec3 spRad = vec3(0.40 * bLen + 0.18, 0.25 * bLen + 0.14, 0.38 * bLen + 0.17) * farBoost;
      spRad.y *= mix(1.0, 0.66, localFlag);
      boughSpray(o, v, spPos, spRad, dirXZ * (0.20 + 0.22 * localFlag), needleCol,
                 s.seed + u + float(k) * 0.29, frostAmt * (0.35 + 0.65 * u), phenoCode,
                 t, norm, pigment, matId, occl, hitPheno);
    }
  }
}

bool traceTrees(vec3 o, vec3 v, float limit, float windWave, float galeBoost, float maxDist,
                out float t, out vec3 norm, out vec3 pigment, out int matId,
                out float occl, out int hitPheno) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  pigment = vec3(0.0);
  matId = 1;
  occl = 1.0;
  hitPheno = 0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 delta = CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitTreeCell(o, v, id + vec2(float(k), float(j)), windWave, galeBoost, maxDist,
                    t, norm, pigment, matId, occl, hitPheno);
    }
  }

  int maxSteps = uReference ? 68 : 48;
  for (int j = 0; j < 68; j++) {
    if (j >= maxSteps) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxDist)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitTreeCell(o, v, id + vec2(sg.x, float(k)), windWave, galeBoost, maxDist,
                      t, norm, pigment, matId, occl, hitPheno);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitTreeCell(o, v, id + vec2(float(k), sg.y), windWave, galeBoost, maxDist,
                      t, norm, pigment, matId, occl, hitPheno);
      }
    }
  }
  return t < limit;
}

// Windborne spindrift snow wisps streaming off the exposed saddle crest (seamless 3.0s loop).
vec2 evalSpindrift(vec3 eye, vec3 v, float tMax, float windWave, float galeBoost) {
  float tStart = 8.0;
  float tEnd = min(tMax, 145.0);
  if (tEnd <= tStart) return vec2(0.0);

  float acc = 0.0;
  float litAcc = 0.0;
  const int N = 16;
  float dt = (tEnd - tStart) / float(N);
  float s1 = sin(windWave), c1 = cos(windWave);

  for (int i = 0; i < N; i++) {
    float tm = tStart + (float(i) + 0.5) * dt;
    vec3 p = eye + v * tm;
    float h = height(p.xz);
    float agl = p.y - h;
    if (agl < -0.5 || agl > 9.0) continue;

    float saddleBand = band(19.5, 27.0, h) * (1.0 - band(12.0, 36.0, p.x)) * band(-16.0, 8.0, p.z);
    if (saddleBand < 0.01) continue;

    float heightFade = band(0.0, 0.7, agl) * exp(-agl * 0.44);
    vec2 uw = vec2(dot(p.xz, WIND_DIR), dot(p.xz, WIND_PERP));
    float w1 = fb3(vec2(uw.x * 0.065 + 0.38 * s1, uw.y * 0.19 + agl * 0.25 + 0.22 * c1));
    float w2 = fb3(vec2(uw.x * 0.065 - 0.38 * c1 + 4.2, uw.y * 0.19 - agl * 0.22 + 0.22 * s1));
    float wisp = band(0.48, 0.79, 0.5 * (w1 + w2));
    float dens = saddleBand * heightFade * wisp * (0.010 + 0.024 * galeBoost);
    acc += dens * dt;
    litAcc += dens * dt * (0.55 + 0.45 * sat(agl * 0.28));
  }
  float alpha = 1.0 - exp(-acc);
  return vec2(alpha, acc > 1e-5 ? litAcc / acc : 0.6);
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

vec3 exposureRamp(float e) {
  vec3 c0 = vec3(0.08, 0.22, 0.60);
  vec3 c1 = vec3(0.10, 0.64, 0.58);
  vec3 c2 = vec3(0.92, 0.68, 0.14);
  vec3 c3 = vec3(0.86, 0.18, 0.24);
  if (e < 0.33) return mix(c0, c1, e / 0.33);
  if (e < 0.67) return mix(c1, c2, (e - 0.33) / 0.34);
  return mix(c2, c3, (e - 0.67) / 0.33);
}

void main() {
  float phase = fract(uTime / 3.0);
  float windWave = TAU * phase;
  float galeBoost = sat(uOpen);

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
    sun = vec3(0.88, 0.15, -0.45);
  } else if (effLightMode == 3) {
    sun = vec3(0.28, 0.20, 0.94);
  } else if (effLightMode == 0 && uLight == 1) {
    sun = vec3(0.32, 0.84, -0.43);
  }
  sun = normalize(sun);

  vec3 sunCol    = vec3(2.22, 1.74, 1.24);
  vec3 skyAmb    = vec3(0.24, 0.36, 0.56);
  vec3 bounceCol = vec3(0.22, 0.20, 0.16);
  if (effLightMode == 1) {
    sunCol = vec3(1.85);
    skyAmb = vec3(0.34);
    bounceCol = vec3(0.18);
  } else if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sunCol = vec3(2.48, 1.48, 0.86);
    skyAmb = vec3(0.20, 0.30, 0.50);
    bounceCol = vec3(0.24, 0.18, 0.14);
  } else if (effLightMode == 3) {
    sunCol = vec3(2.55, 1.62, 0.92);
    skyAmb = vec3(0.26, 0.36, 0.54);
    bounceCol = vec3(0.26, 0.21, 0.16);
  } else if (uLight == 1) {
    sunCol = vec3(1.75, 1.72, 1.64);
    skyAmb = vec3(0.30, 0.42, 0.62);
  }

  // Primary terrain raymarch with adaptive slope-lipschitz stepping and ceiling early-exit
  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 240.0;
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
    float minS = (uReference ? 0.55 : 1.0) * max(0.018, t * (i < 170 ? 0.0020 : 0.0055));
    float safeS = gap / (0.20 + max(0.0, -v.y) + slopeK * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, effLightMode, phase);
  float solidT = FAR;
  float terrainExp = 0.0;
  vec3 terrainP = vec3(0.0);
  vec3 terrainN = vec3(0.0, 1.0, 0.0);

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
    float e = max(0.014, footprint * 0.72);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));
    terrainN = normal;

    float hDum;
    vec2 gradDum;
    float ex = windExposure(q, hDum, gradDum);
    terrainExp = ex;

    float snowAmt = 0.0;
    vec3 albedo = terrainMaterial(p, normal, footprint, ex, snowAmt);

    float well = (t < 185.0) ? contactShadow(q) : 0.0;
    albedo = mix(albedo, vec3(0.035, 0.042, 0.030), band(0.35, 0.92, well) * 0.62 * (1.0 - snowAmt));

    // Distant subalpine forest cover beyond DDA proxy cutoff (> 190m)
    float distCanopy = band(165.0, 235.0, t) * (1.0 - band(0.32, 0.62, ex)) *
                       (1.0 - band(32.0, 40.0, ground)) * band(0.56, 0.85, normal.y);
    float distMottling = fb3(q * 0.22);
    albedo = mix(albedo, mix(vec3(0.022, 0.062, 0.044), vec3(0.048, 0.088, 0.052), distMottling),
                 distCanopy * 0.85);

    // Crisp multi-scale granite fracture, scree pebbles & fellfield tuft micro-bump
    float fade1 = 1.0 - band(0.06, 0.55, footprint / 0.28);
    float fade2 = 1.0 - band(0.03, 0.28, footprint / 0.08);
    vec2 b1 = q * 3.6;
    vec2 b2 = R * q * 13.5;
    vec3 microN1 = vec3(fb3(b1 + vec2(0.14, 0.0)) - fb3(b1 - vec2(0.14, 0.0)),
                        0.0,
                        fb3(b1 + vec2(0.0, 0.14)) - fb3(b1 - vec2(0.0, 0.14)));
    vec3 microN2 = vec3(n(b2 + vec2(0.18, 0.0)) - n(b2 - vec2(0.18, 0.0)),
                        0.0,
                        n(b2 + vec2(0.0, 0.18)) - n(b2 - vec2(0.0, 0.18)));
    normal = normalize(normal + fade1 * 0.62 * microN1 + fade2 * 0.44 * microN2);
    float pebble = fb3(q * 2.4) * 0.55 + n(q * 11.5) * 0.45;
    albedo *= 0.76 + 0.36 * mix(0.5, pebble, fade1) + 0.18 * (n(q * 24.0) - 0.5) * fade2;

    // Terrain self-shadowing (tighter near-surface stepping eliminates grazing shadow stair-stepping)
    float vis = 1.0;
    float reach = 0.09;
    for (int i = 0; i < 56; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.025 + reach * 0.048)));
      if (vis < 0.005 || reach > 320.0) break;
      reach += clamp(g * 0.48, reach * 0.065 + 0.035, reach * 0.22 + 0.42);
    }

    if (vis > 0.04 && t < 180.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, spheno;
      if (traceTrees(p + normal * max(0.08, e * 0.7), sun, 42.0, windWave, galeBoost, 44.0,
                     st, sn, sc, smat, socc, spheno)) {
        vis *= 0.20;
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) * (1.0 - 0.55 * well) +
                 bounceCol * (0.52 - 0.48 * normal.y) * (0.55 + 0.45 * vis) +
                 sunCol * nd * vis;
    color = albedo * illum;

    if (snowAmt > 0.05) {
      vec3 halfV = normalize(sun - v);
      float spec = pow(max(dot(normal, halfV), 0.0), 38.0) * vis * snowAmt * 0.35;
      color += sunCol * spec;
    }

    // Elevation-attenuated atmospheric depth: cool alpine aerial blue fills the valley trough
    // without washing out high distant granite-and-snow peak silhouettes!
    float altAtten = exp(-max(0.0, ground - 26.0) * 0.0085);
    float haze = (1.0 - exp(-t / (HAZE * 1.18))) * (0.36 + 0.64 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.46, 0.59, 0.76),
                      sky(vec3(v.x, 0.04, v.z), sun, effLightMode, phase) * 0.86, 0.48);
    color = mix(color, fogCol, haze);
  }

  // Trace deterministic DDA krummholz & sheltered spruce instances in front of terrain hit
  float treeMaxDist = uReference ? 265.0 : 210.0;
  float treeT, treeOccl = 1.0;
  vec3 treeN, treeC;
  int treeMat = 1, treePheno = 0;
  bool treeHit = traceTrees(eye, v, solidT, windWave, galeBoost, treeMaxDist,
                            treeT, treeN, treeC, treeMat, treeOccl, treePheno);

  if (treeHit) {
    solidT = treeT;
    vec3 pos = eye + v * treeT;
    float nd = dot(treeN, sun);
    float diff = max(0.0, nd);
    float wrapDiff = sat((nd + 0.32) / 1.32);

    float shadow = 1.0;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * 1.15;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = 0.18;
        break;
      }
    }
    if (shadow > 0.25 && treeT < 145.0) {
      float st, socc;
      vec3 sn, sc;
      int smat, spheno;
      if (traceTrees(pos + treeN * 0.07 + sun * 0.12, sun, 24.0, windWave, galeBoost, 26.0,
                     st, sn, sc, smat, socc, spheno)) {
        shadow *= 0.38;
      }
    }

    float backScatter = pow(max(dot(v, sun), 0.0), 4.0) * (treeMat == 2 ? 0.55 : 0.08);
    vec3 amb = skyAmb * (0.55 + 0.45 * treeN.y) * treeOccl +
               bounceCol * (0.50 - 0.50 * treeN.y) * 0.72;
    float dTerm = (treeMat == 2) ? wrapDiff : diff;
    color = treeC * (amb + shadow * sunCol * (0.10 + 0.90 * dTerm + backScatter) * treeOccl);

    float altAtten = exp(-max(0.0, pos.y - 26.0) * 0.0085);
    float haze = (1.0 - exp(-treeT / (HAZE * 1.18))) * (0.36 + 0.64 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.56) : vec3(0.46, 0.59, 0.76),
                      sky(vec3(v.x, 0.04, v.z), sun, effLightMode, phase) * 0.86, 0.48);
    color = mix(color, fogCol, haze);
  }

  if (uDebug == 0) {
    vec2 spin = evalSpindrift(eye, v, solidT, windWave, galeBoost);
    vec3 spinCol = mix(skyAmb * 1.35, sunCol * 0.85, spin.y) * (effLightMode == 1 ? 0.82 : 1.0);
    color = mix(color, spinCol, spin.x * 0.70);
  }

  // --- DIAGNOSTIC MODES ---
  if (uDebug == 1) {
    // Mechanism-specific: continuous topographic wind-exposure field + elevation contours
    // + wind-aligned flow streamlines + distinct phenotype colors on trees/krummholz.
    if (treeHit) {
      vec3 pCol = vec3(0.14, 0.78, 0.84); // 1 = upright sheltered spruce (cyan)
      if (treePheno == 2) pCol = vec3(0.96, 0.66, 0.12); // 2 = wind-pruned flag tree (amber)
      if (treePheno == 3) pCol = vec3(0.92, 0.22, 0.68); // 3 = prostrate layering mat (magenta)
      if (treePheno == 4) pCol = vec3(0.94, 0.95, 0.97); // 4 = wind-stripped silver deadwood snag (white)
      float shade = 0.42 + 0.58 * sat(dot(treeN, sun) * 0.6 + 0.5);
      color = pCol * shade;
    } else if (hit) {
      vec3 ramp = exposureRamp(terrainExp);
      float elevLine = 1.0 - band(0.06, 0.14, abs(fract(terrainP.y * 0.25) - 0.5));
      vec2 uw = vec2(dot(terrainP.xz, WIND_DIR) - 3.5 * phase, dot(terrainP.xz, WIND_PERP));
      float lane = 1.0 - band(0.05, 0.12, abs(fract(uw.y * 0.18) - 0.5));
      float dash = band(0.35, 0.55, fract(uw.x * 0.14));
      float shade = 0.50 + 0.50 * sat(terrainN.y * 0.7 + 0.3);
      color = ramp * shade;
      color = mix(color, vec3(0.06, 0.07, 0.09), elevLine * 0.55);
      color = mix(color, vec3(0.98, 0.98, 0.90), lane * dash * band(0.25, 0.65, terrainExp) * 0.65);
    } else {
      color = vec3(0.10, 0.13, 0.18);
    }
  } else if (uDebug == 2) {
    // Representation, placement & landform diagnostic:
    // DDA cell boundaries, root anchors, terrain traversal step load, and proxy part IDs.
    if (treeHit) {
      vec3 idCol = vec3(0.55, 0.34, 0.18);
      if (treeMat == 2) idCol = vec3(0.18, 0.80, 0.34);
      if (treeMat == 3) idCol = vec3(0.68, 0.88, 0.98);
      if (treeMat == 4) idCol = vec3(0.95, 0.86, 0.32);
      color = idCol * (0.45 + 0.55 * sat(treeN.y * 0.5 + 0.5));
    } else if (hit) {
      vec2 cellUV = fract(terrainP.xz / CELL);
      float gridEdge = 1.0 - band(0.025, 0.06, min(min(cellUV.x, 1.0 - cellUV.x),
                                                   min(cellUV.y, 1.0 - cellUV.y)));
      vec2 cid = floor(terrainP.xz / CELL);
      TreeSpec cs = evalTreeCell(cid);
      float rootRing = 0.0;
      if (cs.valid) {
        float rd = length(terrainP.xz - cs.root);
        rootRing = 1.0 - band(0.22, 0.42, abs(rd - 0.65));
      }
      float stepLoad = float(steps) / float(maxTerrainSteps);
      vec3 baseN = (terrainN * 0.5 + 0.5) * 0.68 + vec3(stepLoad * 0.55, 0.0, 0.12);
      color = mix(baseN, vec3(0.95, 0.95, 0.95), gridEdge * 0.45 * (1.0 - band(90.0, 210.0, solidT)));
      color = mix(color, vec3(1.0, 0.25, 0.12), rootRing * 0.90);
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
