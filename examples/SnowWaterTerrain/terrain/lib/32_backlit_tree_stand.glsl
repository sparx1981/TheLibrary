#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-32-backlit-tree-stand
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Wind spring and gust deformation adapted from common/wind.glsl.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Sparse upland stand of three wind-sculpted trees on a heather-and-moorgrass slope,
// backlit by low golden sun with visible sky gaps through and between the crowns.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the static hero frame):
//   uView      : 0=hero uphill stand (orbits gently uphill when uTime>0),
//                1=close-up on trunk/bough fork & backlit leaves,
//                2=reverse uphill look-back down the slope,
//                3=wind-only static hero camera
//   uLight     : 0=low golden backlight, 1=high daylight, 2=grazing side light, 3=neutral grayscale
//   uLightMode : 1=neutral grayscale (strict R==G==B, aliases uLight==3)
//   uCamMode   : 1=macro/close-up when uView==0 (aliases uView==1)
//   uDebug     : 0=beauty, 1=silhouette/coverage + sky-gap mask, 2=world normals,
//                3=tree instance/part IDs, 4=neutral grayscale (strict R==G==B)
uniform vec2 uResolution;
uniform float uTime, uWindStrength;
uniform vec2 uWindHeading; // world XZ; zero uses prevailing west-to-east gust
uniform int uView, uLight, uDebug, uLightMode, uCamMode;
uniform float uSlide;      // lateral camera translation in metres
uniform bool uReference;   // finer primary traversal for intersection checks
uniform vec3 uEye, uTarget;
out vec4 fragColor;

float sat(float x) { return clamp(x, 0., 1.); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

float hash(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}
vec2 hash2(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}
float n(vec2 p) {
  vec2 i = floor(p), f = p - i;
  f = f * f * (3. - 2. * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + 1.), f.x), f.y);
}
const mat2 R = mat2(.8, .6, -.6, .8);
float fb(vec2 p) {
  return .52 * n(p) + .26 * n(R * p * 2.03 + 17.1) + .14 * n(p * 4.19 - 8.3) +
         .08 * n(R * p * 8.37 + 3.1);
}
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

// Inlined subset of common/wind.glsl for standalone shader hosts.
float windSpringHarmonic(float phase, float k) {
  float ratio = k / 3.35;
  float realPart = 1. - ratio * ratio;
  float loss = 2. * .24 * ratio;
  return (realPart * cos(k * phase) + loss * sin(k * phase)) / (realPart * realPart + loss * loss);
}
vec3 windResponse(float seconds, float period, float intensity, float flutterPhase) {
  float strength = clamp(intensity, 0., 1.);
  if (strength == 0. || period <= 0.)
    return vec3(0.);
  float phase = 6.28318530718 * (mod(seconds, period) / period);
  float gust = .5 - .5 * cos(phase);
  gust *= gust;
  gust *= gust;
  float bend = (35. - 56. * windSpringHarmonic(phase, 1.) + 28. * windSpringHarmonic(phase, 2.) -
                8. * windSpringHarmonic(phase, 3.) + windSpringHarmonic(phase, 4.)) /
               128.;
  float load = strength * gust;
  float flutter = smoothstep(.18, .76, load);
  return vec3(strength * bend, .16 * load + .43 * flutter * sin(8. * phase + flutterPhase - .55),
              flutter * sin(8. * phase + flutterPhase - 1.18));
}
float windTrait(highp uint id, highp uint stream) {
  highp uint x = id * 747796405u + stream * 2891336453u + 1u;
  x ^= x >> 16u;
  x *= 2246822519u;
  x ^= x >> 13u;
  x *= 3266489917u;
  x ^= x >> 16u;
  return float(x >> 8u) / 16777216.;
}
vec3 windInstanceSample(float seconds, float period, float intensity, vec3 restAnchorWorld,
                        vec3 waveVector, highp uint persistentID) {
  if (period <= 0. || intensity <= 0.)
    return vec3(0.);
  float cycles = mod(seconds, 3. * period) / period - dot(restAnchorWorld, waveVector);
  float envelope = .84 + .16 * cos(2.09439510239 * cycles);
  float lag = .035 * (windTrait(persistentID, 0u) - .5);
  float flutterPhase = 6.28318530718 * windTrait(persistentID, 1u);
  vec3 response = windResponse((cycles - lag) * period, period,
                               clamp(intensity, 0., 1.) * envelope, flutterPhase);
  response.x *= mix(.82, 1.18, windTrait(persistentID, 2u));
  response.yz *= mix(.75, 1.25, windTrait(persistentID, 3u));
  return response;
}

const float UNIT = 4.0, FAR = 420.0, SLOPE = 2.4, HAZE = 260.0;
const vec3 EYE = vec3(-0.35, 1.95, -9.2);
const vec3 LOOK = vec3(0.45, 5.05, 6.2);
const vec3 CLOSE = vec3(-0.7, 3.6, 0.2);
const vec3 CLOOK = vec3(-2.4, 5.6, 4.2);
const vec3 REVERSE = vec3(2.4, 5.2, 19.5);
const vec3 RLOOK = vec3(-0.2, 4.2, 4.5);
// Low golden backlight sun sitting behind the stand near the left upland saddle.
const vec3 SUN = vec3(-0.42, 0.20, 0.88);

