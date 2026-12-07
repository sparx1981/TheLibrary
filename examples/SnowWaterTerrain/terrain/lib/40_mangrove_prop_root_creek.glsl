#version 300 es
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT):
//   https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT):
//   https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Intertidal creek bathymetry, saline elevation-band recruitment model, branching prop-root arch
// geometry, and mirror-water reflection traversal are original derivations for this study.
precision highp float;
precision highp int;

// Tropical red-mangrove (Rhizophora) tidal creek at golden low tide:
// instanced branching prop-root arches rooted across saline intertidal elevation bands,
// glistening exposed mudbanks, and mirror-calm brackish creek water reflecting root vaults & canopies.
// World coordinates in metres; +Y up; low-tide water plane at y = 0.00 m.
//
// Uniforms (uResolution alone renders the hero frame):
//   uView      : 0=hero skiff-level creek vista, 1=close-up on branching prop-root arches & mudbank,
//                2=reverse look downstream around creek bend
//   uCamMode   : 1=macro close-up (aliases uView==1 when uView==0 and no custom uEye/uTarget)
//   uEye,uTarget: custom world camera in metres when distinct
//   uSlide     : lateral camera offset in metres
//   uLight     : 0=warm golden-hour estuary sun, 1=high tropical midday, 2=low grazing side light
//   uLightMode : 0=hero, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug     : 0=beauty, 1=inundation depth vs saline recruitment elevation bands & tidal contours,
//                2=prop-root arch hierarchy (primary/secondary forks), instance IDs & root anchors
//   uTime      : elapsed seconds (3.0 s seamless capillary-ripple & humid breeze loop)
//   uReference : finer terrain/water traversal & extended secondary prop-root forks + mirror reflections
uniform vec2 uResolution;
uniform float uTime, uSlide, uOpen;
uniform int uView, uLight, uDebug, uLightMode, uCamMode;
uniform bool uReference;
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// David Hoskins, Hash without Sine (MIT)
float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}
vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}
vec3 hash32(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yxz + 33.33);
  return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);
float fbm4(vec2 p) {
  return 0.52 * vnoise(p) + 0.26 * vnoise(ROT * p * 2.03 + 17.1) +
         0.14 * vnoise(p * 4.19 - 8.3) + 0.08 * vnoise(ROT * p * 8.37 + 3.1);
}
float fbm3(vec2 p) {
  return 0.56 * vnoise(p) + 0.29 * vnoise(ROT * p * 2.05 + 11.7) +
         0.15 * vnoise(p * 4.13 - 5.2);
}

// Scene scale & elevation constants (metres, +Y up, low-tide water level = 0.00 m)
const float UNIT = 4.5;
const float FAR = 760.0;
const float SLOPE = 2.4;
const float HAZE = 480.0;
const float WATER_Y = 0.0;
const float HIGH_TIDE_Y = 0.44;
const float WDEPTH = 0.46;
const float TREE_CELL = 4.6;

// Camera presets: world Y added on top of max(height, WATER_Y) when uEye == uTarget
const vec3 EYE_HERO = vec3(-1.4, 2.05, -20.5);
const vec3 LOOK_HERO = vec3(2.4, 1.65, 22.0);
const vec3 EYE_CLOSE = vec3(1.8, 1.35, -7.8);
const vec3 LOOK_CLOSE = vec3(7.6, 1.25, 2.8);
const vec3 EYE_REV = vec3(4.5, 2.65, 44.0);
const vec3 LOOK_REV = vec3(-1.5, 1.25, -14.0);
const vec3 SUN_HERO = vec3(-0.74, 0.26, 0.62);

// Sinuous tidal mangrove creek channel with a broad exposed low-tide mud pointbar & side rills
float creekDistance(vec2 p, out float sideRill, out float bankSide) {
  vec2 wp = p + vec2(2.0 * (fbm3(p * 0.042) - 0.5), 1.8 * (fbm3(p * 0.038 + 6.4) - 0.5));
  // Main sinuous creek axis winding gently from foreground around a right-hand bend then opening to estuary
  float axis = 5.8 * sin(wp.y * 0.052 + 0.35) + 2.4 * sin(wp.y * 0.115 - 0.9);
  float dx = wp.x - axis;
  bankSide = dx; // >0 is the right-hand accreting mud pointbar
  // Channel widens gracefully toward distant estuarine bay (z > 120 m)
  float halfW = 4.6 + 1.4 * sin(wp.y * 0.068 + 1.1) + 18.0 * band(95.0, 240.0, wp.y);
  float mainCh = abs(dx) / halfW;

  // Shallow intertidal side tributary creek branching right behind the foreground mudbank
  float branchAxis = wp.y - (26.0 + 0.36 * wp.x + 3.2 * sin(wp.x * 0.11));
  float branch = abs(branchAxis) / (2.4 + 0.06 * max(0.0, wp.x)) + band(3.0, -4.0, dx) * 1.4;
  // Secondary drainage rills incised across exposed intertidal mudbars
  float rillPhase = wp.y * 0.42 + 2.2 * sin(wp.x * 0.24);
  sideRill = abs(fract(rillPhase * 0.16) - 0.5) * 2.0;

  return min(mainCh, branch + 0.18);
}

// Fine tidal current ripples & silt micro-bars shared identically above AND below clear shallows
float mudRippleField(vec2 p) {
  vec2 q = p + 0.85 * vec2(fbm3(p * 0.35) - 0.5, fbm3(p * 0.35 + 4.2) - 0.5);
  float r1 = sin(q.x * 3.8 + q.y * 1.1 + 1.6 * vnoise(q * 0.95));
  float r2 = sin(q.x * 7.6 - q.y * 2.3 + 2.0 * vnoise(q * 1.8 + 3.1)) * 0.42;
  return (r1 + r2) * 0.016;
}

