#version 300 es
// Frost flowers on sea ice: 3D feathery 60-degree dendritic ice crystal rosettes
// nucleated across flat dark young nilas sea ice, with glistening capillary brine
// skim halos, translucent saline lower stems, deeply serrated crystalline plumes,
// and low-lying Arctic frost vapor.
// Standard uniforms: uResolution, uTime, uOpen, uLightMode, uCamMode.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 48.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

float safeAtan(float y, float x) {
    return (abs(x) + abs(y) > 1e-6) ? atan(y, x) : 0.0;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// Hash without Sine (adapted from David Hoskins)
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i);
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

// Rotated multi-octave FBM (eliminates axis-aligned lattice artifacts)
float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    const mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    p = m * p;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.07 + vec2(13.7, 29.3);
        a *= 0.5;
    }
    return s;
}

float triWave(float x) {
    return abs(fract(x) * 2.0 - 1.0);
}

// -----------------------------------------------------------------------------
// Flat Glossy Young Nilas Sea Ice & Natural Clustered Rosette Layout
// -----------------------------------------------------------------------------
float nilasHeight(vec2 xz) {
    // Young nilas sea ice is remarkably flat with only millimeter-scale frozen tension undulation
    float h = 0.0022 * sin(xz.x * 0.9 + xz.y * 0.55) * cos(xz.y * 0.72 - 0.4);
    h += 0.0014 * (fbm2(xz * 1.3 + vec2(1.7, -2.3)) - 0.5);
    return h;
}

// Organically clustered frost flowers (natural clumping along sea-ice roughness lines)
const int NUM_FLOWERS = 12;
vec4 getFlowerSpec(int idx) {
    if (idx == 0)  return vec4(-0.04,  0.02, 1.18, 1.17); // Dominant hero rosette
    if (idx == 1)  return vec4( 0.24,  0.22, 0.70, 2.41); // Tightly merged sibling tuft
    if (idx == 2)  return vec4(-0.34,  0.19, 0.62, 3.87); // Companion tuft on left flank
    if (idx == 3)  return vec4( 0.78,  0.16, 0.94, 5.13); // Right cluster main
    if (idx == 4)  return vec4( 0.98,  0.34, 0.56, 6.62); // Right cluster satellite
    if (idx == 5)  return vec4(-0.86,  0.38, 0.92, 7.95); // Left cluster main
    if (idx == 6)  return vec4( 0.46, -0.52, 0.78, 9.31); // Foreground right
    if (idx == 7)  return vec4(-0.56, -0.46, 0.68, 10.8); // Foreground left
    if (idx == 8)  return vec4(-0.10,  0.96, 0.88, 12.2); // Mid-back center
    if (idx == 9)  return vec4( 1.28,  1.02, 0.84, 13.9); // Mid-right
    if (idx == 10) return vec4(-1.32,  1.12, 0.86, 15.1); // Mid-left
    return                vec4( 0.36,  1.78, 0.96, 16.7); // Back focal accent
}

float brineHaloField(vec2 xz) {
    float h = 0.0;
    for (int i = 0; i < NUM_FLOWERS; i++) {
        vec4 fs = getFlowerSpec(i);
        vec2 d = xz - fs.xy;
        float r = 0.34 * fs.z;
        h = max(h, exp(-dot(d, d) / max(r * r, 1e-4)));
    }
    return sat(h);
}

