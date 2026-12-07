#version 300 es
// Credits: Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Height-bounded inversion fog integration to terrain/canopy depth, montane fir island
// drainage geomorphology, and independent density vs. crown-coverage diagnostics derived originally.
precision highp float;
precision highp int;

// Temperature-inversion cloud sea flooding montane drainages beneath forested fir islands.
// Height-bounded stratocumulus fog integrates strictly to terrain and canopy depth while dense
// montane fir stands emerge on ridge spurs and vanish down incised drainages.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // seamless 3.0s loop (hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = baseline inversion lid (48m); > 0.5 = rising inversion lid (+5.5m)
uniform int uView;        // 0 = hero overlook, 1 = close mist shoreline & emerging firs, 2 = reverse across drainage
uniform int uCamMode;     // 0 = hero framing, 1 = close shoreline macro (aliases uView == 1 when uView == 0)
uniform int uLightMode;   // 0 = golden dawn cross-light, 1 = strict grayscale (R==G==B), 2 = grazing, 3 = backlit
uniform int uLight;       // 0 = default dawn sun, 1 = high daylight, 2 = grazing
uniform int uDebug;       // 0 = beauty, 1 = independent fog density vs. crown coverage, 2 = placement/landform/proxy IDs
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer terrain traversal, 64-step fog integration, & extended fir proxy LOD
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
float n(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float n3(vec3 p) {
  vec3 i = floor(p);
  vec3 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  float n00 = mix(hash3(i + vec3(0, 0, 0)), hash3(i + vec3(1, 0, 0)), f.x);
  float n10 = mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x);
  float n01 = mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x);
  float n11 = mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x);
  return mix(mix(n00, n10, f.y), mix(n01, n11, f.y), f.z);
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
  return 1.0 - sqrt(v * v + 0.003);
}
// Broad-crested C2 montane massif multifractal (geologically plausible broad ridges, never sawtooth tips)
float mountainCrag(vec2 p) {
  float acc = 0.0;
  float amp = 0.55;
  float w = 1.0;
  vec2 q = p;
  for (int i = 0; i < 4; i++) {
    float s = 2.0 * n(q) - 1.0;
    float v = 1.0 - sqrt(s * s + 0.032);
    v = v * (0.45 + 0.55 * v) * w;
    w = sat(0.45 + v * 1.15);
    acc += v * amp;
    q = R * q * 2.04 + vec2(9.4, -6.2);
    amp *= 0.46;
  }
  return acc;
}

const float FAR = 1080.0;
const float SLOPE = 3.8;
const float HAZE = 880.0;
const float CELL = 5.4;

// Camera presets (EYE/LOOK Y are offsets above terrain height when uEye==uTarget)
const vec3 EYE     = vec3(-30.0, 15.5, -58.0);
const vec3 LOOK    = vec3(16.0, -14.0, 76.0);
const vec3 CLOSE   = vec3(-4.0, 18.0, -14.0);
const vec3 CLOOK   = vec3(32.0, -2.0, 34.0);
const vec3 REVERSE = vec3(56.0, 18.0, 112.0);
const vec3 RLOOK   = vec3(-26.0, -10.0, -36.0);
// Low golden dawn sun skimming across the cloud sea from right-front-east
const vec3 SUN_DEF = vec3(0.76, 0.23, 0.61);

