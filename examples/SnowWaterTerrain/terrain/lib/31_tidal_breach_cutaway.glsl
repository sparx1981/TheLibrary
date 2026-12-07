#version 300 es
// Study 31: Tidal Breach Cutaway & Sluice Weir
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-terrain-lib-31-tidal-breach-cutaway
// Hash and noise helpers: integer bit-mix hash (inletHash) and David Hoskins Hash without Sine (MIT).
// ACES fitted transform by Stephen Hill, published in Baking Lab (MIT).
// Tetrahedral SDF normals after Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
//
// 3D geological and hydraulic cutaway specimen (X in [-24, 24], Z in [0, 16], cut face at Z = 0)
// sliced longitudinally through a sinuous tidal salt-marsh inlet and ashlar masonry sluice weir.
// Exposes four subsurface strata (basal marine clay, permeable fluvial sand/gravel, tidal silt/peat,
// and Spartina root-mat marsh turf), ashlar stone weir & cutoff wall, and steel sluice gate with
// guides and twin rising screw stems.
//
// Standard uniforms (renders a balanced hero frame when only uResolution is supplied):
//   uResolution : framebuffer dimensions in pixels
//   uTime       : elapsed seconds (3.0 s seamless loop; hero sampled at t = 1.2)
//   uOpen       : 0.0 = active tidal breach cutaway (open sluice, rushing bore wave, meniscus
//                       waterline, continuous phreatic saturation curve, scoured plunge pool,
//                       turbid suspended-sediment plume, and prograding foreset sandbar lobe)
//                 1.0 = closed-gate zero-state fixture (unmodified canonical inletBed(p), closed
//                       steel gate seated on sill, static upstream headwater, dry downstream channel)
//   uLightMode  : 0 = Hero coastal estuary sun, 1 = Neutral Grayscale (strict R == G == B),
//                 2 = Low-angle Grazing, 3 = Backlit
//   uCamMode    : 0 = Hero 3/4 cutaway framing, 1 = ~2.5x Macro close-up on sluice sill, meniscus
//                 waterline, saturation line, and sediment front
//   uTide       : optional tidal stage offset in [-1, 1] (default 0.0)
//   uDebug      : 0 = final shaded image, 1 = surface normals, 2 = water/saturation/sediment mask

precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
uniform float uTide;
uniform int uDebug;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 140.0;

const vec3 BLOCK_MIN = vec3(-24.0, -5.20, 0.0);
const vec3 BLOCK_MAX = vec3( 24.0,  4.40, 16.0);

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

// ---------------------------------------------------------------------------
// Canonical inlet terrain bed function over X in [-24, 24], Z in [-16, 16]
// ---------------------------------------------------------------------------
float inletHash(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)) + 4096) * uvec2(1597334677u, 3812015801u);
    uint n = (q.x ^ q.y) * 1597334677u;
    n ^= n >> 16u;
    return float(n) * (1.0 / 4294967295.0);
}

float inletNoise(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(inletHash(i), inletHash(i + vec2(1.0, 0.0)), f.x),
               mix(inletHash(i + vec2(0.0, 1.0)), inletHash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float inletFbm(vec2 p) {
    const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);
    return 0.54 * inletNoise(p) + 0.27 * inletNoise(R * p * 2.03 + 17.0)
         + 0.13 * inletNoise(p * 4.19 - 8.0) + 0.06 * inletNoise(R * p * 8.37);
}

float inletCenterZ(float x) {
    float s = smoothstep(2.0, 10.0, abs(x));
    return s * (2.6 * sin(0.14 * x) + 1.15 * sin(0.27 * x + 0.7));
}

float inletBed(vec2 p) {
    float zc = inletCenterZ(p.x);
    float distC = abs(p.y - zc);
    float halfW = mix(3.2, 4.1 + 0.65 * sin(0.12 * p.x), smoothstep(1.8, 7.0, abs(p.x)));
    float bank = smoothstep(halfW * 0.55, halfW * 1.45, distC);
    float levee = smoothstep(8.2, 13.8, abs(p.y));
    float slope = mix(-0.68, 0.18, clamp((p.x + 24.0) / 48.0, 0.0, 1.0));
    float channelFloor = slope - 0.34 * (1.0 - bank);
    float marshFlat = 0.24 + 0.42 * bank + 0.78 * levee;
    float micro = (inletFbm(p * 0.22) - 0.5) * 0.18 * (0.35 + 0.65 * bank);
    float bed = mix(channelFloor, marshFlat, bank) + micro;
    float weirX = 1.0 - smoothstep(1.2, 2.3, abs(p.x));
    float opening = 1.0 - smoothstep(2.6, 3.5, abs(p.y));
    float sill = -0.36;
    float abutment = 1.65;
    float structure = mix(abutment, sill, opening);
    return mix(bed, structure, weirX);
}

// ---------------------------------------------------------------------------
// Additional procedural helpers (David Hoskins hash + Quilez SDF primitives)
// ---------------------------------------------------------------------------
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

float roundSpeck(vec2 p, float density, float rad) {
    vec2 ip = floor(p);
    vec2 fp = p - ip;
    float h = hash12(ip);
    vec2 ctr = 0.24 + 0.52 * hash22(ip + vec2(17.3, 9.1));
    float d = length(fp - ctr);
    return smoothstep(rad, rad * 0.25, d) * smoothstep(1.0 - density, 1.0 - density + 0.08, h);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdTorusY(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}

vec2 rayBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + sign(rd + 1e-12) * 1e-8);
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tMin = min(t0, t1);
    vec3 tMax = max(t0, t1);
    float tEnter = max(max(tMin.x, tMin.y), tMin.z);
    float tExit  = min(min(tMax.x, tMax.y), tMax.z);
    return vec2(tEnter, tExit);
}

float loopPhase() {
    return fract(max(uTime, 0.0) / 3.0);
}

float breachActive() {
    return 1.0 - sat(uOpen);
}

// ---------------------------------------------------------------------------
// Sediment front morphology: scour pool + foreset sandbar lobe (uOpen = 0)
// Returns vec2(deltaBedY, barThickness)
// ---------------------------------------------------------------------------
vec2 sedimentDelta(vec2 p) {
    float isOpen = breachActive();
    if (isOpen < 0.001) return vec2(0.0);

    float zc = inletCenterZ(p.x);
    float distC = abs(p.y - zc);
    float chanMask = 1.0 - smoothstep(1.9, 4.1, distC);
    float morphScale = smoothstep(0.08, 0.90, isOpen);
    float barFrontX = mix(-5.5, -11.4, morphScale);

    // Scoured plunge pool immediately downstream of masonry apron (X in [-1.9, -6.9])
    float scourX = smoothstep(-1.75, -2.55, p.x) * (1.0 - smoothstep(-5.4, -7.2, p.x));
    float scourShape = exp(-sq((p.x + 3.85) / 1.85));
    float scour = -0.68 * (0.45 + 0.55 * scourShape) * scourX * chanMask;
    scour *= 0.86 + 0.14 * inletFbm(p * 0.65 + vec2(3.1, 1.7));

    // Prograding foreset sandbar lobe downstream of scour (advances with uOpen -> 0)
    float barMask = 1.0 - smoothstep(2.4, 5.2, abs(p.y - max(zc, -1.5)));
    float barUp = smoothstep(-5.8, -8.2, p.x);
    float barFront = 1.0 - smoothstep(barFrontX, barFrontX - 1.4, p.x);
    float barRidge = 0.80 + 0.20 * sin((p.x + 0.25 * (p.y - zc)) * 3.8);
    float bar = 0.48 * barUp * barFront * barMask * barRidge;
    bar *= 0.85 + 0.25 * inletFbm(p * 0.85 + vec2(11.0, 4.2));

    return vec2((scour + bar) * morphScale, bar * morphScale);
}

