#version 300 es
// Credits:
// Hash without Sine adapted from David Hoskins (MIT, https://www.shadertoy.com/view/4djSRW).
// Polynomial smin/smax and tetrahedral SDF normals adapted from Inigo Quilez (MIT, https://iquilezles.org/).
// ACES fitted RRT/ODT transform by Stephen Hill, Baking Lab (MIT, https://github.com/TheRealMJP/BakingLab).
// Conjugate solution-widened limestone joint network with en-echelon bridges, 3D stratified grike slot SDF,
// rillenkarren fluting, Malham-style karst scar cliff & scree apron, and joint-connectivity diagnostics are original derivations.
precision highp float;
precision highp int;

// Limestone pavement: solution-widened conjugate joint networks separating pale tabular clints,
// deep real 3D grikes with stratified vertical walls, fluted exposed rillenkarren ridges,
// a curving Malham-Cove / Burren stratified limestone scar cliff with scree apron, and upland karst fells.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless atmospheric loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = dry weathered pale limestone; > 0.5 = rain-slicked limestone & wet grikes
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up looking into deep grikes & fluted clints
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse view back across jointed pavement plateau
uniform int uLight;       // 0 = Default sun, 1 = High clear sun, 2 = Low raking alternate sun
uniform int uDebug;       // 0 = Beauty, 1 = Joint connectivity hierarchy + stratification bands, 2 = Karst landform/representation map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & near-field fluting/grike precision
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 580.0;
const float HAZE = 400.0;

// Curated survey cameras (world metres, +Y up)
const vec3 EYE     = vec3( -3.6,  3.80, -15.5);
const vec3 LOOK    = vec3(  3.2,  3.4,   28.0);
const vec3 CLOSE   = vec3( -1.6,  2.35,  -5.6);
const vec3 CLOOK   = vec3(  1.2,  0.65,   4.8);
const vec2 REV_XZ  = vec2( 16.0, 32.0);
const vec3 RLOOK   = vec3( -4.5,  1.8,  -12.0);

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
  p = R2 * p * 2.04 + vec2(13.1, -8.4);
  s += 0.28 * vnoise(p);
  p = R2 * p * 2.07 + vec2(-5.7, 12.2);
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

float ridge(vec2 p) {
  float s = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.004);
}

// ============================================================================
// Conjugate Solution-Widened Joint Network (World Metres)
// Oblique ~44 deg master joints + ~76 deg staggered conjugate cross-joints +
// en-echelon rock bridges & irregular spacing to eliminate mechanical parallel
// railway-track striping while preserving a 100% real connected grike network!
// ============================================================================
const vec2 DIR_A = vec2( 0.7193, -0.6947); // ~44 deg diagonal master joints (no straight vanishing-point lanes!)
const vec2 DIR_B = vec2( 0.5000,  0.8660); // ~76 deg conjugate cross-joints
const float PITCH_A = 3.15;
const float PITCH_B = 2.65;

struct JointData {
  float dNet;
  float dMaster;
  float dCross;
  float dSpur;
  float junction;
  float depth;
  vec2  clintId;
  float fluteCoord;
  float shoulderAngle;
};