// Broad, connected montane ridge-and-spur islands separated by mist-flooded dendritic drainages,
// framed by sweeping broad-shouldered alpine massifs on BOTH forward (+Z) and reverse (-Z) horizons
// (zero isolated cones, pinched tips, or sawtooth skyline triangles!).
float height(vec2 p) {
  vec2 wp = p + 14.0 * (vec2(fb3(p * 0.014 + vec2(1.7, -2.3)),
                             fb3(p * 0.014 + vec2(-3.1, 4.2))) - 0.5);

  // Deep dendritic valley floor (~16..24m, cleanly below 56.5m inversion sea)
  float valleyBase = 16.0 + 6.0 * fb(p * 0.0085 + vec2(2.3, -1.8));

  // Foreground rocky-and-forested overlook ridge spur (left foreground, crest ~74m)
  vec2 dF = (wp - vec2(-38.0, -56.0)) / vec2(44.0, 42.0);
  float foreSpur = 58.0 * exp(-dot(dF, dF));

  // Deeply incised foreground drainage basin carving cleanly between overlook and right fir ridge
  float foreTrough = -16.0 * exp(-sq((p.x - 10.0) / 26.0) - sq((p.y + 12.0) / 24.0));

  // Connected midground watershed spine linking left and right fir islands via a mist-flooded saddle!
  float spineZ = 104.0 + 26.0 * sin(wp.x * 0.018 - 0.4) + 0.16 * wp.x;
  float spineBridge = 16.0 * exp(-sq((wp.y - spineZ) / 48.0)) * band(-140.0, -40.0, wp.x) * (1.0 - band(130.0, 220.0, wp.x));

  // Foreground-right wooded fir spur branching off the right massif (crest ~74m)
  vec2 dFN = (wp - vec2(52.0, 34.0)) / vec2(44.0, 40.0);
  float foreRightNose = 50.0 * exp(-dot(dFN, dFN)) * (0.78 + 0.28 * ridge(p * 0.022 + vec2(3.1, -1.2)));

  // Midground Left Fir Ridge (broad connected spur rising out of cloud sea, crest ~84m)
  vec2 dL = (wp - vec2(-72.0, 88.0)) / vec2(60.0, 48.0);
  float islandLeft = 56.0 * exp(-dot(dL, dL)) * (0.78 + 0.30 * ridge(p * 0.018 + vec2(1.4, 2.7)));
  float leftNotch = -16.0 * exp(-sq((p.x + 48.0 - 0.25 * (p.y - 76.0)) / 12.0)) *
                    exp(-sq((p.y - 76.0) / 36.0));

  // Midground Right-Center Fir Massif Spur (broad wooded mountain ridge, crest ~88m)
  vec2 dR = (wp - vec2(58.0, 132.0)) / vec2(78.0, 58.0);
  float islandRight = 56.0 * exp(-dot(dR, dR)) * (0.78 + 0.30 * ridge(p * 0.016 - vec2(2.1, 0.8)));
  float rightGully = -18.0 * exp(-sq((p.x - 36.0 + 0.30 * (p.y - 120.0)) / 13.0)) *
                     exp(-sq((p.y - 118.0) / 38.0));

  // Central-far low wooded fir ridge saddle emerging gently through the cloud sea
  vec2 dC = (wp - vec2(-12.0, 195.0)) / vec2(58.0, 40.0);
  float islandCenter = 42.0 * exp(-dot(dC, dC)) * (0.82 + 0.22 * fb3(p * 0.020));

  // Broad, connected distant Cascade/Alpine massif chain along forward (+Z) horizon (z > 275m):
  // Sweeping broad shoulders, intervening wide saddles & glacial U-valleys (zero narrow spikes!)
  vec2 mp = p + 32.0 * (vec2(fb3(p * 0.0038 + vec2(2.1, -1.3)),
                             fb3(p * 0.0038 + vec2(-1.9, 3.4))) - 0.5);
  float farMask = band(265.0, 465.0, mp.y);
  float farBroad = farMask * (
      54.0 +
      44.0 * mountainCrag(mp * vec2(0.0028, 0.0034) + vec2(3.1, -1.4)) +
      22.0 * ridge(mp * vec2(0.0075, 0.0068) + vec2(-2.2, 4.1)) +
      38.0 * exp(-sq((mp.x + 150.0) / 210.0)) * band(310.0, 560.0, mp.y) +
      44.0 * exp(-sq((mp.x - 135.0) / 220.0)) * band(320.0, 590.0, mp.y) -
      18.0 * exp(-sq((mp.x - 10.0) / 88.0)) * band(310.0, 490.0, mp.y));

  // Broad connected alpine range along reverse (-Z) horizon (z < -185m)
  float backMask = band(-185.0, -405.0, mp.y);
  float backRange = backMask * (
      48.0 +
      40.0 * mountainCrag(mp * vec2(0.0032, 0.0038) + vec2(-2.3, 4.1)) +
      20.0 * ridge(mp * vec2(0.0080, 0.0072) + vec2(1.7, -3.2)) +
      36.0 * exp(-sq((mp.x + 115.0) / 195.0)) * band(-245.0, -500.0, mp.y) +
      40.0 * exp(-sq((mp.x - 125.0) / 205.0)) * band(-260.0, -520.0, mp.y));

  // Stratified fractured granite ribs & crags on emergent islands
  float rawH = valleyBase + foreSpur + foreTrough + spineBridge + foreRightNose +
               islandLeft + leftNotch + islandRight + rightGully + islandCenter;
  float cragMask = band(48.0, 74.0, rawH) * (1.0 - farMask) * (1.0 - backMask);
  float ribs = 4.0 * ridge(p * 0.026 + vec2(0.7, -3.1)) +
               cragMask * (2.4 * mountainCrag(p * 0.052 + vec2(-1.4, 2.2)) + 0.85 * fb3(p * 0.16));

  return max(8.0, rawH) + farBroad + backRange + ribs;
}

float terrainSlope(vec2 q) {
  float d = 3.5;
  float hx = height(q + vec2(d, 0.0)) - height(q - vec2(d, 0.0));
  float hz = height(q + vec2(0.0, d)) - height(q - vec2(0.0, d));
  return length(vec2(hx, hz)) / (2.0 * d);
}

// Inversion lid height field (sculpted stratocumulus billow pillows with cyclic harmonic drift).
float inversionLid(vec2 q, float baseLid, float windWave) {
  float s1 = sin(windWave), c1 = cos(windWave);
  vec2 driftA = vec2(4.2 * s1, 2.4 * c1);
  vec2 driftB = vec2(-2.8 * c1, 3.6 * s1);
  float billow1 = fb3((q + driftA) * 0.022 + vec2(1.4, -2.1));
  float billow2 = fb3((q + driftB) * 0.056 + vec2(-3.2, 4.5));
  float puff    = sq(n((q + driftA * 0.6) * 0.092 + vec2(6.1, -1.9)));
  float wave = 5.4 * (billow1 - 0.44) + 2.6 * (billow2 - 0.48) + 1.6 * (puff - 0.35);
  return baseLid + wave;
}

// Height-bounded inversion fog density at world point p.
// Sharp thermal capping inversion top + sculpted stratocumulus pillows + valley drainage pooling.
float fogDensity(vec3 p, float baseLid, float windWave, float terrainH) {
  float lid = inversionLid(p.xz, baseLid, windWave);
  float belowLid = lid - p.y;
  if (belowLid < -2.6) return 0.0;

  float topProfile = band(-2.2, 3.2, belowLid);
  float agl = p.y - terrainH;
  float groundContact = band(-0.6, 1.5, agl);

  float s1 = sin(windWave), c1 = cos(windWave);
  vec3 adv1 = vec3(3.2 * s1, 0.5 * c1, 2.2 * c1);
  vec3 adv2 = vec3(-2.4 * c1, -0.4 * s1, 2.8 * s1);
  float turb1 = n3((p + adv1) * vec3(0.044, 0.11, 0.044) + vec3(2.1, 0.7, -1.4));
  float turb2 = n3((p + adv2) * vec3(0.125, 0.26, 0.125) + vec3(-4.3, 1.9, 3.2));
  float turb3 = n3((p + adv1 * 0.5) * vec3(0.28, 0.45, 0.28) + vec3(7.2, -3.1, 1.8));
  float cloudCell = 0.52 * turb1 + 0.32 * turb2 + 0.16 * turb3;

  float depthMix = band(0.8, 7.5, belowLid);
  float wispyTop = band(0.30, 0.72, cloudCell + 0.36 * depthMix);
  float drainagePool = 1.0 + 0.85 * band(baseLid + 1.5, baseLid - 14.0, terrainH);

  return topProfile * groundContact * wispyTop * drainagePool * 0.105;
}