float evalBed(vec2 p) {
    return inletBed(p) + sedimentDelta(p).x;
}

// ---------------------------------------------------------------------------
// Water surface height & meniscus profile
// Returns -99.0 where channel is dry (e.g. downstream when uOpen == 1.0)
// ---------------------------------------------------------------------------
float waterHeightRaw(vec2 p, float phase) {
    float isOpen = breachActive();
    float tideBias = 0.16 * clamp(uTide, -1.0, 1.0);
    float headY = 0.62 + tideBias;

    // Closed-gate fixture (uOpen = 1.0): static headwater behind gate, dry downstream
    if (isOpen < 0.001) {
        if (p.x > 0.14) {
            return headY;
        }
        return -99.0;
    }

    // Active breach (uOpen = 0.0): drawdown over sill -> supercritical jet -> bore roller
    float headPulse = 0.025 * sin(TAU * phase);
    float upY = headY + headPulse;

    // Smooth drawdown from X = +4.8 down to supercritical throat at X = -1.6
    float drawT = smoothstep(4.8, -1.7, p.x);
    float throatY = 0.06 + 0.5 * tideBias + 0.02 * sin(TAU * phase - 1.2);
    float preJumpY = mix(upY, throatY, pow(drawT, 1.35));

    // Supercritical plunge into hydraulic jump / tidal bore roller around X in [-4.8, -9.8]
    float jumpRise = smoothstep(-3.8, -6.6, p.x);
    float boreCrest = 0.36 + 0.45 * tideBias
                    + 0.175 * sin(TAU * phase - p.x * 0.78)
                    + 0.075 * cos(2.0 * TAU * phase + p.x * 1.45);
    // Downstream tail tapers along channel slope, remaining inside incised banks
    float tailSlope = mix(0.28, -0.46, smoothstep(-7.5, -24.0, p.x)) + 0.35 * tideBias;
    float boreWave = 0.088 * sin(TAU * phase - p.x * 1.35 + 0.45 * p.y)
                   * smoothstep(-24.0, -5.0, p.x);
    float downY = mix(preJumpY, mix(boreCrest, tailSlope, smoothstep(-6.8, -13.5, p.x)) + boreWave, jumpRise);

    // Capillary & turbulent wavelets in active breach flow
    float ripple = 0.042 * isOpen * sin(p.x * 4.4 - TAU * phase * 2.0 + 1.8 * inletNoise(p * 0.55))
                 * smoothstep(10.0, -2.0, p.x);
    downY += ripple;

    // Blend cleanly with closed-gate state when 0 < uOpen < 1 (advancing bore tongue)
    if (isOpen < 0.999) {
        if (p.x > 0.14) {
            return mix(headY, downY, isOpen);
        }
        float boreFrontX = mix(-1.8, -26.5, smoothstep(0.05, 0.92, isOpen));
        if (p.x < boreFrontX - 1.5) return -99.0;
        float frontDrop = smoothstep(boreFrontX - 1.2, boreFrontX + 2.4, p.x);
        float tongueY = mix(evalBed(p) - 0.18, downY, frontDrop);
        return mix(-99.0, tongueY, smoothstep(0.03, 0.14, isOpen));
    }
    return downY;
}

float evalWater(vec2 p) {
    float phase = loopPhase();
    float w = waterHeightRaw(p, phase);
    if (w < -50.0) return w;
    // Crisp capillary meniscus hugging the front cut glass face (Z = 0)
    float meniscus = 0.052 * exp(-max(p.y, 0.0) / 0.095);
    // Meniscus hugging the closed gate face (X = 0.14)
    float gateMen = (1.0 - breachActive()) * 0.042 * exp(-max(p.x - 0.14, 0.0) / 0.08);
    return w + meniscus + gateMen;
}

// ---------------------------------------------------------------------------
// Phreatic / capillary saturation surface satY(vec2 p)
// Continuous across the cutaway from headwater under weir cutoff into downstream
// ---------------------------------------------------------------------------
float evalSaturation(vec2 p) {
    float isOpen = breachActive();
    float tideBias = 0.14 * clamp(uTide, -1.0, 1.0);
    float headSat = 0.66 + tideBias;

    // Steady seepage curve under closed gate (uOpen = 1.0): drops steeply around cutoff wall
    float closedDrop = smoothstep(2.0, -2.4, p.x);
    float closedDown = mix(-1.68, -2.65, smoothstep(-2.4, -18.0, p.x)) + 0.22 * tideBias;
    float closedSat = mix(headSat, closedDown, closedDrop);

    // Active breach delayed phreatic curve (uOpen = 0.0):
    // Drops through the masonry cutoff wall, rises slightly under the scoured plunge pool,
    // and lags ~0.6-1.0 m BELOW the prograding foreset sandbar & bore, leaving a crisp
    // unsaturated golden-buff vadose sand/silt lens between surface water and capillary fringe.
    float cutoffDrop = smoothstep(2.2, -1.6, p.x);
    float poolHump = 0.28 * exp(-sq((p.x + 3.8) / 2.1));
    float downPhreatic = mix(-1.05, -2.15, smoothstep(-4.5, -24.0, p.x)) + poolHump + 0.24 * tideBias;
    float activeSat = mix(headSat, downPhreatic, cutoffDrop);

    // Subtle infiltration advance with gate opening progression
    float frontReach = mix(-2.2, -25.0, smoothstep(0.08, 0.95, isOpen));
    float infilAdvance = smoothstep(frontReach - 2.0, frontReach + 4.0, p.x);
    float s = mix(closedSat, mix(closedSat, activeSat, infilAdvance), isOpen);

    // Slight natural lateral rise toward saturated marsh peat banks
    float zc = inletCenterZ(p.x);
    float bankDist = abs(p.y - zc);
    s += 0.14 * smoothstep(2.6, 9.0, bankDist) * (0.35 + 0.65 * isOpen);
    return s;
}