// -----------------------------------------------------------------------------
// Feathery 60-Degree Dendritic Frost-Crystal Plume SDF
// -----------------------------------------------------------------------------
float dendriticTierSDF(
    vec3 q,
    float nPetals,
    float tiltAngle,
    float frondLen,
    float frondWid,
    float frondThick,
    float yawOffset,
    float seed,
    float growth
) {
    float ang = safeAtan(q.z, q.x) + yawOffset;
    float sector = TAU / nPetals;
    float id = floor(ang / sector + 0.5);
    float localAng = ang - id * sector;

    float h1 = hash11(id * 13.7 + seed * 5.3);
    float h2 = hash11(id * 29.1 + seed * 9.7);
    float h3 = hash11(id * 41.3 + seed * 3.1);
    float h4 = hash11(id * 53.9 + seed * 7.1);

    float radXZ = length(q.xz);
    float rAxis = radXZ * cos(localAng);
    float tAxis = radXZ * sin(localAng);

    // Slight crystalline roll/cant of each dendritic blade
    float roll = (h3 - 0.5) * 0.58;
    vec2 rolled = rot2(roll) * vec2(tAxis, q.y);
    float vRoll = rolled.x;
    float yRoll = rolled.y;

    // Seamless 3.0s Arctic breeze micro-tremor on finest feather tips
    float phase = fract(uTime / 3.0);
    float quiver = 0.015 * sin(TAU * phase + seed * 3.1 + id * 1.9);
    float pitch = tiltAngle + (h1 - 0.5) * 0.28 + quiver;
    float cp = cos(pitch), sp = sin(pitch);

    float u = rAxis * cp + yRoll * sp;
    float w = -rAxis * sp + yRoll * cp;

    float effLen = frondLen * (0.72 + 0.46 * h2) * growth;
    float uNorm = clamp(u / max(effLen, 1e-4), 0.0, 1.0);

    // Gentle outward feather arch
    w -= (0.045 + 0.03 * h4) * effLen * uNorm * uNorm;
    float v = vRoll - 0.032 * effLen * (h1 - 0.5) * uNorm * uNorm;
    float av = abs(v);

    // True 60-degree hexagonal dendritic side-branching lattice:
    // Primary pinnae + delicate secondary sub-needles branching at 60 deg (cot 60 = 0.57735)
    float sPrimary   = (u - av * 0.57735) * 32.0 + h2 * 2.5;
    float sSecondary = (u - av * 0.57735) * 74.0 + h4 * 3.1;

    // Sharp triangular crystal needle teeth (feathered dendritic fern habit)
    float tooth1 = triWave(sPrimary);
    float tooth2 = triWave(sSecondary);

    // Delicate lacy feather envelope tapering to a needle-sharp ice crystal tip
    float env = sin(PI * safePow(uNorm, 0.70));
    float branchDepth = mix(0.38, 1.0, safePow(tooth1, 0.90));
    float subTeeth = 0.78 + 0.22 * tooth2;
    float halfW = frondWid * (0.84 + 0.32 * h3) * (0.16 + 0.98 * env) * branchDepth * subTeeth;
    halfW *= (1.0 - smoothstep(0.82, 1.0, uNorm) * 0.86);

    // Razor-thin diamond/lozenge crystalline cross-section: thicker central midrib tapering to
    // knife-thin translucent crystal edges (NO boxy flat square-walled cardboard teeth!)
    float relV = sat(av / max(halfW + 0.002, 1e-4));
    float midrib = exp(-sq(av / max(frondWid * 0.14, 1e-4)));
    float sideSpine = safePow(tooth1, 1.8) * smoothstep(0.05, 0.26, uNorm);
    float edgeTaper = 1.0 - 0.74 * relV;
    float halfT = frondThick * (0.28 + 0.88 * midrib + 0.62 * sideSpine) * edgeTaper * (1.0 - 0.56 * uNorm);

    // Core feather slab SDF with knife-edge bevel
    float dU = max(-u + 0.007, u - effLen);
    float dV = av - halfW;
    float dW = abs(w) - halfT;
    vec3 dVec = vec3(dU, dV, dW);
    float dBlade = length(max(dVec, 0.0)) + min(max(dVec.x, max(dVec.y, dVec.z)), 0.0);

    // Crisp V-shaped feathery notches + secondary crystalline serrations
    float awayFromMidrib = smoothstep(0.18, 0.52, av / max(frondWid * 0.82, 1e-4));
    float notchCarve = (1.0 - tooth1) * 0.0082 * awayFromMidrib * smoothstep(0.07, 0.28, uNorm);
    float fineCarve  = (1.0 - tooth2) * 0.0026 * awayFromMidrib * smoothstep(0.10, 0.38, uNorm);

    return (dBlade + notchCarve + fineCarve) * 0.78;
}

// Single frost flower rosette: craggy crystalline rime core + 4 stacked dendritic tiers
float flowerSDF(vec3 p, vec4 fs, out float localHeight) {
    float baseH = nilasHeight(fs.xy);
    vec3 q = p - vec3(fs.x, baseH, fs.y);
    float sc = fs.z;
    float seed = fs.w;
    float growth = 1.0 + 0.18 * sat(uOpen);

    float rBound = 0.42 * sc * growth;
    vec3 qb = q - vec3(0.0, 0.13 * sc, 0.0);
    float dBound = length(qb) - rBound;
    localHeight = sat(q.y / max(0.28 * sc * growth, 1e-4));
    if (dBound > 0.08) return dBound;

    vec3 qs = q / sc;

    // 4 overlapping tiers of ultra-delicate feathery 60-deg dendritic ice plumes (razor-thin crystal blades!)
    float dT0 = dendriticTierSDF(
        qs - vec3(0.0, 0.005, 0.0),
        12.0, 0.15, 0.33, 0.066, 0.0044, seed * 0.9, seed + 0.7, growth
    );
    float dT1 = dendriticTierSDF(
        qs - vec3(0.0, 0.011, 0.0),
        10.0, 0.42, 0.35, 0.074, 0.0048, seed * 1.3 + 0.31, seed + 2.3, growth
    );
    float dT2 = dendriticTierSDF(
        qs - vec3(0.0, 0.019, 0.0),
        8.0, 0.78, 0.31, 0.066, 0.0045, seed * 1.7 + 0.68, seed + 5.1, growth
    );
    float dT3 = dendriticTierSDF(
        qs - vec3(0.0, 0.026, 0.0),
        6.0, 1.18, 0.25, 0.054, 0.0042, seed * 2.1 + 1.12, seed + 8.9, growth
    );

    float dPlumes = min(min(dT0, dT1), min(dT2, dT3));

    // Subtle crystalline slush nucleation core hidden at the convergence point (NOT a smooth disc)
    float ang = safeAtan(qs.z, qs.x);
    float crag = 0.012 * triWave(ang * 3.5 + seed) + 0.006 * vnoise3(qs * 34.0);
    float dCore = length((qs - vec3(0.0, 0.012, 0.0)) * vec3(1.15, 2.6, 1.15)) - (0.056 + crag);

    float dRosette = smin(dPlumes, dCore, 0.009);
    return dRosette * sc;
}