// Estuarine bathymetry & saline elevation bands (metres relative to WATER_Y = 0.00 m)
float height(vec2 p) {
  float rill, bankSide;
  float cd = creekDistance(p, rill, bankSide);

  // Broad, gently shelving submerged mud toe (strongest on the right-hand accreting pointbar!)
  // Thalweg (-1.02 m) -> shallow submerged mud apron (-0.30..0.00 m) -> irregular wet mudbank (0.00..0.38 m) -> terrace
  float rightApron = band(-1.5, 4.5, bankSide);
  float cdToe = cd + 0.28 * (fbm4(p * 0.13 + vec2(1.7, -3.4)) - 0.46) +
                0.12 * (fbm3(p * 0.34 + vec2(-2.1, 5.2)) - 0.5);
  // Gently graded submerged mud shelf so waterline is a wide irregular mud-to-shallows gradient, never a hard cut
  float shelfSpan = mix(1.38, 1.72, rightApron);
  float channelProfile = -1.02 +
                         0.80 * band(0.24, 0.92, cdToe) +
                         0.44 * band(0.68, shelfSpan, cdToe) +
                         0.94 * band(shelfSpan - 0.24, shelfSpan + 1.15, cdToe);

  // Scalloped low-tide mud tongues, shallow silt bars & intertidal drainage runnels crossing y = 0.00 m
  float barNoise = 0.24 * (fbm4(p * 0.068 + vec2(2.3, -1.7)) - 0.44) +
                   0.10 * (fbm3(p * 0.22 + vec2(6.1, 2.8)) - 0.5) * band(0.42, 1.55, cd);
  float mudRill = (1.0 - band(0.05, 0.30, rill)) * 0.09 * band(0.62, 1.65, cd) * (1.0 - band(1.85, 2.75, cd));
  float ripples = mudRippleField(p) * band(0.35, 0.85, cd) * (1.0 - band(1.65, 2.45, cd));
  float microMud = 0.065 * fbm3(p * 0.42) + ripples - mudRill;

  // Gentle inland supratidal rise away from creek + distant hazy coastal headland hills (+Z & -Z)
  float inlandBerm = 1.45 * band(2.2, 5.2, cd) * (0.65 + 0.55 * fbm3(p * 0.028));
  float estuaryOpen = band(125.0, 265.0, p.y) * (1.0 - band(28.0, 115.0, abs(p.x - 10.0)));
  float farHills = band(235.0, 560.0, p.y) * (36.0 * sq(fbm3(p * 0.0055 + 2.1)) + 16.0 * fbm3(p * 0.012));
  farHills *= 0.45 + 0.55 * band(35.0, 150.0, abs(p.x - 18.0));
  float southHills = band(-130.0, -440.0, p.y) * (30.0 * sq(fbm3(p * 0.0062 + 7.4)) + 12.0 * fbm3(p * 0.014));

  float h = channelProfile + barNoise + microMud + inlandBerm - 0.85 * estuaryOpen + farHills + southHills;
  return h;
}

// High-contrast categorical palette for per-instance diagnostics
vec3 categoricalHue(float h) {
  float a = h * TAU;
  return clamp(0.52 + 0.44 * cos(a + vec3(0.0, 2.094, 4.189)), 0.0, 1.0);
}

// ============================================================================
// SALINE ELEVATION-BAND MANGROVE RECRUITMENT & INSTANCE MODEL
// ============================================================================
float recruitmentSuitability(float elev) {
  // Pioneers tolerate shallow low-tide inundation (-0.14..0.06 m) via tall stilt roots;
  // optimal red-mangrove (Rhizophora) recruitment band sits at +0.06..1.15 m;
  // inland back-mangrove canopy continues gently into upper berm up to ~1.95 m so banks stay lush.
  float wetEdge = band(-0.14, 0.14, elev);
  float dryEdge = 1.0 - band(1.22, 2.05, elev);
  return wetEdge * dryEdge;
}

struct MangroveInst {
  bool valid;
  vec2 cellId;
  float seed;
  vec2 root;
  float base;         // mud elevation at tree root (m)
  float stiltH;       // height of elevated trunk collar above mud (m)
  float stiltSpread;  // radial reach of arching prop-root skirt (m)
  float totalH;       // total tree height above mud (m)
  float crownR;       // lush tropical canopy radius (m)
  float zoneFrac;     // 0 = creekside wading fringe (tall wide stilts), 1 = upper saline terrace
  vec3 leafCol;
  vec3 barkDry;
  vec3 barkWet;
};

MangroveInst getMangrove(vec2 id) {
  MangroveInst mg;
  mg.valid = false;
  vec3 rnd = hash32(id + vec2(43.7, 19.3));
  vec2 root = (id + 0.15 + 0.70 * rnd.xy) * TREE_CELL;

  // Keep camera boat-channel sightlines clear around hero, close, and reverse eyes
  float camClear = band(5.5, 10.5, length(root - EYE_HERO.xz)) *
                   band(3.2, 6.2, length(root - EYE_CLOSE.xz)) *
                   band(5.0, 9.5, length(root - EYE_REV.xz));
  if (camClear <= 0.02) return mg;

  float base = height(root);
  float suit = recruitmentSuitability(base);
  if (suit <= 0.04) return mg;

  // Slight organic clumpiness along mudbars & creek bends
  float patchD = 0.56 + 0.44 * fbm3(root * 0.045 + 3.2);
  float prob = sat(suit * patchD * camClear * 0.94);
  if (rnd.z >= prob) return mg;

  mg.valid = true;
  mg.cellId = id;
  mg.seed = hash12(id + vec2(113.2, 67.9));
  mg.root = root;
  mg.base = base;

  // Physiological zonation across the saline elevation band:
  // Creekside fringe (-0.12..0.48 m) -> tall, wide-striding prop-root arch cathedrals wading into creek;
  // Upper saline terrace (0.50..1.35 m) -> taller canopy, tighter shorter stilts.
  mg.zoneFrac = sat((base + 0.12) / 1.15);
  float age = 0.38 + 0.62 * mg.seed;
  mg.stiltH = mix(1.78, 0.78, mg.zoneFrac) * (0.80 + 0.40 * age);
  mg.stiltSpread = mix(2.78, 1.35, mg.zoneFrac) * (0.78 + 0.40 * age);
  mg.totalH = mix(4.9, 9.0, mg.zoneFrac * 0.65 + 0.35 * age) * (0.82 + 0.34 * hash12(id + 201.0));
  mg.crownR = (1.95 + 1.55 * age) * (0.84 + 0.30 * hash12(id + 257.0));

  // Glossy tropical emerald-olive red-mangrove foliage + rich reddish-mahogany upper bark vs dark wet intertidal stilts
  vec3 deepEmerald = vec3(0.026, 0.095, 0.032);
  vec3 sunlitOlive = vec3(0.068, 0.145, 0.036);
  vec3 warmJade = vec3(0.034, 0.115, 0.044);
  mg.leafCol = mix(mix(deepEmerald, warmJade, hash12(id + 307.0)), sunlitOlive, 0.45 * mg.zoneFrac + 0.30 * rnd.x);
  mg.barkDry = mix(vec3(0.21, 0.105, 0.062), vec3(0.29, 0.145, 0.082), rnd.y);
  mg.barkWet = vec3(0.026, 0.030, 0.022); // deep wet olive-ebony tidal stain contrasting sharply against sunlit mud & mirror water
  return mg;
}