// ---------------------------------------------------------------------------
// Steel sluice gate, guide frames, bridge beam & twin rising screw stems SDF
// Returns vec2(dist, matId) where matId: 10 = steel gate/frame, 11 = stainless stem/wheel
// ---------------------------------------------------------------------------
vec2 sluiceGateSDF(vec3 p) {
    // Bounding fast-reject outside weir headworks region
    if (abs(p.x) > 1.8 || p.z > 4.2 || p.y < -0.5) {
        return vec2(max(max(abs(p.x) - 1.2, p.z - 3.6), -0.5 - p.y) + 0.2, 10.0);
    }

    float isOpen = breachActive();
    float gateBottom = mix(-0.36, 1.08, isOpen); // seated on -0.36 sill when uOpen=1.0; open at +1.08 when uOpen=0.0
    float gateHeight = 1.92;
    float gateCenterY = gateBottom + 0.5 * gateHeight;

    // Steel sluice leaf spanning Z in [-0.1, 2.72] (cut cleanly at Z = 0)
    vec3 pg = p - vec3(0.0, gateCenterY, 1.32);
    float dLeaf = sdBox(pg, vec3(0.11, 0.5 * gateHeight, 1.38));

    // Horizontal steel stiffener ribs on downstream face (X = -0.14)
    float ribY = mod(p.y - gateBottom + 0.24, 0.48) - 0.24;
    float dRibs = sdBox(vec3(p.x + 0.16, ribY, p.z - 1.32), vec3(0.07, 0.036, 1.32));
    dRibs = max(dRibs, abs(p.y - gateCenterY) - (0.5 * gateHeight - 0.08));
    float dGate = min(dLeaf, dRibs);

    // Side guide channel frame embedded in abutment face (Z = 2.75)
    float dGuide = sdBox(p - vec3(0.0, 1.25, 2.78), vec3(0.24, 1.72, 0.16));
    // Rear guide slot groove
    float dSlot = sdBox(p - vec3(0.0, 1.20, 2.66), vec3(0.14, 1.65, 0.12));
    dGuide = max(dGuide, -dSlot * 0.5);

    // Overhead steel headworks gantry beam spanning Z = 0..3.15 at Y = 2.68
    float dBeam = sdBox(p - vec3(0.0, 2.72, 1.50), vec3(0.30, 0.18, 1.62));
    float dCap  = sdBox(p - vec3(0.0, 2.94, 2.78), vec3(0.36, 0.12, 0.28));
    float dSteel = min(dGate, min(dGuide, min(dBeam, dCap)));

    // Twin rising stainless-steel screw stem & handwheel at (X=0, Z=1.42) — intact behind Z=0 cut
    float stemTop = gateBottom + gateHeight + 1.15;
    float stemMid = 0.5 * (gateBottom + gateHeight + stemTop);
    float dStem = sdCylinderY(p - vec3(0.0, stemMid, 1.42), 0.055, 0.5 * (stemTop - gateBottom - gateHeight) + 0.1);
    float dCollar = sdCylinderY(p - vec3(0.0, 2.94, 1.42), 0.13, 0.10);
    float dWheelRim = sdTorusY(p - vec3(0.0, 3.12, 1.42), vec2(0.34, 0.032));
    float dSpoke1 = sdBox(p - vec3(0.0, 3.12, 1.42), vec3(0.34, 0.02, 0.022));
    float dSpoke2 = sdBox(p - vec3(0.0, 3.12, 1.42), vec3(0.022, 0.02, 0.34));
    float dStemAll = min(dStem, min(dCollar, min(dWheelRim, min(dSpoke1, dSpoke2))));

    if (dStemAll < dSteel) return vec2(dStemAll, 11.0);
    return vec2(dSteel, 10.0);
}

// ---------------------------------------------------------------------------
// Combined solid SDF inside cutaway block
// ---------------------------------------------------------------------------
vec2 mapSolid(vec3 p) {
    float bedH = evalBed(p.xz);
    float dBed = (p.y - bedH) * 0.65;

    // Subtle stone masonry sill step + buried riprap apron toe blocks (exposed when scoured)
    if (abs(p.x) < 2.8 && abs(p.z) < 3.6) {
        float dApron = sdBox(p - vec3(-1.35, -0.48, 0.0), vec3(0.92, 0.11, 2.90));
        dBed = min(dBed, dApron);
        if (breachActive() > 0.05 && p.x < -1.85 && p.x > -2.65 && p.z > -0.1 && p.z < 2.5) {
            float rip1 = length(p - vec3(-2.18, -0.62, 0.55)) - 0.22;
            float rip2 = length(p - vec3(-2.28, -0.70, 1.35)) - 0.25;
            float rip3 = length(p - vec3(-2.12, -0.58, 2.05)) - 0.20;
            float ripBump = 0.04 * (inletNoise(p.xz * 7.0) - 0.5);
            dBed = min(dBed, min(rip1, min(rip2, rip3)) + ripBump);
        }
    }

    vec2 g = sluiceGateSDF(p);
    if (g.x < dBed) return g;
    return vec2(dBed, 1.0);
}

float mapSolidDist(vec3 p) {
    return mapSolid(p).x;
}

vec3 calcSolidNormal(vec3 p, float t) {
    float eps = max(0.0025, 0.00045 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapSolidDist(p + k.xyy * eps) +
        k.yyx * mapSolidDist(p + k.yyx * eps) +
        k.yxy * mapSolidDist(p + k.yxy * eps) +
        k.xxx * mapSolidDist(p + k.xxx * eps)
    );
}

// ---------------------------------------------------------------------------
// Lighting, Sky, & ACES Filmic Transform (Stephen Hill fit)
// ---------------------------------------------------------------------------
vec3 aces(vec3 x) {
    const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
    const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
    vec3 v = m1 * x;
    vec3 a = v * (v + 0.0245786) - 0.000090537;
    vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
    return clamp(m2 * (a / b), 0.0, 1.0);
}

vec3 sunDirection() {
    if (uLightMode == 1) return normalize(vec3(0.45, 0.72, -0.52));
    if (uLightMode == 2) return normalize(vec3(-0.95, 0.12, -0.28));
    if (uLightMode == 3) return normalize(vec3(-0.32, 0.28, 0.90));
    return normalize(vec3(0.55, 0.48, -0.68));
}

vec3 skyEnv(vec3 rd, vec3 sun) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float y = clamp(rd.y, -0.2, 1.0);
    float s = max(dot(rd, sun), 0.0);

    vec3 zenith  = mix(vec3(0.11, 0.24, 0.42), vec3(0.24), neutral);
    vec3 horiz   = mix(mix(vec3(0.60, 0.68, 0.75), vec3(0.95, 0.76, 0.56), pow(s, 2.2)),
                       vec3(0.48), neutral);
    if (uLightMode == 2) {
        zenith = vec3(0.09, 0.16, 0.30);
        horiz  = mix(vec3(0.48, 0.52, 0.58), vec3(1.05, 0.68, 0.36), pow(s, 1.8));
    } else if (uLightMode == 3) {
        zenith = vec3(0.08, 0.15, 0.28);
        horiz  = mix(vec3(0.42, 0.50, 0.60), vec3(1.12, 0.86, 0.58), pow(s, 2.0));
    }

    vec3 c = mix(horiz, zenith, pow(sat(y), 0.52));
    // Soft coastal cloud wisps above horizon
    if (y > 0.01) {
        vec2 q = rd.xz / (y + 0.12);
        float cl = inletFbm(q * 0.42 + vec2(4.0, 9.0));
        float vapor = smoothstep(0.48, 0.74, cl) * smoothstep(0.01, 0.18, y);
        vec3 clCol = mix(vec3(0.76, 0.79, 0.82), vec3(0.60), neutral)
                   + mix(vec3(0.32, 0.22, 0.12), vec3(0.16), neutral) * pow(s, 3.0);
        c = mix(c, clCol, vapor * 0.55);
    }
    // Lower studio gradient below horizon
    c = mix(mix(vec3(0.09, 0.11, 0.13), vec3(0.12), neutral), c, smoothstep(-0.18, 0.02, rd.y));
    c += mix(vec3(0.55, 0.38, 0.18), vec3(0.28), neutral) * pow(s, 12.0);
    return c;
}

float softShadow(vec3 p, vec3 l) {
    float res = 1.0;
    float t = 0.08;
    for (int i = 0; i < 32; i++) {
        vec3 q = p + l * t;
        if (q.x < -24.2 || q.x > 24.2 || q.z < -0.2 || q.z > 16.2 || q.y > 4.6) break;
        float h = mapSolidDist(q);
        res = min(res, clamp(8.0 * h / max(t, 1e-4), 0.05, 1.0));
        if (res < 0.055) break;
        t += clamp(h * 0.75, 0.04, 0.48);
    }
    return res;
}

