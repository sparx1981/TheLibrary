#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-49-saltbush-gilgai
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// 2D grid traversal follows Amanatides & Woo, "A Fast Voxel Traversal Algorithm for Ray Tracing" (1987).
// Voronoi 2nd-closest border distance follows Inigo Quilez, "Voronoi Edges" (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Semi-arid cracking-clay Vertosol gilgai plain: sunken flat-bottomed bare clay pans (crabholes)
// carved by hierarchical polygonal desiccation cracks, sloping sheet-wash runoff shelves, and raised
// self-mulching calcareous mounds (puffs), extending across an alluvial basin to stratified red-ochre
// mesas. Seasonal saltbush and bluebush (Atriplex / Maireana) instances root strictly to the
// microrelief via deterministic world-space spatial-cell instancing, varying crooked woody stems,
// knobby multi-pad leafy silhouettes, phenotype, and vigor across ecological bands.
// uDebug==1 reveals ecological bands & clay cracks; uDebug==2 contrasts neutral band isolines
// against unique per-instance categorical identities.
// World coordinates in metres; +Y up. See terrain/README.md.

uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless dry-breeze shrub sway loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = seasonal dry-flush diversity; > 0.5 = drier late-summer amber flush
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up macro on cracking pan, shelf & saltbush
uniform int uView, uLight, uDebug;
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain march + extended explicit-stem/crown near representation
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR   = 740.0;
const float HAZE  = 660.0;
const float CELL  = 2.05; // obliquely rotated saltbush cell size (m); crown radius < 0.31*CELL prevents clipping
const float GILGAI_CELL = 9.2; // characteristic mound-to-pan gilgai spacing (m)

const mat2 ROT_DDA     = mat2(0.8910, 0.4540, -0.4540, 0.8910);
const mat2 ROT_DDA_INV = mat2(0.8910, -0.4540, 0.4540, 0.8910);

// Built-in camera presets (Y offsets added to local terrain elevation)
const vec3 EYE     = vec3(-1.9, 2.28, 24.0);
const vec3 LOOK    = vec3(3.2, 1.32, -24.0);
const vec3 CLOSE   = vec3(-0.6, 1.02, 16.4);
const vec3 CLOOK   = vec3(1.5, 0.24, 8.0);
const vec3 REVERSE = vec3(9.5, 3.6, -20.0);
const vec3 RLOOK   = vec3(-1.5, 0.8, 20.0);

const vec3 SUN_HERO = vec3(-0.80, 0.28, -0.52);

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

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);
const mat2 ROT_GIL = mat2(0.8829, 0.4695, -0.4695, 0.8829);

float fb2(vec2 p) {
  return 0.67 * vnoise(p) + 0.33 * vnoise(R2 * p * 2.07 + vec2(11.3, -5.1));
}
float fb3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(R2 * p * 2.04 + vec2(13.7, -6.2))
       + 0.15 * vnoise(p * 4.17 - vec2(4.9, 8.3));
}
float ridge2(vec2 p) { return 1.0 - abs(2.0 * fb2(p) - 1.0); }

// Mask keeping gilgai clay microrelief strictly on the flat alluvial basin (zero dimples on distant rocky mesas!)
float alluvialPlainMask(vec2 p) {
  return 1.0 - band(120.0, 195.0, length(p - vec2(0.0, 20.0)));
}

// Gilgai microrelief field: returns vec2(bandVal, moundRelief)
// bandVal in [0, 1]: 0.0..0.32 = deeper bare cracking-clay pan, 0.32..0.66 = runoff shelf, 0.66..1.0 = raised puff mound.
vec2 gilgaiField(vec2 p) {
  vec2 warp = vec2(fb2(p * 0.065 + vec2(2.3, -4.1)) - 0.5,
                   fb2(p * 0.065 + vec2(-5.7, 3.8)) - 0.5) * 2.6;
  vec2 q = (ROT_GIL * p + warp) / GILGAI_CELL;
  vec2 nCell = floor(q);
  vec2 f = q - nCell;

  vec2 mr = vec2(0.0);
  float md = 8.0;
  vec2 bestId = nCell;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = nCell + g;
      vec2 o = 0.20 + 0.60 * hash22(cid + vec2(9.1, -13.4));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; bestId = cid; }
    }
  }

  float dBorder = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 cid = nCell + g;
      if (dot(cid - bestId, cid - bestId) < 0.01) continue;
      vec2 o = 0.20 + 0.60 * hash22(cid + vec2(9.1, -13.4));
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        dBorder = min(dBorder, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }

  float rPan = sqrt(md);
  float cellDepth = 0.82 + 0.36 * hash12(bestId + vec2(27.3, 4.9));
  float moundCrest = 1.0 - band(0.0, 0.26, dBorder);

  // Foreground hero pan & mound framing anchor
  float dHeroPan = length((p - vec2(0.0, 13.2)) * vec2(0.90, 1.08));
  float heroPanPull = exp(-sq(dHeroPan / 3.4));
  float dHeroMound = length((p - vec2(-4.8, 12.0)) * vec2(0.95, 0.85));
  float heroMoundPush = exp(-sq(dHeroMound / 3.2));

  float bVal = sat(0.16 + 0.72 * band(0.16, 0.56, rPan) + 0.28 * moundCrest
             + 0.14 * (fb2(p * 0.26 + vec2(6.1, -2.2)) - 0.5));
  bVal = sat(bVal - 0.52 * heroPanPull + 0.38 * heroMoundPush);

  float panFloor = -0.34 * cellDepth * (1.0 - band(0.14, 0.38, bVal));
  float shelfRise = 0.24 * band(0.26, 0.68, bVal);
  float puffDome  = 0.34 * band(0.60, 0.96, bVal) * (0.78 + 0.44 * fb2(p * 0.32 + vec2(-3.4, 5.1)));
  float relief = (panFloor + shelfRise + puffDome) * alluvialPlainMask(p);
  return vec2(bVal, relief);
}