// ============================================================================
// BRANCHING PROP-ROOT ARCH & UPPER LIMB INTERSECTION
// ============================================================================
// Intersects a tapered wood/root frustum with authentic tidal-zone wet staining below HIGH_TIDE_Y
void intersectRootSeg(vec3 o, vec3 v, vec3 aPt, vec3 bPt, float r0, float r1,
                      vec3 barkDry, vec3 barkWet, float seed, int partClass,
                      inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                      inout float occl, inout float wetMask, inout int hitPart) {
  vec3 axis = bPt - aPt;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;
  vec3 q = o - aPt;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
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

  vec3 az = normalize(ox + dx * at);
  vec3 pos = o + v * at;
  float angle = atan(az.z, az.x);
  // Subtle lenticel bumps & vertical root striations
  float grain = 0.58 * vnoise(vec2(angle * 10.0 + seed * 9.0, pos.y * 4.2)) +
                0.42 * vnoise(vec2(angle * 22.0, pos.y * 9.5 + seed * 17.0));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis + tang * (grain - 0.5) * 1.45);

  // Authentic high-tide wet stain line: dark wet mossy/oyster-encrusted roots below HIGH_TIDE_Y!
  float tideJitter = 0.06 * (vnoise(pos.xz * 2.8 + seed * 11.0) - 0.5);
  float tidalWet = 1.0 - band(HIGH_TIDE_Y - 0.10, HIGH_TIDE_Y + 0.08, pos.y + tideJitter);
  vec3 barkCol = mix(barkDry * (0.72 + 0.45 * grain), barkWet * (0.68 + 0.55 * grain), tidalWet * 0.90);
  // Subtle pale crust of tiny intertidal barnacles right near the high-tide transition band
  float barnacle = band(0.74, 0.90, vnoise(vec2(angle * 18.0, pos.y * 16.0))) *
                   (1.0 - band(0.02, 0.14, abs(pos.y - (HIGH_TIDE_Y - 0.14))));
  barkCol = mix(barkCol, vec3(0.46, 0.44, 0.39), barnacle * 0.55);

  albedo = barkCol;
  occl = (0.50 + 0.50 * grain) * mix(0.72, 1.0, band(0.0, 1.2, pos.y - WATER_Y));
  wetMask = tidalWet;
  matId = 1; // mangrove bark / prop root
  hitPart = partClass; // 1 = trunk/limb, 2 = primary prop arch, 3 = secondary prop fork
  t = at;
}

