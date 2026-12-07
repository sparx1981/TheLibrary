#version 300 es
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT):
//   https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT):
//   https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Procedural multi-azimuth conifer impostor slices, braided alluvial fan geomorphology,
// and explicit branching spruce intersection are original derivations for this study.
precision highp float;
precision highp int;

// Glacial alluvial fan mantled in dense boreal spruce: explicit branching near conifers
// transitioning seamlessly into procedural view-dependent multi-azimuth impostor slices
// (in-shader procedural analog of multi-view atlas impostors; no baked textures or hardware instancing).
// World coordinates in metres; +Y up.
//
// Uniforms (uResolution alone renders the hero frame):
//   uView      : 0=hero fan vista, 1=close-up on explicit-to-impostor transition, 2=reverse down-fan
//   uCamMode   : 1=macro close-up (aliases uView==1 when uView==0 and no custom uEye/uTarget)
//   uEye,uTarget: custom world camera in metres when distinct
//   uSlide     : lateral camera offset in metres
//   uLight     : 0=late-afternoon alpine sun, 1=high midday, 2=grazing side light
//   uLightMode : 0=hero, 1=strict neutral grayscale (R==G==B), 2=grazing, 3=backlit
//   uDebug     : 0=beauty, 1=azimuth impostor sector & adjacent-view blend diagnostic,
//                2=representation zones, alluvial fan channels & placement diagnostic
//   uTime      : elapsed seconds (3.0 s seamless wind & meltwater loop)
//   uReference : finer terrain traversal & extended explicit-conifer radius (130 m vs 46 m)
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
// Sculpted glaciated alpine ridge & cirque relief: broad faceted arêtes & cliff shoulders (never pinched spikes or featureless domes)
float smin(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}
float smoothRidge(float x) {
  float d = 2.0 * x - 1.0;
  return 1.0 - sqrt(d * d + 0.022);
}
float ridgeFbm(vec2 p) {
  vec2 wp = p + 0.35 * vec2(fbm3(p * 1.4 + 2.3) - 0.5, fbm3(p * 1.4 - 5.1) - 0.5);
  float a = smoothRidge(vnoise(wp));
  float b = smoothRidge(vnoise(ROT * wp * 2.12 + 7.4));
  float c = smoothRidge(vnoise(wp * 4.35 - 13.1));
  return 0.54 * a + 0.31 * b + 0.15 * c;
}

// Scene scale & camera presets (metres, +Y up)
const float UNIT = 5.5;
const float FAR = 960.0;
const float SLOPE = 3.2;
const float HAZE = 680.0;
const float TREE_CELL = 6.2;
const float EXPLICIT_NEAR = 46.0;
const float EXPLICIT_REF = 132.0;

const vec3 EYE_HERO = vec3(-16.0, 7.6, -42.0);
const vec3 LOOK_HERO = vec3(3.0, 14.5, 62.0);
const vec3 EYE_CLOSE = vec3(-22.8, 4.3, -29.5);
const vec3 LOOK_CLOSE = vec3(4.5, 7.2, 22.0);
const vec3 EYE_REV = vec3(-3.5, 14.5, 72.0);
const vec3 LOOK_REV = vec3(-12.0, 3.5, -36.0);
const vec3 SUN_HERO = vec3(-0.74, 0.36, 0.57);

// Glacial alluvial fan apex sits at the valley gorge mouth at (-10, 165)
const vec2 FAN_APEX = vec2(-10.0, 165.0);

// Braided glacial meltwater wash distance (0 at channel thalweg, >1 on vegetated fan terraces)
float braidedChannel(vec2 p, out float mainStream) {
  vec2 dApex = p - FAN_APEX;
  float r = length(dApex);
  // Primary braided outwash channel curving from gorge mouth through foreground-left
  float w1 = 5.0 * sin(p.y * 0.032 + 0.6) + 2.6 * sin(p.y * 0.078 - 1.1) +
             3.2 * (fbm3(p * 0.025) - 0.5);
  float axis1 = -10.0 + 0.045 * (165.0 - p.y) + w1;
  float dist1 = abs(p.x - axis1);
  // Secondary braided distributary splitting right around z = 55 m
  float axis2 = axis1 + 14.0 * band(70.0, -35.0, p.y) + 3.0 * sin(p.y * 0.095 + 2.4);
  float dist2 = abs(p.x - axis2);
  // Third high-water gravel braid to the far left
  float axis3 = axis1 - 24.0 * band(95.0, -20.0, p.y) + 3.5 * sin(p.y * 0.065);
  float dist3 = abs(p.x - axis3);

  float width1 = 5.4 + 2.8 * band(120.0, -45.0, p.y) + 1.8 * vnoise(p * 0.06);
  float width2 = 3.2 + 1.6 * band(70.0, -35.0, p.y);
  float width3 = 3.8 + 1.4 * band(90.0, -20.0, p.y);

  // Active glacial silt stream occupies organically warped braided threads around cobble bars
  float barWarp = 0.28 * (fbm3(p * 0.14 + vec2(4.2, -1.9)) - 0.5) + 0.12 * (vnoise(p * 0.42) - 0.5);
  float braid1 = 1.8 * sin(p.y * 0.11 + 2.2 * vnoise(p * 0.045));
  float braid2 = -2.1 * cos(p.y * 0.085 - 1.4 + 1.8 * vnoise(p * 0.05 + 7.0));
  float s1 = abs(p.x - (axis1 + braid1)) / (2.15 + 0.65 * vnoise(p * 0.09)) + barWarp;
  float s2 = abs(p.x - (axis1 + braid2)) / (1.18 + 0.40 * vnoise(p * 0.12 + 3.0)) + barWarp * 0.85;
  mainStream = max(0.0, min(s1, s2 + 0.25 * band(-25.0, 55.0, p.y)));

  // Smooth channel union prevents sharp artificial V-creases where distributary bars merge
  float c = smin(dist1 / width1, smin(dist2 / width2 + 0.55, dist3 / width3 + 0.32, 0.32), 0.35);
  // Taper channel incision above gorge apex (+Z) and before distant south valley rim (-Z)
  c = mix(c, 2.5, max(band(150.0, 210.0, p.y), band(-135.0, -210.0, p.y)));
  return c;
}

// True 3D heightfield glacial erratic boulders & alluvial cobble mounds (returns bump height in metres)
float erraticBoulders(vec2 p) {
  vec2 cell = floor(p / 5.4);
  float h = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = cell + vec2(float(i), float(j));
      vec3 rnd = hash32(id + vec2(51.3, 87.9));
      if (rnd.z < 0.72) continue;
      vec2 ctr = (id + 0.22 + 0.56 * rnd.xy) * 5.4;
      vec2 d = p - ctr;
      float r = 0.48 + 0.78 * fract(rnd.z * 7.3);
      float ang = rnd.x * TAU;
      vec2 dr = mat2(cos(ang), -sin(ang), sin(ang), cos(ang)) * d;
      float dist2 = dot(dr / vec2(r * 1.25, r * 0.85), dr / vec2(r * 1.25, r * 0.85));
      if (dist2 < 1.0) {
        float dome = sqrt(max(0.0, 1.0 - dist2));
        float facet = 0.80 + 0.20 * vnoise(p * 3.8 + rnd.xy * 11.0);
        h = max(h, r * 0.58 * dome * facet);
      }
    }
  }
  return h;
}

