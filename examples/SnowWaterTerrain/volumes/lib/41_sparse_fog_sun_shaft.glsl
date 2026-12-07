#version 300 es
precision highp float;
precision highp int;

// 41_sparse_fog_sun_shaft.glsl
// Standalone sparse-volume study: a collimated sun shaft crossing two narrow
// domain-warped curling strands of fog separated by a long strictly-empty gap,
// framed by a carved basalt sun-oculus chamber. Includes an analytical optical-depth view.
//
// Standard uniforms:
//   uResolution : viewport dimensions in pixels
//   uTime       : elapsed seconds (seamless 3.0 s loop; hero at t = 1.2)
//   uOpen       : >= 0.5 switches to the analytical optical-depth view
//   uLightMode  : 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
//   uCamMode    : 0 = Hero framing, 1 = ~2.5x Macro on sunlit Strand 1 wisps

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Canonical sparse-volume bounds (2:1:1 aspect, matching 64x32x32 voxel / 16x8x8 brick grid)
const vec3 VOL_MIN = vec3(-2.4, -0.8, -1.2);
const vec3 VOL_MAX = vec3( 2.4,  1.6,  1.2);

// Tight disjoint bounding boxes enclosing Strand 1 and Strand 2 (empty gap in between)
const vec3 B1_MIN = vec3(-2.02, -0.60, -0.56);
const vec3 B1_MAX = vec3(-0.82,  1.45,  0.48);
const vec3 B2_MIN = vec3( 0.82, -0.65, -0.34);
const vec3 B2_MAX = vec3( 2.02,  1.35,  0.70);

// Extinction scale (peak sigma_t in 1/unit)
const float SIGMA_T_MAX = 6.5;

// Collimated sun shaft direction (sample -> sun) and anchor passing through both strands
const vec3 SUN_DIR       = normalize(vec3(-0.96, 0.25, -0.08));
const vec3 SHAFT_ANCHOR  = vec3(-1.42, 0.62, -0.04);
const float SHAFT_RADIUS = 0.52;

// Material IDs for solid stage geometry
const int MAT_FLOOR = 0;
const int MAT_STONE = 1;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins Hash + Jarzynski & Olano pcg3d)
// ----------------------------------------------------------------------------

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

vec3 hash33(vec3 p) {
    return vec3(pcg3d(uvec3(ivec3(floor(p)))) >> 8u) * (1.0 / 16777216.0);
}

vec3 quinticFade(vec3 f) {
    return f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
}

float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}

float gradientNoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = quinticFade(f);
    return mix(
        mix(mix(latticeGradDot(i, vec3(0.0, 0.0, 0.0), f), latticeGradDot(i, vec3(1.0, 0.0, 0.0), f), u.x),
            mix(latticeGradDot(i, vec3(0.0, 1.0, 0.0), f), latticeGradDot(i, vec3(1.0, 1.0, 0.0), f), u.x), u.y),
        mix(mix(latticeGradDot(i, vec3(0.0, 0.0, 1.0), f), latticeGradDot(i, vec3(1.0, 0.0, 1.0), f), u.x),
            mix(latticeGradDot(i, vec3(0.0, 1.0, 1.0), f), latticeGradDot(i, vec3(1.0, 1.0, 1.0), f), u.x), u.y),
        u.z
    );
}