// Glossy leathery tropical mangrove foliage dome cluster
void intersectMangroveFoliage(vec3 o, vec3 v, vec3 center, vec3 radii, vec3 leafBase,
                              float seed, float crownU, float tauP, bool fastPass,
                              inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                              inout float occl, inout float wetMask, inout int hitPart) {
  vec3 p = o - center;
  vec3 a = v / radii;
  vec3 b = p / radii;
  float aa = dot(a, a);
  float bb = dot(a, b);
  float d = bb * bb - aa * (dot(b, b) - 1.0);
  if (d <= 0.0) return;
  float mid = -bb / aa;
  float halfSpan = sqrt(d) / aa;
  float nearT = max(0.015, mid - halfSpan);
  float farT = min(t, mid + halfSpan);
  if (farT <= nearT) return;

  float at = nearT;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  float leaves = 0.0;
  bool found = false;
  int steps = fastPass ? 6 : 11;
  float stride = max(0.025, (mid + halfSpan - nearT) / float(steps));
  float flutter = 0.14 * sin(2.0 * tauP + seed * TAU + center.x * 0.35);

  for (int j = 0; j < 11; j++) {
    if (j >= steps || at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 field = pos.xz * 1.85 + pos.y * vec2(0.52, -0.70);
    float clump = 0.50 * vnoise(field * 2.1 + seed * 13.0) +
                  0.32 * vnoise((pos.xy + pos.z * 0.45) * 5.8 + seed * 7.0) +
                  0.18 * vnoise((pos.zy - pos.x * 0.38) * 12.2 + seed * 3.0);
    float leafBlade = vnoise(pos.xz * 14.5 + pos.y * 12.0 + flutter);
    float micro = (1.0 - band(24.0, 95.0, at)) * (leafBlade - 0.5);
    float r2 = dot(radial, radial);
    float ang = atan(radial.z, radial.x);
    float lobe = 0.18 * cos(ang * 5.0 + seed * 11.0) + 0.10 * sin(ang * 7.0 - seed * 5.0);
    float fill = 1.0 - r2 + lobe * length(radial);
    if (fill > 0.34 + (clump - 0.45) * 1.56 + micro * 0.64) {
      found = true;
      leaves = clump + 0.45 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 gN = normalize(radial / radii);
  vec2 f = pos.xz + pos.y * vec2(0.52, -0.68);
  // Crisp individual overlapping mangrove leaf-facet normals (prevents wide plastic blobs!)
  vec3 leafN = vec3(vnoise(f * 13.5 + 8.0 + flutter) - 0.5,
                    vnoise(pos.xy * 14.0) - 0.44,
                    vnoise(f * 12.8 + 19.0 - flutter) - 0.5);
  norm = normalize(gN + 2.25 * leafN);
  float outer = sat(0.50 * length(radial) + 0.50 * (radial.y * 0.5 + 0.5));
  float fineLeaf = vnoise(pos.xz * 16.0 + pos.y * 13.0);
  // Rich sunlit tropical green leaves with crisp olive-gold sunlit shoots
  vec3 shootCol = mix(leafBase * 0.62, leafBase * vec3(1.52, 1.46, 0.86), band(0.45, 0.92, outer) * 0.52);
  albedo = shootCol * (0.46 + 0.84 * sat(leaves) + 0.24 * fineLeaf);
  occl = sat(0.24 + 0.76 * outer) * (0.58 + 0.42 * crownU);
  // Store crisp per-leaf waxy specular glint mask in wetMask for foliage (matId == 2)
  wetMask = band(0.58, 0.90, fineLeaf) * band(0.35, 0.85, outer);
  matId = 2; // waxy tropical mangrove foliage
  hitPart = 4; // canopy
  t = at;
}

// Evaluates one mangrove instance: branching prop-root arches rooted to actual mud height + upper limbs + canopy
void visitMangroveCell(vec3 o, vec3 v, vec2 id, float maxRange, float tauP, bool fastPass, bool refDetail,
                       inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                       inout float occl, inout float wetMask, inout vec3 diag1, inout vec3 diag2) {
  MangroveInst mg = getMangrove(id);
  if (!mg.valid) return;

  // Conservative bounding cylinder covering wide-striding prop-root arches & overhanging crown
  vec2 rel = mg.root - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float boundR = max(mg.crownR * 1.28, mg.stiltSpread * 1.68) + 0.55;
  vec2 perp = rel - proj * v.xz;
  float ds = boundR * boundR - dot(perp, perp);
  if (ds < 0.0) return;
  float reach = sqrt(ds / max(vv, 1e-6));
  float startT = max(0.0, proj - reach);
  float endT = min(t, proj + reach);
  if (startT > endT || startT > maxRange) return;

  float y0 = o.y + v.y * startT;
  float y1 = o.y + v.y * endT;
  if (min(y0, y1) > mg.base + mg.totalH * 1.15 || max(y0, y1) < mg.base - 0.9) return;

  // Upper canopy gentle coastal breeze (prop roots remain rigidly anchored in mud!)
  float wPhase = tauP - dot(mg.root, vec2(0.05, 0.035)) + mg.seed * TAU;
  vec2 sway = vec2(sin(wPhase) + 0.25 * sin(2.0 * wPhase + 1.0),
                   0.5 * cos(wPhase + 0.6)) * (0.015 * mg.totalH);

  vec3 origin = vec3(mg.root.x, mg.base, mg.root.y);
  vec3 collar = origin + vec3(0.0, mg.stiltH, 0.0);
  vec3 trunkTop = origin + vec3(sway.x * 0.5, mg.totalH * 0.72, sway.y * 0.5);

  float prevT = t;
  int hitPart = 0;

  // Central elevated stem (begins slightly below collar and rises into branching crown)
  float rTrunk = 0.095 + 0.085 * mg.seed;
  intersectRootSeg(o, v, origin + vec3(0.0, mg.stiltH * 0.35, 0.0), trunkTop,
                   rTrunk, rTrunk * 0.36, mg.barkDry, mg.barkWet, mg.seed, 1,
                   t, norm, albedo, matId, occl, wetMask, hitPart);

  // Branching prop-root arch cathedral!
  float archDetailDist = refDetail ? 115.0 : 62.0;
  float forkDetailDist = refDetail ? 92.0 : 46.0;
  if (startT < (fastPass ? 52.0 : archDetailDist)) {
    int nArches = fastPass ? 6 : (startT < 38.0 ? 10 : 7);
    bool doForks = !fastPass && startT < forkDetailDist;
    for (int a = 0; a < 10; a++) {
      if (a >= nArches) break;
      float fa = float(a);
      float ang = fa * (TAU / float(nArches)) + mg.seed * TAU + 0.30 * sin(fa * 3.1 + mg.seed * 9.0);
      vec2 rDir = vec2(cos(ang), sin(ang));
      vec2 rPerp = vec2(-rDir.y, rDir.x);

      // Attachment point on lower trunk collar (tiered heights create authentic tangled arch cathedrals)
      float attachH = mg.stiltH * (0.48 + 0.72 * hash12(id + vec2(fa * 7.1, 3.3)));
      float reachR = mg.stiltSpread * (0.64 + 0.50 * hash12(id + vec2(fa * 11.7, 9.1)));
      vec3 p0 = origin + vec3(rDir.x * rTrunk * 0.65, attachH, rDir.y * rTrunk * 0.65);

      // Foot XZ lands on actual local mud terrain height (so arches step down sloping banks into water!)
      vec2 footXZ = mg.root + rDir * reachR;
      float footY = height(footXZ);
      vec3 p3 = vec3(footXZ.x, footY - 0.18, footXZ.y);

      // Parabolic/catenary prop-root arch: sweeps outward horizontally first, then plunges steeply into mud/water
      vec3 p1 = vec3(mg.root.x + rDir.x * reachR * 0.48,
                     mix(p0.y, max(footY, WATER_Y), 0.10) + 0.18 * mg.stiltH,
                     mg.root.y + rDir.y * reachR * 0.48);
      vec3 p2 = vec3(mg.root.x + rDir.x * reachR * 0.86,
                     mix(p0.y, max(footY, WATER_Y), 0.48) + 0.07 * mg.stiltH,
                     mg.root.y + rDir.y * reachR * 0.86);

      float rRoot = 0.052 + 0.028 * hash12(id + vec2(fa * 13.3, 5.1));
      intersectRootSeg(o, v, p0, p1, rRoot * 1.18, rRoot * 0.94, mg.barkDry, mg.barkWet, mg.seed + fa * 0.2, 2,
                       t, norm, albedo, matId, occl, wetMask, hitPart);
      intersectRootSeg(o, v, p1, p2, rRoot * 0.96, rRoot * 0.80, mg.barkDry, mg.barkWet, mg.seed + fa * 0.2 + 0.3, 2,
                       t, norm, albedo, matId, occl, wetMask, hitPart);
      intersectRootSeg(o, v, p2, p3, rRoot * 0.82, rRoot * 0.62, mg.barkDry, mg.barkWet, mg.seed + fa * 0.2 + 0.6, 2,
                       t, norm, albedo, matId, occl, wetMask, hitPart);

      // Secondary branching prop-root fork stepping further outward/down-bank into exposed mud & creek water!
      if (doForks) {
        float forkSide = (mod(fa, 2.0) < 0.5 ? 1.0 : -1.0) * (0.26 + 0.24 * hash12(id + fa * 19.1));
        vec2 fDir = normalize(rDir + rPerp * forkSide);
        float slopeReach = footY < mg.base ? 1.48 : 1.32;
        float fReach = reachR * (slopeReach + 0.28 * hash12(id + fa * 23.7));
        vec2 foot2XZ = mg.root + fDir * fReach;
        float foot2Y = height(foot2XZ);
        vec3 fStart = mix(p1, p2, 0.38);
        vec3 fMid = vec3(mix(fStart.x, foot2XZ.x, 0.62),
                         mix(fStart.y, max(foot2Y, WATER_Y), 0.30) + 0.12,
                         mix(fStart.z, foot2XZ.y, 0.62));
        vec3 fEnd = vec3(foot2XZ.x, foot2Y - 0.18, foot2XZ.y);
        intersectRootSeg(o, v, fStart, fMid, rRoot * 0.78, rRoot * 0.62, mg.barkDry, mg.barkWet, mg.seed + fa * 0.5, 3,
                         t, norm, albedo, matId, occl, wetMask, hitPart);
        intersectRootSeg(o, v, fMid, fEnd, rRoot * 0.64, rRoot * 0.48, mg.barkDry, mg.barkWet, mg.seed + fa * 0.5 + 0.4, 3,
                         t, norm, albedo, matId, occl, wetMask, hitPart);
      }
    }
    // Exposed vertical mangrove pneumatophores (pencil breathing roots) & pioneer propagules on near mudbanks!
    if (!fastPass && startT < (refDetail ? 42.0 : 26.0)) {
      for (int pn = 0; pn < 6; pn++) {
        float fp = float(pn);
        float pang = fp * 1.13 + mg.seed * 19.0;
        float prad = mg.stiltSpread * (0.72 + 0.68 * hash12(id + vec2(fp * 5.3, 41.0)));
        vec2 pXZ = mg.root + vec2(cos(pang), sin(pang)) * prad;
        float pY = height(pXZ);
        if (pY > -0.02 && pY < 0.65) {
          float pH = 0.22 + 0.26 * hash12(id + vec2(fp * 9.7, 17.0));
          intersectRootSeg(o, v, vec3(pXZ.x, pY - 0.06, pXZ.y), vec3(pXZ.x + 0.02 * sin(pang), pY + pH, pXZ.y + 0.02 * cos(pang)),
                           0.022, 0.009, mg.barkDry * 0.75, mg.barkWet, mg.seed + fp * 0.3, 3,
                           t, norm, albedo, matId, occl, wetMask, hitPart);
        }
      }
    }
  }

  // Spreading upper limbs inside the mangrove crown
  if (!fastPass && startT < (refDetail ? 75.0 : 42.0)) {
    for (int l = 0; l < 3; l++) {
      float fl = float(l);
      float la = fl * 2.094 + mg.seed * TAU;
      vec3 lStart = mix(collar, trunkTop, 0.45 + 0.18 * fl);
      vec3 lEnd = lStart + vec3(cos(la) * mg.crownR * 0.62 + sway.x * 0.5,
                                mg.totalH * 0.24,
                                sin(la) * mg.crownR * 0.62 + sway.y * 0.5);
      intersectRootSeg(o, v, lStart, lEnd, rTrunk * 0.52, rTrunk * 0.18, mg.barkDry, mg.barkWet, mg.seed + fl * 0.4, 1,
                       t, norm, albedo, matId, occl, wetMask, hitPart);
    }
  }

  // Lush evergreen mangrove canopy clusters
  int nCanopy = fastPass ? 4 : (startT < 55.0 ? 8 : 5);
  for (int c = 0; c < 8; c++) {
    if (c >= nCanopy) break;
    float fc = float(c);
    float u = (fc + 0.30) / float(nCanopy);
    float ang = fc * 2.39996 + mg.seed * TAU;
    float sp = mg.crownR * (0.25 + 0.72 * sin(sat(u * 0.85 + 0.15) * PI)) * (0.68 + 0.34 * hash12(id + fc * 7.7));
    vec3 cPos = origin + vec3(cos(ang) * sp + sway.x * (0.5 + 0.5 * u),
                              mg.stiltH + (mg.totalH - mg.stiltH) * (0.36 + 0.58 * u),
                              sin(ang) * sp + sway.y * (0.5 + 0.5 * u));
    float rSc = (0.56 + 0.38 * (1.0 - 0.35 * u)) * (0.82 + 0.28 * hash12(id + fc * 13.3));
    vec3 rad = vec3(mg.crownR * 0.54, (mg.totalH - mg.stiltH) * 0.26, mg.crownR * 0.54) * rSc;
    intersectMangroveFoliage(o, v, cPos, rad, mg.leafCol, mg.seed + fc * 0.29, u, tauP, fastPass,
                             t, norm, albedo, matId, occl, wetMask, hitPart);
  }

  if (t < prevT) {
    // Diagnostic 1 (Inundation vs Recruitment): Highlight prop-root arches vividly over muted olive crowns
    if (hitPart == 2) diag1 = vec3(0.98, 0.44, 0.14);      // coral-orange = primary prop-root arch
    else if (hitPart == 3) diag1 = vec3(0.98, 0.90, 0.18); // bright gold = secondary forked prop root
    else if (hitPart == 1) diag1 = vec3(0.76, 0.52, 0.36); // warm tan = elevated trunk
    else diag1 = vec3(0.16, 0.34, 0.18) * (0.65 + 0.35 * occl); // muted olive canopy

    // Diagnostic 2 (Prop-Root Architecture & Instance IDs): Distinct per-instance color + magenta/cyan arches
    float idHue = fract(hash12(mg.cellId * 1.67 + vec2(29.3, 83.1)));
    vec3 instCol = categoricalHue(idHue);
    if (hitPart == 2) diag2 = vec3(0.96, 0.18, 0.72);      // vivid magenta = primary prop-root arch
    else if (hitPart == 3) diag2 = vec3(0.14, 0.94, 0.96); // luminous cyan = secondary prop-root fork
    else if (hitPart == 1) diag2 = mix(instCol, vec3(0.95), 0.35);
    else diag2 = instCol * (0.68 + 0.32 * occl);
  }
}

bool traceMangroves(vec3 o, vec3 v, float limit, float maxRange, float tauP, bool fastPass, bool refDetail,
                    out float t, out vec3 norm, out vec3 albedo, out int matId,
                    out float occl, out float wetMask, out vec3 diag1, out vec3 diag2) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  albedo = vec3(0.0);
  matId = 2;
  occl = 1.0;
  wetMask = 0.0;
  diag1 = vec3(0.0);
  diag2 = vec3(0.0);

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / TREE_CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * TREE_CELL - o.xz) / dir;
  vec2 delta = TREE_CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitMangroveCell(o, v, id + vec2(float(k), float(j)), maxRange, tauP, fastPass, refDetail,
                        t, norm, albedo, matId, occl, wetMask, diag1, diag2);
    }
  }

  int maxCells = fastPass ? 20 : 54;
  for (int stepIdx = 0; stepIdx < 54; stepIdx++) {
    if (stepIdx >= maxCells) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxRange)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitMangroveCell(o, v, id + vec2(sg.x, float(k)), maxRange, tauP, fastPass, refDetail,
                          t, norm, albedo, matId, occl, wetMask, diag1, diag2);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitMangroveCell(o, v, id + vec2(float(k), sg.y), maxRange, tauP, fastPass, refDetail,
                          t, norm, albedo, matId, occl, wetMask, diag1, diag2);
      }
    }
  }
  return t < limit;
}