// Undulating upland slope rising gently behind the 3-tree stand with an asymmetric moorland
// shoulder on the right and an open golden saddle on the left so crowns silhouette against sky.
float height(vec2 p) {
  float slope = .145 * clamp(p.y, -25., 34.) + .045 * clamp(p.x, -25., 35.);
  float crest = band(20., 62., p.y) * 2.4 - band(46., 140., p.y) * 4.2;
  float mounds = 1.85 * fb(p * .052 + 1.3) + .46 * fb(p * .24);
  float rockOutcrop = .62 * ridge(p * .16 + 3.1) * band(5., 26., length(p - vec2(5., 10.)));
  float distRidge = band(70., 210., p.y) * (12.0 * sq(fb(p * .012)) + 5.5 * ridge(p * .020)) *
                    (.55 + .65 * band(-20., 60., p.x));
  // Subtle mossy root-mound swells around the 3 tree bases so trunks root organically into slope
  float mound = 0.;
  vec2 d0 = p - vec2(-2.95, 3.2), d1 = p - vec2(3.75, 5.2), d2 = p - vec2(.55, 10.8);
  mound += .22 * exp(-dot(d0, d0) * 1.35) * (.8 + .2 * cos(3. * atan(d0.y, d0.x) + 1.1));
  mound += .20 * exp(-dot(d1, d1) * 1.45) * (.8 + .2 * cos(3. * atan(d1.y, d1.x) + 2.5));
  mound += .24 * exp(-dot(d2, d2) * 1.25) * (.8 + .2 * cos(3. * atan(d2.y, d2.x) + 3.8));
  return slope + crest + mounds + rockOutcrop + distRidge + mound;
}

vec3 material(vec3 p, vec3 N) {
  vec2 q = p.xz;
  float fine = fb(q * 2.1);
  float patchN = fb(q * .14 + 4.2);
  vec3 heather = mix(vec3(.11, .052, .052), vec3(.21, .098, .058), fb(q * .45));
  vec3 moorGrass = mix(vec3(.15, .135, .040), vec3(.31, .24, .062), fine);
  vec3 moss = mix(vec3(.065, .118, .030), vec3(.16, .19, .048), fine);
  vec3 slateRock = mix(vec3(.082, .086, .092), vec3(.15, .155, .162), ridge(q * .9));

  vec3 col = mix(moorGrass, heather, band(.36, .72, patchN));
  col = mix(col, moss, band(.50, .80, n(q * .11 + 9.)) * .72);
  float rockMask = (1. - band(.62, .88, N.y)) * band(.38, .75, fb(q * .32));
  col = mix(col, slateRock, rockMask * .85);
  return col;
}

float rootContactAO(vec2 q) {
  float ao = 1.0;
  vec2 r0 = vec2(-2.95, 3.2), r1 = vec2(3.75, 5.2), r2 = vec2(.55, 10.8);
  ao = min(ao, band(.18, 1.55, length(q - r0)));
  ao = min(ao, band(.18, 1.45, length(q - r1)));
  ao = min(ao, band(.18, 1.65, length(q - r2)));
  return mix(.38, 1.0, ao);
}

vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.085, .21, .43);
  vec3 horizon = mix(vec3(.62, .68, .74), vec3(.98, .74, .44), pow(s, 1.8));
  vec3 c = mix(horizon, zenith, pow(sat(y), .48));
  c += vec3(.72, .42, .14) * pow(s, 5.0) * (1. - .52 * sat(y));

  vec2 q = v.xz / (y + .068);
  q = R * q * vec2(.68, 1.35) + vec2(41., 11.);
  float cloud = .62 * fb(q * .85) + .26 * fb(q * 2.5 + 3.4) + .12 * n(q * 8.0);
  float cLit = .62 * fb((q + sun.xz * .11) * .85) + .26 * fb((q + sun.xz * .11) * 2.5 + 3.4);
  float vapor = band(.48, .72, cloud) * band(.015, .18, y);
  float lit = sat(.45 + 1.85 * (cloud - cLit) + .42 * pow(s, 2.));
  vec3 cDark = mix(vec3(.38, .44, .55), vec3(.70, .58, .48), pow(s, 2.2));
  vec3 cLight = vec3(1.26, 1.02, .74);
  c = mix(c, mix(cDark, cLight, lit), vapor * .82);
  c += vec3(.65, .38, .15) * pow(s, 24.) + vec3(2.4, 1.85, 1.15) * band(.99955, .99995, s);
  return c;
}