vec2 mapScene(vec3 p, out float flowerH) {
    float dIce = p.y - nilasHeight(p.xz);
    float dMin = dIce;
    float matId = 0.0;
    flowerH = 0.0;

    if (p.y < 0.56) {
        for (int i = 0; i < NUM_FLOWERS; i++) {
            float fh;
            float df = flowerSDF(p, getFlowerSpec(i), fh);
            if (df < dMin) {
                dMin = df;
                matId = 1.0;
                flowerH = fh;
            }
        }
    }
    return vec2(dMin, matId);
}

float mapDist(vec3 p) {
    float dummy;
    return mapScene(p, dummy).x;
}

float mapFlowersOnly(vec3 p) {
    float dMin = 10.0;
    if (p.y < 0.56) {
        for (int i = 0; i < NUM_FLOWERS; i++) {
            float fh;
            dMin = min(dMin, flowerSDF(p, getFlowerSpec(i), fh));
        }
    }
    return dMin;
}

// Unit-sign tetrahedral SDF normal (prompt.md H.2)
vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * eps) +
        k.yyx * mapDist(p + k.yyx * eps) +
        k.yxy * mapDist(p + k.yxy * eps) +
        k.xxx * mapDist(p + k.xxx * eps)
    );
}

// -----------------------------------------------------------------------------
// Arctic Lighting & Polar Horizon Sky
// -----------------------------------------------------------------------------
void getLights(out vec3 keyDir, out vec3 keyCol, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (uLightMode == 1) {
        keyDir  = safeNorm(vec3( 0.62, 0.34,  0.71));
        keyCol  = vec3(2.35);
        fillCol = vec3(0.42);
        rimDir  = safeNorm(vec3(-0.66, 0.28, -0.70));
        rimCol  = vec3(0.90);
    } else if (uLightMode == 2) {
        // Grazing: ultra-low raking Arctic twilight sun catching every serrated crystal rib
        keyDir  = safeNorm(vec3( 0.91, 0.13,  0.39));
        keyCol  = vec3(3.15, 2.28, 1.58);
        fillCol = vec3(0.20, 0.35, 0.56);
        rimDir  = safeNorm(vec3(-0.78, 0.22, -0.58));
        rimCol  = vec3(0.62, 0.88, 1.24);
    } else if (uLightMode == 3) {
        // Backlit: low sun directly behind rosettes for glowing translucent ice plumes
        keyDir  = safeNorm(vec3(-0.12, 0.20,  0.97));
        keyCol  = vec3(3.25, 2.52, 1.88);
        fillCol = vec3(0.24, 0.42, 0.64);
        rimDir  = safeNorm(vec3( 0.68, 0.28,  0.68));
        rimCol  = vec3(0.84, 1.08, 1.38);
    } else {
        // Hero: crisp low Arctic golden-hour sun against deep twilight polar blue sky
        keyDir  = safeNorm(vec3( 0.58, 0.21,  0.79));
        keyCol  = vec3(2.90, 2.26, 1.72);
        fillCol = vec3(0.22, 0.40, 0.66);
        rimDir  = safeNorm(vec3(-0.74, 0.30, -0.60));
        rimCol  = vec3(0.56, 0.84, 1.22);
    }
}