float height(vec2 p) {
  vec2 dApex = p - FAN_APEX;
  float r = length(dApex);
  float ang = atan(dApex.x, -dApex.y); // 0 directly down-fan (-Z)

  // Conical concave-up alluvial fan apron radiating from the gorge mouth
  float fanSlope = 29.0 * exp(-r / 175.0) + 0.032 * max(0.0, 175.0 - r);
  // Gentle transverse fan convexity + glacial outwash terraces
  float crossCamber = -5.5 * sq(sin(ang * 0.85)) * band(25.0, 180.0, r);
  float fanH = fanSlope + crossCamber;

  // Valley walls flanking the fan on left/right and soaring alpine headwall behind apex
  float gorgeSlot = exp(-sq((p.x + 10.0 - 12.0 * sin(p.y * 0.015)) / (32.0 + 0.18 * max(0.0, 160.0 - p.y))));
  float backWall = band(115.0, 290.0, p.y) * (1.0 - 0.42 * gorgeSlot * band(310.0, 165.0, p.y));
  float sideWalls = band(68.0, 230.0, abs(p.x + 6.0 - 0.10 * p.y)) * band(-20.0, 170.0, p.y);
  float alpineMask = sat(backWall + 0.78 * sideWalls);

  // Sculpted glaciated alpine massifs: broad asymmetric shoulders, cirque bowls, and faceted cliff faces (zero pinched tips!)
  float massifBase = fbm3(p * vec2(0.0034, 0.0030) + vec2(1.4, -0.8));
  float arete = ridgeFbm(p * vec2(0.0044, 0.0040) + vec2(2.1, -1.4));
  float cliffRibs = ridgeFbm(p * vec2(0.011, 0.009) - vec2(1.7, 3.2));
  float peaks = alpineMask * (48.0 * massifBase + 74.0 * arete * (0.65 + 0.45 * massifBase) + 22.0 * cliffRibs);
  // Far horizon massif (+Z headwall) + distant down-valley glacial rim hills (-Z for reverse view!)
  float farPeaks = band(250.0, 560.0, p.y) * (102.0 * ridgeFbm(p * 0.0031 + 5.1) + 46.0 * fbm3(p * 0.0068));
  float southRim = band(-140.0, -460.0, p.y) * (54.0 * ridgeFbm(p * 0.0036 + vec2(8.3, 2.1)) +
                                                 26.0 * fbm3(p * 0.009));

  // Micro-relief on fan terraces (boulder hummocks, old channel bars)
  float micro = (1.65 * fbm4(p * 0.032) + 0.38 * fbm3(p * 0.12)) * (1.0 - 0.65 * alpineMask);

  // Organic domain-warped braided wash incision with gently shelving cobble bars (zero hard ditch cut)
  float streamD;
  float ch = braidedChannel(p, streamD);
  float bankWarp = 0.26 * (fbm3(p * 0.14 + vec2(3.1, -2.4)) - 0.5);
  float chOrg = ch + bankWarp;
  float channelCut = (1.0 - band(0.28, 1.55, chOrg)) * 1.05 + (1.0 - band(0.75, 1.95, chOrg)) * 0.34;
  float streamCut = (1.0 - band(0.18, 1.38, streamD)) * 0.42;
  // True 3D glacial erratic boulders scattered on fan terraces and gravel margins (suppressed in active stream)
  float boulderMask = band(0.85, 1.55, streamD) * (1.0 - alpineMask) * band(180.0, 110.0, abs(p.y));
  float boulders = boulderMask > 0.01 ? erraticBoulders(p) * boulderMask : 0.0;

  return fanH + peaks + farPeaks + southRim + micro + boulders - channelCut - streamCut;
}

// Water depth proxy: gently feathers across shallow submerged cobble bars into deeper braided thalweg
float streamSurface(vec2 p, float groundY, out float streamMask, out float chMask) {
  float streamD;
  float ch = braidedChannel(p, streamD);
  chMask = 1.0 - band(0.65, 1.38, ch);
  streamMask = (1.0 - band(0.18, 1.18, streamD)) * band(158.0, 125.0, p.y) * band(-185.0, -125.0, p.y);
  return groundY + 0.26 * streamMask;
}

// High-contrast 8-sector categorical palette so adjacent azimuth sectors clearly differentiate
vec3 sectorPalette(float idx) {
  int k = int(mod(floor(idx + 0.5), 8.0));
  if (k == 0) return vec3(0.95, 0.26, 0.24); // crimson
  if (k == 1) return vec3(0.96, 0.68, 0.14); // amber
  if (k == 2) return vec3(0.76, 0.92, 0.18); // chartreuse
  if (k == 3) return vec3(0.14, 0.84, 0.72); // teal
  if (k == 4) return vec3(0.18, 0.54, 0.98); // cobalt
  if (k == 5) return vec3(0.56, 0.30, 0.96); // violet
  if (k == 6) return vec3(0.94, 0.26, 0.76); // magenta
  return vec3(0.98, 0.48, 0.22);             // coral-orange
}

// Procedural alpine sky with high cirrus wisps and warm sun glow
vec3 skyColor(vec3 v, vec3 sun, float tauP) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith = vec3(0.065, 0.185, 0.44);
  vec3 horizon = mix(vec3(0.62, 0.72, 0.82), vec3(0.95, 0.76, 0.56), pow(s, 2.6));
  vec3 c = mix(horizon, zenith, pow(sat(y), 0.48));
  c += vec3(0.55, 0.34, 0.16) * pow(s, 5.5) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.075);
  q = ROT * q * vec2(0.62, 1.35) + vec2(24.0, 7.0);
  // Subtle periodic cloud shimmer (strictly integer harmonic of tauP for seamless 3s loop)
  vec2 drift = vec2(0.025 * sin(tauP), 0.015 * cos(tauP));
  float cl = 0.62 * fbm4(q * 0.65 + drift) + 0.26 * fbm3(q * 2.2 + 4.1) + 0.12 * vnoise(q * 7.5);
  float clLit = 0.62 * fbm4((q + sun.xz * 0.10) * 0.65 + drift) + 0.26 * fbm3((q + sun.xz * 0.10) * 2.2 + 4.1);
  float vapor = band(0.50, 0.72, cl) * band(0.015, 0.18, y);
  float lit = sat(0.46 + 1.8 * (cl - clLit) + 0.40 * pow(s, 2.0));
  vec3 cDark = vec3(0.38, 0.46, 0.58);
  vec3 cBright = vec3(1.25, 1.06, 0.88);
  c = mix(c, mix(cDark, cBright, lit), vapor * 0.82);
  c += vec3(0.58, 0.36, 0.18) * pow(s, 28.0) + vec3(2.0, 1.55, 1.05) * band(0.9995, 0.99992, s);
  return c;
}

// ============================================================================
// DETERMINISTIC FOREST PLACEMENT & ECOLOGICAL MASK
// ============================================================================
struct SpruceInst {
  bool valid;
  vec2 root;
  float base;
  float h;
  float radius;
  float seed;
  float age;
  vec2 lean;
  vec3 leafCol;
  vec3 barkCol;
  float skirtFrac;
};