// Analytical tapered wood limb (trunk, fork, primary bough, connected twig).
void limb(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 bark, float baseY, float seed,
          int treeIdx, bool shadowOnly, inout float t, inout vec3 norm, inout vec3 pigment,
          inout int matId, inout int hitTree, inout float occl) {
  vec3 axis = tip - foot;
  float L = length(axis);
  if (L < .001)
    return;
  axis /= L;
  vec3 q = o - foot;
  float oy = dot(q, axis), dy = dot(v, axis);
  vec3 ox = q - oy * axis, dx = v - dy * axis;
  float k = (r1 - r0) / L, r = r0 + k * oy;
  float a = dot(dx, dx) - k * k * dy * dy, b = dot(ox, dx) - k * dy * r, c = dot(ox, ox) - r * r;
  float disc = b * b - a * c;
  if (disc <= 0. || abs(a) < 1e-6)
    return;
  float at = (-b - sqrt(disc)) / a;
  float y = oy + dy * at;
  float capPad = min(L * .15, max(r0, r1) * .55);
  if (at <= .015 || at >= t || y < -capPad || y > L + capPad)
    return;

  t = at;
  matId = 1;
  hitTree = treeIdx;
  if (shadowOnly)
    return;

  vec3 az = normalize(ox + dx * at);
  vec3 pos = o + v * at;
  float angle = atan(az.z, az.x);
  // Matte weathered upland birch/rowan bark: horizontal lenticels, mossy collar, dark fissured base
  float hAbove = max(0., pos.y - baseY);
  float darkBase = 1. - band(.08, 1.35, hAbove);
  float warp = 1.2 * n(vec2(angle * 1.4, pos.y * 1.1) + seed * 3.);
  vec2 rings = vec2(angle * 2.2 + warp + seed * 5., pos.y * 2.6);
  float plate = band(.28, .72, .55 * n(rings) + .45 * n(rings * 2.5 + 4.1));
  float lenticel = band(.62, .82, n(vec2(angle * 1.3 + warp * .22, pos.y * 15.5 + seed * 7.)));
  float lichen = band(.58, .82, n(vec2(angle * 2.4, pos.y * 3.1) + seed * 11.));
  float collarMoss = (1. - band(.05, .85, hAbove)) * band(.38, .72, n(pos.xz * 4.5 + pos.y * 3.));
  vec3 tang = normalize(cross(axis, az));
  norm = normalize(az - k * axis +
                   tang * (n(rings + vec2(.14, 0.)) - n(rings - vec2(.14, 0.))) * .22 +
                   axis * (n(rings + vec2(0., .14)) - n(rings - vec2(0., .14))) * .38);
  vec3 darkFurrow = bark * .20;
  vec3 ridgeBark = mix(bark * .80, bark * vec3(.66, .74, .58), lichen * .42);
  vec3 upperCol = mix(darkFurrow, ridgeBark, plate) * (1. - .52 * lenticel);
  vec3 basalCol = mix(vec3(.075, .062, .050) * (.55 + .55 * plate), vec3(.085, .135, .042), collarMoss * .65);
  pigment = mix(upperCol, basalCol, darkBase * .88) * (.80 + .22 * n(pos.xy * 4.2 + pos.z));
  occl = (.52 + .48 * plate) * mix(1.0, .62, 1. - band(.0, .65, hAbove));
}