// Integrate height-bounded inversion fog strictly over [tNear, min(tFar, tStop)].
// Returns rgb = in-scattered light, a = transmittance T = exp(-tau), plus outTau for diagnostics.
vec4 integrateInversionFog(vec3 eye, vec3 v, float tStop, vec3 sun, vec3 sunCol, vec3 skyAmb,
                           float baseLid, float windWave, int lightMode, out float outTau) {
  outTau = 0.0;
  float ceilY = baseLid + 7.5;
  float floorY = 6.0;

  float tNear = 0.5;
  float tFar = min(tStop, FAR);
  if (abs(v.y) > 1e-5) {
    float tA = (ceilY - eye.y) / v.y;
    float tB = (floorY - eye.y) / v.y;
    tNear = max(tNear, min(tA, tB));
    tFar  = min(tFar, max(tA, tB));
  } else {
    if (eye.y > ceilY || eye.y < floorY) return vec4(0.0, 0.0, 0.0, 1.0);
  }
  if (tFar <= tNear) return vec4(0.0, 0.0, 0.0, 1.0);

  // Dual-lobe Henyey-Greenstein phase for glowing silver-gold dawn cloud sea
  float cosT = dot(v, sun);
  float g1 = 0.60;
  float hg1 = (1.0 - g1 * g1) / (4.0 * PI * pow(max(1.0 + g1 * g1 - 2.0 * g1 * cosT, 0.02), 1.5));
  float g2 = -0.22;
  float hg2 = (1.0 - g2 * g2) / (4.0 * PI * pow(max(1.0 + g2 * g2 - 2.0 * g2 * cosT, 0.05), 1.5));
  float phaseHG = mix(hg2, hg1, 0.72) * 2.5 + 0.44;

  int steps = uReference ? 64 : 46;
  float span = tFar - tNear;
  float T = 1.0;
  vec3 lightAcc = vec3(0.0);
  float tauAcc = 0.0;

  // Physically grounded stratocumulus scatter: warm silver-pewter/violet troughs (never neon blue!)
  // transitioning to luminous dawn cream-gold on sunlit cloud pillows.
  vec3 coolTrough = (lightMode == 1) ? vec3(0.38) : vec3(0.46, 0.48, 0.58);
  vec3 warmTop    = (lightMode == 1) ? vec3(0.96) : (lightMode == 3 ? vec3(1.52, 1.02, 0.68) : vec3(1.38, 1.08, 0.82));

  float tCur = tNear;
  for (int i = 0; i < 64; i++) {
    if (i >= steps || tCur >= tFar || T < 0.015) break;
    float u0 = float(i) / float(steps);
    float u1 = float(i + 1) / float(steps);
    float w0 = mix(u0, u0 * u0, 0.40);
    float w1 = mix(u1, u1 * u1, 0.40);
    float dt = (w1 - w0) * span;
    float tm = tNear + 0.5 * (w0 + w1) * span;
    tCur = tNear + w1 * span;

    vec3 p = eye + v * tm;
    float h = height(p.xz);
    float d = fogDensity(p, baseLid, windWave, h);
    if (d > 1e-4) {
      float stepTau = d * dt;
      tauAcc += stepTau;

      // Two-tap directional sunlight self-shadowing across stratocumulus pillows
      float dSun1 = fogDensity(p + sun * 7.5, baseLid, windWave, h);
      float dSun2 = fogDensity(p + sun * 18.0, baseLid, windWave, h);
      float cloudBeer = exp(-(dSun1 * 15.0 + dSun2 * 10.0));

      // Smooth soft-penumbra mountain-island shadow cast gently across the cloud sea
      float islandShadow = 1.0;
      for (int sIdx = 1; sIdx <= 4; sIdx++) {
        float sd = float(sIdx) * 20.0;
        vec3 pM = p + sun * sd;
        float clearH = pM.y - height(pM.xz);
        islandShadow = min(islandShadow, sat(0.5 + clearH / (8.5 + sd * 0.25)));
      }
      islandShadow = mix(0.48, 1.0, islandShadow);

      float lidFrac = sat(1.0 - (baseLid + 4.5 - p.y) / 11.5);
      float powder = 1.0 - exp(-stepTau * 4.8);
      float sunVis = cloudBeer * islandShadow * (0.34 + 0.66 * lidFrac);

      // Subtle warm sky-scattered ambient fills cloud valleys realistically (eliminates baby-blue tint)
      vec3 ambFill = coolTrough * mix(skyAmb * 1.9, vec3(0.42, 0.40, 0.44), lightMode == 1 ? 1.0 : 0.45);
      vec3 scatter = mix(ambFill,
                         warmTop * sunCol * (0.32 + 0.56 * phaseHG),
                         sat(sunVis * (0.52 + 0.48 * powder)));
      float stepT = exp(-stepTau);
      lightAcc += T * scatter * (1.0 - stepT);
      T *= stepT;
    }
  }
  outTau = tauAcc;
  return vec4(lightAcc, T);
}