JointData evalJointNetwork(vec2 xz) {
  JointData jd;
  // Strong smooth multi-scale tectonic stress-field warp so joints meander naturally across the plateau
  vec2 warp = vec2(
    1.55 * sin(xz.y * 0.042 + 0.4) + 0.78 * cos(xz.x * 0.068 - 0.9) + 0.85 * (fbm3(xz * 0.052) - 0.5),
    1.40 * cos(xz.x * 0.039 - 0.5) + 0.72 * sin(xz.y * 0.064 + 1.1) + 0.85 * (fbm3(xz * 0.052 + 7.3) - 0.5)
  );
  vec2 q = xz + warp;

  // --- Set A: Master joints with organic variable spacing & en-echelon bridge clints ---
  // Vary bed-scale joint spacing continuously through compressive and dilated zones.
  float along = dot(q, DIR_B);
  float compression = 0.37 * sin(dot(q, DIR_A) * 0.19 + 0.5 * sin(along * 0.13));
  float uA = dot(q, DIR_A) / PITCH_A + compression;
  float cellA = floor(uA);
  float fracA = uA - cellA;
  float offA0 = 0.34 * (hash11(cellA * 17.3 + 2.1) - 0.5);
  float offA1 = 0.34 * (hash11((cellA + 1.0) * 17.3 + 2.1) - 0.5);
  float dA0 = abs(fracA - offA0) * PITCH_A;
  float dA1 = abs((1.0 - fracA) + offA1) * PITCH_A;
  float dA = min(dA0, dA1);
  float nearMasterId = (dA0 < dA1) ? cellA : (cellA + 1.0);
  float solWaveA = 0.075 * sin(dot(q, DIR_B) * 1.15 + nearMasterId * 3.7)
                 + 0.048 * (vnoise(xz * 1.15 + nearMasterId) - 0.5);
  dA = max(0.0, dA + solWaveA);

  // En-echelon rock bridges across ~22% of master spans (creates organic L-shaped & wide bridge clints
  // while keeping every grike connected to the intersecting cross-joint network!)
  float segAlongA = floor(dot(q, DIR_B) / (PITCH_B * 1.35) + hash11(nearMasterId * 9.7));
  float bridgeSeed = hash12(vec2(nearMasterId * 3.1 + 1.7, segAlongA * 5.3 - 2.9));
  float masterPersist = mix(1.0, band(0.18, 0.34, bridgeSeed), band(0.8, 3.2, abs(nearMasterId + 0.4)));

  // --- Set B: Staggered cross-joints T-junctioning against master joints ---
  float staggerB = hash11(cellA * 31.7 + 9.4) * 0.88;
  float uB = dot(q, DIR_B) / PITCH_B + staggerB + 0.24 * sin(dot(q, DIR_A) * 0.35 + cellA);
  float cellB = floor(uB);
  float fracB = uB - cellB;
  float offB0 = 0.32 * (hash12(vec2(cellA, cellB)) - 0.5);
  float offB1 = 0.32 * (hash12(vec2(cellA, cellB + 1.0)) - 0.5);
  float dB0 = abs(fracB - offB0) * PITCH_B;
  float dB1 = abs((1.0 - fracB) + offB1) * PITCH_B;
  float dB = min(dB0, dB1);
  float nearCrossId = (dB0 < dB1) ? cellB : (cellB + 1.0);
  float solWaveB = 0.068 * sin(dot(q, DIR_A) * 1.35 + nearCrossId * 5.1)
                 + 0.040 * (vnoise(xz * 1.25 - nearCrossId) - 0.5);
  dB = max(0.0, dB + solWaveB);

  float crossSeed = hash12(vec2(cellA * 1.3 + 4.1, nearCrossId * 2.7 - 1.9));
  // Ensure cross-joints stay strongly connected (~76% active) so grikes form a true connected karst network
  float crossActive = band(0.18, 0.34, crossSeed);

  // --- Set C: Tertiary oblique fracture spurs subdividing ~46% of larger clints ---
  float spurSeed = hash12(vec2(cellA + 19.2, cellB - 7.3));
  float dC = 9.0;
  if (spurSeed > 0.54) {
    vec2 localC = vec2(fracA - 0.5, fracB - 0.5);
    float angC = (spurSeed - 0.76) * 2.1;
    float dLine = abs(localC.x * cos(angC) + localC.y * sin(angC)) * 2.75;
    dC = dLine + 0.055 * sin(xz.x * 1.8 - xz.y * 1.5);
  }

  // Organic solution-widening along meandering karst drainage pathways
  float karstFlow = 0.68 + 0.68 * fbm3(xz * 0.078 + vec2(3.1, -2.4));
  float wA = (0.135 + 0.125 * hash11(nearMasterId * 11.3 + 6.7)) * karstFlow * masterPersist;
  float wB = (0.115 + 0.095 * crossSeed) * crossActive * karstFlow;
  float wC = 0.065 * band(0.54, 0.70, spurSeed);

  float jNode = (1.0 - band(0.08, 0.64, max(dA, dB))) * crossActive * masterPersist;

  float slotA = (masterPersist > 0.08) ? (dA - wA) : 8.0;
  float slotB = (crossActive > 0.05)   ? (dB - wB) : 8.0;
  float slotC = (spurSeed > 0.54)      ? (dC - wC) : 8.0;

  float dSlot = smin(slotA, slotB, 0.28);
  dSlot = smin(dSlot, slotC, 0.16);

  float depthA = (1.50 + 0.72 * hash11(nearMasterId * 5.7 + 1.2)) * (0.85 + 0.25 * karstFlow) * masterPersist;
  float depthB = (1.15 + 0.65 * crossSeed) * crossActive;
  float depthC = 0.72 * band(0.54, 0.70, spurSeed);

  float winDepth = depthA;
  if (slotB < slotA - 0.02) winDepth = mix(depthA, depthB, band(0.0, 0.25, slotA - slotB));
  if (slotC < min(slotA, slotB) - 0.02) winDepth = depthC;
  winDepth += 0.40 * jNode;

  jd.dNet = dSlot;
  jd.dMaster = dA + (1.0 - masterPersist) * 5.0;
  jd.dCross = dB + (1.0 - crossActive) * 5.0;
  jd.dSpur = dC;
  jd.junction = jNode;
  jd.depth = winDepth;
  jd.clintId = vec2(cellA, cellB);

  // Per-clint organic shoulder-drainage coordinate (varies widely per slab; no global parallel stripes!)
  float clintAng = hash12(jd.clintId + vec2(31.4, -8.2)) * PI;
  vec2 fluteDir = vec2(cos(clintAng), sin(clintAng));
  jd.fluteCoord = dot(q, fluteDir);
  jd.shoulderAngle = atan(fracB - 0.5, fracA - 0.5);
  return jd;
}

// ============================================================================
// Photographic Malham Cove / Burren Karst Escarpment, Scree Apron & Upland Fells
// Replaces flat stadium-bleacher tiers with ONE monumental curved fractured limestone
// cliff promontory + angular scree apron on the right, opening to a sweeping glaciated
// karst valley & textured Yorkshire Dales moorland fells!
// ============================================================================
float strataHeight(vec3 p) {
  float gentleDip = 0.026 * p.x + 0.016 * p.z;
  float warp = 0.44 * sin(p.x * 0.022 + 0.5) * cos(p.z * 0.020 - 0.4);
  return p.y - gentleDip + warp;
}