// Hierarchical polygonal Vertosol desiccation cracks (Inigo Quilez exact Voronoi edge distance)
vec2 clayCrackField(vec2 p, float panWeight) {
  if (panWeight < 0.02) return vec2(0.0);

  vec2 w1 = 0.08 * vec2(vnoise(p * 1.9 + vec2(3.1, -1.7)) - 0.5,
                        vnoise(p * 1.9 + vec2(-4.2, 5.3)) - 0.5);
  vec2 q = (p + w1) / 0.46;
  vec2 nc = floor(q);
  vec2 f = q - nc;

  vec2 mr = vec2(0.0), bestG = vec2(0.0);
  float md = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.14 + 0.72 * hash22(nc + g + vec2(17.3, -8.1));
      vec2 r = g + o - f;
      float d = dot(r, r);
      if (d < md) { md = d; mr = r; bestG = g; }
    }
  }
  float dEdge = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      if (dot(g - bestG, g - bestG) < 0.01) continue;
      vec2 o = 0.14 + 0.72 * hash22(nc + g + vec2(17.3, -8.1));
      vec2 r = g + o - f;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        dEdge = min(dEdge, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }

  float crackW = mix(0.028, 0.068, panWeight);
  float primaryCrack = 1.0 - band(0.008, crackW, dEdge);
  float curlLip = exp(-sq((dEdge - crackW * 1.45) / 0.085)) * panWeight;

  // Secondary finer hairline crazing inside primary clay plates
  vec2 q2 = (R2 * p) / 0.185;
  vec2 nc2 = floor(q2);
  vec2 f2 = q2 - nc2;
  float md2 = 8.0, dEdge2 = 8.0;
  vec2 mr2 = vec2(0.0), bg2 = vec2(0.0);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      vec2 o = 0.18 + 0.64 * hash22(nc2 + g + vec2(-23.1, 41.7));
      vec2 r = g + o - f2;
      float d = dot(r, r);
      if (d < md2) { md2 = d; mr2 = r; bg2 = g; }
    }
  }
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = vec2(float(i), float(j));
      if (dot(g - bg2, g - bg2) < 0.01) continue;
      vec2 o = 0.18 + 0.64 * hash22(nc2 + g + vec2(-23.1, 41.7));
      vec2 r = g + o - f2;
      vec2 dr = r - mr2;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-5) {
        dEdge2 = min(dEdge2, 0.5 * (dot(r, r) - md2) * inversesqrt(dr2));
      }
    }
  }
  float fineCrack = (1.0 - band(0.006, 0.036, dEdge2)) * 0.45 * panWeight;
  return vec2(sat(max(primaryCrack * panWeight, fineCrack)), curlLip);
}

// Alluvial basin plain rising to stratified flat-topped red-ochre gibber mesas on the horizon
float macroHeight(vec2 p) {
  float plainUndul = 1.45 * fb3(p * 0.010 + vec2(1.7, -3.2)) + 0.48 * fb2(p * 0.030 + vec2(-4.5, 2.8));

  float distRange = band(155.0, 385.0, length(p - vec2(0.0, 20.0))) * band(20.0, -140.0, p.y);
  float rawMesa = fb3(p * 0.0046 + vec2(3.8, -6.2)) + 0.32 * ridge2(p * 0.0085 + vec2(-2.1, 4.4));
  // Crisp stepped flat-topped caprock mesas + eroded fluted breakaway talus escarpments
  float bench1 = 22.0 * band(0.30, 0.50, rawMesa);
  float bench2 = 16.0 * band(0.56, 0.68, rawMesa);
  float capRim = 5.0 * band(0.70, 0.76, rawMesa);
  float flutes = 6.5 * ridge2(p * vec2(0.036, 0.018) + vec2(0.8 * fb2(p * 0.012), 0.0))
               * band(0.24, 0.54, rawMesa) * (1.0 - band(0.58, 0.70, rawMesa));
  return plainUndul + distRange * (bench1 + bench2 + capRim + flutes);
}

float height(vec2 p) {
  vec2 g = gilgaiField(p);
  float panW = (1.0 - band(0.20, 0.52, g.x)) * alluvialPlainMask(p);
  float crackH = 0.0;
  if (panW > 0.02 && length(p - vec2(0.0, 12.0)) < 55.0) {
    vec2 ck = clayCrackField(p, panW);
    // Smoothly beveled desiccation clefts (prevents macro heightfield stair-stepping while preserving depth)
    crackH = -0.026 * ck.x + 0.008 * ck.y;
  }
  return macroHeight(p) + g.y + crackH;
}

int ecoBand(float bVal) {
  if (bVal < 0.32) return 0;
  if (bVal < 0.66) return 1;
  return 2;
}

struct Saltbush {
  vec2  rootXZ;
  float radius;
  float height;
  float vigor;    // 0 = absent
  int   bandId;   // 0 = pan-rim seedling, 1 = runoff shelf shrub, 2 = raised mound old-man saltbush
  int   pheno;    // 0 = silver-glaucous Atriplex, 1 = low gnarled bluebush, 2 = amber-olive ruby saltbush, 3 = gnarled deadwood
  float instId;   // unique per-instance categorical identity hash
  float seed;
  vec2  lean;
};