// Montane forest island ground materials: fractured dark basalt/granite ledges, mossy needle duff,
// shoreline condensation darkening, and alpine snow dusting on far horizon peaks.
vec3 terrainMaterial(vec3 p, vec3 N, float px, float baseLid) {
  vec2 q = p.xz;
  float y = p.y;
  float macro = fb(q * 0.050 + vec2(2.1, -1.7));
  float fine  = fb(q * 0.42 + vec2(-4.2, 3.1));
  float rck   = ridge(q * 0.24 + vec2(1.1, 2.8));

  vec3 rockDark  = vec3(0.065, 0.072, 0.088);
  vec3 rockLight = vec3(0.25, 0.245, 0.232);
  float strata   = 0.5 + 0.5 * sin(y * 0.45 + 2.8 * fb3(q * 0.08));
  float crevice  = band(0.64, 0.88, ridge(q * 0.36 + vec2(2.3, -1.9)));
  vec3 rock = mix(rockDark, rockLight, 0.20 + 0.46 * fine + 0.22 * rck + 0.16 * strata);
  rock *= mix(1.0, 0.54, crevice);

  // Rich damp montane moss, bracken fern & deep evergreen needle duff
  vec3 moss = mix(vec3(0.028, 0.078, 0.036), vec3(0.105, 0.148, 0.052), fine);
  vec3 duff = mix(vec3(0.078, 0.058, 0.036), vec3(0.15, 0.108, 0.056), macro);
  vec3 floorCol = mix(duff, moss, band(0.28, 0.70, macro));

  // Mist-soaked shoreline condensation darkening right near the inversion interface
  float mistWet = exp(-sq((y - baseLid) / 9.5));
  floorCol *= mix(1.0, 0.62, mistWet);

  // Exposed rocky outcrops on steep island cliffs + slope-dependent scree aprons below upper cliffs
  float screeZone = band(68.0, 96.0, y) * (1.0 - band(118.0, 145.0, y)) *
                    band(0.66, 0.80, N.y) * (1.0 - band(0.88, 0.96, N.y));
  vec3 screeCol = mix(vec3(0.18, 0.175, 0.165), vec3(0.32, 0.305, 0.285), fine);
  rock = mix(rock, screeCol, screeZone * 0.72);
  float vegMask = band(0.46, 0.78, N.y) * (1.0 - band(90.0, 118.0, y)) * (1.0 - 0.50 * band(0.62, 0.86, rck));
  vec3 col = mix(rock, floorCol, vegMask * 0.88);

  float farSnow = band(108.0, 144.0, y) * band(0.56, 0.84, N.y + 0.16 * (macro - 0.5));
  col = mix(col, vec3(0.84, 0.88, 0.94), farSnow * 0.88);
  return col;
}

vec3 sky(vec3 v, vec3 sun, int lightMode, float phase) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.052, 0.145, 0.36);
  vec3 horizon = vec3(0.84, 0.72, 0.60);
  vec3 sunGlow = vec3(0.98, 0.52, 0.20);

  if (lightMode == 1) {
    zenith = vec3(0.14);
    horizon = vec3(0.76);
    sunGlow = vec3(0.28);
  } else if (lightMode == 2) {
    zenith = vec3(0.042, 0.11, 0.28);
    horizon = vec3(0.84, 0.58, 0.42);
    sunGlow = vec3(1.12, 0.48, 0.16);
  } else if (lightMode == 3) {
    zenith = vec3(0.052, 0.13, 0.32);
    horizon = vec3(0.88, 0.66, 0.46);
    sunGlow = vec3(1.22, 0.58, 0.22);
  }

  vec3 c = mix(horizon, zenith, pow(sat(y), 0.44));
  c += sunGlow * pow(s, 4.5) * (1.0 - 0.55 * sat(y));

  float wAng = TAU * phase;
  vec2 q = v.xz / (y + 0.085) + vec2(0.12 * sin(wAng), 0.08 * cos(wAng));
  vec2 qw = R * q * vec2(0.65, 1.35) + vec2(32.0, 9.0);
  float cl = 0.62 * fb(qw * 0.68) + 0.26 * fb(qw * 2.2 + vec2(4.1, -2.2)) + 0.12 * n(qw * 7.2);
  float vapor = band(0.52, 0.78, cl) * band(0.02, 0.22, y);
  vec3 cCol = (lightMode == 1) ? vec3(0.82) : mix(vec3(0.54, 0.52, 0.64), vec3(1.34, 0.96, 0.68), sat(0.4 + 0.6 * pow(s, 2.0)));
  c = mix(c, cCol, vapor * 0.64);

  vec3 discCol = (lightMode == 1) ? vec3(1.6) : vec3(2.8, 2.0, 1.3);
  c += sunGlow * 0.72 * pow(s, 24.0) + discCol * band(0.9994, 0.99992, s);
  return c;
}

// Dense montane fir bough spray proxy with explicit fractional crown-coverage accumulation.
void firBough(vec3 o, vec3 v, vec3 center, vec3 radii, vec2 leanXZ, vec3 needleBase,
              float seed, float baseH,
              inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
              inout float occl, inout float hitRootH, inout float crownCov) {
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

  float chordFrac = sat((min(farT, mid + halfSpan) - nearT) / max(2.0 * halfSpan, 0.05));
  float at = nearT;
  vec3 radial = b + at * a;
  vec3 pos = o + at * v;
  float foliage = 0.0;
  bool found = false;
  float stride = max(0.030, (mid + halfSpan - nearT) / 10.0);

  for (int j = 0; j < 11; j++) {
    if (at >= farT) break;
    radial = b + at * a;
    pos = o + v * at;
    vec2 fCoord = pos.xz * 1.45 + pos.y * vec2(0.44, -0.68);
    float clump = 0.58 * n(fCoord * 2.0 + seed * 12.1) +
                  0.42 * n((pos.xy + pos.z * 0.42) * 5.0 + seed * 3.3);
    float micro = (1.0 - band(45.0, 135.0, at)) * (n(fCoord * 11.5) - 0.5);
    float rH = length(radial.xz);
    float az = atan(radial.z, radial.x);
    float fan = 0.5 + 0.5 * cos(az * 7.0 + seed * 6.28 + 1.7 * radial.y);
    float droop = radial.y + 0.28 * rH * rH - 0.06;
    float fill = 1.0 - rH * rH - 1.60 * droop * droop - 0.38 * (1.0 - fan) * rH;
    if (fill > 0.24 + (clump - 0.44) * 1.38 + micro * 0.46) {
      found = true;
      foliage = clump + 0.46 * micro;
      break;
    }
    at += stride;
  }

  crownCov = sat(crownCov + (found ? 0.90 : 0.24 * chordFrac));
  if (!found) return;

  vec3 g = radial * invR;
  g.y -= dot(leanXZ, g.xz);
  vec3 gN = normalize(g + vec3(1e-6));
  vec2 nf = pos.xz + pos.y * vec2(0.47, -0.71);
  norm = normalize(gN + 1.9 * vec3(n(nf * 5.2 + 7.0) - 0.5,
                                   n(pos.xy * 5.4 + 2.0) - 0.45,
                                   n(nf * 4.8 + 17.0) - 0.5));
  float outer = sat(0.55 * length(radial) + 0.45 * (radial.y * 0.5 + 0.5));
  pigment = needleBase * (0.48 + 0.90 * sat(foliage) + 0.22 * n(pos.xy * 10.5 + pos.z * 2.1));
  occl = sat(0.28 + 0.72 * outer);
  matId = 2;
  hitRootH = baseH;
  t = at;
}