// ---------------------------------------------------------------------------
// Material shading for cutaway cross-section walls, terrain surface, and gate
// ---------------------------------------------------------------------------
float masonryJoint(vec3 p) {
    // Ashlar stone courses around weir (|X| < 2.25)
    float courseH = 0.38;
    float row = floor(p.y / courseH);
    float fy = abs(fract(p.y / courseH) - 0.5);
    float along = (abs(p.z) < 0.08) ? p.x : (p.x + p.z);
    float blockW = 0.78;
    float fx = abs(fract((along + 0.5 * mod(row, 2.0) * blockW) / blockW) - 0.5);
    float jY = 1.0 - smoothstep(0.43, 0.49, fy);
    float jX = 1.0 - smoothstep(0.45, 0.495, fx);
    return 1.0 - jY * jX;
}

// Returns vec4(albedo.rgb, roughness) and outputs tweaked normal + saturation factor
vec4 shadeCutawayFace(vec3 p, inout vec3 N, out float satFactor, out float isMasonry) {
    float bedH = evalBed(p.xz);
    float preBed = inletBed(p.xz);
    float barThick = sedimentDelta(p.xz).y;
    float satH = evalSaturation(p.xz);
    float wH = evalWater(p.xz);

    // Delayed subsurface phreatic saturation + thin surface infiltration skin beneath active water
    float deepSat = smoothstep(satH + 0.16, satH - 0.06, p.y);
    float surfWet = (wH > bedH - 0.02) ? smoothstep(bedH - 0.10, bedH - 0.01, p.y) : 0.0;
    satFactor = max(deepSat, surfWet * 0.85);
    float capillaryBand = exp(-sq((p.y - satH) / 0.068));

    // Check if inside ashlar masonry weir & deep cutoff key-wall (crisp block-aligned edges)
    float courseH = 0.38;
    float rowIdx = floor(p.y / courseH);
    float rowStagger = 0.22 * (mod(rowIdx, 2.0) - 0.5);
    float inWeirBody = (1.0 - smoothstep(1.52, 1.58, abs(p.x - rowStagger * 0.35)))
                     * smoothstep(-2.32, -2.26, p.y);
    float inCutoff   = (1.0 - smoothstep(0.74, 0.80, abs(p.x)))
                     * smoothstep(-3.06, -3.00, p.y);
    float inApron    = smoothstep(-2.30, -2.24, p.x) * (1.0 - smoothstep(-0.45, -0.39, p.x))
                     * smoothstep(-0.76, -0.70, p.y) * (1.0 - smoothstep(2.85, 2.95, abs(p.z)));
    isMasonry = max(max(inWeirBody, inCutoff), inApron);

    // Geological strata elevations (gently warped horizontally for natural bedding)
    float warp = 0.16 * (inletFbm(p.xz * 0.16 + vec2(0.0, p.x * 0.03)) - 0.5);
    float clayTop = -2.35 + warp;
    float sandTop = -0.95 + 0.8 * warp;

    // 1. Heterolithic basal marine clay + wavy pale-buff sandy-silt flaser laminae
    float varve = inletNoise(vec2(p.x * 0.6, p.y * 14.0));
    float flaser = smoothstep(0.55, 0.85, sin(p.y * 19.0 + 3.2 * inletNoise(p.xy * 0.85)));
    vec3 clayDry = mix(vec3(0.24, 0.27, 0.31), vec3(0.32, 0.35, 0.37), varve);
    clayDry = mix(clayDry, vec3(0.46, 0.42, 0.34), flaser * 0.42);
    vec3 clayWet = clayDry * vec3(0.50, 0.52, 0.54);
    vec3 clayCol = mix(clayDry, clayWet, deepSat);

    // 2. Lower permeable fluvial sand & basal scour gravel lag (warm golden-buff -> dark damp umber)
    float grain = inletFbm(vec2(p.x * 2.8, p.y * 7.5));
    float gravelBase = roundSpeck(vec2(p.x * 4.2, p.y * 5.0), 0.38, 0.38)
                     * smoothstep(clayTop + 0.72, clayTop + 0.05, p.y);
    float scourLag = roundSpeck(vec2(p.x * 5.8, p.y * 6.5), 0.48, 0.36)
                   * smoothstep(-0.90, -1.35, bedH) * smoothstep(bedH - 0.32, bedH - 0.01, p.y);
    float gravel = max(gravelBase, scourLag);
    vec3 sandDry = mix(vec3(0.60, 0.50, 0.33), vec3(0.72, 0.61, 0.42), grain);
    sandDry = mix(sandDry, vec3(0.28, 0.25, 0.23), gravel * 0.72);
    vec3 sandWet = sandDry * vec3(0.30, 0.26, 0.21);
    vec3 sandCol = mix(sandDry, sandWet, satFactor);

    // 3. Upper heterolithic tidal silt & organic marsh mud couplets
    float lam = inletFbm(vec2(p.x * 1.6, p.y * 13.0));
    float mudCouplet = smoothstep(0.48, 0.82, sin(p.y * 24.0 + 1.8 * inletNoise(p.xy * 1.4)));
    vec3 siltDry = mix(vec3(0.44, 0.37, 0.26), vec3(0.56, 0.48, 0.35), lam);
    siltDry = mix(siltDry, vec3(0.29, 0.25, 0.20), mudCouplet * 0.45);
    vec3 siltWet = siltDry * vec3(0.32, 0.28, 0.23);
    vec3 siltCol = mix(siltDry, siltWet, satFactor);

    // Blend strata cleanly
    vec3 strataCol = mix(clayCol, sandCol, smoothstep(clayTop - 0.08, clayTop + 0.08, p.y));
    strataCol = mix(strataCol, siltCol, smoothstep(sandTop - 0.10, sandTop + 0.10, p.y));

    // Root-mat marsh turf cap beneath Spartina sward (preBed > 0.20)
    float marshMask = smoothstep(0.18, 0.55, preBed);
    float rootMat = smoothstep(bedH - 0.20, bedH - 0.04, p.y) * marshMask;
    float rootFibre = inletFbm(vec2(p.x * 7.0, p.y * 16.0));
    vec3 rootCol = mix(vec3(0.14, 0.10, 0.06), vec3(0.26, 0.19, 0.10), rootFibre)
                 * mix(1.0, 0.55, satFactor);
    strataCol = mix(strataCol, rootCol, rootMat * 0.88);

    // Prograding foreset sandbar wedge (uOpen = 0): crisp ~22 deg dipping foreset cross-beds
    float foresetBump = 0.0;
    if (barThick > 0.005) {
        float inBar = smoothstep(preBed - 0.025, preBed + 0.025, p.y);
        float phaseBed = (p.x * 0.46 + p.y * 0.89) * 32.0 + 2.6 * inletNoise(p.xy * 2.4);
        float foreset = smoothstep(-0.6, 0.75, sin(phaseBed));
        float heavyMineral = pow(0.5 - 0.5 * cos(phaseBed * 1.0), 3.0);
        float fineBed = inletFbm(vec2(p.x * 3.8 + p.y * 5.2, p.y * 16.0));
        vec3 barCol = mix(vec3(0.46, 0.35, 0.21), vec3(0.78, 0.66, 0.44), foreset * 0.75 + 0.20 * fineBed);
        barCol = mix(barCol, vec3(0.24, 0.19, 0.13), heavyMineral * 0.48);
        // Keep internal foreset wedge bright vadose golden-buff except thin top wetted skin
        float barSat = max(deepSat, surfWet * 0.72 * smoothstep(bedH - 0.07, bedH - 0.01, p.y));
        barCol *= mix(1.0, 0.48, barSat);
        // Crisp dark organic horizon right at the buried pre-breach bed contact
        float unconf = exp(-sq((p.y - preBed) / 0.024)) * smoothstep(0.02, 0.09, barThick);
        strataCol = mix(strataCol, barCol, inBar);
        strataCol = mix(strataCol, vec3(0.11, 0.08, 0.05), unconf * 0.85);
        foresetBump = inBar * (foreset - 0.5) * 0.55;
    }

    // Crisp capillary mineral-dampness line along phreatic surface satH (porous strata only)
    float phreaticLine = capillaryBand * (1.0 - isMasonry * 0.75) * smoothstep(bedH - 0.04, bedH - 0.16, p.y);
    strataCol *= 1.0 - 0.48 * phreaticLine;

    // Ashlar stone masonry weir & cutoff wall shading
    float joint = masonryJoint(p);
    float stoneVar = hash12(floor(vec2((abs(p.z) < 0.08 ? p.x : p.x + p.z) / 0.78, p.y / 0.38)));
    vec3 stoneDry = mix(vec3(0.44, 0.43, 0.40), vec3(0.56, 0.53, 0.48), stoneVar)
                  * (0.85 + 0.15 * inletFbm(p.xy * 3.5));
    stoneDry = mix(stoneDry, vec3(0.18, 0.17, 0.16), joint * 0.84);
    vec3 stoneCol = mix(stoneDry, stoneDry * vec3(0.46, 0.47, 0.45), deepSat * 0.85);

    vec3 albedo = mix(strataCol, stoneCol, isMasonry);

    // Cut-face subtle relief normal perturbation (strata laminae + cross-beds + masonry joints)
    vec3 nShift = vec3(0.0);
    if (abs(p.z) < 0.05) {
        float bump = mix(varve * 0.3 + grain * 0.35 + flaser * 0.25 + foresetBump, -joint * 0.9, isMasonry);
        float bumpX = mix(inletNoise(vec2((p.x + 0.03) * 2.8, p.y * 7.5)) * 0.35,
                          -masonryJoint(p + vec3(0.03, 0.0, 0.0)) * 0.9, isMasonry);
        float bumpY = mix(inletNoise(vec2(p.x * 2.8, (p.y + 0.03) * 7.5)) * 0.35,
                          -masonryJoint(p + vec3(0.0, 0.03, 0.0)) * 0.9, isMasonry);
        nShift = vec3((bump - bumpX) * 1.5, (bump - bumpY) * 1.5, 0.0);
    }
    N = normalize(N + nShift);

    float rough = mix(0.86, 0.19, satFactor * (1.0 - isMasonry * 0.5));
    return vec4(albedo, rough);
}