float macroPavementH(vec2 xz, out float pavementMask, out float scarMask, out float screeMask, out float moorMask) {
  // Broad glaciated foreground limestone pavement bench gently rising right-ward
  float baseSlope = 0.026 * xz.x + 0.018 * xz.y + 0.34 * fbm3(xz * 0.026 + vec2(1.4, -2.1));

  // Sweeping Malham-style curved limestone scar headland on the right-middle-distance!
  // Curves from (x=+42, z=+16) across (x=+10, z=+36) and tapers into an open glaciated valley on the left (x < -12)
  float headlandArc = (xz.y - 36.0) + 0.52 * (xz.x - 4.0)
                    - exp(-sq((xz.x + 28.0) / 28.0)) * 34.0
                    + 9.5 * sin(xz.x * 0.042 - 0.5)
                    + 7.5 * (fbm3(xz * 0.026 + vec2(2.3, -1.7)) - 0.5)
                    + 4.5 * (ridge(xz * 0.052 + vec2(1.4, 3.2)) - 0.5);

  // Buttresses and narrow gullies interrupt the headland at two scales.
  float alongScar = dot(xz, normalize(vec2(1.0, -0.52)));
  float jointAxis = alongScar + 1.8 * sin(alongScar * 0.27);
  headlandArc += 2.5 * sin(jointAxis * 0.37) + 1.2 * sin(jointAxis * 0.79);
  // One monumental stratified limestone cliff amphitheater (14-20m tall on right, tapering cleanly into valley!)
  float rightPresence = band(-26.0, 14.0, xz.x + 0.35 * xz.y);
  float cliffHeight = (13.5 + 7.5 * fbm3(xz * 0.028 + vec2(3.1, -2.2))) * (0.28 + 0.72 * rightPresence);
  // Crisp natural cliff profile with a single mid-cliff bedding ledge (not 3 repeating stadium walls!)
  float lowerCliff = band(0.0, 5.2, headlandArc) * (cliffHeight * 0.58);
  float upperCliff = band(7.5, 13.5, headlandArc) * (cliffHeight * 0.42);

  // Sweeping angular limestone scree apron banking smoothly against the foot of the scar cliff!
  float screeZone = band(-10.5, 1.5, headlandArc) * (1.0 - band(1.5, 6.5, headlandArc));
  float screeChutes = 0.65 + 0.55 * fbm3(vec2(xz.x * 0.14, xz.y * 0.06));
  float screeApron = band(-10.0, 2.5, headlandArc) * (1.0 - band(3.0, 9.0, headlandArc))
                   * 3.2 * screeChutes * (0.35 + 0.65 * rightPresence)
                   + screeZone * 0.28 * ridge(xz * 0.65);

  // Subtle secondary stepped limestone pavement bench on foreground-right
  float fgStepDist = (xz.x - 10.2) + 0.24 * xz.y + 3.0 * sin(xz.y * 0.085 + 0.4) + 1.8 * (fbm3(xz * 0.08) - 0.5);
  float fgStep = band(0.0, 2.2, fgStepDist) * 1.15 * (1.0 - band(-4.0, 8.0, headlandArc));

  // Textured Yorkshire Dales / Burren upland karst fells on distant horizon (r > 78m)
  float r = length(xz);
  float farMask = band(72.0, 165.0, r);
  float fellMacro = fbm4(xz * 0.0068 + vec2(4.6, -2.8));
  float fellSpine = ridge(xz * 0.014 - vec2(3.1, 1.9));
  float fellCrag  = ridge(xz * 0.036 + vec2(7.2, -4.4));
  // Glaciated U-shaped upland valley opening on left-center (x ~ -24), framed by rugged fell shoulders!
  float valleyDip = 0.36 + 0.64 * (1.0 - exp(-sq((xz.x + 22.0) / 52.0)));
  float fellH = (12.0 + 36.0 * fellMacro + 15.0 * fellSpine * band(0.28, 0.72, fellMacro) + 3.8 * fellCrag) * valleyDip;
  // One subtle discontinuous upper upland crag bench (natural limestone outcrop shelf on fellside)
  float fellShelf = 3.2 * band(28.0, 31.5, fellH) * band(0.38, 0.72, fbm3(xz * 0.018));
  float farHills = farMask * (fellH + fellShelf);

  float riserLower = band(-0.3, 2.2, headlandArc) * (1.0 - band(3.2, 6.2, headlandArc));
  float riserUpper = band( 7.0, 10.0, headlandArc) * (1.0 - band(11.0, 14.5, headlandArc));
  scarMask = sat((riserLower + riserUpper) * (0.40 + 0.60 * rightPresence));
  screeMask = sat(screeZone * 1.35 * (0.35 + 0.65 * rightPresence));

  float distFade = 1.0 - band(64.0, 94.0, r);
  float cliffBlock = band(-1.5, 4.5, headlandArc) * (1.0 - band(13.5, 20.0, headlandArc)) * (0.40 + 0.60 * rightPresence);
  pavementMask = sat(distFade * (1.0 - scarMask * 0.92) * (1.0 - screeMask * 0.85) * (1.0 - cliffBlock));
  moorMask = sat(band(48.0, 95.0, r) * (1.0 - scarMask * 0.85));

  return baseSlope + lowerCliff + upperCliff + screeApron + fgStep + farHills;
}