void firTrunk(vec3 o, vec3 v, vec3 foot, vec3 tip, float r0, float r1, vec3 barkCol, float baseH,
              inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
              inout float occl, inout float hitRootH, inout float crownCov) {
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
  vec2 rings = vec2(ang * 16.0, pos.y * 0.45);
  float furrow = band(0.36, 0.66, 0.62 * n(rings) + 0.38 * n(rings * 2.8));
  vec3 tang = normalize(cross(axis, az) + vec3(1e-6));
  norm = normalize(az - k * axis + tang * (n(rings + vec2(0.08, 0.0)) - n(rings - vec2(0.08, 0.0))) * 3.6);
  pigment = barkCol * (0.36 + 0.76 * furrow + 0.18 * n(pos.xy * 4.0 + pos.z));
  occl = 0.52 + 0.48 * furrow;
  matId = 1;
  hitRootH = baseH;
  crownCov = sat(crownCov + 0.95);
  t = at;
}

struct FirSpec {
  vec2 root;
  float baseH;
  float height;
  float width;
  float seed;
  bool valid;
};

FirSpec evalFirCell(vec2 id) {
  FirSpec s;
  s.valid = false;
  vec2 rnd = hash2(id + vec2(23.1, 59.7));
  float seed = hash(id + vec2(81.3, 14.9));
  vec2 root = (id + 0.14 + 0.72 * rnd) * CELL;

  // Keep camera overlooks open without blocking foreground sightlines
  float camClear = band(12.0, 18.0, length(root - EYE.xz)) *
                   band(7.5, 12.5, length(root - CLOSE.xz)) *
                   band(10.0, 16.0, length(root - REVERSE.xz));
  if (camClear < 0.15) return s;

  // Open sightline corridor from hero overlook directly down into the mist-flooded drainage
  if (root.y > -48.0 && root.y < -18.0 && root.x > -28.0 && root.x < 4.0) return s;

  float h0 = height(root);
  // Dense montane fir belt spanning WELL BELOW and ABOVE INV_TOP (32..100m) across every drainage!
  if (h0 < 32.0 || h0 > 100.0) return s;

  float sl = terrainSlope(root);
  if (sl > 1.85) return s;

  float stand = fb3(root * 0.026 + vec2(4.2, -1.9));
  float prob = (0.78 + 0.20 * band(0.20, 0.66, stand)) *
               band(32.0, 40.0, h0) * (1.0 - band(90.0, 100.0, h0)) *
               (1.0 - band(1.35, 1.85, sl)) * camClear;
  if (hash(id + vec2(47.3, 93.1)) >= prob) return s;

  // Lush tall montane alpine firs: 11..21m tall with full conical tiered crowns
  float h = (10.5 + 10.5 * sq(seed)) * (0.80 + 0.26 * band(34.0, 68.0, h0));
  float w = (2.35 + 1.45 * seed) * (0.86 + 0.22 * stand);

  s.root = root;
  s.baseH = h0;
  s.height = h;
  s.width = w;
  s.seed = seed;
  s.valid = true;
  return s;
}

void visitFirCell(vec3 o, vec3 v, vec2 id, float windWave, float maxDist,
                  inout float t, inout vec3 norm, inout vec3 pigment, inout int matId,
                  inout float occl, inout float hitRootH, inout float crownCov) {
  vec2 cellC = (id + 0.5) * CELL;
  vec2 relC = cellC - o.xz;
  float vv = dot(v.xz, v.xz);
  float invVV = 1.0 / max(vv, 1e-6);
  float projC = dot(relC, v.xz) * invVV;
  float boundR = CELL * 1.02;
  vec2 perpC = relC - projC * v.xz;
  float ds = boundR * boundR - dot(perpC, perpC);
  if (ds < 0.0) return;

  float halfT = sqrt(ds * invVV);
  float startT = max(0.0, projC - halfT);
  float endT = min(t, projC + halfT);
  if (startT > endT || startT > maxDist) return;

  FirSpec s = evalFirCell(id);
  if (!s.valid) return;

  float lowY = o.y + v.y * startT;
  float highY = o.y + v.y * endT;
  if (min(lowY, highY) > s.baseH + s.height * 1.14 + 0.7 || max(lowY, highY) < s.baseH - 0.8) return;

  vec3 origin = vec3(s.root.x, s.baseH, s.root.y);
  float sway = (0.14 + 0.16 * s.seed) * sin(windWave + s.root.x * 0.08 + s.root.y * 0.06);
  vec3 tip = origin + vec3((s.seed - 0.5) * 0.35 + sway, s.height, (hash(id + 5.0) - 0.5) * 0.35 + sway * 0.5);

  vec3 barkCol = vec3(0.095, 0.068, 0.052);
  vec3 needleCol = mix(vec3(0.015, 0.054, 0.044), vec3(0.036, 0.084, 0.054), s.seed);

  firTrunk(o, v, origin - vec3(0.0, 0.55, 0.0), tip, 0.12 + 0.14 * s.seed, 0.020,
           barkCol, s.baseH, t, norm, pigment, matId, occl, hitRootH, crownCov);

  // Cohesive conical spire crown apex tuft so emerging fir tips NEVER read as bare sticks with beads!
  float farScale = 1.0 + 0.42 * band(65.0, 185.0, startT);
  vec3 apexPos = tip - vec3(0.0, 0.55 + 0.35 * s.seed, 0.0);
  vec3 apexRad = vec3(0.52 + 0.24 * s.seed, 1.35 + 0.55 * s.seed, 0.52 + 0.24 * s.seed) * farScale;
  firBough(o, v, apexPos, apexRad, vec2(0.0), needleCol * 1.12, s.seed + 0.93,
           s.baseH, t, norm, pigment, matId, occl, hitRootH, crownCov);

  // Keep LOD aligned between normal and uReference so referenceDelta remains tightly bounded
  int boughs = (startT < 82.0) ? 18 : (startT < 160.0 ? 13 : 9);

  for (int j = 0; j < 18; j++) {
    if (j >= boughs) break;
    float u = (float(j) + 0.25) / float(boughs);
    float ang = float(j) * 2.39996 + s.seed * TAU;
    vec2 side = vec2(cos(ang), sin(ang));
    vec2 perp = vec2(-side.y, side.x);
    float bLen = s.width * (1.0 - 0.74 * u) * (0.80 + 0.30 * hash(id + vec2(float(j), 2.3)));
    float by = 0.07 + 0.88 * u;
    vec3 joint = mix(origin, tip, by);
    vec3 endP = joint + vec3(side.x * bLen, -bLen * (0.26 + 0.14 * s.seed), side.y * bLen);

    if (startT < 58.0) {
      firTrunk(o, v, joint, endP, 0.038 * (1.0 - 0.55 * u), 0.010, barkCol, s.baseH,
               t, norm, pigment, matId, occl, hitRootH, crownCov);
    }

    int sprays = (startT < 88.0) ? 3 : 2;
    for (int k = 0; k < 3; k++) {
      if (k >= sprays) break;
      float fk = 0.26 + 0.35 * float(k);
      vec3 spPos = mix(joint, endP, fk);
      spPos.xz += perp * 0.15 * bLen * sin(float(k) * 4.1 + ang);
      vec3 spRad = vec3(0.48 * bLen + 0.24, 0.30 * bLen + 0.20, 0.46 * bLen + 0.23) * farScale;
      firBough(o, v, spPos, spRad, side * 0.22, needleCol, s.seed + u + float(k) * 0.31,
               s.baseH, t, norm, pigment, matId, occl, hitRootH, crownCov);
    }
  }
}