SpruceInst getSpruce(vec2 id) {
  SpruceInst sp;
  sp.valid = false;
  vec3 rnd = hash32(id + vec2(17.3, 41.7));
  float seed = hash12(id + vec2(93.1, 11.4));
  vec2 root = (id + 0.14 + 0.72 * rnd.xy) * TREE_CELL;

  // Keep trees cleanly rooted on vegetated fan terraces (matching height()'s warped bank edge)
  float streamD;
  float ch = braidedChannel(root, streamD);
  float bankWarp = 0.24 * (fbm3(root * 0.14 + vec2(3.1, -2.4)) - 0.5);
  float terrace = band(1.08, 1.54, ch + bankWarp);
  if (terrace <= 0.02) return sp;

  // Keep a clear foreground vista sightline around hero, close & reverse camera eyes
  float camClear = band(8.0, 15.5, length(root - EYE_HERO.xz)) *
                   band(4.8, 9.5, length(root - EYE_CLOSE.xz)) *
                   band(5.5, 11.5, length(root - EYE_REV.xz));
  if (camClear <= 0.02) return sp;

  float base = height(root);
  // Timberline fades naturally along upper alpine ridges
  float timberline = 1.0 - band(38.0, 66.0, base + 9.0 * (fbm3(root * 0.018) - 0.5));
  if (timberline <= 0.02) return sp;

  // Slope check (quick 2-tap gradient)
  float gx = height(root + vec2(1.5, 0.0)) - base;
  float gz = height(root + vec2(0.0, 1.5)) - base;
  float steep = length(vec2(gx, gz)) / 1.5;
  float slopeOk = 1.0 - band(0.52, 0.92, steep);

  float standNoise = fbm3(root * 0.024 + 5.3);
  float density = terrace * timberline * slopeOk * camClear * (0.58 + 0.42 * band(0.22, 0.68, standNoise));
  if (rnd.z >= density) return sp;

  sp.valid = true;
  sp.root = root;
  sp.base = base;
  sp.seed = seed;
  // Stature reduces gently near timberline and channel margins
  float vigor = mix(0.62, 1.12, timberline * terrace);
  sp.age = sat(0.20 + 0.80 * seed);
  sp.h = (5.8 + 11.8 * (0.35 * seed + 0.65 * sq(seed))) * vigor;
  sp.radius = (1.55 + 1.55 * sp.age) * (0.78 + 0.32 * hash12(id + 63.2)) * mix(0.82, 1.08, vigor);
  sp.lean = (hash22(id + 129.0) - 0.5) * 0.055;
  // Phenotype variation: silvery blue-spruce to deep boreal emerald-spruce
  float blueTrait = sat(0.5 * standNoise + 0.5 * hash12(id + 207.0));
  vec3 deepEmerald = vec3(0.024, 0.072, 0.036);
  vec3 blueSpruce = vec3(0.030, 0.088, 0.078);
  vec3 warmSpruce = vec3(0.044, 0.095, 0.034);
  sp.leafCol = mix(mix(deepEmerald, warmSpruce, hash12(id + 311.0) * 0.65), blueSpruce, blueTrait * 0.62);
  sp.barkCol = mix(vec3(0.095, 0.068, 0.050), vec3(0.135, 0.092, 0.068), rnd.x);
  sp.skirtFrac = 0.09 + 0.08 * rnd.y;
  return sp;
}

// ============================================================================
// EXPLICIT NEAR CONIFER INTERSECTION (Tapered trunk + whorled limbs + bough sprays)
// ============================================================================
void intersectLimb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 bark,
                   inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                   inout float occl, inout vec3 diagCol) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < 1e-4) return;
  axis /= L;
  vec3 q = o - foot;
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
  vec2 rings = vec2(angle * 16.0, pos.y * 0.55);
  float furrow = band(0.36, 0.68, 0.62 * vnoise(rings) + 0.38 * vnoise(rings * 2.7));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis + tang * (vnoise(rings + vec2(0.08, 0.0)) - vnoise(rings - vec2(0.08, 0.0))) * 3.4);
  albedo = bark * (0.38 + 0.78 * furrow + 0.20 * vnoise(pos.xy * 4.2 + pos.z));
  occl = 0.52 + 0.48 * furrow;
  matId = 1; // bark
  t = at;
  diagCol = vec3(0.42, 0.92, 0.36); // bright lime-green explicit bark
}

void intersectBoughSpray(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 lean, vec3 leafBase,
                         float seed, float crownU, inout float t, inout vec3 norm, inout vec3 albedo,
                         inout int matId, inout float occl, inout vec3 diagCol) {
  vec3 p = o - center;
  vec3 dir = v;
  p.xz -= lean * p.y;
  dir.xz -= lean * dir.y;
  vec3 a = dir / radii;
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
  float stride = max(0.024, (mid + halfSpan - nearT) / 10.0);
  for (int j = 0; j < 11; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 field = pos.xz * 1.45 + pos.y * vec2(0.48, -0.72);
    float clump = 0.58 * vnoise(field * 1.9 + seed * 13.0) +
                  0.42 * vnoise((pos.xy + pos.z * 0.42) * 5.2 + seed);
    float micro = (1.0 - band(28.0, 95.0, at)) * (vnoise(field * 13.5) - 0.5);
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = 0.5 + 0.5 * cos(az * 7.0 + seed * 7.0 + 1.9 * radial.y);
    float droop = radial.y + 0.30 * rH * rH - 0.08;
    float fill = 1.0 - rH * rH - 1.85 * droop * droop - 0.42 * (1.0 - fan) * rH;
    if (fill > 0.30 + (clump - 0.45) * 1.42 + micro * 0.50) {
      found = true;
      leaves = clump + 0.48 * micro;
      break;
    }
    at += stride;
  }
  if (!found) return;

  vec3 g = radial / radii;
  g.y -= dot(lean, g.xz);
  vec3 gN = normalize(g);
  vec2 f = pos.xz + pos.y * vec2(0.47, -0.73);
  norm = normalize(gN + 1.85 * vec3(vnoise(f * 5.4 + 8.0) - 0.5,
                                    vnoise(pos.xy * 5.6) - 0.44,
                                    vnoise(f * 4.9 + 19.0) - 0.5));
  float outer = sat(0.55 * length(radial) + 0.45 * (radial.y * 0.5 + 0.5));
  // Subtle fresh-tip highlight on outer sunlit spruce shoots
  vec3 tipTint = mix(leafBase, leafBase * vec3(1.45, 1.55, 1.05), band(0.55, 0.95, outer) * 0.42);
  albedo = tipTint * (0.48 + 0.86 * sat(leaves) + 0.22 * vnoise(pos.xy * 12.0 + pos.z * 2.2));
  occl = sat(0.24 + 0.76 * outer) * (0.62 + 0.38 * crownU);
  matId = 2; // conifer foliage
  t = at;
  diagCol = vec3(0.14, 0.76, 0.32) * (0.72 + 0.28 * outer); // explicit emerald conifer
}

void intersectExplicitSpruce(vec3 o, vec3 v, SpruceInst sp, float startDist, float tauP, bool shadowPass,
                             inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                             inout float occl, inout int repType, inout vec3 diag1, inout vec3 diag2) {
  vec3 origin = vec3(sp.root.x, sp.base, sp.root.y);
  // Seamless 3-second wind sway (integer harmonic of tauP)
  float windPhase = tauP - dot(sp.root, vec2(0.06, 0.04)) + sp.seed * TAU;
  vec2 sway = vec2(sin(windPhase) + 0.35 * sin(2.0 * windPhase + 1.1),
                   0.55 * cos(windPhase + 0.7)) * (0.016 * sp.h);
  vec3 tip = origin + vec3(sp.lean.x * sp.h + sway.x, sp.h, sp.lean.y * sp.h + sway.y);

  float prevT = t;
  vec3 d1 = vec3(0.0);
  // Grounded tapered trunk with subtle root buttress flare into the fan terrace
  float baseR = 0.11 + 0.17 * sp.age;
  intersectLimb(o, v, origin - vec3(0.0, 0.45, 0.0), origin + vec3(0.0, 0.65, 0.0), baseR * 1.38, baseR * 0.96, sp.barkCol * 0.78,
                t, norm, albedo, matId, occl, d1);
  intersectLimb(o, v, origin + vec3(0.0, 0.40, 0.0), tip, baseR * 0.98, 0.02, sp.barkCol,
                t, norm, albedo, matId, occl, d1);

  int count = shadowPass ? 10 : (startDist < 38.0 ? 22 : 16);
  for (int j = 0; j < 22; j++) {
    if (j >= count) break;
    float u = (float(j) + 0.32) / float(count);
    float ang = float(j) * 2.39996 + sp.seed * TAU;
    vec2 side = vec2(cos(ang), sin(ang));
    vec2 perp = vec2(-side.y, side.x);
    // Conical spruce profile with fuller lower whorls and narrow spire leader
    float profile = pow(max(1.0 - 0.90 * u, 0.04), 0.85);
    float bLen = sp.radius * profile * (0.76 + 0.34 * hash12(sp.root + float(j) * 3.1));
    float by = sp.skirtFrac + (0.97 - sp.skirtFrac) * u;
    vec3 joint = mix(origin, tip, by);
    vec3 endP = joint + vec3(side.x * bLen, -bLen * (0.28 - 0.14 * u + 0.14 * sp.seed), side.y * bLen);
    if (!shadowPass && startDist < 42.0 && j < 18) {
      intersectLimb(o, v, joint, endP, 0.042 + 0.034 * (1.0 - u), 0.011, sp.barkCol,
                    t, norm, albedo, matId, occl, d1);
    }
    int sprays = shadowPass ? 1 : (startDist < 45.0 ? 3 : 2);
    for (int k = 0; k < 3; k++) {
      if (k >= sprays) break;
      float f = sprays == 1 ? 0.56 : (0.34 + 0.31 * float(k));
      vec3 spray = mix(joint, endP, f);
      spray.xz += perp * 0.18 * bLen * sin(float(k) * 4.1 + ang);
      vec3 rad = vec3(0.46 * bLen + 0.14, 0.21 * bLen + 0.11, 0.42 * bLen + 0.13);
      intersectBoughSpray(o, v, spray, rad, side * 0.20, sp.leafCol, sp.seed + u + float(k) * 0.31, u,
                          t, norm, albedo, matId, occl, d1);
    }
  }
  if (t < prevT) {
    repType = 1; // explicit branching 3D conifer
    diag1 = d1;
    diag2 = vec3(0.95, 0.46, 0.12) * (0.72 + 0.28 * occl); // vivid orange = explicit 3D
  }
}