Saltbush getSaltbush(vec2 cellId) {
  Saltbush S;
  vec3 h = hash32(cellId + vec2(31.7, -19.2));
  vec2 jitter = 0.32 + 0.36 * h.xy; // strictly inside [0.32, 0.68] -> clip-free margin >= 0.65 m
  S.rootXZ = ROT_DDA_INV * ((cellId + jitter) * CELL);
  S.seed = h.z;
  S.instId = hash12(cellId * 1.91 + vec2(73.4, -41.9));
  S.lean = (hash22(cellId + vec2(-11.2, 53.7)) - 0.5) * 0.40;

  if (alluvialPlainMask(S.rootXZ) < 0.25) {
    S.vigor = 0.0; S.radius = 0.0; S.height = 0.0; S.bandId = 0; S.pheno = 0;
    return S;
  }

  vec2 g = gilgaiField(S.rootXZ);
  float bVal = g.x;
  S.bandId = ecoBand(bVal);

  float occProb = (bVal < 0.25) ? 0.0
                : (bVal < 0.32) ? 0.16
                : (bVal < 0.66) ? mix(0.42, 0.68, (bVal - 0.32) / 0.34)
                                : 0.78;

  // Keep foreground bare pan clear + prevent any shrub from clipping directly into the hero lens bottom edge
  if (length(S.rootXZ - vec2(0.0, 13.2)) < 2.4) occProb = 0.0;
  if (length(S.rootXZ - vec2(-2.2, 21.8)) < 2.6) occProb = 0.0;

  float occHash = hash12(cellId * 1.43 + vec2(12.8, 67.1));
  if (occHash > occProb) {
    S.vigor = 0.0; S.radius = 0.0; S.height = 0.0; S.pheno = 0;
    return S;
  }

  S.vigor = sat(0.36 + 0.64 * hash12(cellId + vec2(-47.1, 8.6)));
  float phHash = hash12(cellId * 2.31 + vec2(19.5, 44.2));

  if (S.bandId == 2) {
    S.pheno = (phHash < 0.48) ? 0 : (phHash < 0.74) ? 1 : (phHash < 0.88) ? 2 : 3;
    S.radius = clamp(0.40 + 0.23 * S.vigor, 0.34, 0.63);
    S.height = (S.pheno == 1) ? (0.44 + 0.30 * S.vigor) : (0.64 + 0.54 * S.vigor);
  } else if (S.bandId == 1) {
    S.pheno = (phHash < 0.34) ? 1 : (phHash < 0.68) ? 2 : (phHash < 0.88) ? 0 : 3;
    S.radius = clamp(0.28 + 0.24 * S.vigor, 0.24, 0.54);
    S.height = (S.pheno == 1) ? (0.26 + 0.24 * S.vigor) : (0.34 + 0.36 * S.vigor);
  } else {
    S.pheno = 2;
    S.radius = 0.18 + 0.10 * S.vigor;
    S.height = 0.16 + 0.12 * S.vigor;
  }
  return S;
}

float outbackWind(vec2 p, float phase) {
  return 0.14 + 0.24 * sin(TAU * phase - p.x * 0.26 + p.y * 0.18)
              + 0.10 * sin(2.0 * TAU * phase - p.x * 0.46 - p.y * 0.32);
}

vec3 sky(vec3 v, vec3 sun, float neutralMix, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.062, 0.195, 0.465);
  vec3 horizon = mix(vec3(0.78, 0.73, 0.65), vec3(0.94, 0.77, 0.55), pow(s, 2.2));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.44));
  c += vec3(0.48, 0.30, 0.13) * pow(s, 5.5) * (1.0 - 0.56 * sat(y));

  vec2 q = v.xz / (y + 0.070);
  q = R2 * q * vec2(0.42, 1.85) + vec2(14.0, 9.0) + vec2(0.03 * sin(TAU * phase), 0.02 * cos(TAU * phase));
  float cl = 0.62 * fb3(q * 0.72) + 0.26 * fb3(q * 2.3 + vec2(2.4, -3.8)) + 0.12 * vnoise(q * 7.5);
  float vapor = band(0.50, 0.74, cl) * band(0.02, 0.18, y);
  vec3 cCol = mix(vec3(0.76, 0.72, 0.68), vec3(1.18, 1.04, 0.86), band(0.50, 0.74, cl) * (0.45 + 0.55 * pow(s, 2.0)));
  c = mix(c, cCol, vapor * 0.62);

  if (neutralMix < 0.5) {
    c += vec3(0.58, 0.38, 0.16) * pow(s, 26.0) + vec3(3.0, 2.4, 1.6) * band(0.9995, 0.99994, s);
  } else {
    c = vec3(dot(c, vec3(0.2126, 0.7152, 0.0722)) * 0.92);
  }
  return c;
}

vec3 saltbushColor(int pheno, float seed, float outer, float openAmt) {
  if (pheno == 0) {
    // Silvery-glaucous Old-Man / Bladder Saltbush (Atriplex): cool sage-glaucous foliage clearly distinct from red clay
    vec3 core  = vec3(0.075, 0.125, 0.105);
    vec3 leaf  = mix(vec3(0.24, 0.37, 0.31), vec3(0.38, 0.49, 0.43), seed);
    vec3 fruit = mix(vec3(0.50, 0.46, 0.32), vec3(0.54, 0.42, 0.25), openAmt);
    vec3 top   = mix(leaf, fruit, band(0.58, 0.94, seed) * 0.34 * outer);
    return mix(core, top, band(0.14, 0.84, outer));
  } else if (pheno == 1) {
    // Frosty Pearl Bluebush (Maireana sedifolia): luminous cool silver-blue-cyan knotted velvet tufts
    vec3 core = vec3(0.085, 0.145, 0.165);
    vec3 blue = mix(vec3(0.28, 0.44, 0.47), vec3(0.45, 0.59, 0.61), seed);
    return mix(core, blue, band(0.12, 0.84, outer));
  } else if (pheno == 2) {
    // Seasonal Ruby / Copperburr Saltbush: rich olive-sage foliage with warm bronze-olive tips (clearly separate from ochre clay!)
    vec3 olive  = mix(vec3(0.095, 0.175, 0.075), vec3(0.20, 0.30, 0.12), seed);
    vec3 bronze = mix(vec3(0.34, 0.28, 0.10), vec3(0.46, 0.30, 0.12), sat(seed + 0.35 * openAmt));
    return mix(olive, bronze, sat(0.22 + 0.44 * openAmt + 0.28 * outer));
  } else {
    // Senescent gnarled saltbush: weathered bleached-silver twigs with sparse cool grey-sage surviving tufts
    vec3 wood = mix(vec3(0.26, 0.24, 0.21), vec3(0.44, 0.42, 0.38), seed);
    vec3 tuft = vec3(0.18, 0.24, 0.18);
    return mix(wood, tuft, band(0.48, 0.88, outer) * 0.55);
  }
}

