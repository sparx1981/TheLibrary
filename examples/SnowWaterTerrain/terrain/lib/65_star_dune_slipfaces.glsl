#version 300 es
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Polynomial smooth minimum/maximum adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Vegetation-free star dune formed by three intersecting wind regimes:
// three nonidentical sinuous radiating arms meeting at a towering pyramidal
// crest junction, avalanche-groomed lee slipfaces at ~33 deg angle of repose,
// and locally oriented bifurcating aeolian ripples on windward slopes and aprons.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero at t = 1.2)
uniform float uOpen;      // 0.0 = default; > 0.5 = elevation contour & slipface brink overlay
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up along crest brink & ripples
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default sun, 1 = High daylight, 2 = Low grazing sun
uniform int uDebug;       // 0 = Beauty, 1 = Repose/slipface & ripple orientation, 2 = Arm/landform & contours
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & extended near ripple geometry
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

const mat2 ROT = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float v0 = vnoise(p);
  float v1 = vnoise(ROT * p * 2.04 + vec2(11.4, -5.2));
  float v2 = vnoise(p * 4.11 - vec2(6.3, 9.7));
  return 0.56 * v0 + 0.29 * v1 + 0.15 * v2;
}

// Smooth maximum (Inigo Quilez polynomial smin negated, MIT)
float smax(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return max(a, b) + 0.25 * h * h * k;
}

// Smooth positive ramp ~max(0, x) with corner radius eps
float posSmooth(float x, float eps) {
  return 0.5 * (sqrt(x * x + eps * eps) + x);
}

// World scale constants
const float FAR    = 2400.0;
const float SLOPE  = 1.65;
const float HAZE   = 1550.0;
const float PEAK_H = 58.0;

// Star dune central pyramidal crest junction
const vec2 SUMMIT = vec2(0.0, 10.0);

// Three constant intersecting seasonal wind regime unit vectors (plus interdune trade wind)
// Evaluated in constant-direction local frames and blended by arm weights to avoid phase-stretch whorls.
const vec2 W_ARM0 = vec2( 0.72, -0.694); // NW wind climbing Arm 0 stoss toward its SE lee slipface
const vec2 W_ARM1 = vec2(-0.34, -0.940); // NNE wind climbing Arm 1 stoss toward its SSW lee slipface
const vec2 W_ARM2 = vec2( 0.94,  0.341); // WSW wind climbing Arm 2 stoss toward its ENE lee slipface
const vec2 W_ERG  = vec2( 0.85, -0.527); // Interdune corridor background trade wind

// Evaluate one nonidentical sinuous radiating dune arm.
// Returns vec4(height, signedLeeCoord, brinkProximity, alongArmNorm).
// signedLeeCoord > 0 on the steep lee slipface at angle of repose (~33 deg).
vec4 evalArm(vec2 p, float angle, float armLen, float sinAmp, float sinFreq,
             float hookAmp, float leeSign, float reposeSlope, float stossSlope,
             float crownExp, float saddleAmp) {
  vec2 d = p - SUMMIT;
  float ca = cos(angle), sa = sin(angle);
  float u =  ca * d.x + sa * d.y;
  float v = -sa * d.x + ca * d.y;

  float uPos = posSmooth(u, 1.0);
  float uNorm = sat(uPos / armLen);

  // Sweeping sinuous S/C arm spine curvature anchored cleanly at SUMMIT (u = 0)
  float spineCurve = sinAmp * sin(uPos * sinFreq) * smoothstep(0.0, 20.0, uPos)
                   + hookAmp * uNorm * uNorm * armLen * 0.22;
  float vs = v - spineCurve;

  // Concave-upward horn profile peaking sharply at the pyramidal crest junction
  float taper = pow(max(1.0 - uNorm, 0.0), crownExp);
  float hornBoost = 10.5 * exp(-uPos * 0.036) * (1.0 - uNorm);
  float saddle = saddleAmp * sin(uPos * 0.050 + 0.4) * smoothstep(10.0, 38.0, uPos) * (1.0 - uNorm);
  float crestH = (PEAK_H - 10.5) * taper + hornBoost + saddle;

  // Behind the summit (u < 0), drop cleanly at repose so all 3 arms converge to a single sharp apex
  float backDrop = reposeSlope * posSmooth(-u, 1.4);

  // Asymmetric cross-section: razor knife-edge brink (eps = 0.09 m) separating steep planar
  // ~33.4 deg repose lee slipface from a broad, gentle (~12-14 deg) convex windward stoss slope!
  float sLee = leeSign * vs;
  float dLee = posSmooth(sLee, 0.09);
  float dStoss = posSmooth(-sLee, 0.20);

  // Planar-to-slightly-concave lee slipface strictly at repose (~33.4 deg); broad gentle wind-packed stoss (~12.5 deg)
  float leeDrop = reposeSlope * dLee - 0.0010 * min(dLee * dLee, 2600.0) * 0.12;
  float stossDrop = stossSlope * dStoss * (0.76 + 0.30 * smoothstep(0.0, 72.0, dStoss));

  // Lobate grainflow avalanche tongues & faint slump aprons running strictly down the steep lee slipface
  float chutePhase = uPos * 0.26 + 2.2 * vnoise(vec2(uPos * 0.070, leeSign * 4.3));
  float tongueEnv = smoothstep(0.5, 4.8, dLee) * (1.0 - smoothstep(18.0, 46.0, dLee));
  float chute = (0.32 * sin(chutePhase) + 0.14 * sin(chutePhase * 2.2 + 1.1)) * tongueEnv
              * smoothstep(5.0, 22.0, crestH);

  // Wide smooth basal plinth fillet so dune toes sweep seamlessly into the interdune floor
  float h = smax(crestH - backDrop - leeDrop - stossDrop + chute, 0.0, 10.5);
  float brink = exp(-sq(vs / 0.95)) * smoothstep(-2.5, 5.0, u) * smoothstep(5.0, 19.0, crestH);
  return vec4(h, sLee, brink, uNorm);
}

