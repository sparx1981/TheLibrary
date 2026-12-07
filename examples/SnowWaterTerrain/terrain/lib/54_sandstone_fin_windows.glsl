#version 300 es
// Credits:
// Hash without Sine adapted from David Hoskins (MIT, https://www.shadertoy.com/view/4djSRW).
// Polynomial smin/smax and tetrahedral SDF normals adapted from Inigo Quilez (MIT, https://iquilezles.org/).
// ACES fitted RRT/ODT transform by Stephen Hill, Baking Lab (MIT, https://github.com/TheRealMJP/BakingLab).
// Sandstone fin maze SDF, inclined resistant bedding relief, through-going arch window CSG,
// dual-sided SDF thickness probe, angular desert talus, and diagnostics are original derivations.
precision highp float;
precision highp int;

// Bare sandstone fin maze: parallel tectonic-joint fins, inclined resistant sandstone beds,
// breached fins with true 3D through-going arch windows, thickness-sensitive shading,
// and dual-sided silhouettes.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless atmospheric loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = dry desert sandstone; > 0.5 = post-storm damp sandstone sheen
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up of breached arch window & inclined beds
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse (opposite-side silhouettes through windows)
uniform int uLight;       // 0 = Default sun, 1 = High midday sun, 2 = Low raking alternate sun
uniform int uDebug;       // 0 = Beauty, 1 = Local fin thickness + inclined beds + arch rims, 2 = Dual-sided face/landform map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & near-field bedding precision
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 660.0;
const float HAZE = 460.0;