vec3 arcticSky(vec3 rd, vec3 keyDir, vec3 keyCol) {
    float elev = sat(rd.y);
    // Rich polar twilight gradient: deep Arctic cobalt zenith -> warm golden-peach low sun belt
    vec3 zenCol = (uLightMode == 1) ? vec3(0.14) : vec3(0.038, 0.115, 0.28);
    vec3 midCol = (uLightMode == 1) ? vec3(0.28) : vec3(0.12, 0.25, 0.48);
    vec3 horCol = (uLightMode == 1) ? vec3(0.50) : vec3(0.46, 0.56, 0.68);

    vec3 sky = mix(horCol, midCol, smoothstep(0.0, 0.22, elev));
    sky = mix(sky, zenCol, smoothstep(0.18, 0.78, elev));

    float sunDot = sat(dot(rd, keyDir));
    vec3 sunBelt = (uLightMode == 1) ? vec3(0.22) : vec3(0.72, 0.42, 0.22);
    sky += sunBelt * exp(-abs(rd.y - 0.045) * 10.5) * (0.28 + 0.72 * safePow(sunDot, 2.0));
    sky += keyCol * (0.22 * safePow(sunDot, 10.0) + 1.05 * safePow(sunDot, 150.0));

    // Soft polar stratus clouds
    if (rd.y > 0.01) {
        vec2 cUV = rd.xz / (rd.y + 0.16);
        float phase = fract(uTime / 3.0);
        float c = fbm2(cUV * 0.55 + vec2(0.22 * sin(TAU * phase), 2.1));
        float cloud = smoothstep(0.46, 0.82, c) * smoothstep(0.01, 0.16, rd.y) * (1.0 - smoothstep(0.40, 0.80, rd.y));
        vec3 cCol = (uLightMode == 1)
            ? vec3(0.62)
            : mix(vec3(0.42, 0.54, 0.68), vec3(0.95, 0.76, 0.58), safePow(sunDot, 2.8));
        sky = mix(sky, cCol, cloud * 0.42);
    }
    return max(vec3(0.0), sky);
}

float ggxSpec(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float ndh = sat(dot(N, H));
    float ndl = sat(dot(N, L));
    float ndv = max(dot(N, V), 1e-4);
    float a = max(rough * rough, 0.003);
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);
    float k = (rough + 1.0);
    k = (k * k) * 0.125;
    float G = (ndv / (ndv * (1.0 - k) + k)) * (ndl / (ndl * (1.0 - k) + k));
    return (D * G) / max(4.0 * ndv * ndl + 1e-4, 1e-4) * ndl;
}