// ============================================================================
// PROCEDURAL VIEW-DEPENDENT MULTI-AZIMUTH IMPOSTOR SLICES (N = 8 AZIMUTH VIEWS)
// Evaluates two adjacent canonical azimuth views (k0, k1) for the current camera
// direction, computes per-view silhouette coverage, normal, albedo, and depth offset,
// and blends adjacent views with parallax depth refinement and true ray depth testing.
// ============================================================================
struct ImpostorSample {
  float alpha;
  float depthOff; // forward relief toward camera in [-1, 1] * radius
  vec3 normalLocal; // x = right, y = up, z = toward view
  vec3 albedo;
  float occl;
  bool isTrunk;
};

ImpostorSample evalImpostorSlice(vec2 uv, float viewIdx, SpruceInst sp, float windSway) {
  // uv.x in [-1, 1] across crown width, uv.y in [0, 1] from ground base to spire tip
  ImpostorSample s;
  s.alpha = 0.0;
  s.depthOff = 0.0;
  s.normalLocal = vec3(0.0, 0.2, 1.0);
  s.albedo = sp.leafCol;
  s.occl = 0.6;
  s.isTrunk = false;

  float az = viewIdx * (TAU / 8.0);
  // Periodic 2D unit-circle azimuth vector guarantees exact C-infinity continuity across the k=7 <-> k=0 seam!
  vec2 azDir = vec2(cos(az), sin(az));
  float u = uv.y;
  // Wind sway shifts upper spire horizontally in slice space
  float x = uv.x - windSway * max(u, 0.0) * max(u, 0.0);
  float ax = abs(x);

  // Conical envelope matching explicit spruce profile (crisp tapering spire)
  float crownT = sat((u - sp.skirtFrac) / max(1.0 - sp.skirtFrac, 0.1));
  float coneR = pow(max(1.0 - 0.95 * crownT, 0.0), 0.88) * band(sp.skirtFrac - 0.03, sp.skirtFrac + 0.07, u);

  // View-dependent whorl projection: smooth periodic azimuth-warped tiers break up pagoda regularity
  float tierFreq = 10.5 + 5.0 * sp.age;
  float tierWarp = 0.58 * (vnoise(vec2(crownT * 3.8 + sp.seed * 17.0, 1.35 * azDir.x + 1.15 * azDir.y + x * 1.2)) - 0.5);
  float tierCoord = crownT * tierFreq + tierWarp;
  float tierIdx = floor(tierCoord);
  float tierFrac = tierCoord - tierIdx;

  // Deterministic azimuth-projected bough lobe left/right asymmetry per tier (strictly 2*PI periodic)
  float boughAng = tierIdx * 2.39996 + sp.seed * TAU - az;
  float projX = cos(boughAng);
  float projZ = sin(boughAng); // depth protrusion toward/away from viewer in this azimuth view
  float boughAng2 = (tierIdx + 0.5) * 2.39996 + sp.seed * TAU - az;
  float projX2 = cos(boughAng2);
  float projZ2 = sin(boughAng2);

  // Irregular drooping spruce bough arms matching explicit 3D whorls (varied reach left vs right)
  float sideBias = 0.32 * projX * sign(x) + 0.20 * projX2 * cos(tierCoord * PI + sp.seed * 5.0);
  float droopCurve = 0.28 * ax * (1.0 - 0.45 * crownT);
  float tierWave = pow(0.5 + 0.5 * sin((tierCoord + droopCurve * 3.2) * TAU + projX * 1.7), 1.35);
  float boughTip = band(0.28, 0.86, tierWave);

  // High-frequency needle spray clumping parameterized periodically on the azimuth circle (no k=7->0 jump!)
  vec2 azOff = azDir * 1.65;
  vec2 sliceCoord = vec2(x * 4.4, u * 13.5 + sp.seed * 7.0);
  float clump = 0.54 * vnoise(sliceCoord * 2.1 + azOff + vec2(sp.seed * 19.0, sp.seed * 7.3)) +
                0.30 * vnoise(sliceCoord * 5.6 - azOff * 1.8 + vec2(4.7, 9.1)) +
                0.16 * vnoise(sliceCoord * 12.4 + azOff.yx * 2.4 + vec2(1.3, 5.9));
  float fineNeedles = vnoise(sliceCoord * 14.5 + azOff * 3.1 + vec2(1.3, 8.2));

  float edgeR = coneR * (0.62 + 0.46 * boughTip + sideBias) + (clump - 0.48) * 0.36 * coneR;
  float signedEdge = edgeR - ax;

  // Crisp inter-whorl sky gaps near outer tips & narrow spire top (matches explicit branching!)
  float outerFrac = sat(ax / max(edgeR, 0.04));
  float gapCut = (0.18 * outerFrac + 0.22 * band(0.55, 0.96, crownT)) * (1.0 - boughTip) +
                 max(0.0, 0.48 - clump) * 0.28 * outerFrac;
  float crownAlpha = band(-0.025, 0.065, signedEdge - gapCut) *
                     band(sp.skirtFrac - 0.02, sp.skirtFrac + 0.05, u) *
                     (1.0 - band(0.96, 1.01, u));

  // Exposed lower trunk extending firmly below sp.base (u down to -0.16) with root-collar flare so trunks never float on slopes
  float uClamped = sat(u);
  float rootFlare = 1.0 + 0.52 * (1.0 - band(-0.04, 0.09, u));
  float trunkHalfW = mix(0.082, 0.016, uClamped) * (0.72 + 0.32 * sp.age) * rootFlare;
  float trunkMask = 1.0 - band(trunkHalfW * 0.72, trunkHalfW * 1.22, ax);
  float trunkVis = trunkMask * band(-0.18, -0.14, u) * (1.0 - band(sp.skirtFrac + 0.02, sp.skirtFrac + 0.14, u));
  // Thin spire leader visible through upper gaps
  float leaderVis = trunkMask * band(0.70, 0.96, crownT) * (1.0 - band(0.96, 1.01, u)) * 0.85;
  trunkVis = max(trunkVis, leaderVis);

  if (crownAlpha < 0.02 && trunkVis < 0.02) return s;

  if (trunkVis > crownAlpha) {
    s.alpha = trunkVis;
    s.isTrunk = true;
    float nx = clamp(x / max(trunkHalfW, 0.01), -1.0, 1.0);
    float nz = sqrt(max(0.05, 1.0 - nx * nx));
    // Keep trunk depth relief compact so base anchors tightly to fan slope
    s.depthOff = 0.06 * nz;
    s.normalLocal = normalize(vec3(nx, 0.0, nz));
    float barkVar = 0.55 + 0.45 * vnoise(vec2(nx * 6.0 + azDir.x * 2.2, u * 26.0 + azDir.y * 1.7));
    // Grounded mossy-shadow collar at base contact
    float baseContact = 0.52 + 0.48 * band(-0.02, 0.09, u);
    s.albedo = sp.barkCol * barkVar * baseContact;
    s.occl = (0.46 + 0.34 * nz) * baseContact;
    return s;
  }

  // Cylindrical + tiered bough depth relief encoded in this azimuth slice
  float rNorm = clamp(x / max(edgeR, 0.04), -1.0, 1.0);
  float cylZ = sqrt(max(0.02, 1.0 - rNorm * rNorm));
  // Protruding front boughs have positive depth offset (closer to camera than slice plane)
  float boughProtrude = 0.28 * (0.5 + 0.5 * projZ) * boughTip + 0.18 * (clump - 0.45);
  s.depthOff = (0.76 * cylZ + boughProtrude) * coneR;

  // Normal combines conical envelope, drooping bough pad upward tilt, dark undersides, and needle grain
  float padTop = band(0.35, 0.85, tierFrac);
  float ny = 0.55 * padTop - 0.42 * (1.0 - padTop) + 0.20 * crownT + 0.42 * (clump - 0.5);
  vec3 nLoc = normalize(vec3(rNorm * 0.90 + 0.55 * (fineNeedles - 0.5),
                             ny,
                             max(0.18, cylZ) + 0.28 * boughProtrude));
  s.normalLocal = nLoc;
  s.alpha = crownAlpha;

  float outer = sat(0.42 * abs(rNorm) + 0.38 * boughTip + 0.24 * crownT);
  vec3 tipTint = mix(sp.leafCol, sp.leafCol * vec3(1.45, 1.54, 1.06), band(0.50, 0.92, outer) * 0.44);
  // Dark shadowed cavity underneath each drooping bough tier
  float tierShade = 0.64 + 0.36 * padTop;
  s.albedo = tipTint * (0.44 + 0.88 * clump + 0.24 * fineNeedles) * tierShade;
  s.occl = sat(0.22 + 0.76 * (0.48 * cylZ + 0.52 * outer)) * (0.56 + 0.44 * crownT) * tierShade;
  return s;
}