// Organic sculpted autumn leaf spray: 14 multi-angled twig rosettes with 4 serrated/pointed ovate
// leaves each (discrete per-leaf hash, no moiré, no disconnected ticks, rich inner-crown AO).
void spray(vec3 o, vec3 v, vec3 center, vec3 crownCenter, float crownRad, vec3 radii, vec2 lean,
           vec3 leafBase, float seed, float flutter, int treeIdx, bool shadowOnly, inout float t,
           inout vec3 norm, inout vec3 pigment, inout int matId, inout int hitTree, inout float occl,
           inout bool inHull) {
  vec3 p = o - center, dir = v;
  p.xz -= lean * p.y;
  dir.xz -= lean * dir.y;
  vec3 a = dir / radii, b = p / radii;
  float aa = dot(a, a), bb = dot(a, b);
  float d = bb * bb - aa * (dot(b, b) - 1.);
  if (d <= 0.)
    return;
  float mid = -bb / aa, halfSpan = sqrt(d) / aa;
  float nearT = max(.015, mid - halfSpan), farT = min(t, mid + halfSpan);
  if (farT <= nearT)
    return;
  inHull = true;

  vec3 q = o - center;
  vec3 leader = normalize(vec3(lean.x * .8 + .16 * cos(seed * 7.), 1., lean.y * .8 + .14 * sin(seed * 7.)));
  int rosCount = shadowOnly ? 8 : 14;
  for (int j = 0; j < 14; j++) {
    if (j >= rosCount)
      break;
    float J = float(j);
    float k1 = hash(vec2(seed * 19.3, J + 1.7));
    float k2 = hash(vec2(J * 3.1, seed * 29.7));
    float phi = seed * 13.1 + 2.39996 * J + 1.15 * k1 + .10 * flutter * sin(J * 2.1 + seed * 5.);
    float elev = mix(-.42, 1.02, k2) * radii.y / max(.18, radii.x);
    vec3 heading = normalize(vec3(cos(phi), elev, sin(phi)));
    vec3 side = normalize(cross(heading, vec3(.02, 1., .01)));
    float roll = 2.0 * (hash(vec2(J, seed * 23.)) - .5) + .16 * flutter * cos(J + seed);
    side = normalize(side + roll * cross(heading, side));
    vec3 plane = cross(side, heading);
    vec3 root = leader * radii.y * (-.48 + .082 * J) +
                vec3(cos(phi + 1.3), sin(J * 1.7) * .45, sin(phi + 1.3)) * radii * (.14 * k2);
    vec3 ro = q - root;
    float den = dot(v, plane);
    if (abs(den) < .04)
      continue;
    float at = -dot(ro, plane) / den;
    if (at < nearT || at > farT || at >= t)
      continue;

    vec3 pt = ro + at * v;
    float span = length(radii * heading) * (.56 + .34 * k1);
    vec2 lp = vec2(dot(pt, heading), dot(pt, side)) / max(.12, span);
    if (dot(lp, lp) > 1.0)
      continue;

    // 4 sculpted serrated/pointed birch-oak leaves radiating from the rosette center
    bool hitLeaf = false;
    float bestU = 0.;
    float bestV = 0.;
    float leafId = 0.;
    for (int m = 0; m < 4; m++) {
      float M = float(m);
      float ang = (M - 1.5) * .88 + .48 * (hash(vec2(J + M * 5.3, seed * 37.)) - .5);
      float ca = cos(ang), sa = sin(ang);
      vec2 off = vec2(.06 + .16 * M, .16 * sin(M * 2.1 + seed * 5.));
      vec2 q2 = mat2(ca, -sa, sa, ca) * (lp - off);
      float lLen = .28 + .14 * hash(vec2(seed + M, J * 2.3));
      float lWid = .14 + .07 * hash(vec2(M * 7.1, seed + J));
      float u = q2.x / lLen;
      if (u < -.02 || u > 1.0)
        continue;
      float profile = sin(pow(clamp(u, 0., 1.), .72) * 3.14159);
      float serration = shadowOnly ? 1.0 : (1.0 + .12 * sin(u * 24.0) * smoothstep(.1, .8, u));
      float vLat = (q2.y - .03 * u * u) / max(.012, lWid * profile * serration);
      if (abs(vLat) <= 1.0) {
        hitLeaf = true;
        bestU = u;
        bestV = vLat;
        leafId = M;
        break;
      }
    }
    if (!hitLeaf)
      continue;

    t = at;
    matId = 2;
    hitTree = treeIdx;
    if (shadowOnly)
      continue;

    vec3 hitPos = o + at * v;
    float tint = hash(vec2(J * 11. + leafId * 3.7, seed * 17.));
    float fold = sign(bestV) * .36 * (1. - .4 * bestU);
    norm = normalize(plane + side * (fold + .24 * (tint - .5)));
    if (dot(norm, v) > 0.)
      norm = -norm;

    float midrib = exp(-abs(bestV) * 9.0) * .16;
    float veins = .06 * sin((bestU * 14.0 - abs(bestV) * 4.5) * 3.14159);
    float radialOut = sat(length(hitPos - crownCenter) / max(.2, crownRad));
    float innerAO = mix(.18, 1.0, smoothstep(.15, .92, radialOut));
    vec3 coreCol = leafBase * vec3(.62, .42, .28);
    vec3 outerCol = leafBase * vec3(1.16, .84, .42);
    vec3 autumnShift = mix(coreCol, outerCol, .45 * tint + .55 * smoothstep(.25, .95, radialOut));
    pigment = autumnShift * (.74 + .32 * tint - midrib + veins);
    occl = .28 + .72 * innerAO;
  }
}

void treeSpec(int idx, out vec2 rootXZ, out float H, out float W, out float seed, out vec2 lean,
              out vec3 bark, out vec3 leafCol) {
  if (idx == 0) {
    // Left-foreground wind-sculpted upland birch/oak with twin fork
    rootXZ = vec2(-2.95, 3.2);
    H = 8.4;
    W = 3.1;
    seed = .27;
    lean = vec2(-.11, .05);
    bark = vec3(.52, .48, .43);
    leafCol = vec3(.72, .44, .055);
  } else if (idx == 1) {
    // Right-midground companion tree leaning gently right to open a crisp central sky gap
    rootXZ = vec2(3.75, 5.2);
    H = 7.6;
    W = 2.85;
    seed = .63;
    lean = vec2(.12, .04);
    bark = vec3(.44, .40, .35);
    leafCol = vec3(.64, .31, .042);
  } else {
    // Center-uphill sentinel rising behind the gap
    rootXZ = vec2(.55, 10.8);
    H = 9.2;
    W = 3.3;
    seed = .89;
    lean = vec2(.03, .08);
    bark = vec3(.56, .52, .46);
    leafCol = vec3(.78, .52, .062);
  }
}

vec2 treeWindGust(vec2 rootXZ, int idx, float seconds, float windAmp, out float flutter) {
  flutter = 0.;
  if (windAmp <= 0.)
    return vec2(0.);
  vec2 heading = any(notEqual(uWindHeading, vec2(0.))) ? normalize(uWindHeading)
                                                       : normalize(vec2(1., .32));
  vec3 gust = windInstanceSample(seconds, 5.0, windAmp, vec3(rootXZ.x, 0., rootXZ.y),
                                 vec3(heading.x, 0., heading.y) / 28.0, uint(idx + 1) * 733u);
  flutter = gust.z;
  return heading * gust.x + .28 * vec2(-heading.y, heading.x) * gust.y;
}