float softShadow(vec3 ro, vec3 rd, float tMax) {
    float res = 1.0;
    float t = 0.022;
    for (int i = 0; i < 28; i++) {
        float h = mapFlowersOnly(ro + rd * t);
        if (h < 0.0008) return 0.14;
        res = min(res, 10.0 * h / t);
        t += max(h * 0.72, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.14, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float hr = 0.015 * float(i) * float(i);
        float d = mapDist(p + n * hr);
        occ += max(0.0, hr - d) * sca;
        sca *= 0.60;
    }
    return clamp(1.0 - 2.8 * occ, 0.22, 1.0);
}

// -----------------------------------------------------------------------------
// Material Shading: Flat Glossy Dark Nilas Sea Ice + Capillary Brine Skim
// -----------------------------------------------------------------------------
vec3 shadeNilasIce(vec3 p, vec3 N, vec3 rd, float distT, vec3 keyDir, vec3 keyCol, vec3 fillCol, float sh, float ao) {
    vec3 V = -rd;
    float halo = brineHaloField(p.xz);

    // Smooth organic sea-ice salinity patches & wet expelled brine skim
    float iceVar = fbm2(p.xz * 1.45 + vec2(3.1, -1.9));
    float brinePool = smoothstep(0.46, 0.78, fbm2(p.xz * 0.95 + vec2(-2.4, 4.2)));
    float wetSkim = sat(halo * 0.92 + brinePool * 0.38);

    // Organic domain-warped thermal hairline stress veins inside dark nilas ice
    vec2 warp = vec2(fbm2(p.xz * 1.5 + vec2(2.1, -0.8)), fbm2(p.xz * 1.5 + vec2(-3.4, 5.2))) - 0.5;
    vec2 cellP = rot2(0.42) * (p.xz + 0.28 * warp) * 1.35;
    vec2 cid = floor(cellP);
    vec2 cf = cellP - cid;
    float d1 = 8.0, d2 = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(cid + g);
            vec2 r = g + o - cf;
            float d = dot(r, r);
            if (d < d1) { d2 = d1; d1 = d; }
            else if (d < d2) { d2 = d; }
        }
    }
    float crackEdge = sqrt(d2) - sqrt(d1);
    float crackFade = (1.0 - smoothstep(2.0, 7.5, distT)) * smoothstep(0.32, 0.72, fbm2(p.xz * 1.8 + 4.1));
    float crack = (1.0 - smoothstep(0.0025, 0.015, crackEdge)) * crackFade;

    // Deep cold Arctic ocean visible through thin (~6 cm) translucent dark nilas
    vec3 refrDir = refract(rd, N, 1.0 / 1.31);
    vec2 subP = p.xz + refrDir.xz * 0.16;
    float subDepth = fbm2(subP * 2.6 + vec2(0.7, 1.3));
    vec3 oceanDeep = (uLightMode == 1) ? vec3(0.045) : vec3(0.015, 0.042, 0.072);
    vec3 iceMid    = (uLightMode == 1) ? vec3(0.115) : vec3(0.048, 0.105, 0.155);
    vec3 baseCol   = mix(oceanDeep, iceMid, 0.25 + 0.45 * iceVar + 0.30 * subDepth);

    // Darker, mirror-wet expelled brine halo immediately around each flower base
    vec3 brineDark = (uLightMode == 1) ? vec3(0.038) : vec3(0.014, 0.036, 0.058);
    baseCol = mix(baseCol, brineDark, wetSkim * 0.58);

    // Subtle frosted salt-crystal & hoar micro-rime ring at outer rim of wet brine skim
    float frostGrain = fbm2(p.xz * 14.0 + vec2(5.2, -3.1));
    float saltRim = smoothstep(0.16, 0.52, halo) * (1.0 - smoothstep(0.62, 0.94, halo)) * smoothstep(0.36, 0.72, frostGrain);
    // Scattered distant micro-frost-flower field dots beyond z > 2.2 for vast Arctic scale
    float farField = smoothstep(2.4, 7.5, distT) * smoothstep(0.70, 0.88, fbm2(p.xz * 2.2));
    vec3 rimeTint = (uLightMode == 1) ? vec3(0.62) : vec3(0.62, 0.74, 0.86);
    baseCol = mix(baseCol, rimeTint, sat(saltRim * 0.42 + farField * 0.48));
    baseCol += ((uLightMode == 1) ? vec3(0.16) : vec3(0.12, 0.18, 0.24)) * crack * 0.40;

    // Gentle rotated FBM micro-roughness normal (NO grid bumps! Flat glassy sea ice!)
    float epsM = 0.018;
    float m0 = fbm2(p.xz * 4.5);
    float mx = fbm2((p.xz + vec2(epsM, 0.0)) * 4.5);
    float mz = fbm2((p.xz + vec2(0.0, epsM)) * 4.5);
    float bumpAmp = mix(0.0011, 0.00025, wetSkim) * (1.0 - smoothstep(3.0, 12.0, distT));
    vec3 nIce = safeNorm(N - vec3((mx - m0), 0.0, (mz - m0)) * (bumpAmp / epsM));

    // Crisp Fresnel reflection of the Arctic twilight sky on flat dark sea ice
    float cosI = sat(dot(nIce, V));
    float F0 = mix(0.022, 0.034, wetSkim);
    float F = F0 + (1.0 - F0) * safePow(1.0 - cosI, 5.0);

    vec3 reflDir = reflect(rd, nIce);
    vec3 envRefl = arcticSky(reflDir, keyDir, keyCol);

    // Subtle reflection darkening / white-frost reflection bounce right beneath the rosettes
    float flowerRefl = smoothstep(0.50, 0.96, halo) * (1.0 - sat(reflDir.y * 3.0));
    vec3 reflTint = mix(envRefl, (uLightMode == 1) ? vec3(0.24) : vec3(0.22, 0.30, 0.38), flowerRefl * 0.55);

    float ndl = sat(dot(nIce, keyDir));
    float rough = mix(0.18, 0.048, wetSkim);
    rough = mix(rough, 0.38, saltRim * 0.7);
    float spec = ggxSpec(nIce, V, keyDir, rough);

    vec3 diff = baseCol * (keyCol * ndl * sh * 0.62 + fillCol * (0.48 + 0.52 * nIce.y) * ao);
    vec3 col = mix(diff, reflTint, clamp(F * 0.92, 0.03, 0.90));
    col += keyCol * spec * mix(0.45, 0.95, wetSkim) * sh;

    // Fine circular precipitated salt/ice micro-sparkles around the brine-wicking halo (never square cells!)
    vec2 spPos = p.xz * 62.0;
    vec2 spCell = floor(spPos);
    vec2 spFrac = spPos - spCell;
    vec2 spJitter = 0.22 + 0.56 * hash22(spCell + vec2(3.7, 9.1));
    float spDot = exp(-dot(spFrac - spJitter, spFrac - spJitter) * 58.0);
    float spRand = hash21(spCell + vec2(11.3, 4.1));
    float phase = fract(uTime / 3.0);
    float sparkle = spDot * step(0.86, spRand) * saltRim * (0.45 + 0.55 * sin(TAU * phase + spRand * 50.0));
    col += keyCol * sparkle * 0.72 * sh;

    return max(vec3(0.0), col);
}