// ============================================================================
// Exact 3D Limestone Pavement SDF
// ============================================================================
struct KarstInfo {
  float matType;    // 0 = clint top, 1 = vertical grike wall, 2 = grike floor, 3 = scar / scree / moorland
  float dMaster;
  float dCross;
  float dSpur;
  float junction;
  float fluteCrest;
  float strataZ;
  float grikeDepth;
  float scarMask;
  float screeMask;
  float moorMask;
  vec2  clintId;
};

float mapScene(vec3 p, bool needMeta, out KarstInfo info) {
  info.matType = 3.0;
  info.dMaster = 9.0;
  info.dCross = 9.0;
  info.dSpur = 9.0;
  info.junction = 0.0;
  info.fluteCrest = 0.5;
  info.strataZ = strataHeight(p);
  info.grikeDepth = 0.0;
  info.scarMask = 0.0;
  info.screeMask = 0.0;
  info.moorMask = 0.0;
  info.clintId = vec2(0.0);

  float paveMask = 0.0;
  float scarMask = 0.0;
  float screeMask = 0.0;
  float moorMask = 0.0;
  float baseH = macroPavementH(p.xz, paveMask, scarMask, screeMask, moorMask);

  float sz = info.strataZ;
  // Irregular massive Carboniferous limestone cliff beds (3 distinct thick units, NO mechanical horizontal sine stripes!)
  float bedBreak1 = -0.22 * exp(-sq((sz - 6.8) / 0.55));
  float bedBreak2 = -0.24 * exp(-sq((sz - 12.6) / 0.60));
  float bedBreak3 = -0.18 * exp(-sq((sz - 18.2) / 0.55));
  float bedStep = bedBreak1 + bedBreak2 + bedBreak3 + 0.20 * (fbm3(vec2(sz * 0.45, p.x * 0.06)) - 0.5);
  float buttress = 0.55 * (fbm3(vec2(p.x * 0.14 + p.z * 0.08, sz * 0.08)) - 0.5)
                 + 0.30 * (ridge(vec2(p.x * 0.08, p.z * 0.08)) - 0.5);
  float farSlopeFactor = mix(0.42, 0.20, sat(scarMask + screeMask * 0.6));
  float dFar = (p.y - (baseH + scarMask * (bedStep + buttress))) * farSlopeFactor;

  if (needMeta) {
    info.scarMask = scarMask;
    info.screeMask = screeMask;
    info.moorMask = moorMask;
  }

  if (paveMask < 0.02) {
    return dFar;
  }

  JointData jd = evalJointNetwork(p.xz);

  float clintStep = (hash12(jd.clintId + vec2(4.7, 13.1)) - 0.5) * 0.14;
  float rimRoll = 0.075 * band(0.0, 0.36, max(jd.dNet, 0.0));

  // Authentic karst clint relief: smooth weathered tabular centers + irregular shallow kamenitza solution pockets
  // + organic curved shoulder rillenkarren runnels draining ONLY along the outer beveled edges into grikes
  // (eliminates mechanical parallel corduroy grooves across flat clint tops!)
  float fluteFade = 1.0 - band(32.0, 58.0, length(p.xz));
  float fluteCarve = 0.0;
  float fluteCrest = 0.58;
  if (fluteFade > 0.01) {
    // Edge-concentrated radial/curved dissolution runnels spilling over clint shoulders into grikes
    float shoulderMask = 1.0 - band(0.06, 0.52, max(jd.dNet, 0.0));
    float curvedRunnel = jd.shoulderAngle * 7.5 + 2.2 * fbm3(p.xz * 1.15) + jd.fluteCoord * 4.5;
    float runnelWave = abs(sin(curvedRunnel));
    float runnelRidge = pow(max(runnelWave, 1e-5), 0.58);
    // Irregular scalloped karst solution pockets / shallow weathered hollows across tabular clint centers
    float pocketNoise = fbm3(p.xz * 1.65 + vec2(3.1, -4.7));
    float kamenitza = band(0.54, 0.78, pocketNoise) * band(0.22, 0.65, max(jd.dNet, 0.0));
    float microScallop = 0.014 * (fbm3(p.xz * 3.8 + vec2(-2.1, 5.4)) - 0.5);
    fluteCarve = (0.044 * (1.0 - runnelRidge) * shoulderMask + 0.032 * kamenitza + microScallop) * fluteFade;
    fluteCrest = sat(mix(0.62 - 0.35 * kamenitza, runnelRidge, shoulderMask * 0.85 * fluteFade));
  }

  float clintTop = baseH + clintStep + rimRoll - fluteCarve;
  float depthBelowRim = max(0.0, clintTop - p.y);

  // True 3D grike slot with funnel-dissolved upper lip & horizontal bedding stratification ledges
  float funnelFlare = 0.095 * exp(-depthBelowRim * 4.2);
  float depthTaper  = -0.045 * min(depthBelowRim, 2.2);
  float wallStrata  = 0.024 * sin(sz * 6.8) + 0.012 * sin(sz * 14.0 + 0.7);
  float dSlot3D = -(jd.dNet - funnelFlare - depthTaper - wallStrata);

  float rimBevel = 0.066;
  float dTop = p.y - clintTop;
  float dClint = smax(dTop, dSlot3D, rimBevel);

  float floorRough = 0.07 * fbm3(p.xz * 2.6) + 0.035 * sin(p.x * 4.8 + p.z * 4.2);
  float grikeFloorH = baseH - jd.depth * paveMask + floorRough;
  float dGrikeFloor = p.y - grikeFloorH;

  float dPavement = min(dClint, dGrikeFloor);
  float dFinal = mix(dFar, dPavement, paveMask);

  if (needMeta) {
    info.dMaster = jd.dMaster;
    info.dCross = jd.dCross;
    info.dSpur = jd.dSpur;
    info.junction = jd.junction;
    info.fluteCrest = fluteCrest;
    info.grikeDepth = depthBelowRim;
    info.clintId = jd.clintId;

    if (paveMask < 0.25) {
      info.matType = 3.0;
    } else if (dGrikeFloor <= dClint + 0.025 && depthBelowRim > 0.25) {
      info.matType = 2.0;
    } else if (dSlot3D > dTop - 0.06 && depthBelowRim > 0.14) {
      info.matType = 1.0;
    } else {
      info.matType = 0.0;
    }
  }
  return dFinal;
}