bool trees(vec3 o, vec3 v, float limit, float seconds, float windAmp, bool shadowOnly,
           out float t, out vec3 norm, out vec3 pigment, out int matId, out int hitTree,
           out float occl, out bool inHull) {
  t = limit;
  norm = vec3(0, 1, 0);
  pigment = vec3(0);
  matId = 0;
  hitTree = -1;
  occl = 1.;
  inHull = false;

  for (int i = 0; i < 3; i++) {
    vec2 rootXZ, lean, barkBias;
    float H, W, seed;
    vec3 bark, leafCol;
    treeSpec(i, rootXZ, H, W, seed, lean, bark, leafCol);

    float base = height(rootXZ);
    vec3 origin = vec3(rootXZ.x, base, rootXZ.y);
    float flutter;
    vec2 gustVec = treeWindGust(rootXZ, i, seconds, windAmp, flutter);
    vec2 crownBend = .085 * H * gustVec;

    // Conservative bounding sphere culling around the tree (padded for wind sway)
    vec3 bCenter = origin + vec3(lean.x * H * .35 + crownBend.x * .5, H * .56,
                                 lean.y * H * .35 + crownBend.y * .5);
    float bRad = max(H * .62, W * 1.45) + length(crownBend) + .85;
    vec3 q = o - bCenter;
    float bProj = dot(q, v);
    float disc = bProj * bProj - (dot(q, q) - bRad * bRad);
    if (disc < 0.)
      continue;
    float sdisc = sqrt(disc);
    float tNear = -bProj - sdisc, tFar = -bProj + sdisc;
    if (tFar < .015 || tNear >= t)
      continue;

    float r = H * .028;
    // Smooth 5-segment exponential root-collar flare (seamless curve, no struts or cone seams)
    vec3 join = origin + vec3(lean.x * H * .56, H * .29, lean.y * H * .56);
    vec3 leader = join + vec3(lean.x * H * .44 + crownBend.x * .48, H * .45,
                              lean.y * H * .44 + crownBend.y * .48);
    vec3 prevP = origin - vec3(0., .24, 0.);
    float prevR = r * 1.62;
    for (int ts = 1; ts <= 5; ts++) {
      float u = float(ts) / 5.0;
      float curve = sin(u * 3.14159) * .018 * H;
      vec3 curP = mix(origin, join, u) + vec3(curve * sign(lean.x + .01), 0., curve * .4);
      float curR = r * (.66 + .96 * pow(1. - u, 2.2));
      limb(o, v, prevP, curP, prevR, curR, bark, base, seed, i, shadowOnly, t, norm, pigment,
           matId, hitTree, occl);
      prevP = curP;
      prevR = curR;
    }
    limb(o, v, join, leader, r * .66, r * .12, bark, base, seed + 1.1, i, shadowOnly, t, norm,
         pigment, matId, hitTree, occl);

    // Characteristic curved twin fork on trees 0 & 1
    if (i < 2) {
      vec3 twinMid = join + vec3(-lean.x * H * .22 + (i == 0 ? -.38 : .35) + crownBend.x * .20,
                                 H * .24, -lean.y * H * .22 + .12 + crownBend.y * .20);
      vec3 twinTip = twinMid + vec3((i == 0 ? -.22 : .24) + crownBend.x * .25, H * .21,
                                    .10 + crownBend.y * .25);
      limb(o, v, join, twinMid, r * .52, r * .28, bark, base, seed + 2.3, i, shadowOnly, t, norm,
           pigment, matId, hitTree, occl);
      limb(o, v, twinMid, twinTip, r * .28, r * .09, bark, base, seed + 2.9, i, shadowOnly, t, norm,
           pigment, matId, hitTree, occl);
    }

    vec3 crownCtr = origin + vec3(lean.x * H * .65 + crownBend.x * .5, H * .68,
                                  lean.y * H * .65 + crownBend.y * .5);
    float crownRad = W * .95;

    // 8 primary boughs -> connected secondary branches -> connected woody twigs -> leaf sprays
    for (int j = 0; j < 8; j++) {
      float z = float(j), u = (z + .35) / 8.0;
      float f = hash(vec2(seed * 17., z + 3.));
      float az = z * 2.39996 + seed * 6.28 + .48 * f;
      vec2 side = vec2(cos(az), sin(az)), perp = vec2(-side.y, side.x);
      float cy = H * (.44 + .49 * u + .06 * f);
      float arm = W * (.74 + .24 * sin(az + seed)) * (.66 + .32 * f) * (1. - .26 * u);
      vec3 joint = mix(join, leader, u * .92);
      vec3 elbow = joint + vec3(side.x * arm * .48, (cy - joint.y + base) * .56, side.y * arm * .48);
      vec3 tip = origin + vec3(side.x * arm, cy, side.y * arm);
      elbow.xz += crownBend * (.22 + .24 * u);
      tip.xz += crownBend * (.65 + .35 * u);

      limb(o, v, joint, elbow, r * .42, r * .18, bark * .92, base - 5., seed + z, i, shadowOnly, t,
           norm, pigment, matId, hitTree, occl);
      limb(o, v, elbow, tip, r * .18, .018, bark, base - 5., seed + z + 4., i, shadowOnly, t, norm,
           pigment, matId, hitTree, occl);

      for (int k = 0; k < 3; k++) {
        float K = float(k);
        vec3 endP = mix(elbow, tip, .38 + .31 * K);
        endP.xz += perp * (K - 1.0) * arm * .28;
        endP.y += H * .045 * (K - 1.0);
        vec3 subBase = mix(elbow, tip, .18 + .25 * K);
        limb(o, v, subBase, endP, r * .12, .013, bark * .88, base - 5., seed + z + K * 3., i,
             shadowOnly, t, norm, pigment, matId, hitTree, occl);
        if (!shadowOnly) {
          vec3 tw1 = endP + vec3(side.x * .38 + perp.x * .22, .24, side.y * .38 + perp.y * .22);
          vec3 tw2 = endP + vec3(side.x * .32 - perp.x * .24, .18, side.y * .32 - perp.y * .24);
          limb(o, v, endP, tw1, .016, .007, vec3(.24, .18, .12), base - 5., seed + z + K, i,
               false, t, norm, pigment, matId, hitTree, occl);
          limb(o, v, endP, tw2, .015, .007, vec3(.24, .18, .12), base - 5., seed + z + K + 2., i,
               false, t, norm, pigment, matId, hitTree, occl);
        }

        vec3 radii = vec3(W * (.31 + .05 * f), H * .125 * (.82 + .28 * f), W * (.29 + .05 * seed));
        spray(o, v, endP, crownCtr, crownRad, radii, side * .25 + crownBend * .08,
              leafCol * (.76 + .32 * hash(vec2(z + K, seed * 31.))), seed + z * .37 + K * .51,
              flutter, i, shadowOnly, t, norm, pigment, matId, hitTree, occl, inHull);
      }
    }
  }
  return t < limit;
}