// -----------------------------------------------------------------------------
// Material Shading: Crystalline Dendritic Frost Flowers + Capillary Brine Wicking
// -----------------------------------------------------------------------------
vec3 shadeFrostFlower(vec3 p, vec3 N, vec3 rd, float flowerH, vec3 keyDir, vec3 keyCol, vec3 fillCol, vec3 rimDir, vec3 rimCol, float sh, float ao) {
    vec3 V = -rd;

    // Capillary brine wicking rises ~24-38% up the lower dendritic stems
    float wickHeight = 0.25 + 0.14 * sat(uOpen);
    float brineWet = 1.0 - smoothstep(0.03, wickHeight + 0.10 * vnoise3(p * 24.0), flowerH);

    // Crisp multi-scale dendritic crystalline micro-facet & frosted salt-hoar normal texture
    float epsF = 0.0022;
    float c0 = vnoise3(p * 82.0) + 0.45 * vnoise3(p * 195.0);
    float cx = vnoise3(p * 82.0 + vec3(epsF * 82.0, 0.0, 0.0)) + 0.45 * vnoise3(p * 195.0 + vec3(epsF * 195.0, 0.0, 0.0));
    float cy = vnoise3(p * 82.0 + vec3(0.0, epsF * 82.0, 0.0)) + 0.45 * vnoise3(p * 195.0 + vec3(0.0, epsF * 195.0, 0.0));
    float cz = vnoise3(p * 82.0 + vec3(0.0, 0.0, epsF * 82.0)) + 0.45 * vnoise3(p * 195.0 + vec3(0.0, 0.0, epsF * 195.0));
    vec3 microG = vec3(cx - c0, cy - c0, cz - c0) / max(epsF * 82.0, 1e-4);
    vec3 nFacet = safeNorm(N + microG * mix(0.22, 0.08, brineWet));

    // Luminous icy-crystalline palette (NO muddy dark-brown center shadows!):
    // Dry upper dendrites = pure snowy-crystalline ice white; brine-wicked bases = glossy translucent glacial teal!
    vec3 dryIce      = (uLightMode == 1) ? vec3(0.88) : vec3(0.88, 0.94, 1.00);
    vec3 wetBrineIce = (uLightMode == 1) ? vec3(0.46) : vec3(0.32, 0.56, 0.72);
    vec3 albedo = mix(dryIce, wetBrineIce, brineWet * 0.74);

    // Sparkling precipitated mirabilite/hydrohalite salt-frost micro-crust right along the brine-to-dry wicking rim!
    float saltBand = exp(-sq((flowerH - wickHeight) / 0.085)) * smoothstep(0.30, 0.80, vnoise3(p * 72.0));
    float frostSugar = smoothstep(0.42, 0.85, vnoise3(p * 145.0)) * (1.0 - brineWet * 0.5);
    albedo = mix(albedo, (uLightMode == 1) ? vec3(0.96) : vec3(0.95, 0.97, 1.00), sat(saltBand * 0.55 + frostSugar * 0.25));

    // Crisp crystal diffuse + translucent icy bounce inside rosette heart
    float ndl = sat(dot(nFacet, keyDir));
    float wrapDiff = sat((dot(nFacet, keyDir) + 0.34) / 1.34);
    float ndr = sat(dot(nFacet, rimDir));

    // Translucent ice subsurface forward scattering (glacial sapphire core -> warm golden-peach sun-kissed rims!)
    float thinness = smoothstep(0.08, 0.80, flowerH) * (0.55 + 0.45 * (1.0 - abs(dot(N, V))));
    vec3 backH = safeNorm(-keyDir + N * 0.36);
    float sssForward = safePow(sat(dot(V, backH)), 2.8);
    float sssBroad = sat(dot(-V, keyDir) * 0.5 + 0.5) * 0.45;
    float sssBoost = (uLightMode == 3) ? 2.05 : ((uLightMode == 2) ? 1.30 : 1.0);

    vec3 sssTint = (uLightMode == 1)
        ? vec3(0.74)
        : mix(vec3(0.28, 0.74, 0.98), vec3(1.00, 0.84, 0.64), safePow(sssForward, 1.3) * 0.58);

    float fres = 0.04 + 0.96 * safePow(1.0 - sat(dot(nFacet, V)), 3.6);

    float rough = mix(0.18, 0.068, brineWet);
    float specKey = ggxSpec(nFacet, V, keyDir, rough);
    float specRim = ggxSpec(nFacet, V, rimDir, 0.22);

    // Sparkling hexagonal micro-crystal diamond-dust glints across feather tips & salt-crust band
    vec3 spGrid = floor(p * 165.0);
    vec3 spRand = hash33(spGrid);
    vec3 microN = safeNorm(N + (spRand - 0.5) * 1.45);
    float phase = fract(uTime / 3.0);
    vec3 halfVec = safeNorm(V + keyDir + vec3(0.025 * sin(TAU * phase), 0.0, 0.025 * cos(TAU * phase)));
    float glint = safePow(sat(dot(microN, halfVec)), 70.0) * step(0.76, spRand.x) * (0.45 + 0.55 * (1.0 - brineWet) + 0.45 * saltBand);

    vec3 envRefl = arcticSky(reflect(rd, nFacet), keyDir, keyCol);

    // Glacial cyan internal scatter bounce inside the shaded rosette center so core never turns muddy brown!
    vec3 iceBounce = (uLightMode == 1) ? vec3(0.26) : vec3(0.14, 0.34, 0.52);

    vec3 col = vec3(0.0);
    col += albedo * keyCol * (0.44 * wrapDiff + 0.32 * ndl) * (0.46 + 0.54 * sh) * 0.62;
    col += albedo * fillCol * (0.44 + 0.56 * N.y) * (0.48 + 0.52 * ao) * 0.96;
    col += iceBounce * (1.0 - ao) * 0.55;
    col += albedo * rimCol * ndr * 0.34 * ao;
    col += sssTint * keyCol * (sssForward * 0.78 + sssBroad * 0.24) * thinness * (0.42 + 0.58 * ao) * sssBoost * 0.78;
    col += envRefl * fres * mix(0.24, 0.54, brineWet) * (0.45 + 0.55 * ao);
    col += keyCol * specKey * mix(0.58, 1.05, brineWet) * (0.42 + 0.58 * sh);
    col += rimCol * specRim * 0.30;
    col += keyCol * glint * 2.10 * (0.45 + 0.55 * sh);

    return max(vec3(0.0), col);
}