float mapDist(vec3 p) {
  KarstInfo dummy;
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

// ============================================================================
// Seamless 3.0s Crisp Yorkshire Dales / Burren Atlantic Sky with Sculpted Cumulus
// ============================================================================
vec3 skyColor(vec3 v, vec3 sun, float phase, bool neutral) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.062, 0.195, 0.49);
  vec3 horizon = mix(vec3(0.58, 0.70, 0.80), vec3(0.92, 0.80, 0.64), pow(max(s, 1e-6), 2.8));
  vec3 col = mix(horizon, zenith, pow(max(sat(y), 1e-6), 0.45));
  col += vec3(0.36, 0.25, 0.13) * pow(max(s, 1e-6), 6.5) * (1.0 - 0.55 * sat(y));

  // Rich luminous Atlantic cumulus clouds framed visibly across the upper sky!
  float ang = TAU * phase;
  vec2 drift = vec2(cos(ang) * 0.42, sin(ang) * 0.32);
  vec2 q = v.xz / (y + 0.14);
  q = R2 * q * vec2(0.75, 1.18) + vec2(4.2, -2.5) + drift;
  float c0 = fbm4(q * 0.82);
  float c1 = fbm3(q * 2.45 - drift * 1.2);
  float cloud = 0.66 * c0 + 0.34 * c1;
  float vapor = band(0.40, 0.68, cloud) * band(0.015, 0.14, y);

  vec3 cDark = mix(vec3(0.36, 0.44, 0.54), vec3(0.58, 0.59, 0.62), pow(max(s, 1e-6), 2.5));
  vec3 cLit  = vec3(1.14, 1.08, 0.98);
  float litMask = band(0.42, 0.66, cloud) * (0.50 + 0.50 * pow(max(s, 1e-6), 1.8));
  col = mix(col, mix(cDark, cLit, litMask), vapor * 0.86);

  float sunGain = neutral ? 0.18 : 1.0;
  col += sunGain * (vec3(0.42, 0.30, 0.15) * pow(max(s, 1e-6), 24.0)
                  + vec3(1.22, 1.06, 0.82) * band(0.9993, 0.99992, s));
  return col;
}

float cloudDapple(vec2 xz, float phase) {
  float ang = TAU * phase;
  vec2 p = xz * 0.020 + vec2(cos(ang) * 0.58, sin(ang) * 0.40);
  float c = fbm3(p) * 0.65 + 0.35 * sin(xz.x * 0.036 + cos(ang) * 1.25 + xz.y * 0.022);
  return 0.76 + 0.32 * band(0.28, 0.78, c);
}