// Foreground wind-swept arching moor-grass & heather tussocks (fades smoothly into slope).
void herbs(vec3 eye, vec3 ray, vec3 sun, vec3 sunCol, vec3 skyAmb, vec3 p, vec3 normal, float dist,
           float visibility, float seconds, float windAmp, inout vec3 color) {
  float distFade = 1. - band(9., 17.5, dist);
  if (distFade <= .005 || normal.y < .55)
    return;
  const float pitch = .26;
  float span = min(3.8, .58 / max(.15, -dot(ray, normal)));
  float start = max(.01, dist - span);
  vec3 from = eye + ray * start;
  vec2 grid = R * from.xz, travel = R * ray.xz;
  vec2 id = floor(grid / pitch);
  vec2 dir = vec2(travel.x < 0. ? -1. : 1., travel.y < 0. ? -1. : 1.) * max(vec2(1e-5), abs(travel));
  vec2 stepT = pitch / abs(dir);
  vec2 next = ((id + step(vec2(0), dir)) * pitch - grid) / dir;
  float first = dist - start;
  vec3 best = color;
  float swayPhase = windAmp * sin(seconds * 2.5 + from.x * .4 + from.z * .25);

  for (int stepIdx = 0; stepIdx < 16; stepIdx++) {
    float seed = hash(id + 23.);
    vec2 cellCenter = transpose(R) * ((id + .25 + .50 * hash2(id)) * pitch);
    if (seed > .28) {
      float g = height(cellCenter);
      float tuftTone = hash(id + 41.);
      for (int b = 0; b < 3; b++) {
        float B = float(b);
        float ang = seed * 6.28 + B * 2.09 + .4 * hash(id + B * 7.);
        vec2 d = vec2(cos(ang), sin(ang)), side = vec2(-d.y, d.x);
        float bh = (.18 + .26 * seed) * (.75 + .35 * hash(id - B)) * distFade;
        float denom = dot(ray.xz, side);
        if (abs(denom) < .05)
          continue;
        vec2 rootOff = d * .04 * (B - 1.);
        vec2 off = cellCenter - from.xz + rootOff;
        float at = dot(off, side) / denom;
        if (at <= 0. || at >= first)
          continue;
        vec3 hitP = from + ray * at;
        float u = (hitP.y - g) / max(.01, bh);
        if (u < 0. || u > 1.)
          continue;
        // Graceful arching droop + wind bend (rather than stiff vertical spikes)
        float arch = (.42 * bh + .14 * swayPhase) * u * u;
        float along = dot(hitP.xz - (cellCenter + rootOff), d) - arch;
        float w = .020 * (1. - .86 * u);
        if (abs(along) > w)
          continue;
        first = at;
        vec3 bn = normalize(vec3(side.x, .52, side.y) * (denom < 0. ? 1. : -1.));
        vec3 bladeCol = mix(vec3(.095, .072, .024), vec3(.32, .23, .052), u * .75 + .25 * seed);
        if (tuftTone > .68)
          bladeCol = mix(vec3(.11, .048, .042), vec3(.22, .095, .062), u);
        float rootAO = .42 + .58 * u;
        float back = pow(sat(dot(ray, sun)), 3.) * .75;
        vec3 grassLit = bladeCol * rootAO *
                        (skyAmb * (.55 + .45 * bn.y) +
                         sunCol * visibility * (max(0., dot(bn, sun)) * .80 + .15 + back));
        best = mix(color, grassLit, distFade);
      }
    }
    if (next.x < next.y) {
      id.x += sign(dir.x);
      next.x += stepT.x;
    } else {
      id.y += sign(dir.y);
      next.y += stepT.y;
    }
  }
  color = best;
}