// Fin coordinate basis: parallel tectonic joints striking WSW-ENE (~16 deg off X), stacked along ~Z
const float FIN_ANG = 0.28;
const vec2 FIN_ALONG = vec2( cos(FIN_ANG),  sin(FIN_ANG));
const vec2 FIN_PERP  = vec2(-sin(FIN_ANG),  cos(FIN_ANG));
const float FIN_SPACING = 15.8;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth min/max (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

float smax(float a, float b, float k) {
  return -smin(-a, -b, k);
}

// Hash without Sine (David Hoskins, MIT)
float hash12(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float hash11(float p) {
  p = fract(p * 0.1031);
  p *= p + 33.33;
  p *= p + p;
  return fract(p);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float s = 0.56 * vnoise(p);
  p = R2 * p * 2.04 + vec2(11.3, -7.8);
  s += 0.28 * vnoise(p);
  p = R2 * p * 2.06 + vec2(-6.1, 13.2);
  s += 0.16 * vnoise(p);
  return s;
}

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R2 * p * 2.06 + vec2(-6.4, 14.9);
  s += 0.14 * vnoise(p);
  p = R2 * p * 2.04 + vec2(9.2, -12.7);
  s += 0.08 * vnoise(p);
  return s;
}

float finWarpU(float v) {
  return 1.55 * sin(v * 0.036 + 0.4) + 0.65 * cos(v * 0.078 - 1.1);
}

vec2 toFinUV(vec2 xz) {
  float v = dot(xz, FIN_ALONG);
  float u = dot(xz, FIN_PERP) + finWarpU(v);
  return vec2(u, v);
}

vec3 finToWorld(float u, float v, float y) {
  float uRaw = u - finWarpU(v);
  vec2 xz = uRaw * FIN_PERP + v * FIN_ALONG;
  return vec3(xz.x, y, xz.y);
}

// ============================================================================
// Stratigraphic Bedding: Inclined Entrada/Navajo Resistant Sandstone Beds (~14 deg dip)
// ============================================================================
float strataCoord(vec3 p) {
  float tilt = 0.23 * p.x + 0.085 * p.z;
  float warp = 1.35 * sin(p.x * 0.028 + 0.4) + 0.88 * cos(p.z * 0.024 - 0.6);
  return p.y - tilt + warp;
}

float resistantBedRelief(float bz, vec2 xz) {
  // Crisp angular sandstone ledges & recessed shale partings (high-contrast resistant horizons!)
  float r = 0.0;
  r += 0.34 * sin(bz * 0.46 + 0.5) + 0.22 * sin(bz * 1.18 - 0.7);
  // Protruding resistant caprock ledges with flat-stepped shelves
  r += 0.62 * exp(-sq((bz - 13.6) / 0.92));
  r += 0.50 * exp(-sq((bz -  4.2) / 0.88));
  r += 0.48 * exp(-sq((bz - 20.8) / 0.90));
  // Deeply undercut soft mudstone partings
  r -= 0.52 * exp(-sq((bz -  8.4) / 0.68));
  r -= 0.42 * exp(-sq((bz - 17.2) / 0.62));
  // Subtle cross-bedded sandstone ribs
  float crossPhase = bz * 4.2 + 0.75 * sin(xz.x * 0.22 + xz.y * 0.18);
  r += 0.062 * sin(crossPhase);
  return r;
}

// Low wind-scoured red slickrock sandstone pavement sheets emerging smoothly from corridor sand
float desertFloor(vec2 xz, out float mesaWeight, out float slabMask) {
  float r = length(xz);
  // Broad sweeping wind-drifted red desert sand dunes (zero corduroy stripes or round mounds!)
  float dunes = 0.88 * fbm3(xz * 0.032 + vec2(2.1, -3.4))
              + 0.28 * fbm3(xz * 0.095 - vec2(4.2, 1.7));

  // Flat weathered Navajo slickrock bedrock benches peeking through the corridor sand
  float slickRaw = fbm3(xz * 0.12 + vec2(-1.4, 3.8));
  float slickZone = (1.0 - band(34.0, 58.0, r)) * band(0.56, 0.72, slickRaw);
  float slabs = slickZone * (0.20 + 0.14 * fbm3(xz * 0.55));
  slabMask = sat(slickZone * 1.15);

  float base = 0.25 + dunes + slabs;

  // Distant terraced Colorado Plateau sandstone mesas & buttes (r > 94m)
  float mMask = band(92.0, 175.0, r);
  float rawM = fbm3(xz * 0.0068 + vec2(4.8, -2.3));
  float tier1 = band(0.34, 0.44, rawM) * 28.0;
  float tier2 = band(0.52, 0.61, rawM) * 34.0;
  float tier3 = band(0.68, 0.76, rawM) * 22.0;
  float corridorOpen = 1.0 - 0.44 * exp(-sq(xz.x / 120.0));
  float mesaH = mMask * (tier1 + tier2 + tier3) * (0.48 + 0.52 * corridorOpen);
  mesaWeight = sat(mMask * band(4.0, 22.0, mesaH));
  return base + mesaH;
}

// Fractured natural eroded sandstone arch vault opening SDF (negative INSIDE open through-going window)
// Combines natural flat-bedded lintel crown, angled slab jambs, and undercut base so arches look carved
// from real jointed Utah sandstone instead of smooth clay ovals!
float archVaultSDF(float v, float y, float vCenter, float yCenter, float halfW, float halfH, float skew) {
  float dv = (v - vCenter) / max(halfW, 0.5);
  float dy = (y - yCenter) / max(halfH, 0.5);
  // Subtle diagonal tilt following the ~14 deg bedding dip + asymmetric undercut jamb
  float dipSkew = 0.16 * dv;
  float dyBed = dy - dipSkew;
  float archTaper = 1.0 - 0.20 * band(-0.25, 0.85, dyBed) + skew * dyBed * 0.22;
  float dvScaled = dv / max(archTaper, 0.48);
  // Higher superellipse exponent (2.7..3.1) yields blocky-vaulted sandstone lintels & fractured jambs!
  float p = (dyBed < 0.0) ? 2.9 : 2.6;
  float qx = pow(max(abs(dvScaled), 1e-5), p);
  float qy = pow(max(abs(dyBed), 1e-5), p);
  float distNorm = pow(qx + qy, 1.0 / p) - 1.0;
  return distNorm * min(halfW, halfH);
}

// Evaluate parallel breached sandstone fin at track index k
float evalFin(vec3 p, vec2 uv, float k,
              out float finThickEst, out float archRimProx, out float sideSign) {
  float uCenter = k * FIN_SPACING;
  float du = uv.x - uCenter;
  float v = uv.y;
  sideSign = (du >= 0.0) ? 1.0 : -1.0;

  // Limit fin maze cleanly (tracks -2..+3); outer desert opens to bright Utah sky & mesas!
  float mazeFade = 1.0 - band(64.0, 88.0, abs(v));
  if (k < -2.5 || k > 3.5 || mazeFade < 0.01) {
    finThickEst = 6.0;
    archRimProx = 0.0;
    return 1e5;
  }

  float seed = hash11(k * 13.7 + 4.3);
  float seed2 = hash11(k * 29.1 - 8.7);

  float maxPossibleHalfW = 4.6;
  if (abs(du) > maxPossibleHalfW + 9.5) {
    finThickEst = 6.0;
    archRimProx = 0.0;
    return abs(du) - maxPossibleHalfW;
  }

  // Angular terraced sandstone fin crest profile (vertical joint notches + flat-bedded caprock steps!)
  float notch = -1.65 * (1.0 - band(0.0, 0.16, abs(fract(v * 0.085 + seed * 3.1) - 0.5)));
  float baseH = 18.8 + 5.5 * sin(v * 0.062 + seed * TAU)
              + 3.4 * cos(v * 0.135 - seed2 * TAU)
              + 3.0 * (fbm3(vec2(v * 0.048, k * 3.7)) - 0.5) + notch;

  if (abs(k - 0.0) < 0.5) {
    // Hero Fin (k = 0): dramatic ASYMMETRIC Arches NP sandstone skyline!
    float rightTower = 9.2 * exp(-sq((v - 10.2) / 5.2));
    float leftSpire  = 6.4 * exp(-sq((v + 13.6) / 4.6));
    float farRightBreach = 13.5 * band(15.8, 22.8, v);
    baseH = 15.2 + rightTower + leftSpire - farRightBreach
          - 0.6 * exp(-sq((v + 0.6) / 4.6))
          + 1.5 * sin(v * 0.14 + 0.5) + 0.85 * notch;
    baseH = min(baseH, 23.4 + 0.18 * v);
  } else if (abs(k + 1.0) < 0.5) {
    // Foreground Gateway Fin (k = -1): wide open corridor breach framing flanking foreground sandstone buttresses
    float gapCenter = exp(-sq((v + 1.8) / 13.5));
    baseH = 21.0 - 24.5 * gapCenter + 2.8 * sin(v * 0.10 + 1.2) + 0.7 * notch;
  } else if (abs(k - 1.0) < 0.5) {
    // Secondary Fin (k = +1): broad central canyon saddle (v in [-7, +9]) so BRIGHT BLUE DAYLIGHT SKY,
    // sunlit clouds & distant red mesa shine unmistakably straight through Hero Fin's primary arch window,
    // while dramatic sunlit secondary fin towers & side arches flank left (v < -8) and right (v > +11)!
    float skySaddle = 18.5 * exp(-sq((v - 1.2) / 9.2));
    baseH = 20.6 - skySaddle
          + 6.2 * exp(-sq((v - 16.5) / 6.2))
          + 5.5 * exp(-sq((v + 14.0) / 5.8))
          + 2.4 * sin(v * 0.088 - 0.6) + 0.7 * notch;
  } else if (abs(k - 2.0) < 0.5) {
    // Tertiary Fin (k = +2): opens wide across the window sightline (v in [-10, +18]) so clear desert sky &
    // sunlit distant mesas breathe right through BOTH Hero Fin windows, with tall flanking fins beyond!
    float valleyGap = 23.0 * exp(-sq((v - 3.5) / 14.5));
    baseH = 22.0 - valleyGap + 4.5 * cos(v * 0.072 + 0.9) + 0.6 * notch;
  } else if (abs(k - 3.0) < 0.5) {
    float valleyGap = 22.0 * exp(-sq((v - 4.0) / 17.0));
    baseH = 19.5 - valleyGap + 3.8 * sin(v * 0.068 + 0.4);
  }

  baseH *= mazeFade;
  if (baseH < 0.5) {
    finThickEst = 6.0;
    archRimProx = 0.0;
    return 1e5;
  }

  float bz = strataCoord(p);
  float bedDisp = resistantBedRelief(bz, p.xz);

  float hFrac = sat(p.y / max(baseH, 4.0));
  float taper = mix(2.85, 0.68, pow(max(hFrac, 1e-5), 0.72));
  if (abs(k - 0.0) < 0.5) {
    taper *= mix(0.75, 0.94, band(4.0, 18.0, abs(v + 0.8)));
  }
  float alongMod = 0.84 + 0.34 * fbm3(vec2(v * 0.085 + k * 5.1, p.y * 0.042));
  // Sharp vertical tectonic fracture clefts scoring the sandstone fin walls
  float jointCrack = -0.32 * (1.0 - band(0.0, 0.18, abs(fract(v * 0.115 + seed) - 0.5)));
  float halfW = max(0.28, taper * alongMod + bedDisp + jointCrack);

  float rockRough = 0.18 * (fbm3(vec2(v * 0.52 + du * 0.35, bz * 0.65)) - 0.5);

  // Tighter smax bevel (0.34m) preserves crisp fractured sandstone crest ledges & overhanging beds!
  float dSide = abs(du) - halfW + rockRough;
  float dTop  = p.y - baseH + 0.42 * bedDisp + rockRough;
  float dFin  = smax(dSide, dTop, 0.34);

  // ==========================================================================
  // True 3D Through-Going Arch Windows (staggered naturally, NOT rigid bullseye rings!)
  // ==========================================================================
  float dArch = 1e5;
  float archRough = 0.28 * resistantBedRelief(bz, p.xz)
                  + 0.28 * (fbm3(vec2(v * 0.44, p.y * 0.50 + k * 7.3)) - 0.5);

  if (abs(k - 0.0) < 0.5) {
    // Hero Primary Arch Window: monumental 12.6m x 9.0m natural through-window opening directly onto bright Utah daylight sky!
    float a1 = archVaultSDF(v, p.y, -0.8, 8.6, 6.3, 4.5, 0.45) + archRough;
    // Companion high perched sky-window in the right tower (v = +10.6, y = 10.6)
    float a2 = archVaultSDF(v, p.y, 10.6, 10.6, 3.3, 3.5, -0.35) + archRough;
    // Left flank window (v = -16.8, y = 8.6)
    float a3 = archVaultSDF(v, p.y, -16.8, 8.6, 3.9, 3.3, 0.32) + archRough;
    dArch = min(a1, min(a2, a3));
  } else if (abs(k - 1.0) < 0.5) {
    // Secondary Fin (k = +1): flanking arches on the left and right towers framing the central daylight vista
    float a1 = archVaultSDF(v, p.y, 16.2, 10.0, 4.4, 3.8, -0.36) + archRough;
    float a2 = archVaultSDF(v, p.y, -13.5, 8.8, 4.2, 3.5, 0.38) + archRough;
    dArch = min(a1, a2);
  } else if (abs(k - 2.0) < 0.5) {
    float a1 = archVaultSDF(v, p.y, 21.0, 10.8, 4.8, 3.8, 0.30) + archRough;
    float a2 = archVaultSDF(v, p.y, -14.5, 9.5, 4.4, 3.6, -0.30) + archRough;
    dArch = min(a1, a2);
  } else if (abs(k + 1.0) < 0.5) {
    float a1 = archVaultSDF(v, p.y, 17.0, 8.8, 3.6, 3.1, 0.25) + archRough;
    float a2 = archVaultSDF(v, p.y, -20.5, 9.0, 3.8, 3.3, -0.35) + archRough;
    dArch = min(a1, a2);
  } else {
    float cellV = floor((v + seed * 14.0) / 22.0);
    float vArch = (cellV + 0.5) * 22.0 - seed * 14.0 + (hash12(vec2(cellV, k)) - 0.5) * 5.0;
    float yArch = 8.4 + 4.2 * hash12(vec2(cellV + 3.1, k * 2.3));
    float wArch = 3.4 + 2.2 * hash12(vec2(cellV - 1.7, k * 4.1));
    float hArch = 2.9 + 1.8 * hash12(vec2(cellV + 7.4, k * 1.9));
    dArch = archVaultSDF(v, p.y, vArch, yArch, wArch, hArch, (seed2 - 0.5) * 0.6) + archRough;
  }

  // Tighter CSG arch bevel (0.28m) keeps fractured bedding ledges sharp right at the window rim!
  float dBreached = smax(dFin, -dArch, 0.28);

  float archRim = 1.0 - band(0.0, 2.2, max(dArch, 0.0));
  float crestThin = band(0.65, 0.98, hFrac);
  finThickEst = max(0.26, 2.0 * halfW * (1.0 - 0.46 * archRim) * (1.0 - 0.32 * crestThin));
  archRimProx = archRim;

  return dBreached;
}

struct HitMeta {
  float matType;
  float finId;
  float sideSign;
  float thickEst;
  float archRim;
  float strataZ;
  float slabMask;
};

float mapScene(vec3 p, bool needMeta, out HitMeta meta) {
  meta.matType = 1.0;
  meta.finId = 0.0;
  meta.sideSign = 0.0;
  meta.thickEst = 8.0;
  meta.archRim = 0.0;
  meta.strataZ = strataCoord(p);
  meta.slabMask = 0.0;

  float mesaW = 0.0;
  float slabM = 0.0;
  float floorH = desertFloor(p.xz, mesaW, slabM);
  float dFloor = (p.y - floorH) * 0.72;

  if (dot(p.xz, p.xz) > 98.0 * 98.0) {
    if (needMeta) meta.matType = (mesaW > 0.25) ? 2.0 : 1.0;
    return dFloor;
  }

  vec2 uv = toFinUV(p.xz);
  float kCenter = floor(uv.x / FIN_SPACING + 0.5);

  float dFins = 1e5;
  float winK = kCenter;
  float winThick = 6.0;
  float winArch = 0.0;
  float winSide = 1.0;

  for (int i = -1; i <= 1; i++) {
    float k = kCenter + float(i);
    float th, ar, ss;
    float df = evalFin(p, uv, k, th, ar, ss);
    if (df < dFins) {
      dFins = df;
      winK = k;
      winThick = th;
      winArch = ar;
      winSide = ss;
    }
  }

  float dCombined = smin(dFins, dFloor, 0.62);

  if (needMeta) {
    meta.slabMask = slabM;
    if (dFins < dFloor + 0.32) {
      meta.matType = 0.0;
      meta.finId = winK;
      meta.sideSign = winSide;
      meta.thickEst = winThick;
      meta.archRim = winArch;
    } else {
      meta.matType = (mesaW > 0.25) ? 2.0 : 1.0;
      meta.thickEst = 8.0;
    }
  }
  return dCombined;
}

float mapDist(vec3 p) {
  HitMeta dummy;
  return mapScene(p, false, dummy);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT; prompt.md H.2)
vec3 calcNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapDist(p + k.xyy * eps) +
    k.yyx * mapDist(p + k.yyx * eps) +
    k.yxy * mapDist(p + k.yxy * eps) +
    k.xxx * mapDist(p + k.xxx * eps)
  );
}

