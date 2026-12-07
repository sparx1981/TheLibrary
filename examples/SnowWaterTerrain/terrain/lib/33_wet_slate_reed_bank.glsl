#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-33-wet-slate-reed-bank
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Wind spring and gust deformation adapted from common/wind.glsl.
// Reflection virtual hit depth diagnostic inspired by 0beqz/realism-effects (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Wet dark cleaved slate bank beside a still/rippled reflective pool showing a bright sky break,
// with wind-swaying reeds arching across the reflected sky patch.
// World coordinates in metres; +Y up. See terrain/README.md.
//
// Controls (all optional; uResolution alone renders the static hero frame):
//   uView      : 0=static hero, 1=strafe along bank, 2=wind-only (static camera),
//                3=disocclusion sweep past foreground slate ledge, 4=abrupt camera cut
//   uLight     : 0=hero dramatic sky-break, 1=bright overcast/daylight, 2=grazing slate rim,
//                3=neutral grayscale (strict R==G==B)
//   uLightMode : 1=neutral grayscale (strict R==G==B, aliases uLight==3)
//   uCamMode   : 1=macro/close-up on wet slate meniscus & reed stems when uView==0
//   uDebug     : 0=raw beauty, 1=world normals, 2=linear depth + reflection virtual hit depth,
//                3=feature IDs (sky/slate/water/reed), 4=foliage rest-vs-deformed offset,
//                5=neutral grayscale (strict R==G==B)
uniform vec2 uResolution;
uniform float uTime, uWindStrength;
uniform vec2 uWindHeading; // world XZ; zero uses cross-bank gust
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
float fb2(vec2 p) { return .65 * n(p) + .35 * n(R * p * 2.07 + 11.3); }
float ridge(vec2 p) { return 1. - abs(2. * fb(p) - 1.); }

// Flat-topped tilted angular cleaved slate slabs (Voronoi tilted planes, no puffy domes)
float slateSlabs(vec2 p, float scale) {
  vec2 g = R * p / scale;
  vec2 id = floor(g), f = g - id;
  float d1 = 8., d2 = 8., h = 0.;
  vec2 bestR = vec2(0.), bestId = id;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 o = vec2(float(i), float(j));
      vec2 cid = id + o;
      vec2 r = o + .18 + .64 * hash2(cid) - f;
      float d = dot(r, r);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        bestR = r;
        bestId = cid;
        h = hash(cid + 7.3);
      } else if (d < d2) {
        d2 = d;
      }
    }
  }
  float edge = sqrt(d2) - sqrt(d1);
  // Flat tilted cleavage plane per fractured slate slab with crisp chamfered fracture joints
  vec2 tilt = (hash2(bestId + 19.1) - .5) * .24 + vec2(.14, -.07);
  float planeH = (.22 + .78 * h) + dot(-bestR, tilt);
  float jointBevel = clamp(edge * 4.8, 0., 1.);
  return planeH * (.76 + .24 * jointBevel);
}