// Local mud-contact ambient occlusion & anchor-ring highlight beneath nearby mangrove prop-root skirts
void mangroveGroundFootprint(vec2 q, out float ao, out float anchorRing) {
  vec2 cid = floor(q / TREE_CELL);
  ao = 0.0;
  anchorRing = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      MangroveInst mg = getMangrove(cid + vec2(float(i), float(j)));
      if (!mg.valid) continue;
      float d = length(q - mg.root);
      ao = max(ao, (1.0 - band(0.35 * mg.stiltSpread, 1.35 * mg.stiltSpread, d)) * 0.62);
      anchorRing = max(anchorRing, 1.0 - band(0.08, 0.24, abs(d - mg.stiltSpread * 0.88)));
    }
  }
}

// Humid golden-hour tropical estuarine sky
vec3 skyColor(vec3 v, vec3 sun, float tauP) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.085, 0.24, 0.48);
  vec3 horizon = mix(vec3(0.72, 0.80, 0.82), vec3(1.06, 0.80, 0.50), pow(s, 2.2));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.44));
  c += vec3(0.65, 0.38, 0.14) * pow(s, 4.8) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.065);
  q = ROT * q * vec2(0.68, 1.35) + vec2(19.0, 11.0);
  vec2 drift = vec2(0.025 * sin(tauP), 0.016 * cos(tauP));
  float cl = 0.60 * fbm4(q * 0.68 + drift) + 0.28 * fbm3(q * 2.3 + 4.1) + 0.12 * vnoise(q * 8.2);
  float clLit = 0.60 * fbm4((q + sun.xz * 0.11) * 0.68 + drift) + 0.28 * fbm3((q + sun.xz * 0.11) * 2.3 + 4.1);
  float vapor = band(0.46, 0.69, cl) * band(0.015, 0.18, y);
  float lit = sat(0.46 + 1.9 * (cl - clLit) + 0.44 * pow(s, 2.0));
  vec3 cShadow = mix(vec3(0.42, 0.48, 0.58), vec3(0.72, 0.62, 0.54), pow(s, 2.4));
  vec3 cLit = vec3(1.32, 1.10, 0.82);
  c = mix(c, mix(cShadow, cLit, lit), vapor * 0.86);
  c += vec3(0.66, 0.42, 0.18) * pow(s, 24.0) + vec3(2.1, 1.65, 1.05) * band(0.9995, 0.99992, s);
  return c;
}