void terrainMaterial(vec3 p, inout vec3 N, float px, float openAmt, float litterApron,
                     out vec3 albedo, out float rough, out float crackVis) {
  vec2 q = p.xz;
  float plainM = alluvialPlainMask(q);
  vec2 g = gilgaiField(q);
  float bVal = g.x;

  float panW   = (1.0 - band(0.24, 0.56, bVal)) * plainM;
  float shelfW = band(0.24, 0.44, bVal) * (1.0 - band(0.56, 0.76, bVal)) * plainM;
  float moundW = band(0.58, 0.82, bVal) * plainM;

  float mFade = 1.0 - band(0.03, 0.36, px);
  vec2 ck = clayCrackField(q, panW + 0.32 * shelfW);
  crackVis = ck.x;

  float fine  = fb3(q * 1.45 + vec2(4.2, -3.1));
  float crumb = fb3(q * 8.5 + vec2(-2.1, 7.4));
  float grit  = vnoise(q * 28.0 + vec2(6.4, -3.9));

  // Band 0: Bare cracking clay pan (sun-baked cool grey-taupe mineral smectite crust, dark shadowed desiccation clefts)
  vec3 panCrust  = mix(vec3(0.46, 0.41, 0.35), vec3(0.64, 0.59, 0.52), 0.35 + 0.65 * fine);
  vec3 crackDark = vec3(0.042, 0.030, 0.024);
  vec3 panCol    = mix(panCrust, crackDark, ck.x * 0.94);
  panCol         = mix(panCol, vec3(0.75, 0.71, 0.64), ck.y * 0.30);

  // Band 1: Runoff shelf (warm iron-ochre clay with pale calcic sheet-wash streaks & finer crazing)
  float washStreaks = ridge2(ROT_GIL * q * vec2(1.8, 0.65) + vec2(1.4 * fb2(q * 0.6), 0.0));
  vec3 shelfClay  = mix(vec3(0.42, 0.22, 0.12), vec3(0.58, 0.36, 0.21), fine);
  vec3 siltStreak = vec3(0.66, 0.55, 0.43);
  vec3 shelfCol   = mix(shelfClay, siltStreak, band(0.56, 0.86, washStreaks) * 0.44);
  shelfCol        = mix(shelfCol, crackDark, ck.x * 0.58);

  // Band 2: Raised calcareous puff mound (deep terracotta-ochre friable self-mulching clay + fine calcic grit & gibber)
  vec3 puffClay = mix(vec3(0.32, 0.130, 0.064), vec3(0.50, 0.23, 0.112), 0.50 * fine + 0.50 * crumb);
  float crumbCrack = 1.0 - band(0.08, 0.36, ridge2(q * 7.2 + vec2(3.1, -2.4)));
  float fineGrit = vnoise(q * 42.0 + vec2(-4.1, 7.2));
  float calcFleck = band(0.76, 0.90, vnoise(q * 19.0 + vec2(3.1, 9.2)) * fineGrit) * mFade;
  float gibFleck  = band(0.74, 0.89, vnoise(q * 15.0 + vec2(-8.4, 2.7)) * (1.0 - fineGrit)) * mFade;
  vec3 moundCol = puffClay * (0.78 + 0.36 * grit) * (1.0 - 0.28 * crumbCrack * mFade);
  moundCol      = mix(moundCol, vec3(0.68, 0.62, 0.52), calcFleck * 0.62);
  moundCol      = mix(moundCol, vec3(0.11, 0.068, 0.052), gibFleck * 0.68);

  vec3 clayCol = mix(panCol, shelfCol, band(0.26, 0.42, bVal));
  clayCol      = mix(clayCol, moundCol, band(0.60, 0.76, bVal));

  // Basal saltbush root-collar apron: wind-trapped pale dry leaf litter, fallen twigs & dark organic humus
  // grounding every shrub root visibly into the gilgai shelf & puff mound!
  if (litterApron > 0.01) {
    float twigMat = ridge2(q * 16.0 + vec2(3.4, -2.1));
    vec3 dryLitter = mix(vec3(0.24, 0.17, 0.11), vec3(0.44, 0.37, 0.26), 0.55 * grit + 0.45 * twigMat);
    clayCol = mix(clayCol, dryLitter, sat(litterApron * 0.78));
  }

  // Seamless far-field alluvial shrubland continuity calibrated to match DDA saltbush + clay average luminance
  float distCam = length(q - vec2(0.0, 20.0));
  float farPlain = band(80.0, 140.0, distCam) * plainM;
  float farShrubD = band(0.36, 0.72, bVal) * band(0.34, 0.74, fb2(q * 0.38 + vec2(5.1, -2.3)));
  vec3 farBushCol = mix(vec3(0.24, 0.30, 0.27), vec3(0.34, 0.24, 0.13), band(0.42, 0.76, fb2(q * 0.08 + vec2(1.0, 4.0)) + 0.25 * openAmt));
  clayCol = mix(clayCol, farBushCol, farShrubD * farPlain * 0.55);

  // Distant stratified flat-topped red-ochre gibber mesas & breakaway escarpments (zero gilgai!)
  float mesaMask = (1.0 - plainM) * band(1.8, 8.5, p.y);
  float mesaStrata = ridge2(vec2(q.x * 0.025, p.y * 0.58 + 0.45 * fb2(q * 0.035)));
  float mesaVarnish = ridge2(vec2(q.x * 0.065 + q.y * 0.03, p.y * 0.08));
  vec3 mesaRed = mix(vec3(0.34, 0.12, 0.06), vec3(0.62, 0.27, 0.12), mesaStrata);
  mesaRed *= (0.76 + 0.32 * mesaVarnish);
  vec3 talusOchre = mix(vec3(0.42, 0.20, 0.10), vec3(0.56, 0.30, 0.15), fine);
  vec3 rangeCol = mix(talusOchre, mesaRed, band(0.42, 0.84, mesaMask));
  clayCol = mix(clayCol, rangeCol, (1.0 - plainM) * 0.94);

  // Crisp micro-normals: sharp clay cracks on pans, earthy friable crumbs on mounds
  float epsC = 0.014;
  if (mFade > 0.02 && (panW + 0.32 * shelfW) > 0.05) {
    float cx = clayCrackField(q + vec2(epsC, 0.0), panW + 0.32 * shelfW).x - ck.x;
    float cz = clayCrackField(q + vec2(0.0, epsC), panW + 0.32 * shelfW).x - ck.x;
    N = normalize(N + vec3(cx, 0.0, cz) * (5.2 * mFade));
  }
  float c1 = vnoise(q * 18.0) - 0.5;
  float c2 = vnoise(q * 18.0 + vec2(5.1, -3.7)) - 0.5;
  N = normalize(N + vec3(c1, 0.0, c2) * (0.42 * moundW + 0.18 * shelfW) * mFade);

  albedo = clayCol;
  rough = mix(0.68, 0.92, moundW);
  rough = mix(rough, 0.96, ck.x);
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

bool rayStem(vec3 ro, vec3 rd, vec3 a, vec3 b, float r0, float r1, float lo, float hi,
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
  if (length(pt - cp) > mix(r0, r1, h / L) * 1.15) return false;
  bestT = at;
  bestN = normalize(pt - cp);
  return true;
}

// Explicit gnarled dryland saltbush & bluebush intersection:
// Crooked pale-grey woody basal trunks + 5-6 irregular offset knobby foliage branch-tip pads
// with crisp scurfy micro-silhouette breakup and real sky gaps (never smooth fuzzy balls!).
bool intersectSaltbush(vec3 ro, vec3 rd, vec3 rootPos, Saltbush S, float wind, float openAmt,
                       float tNear, float tFar, bool refMode, float lodW,
                       out float hitT, out vec3 hitN, out vec3 hitCol, out float hitOcc, out bool hitWood, out float cov) {
  hitT = tFar;
  hitN = vec3(0.0, 1.0, 0.0);
  hitCol = vec3(0.32);
  hitOcc = 0.7;
  hitWood = false;
  cov = 0.0;

  // 1. Flared gnarled root-collar crown & crooked woody stems rooted deeply (-0.08 m) into the gilgai clay
  bool stemFound = false;
  if (lodW < 0.85 && S.bandId >= 1 && S.pheno != 1) {
    // Gnarled basal woody root-stock collar emerging directly out of the shelf/mound soil
    float collarR = (S.bandId == 2) ? 0.052 : 0.036;
    vec3 collarA = rootPos + vec3(0.0, -0.09, 0.0);
    vec3 collarB = rootPos + vec3(S.lean.x * 0.06, S.height * 0.16, S.lean.y * 0.06);
    if (rayStem(ro, rd, collarA, collarB, collarR, collarR * 0.62, tNear, tFar, hitT, hitN)) {
      stemFound = true;
    }

    int nStems = (S.pheno == 3) ? 5 : (S.bandId == 2 ? 4 : 3);
    for (int k = 0; k < 5; k++) {
      if (k >= nStems) break;
      float K = float(k);
      float phi = S.seed * TAU * 3.0 + K * 1.95 + 0.65 * hash12(vec2(S.instId * 29.0, K));
      vec2 dir = vec2(cos(phi), sin(phi));
      float hScale = (S.pheno == 3) ? (0.68 + 0.24 * hash12(vec2(K, S.seed * 11.0)))
                                    : (0.48 + 0.22 * hash12(vec2(K, S.seed * 17.0)));
      // Exposed woody root-flare buttress anchoring into the gilgai clay
      vec3 rootButt = rootPos + vec3(dir.x * (0.08 + 0.07 * S.vigor), -0.05, dir.y * (0.08 + 0.07 * S.vigor));
      vec3 baseP = collarB * 0.75 + rootPos * 0.25 + vec3(dir.x * 0.03, 0.0, dir.y * 0.03);
      vec3 midP  = rootPos + vec3(dir.x * S.radius * 0.36 + S.lean.x * S.height * 0.18,
                                  S.height * hScale * 0.52,
                                  dir.y * S.radius * 0.36 + S.lean.y * S.height * 0.18);
      vec3 tipP  = rootPos + vec3(dir.x * S.radius * 0.74 + S.lean.x * S.height * 0.42 + dir.y * 0.12 * S.radius,
                                  S.height * hScale,
                                  dir.y * S.radius * 0.74 + S.lean.y * S.height * 0.42 - dir.x * 0.12 * S.radius);
      float rBase = (S.bandId == 2) ? 0.027 : 0.019;
      if (rayStem(ro, rd, rootButt, baseP, rBase * 1.15, rBase * 0.85, tNear, tFar, hitT, hitN)) stemFound = true;
      if (rayStem(ro, rd, baseP, midP, rBase, rBase * 0.66, tNear, tFar, hitT, hitN)) stemFound = true;
      if (rayStem(ro, rd, midP, tipP, rBase * 0.64, rBase * 0.25, tNear, tFar, hitT, hitN)) stemFound = true;
    }
    if (stemFound) {
      hitWood = true;
      // Darken woody bark near the root collar for grounded soil contact
      vec3 wp = ro + rd * hitT;
      float rootDark = 0.55 + 0.45 * band(0.0, 0.22, wp.y - rootPos.y);
      hitCol = mix(vec3(0.22, 0.19, 0.16), vec3(0.40, 0.37, 0.33), S.seed) * rootDark;
      hitOcc = 0.45 + 0.35 * rootDark;
      cov = 1.0;
    }
  }

  // 2. Knobby irregular multi-cluster scurfy chenopod foliage pads (lower basal skirt + airy upper sprays)
  float span = min(tFar, hitT) - tNear;
  if (span <= 0.004) return stemFound;

  int nSteps = refMode ? 18 : 13;
  float ds = span / float(nSteps);
  float trans = 1.0;
  float wSum = 0.0, tAcc = 0.0, oAcc = 0.0;
  vec3 nAcc = vec3(0.0), cAcc = vec3(0.0);

  int nPads = (S.pheno == 3) ? 4 : (S.pheno == 1) ? 7 : 8;
  float padBaseLift = (S.pheno == 1) ? 0.02 : (S.pheno == 2) ? 0.07 : 0.15;

  for (int k = 0; k < 18; k++) {
    if (k >= nSteps) break;
    float tk = tNear + (float(k) + 0.38) * ds;
    vec3 p = ro + rd * tk;
    vec3 rel = p - rootPos;
    float hNorm = rel.y / max(S.height, 0.08);
    if (hNorm < padBaseLift * 0.35 || hNorm > 1.12) continue;

    vec2 sway = vec2(0.84, -0.54) * (wind * 0.24 * S.height * sq(sat(hNorm)));
    vec3 qLoc = vec3(rel.x - S.lean.x * rel.y * 0.45 - sway.x,
                     rel.y,
                     rel.z - S.lean.y * rel.y * 0.45 - sway.y);

    float maxPad = -1.0;
    vec3 bestPadN = vec3(0.0, 1.0, 0.0);
    float padOuter = 0.5;
    for (int m = 0; m < 8; m++) {
      if (m >= nPads) break;
      float M = float(m);
      float aPad = S.instId * TAU * 3.0 + M * 2.39996 + 0.52 * hash12(vec2(S.seed * 17.0, M));
      float rFrac = (m == 0 && S.pheno != 3) ? 0.14 : (0.34 + 0.42 * hash12(vec2(M, S.instId * 41.0)));
      float yFrac = mix(padBaseLift + 0.18, 0.86, hash12(vec2(S.seed * 31.0 + M * 3.7, S.instId * 13.0)));
      vec3 padC = vec3(cos(aPad) * S.radius * rFrac, S.height * yFrac, sin(aPad) * S.radius * rFrac);
      // Asymmetric flattened wind-pruned dryland leaf sprays (never uniform round balls!)
      float rx = S.radius * (0.28 + 0.16 * hash12(vec2(M * 5.1, S.seed * 23.0)));
      float ry = S.height * (0.20 + 0.10 * hash12(vec2(S.instId * 19.0, M * 2.9)));
      vec3 padR = vec3(rx, ry, rx * (0.85 + 0.30 * hash12(vec2(M * 3.3, S.seed * 41.0))));
      if (S.pheno == 1) padR.xz *= 1.18;

      vec3 dP = (qLoc - padC) / padR;
      float occ = 1.0 - dot(dP, dP);
      if (occ > maxPad) {
        maxPad = occ;
        bestPadN = dP / padR;
        padOuter = sat(0.45 * length(qLoc.xz) / max(S.radius, 0.1) + 0.55 * hNorm);
      }
    }
    if (maxPad < -0.30) continue;

    // Ultra-crisp multi-frequency scurfy chenopod leaf-sprig texture & lacy sky-gap cutout
    float lf1 = vnoise(qLoc.xz * 26.0 + vec2(S.instId * 19.0, qLoc.y * 24.0));
    float lf2 = vnoise(qLoc.xy * 54.0 + vec2(qLoc.z * 48.0, S.seed * 31.0));
    float lf3 = vnoise(vec2(atan(qLoc.z, qLoc.x + 1e-4) * 11.0 + S.seed * 17.0, hNorm * 16.0));
    float leafField = 0.40 * lf1 + 0.38 * lf2 + 0.22 * lf3;
    float thresh = mix(0.55, 0.38, lodW);
    float shell = maxPad + 1.12 * (leafField - thresh);

    if (shell > 0.05) {
      float sigma = mix(28.0, 6.8, lodW) * shell / max(S.radius, 0.24);
      float dAlpha = 1.0 - exp(-sigma * ds);
      float w = trans * dAlpha;

      vec3 microN = vec3(vnoise(p.xz * 44.0) - 0.5, 0.45 * (lf2 - 0.5), vnoise(p.xz * 44.0 + 8.3) - 0.5);
      vec3 nL = normalize(normalize(bestPadN + vec3(0.0, 0.35, 0.0)) + 1.48 * microN);

      vec3 cL = saltbushColor(S.pheno, S.seed, padOuter, openAmt) * (0.52 + 0.90 * leafField);

      tAcc += w * tk; nAcc += w * nL; cAcc += w * cL; oAcc += w * sat(0.18 + 0.82 * padOuter);
      wSum += w;
      trans *= (1.0 - dAlpha);
      if (trans < 0.04) break;
    }
  }

  float leafCov = sat(1.0 - trans);
  if (leafCov > 0.26 && wSum > 1e-4) {
    float leafT = tAcc / wSum;
    if (!stemFound || leafT < hitT) {
      hitT = leafT;
      hitN = normalize(nAcc);
      hitCol = cAcc / wSum;
      hitOcc = oAcc / wSum;
      hitWood = false;
      // Crisp alpha cutout near camera, coverage-preserving partial opacity at distance
      cov = (lodW < 0.30) ? smoothstep(0.26, 0.52, leafCov) : leafCov;
      return true;
    }
  }
  return stemFound;
}

struct BushHit {
  bool  hit;
  float t;
  vec3  normal;
  vec3  albedo;
  float occl;
  float cov;
  int   bandId;
  int   pheno;
  float instId;
  bool  isWood;
  float lodW;
};

BushHit traceSaltbush(vec3 ro, vec3 rd, float maxT, float phase, float openAmt, bool refMode) {
  BushHit B;
  B.hit = false; B.t = maxT; B.normal = vec3(0.0, 1.0, 0.0); B.albedo = vec3(0.0);
  B.occl = 1.0; B.cov = 0.0; B.bandId = 0; B.pheno = 0; B.instId = 0.0; B.isWood = false; B.lodW = 0.0;

  float lodNear = refMode ? 52.0 : 24.0;
  float lodFar  = refMode ? 96.0 : 62.0;
  float tLim = min(maxT, 118.0);
  if (ro.y > 14.0 && rd.y >= 0.0) return B;
  if (tLim <= 0.05) return B;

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
  int maxCells = refMode ? 76 : 60;

  for (int stepIdx = 0; stepIdx < 76; stepIdx++) {
    if (stepIdx >= maxCells || tCell >= min(tLim, B.t)) break;

    Saltbush S = getSaltbush(cell);
    if (S.vigor > 0.001) {
      float rootY = height(S.rootXZ);
      vec3 rootPos = vec3(S.rootXZ.x, rootY, S.rootXZ.y);
      vec3 domC = rootPos + vec3(S.lean.x * S.height * 0.25, 0.50 * S.height, S.lean.y * S.height * 0.25);
      vec3 domR = vec3(S.radius * 1.15, S.height * 0.62, S.radius * 1.15);

      float e0, e1;
      if (rayEllipsoid(ro, rd, domC, domR, e0, e1)) {
        float tNear = max(0.05, e0);
        float tFar  = min(min(tLim, B.t), e1);
        if (tFar > tNear) {
          float lodW = band(lodNear, lodFar, tNear);
          float wind = outbackWind(S.rootXZ, phase);
          float hT, hO, hCov;
          vec3 hN, hC;
          bool hWood;
          if (intersectSaltbush(ro, rd, rootPos, S, wind, openAmt, tNear, tFar, refMode, lodW,
                                hT, hN, hC, hO, hWood, hCov)) {
            float farFade = 1.0 - band(86.0, 118.0, hT);
            float effCov = hCov * farFade;
            if (hT < B.t && effCov > 0.14) {
              B.hit = true; B.t = hT; B.normal = hN; B.albedo = hC; B.occl = hO;
              B.cov = effCov; B.bandId = S.bandId; B.pheno = S.pheno;
              B.instId = S.instId; B.isWood = hWood; B.lodW = lodW;
            }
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
  return B;
}

// Local shrub cast shadow + basal root-collar AO + trapped leaf-litter apron on gilgai shelves
vec3 saltbushShadowAndContact(vec3 p, vec3 sun) {
  float sh = 1.0;
  float contact = 1.0;
  float litter = 0.0;
  vec2 baseCell = floor((ROT_DDA * p.xz) / CELL);
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      Saltbush S = getSaltbush(baseCell + vec2(float(i), float(j)));
      if (S.vigor <= 0.001) continue;
      vec2 rel = p.xz - S.rootXZ;
      float r2 = dot(rel, rel);
      // Tight dark root-collar shadow + broader drip-line contact AO
      float tightRoot = exp(-r2 / (0.14 * S.radius * S.radius + 0.01));
      float dripAO    = exp(-r2 / (0.72 * S.radius * S.radius + 0.03));
      contact = min(contact, 1.0 - 0.52 * tightRoot - 0.32 * dripAO);
      // Organic wind-trapped dry saltbush leaf-litter & twig apron around root base
      float apronNoise = 0.65 + 0.70 * vnoise(p.xz * 7.5 + S.rootXZ);
      litter = max(litter, exp(-r2 / (0.85 * S.radius * S.radius + 0.04)) * apronNoise);

      float rootY = height(S.rootXZ);
      vec3 domC = vec3(S.rootXZ.x + S.lean.x * S.height * 0.25, rootY + 0.50 * S.height,
                       S.rootXZ.y + S.lean.y * S.height * 0.25);
      vec3 domR = vec3(S.radius * 0.96, S.height * 0.52, S.radius * 0.96);
      float e0, e1;
      if (rayEllipsoid(p + vec3(0.0, 0.03, 0.0), sun, domC, domR, e0, e1)) {
        float chord = max(0.0, e1 - max(0.02, e0));
        sh *= exp(-chord * (S.pheno == 3 ? 0.90 : 1.50));
      }
    }
  }
  return vec3(sat(sh), sat(contact), sat(litter));
}

vec3 instanceColor(float id) {
  float h = fract(id * 11.618034);
  return clamp(0.52 + 0.45 * cos(TAU * h + vec3(0.0, 2.094, 4.188)), 0.06, 0.98);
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
  if (lightMode == 1)      sun = normalize(vec3(-0.62, 0.56, -0.55));
  else if (lightMode == 2) sun = normalize(vec3(-0.89, 0.13, -0.44));
  else if (lightMode == 3) sun = normalize(vec3(0.18, 0.19, -0.96));
  else if (uLight == 1)    sun = normalize(vec3(-0.28, 0.90, -0.34));

  vec3 sunCol = neutral          ? vec3(1.55)
              : lightMode == 2   ? vec3(2.48, 1.54, 0.84)
              : lightMode == 3   ? vec3(2.26, 1.70, 1.16)
              : uLight == 1      ? vec3(1.92, 1.88, 1.78)
                                 : vec3(2.30, 1.78, 1.22);
  vec3 skyAmb = neutral          ? vec3(0.32)
              : lightMode == 2   ? vec3(0.18, 0.27, 0.44)
                                 : vec3(0.24, 0.34, 0.48);
  vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.32, 0.19, 0.10);

  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 56.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }

  int maxSteps = uReference ? 740 : 560;
  float stepMul = uReference ? 0.48 : 0.86;
  for (int i = 0; i < 740; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && v.y >= 0.0) { t = FAR + 1.0; break; }
    float gap = p.y - height(p.xz);
    if (gap <= 0.0) { hit = true; break; }
    lo = t;
    float hitEps = max(0.004, t * 0.0010);
    float minStep = max(0.42 * hitEps, t * 0.0052 * band(50.0, 130.0, t) * band(0.06, 0.28, gap));
    float bound = gap / (0.20 + max(0.0, -v.y) + (uReference ? 2.1 : 1.45) * length(v.xz));
    t += max(minStep, min(bound * stepMul, max(0.34, t * 0.048)));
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
    float e = max(0.012, footprint * 0.72);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    vec3 sc = (t < 88.0) ? saltbushShadowAndContact(p, sun) : vec3(1.0, 1.0, 0.0);

    vec3 albedo;
    float rough, crackVis;
    terrainMaterial(p, normal, footprint, openAmt, sc.z, albedo, rough, crackVis);

    float vis = 1.0;
    float reach = 0.06;
    vec3 shOrg = p + normal * 0.03;
    for (int i = 0; i < 36; i++) {
      vec3 a = shOrg + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 7.5 * g / reach);
      if (vis < 0.01 || reach > 70.0) break;
      reach += clamp(g * 0.55, 0.04 + 0.02 * reach, 0.45 + 0.16 * reach);
    }
    vis = sat(vis) * sc.x;
    float contactAO = sc.y;

    float nd = max(dot(normal, sun), 0.0);
    float crackAO = (1.0 - 0.68 * crackVis) * contactAO;
    vec3 illum = (skyAmb * (0.46 + 0.54 * normal.y) + bounceCol * (0.50 - 0.50 * normal.y)) * crackAO
               + sunCol * nd * vis * (1.0 - 0.48 * crackVis);
    vec3 groundCol = albedo * illum;

    vec3 hV = normalize(sun - v);
    float specPow = mix(42.0, 14.0, rough);
    float specGain = mix(0.24, 0.05, rough);
    groundCol += sunCol * pow(max(dot(normal, hV), 0.0), specPow) * vis * band(0.0, 0.12, nd) * specGain;

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.75, 0.65, 0.55), sky(vec3(v.x, 0.03, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.88, 0.60);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    color = mix(groundCol, fogCol, haze);

    if (uDebug == 1) {
      float plainM = alluvialPlainMask(q);
      vec2 g = gilgaiField(q);
      int bId = ecoBand(g.x);
      vec3 bCol = (bId == 0) ? vec3(0.14, 0.30, 0.78)
                : (bId == 1) ? vec3(0.90, 0.68, 0.16)
                             : vec3(0.14, 0.74, 0.42);
      bCol = mix(vec3(0.55, 0.34, 0.24), bCol, plainM); // distant mesa rock clearly distinct from alluvial gilgai
      bCol = mix(bCol, vec3(0.10, 0.96, 0.96), crackVis * 0.92);
      float iso = ((1.0 - band(0.0, 0.018, abs(g.x - 0.32))) + (1.0 - band(0.0, 0.018, abs(g.x - 0.66)))) * plainM;
      bCol = mix(bCol, vec3(0.98, 0.98, 0.98), sat(iso) * 0.75);
      color = bCol * (0.55 + 0.45 * sat(nd + 0.25));
    } else if (uDebug == 2) {
      float plainM = alluvialPlainMask(q);
      vec2 g = gilgaiField(q);
      float reliefTone = 0.24 + 0.32 * g.x * plainM;
      vec3 base = vec3(reliefTone * 0.95, reliefTone * 0.92, reliefTone * 0.88);
      float iso = ((1.0 - band(0.0, 0.018, abs(g.x - 0.32))) + (1.0 - band(0.0, 0.018, abs(g.x - 0.66)))) * plainM;
      float contour = 1.0 - band(0.0, 0.055, abs(fract(p.y * 2.0) - 0.5));
      base = mix(base, vec3(0.08, 0.10, 0.12), crackVis * 0.65);
      base = mix(base, vec3(0.96, 0.96, 0.96), sat(iso) * 0.85);
      base = mix(base, vec3(0.65, 0.72, 0.82), contour * 0.28);
      color = base * (0.58 + 0.42 * sat(nd + 0.25));
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.06, 0.08, 0.11);
  }

  BushHit B = traceSaltbush(eye, v, terrainT, phase, openAmt, uReference);
  if (B.hit) {
    vec3 pos = eye + v * B.t;
    float wrapDiff = sat((dot(B.normal, sun) + 0.42) / 1.42);

    float sh = 1.0;
    for (int j = 1; j <= 5; j++) {
      float r = float(j * j) * 0.78;
      vec3 a = pos + sun * r;
      if (a.y < height(a.xz)) { sh = 0.22; break; }
    }
    sh *= mix(0.60, 1.0, B.occl);

    float rimFres = pow(max(1.0 - max(dot(B.normal, -v), 0.0), 1e-6), 2.8);
    float velvet = B.isWood ? 0.0 : (rimFres * (B.pheno <= 1 ? 0.30 : 0.16) * (0.35 + 0.65 * sh));
    vec3 velvetTint = neutral ? vec3(0.65) : vec3(0.76, 0.84, 0.82);

    float backLit = pow(max(sat(dot(v, sun) * 0.55 + 0.45), 1e-6), 3.2);
    float sssGain = (lightMode == 3) ? 1.10 : 0.44;
    vec3 sss = B.albedo * (neutral ? vec3(0.40) : vec3(1.18, 1.12, 0.76)) * backLit * (0.30 + 0.70 * sh) * sssGain * (B.isWood ? 0.0 : 1.0);

    vec3 amb = skyAmb * (0.50 + 0.50 * B.normal.y) * B.occl + bounceCol * (0.50 - 0.50 * B.normal.y) * 0.85;
    vec3 bushCol = B.albedo * (amb + sunCol * sh * (0.12 + 0.88 * wrapDiff) * B.occl) + velvetTint * velvet * sunCol * 0.42 + sss;

    float haze = 1.0 - exp(-B.t / HAZE);
    vec3 fogCol = mix(vec3(0.75, 0.65, 0.55), sky(vec3(v.x, 0.03, v.z), sun, neutral ? 1.0 : 0.0, phase) * 0.88, 0.60);
    if (neutral) fogCol = vec3(dot(fogCol, vec3(0.2126, 0.7152, 0.0722)));
    bushCol = mix(bushCol, fogCol, haze);

    if (uDebug == 1) {
      vec3 bCol = (B.bandId == 0) ? vec3(0.32, 0.58, 0.96)
                : (B.bandId == 1) ? vec3(0.98, 0.76, 0.22)
                                  : vec3(0.18, 0.90, 0.52);
      if (B.isWood) bCol *= 0.46;
      bushCol = bCol * (0.48 + 0.52 * B.occl);
    } else if (uDebug == 2) {
      vec3 iCol = instanceColor(B.instId);
      if (B.isWood) iCol *= 0.36;
      bushCol = iCol * (0.50 + 0.50 * B.occl);
    }

    color = mix(color, bushCol, B.cov);
  }

  if (uDebug == 0) {
    color = aces(color * 1.06);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }

  fragColor = vec4(outCol, 1.0);
}