// Crisp flat-topped angular slate stepping cobble (zero hairline edge inversion)
float slateCobble(vec2 p, vec2 ctr, vec2 rad, float rot, float hTop) {
  float c = cos(rot), s = sin(rot);
  vec2 q = mat2(c, -s, s, c) * (p - ctr) / rad;
  vec2 aq = abs(q);
  float d = max(max(aq.x, aq.y), (aq.x + aq.y) * .72);
  if (d > 1.35)
    return -1.0;
  float slope = 1.0 - smoothstep(.62, 1.08, d);
  float tilt = .06 * q.x - .04 * q.y + .018 * ridge(p * 3.8);
  return (hTop + tilt) * slope;
}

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
  float flutter = smoothstep(.15, .75, load + .25 * strength);
  return vec3(strength * (.22 + .95 * bend),
              .16 * load + .45 * flutter * sin(8. * phase + flutterPhase - .55),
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

const float WATER_Y = 0.0, FAR = 140.0, SLOPE = 5.2, HAZE = 260.0;
const vec3 EYE = vec3(0.88, 0.92, -4.25);
const vec3 LOOK = vec3(-0.08, 0.34, 4.2);
const vec3 CLOSE = vec3(0.55, 0.42, -0.95);
const vec3 CLOOK = vec3(-0.48, 0.44, 2.25);
const vec3 CUT_B_EYE = vec3(-1.45, 1.45, 5.4);
const vec3 CUT_B_LOOK = vec3(0.35, 0.24, -0.4);
// Low golden-ivory sun gleaming through a dramatic break in dark slate storm clouds.
const vec3 SUN = normalize(vec3(-0.06, 0.19, 0.98));

// Sinuous slate shoreline and stepped bedding cleavage shelves.
float shoreX(float z) {
  return -.68 + .38 * sin(.32 * z + .35) + .22 * sin(.74 * z - .8) - .04 * clamp(z, -6., 18.);
}

// Sharp planar cleaved slate steps (angular bevels rather than wavy ripples)
float slateStep(float x) {
  float f = floor(x), fr = x - f;
  return f + clamp(fr * 3.8, 0., 1.) * .24 + clamp((fr - .18) / .82, 0., 1.) * .76;
}

float bedrock(vec2 p) {
  float sx = shoreX(p.y);
  float bank = sx - p.x; // positive on slate bank, negative in pool
  // Foreground angular flat-topped wet slate cobbles (clean shoreline bevels, no dark edge hairline)
  float c1 = slateCobble(p, vec2(.18, -1.65), vec2(.38, .32), .42, .24);
  float c2 = slateCobble(p, vec2(-.18, -1.85), vec2(.24, .18), -.35, .14);
  float c3 = slateCobble(p, vec2(.48, -1.88), vec2(.22, .16), .75, .12);
  float cobbles = max(max(c1, c2), c3);

  // Craggy atmospheric distant headland enclosing the tarn with a low valley notch for sky break
  float farBank = 0.;
  if (p.y > 10.) {
    float notch = 1. - .72 * exp(-sq((p.x - .15) / 4.2));
    float crag = 1.15 + 2.2 * fb2(p * .075 + 2.1) + .95 * (1. - abs(2. * fb2(p * .16) - 1.)) +
                 .45 * (1. - abs(2. * n(p * .42) - 1.));
    float startZ = mix(10., 14., band(-4., 1., p.x));
    farBank = band(startZ, startZ + 12., p.y) * notch * crag;
  }

  // Non-repeating cleaved tilted slate slabs stepping down cleanly into the water
  float onBank = band(.04, .48, bank);
  float warp = .75 * fb2(p * .24 + 3.1) + .25 * n(p * .62);
  float cleave = p.x * 1.05 - p.y * .32 + warp;
  float strata = .16 * slateStep(cleave * .95);
  float blockFade = band(-14., -7., p.y) * (1. - band(14., 24., p.y));
  if (bank > .02 && bank < 6.0 && blockFade > .01) {
    strata += .20 * slateSlabs(p, 1.35) * blockFade;
  }
  float microCleave = .024 * (1. - abs(2. * n(vec2(p.x * 2.8 - p.y * 1.1, p.y * 1.9)) - 1.));
  float rise = -.52 + .52 * band(-.38, .06, bank) +
               .58 * band(.04, .92, bank) + .96 * band(.85, 5.2, bank) * (.45 + .55 * fb2(p * .16));
  float bankY = rise + (strata + microCleave) * onBank + farBank;
  return cobbles > 0. ? max(bankY, cobbles - .02) : bankY;
}

float height(vec2 p) { return max(WATER_Y, bedrock(p)); }

// High-contrast moody slate-blue storm sky with a bright luminous cloud break reflected on water.
vec3 sky(vec3 v, vec3 sun) {
  float y = max(.001, v.y);
  float s = max(dot(v, sun), 0.);
  vec3 zenith = vec3(.036, .078, .175);
  vec3 horizon = mix(vec3(.13, .19, .30), vec3(.72, .62, .48), pow(s, 2.4));
  vec3 c = mix(horizon, zenith, pow(sat(y), .48));

  // Focused bright luminous sky break directly above the valley notch & reflected pool
  vec3 patchDir = normalize(vec3(-.05, .17, .98));
  float patchGlow = pow(sat(dot(normalize(v), patchDir)), 12.0);
  c += vec3(1.50, 1.32, 1.02) * patchGlow * 1.35;

  // Brooding dark slate clouds framing the bright luminous opening
  vec2 q = v.xz / (y + .075);
  q = R * q * vec2(.75, 1.25) + vec2(18., 5.);
  float cloud = .60 * fb(q * .78) + .28 * fb(q * 2.2 + 2.4) + .12 * n(q * 6.5);
  float breakMask = 1. - smoothstep(.10, .38, length(v.xz - patchDir.xz) + abs(v.y - patchDir.y) * 1.35);
  float cover = band(.30, .64, cloud - .42 * breakMask) * band(.01, .16, y);
  vec3 cDark = vec3(.09, .125, .185);
  vec3 cRim = vec3(1.05, .90, .68);
  float rimLit = sat(.25 + .75 * pow(s, 2.2) + .65 * breakMask);
  c = mix(c, mix(cDark, cRim, rimLit * .78), cover * .90);

  c += vec3(.58, .40, .18) * pow(s, 28.) + vec3(2.1, 1.75, 1.15) * band(.9993, .9999, s);
  return c;
}

// Graceful S-arching reed culm + 2-segment drooping blades + multi-spikelet feathered plume
// with exact rest-vs-deformed world correspondence.
void reedStem(vec3 o, vec3 v, vec2 rootXZ, float H, float leanX, float leanZ, float seed,
              float seconds, float windAmp, inout float t, inout vec3 norm, inout vec3 pigment,
              inout int hitId, inout vec3 restOff) {
  float rootY = bedrock(rootXZ);
  vec3 origin = vec3(rootXZ.x, rootY - .05, rootXZ.y);
  vec2 heading = any(notEqual(uWindHeading, vec2(0.))) ? normalize(uWindHeading)
                                                       : normalize(vec2(.92, .38));
  float flutter = 0.;
  vec2 bendXZ = vec2(0.);
  if (windAmp > 0.) {
    vec3 gust = windInstanceSample(seconds, 4.2, windAmp, origin, vec3(heading.x, 0., heading.y) / 9.0,
                                   uint(seed * 997. + 17.));
    bendXZ = (.32 * H) * (heading * gust.x + .32 * vec2(-heading.y, heading.x) * gust.y);
    flutter = gust.z;
  }

  vec3 restTip = origin + vec3(leanX, H * .95, leanZ);
  vec3 defTip = restTip + vec3(bendXZ.x, -.09 * length(bendXZ), bendXZ.y);
  vec3 bMid = .5 * (origin + defTip);
  float bRad = H * .70 + .40;
  vec3 q0 = o - bMid;
  float proj = dot(q0, v);
  if (proj * proj - (dot(q0, q0) - bRad * bRad) < 0.)
    return;

  // 6-segment graceful whip-arching reed culm (smooth curve + natural tip droop)
  vec3 prevD = origin;
  for (int s = 1; s <= 6; s++) {
    float u = float(s) / 6.0;
    float uPrev = float(s - 1) / 6.0;
    float uArch = pow(u, 1.85);
    float uDroop = -.08 * H * pow(u, 3.0) * (1. + .35 * length(vec2(leanX, leanZ)));
    float uBend = smoothstep(0., 1., u);
    vec3 curR = origin + vec3(leanX * uArch, H * u + uDroop, leanZ * uArch);
    vec3 disp = vec3(bendXZ.x * uBend, -.09 * length(bendXZ) * uBend, bendXZ.y * uBend);
    vec3 curD = curR + disp;

    vec3 axis = curD - prevD;
    float L = length(axis);
    if (L > .001) {
      axis /= L;
      vec3 q = o - prevD;
      float oy = dot(q, axis), dy = dot(v, axis);
      vec3 ox = q - oy * axis, dx = v - dy * axis;
      float r0 = mix(.020, .009, uPrev), r1 = mix(.020, .009, u);
      float pad = .00070 * length(o - prevD);
      float k = (r1 - r0) / L, r = max(r0, pad) + k * oy;
      float a = dot(dx, dx) - k * k * dy * dy, b = dot(ox, dx) - k * dy * r, c = dot(ox, ox) - r * r;
      float disc = b * b - a * c;
      if (disc > 0. && abs(a) > 1e-6) {
        float at = (-b - sqrt(disc)) / a;
        float y = oy + dy * at;
        if (at > .015 && at < t && y >= 0. && y <= L) {
          t = at;
          vec3 az = normalize(ox + dx * at);
          norm = normalize(az - k * axis);
          float fracU = uPrev + (y / L) / 6.0;
          vec3 baseStem = mix(vec3(.075, .118, .028), vec3(.34, .27, .078), fracU);
          float nodeRing = exp(-abs(fract(fracU * 5.) - .5) * 26.);
          pigment = mix(baseStem, vec3(.06, .05, .022), nodeRing * .62);
          hitId = 3;
          float uh = smoothstep(0., 1., clamp(fracU, 0., 1.));
          restOff = vec3(bendXZ.x * uh, -.09 * length(bendXZ) * uh, bendXZ.y * uh);
        }
      }
    }
    prevD = curD;
  }

  // 3 arching 2-segment ribbon blades + 2 feathery overlapping panicle plumelets
  for (int b = 0; b < 5; b++) {
    float B = float(b);
    bool isPlume = b >= 3;
    float uStart = isPlume ? (.82 + .08 * float(b - 3)) : (.28 + .18 * B);
    float uArch0 = pow(uStart, 1.85);
    float uDroop0 = -.08 * H * pow(uStart, 3.0) * (1. + .35 * length(vec2(leanX, leanZ)));
    float uBend = smoothstep(0., 1., uStart);
    vec3 disp0 = vec3(bendXZ.x * uBend, -.09 * length(bendXZ) * uBend, bendXZ.y * uBend);
    vec3 attachD = origin + vec3(leanX * uArch0, H * uStart + uDroop0, leanZ * uArch0) + disp0;
    float ang = seed * 6.28 + B * 2.25;
    vec3 dir = normalize(vec3(cos(ang) * .85 + leanX * .32, isPlume ? .72 : .42, sin(ang) * .85));
    vec3 side = normalize(cross(dir, vec3(0., 1., .01)));
    vec3 plane = normalize(cross(side, dir));
    float bLen = isPlume ? .34 : (.54 + .18 * hash(vec2(seed, B)));
    float den = dot(v, plane);
    if (abs(den) < .03)
      continue;
    float at = -dot(o - attachD, plane) / den;
    if (at <= .015 || at >= t)
      continue;
    vec3 pt = (o + at * v) - attachD;
    float s = dot(pt, dir) / bLen;
    if (s < 0. || s > 1.)
      continue;
    // Parabolic arch/droop along the ribbon blade so blades bend gracefully rather than straight spikes
    float sag = isPlume ? (.04 * s * s) : (.14 * s * s);
    float w = dot(pt, side) - (.06 * s * s * flutter);
    float plumeEnv = pow(sin(clamp(s, 0., 1.) * 3.14159), .70) * (.85 + .15 * sin(s * 20. + seed * 9.));
    float halfW = isPlume ? (.046 * plumeEnv) : (.026 * (1. - s * .84));
    // Shift width test smoothly to follow subtle arch in plane
    if (abs(w - sag * sign(cos(ang))) > halfW)
      continue;
    t = at;
    norm = dot(plane, v) > 0. ? -plane : plane;
    float plumeSilky = isPlume ? (.84 + .16 * n(vec2(s * 16., w * 40.) + seed * 7.)) : 1.;
    pigment = isPlume ? mix(vec3(.24, .18, .12), vec3(.54, .44, .28), s) * plumeSilky
                      : mix(vec3(.095, .145, .035), vec3(.36, .28, .078), s);
    hitId = 3;
    float uh = smoothstep(0., 1., clamp(uStart + .15 * s, 0., 1.));
    restOff = vec3(bendXZ.x * uh, -.09 * length(bendXZ) * uh, bendXZ.y * uh);
  }
}

bool traceReeds(vec3 o, vec3 v, float limit, float seconds, float windAmp, out float t,
                out vec3 norm, out vec3 pigment, out vec3 restOff) {
  t = limit;
  norm = vec3(0, 1, 0);
  pigment = vec3(0);
  restOff = vec3(0);
  int hitId = 0;

  // Tight bounding box around the reed bank clump arching over the bright reflected sky patch
  vec3 bMin = vec3(-1.35, -.25, -.45), bMax = vec3(2.45, 2.80, 4.45);
  vec3 invV = 1. / (v + sign(v) * 1e-6);
  vec3 t0 = (bMin - o) * invV, t1 = (bMax - o) * invV;
  vec3 tMin = min(t0, t1), tMax = max(t0, t1);
  float tEnter = max(max(tMin.x, tMin.y), tMin.z);
  float tExit = min(min(tMax.x, tMax.y), tMax.z);
  if (tExit < max(.015, tEnter) || tEnter >= limit)
    return false;

  // 22 distinct bank reeds clustered along the slate ledges & arching across the sky reflection
  for (int i = 0; i < 22; i++) {
    float I = float(i);
    float s1 = hash(vec2(I + 1.3, 7.1)), s2 = hash(vec2(I + 3.7, 19.3));
    float rz = mix(-.15, 3.85, I / 21. + .04 * (s1 - .5));
    float rx = shoreX(rz) + mix(-.12, .40, s2);
    float H = mix(1.35, 2.38, hash(vec2(I, 31.7)));
    float leanX = mix(.32, 1.12, s1);
    float leanZ = (s2 - .5) * .34;
    reedStem(o, v, vec2(rx, rz), H, leanX, leanZ, s1 + I * .13, seconds, windAmp, t, norm,
             pigment, hitId, restOff);
  }
  return hitId == 3;
}

bool marchBedrock(vec3 o, vec3 v, float maxDist, int stepCap, out float t, out float lo) {
  t = 0.;
  lo = 0.;
  if (v.y < -.002 && o.y > WATER_Y)
    maxDist = min(maxDist, (o.y - WATER_Y) / -v.y + .05);
  int maxSteps = uReference ? min(520, stepCap * 2) : stepCap;
  for (int i = 0; i < 520; i++) {
    if (i >= maxSteps || t > maxDist)
      return false;
    vec3 p = o + t * v;
    float gap = p.y - height(p.xz);
    if (gap <= 0.)
      return true;
    lo = t;
    float minStep = max(.0015, t * .0012) * (uReference ? .45 : 1.0);
    t += max(minStep, min(gap / (.22 + max(0., -v.y) + SLOPE * length(v.xz)), maxDist * .025));
  }
  return false;
}

vec3 slateNormal(vec3 p, float t) {
  vec2 q = p.xz;
  float footprint = max(.0001, t / uResolution.y);
  float e = max(.0009, footprint * .48);
  vec2 dx = vec2(e, 0.);
  float hx = bedrock(q + dx) - bedrock(q - dx), hz = bedrock(q + dx.yx) - bedrock(q - dx.yx);
  vec3 N = normalize(vec3(-hx, max(.08, 2. * e), -hz));
  float bumpScale = .055;
  float fade = 1. - band(.12, .85, footprint / bumpScale);
  // Non-periodic cleaved slate micro-grain along bedding strike
  vec2 b = vec2(dot(q, vec2(1.45, -.52)) / bumpScale + p.y * 1.4,
                dot(q, vec2(.52, 1.45)) / (bumpScale * 2.8));
  float gX = fb2(b + vec2(.08, 0.)) - fb2(b - vec2(.08, 0.));
  float gZ = fb2(b + vec2(0., .08)) - fb2(b - vec2(0., .08));
  vec3 res = normalize(N + fade * .22 * vec3(gX * .9 + gZ * .3, 0., -gX * .35 + gZ * .85));
  res.y = max(.05, res.y);
  return normalize(res);
}

vec3 shadeSlate(vec3 p, vec3 N, vec3 v, vec3 sun, vec3 sunCol, vec3 skyAmb) {
  vec2 q = p.xz;
  float fine = fb(q * 3.2);
  float strata = ridge(vec2(q.x * 2.8 - q.y * 1.1, p.y * 4.5));
  float grain = n(q * 18.0 + p.y * 8.0);
  vec3 drySlate = mix(vec3(.042, .048, .062), vec3(.112, .120, .136), .60 * fine + .40 * strata);
  float wet = 1. - band(.0, .48, p.y - WATER_Y);
  vec3 wetSlate = drySlate * mix(1., .40, wet);
  float moss = band(.54, .82, fb(q * .95 + 3.1)) * band(.38, .82, N.y) * (1. - wet * .90);
  wetSlate = mix(wetSlate, vec3(.062, .092, .038), moss * .65);
  // Subtle distant crag/heather variation on the far headland
  float farFade = band(14., 22., p.z);
  wetSlate = mix(wetSlate, mix(vec3(.075, .072, .068), vec3(.12, .11, .085), fine), farFade * .55);

  float nd = max(dot(N, sun), 0.);
  vec3 env = sky(reflect(v, N), sun);
  float mineralBreak = .42 + .58 * grain;
  float fres = (mix(.025, .10, wet) + mix(.08, .48, wet) * pow(1. - sat(dot(-v, N)), 4.5)) *
               mix(.55, 1.0, mineralBreak);
  vec3 hv = normalize(sun - v);
  float spec = pow(max(dot(N, hv), 0.), mix(20., 68., wet)) * mix(.08, .55, wet) * mineralBreak;
  vec3 diff = wetSlate * (skyAmb * (.54 + .46 * N.y) + sunCol * nd * .78);
  return mix(diff, env * (.42 + .48 * wet), fres * .58) + sunCol * spec;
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
  int viewMode = (uView == 0 && uCamMode == 1) ? 5 : uView;
  bool neutralGray = (uLight == 3 || uLightMode == 1 || uDebug == 5);
  float windAmp = uWindStrength > 0. ? clamp(uWindStrength, 0., 1.)
                                     : ((uTime > 0. || viewMode == 2) ? .68 : 0.);

  vec3 eye = EYE, look = LOOK;
  if (viewMode == 1) {
    // Strafe preset
    float s = .55 + .75 * sin(uTime * 1.15);
    eye = EYE + vec3(s, 0., .15 * cos(uTime * 1.15));
    look = LOOK + vec3(.35 * s, 0., 0.);
  } else if (viewMode == 3) {
    // Disocclusion preset: sweeps past foreground slate spur
    float u = .5 - .5 * cos(uTime * 1.1);
    eye = mix(vec3(-.15, .58, -2.95), vec3(1.35, .86, -3.45), u);
    look = vec3(.05, .36, 3.6);
  } else if (viewMode == 4) {
    // Cut preset: jumps between hero view and reverse/bank cut
    bool cutB = (uTime == 0.) || (fract(uTime / 3.0) >= .5);
    if (cutB) {
      eye = CUT_B_EYE;
      look = CUT_B_LOOK;
    }
  } else if (viewMode == 5) {
    // Macro close-up
    eye = CLOSE;
    look = CLOOK;
  }

  if (length(uEye - uTarget) > .001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 f = normalize(look - eye),
       right = normalize(cross(abs(f.y) > .999 ? vec3(0, 0, 1) : vec3(0, 1, 0), f)),
       up = cross(f, right);
  eye += uSlide * right;
  vec2 uv = (2. * gl_FragCoord.xy - uResolution) / uResolution.y;
  vec3 v = normalize(f + .52 * (uv.x * right + uv.y * up));

  vec3 sun = normalize(uLight == 1 ? vec3(.38, .82, .42)
                                   : uLight == 2 ? vec3(.88, .18, .44) : SUN);
  vec3 sunCol = uLight == 1 ? vec3(1.45, 1.42, 1.36) : vec3(2.20, 1.62, 1.02);
  vec3 skyAmb = vec3(.20, .28, .42);

  float t = FAR, lo = 0.;
  bool hitGround = marchBedrock(eye, v, FAR, 380, t, lo);
  if (hitGround) {
    for (int i = 0; i < 8; i++) {
      float m = (t + lo) * .5;
      vec3 p = eye + m * v;
      if (p.y > height(p.xz))
        lo = m;
      else
        t = m;
    }
  } else {
    t = FAR;
  }

  float rT;
  vec3 rN, rCol, rOff;
  bool hitReed = traceReeds(eye, v, t, uTime, windAmp, rT, rN, rCol, rOff);

  vec3 color = sky(v, sun);
  vec3 worldN = vec3(0.);
  int featureId = 0; // 0=sky, 1=slate, 2=water(sky refl), 3=reed, 4=water(geom refl)
  float primDepth = hitReed ? rT : (hitGround ? t : FAR);
  float reflVirtDepth = 0.;
  bool isWater = false;

  if (hitReed) {
    featureId = 3;
    worldN = rN;
    float viewSun = sat(dot(v, sun));
    float wrap = sat((dot(rN, sun) + .38) / 1.38);
    vec3 sss = rCol * vec3(1.55, 1.25, .48) * pow(viewSun, 2.6) * 1.05;
    vec3 rim = sunCol * pow(1. - abs(dot(v, rN)), 2.5) * pow(viewSun, 1.4) * .38;
    color = rCol * (skyAmb * (.55 + .45 * rN.y) + sunCol * wrap * .85) + sss + rim;
    float haze = 1. - exp(-rT / HAZE);
    color = mix(color, sky(vec3(v.x, .04, v.z), sun) * .85, haze);
  } else if (hitGround) {
    vec3 p = eye + t * v;
    float bedY = bedrock(p.xz);
    float depth = max(0., WATER_Y - bedY);
    if (depth > .001) {
      isWater = true;
      featureId = 2;
      // Gentle coherent long-wavelength water ripples so reed reflections stay unbroken
      float ripAmp = windAmp > 0. ? (.004 + .011 * windAmp) : .0015;
      vec2 wq = p.xz * 1.35;
      float ph1 = wq.x * 1.2 + wq.y * 1.9 - uTime * 2.2;
      float ph2 = -wq.x * 1.8 + wq.y * 1.4 - uTime * 2.6;
      vec3 wn = normalize(vec3(ripAmp * (cos(ph1) + .45 * (n(wq * 1.5) - .5)), 1.,
                               ripAmp * (sin(ph2) + .45 * (n(wq * 1.7 + 4.) - .5))));
      worldN = wn;
      vec3 reflDir = reflect(v, wn);

      float rtG, rLo;
      bool rHitG = marchBedrock(p + wn * .015, reflDir, 45., 110, rtG, rLo);
      if (!rHitG)
        rtG = 45.;
      float rtR;
      vec3 rRN, rRC, rROff;
      bool rHitR = traceReeds(p + wn * .015, reflDir, rtG, uTime, windAmp, rtR, rRN, rRC, rROff);

      vec3 reflCol = sky(reflDir, sun);
      reflVirtDepth = 38.0;
      if (rHitR) {
        featureId = 4;
        reflVirtDepth = rtR;
        // Natural backlit + sky-lit reed reflection (rich olive-amber rather than pitch-black razor lines)
        float rViewSun = sat(dot(reflDir, sun));
        float rWrap = sat((dot(rRN, sun) + .40) / 1.40);
        vec3 rSss = rRC * vec3(1.35, 1.12, .45) * pow(rViewSun, 2.4) * .80;
        reflCol = rRC * (skyAmb * (.65 + .35 * rRN.y) + sunCol * rWrap * .75) + rSss;
      } else if (rHitG) {
        featureId = 4;
        reflVirtDepth = rtG;
        vec3 rp = p + wn * .015 + rtG * reflDir;
        vec3 rSN = slateNormal(rp, t + rtG);
        reflCol = shadeSlate(rp, rSN, reflDir, sun, sunCol, skyAmb);
      }

      float fres = .04 + .92 * pow(1. - sat(dot(-v, wn)), 4.6);
      vec3 bedCol = vec3(.020, .026, .032) * (skyAmb + sunCol * .18);
      vec3 waterBase = mix(bedCol, vec3(.016, .024, .032) * (skyAmb + .22 * sunCol),
                           1. - exp(-depth * 3.2));
      color = mix(waterBase, reflCol, fres);
      color += sunCol * pow(max(dot(reflDir, sun), 0.), 320.) * .70;
    } else {
      featureId = 1;
      worldN = slateNormal(p, t);
      color = shadeSlate(p, worldN, v, sun, sunCol, skyAmb);
    }
    float haze = 1. - exp(-t / HAZE);
    color = mix(color, sky(vec3(v.x, .04, v.z), sun) * .85, sat(haze));
  }

  // Diagnostic modes
  if (uDebug == 1) {
    vec3 nOut = featureId > 0 ? (worldN * .5 + .5) : vec3(0.);
    fragColor = vec4(nOut, 1.);
    return;
  }
  if (uDebug == 2) {
    // Linear depth (R) + reflection virtual hit depth (G) + reflection/feature validity (B)
    float dLin = featureId > 0 ? sat(primDepth / 30.0) : 0.0;
    float dRefl = isWater ? sat((primDepth + reflVirtDepth) / 60.0) : 0.0;
    float flag = isWater ? 1.0 : (featureId == 3 ? .55 : (featureId == 1 ? .22 : 0.05));
    fragColor = vec4(dLin, dRefl, flag, 1.);
    return;
  }
  if (uDebug == 3) {
    // Feature IDs: 0=sky, 1=slate bank, 2=water(sky reflection), 3=reed, 4=water(reed/slate reflection)
    if (featureId == 1)
      color = vec3(.62, .42, .22);
    else if (featureId == 2)
      color = vec3(.14, .78, .92);
    else if (featureId == 4)
      color = vec3(.08, .44, .70);
    else if (featureId == 3)
      color = vec3(.34, .92, .28);
    else
      color = vec3(.08, .12, .26);
    fragColor = vec4(color, 1.);
    return;
  }
  if (uDebug == 4) {
    // Foliage rest-vs-deformed correspondence offset on reeds
    if (featureId == 3)
      color = clamp(.5 + rOff * 3.8, 0., 1.);
    else
      color = vec3(.06, .06, .08);
    fragColor = vec4(color, 1.);
    return;
  }

  color = aces(color * 1.12);
  if (neutralGray) {
    float l = dot(color, vec3(.2126, .7152, .0722));
    color = vec3(l);
  }
  fragColor = vec4(pow(max(color, 0.), vec3(1. / 2.2)), 1.);
}