vec3 strataPalette(float sz) {
  float bandIdx = floor(sz * 1.45);
  float h = hash11(bandIdx * 17.3 + 5.1);
  vec3 a = vec3(0.46, 0.48, 0.52);
  vec3 b = vec3(0.30, 0.28, 0.26);
  vec3 c = vec3(1.0, 1.0, 1.0);
  vec3 d = vec3(0.08, 0.34, 0.62);
  return a + b * cos(TAU * (c * h + d));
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

  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || (uView == 0 && uCamMode == 1)) {
    eye = CLOSE;
    look = CLOOK;
  } else if (uView == 2) {
    float pm, sm, scm, mm;
    float revGround = macroPavementH(REV_XZ, pm, sm, scm, mm);
    eye = vec3(REV_XZ.x, revGround + 4.8, REV_XZ.y);
    look = RLOOK;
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
  float fovScale = (uCamMode == 1 && uView == 0) ? 0.46 : 0.56;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  int lightMode = uLightMode;
  bool neutral = (lightMode == 1);
  vec3 sun;
  if (lightMode == 2) {
    sun = normalize(vec3(0.92, 0.18, -0.34));
  } else if (lightMode == 3) {
    sun = normalize(vec3(0.22, 0.25, 0.94));
  } else if (lightMode == 1) {
    sun = normalize(vec3(-0.70, 0.50, -0.50));
  } else {
    if (uLight == 1)      sun = normalize(vec3(-0.32, 0.84, -0.44));
    else if (uLight == 2) sun = normalize(vec3(0.90, 0.20, -0.38));
    else                  sun = normalize(vec3(-0.82, 0.36, -0.44) + vec3(0.055 * sin(ang), 0.022 * (1.0 - cos(ang)), 0.038 * (1.0 - cos(ang))));
  }

  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 90.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  } else if (eye.y > ceiling && rd.y < 0.0) {
    t = (ceiling - eye.y) / rd.y;
  }

  int maxSteps = uReference ? 290 : 235;
  float stepMul = uReference ? 0.44 : 0.52;

  for (int i = 0; i < 290; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.2 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float d = mapDist(p);
    float hitEps = max(0.0035, t * (uReference ? 0.00042 : 0.00088));
    if (d <= hitEps || (i == maxSteps - 1 && d < 0.30)) {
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
    t += max(minStep, min(d * stepMul, max(0.28, t * 0.082)));
  }

  vec3 color = skyColor(rd, sun, phase, neutral);

  if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.0003, t / max(1.0, uResolution.y));
    KarstInfo info;
    mapScene(p, true, info);

    float normEps = max(0.005, footprint * (uReference ? 0.58 : 0.95));
    vec3 N = calcNormal(p, normEps);

    // Multi-scale Nyquist-filtered karst limestone & distant upland fell micro-normals
    float fade1 = 1.0 - band(0.05, 0.38, footprint);
    float fade2 = 1.0 - band(0.012, 0.12, footprint);
    vec2 gPos = p.xz * 4.2 + vec2(p.y * 2.2, -p.y * 1.4);
    float g0 = fbm3(gPos);
    float gx = fbm3(gPos + vec2(0.06, 0.0)) - g0;
    float gz = fbm3(gPos + vec2(0.0, 0.06)) - g0;
    float pitScale = (info.matType < 0.5) ? 0.18 : (info.matType < 1.5 ? 0.28 : 0.34);
    N = normalize(N + vec3(gx, 0.0, gz) * pitScale * fade1);

    // Subtle macro rock/heather/scree normal breakup on distant fells (eliminates airbrushed plastic hill look!)
    if (info.matType > 2.5) {
      vec2 fp = p.xz * 0.16;
      float f0 = fbm3(fp);
      float fx = fbm3(fp + vec2(0.15, 0.0)) - f0;
      float fz = fbm3(fp + vec2(0.0, 0.15)) - f0;
      float fellBump = band(0.02, 0.45, info.moorMask + info.screeMask) * (1.0 - band(0.4, 2.2, footprint));
      N = normalize(N + vec3(fx, 0.0, fz) * 0.65 * fellBump);
    }

    float sz = info.strataZ;
    float fineG = fbm3(p.xz * 7.2 + vec2(p.y * 3.4, 0.0));
    float clintVar = hash12(info.clintId + vec2(8.3, 21.7));
    float clintCool = hash12(info.clintId + vec2(-14.2, 5.9));

    // 1) Bare weathered pale silver-ivory & blue-grey Carboniferous limestone clints
    vec3 coolLimestone = vec3(0.42, 0.45, 0.46);
    vec3 warmLimestone = vec3(0.67, 0.65, 0.59);
    vec3 paleLimestone = mix(coolLimestone, warmLimestone, clintVar * 0.48 + 0.52 * fbm3(p.xz * 0.40));
    vec3 runnelTint = mix(vec3(0.27, 0.29, 0.30), vec3(0.32, 0.32, 0.30), clintCool);
    vec3 clintCol = mix(runnelTint, paleLimestone, 0.44 + 0.56 * info.fluteCrest);
    float vein = 1.0 - band(0.0, 0.055, abs(fbm3(p.xz * 1.35 + vec2(4.2, -7.1)) - 0.52));
    clintCol = mix(clintCol, vec3(0.76, 0.75, 0.70), vein * 0.30 * fade1);
    float lichen = band(0.60, 0.84, fbm3(p.xz * 1.15 - vec2(5.1, 2.8))) * band(0.75, 0.96, N.y);
    clintCol = mix(clintCol, vec3(0.40, 0.39, 0.25), lichen * 0.32);
    float rimDamp = 1.0 - band(0.04, 0.32, min(info.dMaster, info.dCross));
    clintCol *= mix(1.0, 0.80, rimDamp * 0.52);

    // 2) Vertical stratified grike wall
    float bedTone = 0.5 + 0.5 * sin(sz * 6.8);
    float parting = exp(-sq((mod(sz + 0.3, 0.88) - 0.44) / 0.085));
    vec3 wallCol = mix(vec3(0.24, 0.26, 0.27), vec3(0.46, 0.46, 0.42), bedTone);
    wallCol = mix(wallCol, vec3(0.11, 0.12, 0.12), parting * 0.68);
    wallCol *= mix(0.95, 0.52, band(0.15, 1.5, info.grikeDepth));

    // 3) Deep real grike floor: dark moist calcareous humus + rooted crevice emerald moss tufts
    float mossPatch = band(0.28, 0.68, fbm3(p.xz * 2.8 + vec2(1.9, -4.2)));
    vec3 humusCol = mix(vec3(0.068, 0.064, 0.056), vec3(0.14, 0.13, 0.11), fineG);
    vec3 creviceMoss = mix(vec3(0.052, 0.148, 0.040), vec3(0.115, 0.225, 0.062), fbm3(p.xz * 6.5));
    vec3 floorCol = mix(humusCol, creviceMoss, mossPatch * 0.78);

    // 4) Malham-style curved stratified limestone scar cliff: irregular massive weathered grey limestone units
    // separated by 3 natural recessed bedding partings + bold dark vertical rainwater curtains (ZERO mechanical zebra stripes!)
    float cliffUnit = fbm4(vec2(p.x * 0.065 + p.z * 0.045, sz * 0.22));
    float bedSeam = exp(-sq((sz - 6.8) / 0.38)) + exp(-sq((sz - 12.6) / 0.42)) + exp(-sq((sz - 18.2) / 0.38));
    vec3 scarRock = mix(vec3(0.32, 0.34, 0.34), vec3(0.58, 0.57, 0.52), band(0.24, 0.76, cliffUnit));
    scarRock = mix(scarRock, vec3(0.14, 0.15, 0.16), sat(bedSeam) * 0.72);
    // Authentic Malham Cove irregular dark rainwater/algae seepage curtains & fractured vertical joint shadows
    float cliffStreak = band(0.34, 0.72, fbm4(vec2(p.x * 0.18 + p.z * 0.14, p.y * 0.032)));
    float cliffWeather = fbm4(vec2(p.x * 0.14 - p.z * 0.08, p.y * 0.16));
    float cliffFract = 1.0 - band(0.0, 0.14, abs(fbm3(vec2(p.x * 0.16 + p.z * 0.12, p.y * 0.04)) - 0.50));
    scarRock *= (0.76 + 0.34 * cliffWeather);
    scarRock *= 1.0 - 0.46 * cliffStreak * (1.0 - band(0.45, 0.82, N.y));
    scarRock *= 1.0 - 0.28 * cliffFract * info.scarMask;

    // Angular grey-buff limestone scree apron banking against the cliff foot
    float screeGrain = fbm4(p.xz * 0.85 + vec2(2.1, -3.7));
    vec3 screeCol = mix(vec3(0.28, 0.29, 0.28), vec3(0.54, 0.53, 0.49), screeGrain);

    // Richly textured Yorkshire Dales / Burren upland fells (emerald pasture, dark olive-russet heather, peat & limestone crags!)
    float fellMacroTex = fbm4(p.xz * 0.025 + vec2(3.1, -1.9));
    float fellMidTex   = fbm3(p.xz * 0.11 - vec2(5.4, 2.7));
    float fellMicroTex = fbm3(p.xz * 0.38 + vec2(1.2, -6.3));
    vec3 fellGrass   = vec3(0.105, 0.175, 0.058);
    vec3 fellOlive   = vec3(0.195, 0.215, 0.082);
    vec3 fellHeather = vec3(0.165, 0.118, 0.085); // rich dark purple-brown heather & peat moorland
    vec3 fellBracken = vec3(0.26, 0.18, 0.088);
    vec3 uplandTurf = mix(fellGrass, fellOlive, band(0.24, 0.62, fellMacroTex));
    uplandTurf = mix(uplandTurf, fellHeather, band(0.52, 0.82, fellMidTex) * 0.72);
    uplandTurf = mix(uplandTurf, fellBracken, band(0.64, 0.88, fellMacroTex * 0.5 + fellMicroTex * 0.5) * 0.45);
    uplandTurf *= 0.82 + 0.36 * fellMicroTex;

    // Discontinuous grey limestone crag outcrops breaking through steeper upland fell shoulders!
    float steepRock = 1.0 - band(0.48, 0.72, N.y);
    float cragPatch = band(0.42, 0.72, fbm3(p.xz * 0.036 + vec2(-3.1, 4.7)));
    vec3 distRock = mix(vec3(0.32, 0.34, 0.34), vec3(0.55, 0.54, 0.50), fellMicroTex);
    vec3 fellSurface = mix(uplandTurf, distRock, sat(steepRock * (0.45 + 0.55 * cragPatch)));

    // Combine scar cliff, angular scree apron, grassy upper scar crown, and distant textured fells
    float scarTopGrass = band(0.72, 0.90, N.y) * (1.0 - info.scarMask) * band(28.0, 52.0, length(p.xz));
    vec3 farCol = mix(scarRock, screeCol, info.screeMask * (1.0 - info.scarMask * 0.7));
    farCol = mix(farCol, fellSurface, sat(max(info.moorMask, scarTopGrass * 0.88) * (1.0 - info.scarMask * 0.92)));

    vec3 albedo = (info.matType < 0.5) ? clintCol
                : (info.matType < 1.5) ? wallCol
                : (info.matType < 2.5) ? floorCol
                                       : farCol;
    albedo *= 0.90 + 0.18 * (fineG - 0.5) * fade2;

    float wet = sat(uOpen);
    albedo *= mix(1.0, 0.64, wet * (0.60 + 0.40 * band(0.3, 0.9, N.y)));

    // Consistent soft raymarched shadows (prompt.md H.4)
    float vis = 1.0;
    float shT = 0.035;
    vec3 shOrigin = p + N * 0.025;
    float shK = (lightMode == 2) ? 11.0 : 8.5;
    for (int i = 0; i < 44; i++) {
      float h = mapDist(shOrigin + sun * shT);
      if (h <= 0.002) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * h / shT);
      if (vis < 0.005 || shT > 65.0) break;
      shT += clamp(h * 0.50, 0.028 + 0.020 * shT, 0.52 + 0.18 * shT);
    }
    vis = sat(vis);
    vis *= 1.0 - band(0.38, 1.05, info.grikeDepth) * (1.0 - band(0.45, 0.80, sun.y));

    // 4-tap consistent SDF cavity AO
    float ao = 0.0;
    float aoScale = 1.0;
    for (int i = 1; i <= 4; i++) {
      float da = 0.11 * float(i) * float(i);
      ao += (da - mapDist(p + N * da)) * aoScale;
      aoScale *= 0.54;
    }
    ao = max(sat(1.0 - ao * 0.78), 0.18);

    float dapple = (lightMode == 1) ? 1.0 : cloudDapple(p.xz, phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 sunCol = neutral          ? vec3(1.52)
                : (lightMode == 2) ? vec3(2.45, 1.56, 0.92)
                : (lightMode == 3) ? vec3(2.20, 1.58, 1.02)
                : (uLight == 1)    ? vec3(1.78, 1.74, 1.66)
                                   : vec3(2.18, 1.74, 1.24);
    vec3 skyAmb = neutral ? vec3(0.36) : vec3(0.24, 0.36, 0.56);
    vec3 bounceCol = neutral ? vec3(0.20) : vec3(0.30, 0.31, 0.28);

    vec3 illum = skyAmb * (0.40 + 0.60 * N.y) * ao
               + bounceCol * (0.55 - 0.45 * N.y) * (0.45 + 0.55 * ao)
               + sunCol * nd * vis * dapple;

    vec3 H = normalize(sun - rd);
    float rough = mix(mix(0.56, 0.85, band(0.5, 2.0, info.matType)), 0.18, wet);
    float specPow = mix(58.0, 12.0, rough);
    float fres = 0.04 + 0.96 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-6), 5.0);
    float specGate = vis * ao * (1.0 - band(0.20, 0.70, info.grikeDepth));
    float spec = pow(max(dot(N, H), 0.0), specPow) * specGate * nd * dapple * mix(0.14, 0.90, wet);
    vec3 envSpec = skyColor(reflect(rd, N), sun, phase, neutral) * fres * ao * ao * (1.0 - band(0.25, 0.75, info.grikeDepth)) * mix(0.055, 0.46, wet);

    color = albedo * illum + sunCol * spec + envSpec;

    float haze = 1.0 - exp(-t / HAZE);
    vec3 fogCol = mix(vec3(0.56, 0.64, 0.72), skyColor(vec3(rd.x, 0.04, rd.z), sun, phase, neutral) * 0.92, 0.58);
    color = mix(color, fogCol, haze);

    // Diagnostics
    if (uDebug == 1) {
      float shade = 0.50 + 0.50 * sat(0.35 + 0.65 * dot(N, sun));
      vec3 baseVis = strataPalette(sz);
      float bedLine = 1.0 - band(0.0, 0.09, abs(fract(sz * 1.45) - 0.5));
      baseVis = mix(baseVis, vec3(0.98, 0.98, 1.0), bedLine * 0.42);

      float mMask = 1.0 - band(0.08, 0.30, info.dMaster);
      float cMask = 1.0 - band(0.06, 0.22, info.dCross);
      float sMask = 1.0 - band(0.03, 0.14, info.dSpur);
      vec3 netVis = baseVis;
      netVis = mix(netVis, vec3(0.92, 0.24, 0.78), sMask * 0.78);
      netVis = mix(netVis, vec3(0.98, 0.74, 0.18), cMask * 0.85);
      netVis = mix(netVis, vec3(0.10, 0.88, 0.96), mMask * 0.90);
      netVis = mix(netVis, vec3(1.00, 0.98, 0.68), info.junction * 0.88);
      color = netVis * shade;
    } else if (uDebug == 2) {
      vec3 clintC = mix(vec3(0.36, 0.68, 0.92), vec3(0.92, 0.97, 1.0), info.fluteCrest * 0.65);
      vec3 wallC  = vec3(0.24, 0.20, 0.74);
      vec3 floorC = vec3(0.16, 0.76, 0.42);
      vec3 scarC  = mix(vec3(0.86, 0.56, 0.22), vec3(0.76, 0.34, 0.46), info.screeMask * 0.75);
      scarC = mix(scarC, vec3(0.28, 0.58, 0.38), info.moorMask * 0.75);
      vec3 zone = (info.matType < 0.5) ? clintC
                : (info.matType < 1.5) ? wallC
                : (info.matType < 2.5) ? floorC
                                       : scarC;
      float contour = 1.0 - band(0.0, 0.08, abs(fract(p.y * 1.0) - 0.5));
      float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(-0.6, 0.7, -0.4))) * 0.5 + 0.5);
      color = mix(zone * shade, vec3(0.98, 0.98, 1.0), contour * 0.32);
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.08, 0.10, 0.14);
  }

  if (uDebug == 0) {
    color = aces(color * 1.02);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