// Secondary surrounding erg dune chains receding into kilometer-scale atmospheric depth
float ergField(vec2 p) {
  float r = length(p - SUMMIT);
  float mask = smoothstep(145.0, 295.0, r);
  if (mask <= 0.0001) return 0.0;

  vec2 q1 = mat2(0.82, -0.57, 0.57, 0.82) * p * 0.0070;
  vec2 q2 = mat2(0.28, 0.96, -0.96, 0.28) * p * 0.0056;
  float w1 = 1.0 - abs(2.0 * fbm3(q1 + vec2(1.4, -2.1)) - 1.0);
  float w2 = 1.0 - abs(2.0 * fbm3(q2 + vec2(-4.2, 3.7)) - 1.0);
  float dune1 = pow(sat(w1), 1.50) * 38.0;
  float dune2 = pow(sat(w2), 1.60) * 28.0;
  float dunes = smax(dune1, dune2, 7.5);

  float farMassif = smoothstep(500.0, 1400.0, r)
                  * (24.0 + 50.0 * pow(sat(1.0 - abs(2.0 * fbm3(p * 0.0020 + 5.1) - 1.0)), 1.35));
  return mask * (dunes + farMassif);
}

float interduneBase(vec2 p) {
  vec2 q = mat2(0.86, -0.51, 0.51, 0.86) * p;
  float zibar = 2.0 * sin(q.x * 0.034 + 1.5 * fbm3(q * 0.013))
              + 1.3 * fbm3(p * 0.019 + vec2(3.7, -1.9));
  float swale = -1.8 * exp(-sq((p.y + 44.0) / 38.0)) * exp(-sq((p.x - 18.0) / 82.0));
  return zibar + swale;
}

struct DuneInfo {
  float hBase;
  float starH;
  float slipMask;
  float brinkMask;
  float junctionMask;
  vec3 armWeights;
  float starBlend;
  vec2 rippleDir;
  float avalancheChute;
};

// Three nonidentical sinuous radiating arms meeting at the central pyramidal crest junction:
// Strong physical stoss (~12.5 deg, slope ~0.22) vs lee slipface (~33.4 deg, slope ~0.66) asymmetry!
// Arm 0 (SW curved S-arm): long sweeping spine, steep SE slipface at 33.6 deg vs gentle NW stoss at 12.7 deg
// Arm 1 (ESE hooked sickle arm): shorter curved spine, steep SSW slipface at 32.8 deg vs gentle NNE stoss at 13.5 deg
// Arm 2 (NNW towering foreground-sweeping arm): long S-curved spine, steep ENE lee slipface at 33.4 deg vs broad WSW stoss at 12.1 deg
float evalStarRaw(vec2 p, out vec4 a0, out vec4 a1, out vec4 a2) {
  a0 = evalArm(p, -2.14, 186.0,  24.0, 0.027, -0.46,  1.0, 0.665, 0.225, 1.14, 3.0);
  a1 = evalArm(p, -0.26, 146.0, -18.0, 0.032, -0.54, -1.0, 0.645, 0.240, 1.26, 2.4);
  a2 = evalArm(p,  1.76, 212.0,  22.0, 0.023,  0.42,  1.0, 0.660, 0.215, 1.04, 3.5);

  // Smooth concave inter-arm amphitheater basins (wide k in troughs, crisp peak at summit)
  float rSum = length(p - SUMMIT);
  float kBasin = mix(1.6, 18.5, smoothstep(5.0, 62.0, rSum));
  return smax(smax(a0.x, a1.x, kBasin), a2.x, kBasin);
}