// -----------------------------------------------------------------------------
// Drifting Supersaturated Arctic Frost Vapor (Clamped to Solid Depth)
// -----------------------------------------------------------------------------
vec3 addArcticVapor(vec3 baseCol, vec3 ro, vec3 rd, float tSolid, vec3 keyDir, vec3 keyCol, vec3 fillCol) {
    float tMax = min(tSolid, 14.0);
    if (tMax < 0.6) return baseCol;

    float phase = fract(uTime / 3.0);
    vec3 drift = vec3(0.55 * sin(TAU * phase), 0.0, 0.30 * cos(TAU * phase));

    vec3 accum = vec3(0.0);
    float trans = 1.0;
    float t = 0.55;
    const int STEPS = 16;
    float dt = (tMax - t) / float(STEPS);
    float sunAlign = sat(dot(rd, keyDir));
    vec3 scatterCol = (uLightMode == 1)
        ? vec3(0.45)
        : (fillCol * 0.68 + keyCol * (0.14 + 0.34 * safePow(sunAlign, 4.0)));

    for (int i = 0; i < STEPS; i++) {
        vec3 sp = ro + rd * (t + 0.5 * dt);
        if (sp.y > -0.02 && sp.y < 0.55) {
            float hFade = exp(-sq((sp.y - 0.08) / 0.17)) * smoothstep(-0.02, 0.03, sp.y);
            float distFade = smoothstep(1.2, 3.2, t) * (1.0 - smoothstep(8.5, 14.0, t));
            float n = vnoise3(sp * vec3(1.1, 3.8, 1.1) - drift * 1.6);
            float wisp = smoothstep(0.44, 0.86, n) * hFade * distFade;
            float dens = wisp * 0.068;
            if (dens > 1e-4) {
                float stepAbs = exp(-dens * dt);
                accum += trans * scatterCol * (1.0 - stepAbs);
                trans *= stepAbs;
                if (trans < 0.05) break;
            }
        }
        t += dt;
    }
    return baseCol * trans + accum;
}