vec4 shadeTerrainTop(vec3 p, float matId, inout vec3 N, out float satFactor) {
    if (matId > 9.5) {
        // Steel sluice gate / gantry (10) or stainless screw stem / handwheel (11)
        satFactor = 0.0;
        if (matId > 10.5) {
            float thread = 0.5 + 0.5 * sin(p.y * 62.0);
            N = normalize(N + vec3(0.0, 0.18 * cos(p.y * 62.0), 0.0) * smoothstep(2.6, 2.8, p.y));
            return vec4(mix(vec3(0.56, 0.58, 0.61), vec3(0.74, 0.76, 0.79), thread), 0.18);
        }
        float rust = smoothstep(0.52, 0.82, inletFbm(p.yz * 3.0 + vec2(p.x * 3.0, 0.0)));
        float waterlineRust = smoothstep(0.65, -0.35, p.y) * 0.45;
        float rivet = roundSpeck(vec2(p.z * 7.5, p.y * 7.5), 0.35, 0.28);
        vec3 steel = mix(vec3(0.22, 0.26, 0.30), vec3(0.36, 0.18, 0.10), sat(rust * 0.55 + waterlineRust));
        steel = mix(steel, vec3(0.42, 0.46, 0.50), rivet * 0.40);
        return vec4(steel, 0.28);
    }

    float bedH = evalBed(p.xz);
    float preBed = inletBed(p.xz);
    float barThick = sedimentDelta(p.xz).y;
    float satH = evalSaturation(p.xz);
    float wH = evalWater(p.xz);
    float surfWet = (wH > bedH - 0.02) ? 1.0 : 0.0;
    satFactor = max(smoothstep(satH + 0.20, satH - 0.06, p.y), surfWet * 0.90);

    // Ashlar weir sill, coping stones & moss-weathered mortar joints
    float weirX = 1.0 - smoothstep(1.2, 2.3, abs(p.x));
    float joint = masonryJoint(p);
    float stoneVar = hash12(floor(vec2((p.x + p.z) / 0.78, p.y / 0.38)));
    vec3 stone = mix(vec3(0.44, 0.42, 0.39), vec3(0.56, 0.53, 0.47), stoneVar);
    // Coping bevel contrast along top of abutment walls
    float coping = smoothstep(1.42, 1.62, p.y);
    stone = mix(stone, vec3(0.58, 0.56, 0.52), coping * 0.45);
    float mortarMoss = joint * smoothstep(0.35, 0.75, inletFbm(p.xz * 2.5));
    stone = mix(stone, vec3(0.16, 0.16, 0.14), joint * 0.78);
    stone = mix(stone, vec3(0.14, 0.22, 0.08), mortarMoss * 0.55);
    // Green tidal algae film near sill waterline & riprap boulders
    float algae = smoothstep(0.25, -0.55, p.y) * smoothstep(0.42, 0.74, inletFbm(p.xz * 2.2));
    stone = mix(stone, vec3(0.13, 0.20, 0.09), algae * 0.58 * satFactor);
    stone *= mix(1.0, 0.54, satFactor * 0.75);

    // Marsh vegetation: Spartina tussock clumps, glasswort & tidal wrack line
    float f = inletFbm(p.xz * 1.6);
    float tussock = inletFbm(p.xz * 5.5);
    float grass = smoothstep(0.34, 0.70, preBed + 0.14 * (f - 0.5)) * (1.0 - weirX);
    float wrack = inletFbm(p.xz * 0.26);
    vec3 cordgrass = mix(vec3(0.09, 0.16, 0.045), vec3(0.44, 0.34, 0.10), wrack * 0.7 + 0.35 * tussock);
    vec3 glasswort = vec3(0.30, 0.12, 0.055);
    vec3 sward = mix(cordgrass, glasswort, smoothstep(0.56, 0.80, inletFbm(p.xz * 0.12 + 4.0)) * 0.48);
    // Tidal wrack / dried reed line along high-water bank shoulder
    float wrackLine = exp(-sq((preBed - 0.46) / 0.075)) * smoothstep(0.35, 0.72, inletFbm(p.xz * 2.8));
    sward = mix(sward, vec3(0.24, 0.18, 0.11), wrackLine * 0.52);
    float blades = (inletNoise(vec2(p.x + 0.4 * p.z, p.z) * vec2(32.0, 8.5)) - 0.5) * 0.55;
    sward *= 1.0 + blades * grass;

    // Channel mud, drainage rills, basal gravel lag & rippled foreset sandbar
    float rills = sin((p.z - inletCenterZ(p.x)) * 4.5 + 3.0 * inletFbm(p.xz * 0.8));
    float cobble = roundSpeck(p.xz * 4.5, 0.45, 0.38) * smoothstep(-0.88, -1.38, bedH);
    vec3 mudDry = mix(vec3(0.36, 0.30, 0.22), vec3(0.48, 0.40, 0.29), f + 0.12 * rills);
    if (barThick > 0.01) {
        float rip = 0.5 + 0.5 * sin(p.x * 5.2 + 1.8 * inletNoise(p.xz * 1.4));
        vec3 barSand = mix(vec3(0.54, 0.44, 0.27), vec3(0.70, 0.58, 0.36), rip * 0.65 + 0.2);
        mudDry = mix(mudDry, barSand, smoothstep(0.01, 0.08, barThick));
    }
    mudDry = mix(mudDry, vec3(0.25, 0.23, 0.20), cobble * 0.78);
    vec3 mud = mix(mudDry, mudDry * vec3(0.38, 0.35, 0.31), satFactor);

    vec3 natCol = mix(mud, sward, grass);
    float riprapZone = (breachActive() > 0.05 && p.x < -1.85 && p.x > -2.65 && abs(p.z) < 2.6) ? 1.0 : 0.0;
    vec3 albedo = mix(natCol, stone, max(weirX, riprapZone * 0.85));

    // Tussock/rill/masonry micro-bump
    float bump = (inletNoise(p.xz * 5.5) * 0.8 + tussock * 0.35 * grass) * (1.0 - weirX) - joint * 0.52 * weirX;
    float bumpX = (inletNoise((p.xz + vec2(0.04, 0.0)) * 5.5) * 0.8) * (1.0 - weirX);
    float bumpZ = (inletNoise((p.xz + vec2(0.0, 0.04)) * 5.5) * 0.8) * (1.0 - weirX);
    N = normalize(N + vec3(bump - bumpX, 0.0, bump - bumpZ) * 0.52);

    float rough = mix(mix(0.84, 0.18, satFactor), 0.78, grass);
    rough = mix(rough, 0.70, weirX);
    return vec4(albedo, rough);
}