// Intertidal estuarine mud & rippled silt (continuous across exposed wet mud toe and submerged shallows!)
vec3 mudMaterial(vec3 p, vec3 N, float px, out float mudWetness) {
  vec2 q = p.xz;
  float f = fbm4(q * 0.42);
  float detailFade = 1.0 - band(0.02, 0.22, px);

  // Tidal silt ripples & drainage runnels shared identically above and below waterline
  float rip = 0.5 + 0.5 * sin(q.x * 3.8 + q.y * 1.1 + 1.6 * vnoise(q * 0.95));
  float rill = vnoise(q * vec2(2.6, 0.85) + 1.8 * fbm3(q * 0.28));
  float puddle = band(0.56, 0.78, fbm3(q * 0.42 + 4.1)) * (1.0 - band(0.02, 0.52, p.y - WATER_Y));
  float microSilt = vnoise(q * 11.5) * detailFade;

  // Smooth C1 capillary wetness gradient: reaches 1.0 seamlessly at y = 0.00 m (no dark cliff at waterline!)
  float elevAbove = max(0.0, p.y - WATER_Y);
  float capillary = exp(-elevAbove / 0.22);
  float wetBand = sat((1.0 - band(0.02, 0.76, elevAbove + 0.14 * (f - 0.5))) + 0.52 * puddle);
  mudWetness = sat(max(wetBand, capillary));

  // Rippled estuarine silt/mud tones: dark saturated olive-umber right at waterline & submerged bed
  vec3 satSilt = mix(vec3(0.056, 0.052, 0.038), vec3(0.118, 0.104, 0.074), 0.55 * f + 0.25 * rill + 0.20 * rip);
  vec3 biofilm = vec3(0.088, 0.112, 0.044);
  satSilt = mix(satSilt, biofilm, band(0.44, 0.80, fbm3(q * 0.24 + 4.3)) * 0.44);
  vec3 dryMud = mix(vec3(0.185, 0.158, 0.118), vec3(0.275, 0.232, 0.168), f * 0.8 + 0.2 * rip);
  vec3 mud = mix(dryMud, satSilt, wetBand);
  // Continuous capillary saturation darkening in the lowest 0..18 cm above waterline so submerged bed matches smoothly!
  mud *= mix(1.0, 0.78, capillary) * (0.86 + 0.26 * microSilt * (0.65 + 0.35 * rip));

  // Fallen yellowed mangrove leaves & twigs drifted along the upper mud wrack line
  float wrack = band(0.66, 0.86, vnoise(q * 4.2 + 2.1)) * band(0.22, 0.68, elevAbove) * detailFade;
  mud = mix(mud, vec3(0.22, 0.15, 0.055), wrack * 0.52);

  // Upper supratidal coastal berm: saltwort, tropical fern/sedge & leaf litter
  float bermMask = band(0.95, 1.55, p.y + 0.22 * (f - 0.5));
  vec3 sedge = mix(vec3(0.055, 0.108, 0.036), vec3(0.165, 0.155, 0.058), fbm3(q * 0.55));
  vec3 leafLitter = vec3(0.20, 0.13, 0.046);
  float fallen = band(0.54, 0.82, vnoise(q * 5.4)) * detailFade;
  vec3 bermCol = mix(sedge, leafLitter, fallen * 0.42);

  vec3 col = mix(mud, bermCol, bermMask);

  // Distant coastal mangrove fringe & tropical hills beyond explicit DDA range
  float distHills = band(110.0, 215.0, length(q - EYE_HERO.xz)) * band(0.04, 0.75, p.y);
  vec3 jungleHill = mix(vec3(0.028, 0.088, 0.038), vec3(0.056, 0.125, 0.048), fbm3(q * 0.04));
  col = mix(col, jungleHill, distHills * 0.90);
  return col;
}