bool traceFirs(vec3 o, vec3 v, float limit, float windWave, float maxDist,
               out float t, out vec3 norm, out vec3 pigment, out int matId,
               out float occl, out float hitRootH, out float crownCov) {
  t = limit;
  norm = vec3(0.0, 1.0, 0.0);
  pigment = vec3(0.0);
  matId = 1;
  occl = 1.0;
  hitRootH = 0.0;
  crownCov = 0.0;

  vec2 dir = vec2(v.x < 0.0 ? -1.0 : 1.0, v.z < 0.0 ? -1.0 : 1.0) * max(abs(v.xz), vec2(1e-5));
  vec2 id = floor(o.xz / CELL);
  vec2 sg = sign(dir);
  vec2 next = ((id + step(vec2(0.0), sg)) * CELL - o.xz) / dir;
  vec2 delta = CELL / abs(dir);

  for (int j = -1; j <= 1; j++) {
    for (int k = -1; k <= 1; k++) {
      visitFirCell(o, v, id + vec2(float(k), float(j)), windWave, maxDist,
                   t, norm, pigment, matId, occl, hitRootH, crownCov);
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
        visitFirCell(o, v, id + vec2(sg.x, float(k)), windWave, maxDist,
                     t, norm, pigment, matId, occl, hitRootH, crownCov);
      }
    } else {
      id.y += sg.y;
      next.y += delta.y;
      for (int k = -1; k <= 1; k++) {
        visitFirCell(o, v, id + vec2(float(k), sg.y), windWave, maxDist,
                     t, norm, pigment, matId, occl, hitRootH, crownCov);
      }
    }
  }
  return t < limit;
}