void intersectImpostorSpruce(vec3 o, vec3 v, vec3 viewRefEye, SpruceInst sp, float tauP, bool shadowPass,
                             inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
                             inout float occl, inout int repType, inout vec3 diag1, inout vec3 diag2) {
  vec3 origin = vec3(sp.root.x, sp.base, sp.root.y);
  // View direction in horizontal XZ from tree axis toward reference camera (strictly view-dependent)
  vec2 toCam = viewRefEye.xz - sp.root;
  float camDist = length(toCam);
  vec2 fwdXZ = camDist > 1e-4 ? toCam / camDist : vec2(0.0, -1.0);
  // For shadow rays, orient the impostor slice toward the ray origin (sun direction) so shadows have full width
  vec2 sliceFwd = shadowPass ? normalize(vec2(-v.x, -v.z) + vec2(1e-5, 0.0)) : fwdXZ;
  vec2 sliceRight = vec2(-sliceFwd.y, sliceFwd.x);

  // Intersect ray with vertical impostor slice plane passing through tree center
  float denom = dot(v.xz, sliceFwd);
  if (abs(denom) < 1e-4) return;
  float tPlane = dot(sp.root - o.xz, sliceFwd) / denom;
  // Tight radial margin so depth-offset relief can pull hit slightly in front of slice plane
  if (tPlane <= 0.1 || tPlane - sp.radius >= t) return;

  vec3 hitP = o + v * tPlane;
  vec2 relXZ = hitP.xz - sp.root;
  float uLocal = dot(relXZ, sliceRight) / max(sp.radius, 0.1);
  float vLocal = (hitP.y - sp.base) / max(sp.h, 0.1);
  if (abs(uLocal) > 1.25 || vLocal < -0.17 || vLocal > 1.08) return;

  // Select two adjacent discrete azimuth views out of 8 sectors around the tree
  float phi = atan(sliceFwd.y, sliceFwd.x); // [-PI, PI]
  if (phi < 0.0) phi += TAU;
  float sectorF = phi * (8.0 / TAU);
  float k0 = floor(sectorF);
  float fracW = sectorF - k0;
  float k1 = mod(k0 + 1.0, 8.0);
  float wBlend = smoothstep(0.10, 0.90, fracW);

  // Seamless 3-second wind sway projected onto slice right axis
  float windPhase = tauP - dot(sp.root, vec2(0.06, 0.04)) + sp.seed * TAU;
  vec2 swayW = vec2(sin(windPhase) + 0.35 * sin(2.0 * windPhase + 1.1),
                    0.55 * cos(windPhase + 0.7)) * 0.075;
  float swayU = dot(swayW, sliceRight);

  // Pass 1: sample both adjacent azimuth slices at initial plane UV
  vec2 uv0 = vec2(uLocal, vLocal);
  ImpostorSample s0 = evalImpostorSlice(uv0, k0, sp, swayU);
  ImpostorSample s1 = evalImpostorSlice(uv0, k1, sp, swayU);

  // Parallax vertical refinement using blended depth offset so elevated/low views preserve 3D profile
  float roughDepth = mix(s0.depthOff, s1.depthOff, wBlend) * sp.radius;
  float pitchRatio = v.y / max(length(v.xz), 0.05);
  float vParallax = vLocal - (roughDepth * pitchRatio) / max(sp.h, 0.1);
  if (abs(vParallax - vLocal) > 0.008 && !shadowPass) {
    vec2 uvP = vec2(uLocal, vParallax);
    s0 = evalImpostorSlice(uvP, k0, sp, swayU);
    s1 = evalImpostorSlice(uvP, k1, sp, swayU);
  }

  // Depth-aware adjacent-view blending with silhouette-preserving union bias at midpoint seam
  float w0 = (1.0 - wBlend) * (0.20 + 0.80 * s0.alpha);
  float w1 = wBlend * (0.20 + 0.80 * s1.alpha);
  float wSum = max(w0 + w1, 1e-4);
  float alphaLin = mix(s0.alpha, s1.alpha, wBlend);
  float alpha = mix(alphaLin, max(s0.alpha, s1.alpha), 0.34 * sin(wBlend * PI));
  if (alpha < 0.44) return;

  float depthOff = (s0.depthOff * w0 + s1.depthOff * w1) / wSum;
  // Pull effective ray intersection forward along ray by relief depth so neighboring impostors depth-sort accurately
  float tEff = tPlane - depthOff * sp.radius * 0.85;
  if (tEff <= 0.05 || tEff >= t) return;

  vec3 nLoc = normalize((s0.normalLocal * w0 + s1.normalLocal * w1) / wSum);
  vec3 worldN = normalize(vec3(sliceRight.x * nLoc.x + sliceFwd.x * nLoc.z,
                               nLoc.y,
                               sliceRight.y * nLoc.x + sliceFwd.y * nLoc.z));
  vec3 alb = (s0.albedo * w0 + s1.albedo * w1) / wSum;
  float occ = (s0.occl * w0 + s1.occl * w1) / wSum;

  t = tEff;
  norm = worldN;
  albedo = alb;
  occl = occ;
  matId = (s0.isTrunk && s1.isTrunk) ? 1 : 2;
  repType = 2; // multi-azimuth impostor slice

  // Diagnostic 1: Primary azimuth sector hue, bright white band where adjacent views blend, depth contours
  vec3 c0 = sectorPalette(k0);
  vec3 c1 = sectorPalette(k1);
  float seam = 1.0 - abs(2.0 * fracW - 1.0); // peaks at 1.0 at exact midpoint between adjacent views
  float depthBand = 0.72 + 0.28 * sin(depthOff * 22.0);
  diag1 = mix(mix(c0, c1, wBlend) * depthBand, vec3(0.96, 0.98, 1.0), band(0.55, 0.92, seam) * 0.65);

  // Diagnostic 2: Impostor representation in crisp cyan-blue modulated by depth relief
  diag2 = mix(vec3(0.08, 0.58, 0.88), vec3(0.32, 0.92, 0.98), sat(depthOff * 1.2 + 0.2));
}