// Stephen Hill ACES fitted transform (MIT)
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
  float tauP = TAU * phase;

  vec3 eye = EYE_HERO;
  vec3 look = LOOK_HERO;
  int effView = uView;
  if (effView == 0 && uCamMode == 1) effView = 1;
  if (effView == 1) {
    eye = EYE_CLOSE;
    look = LOOK_CLOSE;
  } else if (effView == 2) {
    eye = EYE_REV;
    look = LOOK_REV;
  }

  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += max(height(eye.xz), WATER_Y);
    look.y += max(height(look.xz), WATER_Y);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;
  eye.y = max(eye.y, max(height(eye.xz), WATER_Y) + 0.65);

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(fwd + 0.52 * (uv.x * right + uv.y * up));

  // Lighting modes
  vec3 sunDir = SUN_HERO;
  vec3 sunCol = vec3(2.30, 1.68, 1.04);
  vec3 skyAmb = vec3(0.24, 0.36, 0.52);
  vec3 bounceCol = vec3(0.14, 0.14, 0.10);
  if (uLight == 1) {
    sunDir = vec3(0.24, 0.92, 0.31);
    sunCol = vec3(1.80, 1.76, 1.66);
  } else if (uLight == 2 || uLightMode == 2) {
    sunDir = vec3(0.88, 0.16, 0.44);
    sunCol = vec3(2.45, 1.50, 0.84);
    skyAmb = vec3(0.20, 0.30, 0.46);
  }
  if (uLightMode == 3) {
    sunDir = vec3(0.16, 0.20, 0.96);
    sunCol = vec3(2.55, 1.64, 0.90);
    skyAmb = vec3(0.22, 0.32, 0.48);
  }
  vec3 sun = normalize(sunDir);

  // Primary terrain + low-tide water surface raymarch
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 68.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxSteps = uReference ? 1100 : 640;
  for (int i = 0; i < 1100; i++) {
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.1 && v.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float surf = max(height(p.xz), WATER_Y);
    float gap = p.y - surf;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float stepScale = uReference ? 0.45 : 1.0;
    float minS = stepScale * max(UNIT * 0.0016, t * (i < (uReference ? 460 : 250) ? 0.0016 : 0.0052));
    float safeS = min(gap / (0.18 + max(0.0, -v.y) + (uReference ? SLOPE * 1.6 : SLOPE) * length(v.xz)), FAR * 0.014);
    t += max(minS, safeS);
  }

  vec3 color = skyColor(v, sun, tauP);
  float maxForestRange = uReference ? 185.0 : 148.0;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > max(height(pm.xz), WATER_Y)) lo = m;
      else t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float groundY = height(q);
    float depth = max(0.0, WATER_Y - groundY);
    float footprint = max(0.0001, t / max(uResolution.y, 1.0));
    float e = max(UNIT * 0.0014, footprint * 0.72);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    float mudWetness;
    vec3 albedo = mudMaterial(vec3(q.x, groundY, q.y), normal, footprint, mudWetness);
    float rootAO, anchorRing;
    if (t < 95.0) {
      mangroveGroundFootprint(q, rootAO, anchorRing);
    } else {
      rootAO = 0.0;
      anchorRing = 0.0;
    }

    // Wet mud micro-relief & drainage runnel sheen
    float bumpScale = UNIT * 0.026;
    vec2 bq = q / bumpScale;
    float fade = 1.0 - band(0.10, 0.78, footprint / bumpScale);
    normal = normalize(normal + fade * 0.22 * vec3(vnoise(bq + 0.12) - vnoise(bq - 0.12), 0.0,
                                                   vnoise(bq + vec2(0.12, -0.12)) - vnoise(bq - vec2(0.12, -0.12))));

    // Terrain self-shadow + mangrove canopy shadow
    float vis = 1.0;
    float reach = UNIT * 0.022;
    for (int i = 0; i < 32; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (UNIT * 0.005 + reach * 0.06)));
      if (vis < 0.01) break;
      reach += clamp(g * 0.58, reach * 0.12 + UNIT * 0.008, reach * 0.30 + UNIT * 0.05);
    }
    if (vis > 0.05 && t < 115.0) {
      float st, socc, swet;
      vec3 sn, sa, sd1, sd2;
      int sm;
      if (traceMangroves(p + normal * max(0.06, e * 0.7), sun, 28.0, 28.0, tauP, true, false,
                         st, sn, sa, sm, socc, swet, sd1, sd2)) {
        float pen = band(1.5, 18.0, st);
        vis *= sat(0.24 + 0.24 * pen + 0.16 * vnoise(q * 1.8));
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) * (1.0 - 0.55 * rootAO) +
                 bounceCol * (0.5 - 0.5 * normal.y) + sunCol * nd * vis * (1.0 - 0.30 * rootAO);
    color = albedo * illum;

    // Glistening exposed wet intertidal mudbank sheen (continuous thin-film edge reflection right into the waterline!)
    vec3 wetEnvEdge = skyColor(reflect(v, normal), sun, tauP);
    float wetFresEdge = (0.035 + 0.42 * pow(1.0 - sat(dot(-v, normal)), 3.9)) * mudWetness;
    vec3 hvMud = normalize(sun - v);
    float wetSpecMud = pow(max(dot(normal, hvMud), 0.0), 38.0) * mudWetness * vis * 0.55;
    vec3 exposedWetCol = mix(color, wetEnvEdge * (0.64 + 0.36 * vis), wetFresEdge * 0.62) + sunCol * wetSpecMud;
    if (depth <= 0.0005) {
      color = exposedWetCol;
    }

    // Clear graded shallow mud-toe transitioning smoothly into mirror-calm brackish low-tide creek water!
    if (depth > 0.0005) {
      // Silky directional low-tide capillary swells (amplitude damps smoothly toward 0 at very shallow mud-toe!)
      vec2 wq = q * vec2(0.85, 1.45);
      float driftNoise = 0.35 * (vnoise(q * 0.22) - 0.5);
      float r1 = sin(wq.y * 2.2 + wq.x * 0.55 + tauP + driftNoise);
      float r2 = sin(wq.y * 4.3 - wq.x * 0.95 - 2.0 * tauP - driftNoise * 1.4) * 0.48;
      float r3 = cos(wq.x * 1.9 + wq.y * 1.3 + tauP) * 0.32;
      float shallowDamp = band(0.0, 0.16, depth);
      float ripAmp = 0.0075 * shallowDamp * (1.0 - band(0.08, 0.65, footprint * 2.4));
      vec3 wn = normalize(vec3((0.45 * r1 + r3) * ripAmp, 1.0, (r1 + r2) * ripAmp * 1.35));

      vec3 refl = reflect(v, wn);
      vec3 reflCol = skyColor(refl, sun, tauP);
      float reflLimit = uReference ? 120.0 : 88.0;

      // Reflect opposite mudbanks / coastal hills via refined bounded raymarch
      vec3 reflOrg = p + vec3(0.0, 0.025, 0.0);
      float rtTerr = 0.16, rtLo = 0.0;
      bool rHitTerr = false;
      for (int i = 0; i < 42; i++) {
        if (rtTerr > reflLimit) break;
        vec3 rp = reflOrg + refl * rtTerr;
        if (rp.y > 22.0 && refl.y > 0.0) break;
        float rg = rp.y - height(rp.xz);
        if (rg <= 0.0) {
          rHitTerr = true;
          break;
        }
        rtLo = rtTerr;
        rtTerr += max(0.14, rg * 0.42);
      }
      if (rHitTerr) {
        for (int b = 0; b < 3; b++) {
          float rm = 0.5 * (rtTerr + rtLo);
          vec3 rpm = reflOrg + refl * rm;
          if (rpm.y > height(rpm.xz)) rtLo = rm;
          else rtTerr = rm;
        }
        vec3 rp = reflOrg + refl * rtTerr;
        float rWet;
        vec3 rAlb = mudMaterial(rp, vec3(0.0, 1.0, 0.0), footprint * 2.0, rWet);
        reflCol = mix(rAlb * (skyAmb * 0.85 + sunCol * 0.42), reflCol, 1.0 - exp(-rtTerr / HAZE));
      }

      // Reflect mangrove prop-root arches & emerald canopies in the mirror creek!
      float rtTree, rOcc, rWet;
      vec3 rNorm, rAlb, rd1, rd2;
      int rMat;
      float treeReflRange = min(rHitTerr ? rtTerr : reflLimit, uReference ? 115.0 : 84.0);
      if (t < 135.0 &&
          traceMangroves(p + vec3(0.0, 0.03, 0.0), refl, treeReflRange, treeReflRange, tauP, !uReference, uReference,
                         rtTree, rNorm, rAlb, rMat, rOcc, rWet, rd1, rd2)) {
        float rDiff = sat((dot(rNorm, sun) + 0.30) / 1.30);
        vec3 rTreeLit = rAlb * (skyAmb * (0.55 + 0.45 * rNorm.y) * rOcc + sunCol * (0.14 + 0.72 * rDiff) * rOcc);
        reflCol = mix(rTreeLit, skyColor(vec3(refl.x, 0.04, refl.z), sun, tauP) * 0.88, 1.0 - exp(-rtTree / HAZE));
      }

      // Refracted view into clear shallows revealing the EXACT SAME rippled mud/silt bed below!
      vec3 refrV = refract(v, wn, 0.75);
      float bedDist = min(depth / max(-refrV.y, 0.24), 1.4);
      vec2 bedXZ = q + refrV.xz * bedDist;
      float bedY = height(bedXZ);
      float bedDepth = max(0.0, WATER_Y - bedY);
      float bedHx = height(bedXZ + dx) - height(bedXZ - dx);
      float bedHz = height(bedXZ + dx.yx) - height(bedXZ - dx.yx);
      vec3 bedN = normalize(vec3(-bedHx, 2.0 * e, -bedHz));
      vec2 bedBq = bedXZ / bumpScale;
      bedN = normalize(bedN + fade * 0.22 * vec3(vnoise(bedBq + 0.12) - vnoise(bedBq - 0.12), 0.0,
                                                 vnoise(bedBq + vec2(0.12, -0.12)) - vnoise(bedBq - vec2(0.12, -0.12))));
      float bedWet;
      vec3 bedAlb = mudMaterial(vec3(bedXZ.x, bedY, bedXZ.y), bedN, footprint, bedWet);
      // Gentle shallow-water sunlight refraction shimmer across the submerged rippled silt
      float caustic = 1.0 + 0.14 * sin(bedXZ.x * 5.2 + bedXZ.y * 3.8 + tauP) * exp(-bedDepth * 4.0) * vis;
      vec3 bedIllum = skyAmb * (0.48 + 0.52 * bedN.y) * (1.0 - 0.48 * rootAO) +
                      bounceCol * (0.5 - 0.5 * bedN.y) + sunCol * max(dot(bedN, sun), 0.0) * vis * caustic * (1.0 - 0.25 * rootAO);
      vec3 bedCol = bedAlb * bedIllum;

      // Graded RGB Beer-Lambert optical extinction through clear amber-olive shallows into deep tannin creek
      vec3 tanninWater = vec3(0.032, 0.056, 0.040) * (skyAmb + sunCol * 0.35 * vis);
      vec3 transmittance = exp(-bedDepth * vec3(2.9, 2.2, 3.6));
      vec3 refrCol = mix(tanninWater, bedCol, transmittance);

      // Smoothly grade from exposed wet-mud edge reflection into deep-creek mirror reflection (ZERO razor shoreline cut!)
      float fresMirror = 0.035 + 0.88 * pow(1.0 - sat(dot(-v, wn)), 4.6);
      float edgeCalm = band(0.0, 0.24, depth);
      float effFres = mix(wetFresEdge * 0.62, fresMirror, edgeCalm);
      vec3 effRefl = mix(wetEnvEdge * (0.64 + 0.36 * vis), reflCol, band(0.0, 0.14, depth));
      vec3 waterCol = mix(refrCol, effRefl, effFres) +
                      sunCol * mix(wetSpecMud, pow(max(dot(refl, sun), 0.0), 420.0) * vis * 1.1, edgeCalm);
      // Ultra-smooth 0..3 cm meniscus feather matching exposedWetCol identically at depth = 0
      color = mix(exposedWetCol, waterCol, band(0.0, 0.035, depth));
    }

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.54, 0.62, 0.68), skyColor(vec3(v.x, 0.04, v.z), sun, tauP) * 0.90, 0.64);
    color = mix(color, fogCol, haze);

    // Terrain diagnostic views
    if (uDebug == 1) {
      // INUNDATION DEPTH vs SALINE RECRUITMENT ELEVATION BANDS
      float suit = recruitmentSuitability(groundY);
      vec3 deepInund = vec3(0.07, 0.18, 0.48);    // deep submerged creek (no recruitment)
      vec3 shallowInund = vec3(0.10, 0.68, 0.78); // shallow pioneer wading fringe (-0.10..0.04 m)
      vec3 optimalRecruit = mix(vec3(0.14, 0.62, 0.24), vec3(0.56, 0.86, 0.22), sat(groundY / 0.85)); // exposed saline recruitment band
      vec3 supraBerm = vec3(0.68, 0.42, 0.18);    // dry upper berm above recruitment band

      vec3 bandCol;
      if (groundY < -0.10) {
        float bathy = 1.0 - band(0.03, 0.09, abs(fract(groundY * 4.0) - 0.5));
        bandCol = mix(deepInund, vec3(0.18, 0.36, 0.72), bathy * 0.55);
      } else if (groundY < 0.04) {
        bandCol = mix(deepInund, shallowInund, band(-0.10, 0.02, groundY));
      } else {
        bandCol = mix(supraBerm, optimalRecruit, band(0.12, 0.65, suit));
      }
      bandCol *= 0.68 + 0.32 * normal.y;
      // Crisp bright white shoreline contour at WATER_Y = 0.00 m
      float waterLine = 1.0 - band(0.012, 0.038, abs(groundY - WATER_Y));
      // Crisp bright gold high-tide stain contour at HIGH_TIDE_Y = 0.44 m
      float highTideLine = 1.0 - band(0.014, 0.042, abs(groundY - HIGH_TIDE_Y));
      bandCol = mix(bandCol, vec3(0.98, 0.98, 1.0), waterLine * 0.95);
      bandCol = mix(bandCol, vec3(1.0, 0.86, 0.18), highTideLine * 0.90);
      color = bandCol;
    } else if (uDebug == 2) {
      // Clean neutral elevation contours + root-anchor rings so magenta/cyan prop-root arches pop
      float contour = 1.0 - band(0.03, 0.10, abs(fract(groundY * 2.5) - 0.5));
      vec3 bg = depth > 0.001 ? vec3(0.11, 0.17, 0.25) : vec3(0.22, 0.22, 0.23) * (0.62 + 0.38 * normal.y);
      bg = mix(bg, vec3(0.46, 0.48, 0.52), contour * 0.45);
      float shoreLine = 1.0 - band(0.012, 0.035, abs(groundY - WATER_Y));
      bg = mix(bg, vec3(0.72, 0.85, 0.95), shoreLine * 0.75);
      bg = mix(bg, vec3(0.98, 0.98, 0.98), anchorRing * 0.88);
      color = bg;
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.12, 0.14, 0.18);
  }

  // Primary mangrove prop-root & canopy intersection
  float mT, mOccl, mWet;
  vec3 mNorm, mAlb, mDiag1, mDiag2;
  int mMat;
  if (traceMangroves(eye, v, hit ? t : FAR, maxForestRange, tauP, false, uReference,
                     mT, mNorm, mAlb, mMat, mOccl, mWet, mDiag1, mDiag2)) {
    vec3 pos = eye + v * mT;
    float diffuse = max(0.0, dot(mNorm, sun));
    float wrapDiff = sat((dot(mNorm, sun) + 0.34) / 1.34);
    float backTrans = mMat == 2 ? pow(sat(dot(v, sun)), 2.8) * (0.30 + 0.65 * mOccl) : 0.0;

    float shadow = 1.0;
    if (mT < 110.0) {
      float st, socc, swet;
      vec3 sn, sa, sd1, sd2;
      int sm;
      if (traceMangroves(pos + mNorm * 0.07 + sun * 0.10, sun, 18.0, 18.0, tauP, true, false,
                         st, sn, sa, sm, socc, swet, sd1, sd2)) {
        shadow *= 0.36;
      }
    }

    // Warm upward reflection bounce from sunlit creek water onto the underside of overhanging prop-root vaults!
    float waterBounce = exp(-max(0.0, pos.y - WATER_Y) * 0.55) * sat(-mNorm.y * 0.5 + 0.5);
    vec3 creekGlow = vec3(0.18, 0.22, 0.18) * waterBounce;

    vec3 amb = skyAmb * (0.52 + 0.48 * mNorm.y) * mOccl + bounceCol * (0.5 - 0.5 * mNorm.y) + creekGlow;
    float dTerm = mMat == 2 ? wrapDiff : diffuse;
    vec3 hv = normalize(sun - v);
    // Crisp per-leaf waxy tropical sparkle + wet intertidal prop-root specular!
    float spec = mMat == 2 ? pow(max(dot(mNorm, hv), 0.0), 48.0) * mWet * 0.22
                           : pow(max(dot(mNorm, hv), 0.0), 38.0) * mWet * 0.52;

    vec3 treeCol = mAlb * (amb + shadow * sunCol * (0.14 + 0.86 * dTerm) * mOccl) +
                   mAlb * sunCol * vec3(1.4, 1.5, 0.6) * backTrans * shadow * 0.68 +
                   sunCol * spec * shadow;

    float haze = 1.0 - exp(-mT / HAZE);
    vec3 fogCol = mix(vec3(0.54, 0.62, 0.68), skyColor(vec3(v.x, 0.04, v.z), sun, tauP) * 0.90, 0.64);
    color = mix(treeCol, fogCol, haze);

    if (uDebug == 1) {
      float shade = 0.56 + 0.44 * sat(dot(mNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5);
      color = mDiag1 * shade;
    } else if (uDebug == 2) {
      float shade = 0.58 + 0.42 * sat(dot(mNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5);
      color = mDiag2 * shade;
    }
  }

  // Tone mapping & strict neutral grayscale contract
  if (uDebug == 0) {
    color = aces(color * 1.08);
    color = mix(vec3(0.008), color, 0.992);
  }
  vec3 srgb = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
    srgb = vec3(g);
  }
  fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