float heightMacro(vec2 p) {
  vec4 a0, a1, a2;
  float star = evalStarRaw(p, a0, a1, a2);
  float brinkAny = max(a0.z, max(a1.z, a2.z));
  float undul = 0.56 * (fbm3(p * 0.040) - 0.5) * (1.0 - 0.92 * brinkAny) * smoothstep(3.0, 16.0, star);
  return interduneBase(p) + smax(star + undul, ergField(p), 9.0);
}

// Single constant-direction bifurcating aeolian ripple field (value + exact finite-diff gradient)
// Returns vec3(height, dh/dx, dh/dz)
vec3 rippleFieldConst(vec2 p, vec2 windDir, float wl) {
  vec2 perp = vec2(-windDir.y, windDir.x);
  float u = dot(p, windDir) / wl;
  float v = dot(p, perp) / (wl * 5.8);
  float warp = 0.72 * fbm3(vec2(u * 0.13, v * 0.52) + vec2(2.3, -4.1))
             + 0.20 * vnoise(vec2(u * 0.35, v * 1.30));
  float ph = TAU * (u + warp);
  float h = sin(ph + 0.36 * sin(ph));
  // Derivative along wind direction (dominant ripple slope perpendicular to crests)
  float dhdph = cos(ph + 0.36 * sin(ph)) * (1.0 + 0.36 * cos(ph));
  float slopeScale = (TAU / wl) * dhdph;
  return vec3(h, slopeScale * windDir.x, slopeScale * windDir.y);
}

// Evaluate blended locally oriented ripples across all three wind regimes + interdune trade wind
// Blends scalar heights & gradients AFTER computing each constant-direction regime -> zero phase whorls!
vec3 blendedRipples(vec2 p, DuneInfo info, float wlScale) {
  float wlDune = 0.34 * wlScale;
  float wlErg  = 0.52 * wlScale;
  vec3 r0 = rippleFieldConst(p, W_ARM0, wlDune);
  vec3 r1 = rippleFieldConst(p, W_ARM1, wlDune * 1.08);
  vec3 r2 = rippleFieldConst(p, W_ARM2, wlDune * 0.96);
  vec3 rE = rippleFieldConst(p, W_ERG,  wlErg);
  vec3 rStar = info.armWeights.x * r0 + info.armWeights.y * r1 + info.armWeights.z * r2;
  return mix(rE, rStar, info.starBlend);
}