// Direct 3D SDF thickness probe along inward normal -N (metres)
float probeWallThickness(vec3 p, vec3 N, float structuralEst) {
  float solidAccum = 0.0;
  const float depths[4] = float[4](0.50, 1.30, 2.50, 4.10);
  const float weights[4] = float[4](0.75, 1.00, 1.35, 1.80);
  for (int i = 0; i < 4; i++) {
    float dIn = mapDist(p - N * depths[i]);
    float occ = 1.0 - band(-0.12, 0.28, dIn);
    solidAccum += occ * weights[i];
  }
  return mix(structuralEst, solidAccum, 0.62);
}

// ============================================================================
// Seamless 3.0s High-Desert Sky
// ============================================================================
vec3 skyColor(vec3 v, vec3 sun, float phase, bool neutral) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.050, 0.190, 0.56);
  vec3 horizon = mix(vec3(0.68, 0.72, 0.79), vec3(0.95, 0.74, 0.50), pow(max(s, 1e-6), 2.4));
  vec3 col = mix(horizon, zenith, pow(max(sat(y), 1e-6), 0.45));
  col += vec3(0.42, 0.26, 0.11) * pow(max(s, 1e-6), 6.5) * (1.0 - 0.55 * sat(y));

  float ang = TAU * phase;
  vec2 drift = vec2(cos(ang) * 0.48, sin(ang) * 0.34);
  vec2 q = v.xz / (y + 0.065);
  q = R2 * q * vec2(0.55, 1.65) + vec2(9.0, -4.0) + drift;
  float c0 = fbm4(q * 0.62);
  float c1 = fbm3(q * 2.1 - drift * 1.2);
  float cloud = 0.70 * c0 + 0.30 * c1;
  float vapor = band(0.49, 0.75, cloud) * band(0.015, 0.18, y);

  vec3 cCol = mix(vec3(0.66, 0.64, 0.66), vec3(1.14, 1.03, 0.88),
                  band(0.48, 0.72, cloud) * (0.50 + 0.50 * pow(max(s, 1e-6), 2.0)));
  col = mix(col, cCol, vapor * 0.74);

  float sunGain = neutral ? 0.18 : 1.0;
  col += sunGain * (vec3(0.46, 0.31, 0.14) * pow(max(s, 1e-6), 24.0)
                  + vec3(1.25, 1.05, 0.74) * band(0.9993, 0.99992, s));
  return col;
}