float gradFbm3(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    float sum = 0.0;
    float amp = 1.0;
    float norm = 0.0;
    for (int i = 0; i < 3; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise3(p);
        norm += amp;
        amp *= 0.5;
        p = 2.02 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / norm;
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(11.3, 23.7);
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// Analytical Sparse Fog Density Field (Two Strands + Strictly Empty Gap)
// ----------------------------------------------------------------------------

float strandEnv(vec3 p, float ang) {
    float x1 = -1.42 + 0.10 * (p.y - 0.50) + 0.10 * sin(2.2 * p.y + 0.5 + ang);
    float z1 = -0.04 + 0.11 * sin(1.8 * p.y - 0.4 - ang);
    float rad1 = 1.0 - smoothstep(0.03, 0.36, length(p.xz - vec2(x1, z1)));
    float yWin1 = smoothstep(-0.60, -0.25, p.y) * (1.0 - smoothstep(1.05, 1.45, p.y));

    float x2 = 1.42 + 0.10 * (p.y - 0.25) - 0.10 * sin(2.0 * p.y + 0.9 - ang);
    float z2 = 0.18 + 0.11 * cos(1.9 * p.y + 0.2 + ang);
    float rad2 = 1.0 - smoothstep(0.03, 0.36, length(p.xz - vec2(x2, z2)));
    float yWin2 = smoothstep(-0.65, -0.30, p.y) * (1.0 - smoothstep(0.95, 1.35, p.y));

    return max(rad1 * yWin1, rad2 * yWin2);
}

float fogDensityCore(vec3 p, float ang, int octaves) {
    if (any(lessThan(p, VOL_MIN)) || any(greaterThan(p, VOL_MAX))) return 0.0;
    if (abs(p.x) <= 0.82) return 0.0;

    float env = strandEnv(p, ang);
    if (env <= 0.0) return 0.0;

    vec3 drift = 0.22 * vec3(cos(ang), 0.8 * sin(ang), sin(ang + 1.1));
    vec3 qa = vec3(p.x * 2.35, p.y * 1.45 - 0.55 * p.x, p.z * 2.35) + drift;
    float w1 = gradFbm3(qa * 0.78 + vec3(1.7, -2.3, 0.9), 2);
    float w2 = gradFbm3(qa * 0.78 + vec3(-3.1, 1.4, 2.6), 2);
    vec3 qWarped = qa + 0.85 * vec3(w1, 0.6 * (w1 - w2), w2);
    float n = gradFbm3(qWarped * 1.55, octaves);
    float wisp = smoothstep(0.42, 0.72, 0.5 + 1.18 * n + 0.18 * (env - 0.5));
    return SIGMA_T_MAX * env * wisp;
}

float fogDensity(vec3 p, float ang) {
    return fogDensityCore(p, ang, 3);
}

float fogDensityShadow(vec3 p, float ang) {
    return fogDensityCore(p, ang, 2);
}

// ----------------------------------------------------------------------------
// Stage Geometry SDF (Basalt Chamber + Stepped Oculus Collar + Receiving Pier)
// ----------------------------------------------------------------------------

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdCylinderRay(vec3 p, vec3 o, vec3 dir, float r) {
    vec3 d = p - o;
    vec3 perp = d - dir * dot(d, dir);
    return length(perp) - r;
}

vec2 mapStage(vec3 p) {
    // 1. Basalt flagstone floor at y = -0.94 with conservative relief skip above y = -0.78
    float dFloor = p.y + 0.94;
    if (p.y < -0.78) {
        float floorNoise = 0.036 * (fbm2(p.xz * 0.90) - 0.5);
        vec2 tile = abs(fract(p.xz * 0.60 + 0.06 * noise2(p.xz * 1.6)) - 0.5);
        float seam = smoothstep(0.45, 0.50, max(tile.x, tile.y)) * 0.015;
        dFloor = p.y + 0.94 - floorNoise + seam;
    }
    vec2 res = vec2(dFloor, float(MAT_FLOOR));

    // 2. Left carved basalt sun-oculus pier (x = -2.62, outside VOL_MIN.x = -2.4)
    float wallBox = sdBox(p - vec3(-2.62, 0.45, -0.05), vec3(0.18, 1.65, 1.75)) - 0.04;
    float oculusCut = sdCylinderRay(p, SHAFT_ANCHOR, SUN_DIR, SHAFT_RADIUS);
    // Double-stepped beveled stone collar framing the oculus aperture
    float innerCollar = max(
        abs(sdCylinderRay(p, SHAFT_ANCHOR, SUN_DIR, SHAFT_RADIUS + 0.04)) - 0.050,
        abs(p.x + 2.45) - 0.105
    );
    float outerCollar = max(
        abs(sdCylinderRay(p, SHAFT_ANCHOR, SUN_DIR, SHAFT_RADIUS + 0.14)) - 0.060,
        abs(p.x + 2.47) - 0.080
    );
    float dLeft = min(max(wallBox, -oculusCut), min(innerCollar, outerCollar));

    // 3. Right stepped basalt monolith pier (x = 2.60, outside VOL_MAX.x = 2.4)
    // Positioned to clearly display the sunlit shaft landing spot and Strand 2 shadow!
    float rightPier = sdBox(p - vec3(2.60, -0.18, 0.24), vec3(0.18, 0.84, 1.08)) - 0.04;
    float rightStep = sdBox(p - vec3(2.47, -0.78, 0.24), vec3(0.14, 0.22, 1.24)) - 0.03;
    float dRight = min(rightPier, rightStep);

    // 4. Low carved basalt gallery parapet at z = -1.78 (open sky above y ~ 0.65)
    float backWall = sdBox(p - vec3(0.0, -0.18, -1.78), vec3(3.6, 0.78, 0.20)) - 0.04;
    float coping = sdBox(p - vec3(0.0, 0.64, -1.76), vec3(3.6, 0.06, 0.24)) - 0.02;
    backWall = min(backWall, coping);
    if (p.z < -1.45) {
        backWall += smoothstep(0.46, 0.50, abs(fract(p.y * 1.1) - 0.5)) * 0.014;
    }

    float dStone = min(min(dLeft, dRight), backWall);
    if (dStone < res.x) {
        res = vec2(dStone, float(MAT_STONE));
    }
    return res;
}

vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapStage(p + k.xyy * eps).x +
        k.yyx * mapStage(p + k.yyx * eps).x +
        k.yxy * mapStage(p + k.yxy * eps).x +
        k.xxx * mapStage(p + k.xxx * eps).x
    );
}

vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / mix(rd, sign(rd) * 1e-6 + vec3(1e-6), lessThan(abs(rd), vec3(1e-6)));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tSmall = min(t0, t1);
    vec3 tBig   = max(t0, t1);
    float tNear = max(max(tSmall.x, tSmall.y), tSmall.z);
    float tFar  = min(min(tBig.x, tBig.y), tBig.z);
    return vec2(tNear, tFar);
}

// ----------------------------------------------------------------------------
// Lighting Rig & Sun Shaft Profile
// ----------------------------------------------------------------------------

struct LightRig {
    vec3 keyDir;
    vec3 keyCol;
    vec3 ambCool;
    vec3 ambWarm;
    float shaftActive;
};

LightRig getLightRig(int mode) {
    LightRig L;
    if (mode == 2) {
        L.keyDir = normalize(vec3(-0.46, 0.16, 0.87));
        L.keyCol = vec3(4.0, 2.9, 1.65);
        L.ambCool = vec3(0.07, 0.10, 0.16);
        L.ambWarm = vec3(0.16, 0.11, 0.06);
        L.shaftActive = 0.0;
    } else if (mode == 3) {
        L.keyDir = normalize(vec3(-0.22, 0.28, -0.93));
        L.keyCol = vec3(4.4, 3.4, 2.2);
        L.ambCool = vec3(0.06, 0.09, 0.15);
        L.ambWarm = vec3(0.15, 0.10, 0.07);
        L.shaftActive = 0.0;
    } else if (mode == 1) {
        L.keyDir = SUN_DIR;
        L.keyCol = vec3(3.6);
        L.ambCool = vec3(0.11);
        L.ambWarm = vec3(0.11);
        L.shaftActive = 1.0;
    } else {
        L.keyDir = SUN_DIR;
        L.keyCol = vec3(5.0, 3.45, 1.80);
        L.ambCool = vec3(0.075, 0.115, 0.195);
        L.ambWarm = vec3(0.18, 0.125, 0.07);
        L.shaftActive = 1.0;
    }
    return L;
}