DuneInfo queryDune(vec2 p) {
  DuneInfo info;
  vec4 a0, a1, a2;
  float star = evalStarRaw(p, a0, a1, a2);

  float mH = max(a0.x, max(a1.x, a2.x));
  vec3 w = exp((vec3(a0.x, a1.x, a2.x) - mH) * 0.34);
  w /= max(w.x + w.y + w.z, 1e-5);
  info.armWeights = w;

  // Crisp lee slipface mask starting cleanly right across the razor brink (erases transverse wind ripples immediately!)
  float lee0 = smoothstep(0.01, 0.32, a0.y) * smoothstep(3.0, 11.0, a0.x);
  float lee1 = smoothstep(0.01, 0.32, a1.y) * smoothstep(3.0, 11.0, a1.x);
  float lee2 = smoothstep(0.01, 0.32, a2.y) * smoothstep(3.0, 11.0, a2.x);
  float slip = dot(w, vec3(lee0, lee1, lee2));
  info.slipMask = sat(slip * smoothstep(2.8, 10.5, star));

  info.brinkMask = sat(dot(w, vec3(a0.z, a1.z, a2.z)));
  float rSum = length(p - SUMMIT);
  info.junctionMask = exp(-sq(rSum / 14.0)) * smoothstep(32.0, 52.0, star);
  info.starH = star;
  info.starBlend = smoothstep(1.5, 9.5, star);

  vec2 localW = w.x * W_ARM0 + w.y * W_ARM1 + w.z * W_ARM2;
  info.rippleDir = normalize(mix(W_ERG, normalize(localW + vec2(1e-5)), info.starBlend));

  float ch0 = fbm3(vec2(dot(p - SUMMIT, vec2(cos(-2.14), sin(-2.14))) * 0.20, a0.y * 0.04));
  float ch1 = fbm3(vec2(dot(p - SUMMIT, vec2(cos(-0.26), sin(-0.26))) * 0.20, a1.y * 0.04));
  float ch2 = fbm3(vec2(dot(p - SUMMIT, vec2(cos( 1.76), sin( 1.76))) * 0.20, a2.y * 0.04));
  info.avalancheChute = dot(w, vec3(ch0, ch1, ch2));

  float brinkAny = max(a0.z, max(a1.z, a2.z));
  float undul = 0.56 * (fbm3(p * 0.040) - 0.5) * (1.0 - 0.92 * brinkAny) * smoothstep(3.0, 16.0, star);
  info.hBase = interduneBase(p) + smax(star + undul, ergField(p), 9.0);
  return info;
}

// Near-field geometric ripple displacement (strictly band-limited, zero phase whorls)
float heightDetail(vec2 p, float dist, float maxRippleDist) {
  float h = heightMacro(p);
  if (dist > maxRippleDist) return h;
  float fade = 1.0 - smoothstep(maxRippleDist * 0.30, maxRippleDist, dist);
  DuneInfo d = queryDune(p);
  float rip = blendedRipples(p, d, 1.0).x;
  float amp = mix(0.032, 0.020, d.starBlend) * (1.0 - d.slipMask) * fade;
  return h + amp * rip;
}