// ============================================================================
// DDA FOREST TRAVERSAL (Explicit near conifers vs Multi-azimuth impostor slices)
// ============================================================================
void visitCell(vec3 o, vec3 v, vec3 viewRefEye, vec2 id, float explicitCutoff, float maxRange,
               float tauP, bool shadowPass,
               inout float t, inout vec3 norm, inout vec3 albedo, inout int matId,
               inout float occl, inout int repType, inout vec3 diag1, inout vec3 diag2) {
  SpruceInst sp = getSpruce(id);
  if (!sp.valid) return;

  // Conservative 2D cylinder bound around tree root
  vec2 rel = sp.root - o.xz;
  float vv = dot(v.xz, v.xz);
  float proj = dot(rel, v.xz) / max(vv, 1e-6);
  float boundR = sp.radius * 1.18 + 0.35;
  vec2 perp = rel - proj * v.xz;
  float ds = boundR * boundR - dot(perp, perp);
  if (ds < 0.0) return;
  float reach = sqrt(ds / max(vv, 1e-6));
  float startT = max(0.0, proj - reach);
  float endT = min(t, proj + reach);
  if (startT > endT || startT > maxRange) return;

  // Vertical AABB cull (generous lower margin so sloped-terrace trunks extend firmly into fan terrain)
  float y0 = o.y + v.y * startT;
  float y1 = o.y + v.y * endT;
  if (min(y0, y1) > sp.base + sp.h * 1.08 || max(y0, y1) < sp.base - 1.6) return;

  // Representation selection based on horizontal distance from viewer camera to tree root
  float distToCam = length(sp.root - viewRefEye.xz);
  bool useExplicit = (!shadowPass && distToCam < explicitCutoff) || (shadowPass && distToCam < 28.0);

  if (useExplicit) {
    intersectExplicitSpruce(o, v, sp, startT, tauP, shadowPass,
                            t, norm, albedo, matId, occl, repType, diag1, diag2);
  } else {
    intersectImpostorSpruce(o, v, viewRefEye, sp, tauP, shadowPass,
                            t, norm, albedo, matId, occl, repType, diag1, diag2);
  }
}

bool traceForest(vec3 o, vec3 v, vec3 viewRefEye, float limit, float explicitCutoff, float maxRange,
                 float tauP, bool shadowPass,
                 out float t, out vec3 norm, out vec3 albedo, out int matId,
                 out float occl, out int repType, out vec3 diag1, out vec3 diag2) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  albedo = vec3(0.0);
  matId = 2;
  occl = 1.0;
  repType = 0;
  diag1 = vec3(0.0);
  diag2 = vec3(0.0);

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / TREE_CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * TREE_CELL - o.xz) / dir;
  vec2 delta = TREE_CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitCell(o, v, viewRefEye, id + vec2(float(k), float(j)), explicitCutoff, maxRange, tauP, shadowPass,
                t, norm, albedo, matId, occl, repType, diag1, diag2);
    }
  }

  int maxCells = shadowPass ? 16 : 64;
  for (int stepIdx = 0; stepIdx < 64; stepIdx++) {
    if (stepIdx >= maxCells) break;
    float entry = min(next.x, next.y);
    if (entry >= min(t, maxRange)) break;
    if (next.x < next.y) {
      id.x += sg.x;
      next.x += delta.x;
      for (int k = -1; k <= 1; k++) {
        visitCell(o, v, viewRefEye, id + vec2(sg.x, float(k)), explicitCutoff, maxRange, tauP, shadowPass,
                  t, norm, albedo, matId, occl, repType, diag1, diag2);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitCell(o, v, viewRefEye, id + vec2(float(k), sg.y), explicitCutoff, maxRange, tauP, shadowPass,
                  t, norm, albedo, matId, occl, repType, diag1, diag2);
      }
    }
  }
  return t < limit;
}

// Local ground-contact ambient occlusion under nearby spruce trees
float treeGroundAO(vec2 q) {
  vec2 cid = floor(q / TREE_CELL);
  float ao = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      SpruceInst sp = getSpruce(cid + vec2(float(i), float(j)));
      if (!sp.valid) continue;
      float d = length(q - sp.root);
      ao = max(ao, (1.0 - band(0.15 * sp.radius, 1.05 * sp.radius, d)) * 0.78);
    }
  }
  return ao;
}