float cloudDapple(vec2 xz, float phase) {
  float ang = TAU * phase;
  vec2 p = xz * 0.018 + vec2(cos(ang) * 0.55, sin(ang) * 0.42);
  float c = fbm3(p) * 0.65 + 0.35 * sin(xz.x * 0.032 + cos(ang) * 1.15 - xz.y * 0.025);
  return 0.80 + 0.28 * band(0.28, 0.78, c);
}

vec3 thicknessPalette(float thMetres) {
  float t = sat((thMetres - 0.35) / 4.4);
  vec3 thinC = vec3(0.98, 0.92, 0.42);
  vec3 midC  = vec3(0.92, 0.38, 0.24);
  vec3 deepC = vec3(0.20, 0.18, 0.58);
  return (t < 0.45) ? mix(thinC, midC, t / 0.45) : mix(midC, deepC, (t - 0.45) / 0.55);
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(
    0.59719, 0.07600, 0.02840,
    0.35458, 0.90834, 0.13383,
    0.04823, 0.01566, 0.83777
  );
  const mat3 m2 = mat3(
     1.60475, -0.10208, -0.00327,
    -0.53108,  1.10813, -0.07276,
    -0.07367, -0.00605,  1.07602
  );
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  float phase = fract(uTime / 3.0);
  float ang = TAU * phase;

  vec3 eye, look;
  if (uView == 1 || (uView == 0 && uCamMode == 1)) {
    // Macro close-up: framing the grand fractured arch window, inclined resistant beds & bright desert sky through window!
    eye  = finToWorld(-10.8, -4.4,  8.4);
    look = finToWorld(  4.5,  0.4,  9.6);
  } else if (uView == 2) {
    // Reverse: opposite side canyon looking BACK through Hero Fin 0's sunlit arch windows toward foreground fin -1 & sky!
    eye  = finToWorld( 19.2,  4.8,  8.6);
    look = finToWorld( -6.0, -1.6,  9.4);
  } else {
    eye  = finToWorld(-24.8, -4.6,  7.4);
    look = finToWorld(  4.5,  1.2, 10.4);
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
  float fovScale = (uCamMode == 1 && uView == 0) ? 0.48 : 0.60;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  int lightMode = uLightMode;
  bool neutral = (lightMode == 1);
  vec3 sun;
  if (lightMode == 2) {
    sun = normalize(vec3(0.93, 0.17, -0.32));
  } else if (lightMode == 3) {
    sun = normalize(vec3(0.20, 0.24, 0.95));
  } else if (lightMode == 1) {
    sun = normalize(vec3(-0.72, 0.50, -0.48));
  } else {
    if (uLight == 1)      sun = normalize(vec3( 0.24, 0.88, -0.41));
    else if (uLight == 2) sun = normalize(vec3( 0.91, 0.19,  0.37));
    else                  sun = normalize(vec3(-0.82, 0.42, -0.38) + vec3(0.055 * sin(ang), 0.022 * (1.0 - cos(ang)), 0.042 * (1.0 - cos(ang))));
  }

  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 84.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  } else if (eye.y > ceiling && rd.y < 0.0) {
    t = (ceiling - eye.y) / rd.y;
  }

  int maxSteps = uReference ? 260 : 195;
  float stepMul = uReference ? 0.48 : 0.65;

  for (int i = 0; i < 260; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.2 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float d = mapDist(p);
    float hitEps = max(0.0035, t * (uReference ? 0.00042 : 0.00080));
    if (d <= hitEps || (i == maxSteps - 1 && d < 0.22)) {
      if (d < 0.0) {
        float a = lo, b = t;
        for (int k = 0; k < 5; k++) {
          float m = 0.5 * (a + b);
          if (mapDist(eye + m * rd) > 0.0) a = m;
          else b = m;
        }
        t = b;
      } else {
        t += d;
      }
      hit = true;
      break;
    }
    lo = t;
    float minStep = 0.35 * hitEps;
    t += max(minStep, min(d * stepMul, max(0.36, t * 0.085)));
  }

  vec3 color = skyColor(rd, sun, phase, neutral);

  if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.0003, t / max(1.0, uResolution.y));
    HitMeta meta;
    mapScene(p, true, meta);

    float normEps = max(0.006, footprint * (uReference ? 0.60 : 1.00));
    vec3 N = calcNormal(p, normEps);

    float localThick = (meta.matType < 0.5)
                     ? probeWallThickness(p, N, meta.thickEst)
                     : 8.0;
    float thinness = sat(1.0 - (localThick - 0.50) / 3.3);

    float fade1 = 1.0 - band(0.05, 0.44, footprint);
    float fade2 = 1.0 - band(0.012, 0.14, footprint);
    float bz = meta.strataZ;
    if (meta.matType < 0.5 || meta.matType > 1.5) {
      // Crisp eolian cross-bedding laminations + angular sandstone fracture grain
      float crossPhase = bz * 7.8 + 2.0 * fbm3(p.xz * 0.34);
      float lamD = cos(crossPhase) * 0.14 * fade1;
      vec2 gp = vec2(dot(p.xz, FIN_ALONG) * 2.2, bz * 2.8);
      float g0 = fbm3(gp);
      float gx = fbm3(gp + vec2(0.06, 0.0)) - g0;
      float gy = fbm3(gp + vec2(0.0, 0.06)) - g0;
      N = normalize(N + vec3(gx * 0.36 * fade1, lamD + gy * 0.32 * fade1, -gx * 0.20 * fade1));
    } else {
      // Realistic fine wind-rippled desert sand (~0.18m wavelength, Nyquist-filtered, ZERO corduroy stripes!)
      float ripFade = 1.0 - band(0.015, 0.12, footprint);
      float ripPhase = dot(p.xz, vec2(0.84, 0.54)) * 34.0 + 3.2 * fbm3(p.xz * 0.65);
      float ripD = cos(ripPhase) * 0.065 * ripFade * (1.0 - meta.slabMask);
      // Broad soft wind-scour sand micro-variation + rough sandstone slab grain
      vec2 sp = p.xz * 1.6;
      float s0 = fbm3(sp);
      float sx = fbm3(sp + vec2(0.08, 0.0)) - s0;
      float sz = fbm3(sp + vec2(0.0, 0.08)) - s0;
      float slabGrain = mix(0.14, 0.42, meta.slabMask) * fade1;
      N = normalize(N + vec3(ripD * 0.84 + sx * slabGrain, 0.0, ripD * 0.54 + sz * slabGrain));
    }

    // Authentic Colorado Plateau thick-unit sandstone stratigraphy
    float unitWave = fbm3(vec2(bz * 0.19, dot(p.xz, FIN_ALONG) * 0.025))
                   + 0.16 * sin(bz * 0.52) + 0.08 * sin(bz * 1.45);
    float resistLedge = exp(-sq((bz - 13.6) / 1.02)) + 0.85 * exp(-sq((bz - 4.2) / 0.98)) + 0.80 * exp(-sq((bz - 20.8) / 1.02));
    float recessShale = exp(-sq((bz - 8.4) / 0.78)) + 0.85 * exp(-sq((bz - 17.2) / 0.72));
    float fineCross   = 0.5 + 0.5 * sin(bz * 6.2 + 2.2 * fbm3(p.xz * 0.20));

    vec3 wingateRed   = vec3(0.32, 0.092, 0.044);
    vec3 entradaCoral = vec3(0.60, 0.22, 0.092);
    vec3 navajoOchre  = vec3(0.75, 0.41, 0.20);
    vec3 buffCaprock  = vec3(0.79, 0.59, 0.37);

    vec3 finAlb = mix(wingateRed, entradaCoral, band(0.22, 0.62, unitWave));
    finAlb = mix(finAlb, navajoOchre, band(0.58, 0.90, unitWave));
    finAlb = mix(finAlb, buffCaprock, sat(resistLedge) * 0.54);
    finAlb = mix(finAlb, vec3(0.22, 0.068, 0.044), sat(recessShale) * 0.58);
    finAlb *= 0.91 + 0.16 * (fineCross - 0.5) * fade1;

    // Thickness-sensitive patina + vertical dark manganese desert-varnish drapes on thick fin cores
    finAlb = mix(finAlb, vec3(0.80, 0.48, 0.24), thinness * 0.36);
    float steep = 1.0 - band(0.45, 0.84, N.y);
    float varnishStreak = band(0.40, 0.72, fbm3(vec2(dot(p.xz, FIN_ALONG) * 0.38, p.y * 0.028)));
    float varnishMask = steep * varnishStreak * (1.0 - 0.68 * thinness) * (1.0 - 0.65 * meta.archRim);
    finAlb = mix(finAlb, vec3(0.075, 0.056, 0.055), varnishMask * 0.64);
    finAlb = mix(finAlb, vec3(0.70, 0.46, 0.28), band(0.72, 0.94, N.y) * 0.45);

    // Corridor red desert sand + darker weathered red sandstone talus slabs
    float sandVar = fbm3(p.xz * 0.14 + vec2(3.2, -1.9));
    vec3 sandCol = mix(vec3(0.55, 0.27, 0.135), vec3(0.72, 0.45, 0.26), sandVar);
    vec3 slabCol = mix(vec3(0.36, 0.145, 0.075), vec3(0.56, 0.26, 0.13), fbm3(p.xz * 1.4));
    sandCol = mix(sandCol, slabCol, meta.slabMask * 0.82);

    vec3 albedo = (meta.matType < 0.5) ? finAlb
                : (meta.matType > 1.5) ? mix(finAlb, vec3(0.58, 0.31, 0.17), 0.35)
                                       : sandCol;
    float fineG = fbm3(p.xz * 4.6 + vec2(p.y * 2.6, 0.0));
    albedo *= 0.89 + 0.20 * (fineG - 0.5) * fade2;

    float wet = sat(uOpen);
    albedo *= mix(1.0, 0.66, wet);

    // Soft raymarched shadows passing straight through the arch windows! (prompt.md H.4)
    float vis = 1.0;
    float shT = 0.10;
    vec3 shOrigin = p + N * 0.06;
    float shK = (lightMode == 2) ? 10.0 : 7.5;
    for (int i = 0; i < 46; i++) {
      float h = mapDist(shOrigin + sun * shT);
      if (h <= 0.002) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * h / shT);
      if (vis < 0.005 || shT > 95.0) break;
      shT += clamp(h * 0.65, 0.06 + 0.025 * shT, 0.75 + 0.18 * shT);
    }
    vis = sat(vis);

    // 3-tap consistent SDF cavity AO
    float ao = 0.0;
    float aoScale = 1.0;
    for (int i = 1; i <= 3; i++) {
      float da = 0.24 * float(i) * float(i);
      ao += (da - mapDist(p + N * da)) * aoScale;
      aoScale *= 0.50;
    }
    ao = sat(1.0 - ao * 0.58);

    float dapple = (lightMode == 1) ? 1.0 : cloudDapple(p.xz, phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 sunCol = neutral          ? vec3(1.68)
                : (lightMode == 2) ? vec3(2.80, 1.52, 0.74)
                : (lightMode == 3) ? vec3(2.60, 1.50, 0.82)
                : (uLight == 1)    ? vec3(1.98, 1.88, 1.72)
                                   : vec3(2.42, 1.70, 1.02);
    vec3 skyAmb = neutral ? vec3(0.34) : vec3(0.18, 0.31, 0.56);
    vec3 bounceCol = neutral ? vec3(0.24) : vec3(0.56, 0.22, 0.085);

    vec3 illum = skyAmb * (0.36 + 0.64 * N.y) * ao
               + bounceCol * (0.58 - 0.42 * N.y) * (0.50 + 0.50 * ao)
               + sunCol * nd * vis * dapple;

    // Thickness-sensitive warm rim/edge radiance on thin breached arch spans & blade crests
    float backAlign = pow(max(sat(dot(rd, sun) * 0.55 + 0.45), 1e-6), 2.2);
    float viewRim = pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-6), 2.3);
    float wrapSun = sat(dot(N, sun) * 0.45 + 0.55);
    float thinGlow = thinness * (0.35 + 0.65 * meta.archRim)
                   * (0.45 * viewRim + 0.55 * backAlign * wrapSun)
                   * (lightMode == 3 ? 1.48 : 0.72);
    vec3 thinScatterCol = neutral ? vec3(0.32) : vec3(0.96, 0.39, 0.14);

    vec3 H = normalize(sun - rd);
    float specPow = mix(18.0, 44.0, wet);
    float spec = pow(max(dot(N, H), 0.0), specPow) * vis * nd * dapple * mix(0.09, 0.48, wet);

    color = albedo * illum + thinScatterCol * thinGlow * (0.35 + 0.65 * dapple) + sunCol * spec;

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.72, 0.56, 0.46), skyColor(vec3(rd.x, 0.04, rd.z), sun, phase, neutral) * 0.90, 0.55);
    color = mix(color, fogCol, haze);

    // Diagnostics
    if (uDebug == 1) {
      float shade = 0.50 + 0.50 * sat(0.35 + 0.65 * dot(N, sun));
      vec3 thCol = thicknessPalette(localThick);
      if (meta.matType > 0.5) {
        thCol = mix(vec3(0.24, 0.28, 0.34), vec3(0.16, 0.22, 0.32), band(0.5, 1.5, meta.matType));
      }
      float bedLine = 1.0 - band(0.0, 0.10, abs(fract(bz * 0.45) - 0.5));
      thCol = mix(thCol, vec3(0.98, 0.98, 1.0), bedLine * 0.38 * (meta.matType < 0.5 ? 1.0 : 0.15));
      thCol = mix(thCol, vec3(0.15, 0.95, 0.98), meta.archRim * 0.55 * (meta.matType < 0.5 ? 1.0 : 0.0));
      color = thCol * shade;
    } else if (uDebug == 2) {
      vec3 posSide = vec3(0.92, 0.44, 0.20);
      vec3 negSide = vec3(0.18, 0.62, 0.88);
      vec3 soffitC = vec3(0.98, 0.86, 0.24);
      vec3 floorC  = vec3(0.24, 0.58, 0.50);
      vec3 mesaC   = vec3(0.46, 0.34, 0.72);
      vec3 zone = (meta.sideSign > 0.0) ? posSide : negSide;
      zone *= 0.84 + 0.26 * mod(abs(meta.finId), 2.0);
      zone = mix(zone, soffitC, band(0.45, 0.85, meta.archRim));
      if (meta.matType > 0.5 && meta.matType < 1.5) zone = floorC;
      else if (meta.matType >= 1.5) zone = mesaC;
      float contour = 1.0 - band(0.0, 0.07, abs(fract(p.y * 0.4) - 0.5));
      float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(-0.6, 0.7, 0.4))) * 0.5 + 0.5);
      color = mix(zone * shade, vec3(0.96, 0.98, 1.0), contour * 0.30);
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.07, 0.09, 0.13);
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