vec3 lightSolid(vec3 p, vec3 N, vec3 V, vec4 mat, float satFactor, float shadow) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    vec3 sun = sunDirection();
    vec3 sunCol = mix(vec3(2.35, 1.88, 1.32), vec3(1.90), neutral);
    if (uLightMode == 2) sunCol = mix(vec3(2.55, 1.62, 0.86), vec3(1.95), neutral);
    if (uLightMode == 3) sunCol = mix(vec3(2.20, 1.75, 1.25), vec3(1.85), neutral);

    vec3 skyAmb = mix(vec3(0.28, 0.36, 0.46), vec3(0.36), neutral);
    vec3 groundBounce = mix(vec3(0.11, 0.10, 0.08), vec3(0.11), neutral);

    float ndl = max(dot(N, sun), 0.0);
    float skyFill = 0.52 + 0.48 * N.y;
    vec3 illum = skyAmb * skyFill + groundBounce * (0.5 - 0.5 * N.y) + sunCol * ndl * shadow;

    // Specular sheen (wet mud, cut damp strata, steel gate)
    vec3 H = normalize(sun + V);
    float rough = clamp(mat.a, 0.12, 0.95);
    float shin = mix(64.0, 8.0, rough);
    float fres = 0.04 + 0.90 * pow(1.0 - max(dot(N, V), 0.0), 5.0);
    float spec = pow(max(dot(N, H), 0.0), shin) * (0.15 + 0.85 * (1.0 - rough));
    vec3 envRefl = skyEnv(reflect(-V, N), sun) * fres * (1.0 - rough) * 0.55;

    return mat.rgb * illum + sunCol * spec * fres * shadow * 0.55 + envRefl;
}

// ---------------------------------------------------------------------------
// Suspended-sediment plume density inside the active breach water column
// Returns vec2(turbidity, foamMask)
// ---------------------------------------------------------------------------
vec2 sedimentPlume(vec3 p, float phase) {
    float isOpen = breachActive();
    if (isOpen < 0.001) return vec2(0.0);

    float zc = inletCenterZ(p.x);
    float distC = abs(p.z - zc); // lateral channel confinement in Z
    float chanMask = 1.0 - smoothstep(1.8, 4.3, distC);

    // Seamless 2-phase domain-warped swirling eddies flowing downstream (-X)
    float p0 = phase;
    float p1 = fract(phase + 0.5);
    float w0 = 1.0 - abs(2.0 * p0 - 1.0);
    float w1 = 1.0 - w0;

    float swirl = 1.2 * (inletFbm(vec2(p.x * 0.45, p.y * 0.9)) - 0.5);
    vec3 q0 = vec3(p.x * 0.82 + p0 * 7.5, p.y * 2.1 - p0 * 1.8 + swirl, p.z * 0.78);
    vec3 q1 = vec3(p.x * 0.82 + p1 * 7.5, p.y * 2.1 - p1 * 1.8 + swirl, p.z * 0.78);
    float n0 = inletFbm(q0.xy + vec2(0.0, q0.z * 1.4));
    float n1 = inletFbm(q1.xy + vec2(0.0, q1.z * 1.4));
    float eddyCurl = smoothstep(0.36, 0.76, n0 * w0 + n1 * w1);

    // Concentrated downstream of sill (X in [-1.5, -18.5]), leaving translucent windows to scour bed
    float boreReach = mix(-2.0, -21.0, smoothstep(0.05, 0.92, isOpen));
    float plumeZone = smoothstep(-0.8, -2.5, p.x) * (1.0 - smoothstep(boreReach + 4.0, boreReach, p.x));
    float boreBoost = 1.0 + 1.25 * exp(-sq((p.x + 6.5) / 2.6));
    float bedH = evalBed(p.xz);
    float heightFade = exp(-max(p.y - bedH, 0.0) * 0.65);
    float plume = plumeZone * boreBoost * chanMask * (0.08 + 1.15 * eddyCurl) * heightFade * isOpen;

    // Bore crest & downstream wake whitewater foam streaks advecting seamlessly
    float foamStreak = inletFbm(vec2(p.x * 1.15 + p0 * 6.8, p.z * 2.5)) * w0
                     + inletFbm(vec2(p.x * 1.15 + p1 * 6.8, p.z * 2.5)) * w1;
    float boreFoam = (exp(-sq((p.x + 6.0 + 0.95 * sin(TAU * phase)) / 2.3)) * 0.95
                   +  smoothstep(-1.8, -4.5, p.x) * (1.0 - smoothstep(-14.0, -22.0, p.x)) * 0.62)
                   * chanMask * isOpen * smoothstep(0.38, 0.70, foamStreak);
    return vec2(sat(plume), sat(boreFoam));
}