// Terrain albedo: braided glacial cobbles, subalpine moss/duff terraces, 3D erratics, granite scree, snow peaks
vec3 terrainMaterial(vec3 p, vec3 N, float px, out float cobbleMask, out float snowMask) {
  vec2 q = p.xz;
  float streamD;
  float ch = braidedChannel(q, streamD);
  float bankNoise = 0.28 * (fbm3(q * 0.16 + vec2(3.1, -2.4)) - 0.5) + 0.12 * (vnoise(q * 0.62) - 0.5);
  cobbleMask = 1.0 - band(0.54, 1.36, ch + bankNoise);

  float f = fbm4(q * 0.14);
  float cobbleFade = 1.0 - band(0.03, 0.26, px);
  // Multi-scale glacial shingle & rounded granite/slate river cobbles
  float cobbleLarge = vnoise(q * 1.9 + 1.4 * fbm3(q * 0.45));
  float cobbleFine = vnoise(q * 7.8 + 2.1 * cobbleLarge);
  float cobbleSpeck = 0.55 * cobbleLarge + 0.45 * cobbleFine;
  vec3 stoneLight = vec3(0.42, 0.40, 0.37);
  vec3 stoneMid = vec3(0.24, 0.235, 0.225);
  vec3 stoneDark = vec3(0.11, 0.118, 0.125);
  vec3 gravelDry = mix(stoneDark, mix(stoneMid, stoneLight, band(0.32, 0.78, cobbleSpeck)), 0.42 + 0.58 * cobbleFade);
  // Interwoven dry silt & sedge-colonized upper shingle bars
  gravelDry = mix(gravelDry, vec3(0.32, 0.29, 0.25), band(0.55, 0.85, f) * 0.35);
  vec3 gravelWet = mix(vec3(0.075, 0.088, 0.092), vec3(0.15, 0.16, 0.155), cobbleSpeck);
  float wetMargin = 1.0 - band(0.68, 1.48, streamD + 0.24 * (f - 0.5));
  vec3 washCol = mix(gravelDry, gravelWet, wetMargin * 0.88);

  // Vegetated fan terraces: needle duff, feather moss, olive-russet subalpine heath
  vec3 duff = mix(vec3(0.074, 0.054, 0.030), vec3(0.135, 0.098, 0.050), f);
  vec3 moss = mix(vec3(0.048, 0.098, 0.034), vec3(0.138, 0.158, 0.052), fbm3(q * 0.42));
  vec3 heath = vec3(0.175, 0.112, 0.048);
  vec3 terraceCol = mix(moss, duff, band(0.34, 0.70, fbm3(q * 0.085 + 3.1)));
  terraceCol = mix(terraceCol, heath, band(0.60, 0.85, fbm3(q * 0.19 - 4.2)) * 0.48);

  // Distant dense spruce canopy floor darkening (continuous understory beyond impostor range)
  float distCanopy = band(160.0, 290.0, length(q - EYE_HERO.xz)) * (1.0 - band(38.0, 64.0, p.y));
  vec3 farForest = mix(vec3(0.022, 0.062, 0.036), vec3(0.040, 0.082, 0.058), fbm3(q * 0.07));
  terraceCol = mix(terraceCol, farForest, distCanopy * 0.78);

  vec3 baseCol = mix(terraceCol, washCol, cobbleMask);

  // True 3D displaced glacial erratic boulders shaded as lichen-mottled granite (matches height()!)
  float bH = abs(q.y) < 160.0 ? erraticBoulders(q) : 0.0;
  if (bH > 0.03) {
    float lichen = band(0.55, 0.82, vnoise(q * 3.4 + 7.2)) * band(0.45, 0.88, N.y);
    vec3 erraticRock = mix(vec3(0.18, 0.19, 0.20), vec3(0.36, 0.35, 0.33), fbm3(q * 2.5));
    erraticRock = mix(erraticRock, vec3(0.18, 0.24, 0.10), lichen * 0.65);
    baseCol = mix(baseCol, erraticRock, band(0.03, 0.18, bH));
  }

  // Alpine granite scree & stratified cliff faces on high ridges
  float highRock = band(36.0, 72.0, p.y + 10.0 * (f - 0.5));
  float cliff = 1.0 - band(0.50, 0.84, N.y);
  float strata = 0.5 + 0.5 * sin(p.y * 0.45 + 6.0 * fbm3(q * 0.04));
  vec3 granite = mix(vec3(0.095, 0.108, 0.128), vec3(0.27, 0.28, 0.30), fbm4(q * 0.09 + p.y * 0.06) * 0.7 + 0.3 * strata);
  baseCol = mix(baseCol, granite, sat(max(highRock * 0.88, cliff * band(18.0, 48.0, p.y))));

  // High-altitude glacial snowfields & sunlit couloirs (exposed dark rock faces stay dramatic!)
  snowMask = band(64.0, 118.0, p.y + 18.0 * (f - 0.38)) * band(0.54, 0.82, N.y + 0.14 * (f - 0.5));
  vec3 snowCol = mix(vec3(0.72, 0.80, 0.89), vec3(0.95, 0.97, 0.99), f);
  baseCol = mix(baseCol, snowCol, snowMask);
  return baseCol;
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

  // Camera selection honoring terrain + standalone uniform contract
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
    eye.y += height(eye.xz);
    look.y += height(look.xz);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;
  // Ensure lateral slide never dips below local terrain
  eye.y = max(eye.y, height(eye.xz) + 1.2);

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(fwd + 0.52 * (uv.x * right + uv.y * up));

  // Lighting mode resolution (uLightMode takes precedence for grazing=2, backlit=3, grayscale=1)
  vec3 sunDir = SUN_HERO;
  vec3 sunCol = vec3(2.25, 1.82, 1.32);
  vec3 skyAmb = vec3(0.24, 0.36, 0.56);
  vec3 bounceCol = vec3(0.14, 0.15, 0.13);
  if (uLight == 1) {
    sunDir = vec3(0.28, 0.88, 0.38);
    sunCol = vec3(1.75, 1.72, 1.66);
  } else if (uLight == 2 || uLightMode == 2) {
    sunDir = vec3(0.88, 0.16, 0.44);
    sunCol = vec3(2.45, 1.54, 0.88);
    skyAmb = vec3(0.20, 0.30, 0.48);
  }
  if (uLightMode == 3) {
    // Dramatic backlit sun perched behind the alpine valley gorge
    sunDir = vec3(-0.18, 0.24, 0.95);
    sunCol = vec3(2.55, 1.68, 0.96);
    skyAmb = vec3(0.22, 0.32, 0.50);
  }
  vec3 sun = normalize(sunDir);

  // Primary terrain raymarch with ceiling early-exit & bisection refinement
  float t = 0.0, lo = 0.0;
  bool hit = false;
  float ceiling = 240.0;
  if (eye.y > ceiling) {
    t = v.y < 0.0 ? (eye.y - ceiling) / -v.y : FAR + 1.0;
  }
  int maxSteps = uReference ? 1300 : 760;
  for (int i = 0; i < 1300; i++) {
    if (i >= maxSteps || t > FAR) break;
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
    float stepScale = uReference ? 0.48 : 1.0;
    float minS = stepScale * max(UNIT * 0.0018, t * (i < (uReference ? 520 : 280) ? 0.0018 : 0.0055));
    float safeS = min(gap / (0.20 + max(0.0, -v.y) + (uReference ? SLOPE * 1.6 : SLOPE) * length(v.xz)), FAR * 0.015);
    t += max(minS, safeS);
  }

  vec3 color = skyColor(v, sun, tauP);
  float explicitCutoff = uReference ? EXPLICIT_REF : EXPLICIT_NEAR;
  float maxForestRange = uReference ? 340.0 : 275.0;

  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      if (pm.y > height(pm.xz)) lo = m;
      else t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float groundY = height(q);
    float footprint = max(0.0001, t / max(uResolution.y, 1.0));
    float e = max(UNIT * 0.0015, footprint * 0.78);
    vec2 dx = vec2(e, 0.0);
    float hx = height(q + dx) - height(q - dx);
    float hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));

    float cobbleMask, snowMask;
    vec3 albedo = terrainMaterial(vec3(q.x, groundY, q.y), normal, footprint, cobbleMask, snowMask);
    float well = treeGroundAO(q);

    // Subtle micro-bump on cobbles & forest floor (stronger stony relief on glacial shingle)
    float bumpScale = UNIT * (cobbleMask > 0.3 ? 0.024 : 0.036);
    vec2 bq = q / bumpScale;
    float fade = 1.0 - band(0.10, 0.78, footprint / bumpScale);
    float bumpAmp = mix(0.24, 0.48, cobbleMask);
    normal = normalize(normal + fade * bumpAmp * vec3(vnoise(bq + 0.12) - vnoise(bq - 0.12), 0.0,
                                                      vnoise(bq + vec2(0.12, -0.12)) - vnoise(bq - vec2(0.12, -0.12))));
    albedo *= 0.88 + 0.22 * fbm3(q * 0.75);

    // Terrain self-shadowing
    float vis = 1.0;
    float reach = UNIT * 0.025;
    for (int i = 0; i < 42; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (UNIT * 0.005 + reach * 0.06)));
      if (vis < 0.01) break;
      reach += clamp(g * 0.58, reach * 0.11 + UNIT * 0.008, reach * 0.28 + UNIT * 0.05);
    }

    // Softened dappled conifer shadows onto alluvial fan terraces and cobble washes
    if (vis > 0.05 && t < 185.0) {
      float st, socc;
      vec3 sn, sa, sd1, sd2;
      int sm, srep;
      vec3 shOrg = p + normal * max(0.08, e * 0.7);
      if (traceForest(shOrg, sun, eye, 42.0, explicitCutoff, 42.0, tauP, true,
                      st, sn, sa, sm, socc, srep, sd1, sd2)) {
        // Distance-softened penumbra + needle dapple prevents harsh cutout edges on pale gravel
        float penumbra = band(2.0, 26.0, st);
        float dapple = 0.24 + 0.24 * penumbra + 0.16 * vnoise(q * 1.4 + st * 0.2);
        vis *= sat(dapple);
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) * (1.0 - 0.55 * well) +
                 bounceCol * (0.5 - 0.5 * normal.y) + sunCol * nd * vis;
    color = albedo * illum;

    // Broad continuous wet-shingle capillary sheen along the braided cobble margin before water begins
    float streamMask, chMask;
    streamSurface(q, groundY, streamMask, chMask);
    float sDistTmp;
    braidedChannel(q, sDistTmp);
    float wetStone = (1.0 - band(0.75, 1.72, sDistTmp)) * cobbleMask * band(158.0, 125.0, q.y);
    if (wetStone > 0.01) {
      vec3 hvWet = normalize(sun - v);
      vec3 wetEnv = skyColor(reflect(v, normal), sun, tauP);
      float wetFres = (0.03 + 0.34 * pow(1.0 - sat(dot(-v, normal)), 4.0)) * wetStone;
      color = mix(color, wetEnv * (0.65 + 0.35 * vis), wetFres * 0.45) +
              sunCol * pow(max(dot(normal, hvWet), 0.0), 42.0) * wetStone * vis * 0.28;
    }

    // Gradually submerged cobble-bed glacial stream: clear wet stones at shallow margins -> milky rock-flour turquoise in thalweg
    if (streamMask > 0.005) {
      vec2 wuv = q * vec2(1.4, 0.85);
      float shallowCalm = band(0.0, 0.32, streamMask);
      float flowWave = sin(wuv.y * 8.5 + tauP + 3.5 * vnoise(wuv * 1.6)) * 0.020 +
                       cos(wuv.x * 11.0 - 2.0 * tauP + 2.8 * vnoise(wuv * 2.4)) * 0.014;
      float microRip = (vnoise(q * 6.5 + vec2(0.0, sin(tauP) * 0.8)) - 0.5) * 0.026;
      vec3 wn = normalize(vec3((flowWave + microRip) * shallowCalm, 1.0, (flowWave * 1.4 - microRip) * shallowCalm));
      vec3 rv = reflect(v, wn);
      vec3 env = skyColor(rv, sun, tauP);
      // Grade Fresnel reflection smoothly from subtle wet-cobble edge sheen into flowing stream reflection
      float fres = (0.035 + 0.78 * pow(1.0 - sat(dot(-v, wn)), 4.4)) * band(0.0, 0.40, streamMask);

      // Beer-Lambert optical extinction through shallow clear water over submerged wet cobbles into milky glacial flour
      float sDepth = streamMask * 0.68;
      vec3 ext = exp(-sDepth * vec3(4.2, 2.2, 1.7));
      vec3 glacialFlour = vec3(0.14, 0.27, 0.31) * (skyAmb + sunCol * 0.42 * vis);
      vec3 refractedBed = mix(glacialFlour, color * 0.82, ext);

      float riffleFoam = band(0.72, 0.94, vnoise(q * vec2(3.2, 1.4) + vec2(0.0, 0.4 * sin(tauP)))) *
                         band(0.28, 0.78, streamMask) * (1.0 - band(0.04, 0.26, footprint));
      vec3 waterCol = mix(refractedBed, env * (0.76 + 0.24 * vis), fres) +
                      vec3(0.68, 0.76, 0.80) * riffleFoam * 0.28 * (skyAmb.g + sunCol.g * 0.25 * vis) +
                      sunCol * pow(max(dot(rv, sun), 0.0), 260.0) * vis * 0.70 * shallowCalm;
      color = mix(color, waterCol, band(0.0, 0.14, streamMask));
    }

    // Alpine snow micro-glint
    if (snowMask > 0.05) {
      vec3 hv = normalize(sun - v);
      color += sunCol * pow(max(dot(normal, hv), 0.0), 36.0) * snowMask * vis * 0.22;
    }

    // Distance atmospheric perspective & valley mist
    float haze = 1.0 - exp(-t / HAZE);
    float valleyMist = (1.0 - exp(-t / 260.0)) * exp(-max(0.0, groundY - 4.0) * 0.06) * 0.16;
    vec3 fogCol = mix(vec3(0.48, 0.58, 0.72), skyColor(vec3(v.x, 0.045, v.z), sun, tauP) * 0.88, 0.62);
    color = mix(color, fogCol, sat(haze + valleyMist));

    // Terrain diagnostic overlays
    if (uDebug == 1) {
      // Muted slate-gray terrain with crisp contour lines so impostor sector colors stand out
      float contour = 1.0 - band(0.06, 0.16, abs(fract(groundY * 0.25) - 0.5));
      color = mix(vec3(0.16, 0.18, 0.22) * (0.55 + 0.45 * normal.y), vec3(0.38, 0.42, 0.48), contour * 0.55);
    } else if (uDebug == 2) {
      // Geomorphology + explicit-vs-impostor radius ring on the alluvial fan
      float dCam = length(q - eye.xz);
      float ringLine = 1.0 - band(0.45, 1.45, abs(dCam - explicitCutoff));
      float contour = 1.0 - band(0.04, 0.12, abs(fract(groundY * 0.20) - 0.5));
      vec3 zoneBg = dCam < explicitCutoff ? vec3(0.28, 0.20, 0.14) : vec3(0.14, 0.16, 0.24);
      zoneBg = mix(zoneBg, vec3(0.12, 0.42, 0.64), chMask * 0.78);
      zoneBg = mix(zoneBg, vec3(0.32, 0.78, 0.92), streamMask * 0.90);
      zoneBg *= 0.65 + 0.35 * normal.y;
      zoneBg = mix(zoneBg, vec3(0.72, 0.75, 0.80), contour * 0.35);
      zoneBg = mix(zoneBg, vec3(1.0, 0.88, 0.22), ringLine);
      color = zoneBg;
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.12, 0.14, 0.18);
  }

  // Primary forest intersection (explicit near conifers + multi-azimuth impostor slices)
  float fT, fOccl;
  vec3 fNorm, fAlb, fDiag1, fDiag2;
  int fMat, fRep;
  if (traceForest(eye, v, eye, hit ? t : FAR, explicitCutoff, maxForestRange, tauP, false,
                  fT, fNorm, fAlb, fMat, fOccl, fRep, fDiag1, fDiag2)) {
    vec3 pos = eye + v * fT;
    float diffuse = max(0.0, dot(fNorm, sun));
    float wrapDiff = sat((dot(fNorm, sun) + 0.32) / 1.32);
    float backTrans = fMat == 2 ? pow(sat(dot(v, sun)), 3.2) * (0.28 + 0.52 * fOccl) : 0.0;

    // Terrain shadow check at tree hit
    float shadow = 1.0;
    for (int j = 1; j <= 5; j++) {
      float rch = float(j * j) * 1.4;
      vec3 a = pos + sun * rch;
      if (a.y < height(a.xz)) {
        shadow = 0.22;
        break;
      }
    }
    if (shadow > 0.25 && fT < 150.0) {
      float st, socc;
      vec3 sn, sa, sd1, sd2;
      int sm, srep;
      if (traceForest(pos + fNorm * 0.10 + sun * 0.14, sun, eye, 28.0, explicitCutoff, 28.0, tauP, true,
                      st, sn, sa, sm, socc, srep, sd1, sd2)) {
        shadow *= 0.36;
      }
    }

    vec3 amb = skyAmb * (0.55 + 0.45 * fNorm.y) * fOccl + bounceCol * (0.5 - 0.5 * fNorm.y) * 0.85;
    float dTerm = fMat == 2 ? wrapDiff : diffuse;
    vec3 treeCol = fAlb * (amb + shadow * sunCol * (0.12 + 0.88 * dTerm) * fOccl) +
                   fAlb * sunCol * vec3(1.4, 1.5, 0.7) * backTrans * shadow * 0.75;

    float haze = 1.0 - exp(-fT / HAZE);
    float valleyMist = (1.0 - exp(-fT / 260.0)) * exp(-max(0.0, pos.y - 4.0) * 0.06) * 0.16;
    vec3 fogCol = mix(vec3(0.48, 0.58, 0.72), skyColor(vec3(v.x, 0.045, v.z), sun, tauP) * 0.88, 0.62);
    color = mix(treeCol, fogCol, sat(haze + valleyMist));

    if (uDebug == 1) {
      color = fDiag1 * (0.55 + 0.45 * sat(dot(fNorm, normalize(vec3(0.4, 0.8, 0.3))) * 0.5 + 0.5));
    } else if (uDebug == 2) {
      color = fDiag2 * (0.62 + 0.38 * fOccl);
    }
  }

  // Tone mapping & strict neutral grayscale contract
  if (uDebug == 0) {
    color = aces(color * 1.08);
    // Keep subtle atmospheric lift so shadow pockets never crush below lum 4/255
    color = mix(vec3(0.008), color, 0.992);
  }
  vec3 srgb = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (uLightMode == 1 && uDebug == 0) {
    float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
    srgb = vec3(g);
  }
  fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