// Continuous distant fir canopy coverage field on ridge islands beyond DDA proxy range (> 210m)
float distantCanopyCoverage(vec2 q, float h, vec3 N) {
  float belt = band(27.0, 36.0, h) * (1.0 - band(84.0, 98.0, h));
  float slopeOk = band(0.46, 0.78, N.y);
  float stand = 0.62 + 0.38 * band(0.20, 0.70, fb3(q * 0.026 + vec2(4.2, -1.9)));
  float crowns = band(0.20, 0.76, fb3(q * 0.28 + vec2(1.7, -3.4)));
  return sat(belt * slopeOk * stand * (0.62 + 0.38 * crowns));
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

void main() {
  float phase = fract(uTime / 3.0);
  float windWave = TAU * phase;
  float baseLid = 56.5 + 5.5 * sat(uOpen);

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
    // Keep macro close-up cleanly perched above the mist shoreline looking over emerging crowns
    if (effView == 1) {
      eye.y = max(eye.y, baseLid + 11.5);
      look.y = baseLid + 3.5;
    } else {
      look.y += height(look.xz);
    }
  }

  vec3 f = normalize(look - eye);
  vec3 worldUp = abs(f.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
  vec3 right = normalize(cross(worldUp, f));
  vec3 up = cross(f, right);
  eye += uSlide * right;
  if (!customCam) {
    eye.y = max(eye.y, height(eye.xz) + 1.8);
  }

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(uResolution.y, 1.0);
  vec3 v = normalize(f + 0.54 * (uv.x * right + uv.y * up));

  int effLightMode = uLightMode;
  vec3 sun = SUN_DEF;
  if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sun = vec3(0.92, 0.14, -0.36);
  } else if (effLightMode == 3) {
    sun = vec3(0.24, 0.18, 0.95);
  } else if (effLightMode == 0 && uLight == 1) {
    sun = vec3(0.32, 0.85, 0.42);
  }
  sun = normalize(sun);

  vec3 sunCol    = vec3(2.35, 1.62, 1.04);
  vec3 skyAmb    = vec3(0.22, 0.34, 0.56);
  vec3 bounceCol = vec3(0.26, 0.24, 0.22);
  if (effLightMode == 1) {
    sunCol = vec3(1.85);
    skyAmb = vec3(0.34);
    bounceCol = vec3(0.18);
  } else if (effLightMode == 2 || (effLightMode == 0 && uLight == 2)) {
    sunCol = vec3(2.55, 1.44, 0.78);
    skyAmb = vec3(0.19, 0.28, 0.48);
    bounceCol = vec3(0.24, 0.19, 0.16);
  } else if (effLightMode == 3) {
    sunCol = vec3(2.65, 1.56, 0.84);
    skyAmb = vec3(0.24, 0.33, 0.52);
    bounceCol = vec3(0.28, 0.22, 0.18);
  } else if (uLight == 1) {
    sunCol = vec3(1.75, 1.72, 1.64);
    skyAmb = vec3(0.30, 0.42, 0.62);
  }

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
    float minS = (uReference ? 0.55 : 1.0) * max(0.022, t * (i < 170 ? 0.0022 : 0.0058));
    float safeS = gap / (0.20 + max(0.0, -v.y) + slopeK * length(v.xz));
    t += max(minS, min(safeS, FAR * 0.016));
  }

  vec3 color = sky(v, sun, effLightMode, phase);
  float solidT = FAR;
  vec3 terrainP = vec3(0.0);
  vec3 terrainN = vec3(0.0, 1.0, 0.0);
  float distCov = 0.0;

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
    float e = max(0.018, footprint * 0.74);
    float hx = height(q + vec2(e, 0.0)) - height(q - vec2(e, 0.0));
    float hz = height(q + vec2(0.0, e)) - height(q - vec2(0.0, e));
    vec3 normal = normalize(vec3(-hx, 2.0 * e, -hz));
    terrainN = normal;

    vec3 albedo = terrainMaterial(p, normal, footprint, baseLid);

    // Distant montane fir canopy cover on far islands beyond DDA cutoff (> 225m)
    float dCov = distantCanopyCoverage(q, ground, normal);
    float farBlend = band(185.0, 255.0, t);
    distCov = dCov * farBlend;
    vec3 farFirCol = mix(vec3(0.015, 0.050, 0.042), vec3(0.042, 0.082, 0.054), fb3(q * 0.16));
    albedo = mix(albedo, farFirCol, distCov * 0.90);

    // Crisp multi-scale rock/moss micro-bump
    float fade1 = 1.0 - band(0.06, 0.55, footprint / 0.30);
    float fade2 = 1.0 - band(0.03, 0.28, footprint / 0.09);
    vec2 b1 = q * 3.4;
    vec2 b2 = R * q * 13.0;
    vec3 microN1 = vec3(fb3(b1 + vec2(0.14, 0.0)) - fb3(b1 - vec2(0.14, 0.0)), 0.0,
                        fb3(b1 + vec2(0.0, 0.14)) - fb3(b1 - vec2(0.0, 0.14)));
    vec3 microN2 = vec3(n(b2 + vec2(0.18, 0.0)) - n(b2 - vec2(0.18, 0.0)), 0.0,
                        n(b2 + vec2(0.0, 0.18)) - n(b2 - vec2(0.0, 0.18)));
    normal = normalize(normal + fade1 * 0.48 * microN1 + fade2 * 0.36 * microN2);
    albedo *= 0.82 + 0.32 * mix(0.5, fb3(q * 2.4), fade1) + 0.12 * (n(q * 18.0) - 0.5) * fade2;

    float vis = 1.0;
    float reach = 0.24;
    for (int i = 0; i < 44; i++) {
      vec3 a = p + sun * reach;
      float g = a.y - height(a.xz);
      vis = min(vis, sat(0.5 + g / (0.05 + reach * 0.055)));
      if (vis < 0.005 || reach > 340.0) break;
      reach += clamp(g * 0.56, reach * 0.10 + 0.06, reach * 0.26 + 0.55);
    }

    if (vis > 0.05 && t < 185.0 && ground > baseLid - 6.0) {
      float st, socc, srh, scov;
      vec3 sn, sc;
      int smat;
      if (traceFirs(p + normal * max(0.10, e * 0.7), sun, 42.0, windWave, 44.0,
                    st, sn, sc, smat, socc, srh, scov)) {
        vis *= 0.22;
      }
    }

    float nd = max(dot(normal, sun), 0.0);
    float seaBounce = exp(-max(0.0, ground - baseLid) * 0.045) * (0.45 - 0.35 * normal.y);
    vec3 seaBounceCol = (effLightMode == 1) ? vec3(0.24) : vec3(0.32, 0.28, 0.26);
    vec3 illum = skyAmb * (0.48 + 0.52 * normal.y) +
                 bounceCol * (0.52 - 0.48 * normal.y) * (0.55 + 0.45 * vis) +
                 seaBounceCol * seaBounce +
                 sunCol * nd * vis;
    color = albedo * illum;

    // Elevation-attenuated atmospheric depth above inversion sea: preserves crisp sunlit distant peak forms!
    float altAtten = exp(-max(0.0, ground - baseLid) * 0.012);
    float haze = (1.0 - exp(-t / (HAZE * 1.15))) * (0.34 + 0.66 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.58) : vec3(0.56, 0.60, 0.70),
                      sky(vec3(v.x, 0.03, v.z), sun, effLightMode, phase) * 0.86, 0.50);
    color = mix(color, fogCol, haze);
  }

  // Trace deterministic 3D DDA montane fir proxies in front of terrain hit
  float firMaxDist = uReference ? 295.0 : 240.0;
  float firT, firOccl = 1.0, firRootH = 0.0, nearCrownCov = 0.0;
  vec3 firN, firC;
  int firMat = 1;
  bool firHit = traceFirs(eye, v, solidT, windWave, firMaxDist,
                          firT, firN, firC, firMat, firOccl, firRootH, nearCrownCov);

  vec3 hitPos = terrainP;
  if (firHit) {
    solidT = firT;
    vec3 pos = eye + v * firT;
    hitPos = pos;
    float nd = dot(firN, sun);
    float diff = max(0.0, nd);
    float wrapDiff = sat((nd + 0.30) / 1.30);

    float shadow = 1.0;
    for (int j = 1; j <= 6; j++) {
      float reach = float(j * j) * 1.25;
      vec3 a = pos + sun * reach;
      if (a.y < height(a.xz)) {
        shadow = 0.18;
        break;
      }
    }
    if (shadow > 0.25 && firT < 155.0) {
      float st, socc, srh, scov;
      vec3 sn, sc;
      int smat;
      if (traceFirs(pos + firN * 0.08 + sun * 0.14, sun, 24.0, windWave, 26.0,
                    st, sn, sc, smat, socc, srh, scov)) {
        shadow *= 0.36;
      }
    }

    float backScatter = pow(max(dot(v, sun), 0.0), 4.0) * (firMat == 2 ? 0.60 : 0.08);
    float seaBounce = exp(-max(0.0, pos.y - baseLid) * 0.065);
    vec3 seaTint = (effLightMode == 1) ? vec3(0.22) : vec3(0.32, 0.27, 0.24);
    vec3 amb = skyAmb * (0.54 + 0.46 * firN.y) * firOccl +
               bounceCol * (0.50 - 0.50 * firN.y) * 0.68 +
               seaTint * seaBounce * 0.55;
    float dTerm = (firMat == 2) ? wrapDiff : diff;
    color = firC * (amb + shadow * sunCol * (0.10 + 0.90 * dTerm + backScatter) * firOccl);

    float altAtten = exp(-max(0.0, pos.y - baseLid) * 0.012);
    float haze = (1.0 - exp(-firT / (HAZE * 1.15))) * (0.34 + 0.66 * altAtten);
    vec3 fogCol = mix(effLightMode == 1 ? vec3(0.58) : vec3(0.56, 0.60, 0.70),
                      sky(vec3(v.x, 0.03, v.z), sun, effLightMode, phase) * 0.86, 0.50);
    color = mix(color, fogCol, haze);
  }

  // Integrate height-bounded inversion cloud sea strictly up to solidT = min(terrainT, firT)
  float fogTau = 0.0;
  vec4 invFog = integrateInversionFog(eye, v, solidT, sun, sunCol, skyAmb,
                                      baseLid, windWave, effLightMode, fogTau);
  float fogOpacity = 1.0 - invFog.a;
  color = color * invFog.a + invFog.rgb;

  float totalCrownCov = sat(max(nearCrownCov, distCov));

  // --- DIAGNOSTIC MODES ---
  if (uDebug == 1) {
    // Mechanism-specific: INDEPENDENT Fog Optical Density vs. Fir Crown Coverage Diagnostic.
    vec3 bg = vec3(0.05, 0.07, 0.11);
    vec3 fogDiag = mix(bg, vec3(0.06, 0.74, 0.96), pow(sat(fogOpacity), 0.78));
    float isoTau = 0.0;
    isoTau = max(isoTau, 1.0 - band(0.04, 0.11, abs(fogTau - 0.5)));
    isoTau = max(isoTau, 1.0 - band(0.06, 0.16, abs(fogTau - 1.5)));
    isoTau = max(isoTau, 1.0 - band(0.10, 0.24, abs(fogTau - 3.0)));
    fogDiag = mix(fogDiag, vec3(0.95, 0.98, 1.0), isoTau * 0.72 * band(0.05, 0.25, fogOpacity));

    float surfY = firHit ? hitPos.y : (hit ? terrainP.y : 999.0);
    bool submerged = (surfY <= baseLid + 0.5);
    vec3 crownCol = submerged ? vec3(0.22, 0.95, 0.42) : vec3(0.98, 0.48, 0.12);
    if (hit && !firHit) {
      float rel = 0.12 + 0.18 * sat(terrainN.y);
      fogDiag = max(fogDiag, vec3(rel, rel * 0.96, rel * 1.05));
    }
    color = mix(fogDiag, mix(fogDiag * 0.45 + crownCol * 0.75, crownCol, submerged ? 0.58 : 0.88),
                totalCrownCov * (submerged ? 0.85 : 0.94));

    if (hit || firHit) {
      float lidLine = 1.0 - band(0.30, 0.85, abs(surfY - baseLid));
      color = mix(color, vec3(1.0, 0.90, 0.18), lidLine * 0.92);
    }
  } else if (uDebug == 2) {
    // Representation, placement & landform diagnostic:
    if (firHit) {
      vec3 idCol = (firMat == 1) ? vec3(0.76, 0.42, 0.18)
                                 : (hitPos.y > baseLid ? vec3(0.18, 0.86, 0.34) : vec3(0.14, 0.82, 0.78));
      color = idCol * (0.45 + 0.55 * sat(firN.y * 0.5 + 0.5));
    } else if (hit) {
      vec2 cellUV = fract(terrainP.xz / CELL);
      float gridEdge = 1.0 - band(0.025, 0.06, min(min(cellUV.x, 1.0 - cellUV.x),
                                                   min(cellUV.y, 1.0 - cellUV.y)));
      vec2 cid = floor(terrainP.xz / CELL);
      FirSpec fs = evalFirCell(cid);
      float rootRing = 0.0;
      if (fs.valid) {
        float rd = length(terrainP.xz - fs.root);
        rootRing = 1.0 - band(0.24, 0.44, abs(rd - 0.72));
      }
      vec3 landBand = (terrainP.y < baseLid) ? vec3(0.14, 0.34, 0.72) : vec3(0.42, 0.52, 0.36);
      if (distCov > 0.25) landBand = mix(landBand, vec3(0.74, 0.28, 0.76), distCov);
      float stepLoad = float(steps) / float(maxTerrainSteps);
      color = landBand * (0.50 + 0.50 * sat(terrainN.y)) + vec3(stepLoad * 0.35, 0.0, 0.0);
      color = mix(color, vec3(0.95), gridEdge * 0.42 * (1.0 - band(100.0, 235.0, solidT)));
      color = mix(color, vec3(1.0, 0.24, 0.10), rootRing * 0.90);
      float lidLine = 1.0 - band(0.30, 0.80, abs(terrainP.y - baseLid));
      color = mix(color, vec3(1.0, 0.92, 0.22), lidLine * 0.85);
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