vec3 aces(vec3 x) {
  const mat3 m1 = mat3(.59719, .07600, .02840, .35458, .90834, .13383, .04823, .01566, .83777);
  const mat3 m2 = mat3(1.60475, -.10208, -.00327, -.53108, 1.10813, -.07276, -.07367, -.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + .0245786) - .000090537;
  vec3 b = v * (.983729 * v + .4329510) + .238081;
  return clamp(m2 * (a / b), 0., 1.);
}

void main() {
  int viewMode = (uView == 0 && uCamMode == 1) ? 1 : uView;
  bool neutralGray = (uLight == 3 || uLightMode == 1 || uDebug == 4);
  float windAmp = uWindStrength > 0. ? clamp(uWindStrength, 0., 1.) : (uTime > 0. ? .52 : 0.);

  vec3 eye = EYE, look = LOOK;
  if (viewMode == 1) {
    eye = CLOSE;
    look = CLOOK;
  } else if (viewMode == 2) {
    eye = REVERSE;
    look = RLOOK;
  }

  if (length(uEye - uTarget) > .001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y += height(eye.xz);
    look.y += height(look.xz);
    // Gentle uphill orbit around the 3-tree stand when animating in hero view.
    if (viewMode == 0 && uTime > 0.) {
      float ang = .26 * sin(uTime * .62);
      vec2 rel = eye.xz - look.xz;
      float c = cos(ang), s = sin(ang);
      eye.xz = look.xz + mat2(c, -s, s, c) * rel;
      eye.y = height(eye.xz) + EYE.y + .65 * (1. - cos(ang));
    }
  }

  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + .50 * (uv.x * right + uv.y * up));

  vec3 sun = normalize(uLight == 1 ? vec3(.38, .82, .42)
                                   : uLight == 2 ? vec3(.86, .16, .48) : SUN);
  vec3 sunCol = uLight == 1 ? vec3(1.55, 1.50, 1.42) : vec3(2.35, 1.56, .88);
  vec3 skyAmb = vec3(.24, .34, .48);
  vec3 bounceCol = vec3(.14, .10, .055);

  float t = 0., lo = 0., gap = 0.;
  bool hit = false;
  int maxSteps = uReference ? 720 : 380;
  for (int i = 0; i < 720; i++) {
    if (i >= maxSteps || t > FAR)
      break;
    vec3 p = eye + t * v;
    gap = p.y - height(p.xz);
    if (gap <= 0.) {
      hit = true;
      break;
    }
    lo = t;
    float minStep = max(.0018, t * .0012) * (uReference ? .45 : 1.0);
    t += max(minStep, min(gap / (.22 + max(0., -v.y) + SLOPE * length(v.xz)), FAR * .018));
  }

  vec3 color = sky(v, sun);
  vec3 groundNormal = vec3(0., 1., 0.);
  if (hit) {
    for (int i = 0; i < 6; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > height(p.xz))
        lo = m;
      else
        t = m;
    }
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float ground = height(q);
    float footprint = max(.0001, t / uResolution.y);
    float e = max(UNIT * .0012, footprint * .72);
    vec2 dx = vec2(e, 0.);
    float hx = height(q + dx) - height(q - dx), hz = height(q + dx.yx) - height(q - dx.yx);
    vec3 normal = normalize(vec3(-hx, 2. * e, -hz));
    vec3 albedo = material(vec3(q.x, ground, q.y), normal);

    float grain = fb(q / (UNIT * .026));
    float bumpScale = UNIT * .024;
    vec2 b = q / bumpScale + vec2(p.y / bumpScale * .65, 0.);
    float fade = 1. - band(.12, .8, footprint / bumpScale);
    normal = normalize(
        normal +
        fade * .24 * vec3(n(b + .1) - n(b - .1), 0., n(b + vec2(.1, -.1)) - n(b - vec2(.1, -.1))));
    groundNormal = normal;
    albedo *= .86 + .22 * grain;

    float vis = 1.;
    float reach = UNIT * .015;
    for (int i = 0; i < 48; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(.5 + g / (UNIT * .003 + reach * .055)));
      if (vis < .001)
        break;
      reach += clamp(g * .57, reach * .095 + UNIT * .004, reach * .25 + UNIT * .032);
    }
    float stDist, stOccl;
    vec3 stN, stC;
    int stMat, stTree;
    bool stHull;
    if (vis > .01 && trees(p + normal * max(.05, e * .65), sun, 38., uTime, windAmp, true, stDist,
                           stN, stC, stMat, stTree, stOccl, stHull))
      vis *= .18;

    float nd = max(dot(normal, sun), 0.);
    float rContact = rootContactAO(q);
    vec3 illum = skyAmb * (.45 + .55 * normal.y) * rContact + bounceCol * (.5 - .5 * normal.y) +
                 sunCol * nd * vis;
    color = albedo * illum;
    herbs(eye, v, sun, sunCol, skyAmb, p, normal, t, vis, uTime, windAmp, color);

    float haze = 1. - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(.40, .46, .52), sky(vec3(v.x, .04, v.z), sun) * .84, .65);
    color = mix(color, fogCol, sat(haze));
  }

  float treeDist, treeOccl = 1.;
  vec3 treeN, treeC;
  int treeMat = 0, hitTree = -1;
  bool inHull = false;
  bool treeHit = trees(eye, v, hit ? t : FAR, uTime, windAmp, false, treeDist, treeN, treeC,
                       treeMat, hitTree, treeOccl, inHull);
  if (treeHit) {
    vec3 pos = eye + v * treeDist;
    float diffuse = max(0., dot(treeN, sun));
    float wrapDiff = sat((dot(treeN, sun) + .40) / 1.40);
    float shadow = 1.;
    for (int j = 1; j <= 5; j++) {
      float reach = float(j * j) * .82;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = .22;
        break;
      }
    }
    float shT, shOccl;
    vec3 shN, shC;
    int shMat, shTree;
    bool shHull;
    if (trees(pos + treeN * .04 + sun * .08, sun, 24., uTime, windAmp, true, shT, shN, shC, shMat,
              shTree, shOccl, shHull))
      shadow *= .36;

    // Low golden backlit leaf translucency + golden rim contrasting against deep shaded inner crown
    float viewSun = sat(dot(v, sun));
    float fres = pow(1. - abs(dot(v, treeN)), 3.2);
    float outerRim = smoothstep(.35, .95, treeOccl);
    float backLit = pow(viewSun, 3.2) * (treeMat == 2 ? outerRim : 0.);
    vec3 sss = treeC * vec3(1.90, 1.20, .30) * backLit * (.22 + .78 * shadow) * 1.55;
    vec3 rim = sunCol * fres * pow(viewSun, 1.6) * (treeMat == 2 ? .52 * outerRim : .08) *
               (.25 + .75 * shadow);
    vec3 amb = skyAmb * (.42 + .58 * treeN.y) * treeOccl + bounceCol * (.5 - .5 * treeN.y) * .60;
    float dTerm = treeMat == 2 ? (wrapDiff * .65 + .35 * diffuse) : diffuse;
    color = treeC * (amb + shadow * sunCol * (.06 + .94 * dTerm) * treeOccl) + sss + rim;

    float haze = 1. - exp(-treeDist / HAZE);
    vec3 fogCol = mix(vec3(.40, .46, .52), sky(vec3(v.x, .04, v.z), sun) * .84, .65);
    color = mix(color, fogCol, haze);
  }

  // Diagnostic modes
  if (uDebug == 1) {
    // Reference silhouette/coverage mask + sky-gap mask:
    //   R=tree silhouette, G=foliage/wood mask, B=sky-gap mask (bright cyan inside canopy hull)
    if (treeHit) {
      color = treeMat == 2 ? vec3(1.0, .92, .05) : vec3(1.0, .35, .05);
    } else if (!hit) {
      color = inHull ? vec3(.05, .82, 1.0) : vec3(.02, .06, .36);
    } else {
      color = vec3(.14, .14, .14);
    }
    fragColor = vec4(color, 1.);
    return;
  }
  if (uDebug == 2) {
    // World normals from procedural geometry
    vec3 nOut = treeHit ? (treeN * .5 + .5) : (hit ? (groundNormal * .5 + .5) : vec3(0.));
    fragColor = vec4(nOut, 1.);
    return;
  }
  if (uDebug == 3) {
    // Tree instance / part IDs
    if (treeHit) {
      if (hitTree == 0)
        color = treeMat == 2 ? vec3(.95, .64, .18) : vec3(.75, .20, .18);
      else if (hitTree == 1)
        color = treeMat == 2 ? vec3(.22, .85, .62) : vec3(.18, .42, .85);
      else
        color = treeMat == 2 ? vec3(.68, .92, .24) : vec3(.62, .24, .78);
    } else if (hit) {
      color = vec3(.22, .24, .20);
    } else {
      color = vec3(.06, .08, .12);
    }
    fragColor = vec4(color, 1.);
    return;
  }

  color = aces(color * 1.14);
  if (neutralGray) {
    float l = dot(color, vec3(.2126, .7152, .0722));
    color = vec3(l);
  }
  fragColor = vec4(pow(max(color, 0.), vec3(1. / 2.2)), 1.);
}