// Procedural arid sky with delicate high-altitude cirrus drifting on 3.0s loop
vec3 skyColor(vec3 v, vec3 sun, float animAngle, bool neutral, float sunDiskScale) {
  float y = max(0.001, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith = vec3(0.052, 0.165, 0.44);
  vec3 midSky = vec3(0.26, 0.45, 0.70);
  vec3 horizon = mix(vec3(0.84, 0.71, 0.53), vec3(0.98, 0.74, 0.46), pow(s, 3.0));
  vec3 c = mix(horizon, midSky, pow(sat(y), 0.40));
  c = mix(c, zenith, pow(sat(y), 0.88));

  c += vec3(0.55, 0.32, 0.12) * pow(s, 5.0) * (1.0 - 0.55 * sat(y));

  vec2 q = v.xz / (y + 0.075);
  q = ROT * q * vec2(0.52, 1.48) + vec2(31.0, -12.0);
  vec2 drift = vec2(0.16 * cos(animAngle), 0.16 * sin(animAngle));
  float wisp1 = fbm3(q * 0.62 + drift);
  float wisp2 = fbm3(q * 1.85 - drift * 1.5 + vec2(4.2, -3.1));
  float cirrus = band(0.53, 0.77, 0.68 * wisp1 + 0.32 * wisp2)
               * band(0.02, 0.22, y) * (1.0 - band(0.56, 0.95, y));
  vec3 cirrusCol = mix(vec3(0.84, 0.78, 0.70), vec3(1.16, 0.96, 0.76), 0.45 + 0.55 * pow(s, 2.0));
  c = mix(c, cirrusCol, cirrus * (neutral ? 0.20 : 0.46));

  float aureole = pow(s, 28.0) * 0.38 * sunDiskScale;
  float disc = band(0.9995, 0.99993, s) * 1.35 * sunDiskScale;
  c += vec3(0.95, 0.68, 0.38) * aureole + vec3(1.80, 1.40, 0.98) * disc;
  return c;
}

// Luminous crest saltation sand plumes whipping off razor crests (seamless 3.0s loop)
vec3 saltationPlumes(vec3 ro, vec3 rd, float tMax, vec3 sun, vec3 sunCol, float animAngle, bool backlit) {
  vec3 sc = vec3(SUMMIT.x, 28.0, SUMMIT.y);
  float sr = 158.0;
  vec3 oc = ro - sc;
  float b = dot(oc, rd);
  float c = dot(oc, oc) - sr * sr;
  float disc = b * b - c;
  if (disc <= 0.0) return vec3(0.0);
  float sqd = sqrt(disc);
  float tNear = max(1.0, -b - sqd);
  float tFar = min(tMax, -b + sqd);
  if (tNear >= tFar) return vec3(0.0);

  const int STEPS = 20;
  float dt = (tFar - tNear) / float(STEPS);
  float t = tNear + 0.5 * dt;
  vec3 accum = vec3(0.0);
  float trans = 1.0;

  float cosT = dot(rd, sun);
  float phaseG = 0.38 + 0.62 * pow(max(0.0, cosT * 0.5 + 0.5), backlit ? 4.0 : 2.4);
  vec3 grainCol = mix(vec3(0.92, 0.66, 0.38), vec3(1.24, 0.88, 0.50), backlit ? 0.75 : 0.48)
                * sunCol * 0.54 * phaseG;
  vec2 loopWave = vec2(cos(animAngle), sin(animAngle));

  for (int i = 0; i < STEPS; i++) {
    vec3 p = ro + rd * t;
    if (p.y > 6.0 && p.y < PEAK_H + 15.0) {
      float h = heightMacro(p.xz);
      float above = p.y - h;
      if (above > 0.05 && above < 9.5) {
        DuneInfo d = queryDune(p.xz);
        float crestZone = max(d.brinkMask, d.slipMask * smoothstep(24.0, 48.0, d.starH) * 0.45);
        if (crestZone > 0.08) {
          float hFall = exp(-above * 0.42) * smoothstep(0.05, 0.70, above);
          float uWind = dot(p.xz, d.rippleDir);
          float vWind = dot(p.xz, vec2(-d.rippleDir.y, d.rippleDir.x));
          float streamPhase = uWind * 0.16 - animAngle;
          float n1 = 0.5 + 0.5 * sin(streamPhase + 2.2 * vnoise(vec2(vWind * 0.14, p.y * 0.28)));
          float n2 = fbm3(vec2(vWind * 0.12, p.y * 0.22) + 0.55 * loopWave);
          float dens = crestZone * hFall * smoothstep(0.30, 0.82, 0.55 * n1 + 0.45 * n2);
          float edgeFade = 1.0 - smoothstep(sr * 0.74, sr, length(p - sc));
          float sigma = dens * edgeFade * (backlit ? 0.026 : 0.017);
          float stepA = 1.0 - exp(-sigma * dt);
          accum += trans * stepA * grainCol;
          trans *= (1.0 - stepA);
          if (trans < 0.05) break;
        }
      }
    }
    t += dt;
  }
  return accum;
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

  // Hero: elevated 3/4 ridge vantage clearly contrasting the broad gentle (~12.5 deg)
  // sunlit wind-rippled stoss flank (right) against the razor-brink steep (~33.4 deg)
  // deeply shadowed smooth lee slipface (left) across all three radiating curved arms!
  vec3 eye = vec3(-102.0, 51.0, 134.0);
  vec3 look = vec3(6.0, 27.0, 2.0);
  if (camMode == 1) {
    // Close/Macro: intimate oblique ridge shot riding right along Arm 2's knife-edge brink:
    // sunlit locally oriented bifurcating ripples on the gentle stoss terminating dead-sharp at the brink
    // against the steep 33.4 deg deeply shadowed smooth avalanche slipface!
    vec2 bp = vec2(-18.0, 48.0);
    float bh = heightMacro(bp);
    eye = vec3(-19.0, bh + 5.2, 68.0);
    look = vec3(-3.0, bh + 11.5, 16.0);
  } else if (camMode == 2) {
    // Reverse: south-southeast elevated vista looking back across the sunlit Arm 0/Arm 1 basin & erg horizon
    eye = vec3(92.0, 52.0, -138.0);
    look = vec3(-8.0, 24.0, 10.0);
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  } else {
    eye.y = max(eye.y, heightMacro(eye.xz) + 2.2);
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  vec3 v = normalize(fwd + 0.56 * (uv.x * right + uv.y * up));

  // Cross-lighting strictly from camera-right (SW: -0.52, +0.22, -0.82), perpendicular to the razor brink:
  // Right-hand gentle (~12.5 deg) rippled stoss blazes in warm afternoon gold, while the left-hand
  // steep (~33.4 deg repose) smooth lee slipface drops into crisp velvet shadow locked right on the brink!
  vec3 sun;
  if (lightMode == 1) {
    sun = normalize(vec3(-0.84, 0.29, -0.46));
  } else if (lightMode == 2) {
    // Ultra-low grazing golden cross-sun raking sharply across ripples & slipface ridges
    sun = normalize(vec3(-0.88, 0.14, -0.45));
  } else if (lightMode == 3) {
    // Dramatic backlit sun behind the central crest junction from the hero camera perspective
    sun = normalize(vec3(0.68, 0.21, -0.70));
  } else if (lightMode == 4) {
    // uLight == 1 alternate high desert sun
    sun = normalize(vec3(-0.32, 0.88, 0.35));
  } else {
    // Hero golden late-afternoon cross-sun (~13 deg elevation): blazing sunlit gentle (~12.5 deg) rippled stoss
    // contrasted sharply across the knife-edge brink against deeply shadowed steep (~33.4 deg) smooth slipfaces!
    sun = normalize(vec3(-0.84, 0.23, -0.49));
  }

  float maxRippleDist = uReference ? 64.0 : 32.0;
  float t = 0.0, lo = 0.0, gap = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 122.0;
  float rise = v.y;
  float above = eye.y - ceiling;
  if (above > 0.0) {
    t = rise < 0.0 ? above / -rise : FAR + 1.0;
  }

  int maxSteps = uReference ? 1400 : 720;
  float stepMul = uReference ? 0.45 : 0.88;
  for (int i = 0; i < 1400; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * v;
    if (p.y > ceiling + 0.05 && rise >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float h = (t < maxRippleDist) ? heightDetail(p.xz, t, maxRippleDist) : heightMacro(p.xz);
    gap = p.y - h;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minS = max(0.008, t * (uReference ? 0.0009 : 0.0018));
    float bound = gap / (0.18 + max(0.0, -v.y) + (uReference ? SLOPE * 1.45 : SLOPE) * length(v.xz));
    t += max(minS, min(bound * stepMul, FAR * 0.015));
  }

  vec3 sunCol = neutral        ? vec3(1.62)
              : lightMode == 2 ? vec3(2.68, 1.48, 0.74)
              : lightMode == 3 ? vec3(2.45, 1.62, 0.90)
              : lightMode == 4 ? vec3(1.72, 1.62, 1.42)
                               : vec3(2.50, 1.64, 0.94);
  vec3 skyAmb = neutral        ? vec3(0.30)
              : lightMode == 2 ? vec3(0.18, 0.27, 0.48)
              : lightMode == 3 ? vec3(0.22, 0.34, 0.56)
                               : vec3(0.18, 0.30, 0.54);
  vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.54, 0.29, 0.13);

  float sunDiskScale = neutral ? 0.15 : (lightMode == 3 ? 0.52 : 0.85);
  vec3 color = skyColor(v, sun, animAngle, neutral, sunDiskScale);
  float primaryT = FAR;

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * v;
      float hm = (m < maxRippleDist) ? heightDetail(pm.xz, m, maxRippleDist) : heightMacro(pm.xz);
      if (pm.y > hm) lo = m;
      else t = m;
    }
    primaryT = t;
    vec3 p = eye + t * v;
    vec2 q = p.xz;
    float footprint = max(0.0002, t / max(1.0, uResolution.y));

    DuneInfo info = queryDune(q);

    float e = max(0.020, footprint * (uReference ? 0.55 : 0.85));
    vec2 dx = vec2(e, 0.0);
    float hx = heightMacro(q + dx) - heightMacro(q - dx);
    float hz = heightMacro(q + dx.yx) - heightMacro(q - dx.yx);
    vec3 macroN = normalize(vec3(-hx, 2.0 * e, -hz));

    // Projected ground-plane pixel footprint (Nyquist-clean at grazing angles)
    float cosInc = max(0.16, abs(dot(v, macroN)));
    float groundPx = footprint / cosInc;

    float slopeTan = length(macroN.xz) / max(macroN.y, 1e-4);
    float slopeDeg = atan(slopeTan) * (180.0 / PI);

    // Phase-continuous locally oriented ripples (fine wind ripples + medium megaripples)
    // Present on windward stoss slopes & interdune floor; cleanly erased on smooth lee slipfaces at repose!
    float wlBase = mix(0.52, 0.34, info.starBlend);
    float ripFade  = (1.0 - band(0.12, 0.42, groundPx / wlBase)) * (1.0 - info.slipMask);
    float ripMFade = (1.0 - band(0.12, 0.44, groundPx / (wlBase * 3.2))) * (1.0 - info.slipMask);

    vec3 ripFine = (ripFade  > 0.001) ? blendedRipples(q, info, 1.0) : vec3(0.0);
    vec3 ripMed  = (ripMFade > 0.001) ? blendedRipples(q, info, 3.2) : vec3(0.0);

    // Subtle downslope grainflow avalanche striations & slump lobes on smooth lee slipfaces
    float slipFade = (1.0 - band(0.05, 0.42, groundPx)) * info.slipMask;
    vec2 downSlope = normalize(macroN.xz + vec2(1e-5));
    vec2 crossSlope = vec2(-downSlope.y, downSlope.x);
    float striaU = dot(q, crossSlope) * 1.35;
    float striaV = dot(q, downSlope) * 0.11;
    float stria = fbm3(vec2(striaU, striaV)) - fbm3(vec2(striaU + 0.16, striaV));

    vec3 normal = normalize(macroN
      - vec3(ripFine.y, 0.0, ripFine.z) * (0.036 * ripFade)
      - vec3(ripMed.y,  0.0, ripMed.z)  * (0.018 * ripMFade)
      + vec3(crossSlope.x, 0.0, crossSlope.y) * (0.068 * stria * slipFade));

    // Material palette: rich Namib/Saharan iron-oxide-coated quartz sand with sorting contrast
    float broadVar = fbm3(q * 0.016 + vec2(4.1, -2.7));
    float grainVar = fbm3(q * 0.36);
    float microGrain = vnoise(q * 14.0) * (1.0 - band(0.010, 0.065, groundPx));

    vec3 lagSand   = vec3(0.40, 0.22, 0.12);
    vec3 stossSand = vec3(0.76, 0.44, 0.20);
    vec3 crestSand = vec3(0.84, 0.53, 0.25);
    vec3 slipSand  = vec3(0.58, 0.31, 0.14);

    vec3 albedo = mix(lagSand, stossSand, info.starBlend * (0.72 + 0.28 * broadVar));
    albedo = mix(albedo, crestSand, smoothstep(20.0, 52.0, info.starH) * 0.48);
    albedo = mix(albedo, slipSand, info.slipMask * (0.62 + 0.38 * info.avalancheChute));

    albedo *= 0.91 + 0.13 * grainVar + 0.072 * ripFine.x * ripFade + 0.020 * ripMed.x * ripMFade + 0.07 * (microGrain - 0.5);

    // Soft terrain self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.25;
    vec3 shOrig = p + macroN * 0.08;
    float shK = (lightMode == 2) ? 14.0 : 11.0;
    for (int i = 0; i < 64; i++) {
      vec3 a = shOrig + sun * reach;
      float g = a.y - heightMacro(a.xz);
      if (g <= 0.0) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * g / reach);
      if (vis < 0.004 || reach > 280.0) break;
      reach += clamp(g * 0.55, 0.18 + 0.025 * reach, 1.5 + 0.16 * reach);
    }
    vis = sat(vis);

    // Seamless 3.0s drifting cloud-shadow/haze modulation across the erg
    vec2 cloudProj = q * 0.0052 + vec2(0.18 * cos(animAngle), 0.18 * sin(animAngle));
    float cloudShade = 0.88 + 0.12 * band(0.32, 0.72, fbm3(cloudProj + vec2(7.0, 2.0)));

    float nd = max(dot(normal, sun), 0.0);
    float nv = max(dot(normal, -v), 0.0);
    float backScatter = 0.86 + 0.14 * sat(1.0 - nv);
    float directGate = band(0.0, 0.08, max(dot(macroN, sun), 0.0));
    float shadowTerm = vis * directGate;

    float ao = 0.74 + 0.26 * smoothstep(0.0, 16.0, info.starH + 3.0);
    vec3 illum = skyAmb * (0.40 + 0.60 * normal.y) * ao
               + bounceCol * (0.60 - 0.40 * normal.y) * (0.45 + 0.55 * vis)
               + sunCol * nd * vis * cloudShade * backScatter;
    color = albedo * illum;

    // Fine silica grain specular sheen & backlit crest rim
    vec3 hv = normalize(sun - v);
    float nh = max(dot(normal, hv), 0.0);
    float broadSpec = pow(nh, 18.0) * 0.10 * shadowTerm;
    float glint = pow(nh, 92.0) * band(0.68, 0.90, vnoise(q * 19.0))
                * (1.0 - band(0.012, 0.09, groundPx)) * 0.44 * shadowTerm;
    float rimLight = pow(max(1.0 - nv, 0.0), 3.0) * pow(max(dot(v, sun), 0.0), 3.0)
                   * info.brinkMask * (lightMode == 3 ? 0.95 : 0.28);
    color += sunCol * (broadSpec + glint) + vec3(0.95, 0.68, 0.36) * rimLight;

    if (uOpen > 0.5 && uDebug == 0) {
      float cont = 1.0 - smoothstep(0.0, max(0.08, groundPx * 1.1), abs(fract(p.y * 0.2) - 0.5) * 5.0);
      vec3 ov = mix(vec3(0.95, 0.88, 0.72), vec3(1.0, 0.35, 0.15), info.slipMask);
      color = mix(color, ov * (0.65 + 0.35 * nd), 0.45 * max(cont, info.brinkMask * 0.65));
    }

    // Warm Saharan dust aerial perspective
    float haze = 1.0 - exp(-t / HAZE);
    vec3 dustCol = mix(vec3(0.76, 0.60, 0.42), skyColor(vec3(v.x, 0.028, v.z), sun, animAngle, neutral, 0.2) * 0.92, 0.46);
    color = mix(color, dustCol, haze);

    // Diagnostic Mode 1 (Mechanism-specific):
    // Lee slipfaces at angle of repose (~30-35 deg) in vivid crimson-orange,
    // razor crest brinks in bright white, windward slopes encoded by local wind-regime azimuth
    // modulated by actual locally oriented ripple crests!
    if (uDebug == 1) {
      float reposeBand = smoothstep(26.0, 32.5, slopeDeg) * info.slipMask;
      vec3 regCol = info.armWeights.x * vec3(0.14, 0.72, 0.88)   // Regime 0: cyan-blue
                  + info.armWeights.y * vec3(0.18, 0.82, 0.46)   // Regime 1: emerald-teal
                  + info.armWeights.z * vec3(0.92, 0.76, 0.18);  // Regime 2: warm gold
      regCol = mix(vec3(0.58, 0.66, 0.48), regCol, info.starBlend);
      vec3 rDiag = blendedRipples(q, info, 2.6);
      float ripTick = 0.72 + 0.28 * smoothstep(-0.2, 0.5, rDiag.x) * (1.0 - info.slipMask);
      vec3 slipCol = mix(vec3(0.94, 0.36, 0.08), vec3(1.0, 0.12, 0.04), reposeBand);
      vec3 diag = mix(regCol * ripTick, slipCol, info.slipMask);
      diag = mix(diag, vec3(0.98, 0.98, 0.96), info.brinkMask * 0.88);
      color = diag * (0.48 + 0.52 * sat(dot(macroN, normalize(vec3(-0.65, 0.68, -0.35)))));
    }

    // Diagnostic Mode 2 (Placement / Landform / Arm Segmentation):
    // Arm 0 (amber), Arm 1 (emerald), Arm 2 (cobalt), central pyramidal crest junction (magenta),
    // interdune erg floor (warm slate), overlaid with crisp 5 m elevation contours.
    if (uDebug == 2) {
      vec3 armCol = info.armWeights.x * vec3(0.95, 0.58, 0.14)
                  + info.armWeights.y * vec3(0.18, 0.76, 0.44)
                  + info.armWeights.z * vec3(0.22, 0.48, 0.92);
      vec3 baseSeg = mix(vec3(0.32, 0.35, 0.40), armCol, info.starBlend);
      baseSeg = mix(baseSeg, vec3(0.96, 0.25, 0.78), info.junctionMask * 0.88);
      float cont = 1.0 - smoothstep(0.0, max(0.08, groundPx * 1.1), abs(fract(p.y * 0.2) - 0.5) * 5.0);
      baseSeg = mix(baseSeg, vec3(0.98), cont * 0.72);
      color = baseSeg * (0.50 + 0.50 * sat(dot(macroN, normalize(vec3(-0.65, 0.68, -0.35)))));
    }
  } else if (uDebug == 1) {
    color = vec3(0.10, 0.12, 0.16);
  } else if (uDebug == 2) {
    color = vec3(float(steps) / float(maxSteps), 0.12, 0.22);
  }

  if (uDebug == 0 && !neutral) {
    color += saltationPlumes(eye, v, primaryT, sun, sunCol, animAngle, lightMode == 3);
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