// -----------------------------------------------------------------------------
// Raymarching with Analytical Sea-Ice Horizon Extension
// -----------------------------------------------------------------------------
float traceScene(vec3 ro, vec3 rd, out float hitMat, out float hitFlowerH) {
    float t = 0.015;
    float tPrev = 0.015;
    hitMat = -1.0;
    hitFlowerH = 0.0;

    // March foreground flower zone tightly (up to t = 5.5)
    for (int i = 0; i < 140; i++) {
        vec3 p = ro + rd * t;
        float fh;
        vec2 res = mapScene(p, fh);
        float d = res.x;
        float eps = 0.00055 + 0.00032 * t;

        if (d < eps) {
            if (d < 0.0) {
                float lo = tPrev;
                float hi = t;
                for (int b = 0; b < 5; b++) {
                    float mid = 0.5 * (lo + hi);
                    if (mapDist(ro + rd * mid) < 0.0) hi = mid;
                    else lo = mid;
                }
                t = hi;
            }
            vec2 fRes = mapScene(ro + rd * t, hitFlowerH);
            hitMat = fRes.y;
            return t;
        }

        tPrev = t;
        float stepLen = clamp(d * 0.44, 0.00025, 0.22);
        t += stepLen;
        if (t > 6.5) break;
        if (rd.y > 0.015 && p.y > 0.65) break;
    }

    // Analytical flat nilas sea-ice plane all the way to the distant Arctic horizon (no wavy cutoff!)
    if (rd.y < -0.0004) {
        float tPlane = -ro.y / rd.y;
        if (tPlane > 0.01 && tPlane < FAR) {
            hitMat = 0.0;
            hitFlowerH = 0.0;
            return tPlane;
        }
    }
    return -1.0;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping, Camera & Main
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    vec3 y = x / (1.0 + 0.04 * x);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp(((y * (a * y + b)) / max(y * (c * y + d) + e, vec3(1e-5))) * 0.96, 0.0, 0.992);
}

void getCamera(out vec3 ro, out vec3 ta, out float focal) {
    float phase = fract(uTime / 3.0);
    float sway = 0.032 * sin(TAU * phase);
    if (uCamMode == 1) {
        // ~2.5x Macro close-up framing the hero frost flower's 60-deg feathered dendrites & wet brine base
        ro = vec3(0.36 + sway * 0.30, 0.27, -0.50);
        ta = vec3(-0.02, 0.12, 0.04);
        focal = 2.75;
    } else {
        // Hero low-angle Arctic view across mirror-dark nilas sea ice toward frost-flower clusters & polar horizon
        ro = vec3(0.14 + sway, 0.50, -1.62);
        ta = vec3(0.02, 0.12, 0.28);
        focal = 2.15;
    }
}

vec3 renderSample(vec2 offset) {
    vec3 ro, ta;
    float focal;
    getCamera(ro, ta, focal);

    vec3 fwd = safeNorm(ta - ro);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    vec3 keyDir, keyCol, fillCol, rimDir, rimCol;
    getLights(keyDir, keyCol, fillCol, rimDir, rimCol);

    vec3 skyCol = arcticSky(rd, keyDir, keyCol);

    float hitMat, flowerH;
    float t = traceScene(ro, rd, hitMat, flowerH);

    vec3 col;
    float tSolid = FAR;
    if (t > 0.0) {
        tSolid = t;
        vec3 p = ro + rd * t;
        float pxSize = t / (focal * 0.5 * minRes);
        vec3 N = (t > 6.4) ? vec3(0.0, 1.0, 0.0) : calcNormal(p, clamp(pxSize * 0.62, 0.00045, 0.0022));

        float sh = (t > 6.4) ? 1.0 : softShadow(p + N * 0.012, keyDir, 3.6);
        float ao = (t > 6.4) ? 1.0 : calcAO(p, N);

        if (hitMat > 0.5) {
            col = shadeFrostFlower(p, N, rd, flowerH, keyDir, keyCol, fillCol, rimDir, rimCol, sh, ao);
        } else {
            col = shadeNilasIce(p, N, rd, t, keyDir, keyCol, fillCol, sh, ao);
        }

        // Smooth cold polar mist blending the flat sea ice seamlessly into the Arctic horizon
        float fog = 1.0 - exp(-sq(max(t - 1.6, 0.0) * 0.072));
        vec3 fogCol = arcticSky(safeNorm(vec3(rd.x, max(rd.y, 0.012), rd.z)), keyDir, keyCol);
        col = mix(col, fogCol, clamp(fog, 0.0, 0.96));
    } else {
        col = skyCol;
    }

    col = addArcticVapor(col, ro, rd, tSolid, keyDir, keyCol, fillCol);

    // Subtle dark floor ambient fill so deep crevices stay atmospheric (lumMin >= 4)
    col += (uLightMode == 1) ? vec3(0.012) : vec3(0.008, 0.012, 0.018);

    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }
    return max(vec3(0.0), col);
}

void main() {
    vec3 c0 = renderSample(vec2(-0.22,  0.18));
    vec3 c1 = renderSample(vec2( 0.22, -0.18));
    vec3 linear = 0.5 * (c0 + c1);

    vec3 mapped = acesFilm(linear * 0.94);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        srgb = vec3(srgb.g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