// ---------------------------------------------------------------------------
// Underwater volume + refracted bed trace (from entry point pIn along refracted ray rdW)
// ---------------------------------------------------------------------------
vec3 traceUnderwater(vec3 pIn, vec3 rdW, vec3 sun, float phase, bool fromCutFace) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float isOpen = breachActive();

    // March inside Z >= 0, X in [-24, 24] until hitting bed/gate or exiting block
    float t = 0.015;
    float tPrev = 0.0;
    float hitT = -1.0;
    float hitMat = 1.0;
    vec3 hitP = pIn;

    vec3 accumLight = vec3(0.0);
    float transmittance = 1.0;
    float maxDist = 14.0;

    // Base clear estuarine water vs turbid ochre sediment plume
    vec3 clearAbsorb = mix(vec3(0.62, 0.24, 0.20), vec3(0.32), neutral);
    vec3 sedScatCol  = mix(vec3(0.56, 0.41, 0.22), vec3(0.42), neutral);
    vec3 clearScat   = mix(vec3(0.08, 0.26, 0.25), vec3(0.18), neutral);

    for (int i = 0; i < 42; i++) {
        vec3 q = pIn + rdW * t;
        if (q.z < -0.02 || q.z > 16.0 || abs(q.x) > 24.0 || q.y < BLOCK_MIN.y) {
            break;
        }
        vec2 s = mapSolid(q);
        if (s.x < 0.008) {
            // 4-step bisection for crisp submerged bed / sill / gate intersection
            float lo = tPrev, hi = t;
            for (int b = 0; b < 4; b++) {
                float mid = 0.5 * (lo + hi);
                if (mapSolidDist(pIn + rdW * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            hitT = hi;
            hitP = pIn + rdW * hitT;
            hitMat = mapSolid(hitP).y;
            break;
        }
        float stepL = clamp(s.x * 0.55, 0.035, 0.28);
        vec2 plume = sedimentPlume(q, phase);
        float sedDens = plume.x;

        vec3 sigmaT = clearAbsorb + sedDens * vec3(0.55, 0.72, 1.05);
        vec3 stepAtten = exp(-sigmaT * stepL);
        float phaseHG = 0.65 + 0.55 * pow(max(dot(rdW, sun), 0.0), 2.0);
        vec3 inScatter = mix(clearScat, sedScatCol, sat(sedDens * 1.35))
                       * (0.45 + 0.80 * phaseHG) * (0.24 + 1.35 * sedDens);
        accumLight += transmittance * (1.0 - stepAtten) * inScatter / max(sigmaT, vec3(0.05));
        transmittance *= dot(stepAtten, vec3(0.3333));
        if (transmittance < 0.02) break;

        tPrev = t;
        t += stepL;
        if (t > maxDist) break;
    }

    vec3 bgCol = clearScat * 0.55;
    if (hitT > 0.0) {
        vec3 N = calcSolidNormal(hitP, hitT + 4.0);
        float satF = 1.0;
        vec4 mat = shadeTerrainTop(hitP, hitMat, N, satF);
        float sh = softShadow(hitP + N * 0.03, sun);
        bgCol = lightSolid(hitP, N, -rdW, mat, satF, sh);
        // Animated submerged caustic shimmer across clear headwater & shallow bore margins
        float caust = pow(0.5 + 0.5 * sin(hitP.x * 3.1 + hitP.z * 2.7 - TAU * phase), 4.0)
                    * pow(0.5 + 0.5 * cos(hitP.x * 2.3 - hitP.z * 3.4 + TAU * phase), 3.0);
        float caustMask = 1.0 - 0.75 * sedimentPlume(hitP, phase).x;
        bgCol += mix(vec3(0.14, 0.22, 0.18), vec3(0.16), neutral) * caust * sh * caustMask;
    }

    // Add gentle turquoise tint when looking straight into the cut water glass wall
    vec3 res = accumLight + transmittance * bgCol;
    if (fromCutFace) {
        res = mix(res, mix(vec3(0.11, 0.25, 0.24), vec3(0.20), neutral), 0.12);
    }
    return res;
}

// ---------------------------------------------------------------------------
// Water surface normal (ripples + bore crest slope)
// ---------------------------------------------------------------------------
vec3 waterSurfaceNormal(vec2 xz, float phase) {
    float e = 0.04;
    float hC = waterHeightRaw(xz, phase);
    float hX = waterHeightRaw(xz + vec2(e, 0.0), phase);
    float hZ = waterHeightRaw(xz + vec2(0.0, e), phase);

    // High-frequency seamless dual-phase capillary ripples
    float p0 = phase;
    float p1 = fract(phase + 0.5);
    float w0 = 1.0 - abs(2.0 * p0 - 1.0);
    float w1 = 1.0 - w0;
    float isOpen = breachActive();
    vec2 flow = vec2(p0 * 7.5 * isOpen, 0.0);
    vec2 flow1 = vec2(p1 * 7.5 * isOpen, 0.0);
    float rC = inletNoise(xz * 2.2 + flow) * w0 + inletNoise(xz * 2.2 + flow1) * w1;
    float rX = inletNoise((xz + vec2(e, 0.0)) * 2.2 + flow) * w0 + inletNoise((xz + vec2(e, 0.0)) * 2.2 + flow1) * w1;
    float rZ = inletNoise((xz + vec2(0.0, e)) * 2.2 + flow) * w0 + inletNoise((xz + vec2(0.0, e)) * 2.2 + flow1) * w1;

    float ripAmp = mix(0.010, 0.095, isOpen);
    float dx = (hX - hC) / e + ripAmp * (rX - rC) / e;
    float dz = (hZ - hC) / e + ripAmp * (rZ - rC) / e;
    return normalize(vec3(-dx, 1.0, -dz));
}

// ---------------------------------------------------------------------------
// Ground studio plinth (Y = -5.22) so specimen is cleanly grounded
// ---------------------------------------------------------------------------
vec3 shadePlinth(vec3 p, vec3 rd, vec3 sun) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    // Soft shadow footprint of the 48x16 cutaway block onto Y = -5.22
    vec2 dBox = abs(p.xz - vec2(0.0, 8.0)) - vec2(24.0, 8.0);
    float distToBlock = length(max(dBox, 0.0));
    float contactAO = smoothstep(-0.2, 3.2, distToBlock);

    vec2 shift = -sun.xz / max(sun.y, 0.18) * 1.8;
    vec2 dSh = abs((p.xz - shift) - vec2(0.0, 8.0)) - vec2(24.0, 8.0);
    float castSh = smoothstep(-0.4, 2.8, length(max(dSh, 0.0)));

    float tex = inletFbm(p.xz * 0.45);
    vec3 baseCol = mix(vec3(0.065, 0.075, 0.088), vec3(0.085), neutral) * (0.88 + 0.24 * tex);
    vec3 lit = baseCol * (0.35 + 0.65 * (0.28 + 0.72 * contactAO) * (0.38 + 0.62 * castSh));
    float fres = 0.03 + 0.22 * pow(1.0 - max(-rd.y, 0.0), 4.0);
    lit = mix(lit, skyEnv(reflect(rd, vec3(0.0, 1.0, 0.0)), sun) * 0.42, fres);
    float distFade = exp(-max(length(p.xz) - 28.0, 0.0) * 0.035);
    return mix(skyEnv(rd, sun), lit, distFade);
}

// ---------------------------------------------------------------------------
// Main entry point
// ---------------------------------------------------------------------------
void main() {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (2.0 * gl_FragCoord.xy - res) / res.y;

    // Camera framing: 0 = Hero 3/4 cutaway, 1 = ~2.5x Macro close-up
    vec3 ro = vec3(-20.2, 9.2, -20.6);
    vec3 ta = vec3(-2.2, -2.3, 5.5);
    float fl = 1.50;
    if (uCamMode == 1) {
        ro = vec3(-4.6, 1.55, -13.0);
        ta = vec3(-3.0, -0.45, 1.8);
        fl = 1.90;
    }

    vec3 fwd = normalize(ta - ro);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    vec3 rd = normalize(fwd * fl + uv.x * right + uv.y * up);

    vec3 sun = sunDirection();
    float phase = loopPhase();
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;

    vec3 color = skyEnv(rd, sun);
    float hitDist = FAR;

    // Analytical studio plinth intersection at Y = -5.22
    if (rd.y < -0.001) {
        float tPlinth = (-5.22 - ro.y) / rd.y;
        if (tPlinth > 0.0 && tPlinth < FAR) {
            vec3 pPlinth = ro + tPlinth * rd;
            color = shadePlinth(pPlinth, rd, sun);
            hitDist = tPlinth;
        }
    }

    // Ray-box intersection with the cutaway specimen [BLOCK_MIN, BLOCK_MAX]
    vec2 boxT = rayBox(ro, rd, BLOCK_MIN, BLOCK_MAX);
    float tStart = max(0.0, boxT.x);
    float tEnd   = min(boxT.y, hitDist);

    if (tStart < tEnd) {
        vec3 pEnter = ro + tStart * rd;

        // Determine outer cut-face normal at box entry
        vec3 boxN = vec3(0.0, 0.0, -1.0);
        if (abs(pEnter.z - BLOCK_MIN.z) < 0.005) boxN = vec3(0.0, 0.0, -1.0);
        else if (abs(pEnter.z - BLOCK_MAX.z) < 0.005) boxN = vec3(0.0, 0.0, 1.0);
        else if (abs(pEnter.x - BLOCK_MIN.x) < 0.005) boxN = vec3(-1.0, 0.0, 0.0);
        else if (abs(pEnter.x - BLOCK_MAX.x) < 0.005) boxN = vec3(1.0, 0.0, 0.0);
        else if (abs(pEnter.y - BLOCK_MIN.y) < 0.005) boxN = vec3(0.0, -1.0, 0.0);
        else boxN = vec3(0.0, 1.0, 0.0);

        vec2 sEnter = mapSolid(pEnter);
        float wEnter = evalWater(pEnter.xz);

        if (sEnter.x <= 0.002) {
            // Direct hit on solid cutaway wall (strata, masonry cutoff, or sliced steel gate)
            if (sEnter.y > 9.5) {
                float satF = 0.0;
                vec4 mat = shadeTerrainTop(pEnter, sEnter.y, boxN, satF);
                float sh = softShadow(pEnter + boxN * 0.03, sun);
                color = lightSolid(pEnter, boxN, -rd, mat, satF, sh);
            } else {
                float satF = 0.0, isMas = 0.0;
                vec3 N = boxN;
                vec4 mat = shadeCutawayFace(pEnter, N, satF, isMas);
                float sh = softShadow(pEnter + boxN * 0.03, sun);
                color = lightSolid(pEnter, N, -rd, mat, satF, sh);
                if (uDebug == 1) color = N * 0.5 + 0.5;
                if (uDebug == 2) color = vec3(sedimentDelta(pEnter.xz).y * 2.5, satF, 0.0);
            }
        } else if (pEnter.y <= wEnter && pEnter.y > evalBed(pEnter.xz)) {
            // Direct hit on the cut-face water column (translucent glass section at Z = 0 or X = +-24)
            vec3 rdW = refract(rd, boxN, 1.0 / 1.333);
            if (length(rdW) < 0.01) rdW = rd;
            vec3 waterCol = traceUnderwater(pEnter, normalize(rdW), sun, phase, true);

            // Crisp capillary meniscus rim along the top of the cut-face water column
            float menDist = abs(wEnter - pEnter.y);
            float menRim = exp(-sq(menDist / 0.032));
            float fres = 0.05 + 0.85 * pow(1.0 - max(dot(-rd, boxN), 0.0), 5.0);
            vec3 refl = skyEnv(reflect(rd, boxN), sun);
            color = mix(waterCol, refl, fres * 0.35);
            vec3 menCol = mix(vec3(0.68, 0.88, 0.86), vec3(0.80), neutral);
            color = mix(color, menCol, menRim * 0.58);
            if (uDebug == 1) color = boxN * 0.5 + 0.5;
            if (uDebug == 2) color = vec3(sedimentPlume(pEnter, phase).x, 0.0, 1.0);
        } else {
            // Ray enters air inside block bounds: march to solid terrain/gate or top water surface
            float t = tStart + 0.005;
            float tPrev = tStart;
            int hitType = 0; // 1 = solid, 2 = water surface
            float hitMat = 1.0;
            vec3 hitP = pEnter;

            for (int i = 0; i < 240; i++) {
                vec3 p = ro + t * rd;
                vec2 s = mapSolid(p);
                float wY = evalWater(p.xz);
                float dWat = p.y - wY;
                float dMin = min(s.x, dWat);
                float hitEps = max(0.0022, 0.00025 * t);

                if (dMin < hitEps) {
                    // 5-step binary bisection between tPrev and t
                    float lo = tPrev, hi = t;
                    for (int b = 0; b < 5; b++) {
                        float mid = 0.5 * (lo + hi);
                        vec3 pm = ro + mid * rd;
                        float dm = min(mapSolidDist(pm), pm.y - evalWater(pm.xz));
                        if (dm < 0.0) hi = mid;
                        else lo = mid;
                    }
                    hitP = ro + hi * rd;
                    vec2 sHit = mapSolid(hitP);
                    float wHit = evalWater(hitP.xz);
                    if (sHit.x <= (hitP.y - wHit) + 0.004) {
                        hitType = 1;
                        hitMat = sHit.y;
                    } else {
                        hitType = 2;
                    }
                    break;
                }

                tPrev = t;
                float stepGain = (abs(p.x) > 2.0 && p.y > wY + 0.08) ? 0.72 : 0.48;
                t += clamp(dMin * stepGain, 0.001, 0.85);
                if (t > tEnd) break;
            }

            if (hitType == 1) {
                vec3 N = calcSolidNormal(hitP, t);
                float satF = 0.0;
                vec4 mat = shadeTerrainTop(hitP, hitMat, N, satF);
                float sh = softShadow(hitP + N * 0.03, sun);
                color = lightSolid(hitP, N, -rd, mat, satF, sh);
                if (uDebug == 1) color = N * 0.5 + 0.5;
                if (uDebug == 2) color = vec3(sedimentDelta(hitP.xz).y * 2.5, satF, 0.0);
            } else if (hitType == 2) {
                vec3 Nw = waterSurfaceNormal(hitP.xz, phase);
                vec3 rdW = refract(rd, Nw, 1.0 / 1.333);
                if (length(rdW) < 0.01) rdW = rd;
                vec3 underCol = traceUnderwater(hitP, normalize(rdW), sun, phase, false);
                vec3 refl = skyEnv(reflect(rd, Nw), sun);
                float fres = 0.04 + 0.92 * pow(1.0 - max(dot(-rd, Nw), 0.0), 5.0);
                float shW = softShadow(hitP + vec3(0.0, 0.05, 0.0), sun);
                vec3 waterCol = mix(underCol, refl * (0.72 + 0.28 * shW), fres);

                // Sun specular sparkle + hydraulic-jump bore foam
                vec3 H = normalize(sun - rd);
                float spec = pow(max(dot(Nw, H), 0.0), 420.0) * shW;
                vec3 sunSpec = mix(vec3(2.2, 1.8, 1.25), vec3(1.8), neutral);
                waterCol += sunSpec * spec * 1.1;

                vec2 plume = sedimentPlume(hitP, phase);
                vec3 foamCol = mix(vec3(0.74, 0.76, 0.74), vec3(0.75), neutral);
                waterCol = mix(waterCol, foamCol * (0.55 + 0.45 * shW), plume.y * 0.72);

                color = waterCol;
                if (uDebug == 1) color = Nw * 0.5 + 0.5;
                if (uDebug == 2) color = vec3(plume.x, 0.0, 1.0);
            }
        }
    }

    if (uDebug == 0) {
        color = aces(color * 1.04);
    }
    color = pow(max(color, vec3(0.0)), vec3(1.0 / 2.2));

    // Strict R == G == B guarantee in uLightMode == 1 (Neutral Grayscale)
    if (uLightMode == 1) {
        float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
        color = vec3(luma);
    }

    fragColor = vec4(sat(color), 1.0);
}