float sunShaftMask(vec3 p, float ang) {
    vec3 d = p - SHAFT_ANCHOR;
    float along = dot(d, -SUN_DIR);
    float behindWall = smoothstep(-1.38, -1.02, along);
    vec3 perp = d - SUN_DIR * dot(d, SUN_DIR);
    float r = length(perp);
    float shimmer = 1.0 + 0.03 * sin(ang + 3.2 * p.y - 2.1 * p.z);
    float radial = 1.0 - smoothstep(SHAFT_RADIUS * 0.56, SHAFT_RADIUS * 1.05, r * shimmer);
    return behindWall * radial;
}

float phaseHG(float mu, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}

float calcSolidShadow(vec3 p, vec3 lDir) {
    float res = 1.0;
    float t = 0.03;
    for (int i = 0; i < 30; i++) {
        float h = mapStage(p + lDir * t).x;
        if (h < 0.002) return 0.0;
        res = min(res, 12.0 * h / t);
        t += max(h, 0.025);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

// High-resolution local + upstream cross-strand optical depth along lDir
float marchLightTau(vec3 p, vec3 lDir, float ang) {
    vec2 box = intersectBox(p, lDir, VOL_MIN, VOL_MAX);
    float tEnd = box.y;
    if (tEnd <= 0.0) return 0.0;

    float tau = 0.0;
    float sPrev = 0.0;
    float sDist = 0.036;
    for (int j = 0; j < 6; j++) {
        if (sPrev >= tEnd) break;
        float sNext = min(sDist, tEnd);
        float mid = 0.5 * (sPrev + sNext);
        tau += fogDensityShadow(p + lDir * mid, ang) * (sNext - sPrev);
        sPrev = sNext;
        sDist *= 1.68;
    }

    // Upstream Strand 1 shadow onto Strand 2 or air in the gap
    if (lDir.x < -0.15 && p.x > -0.82) {
        float tx0 = (-0.82 - p.x) / lDir.x;
        float tx1 = (-2.02 - p.x) / lDir.x;
        float lo = max(sPrev, min(tx0, tx1));
        float hi = min(tEnd, max(tx0, tx1));
        if (hi > lo) {
            float ds = (hi - lo) / 6.0;
            for (int k = 0; k < 6; k++) {
                vec3 q = p + lDir * (lo + (float(k) + 0.5) * ds);
                tau += fogDensityShadow(q, ang) * ds;
            }
        }
    }
    return tau;
}

// Upstream volumetric shadow onto solid surfaces (floor / right pier)
float marchSolidVolShadow(vec3 p, vec3 lDir, float ang) {
    vec2 box = intersectBox(p, lDir, VOL_MIN, VOL_MAX);
    float tStart = max(0.0, box.x);
    float tEnd   = box.y;
    if (tStart >= tEnd) return 1.0;

    float ds = (tEnd - tStart) / 16.0;
    float tau = 0.0;
    for (int i = 0; i < 16; i++) {
        vec3 q = p + lDir * (tStart + (float(i) + 0.5) * ds);
        if (abs(q.x) <= 0.82) continue;
        tau += fogDensityShadow(q, ang) * ds;
    }
    return exp(-tau);
}

// ----------------------------------------------------------------------------
// Surface & Background Shading
// ----------------------------------------------------------------------------

vec3 evalSky(vec3 rd, LightRig L) {
    float h = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 sky = mix(vec3(0.022, 0.030, 0.048), vec3(0.045, 0.065, 0.100), smoothstep(0.35, 0.88, h));
    float mu = max(dot(rd, L.keyDir), 0.0);
    float halo = pow(mu, 6.0) * 0.11 + pow(mu, 28.0) * 0.18;
    sky += L.keyCol * halo * 0.075;
    return sky;
}

vec3 shadeSolid(vec3 p, vec3 n, vec3 rd, int matId, LightRig L, vec3 bgCol, float ang) {
    vec3 v = -rd;
    float distCam = length(p);
    float detailFade = smoothstep(5.8, 1.8, distCam);

    // Analytic surface normal micro-bump
    float b0 = fbm2(p.xz * 3.8 + p.xy * 2.4);
    float bx = fbm2((p.xz + vec2(0.02, 0.0)) * 3.8 + (p.xy + vec2(0.02, 0.0)) * 2.4);
    float bz = fbm2((p.xz + vec2(0.0, 0.02)) * 3.8 + (p.xy + vec2(0.0, 0.02)) * 2.4);
    n = normalize(n + vec3(b0 - bx, 0.0, b0 - bz) * 1.45 * detailFade);

    float NoL = max(dot(n, L.keyDir), 0.0);
    float f = fbm2(p.xz * 2.0 + vec2(p.y * 1.5, -p.y * 1.1));
    float micro = mix(0.5, noise2(p.xz * 8.5 + p.y * 6.5), detailFade);

    vec3 baseCol = (matId == MAT_FLOOR)
        ? mix(vec3(0.068, 0.074, 0.088), vec3(0.148, 0.155, 0.170), f) * (0.86 + 0.26 * micro)
        : mix(vec3(0.075, 0.082, 0.096), vec3(0.155, 0.162, 0.178), f) * (0.88 + 0.24 * micro);

    float rough = (matId == MAT_FLOOR) ? mix(0.36, 0.74, f) : 0.70;

    float shaft = mix(1.0, sunShaftMask(p, ang), L.shaftActive);
    float solidSh = calcSolidShadow(p + n * 0.016, L.keyDir);
    float volSh = (shaft * solidSh * NoL > 0.005) ? marchSolidVolShadow(p, L.keyDir, ang) : 1.0;

    vec3 hVec = normalize(L.keyDir + v);
    float NoH = max(dot(n, hVec), 0.0);
    float shininess = mix(34.0, 10.0, rough);
    float spec = pow(NoH, shininess) * (0.04 + 0.14 * (1.0 - rough)) * detailFade;

    float ao = clamp(0.42 + 0.58 * n.y, 0.25, 1.0);
    vec3 hemi = mix(L.ambCool * 0.44, L.ambCool * 1.22, 0.5 + 0.5 * n.y) * baseCol * ao;
    vec3 direct = (baseCol / PI + vec3(spec)) * L.keyCol * NoL * solidSh * volSh * shaft;

    // Sculpted rim catch-light along inner and outer stone oculus bevels
    vec3 col = hemi + direct;
    if (matId == MAT_STONE && p.x < -2.1) {
        float cylDist = sdCylinderRay(p, SHAFT_ANCHOR, SUN_DIR, SHAFT_RADIUS);
        float innerCatch = exp(-abs(cylDist) * 14.0) * 0.24;
        float outerCatch = exp(-abs(cylDist - 0.12) * 18.0) * 0.10;
        float angleMod = 0.60 + 0.40 * clamp(dot(n, normalize(vec3(0.4, 0.6, 0.6))), 0.0, 1.0);
        col += L.keyCol * (innerCatch + outerCatch) * angleMod * (0.25 + 0.75 * L.shaftActive);
    }

    if (matId == MAT_FLOOR) {
        float dist = length(p.xz - vec2(0.0, 0.15));
        col = mix(col, bgCol, smoothstep(2.8, 7.2, dist));
    }
    return col;
}

// ----------------------------------------------------------------------------
// Volumetric Raymarcher (Disjoint Strand Marching + Multi-Sample Shaft Trace)
// ----------------------------------------------------------------------------

void marchStrandBox(vec3 ro, vec3 rd, float tStart, float tEnd, LightRig L, float ang,
                    float phaseWeight, inout vec3 outScatter, inout float outTrans) {
    if (tStart >= tEnd || outTrans < 0.018) return;
    int steps = (uCamMode == 1) ? 64 : 42;
    float ds = (tEnd - tStart) / float(steps);
    float ridgeDelta = (uCamMode == 1) ? 0.028 : 0.050;
    float ridgeGain = (uCamMode == 1) ? 0.22 : 0.16;

    for (int i = 0; i < 64; i++) {
        if (i >= steps || outTrans < 0.018) break;
        float t = tStart + (float(i) + 0.5) * ds;
        vec3 p = ro + rd * t;

        float sigma = fogDensity(p, ang);
        if (sigma <= 0.0005) continue;

        float shaft = mix(1.0, sunShaftMask(p, ang), L.shaftActive);
        float tauL = marchLightTau(p, L.keyDir, ang);
        float T_direct = exp(-tauL * 1.45);
        float T_multi  = 0.22 * exp(-tauL * 0.42);
        float powder   = 1.0 - 0.64 * exp(-sigma * 0.36);

        float dLight = fogDensityShadow(p + L.keyDir * ridgeDelta, ang);
        float ridgeSlope = clamp((sigma - dLight) * ridgeGain + 0.56, 0.30, 1.48);

        float skyFill = 0.36 + 0.64 * clamp((p.y - VOL_MIN.y) / (VOL_MAX.y - VOL_MIN.y), 0.0, 1.0);
        vec3 direct = L.keyCol * shaft * (T_direct + T_multi) * powder * ridgeSlope * phaseWeight * 0.42;
        vec3 ambient = L.ambCool * (1.22 * skyFill) + L.ambWarm * 0.18 * (1.0 - skyFill);

        vec3 fogAlbedo = vec3(0.84, 0.86, 0.90);
        vec3 S = fogAlbedo * (direct + ambient);

        float stepT = exp(-sigma * ds);
        outScatter += outTrans * (1.0 - stepT) * S;
        outTrans *= stepT;
    }
}

// 4-substep chord + 12-step upstream Strand-1 density trace for razor-sharp god-ray streaks
vec3 evalShaftAirChord(vec3 ro, vec3 rd, float tMax, LightRig L, float ang, float phaseWeight) {
    if (L.shaftActive < 0.5 || uCamMode == 1) return vec3(0.0);

    vec2 volSpan = intersectBox(ro, rd, VOL_MIN, VOL_MAX);
    float v0 = max(0.0, volSpan.x);
    float v1 = min(volSpan.y, tMax);
    if (v0 >= v1) return vec3(0.0);

    vec3 oc = ro - SHAFT_ANCHOR;
    vec3 ocP = oc - SUN_DIR * dot(oc, SUN_DIR);
    vec3 rdP = rd - SUN_DIR * dot(rd, SUN_DIR);
    float a = dot(rdP, rdP);
    float R = SHAFT_RADIUS * 1.05;
    if (a < 1e-6) return vec3(0.0);

    float b = dot(ocP, rdP);
    float c = dot(ocP, ocP) - R * R;
    float disc = b * b - a * c;
    if (disc <= 0.0) return vec3(0.0);

    float sq = sqrt(disc);
    float t0 = max(v0, (-b - sq) / a);
    float t1 = min(v1, (-b + sq) / a);
    if (t0 >= t1) return vec3(0.0);

    float dsChord = (t1 - t0) / 4.0;
    vec3 accum = vec3(0.0);
    for (int s = 0; s < 4; s++) {
        vec3 pSub = ro + rd * (t0 + (float(s) + 0.5) * dsChord);
        float shaft = sunShaftMask(pSub, ang);
        if (shaft <= 0.01) continue;

        float tauUp = 0.0;
        if (pSub.x > -1.86) {
            float tx0 = (-0.92 - pSub.x) / SUN_DIR.x;
            float tx1 = (-1.86 - pSub.x) / SUN_DIR.x;
            float lo = max(0.0, min(tx0, tx1));
            float hi = max(tx0, tx1);
            if (hi > lo) {
                float ds = (hi - lo) / 12.0;
                for (int k = 0; k < 12; k++) {
                    tauUp += fogDensity(pSub + SUN_DIR * (lo + (float(k) + 0.5) * ds), ang) * ds;
                }
            }
        }
        float rayVis = exp(-tauUp * 1.95) * shaft;
        accum += L.keyCol * rayVis * (0.032 * phaseWeight * dsChord);
    }
    return accum;
}

void marchFog(vec3 ro, vec3 rd, float tMax, LightRig L, float ang,
              out vec3 outScatter, out float outTrans) {
    outScatter = vec3(0.0);
    outTrans = 1.0;

    float mu = dot(rd, L.keyDir);
    float phaseFwd  = phaseHG(mu, 0.68);
    float phaseBack = phaseHG(mu, -0.22);
    float phaseWeight = 0.38 + 2.1 * mix(phaseBack, phaseFwd, 0.68);

    vec2 s1 = intersectBox(ro, rd, B1_MIN, B1_MAX);
    vec2 s2 = intersectBox(ro, rd, B2_MIN, B2_MAX);
    float a1 = max(0.0, s1.x), b1 = min(s1.y, tMax);
    float a2 = max(0.0, s2.x), b2 = min(s2.y, tMax);

    if (a1 <= a2) {
        marchStrandBox(ro, rd, a1, b1, L, ang, phaseWeight, outScatter, outTrans);
        marchStrandBox(ro, rd, a2, b2, L, ang, phaseWeight, outScatter, outTrans);
    } else {
        marchStrandBox(ro, rd, a2, b2, L, ang, phaseWeight, outScatter, outTrans);
        marchStrandBox(ro, rd, a1, b1, L, ang, phaseWeight, outScatter, outTrans);
    }

    outScatter += evalShaftAirChord(ro, rd, tMax, L, ang, phaseWeight) * mix(0.35, 1.0, outTrans);
}

// ----------------------------------------------------------------------------
// Analytical Optical-Depth Diagnostic View (uOpen >= 0.5)
// ----------------------------------------------------------------------------

vec3 renderOpticalDepthView(vec3 ro, vec3 rd, float tSolid, float ang) {
    vec2 span = intersectBox(ro, rd, VOL_MIN, VOL_MAX);

    float tau = 0.0;
    float edgeHighlight = 0.0;

    if (span.y > max(0.0, span.x)) {
        vec3 pEnter = ro + rd * max(0.0, span.x);
        vec3 uvw = (pEnter - VOL_MIN) / (VOL_MAX - VOL_MIN);
        vec3 edgeDist = min(uvw, 1.0 - uvw);
        float min2 = min(max(edgeDist.x, edgeDist.y), min(max(edgeDist.y, edgeDist.z), max(edgeDist.x, edgeDist.z)));
        edgeHighlight = (1.0 - smoothstep(0.0, 0.012, min2)) * 0.24;
    }

    vec2 s1 = intersectBox(ro, rd, B1_MIN, B1_MAX);
    float a1 = max(0.0, s1.x), b1 = min(s1.y, tSolid);
    if (a1 < b1) {
        float ds = (b1 - a1) / 64.0;
        for (int i = 0; i < 64; i++) {
            tau += fogDensity(ro + rd * (a1 + (float(i) + 0.5) * ds), ang) * ds;
        }
    }

    vec2 s2 = intersectBox(ro, rd, B2_MIN, B2_MAX);
    float a2 = max(0.0, s2.x), b2 = min(s2.y, tSolid);
    if (a2 < b2) {
        float ds = (b2 - a2) / 64.0;
        for (int i = 0; i < 64; i++) {
            tau += fogDensity(ro + rd * (a2 + (float(i) + 0.5) * ds), ang) * ds;
        }
    }

    float opacity = 1.0 - exp(-tau);
    vec3 c0 = vec3(0.036, 0.048, 0.076);
    vec3 c1 = vec3(0.09, 0.42, 0.58);
    vec3 c2 = vec3(0.88, 0.54, 0.16);
    vec3 c3 = vec3(0.96, 0.94, 0.88);

    vec3 ramp = mix(c0, c1, smoothstep(0.0, 0.28, opacity));
    ramp = mix(ramp, c2, smoothstep(0.28, 0.68, opacity));
    ramp = mix(ramp, c3, smoothstep(0.68, 0.95, opacity));
    ramp += vec3(0.18, 0.26, 0.36) * edgeHighlight * (1.0 - 0.6 * opacity);

    if (uLightMode == 1) {
        float gray = mix(0.055, 0.92, opacity) + edgeHighlight * 0.35;
        return vec3(clamp(gray, 0.04, 0.96));
    }
    return ramp;
}

// ----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Narkowicz)
// ----------------------------------------------------------------------------

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Main
// ----------------------------------------------------------------------------

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    float phase = fract(uTime / 3.0);
    float ang = TAU * phase;

    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        // ~2.6x macro close-up on Strand 1 sunlit wisps & perforations, cleanly outside VOL_MAX.z = 1.2 and free of oculus glare
        ta = vec3(-1.34, 0.54, -0.02);
        ro = vec3(-1.62, 0.52, 2.04);
        fl = 2.18;
    } else {
        // Hero framing showing stone oculus pier, Strand 1, long empty gap, Strand 2, and receiving pier
        ta = vec3(0.04, 0.20, -0.02);
        ro = vec3(0.10, 0.36, 5.56);
        fl = 1.48;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + fl * ww);

    LightRig L = getLightRig(uLightMode);

    // 1. Solid stage raymarch
    float tSolid = 14.0;
    int hitMat = MAT_FLOOR;
    bool hit = false;
    float tRay = 0.05;
    for (int i = 0; i < 96; i++) {
        vec3 p = ro + rd * tRay;
        vec2 h = mapStage(p);
        float thresh = 0.0008 * max(1.0, tRay * 0.4);
        if (h.x < thresh) {
            float lo = max(0.0, tRay - max(abs(h.x), 0.01));
            float hi = tRay;
            for (int k = 0; k < 4; k++) {
                float mid = 0.5 * (lo + hi);
                if (mapStage(ro + rd * mid).x < 0.0) hi = mid;
                else lo = mid;
            }
            tSolid = 0.5 * (lo + hi);
            hitMat = int(h.y + 0.5);
            hit = true;
            break;
        }
        tRay += max(h.x * 0.55, 0.0003);
        if (tRay > 14.0) break;
    }

    // 2. Optical-depth diagnostic toggle (uOpen >= 0.5)
    if (uOpen >= 0.5) {
        vec3 odCol = renderOpticalDepthView(ro, rd, tSolid, ang);
        odCol = pow(max(odCol, vec3(0.0)), vec3(1.0 / 2.2));
        if (uLightMode == 1) {
            float g = dot(odCol, vec3(0.2126, 0.7152, 0.0722));
            odCol = vec3(g);
        }
        fragColor = vec4(odCol, 1.0);
        return;
    }

    // 3. Shade solid surface or sky
    vec3 bgCol = evalSky(rd, L);
    vec3 sceneCol = bgCol;
    if (hit) {
        vec3 p = ro + rd * tSolid;
        float eps = (hitMat == MAT_FLOOR) ? 0.0025 : 0.0014;
        vec3 n = calcNormal(p, eps);
        sceneCol = shadeSolid(p, n, rd, hitMat, L, bgCol, ang);
    }

    // 4. Raymarch sparse volumetric fog strands
    vec3 fogLight;
    float fogTrans;
    marchFog(ro, rd, tSolid, L, ang, fogLight, fogTrans);

    vec3 col = sceneCol * fogTrans + fogLight;

    // 5. ACES filmic tonemapping + dark-floor calibration + sRGB gamma
    col = acesToneMap(col * 0.96);
    col = min(col, vec3(0.985));

    float vig = 1.0 - 0.14 * dot(uv, uv);
    col *= clamp(vig, 0.84, 1.0);

    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    col = max(col, vec3(0.022));

    if (uLightMode == 1) {
        float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(lum);
    }

    fragColor = vec4(col, 1.0);
}
