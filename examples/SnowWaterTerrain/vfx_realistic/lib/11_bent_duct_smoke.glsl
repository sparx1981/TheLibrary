#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 11_bent_duct_smoke.glsl
// Physically grounded volumetric study: divergence-controlled smoke flowing
// through a transparent 90-degree borosilicate glass elbow duct with machined
// flanges and an interior metallic baffle inside the bend.
//
// Canonical Elbow-Duct Geometry (duct-local XY extruded along Z in [-0.30, 0.30]):
//   - World offset: DUCT_OFFSET = (0.0, 0.96, 0.0) resting on lab bench y = 0.0
//   - Bend center C = (-0.15, 0.15), centerline radius R_bend = 0.70
//   - Channel inner width W = 0.60 (r_in = 0.30, R_inner = 0.40, R_outer = 1.00)
//   - Glass wall thickness t_wall = 0.045, cross-section corner radius 0.055
//   - Inlet leg: horizontal along +x, x in [-0.85, -0.15], centerline y = -0.55
//   - Outlet leg: vertical along +y, y in [0.15, 0.85], centerline x = +0.55
//   - Interior baffle: anchored at outer wall (r = 1.00) at theta = -PI/4,
//     protruding radially inward to r = 0.70 (length 0.30, thickness 0.05)
//
// Controls:
//   - uTime: elapsed seconds, seamless 3.0s loop (hero sampled at t = 1.2)
//   - uOpen: 0.0 = enclosed transparent glass duct;
//            0.0..0.5 = opens front glass/flange/baffle cutaway along z = 0.06;
//            0.5..1.0 = thins smoke veil and overlays divergence-free velocity
//                       streamlines & speed contours for flow inspection
//   - uLightMode: 0 = Hero studio-lab volumetric lighting
//                 1 = Neutral grayscale study (strict R == G == B)
//                 2 = Grazing raking key light
//                 3 = Strong backlit Mie-scattering rim light
//   - uCamMode:   0 = Hero framing (full elbow duct, bench & outlet plume)
//                 1 = ~2.5x Macro close-up on interior baffle tip & wake eddies
// ============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const vec3  DUCT_OFFSET = vec3(0.0, 0.96, 0.0);
const vec2  BEND_C      = vec2(-0.15, 0.15);
const float R_BEND      = 0.70;
const float W_HALF      = 0.30;
const float T_WALL      = 0.045;
const float CORNER_R    = 0.055;
const float S_BAFFLE    = 0.70 + 0.70 * (0.25 * PI); // ~1.24978
const float THETA_BAF   = -0.25 * PI;

// Opaque material IDs
const int MAT_BENCH   = 0;
const int MAT_FLANGE  = 1;
const int MAT_BAFFLE  = 2;
const int MAT_CRADLE  = 3;

// ----------------------------------------------------------------------------
// NaN-Safe Math & Hashing Utilities
// ----------------------------------------------------------------------------

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

// David Hoskins — Hash without Sine (MIT)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

// Jorge Jimenez — Interleaved Gradient Noise
float ign(vec2 fragCoord) {
    vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(fragCoord, magic.xy)));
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
    const mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float billowFbm3(vec3 p) {
    float v = 0.0;
    float a = 0.50;
    float norm = 0.0;
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        float n = noise3(p);
        float b = 1.0 - abs(n * 2.0 - 1.0);
        b = b * b;
        v += a * b;
        norm += a;
        p = m * p * 2.06 + vec3(13.7, -9.4, 21.3);
        a *= 0.50;
    }
    return v / norm;
}

float billowFbm3Low(vec3 p) {
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    float n1 = 1.0 - abs(noise3(p) * 2.0 - 1.0);
    float n2 = 1.0 - abs(noise3(m * p * 2.06 + vec3(13.7, -9.4, 21.3)) * 2.0 - 1.0);
    return 0.66 * (n1 * n1) + 0.34 * (n2 * n2);
}

// ----------------------------------------------------------------------------
// SDF Primitives (Inigo Quilez constructions)
// ----------------------------------------------------------------------------

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdRoundBox2(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float sdCapsule2(vec2 p, vec2 a, vec2 b, float r) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ----------------------------------------------------------------------------
// Canonical 90-Degree Elbow-Duct & Baffle Geometry
// ----------------------------------------------------------------------------

// Distance in XY to the unclamped 3-piece elbow centerline
float ductCenterDistXY(vec2 xy) {
    // Piece 1: inlet horizontal centerline ray (-inf, -0.15] at y = -0.55
    float d1 = length(xy - vec2(min(xy.x, -0.15), -0.55));
    // Piece 2: 90-degree arc centered at (-0.15, 0.15), R = 0.70, theta in [-PI/2, 0]
    vec2 v = xy - BEND_C;
    float ang = (abs(v.x) + abs(v.y) > 1e-6) ? atan(v.y, v.x) : -0.25 * PI;
    ang = clamp(ang, -0.5 * PI, 0.0);
    vec2 p2 = BEND_C + R_BEND * vec2(cos(ang), sin(ang));
    float d2 = length(xy - p2);
    // Piece 3: outlet vertical centerline ray [0.15, +inf) at x = +0.55
    float d3 = length(xy - vec2(0.55, max(xy.y, 0.15)));
    return min(d1, min(d2, d3));
}

// Signed distance to the inner fluid cavity (negative inside fluid channel)
float sdDuctCavity(vec3 p) {
    vec3 q = p - DUCT_OFFSET;
    float dCenter = ductCenterDistXY(q.xy);
    float dCross = sdRoundBox2(vec2(dCenter, q.z), vec2(W_HALF), CORNER_R);
    // Open at inlet (q.x = -0.85) and outlet (q.y = +0.85)
    float dEnds = max(-0.85 - q.x, q.y - 0.85);
    return max(dCross, dEnds);
}

// Signed distance to the transparent borosilicate glass shell
float sdGlassDuct(vec3 p) {
    vec3 q = p - DUCT_OFFSET;
    float dCenter = ductCenterDistXY(q.xy);
    float dCrossCav = sdRoundBox2(vec2(dCenter, q.z), vec2(W_HALF), CORNER_R);
    float dCrossOut = dCrossCav - T_WALL;

    // Hollow shell open at inlet (q.x = -0.85) and outlet (q.y = +0.85)
    float dShell = max(dCrossOut, -dCrossCav);
    dShell = max(dShell, -0.85 - q.x);
    dShell = max(dShell, q.y - 0.85);

    // Smooth cutaway when uOpen > 0 (opens front viewing window cleanly)
    float cutOpen = smoothstep(0.02, 0.50, sat(uOpen));
    if (cutOpen > 0.001) {
        float zCut = mix(0.42, 0.06, cutOpen);
        dShell = smax(dShell, q.z - zCut, 0.006);
    }

    return dShell;
}

// Interior baffle inside the 45-degree bend (anchored at outer wall r = 1.00)
float sdBaffle(vec3 p) {
    vec3 q = p - DUCT_OFFSET;
    vec2 dir = vec2(cos(THETA_BAF), sin(THETA_BAF)); // (0.7071, -0.7071)
    vec2 a = BEND_C + 1.015 * dir; // embedded into outer wall
    vec2 b = BEND_C + 0.700 * dir; // rounded tip at r = 0.70
    float d2 = sdCapsule2(q.xy, a, b, 0.025);
    // Span Z interior cleanly, matching cutaway plane when uOpen > 0
    float dB = smax(d2, abs(q.z) - 0.305, 0.006);
    float cutOpen = smoothstep(0.02, 0.50, sat(uOpen));
    if (cutOpen > 0.001) {
        float zCut = mix(0.42, 0.06, cutOpen);
        dB = smax(dB, q.z - zCut, 0.006);
    }
    return dB;
}

// Machined anodized flanges & hex bolts at inlet/outlet, plus elbow cradle
float sdFlangesAndCradle(vec3 p, out int subMat) {
    vec3 q = p - DUCT_OFFSET;
    subMat = MAT_FLANGE;

    // Inlet flange collar at q.x in [-0.885, -0.820], centered at (q.y = -0.55, q.z = 0)
    vec3 qIn = q - vec3(-0.852, -0.55, 0.0);
    float dInOuter = sdRoundBox(qIn, vec3(0.033, 0.410, 0.410), 0.045);
    float dInInner = sdRoundBox2(vec2(qIn.y, qIn.z), vec2(W_HALF), CORNER_R);
    float dIn = max(dInOuter, -dInInner);
    // Subtle machined bevel groove on flange rim
    float dInBolts = 1e5;
    vec2 bIn = abs(vec2(qIn.y, qIn.z)) - vec2(0.355, 0.355);
    dInBolts = sdCylinderY(vec3(bIn.x, qIn.x + 0.033, bIn.y), 0.020, 0.014);

    // Outlet flange collar at q.y in [0.820, 0.885], centered at (q.x = 0.55, q.z = 0)
    vec3 qOut = q - vec3(0.55, 0.852, 0.0);
    float dOutOuter = sdRoundBox(qOut, vec3(0.410, 0.033, 0.410), 0.045);
    float dOutInner = sdRoundBox2(vec2(qOut.x, qOut.z), vec2(W_HALF), CORNER_R);
    float dOut = max(dOutOuter, -dOutInner);
    vec2 bOut = abs(vec2(qOut.x, qOut.z)) - vec2(0.355, 0.355);
    float dOutBolts = sdCylinderY(vec3(bOut.x, qOut.y - 0.033, bOut.y), 0.020, 0.014);

    float dFlanges = min(min(dIn, dOut), min(dInBolts, dOutBolts));

    // Cutaway also slices the front flange lip cleanly so interior stays unobstructed
    float cutOpen = smoothstep(0.02, 0.50, sat(uOpen));
    if (cutOpen > 0.001) {
        float zCut = mix(0.48, 0.06, cutOpen);
        dFlanges = smax(dFlanges, q.z - zCut, 0.006);
    }

    // Low-profile support saddle cradling the bottom of the elbow on bench y = 0.0
    vec3 qCrad = p - vec3(-0.08, 0.045, 0.0);
    float dSaddle = sdRoundBox(qCrad, vec3(0.28, 0.045, 0.24), 0.016);
    float dFootIn = sdRoundBox(p - vec3(-0.852, 0.014, 0.0), vec3(0.055, 0.014, 0.435), 0.006);
    // Carve outer duct contour out of saddle so it hugs the glass cleanly
    float dCenter = ductCenterDistXY(q.xy);
    float dOuterCarve = sdRoundBox2(vec2(dCenter, q.z), vec2(W_HALF + T_WALL), CORNER_R + T_WALL * 0.5);
    dSaddle = smax(dSaddle, -dOuterCarve, 0.008);
    float dCradle = min(dSaddle, dFootIn);
    if (cutOpen > 0.001) {
        float zCut = mix(0.48, 0.06, cutOpen);
        dCradle = smax(dCradle, q.z - zCut, 0.006);
    }

    if (dCradle < dFlanges) {
        subMat = MAT_CRADLE;
        return dCradle;
    }
    return dFlanges;
}

// Grounded lab bench SDF (y = 0)
float sdBench(vec3 p) {
    return p.y;
}

struct HitInfo {
    float d;
    int matId;
};

HitInfo mapOpaque(vec3 p) {
    HitInfo res;
    res.d = sdBench(p);
    res.matId = MAT_BENCH;

    // Bounding check around duct rig
    if (length(p - vec3(0.0, 1.0, 0.0)) < 2.2) {
        int subMat;
        float dFC = sdFlangesAndCradle(p, subMat);
        if (dFC < res.d) {
            res.d = dFC;
            res.matId = subMat;
        }
        float dBaf = sdBaffle(p);
        if (dBaf < res.d) {
            res.d = dBaf;
            res.matId = MAT_BAFFLE;
        }
    }
    return res;
}

float mapOpaqueDist(vec3 p) {
    return mapOpaque(p).d;
}

// Unit-sign tetrahedral SDF normals
vec3 calcOpaqueNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapOpaqueDist(p + k.xyy * eps) +
        k.yyx * mapOpaqueDist(p + k.yyx * eps) +
        k.yxy * mapOpaqueDist(p + k.yxy * eps) +
        k.xxx * mapOpaqueDist(p + k.xxx * eps)
    );
}

vec3 calcGlassNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * sdGlassDuct(p + k.xyy * eps) +
        k.yyx * sdGlassDuct(p + k.yyx * eps) +
        k.yxy * sdGlassDuct(p + k.yxy * eps) +
        k.xxx * sdGlassDuct(p + k.xxx * eps)
    );
}

// Safe soft shadows (no ph zebra banding)
float calcSolidShadow(vec3 ro, vec3 rd, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 32; i++) {
        float h = mapOpaqueDist(ro + rd * t);
        if (h < 0.001) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > tMax) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.016 + 0.055 * float(i);
        float d = mapOpaqueDist(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return sat(1.0 - 2.4 * occ);
}

// ----------------------------------------------------------------------------
// Curvilinear Duct Coordinates & Divergence-Controlled Flow Field
// ----------------------------------------------------------------------------

// Computes curvilinear duct coordinates:
//   sAlong: arc-length along centerline (0 at inlet, 0.70 bend start, 1.25 baffle, 1.80 bend end, 2.50 outlet)
//   eta:    cross-channel normalized offset (-1 = outer wall, +1 = inner wall)
//   tDir:   2D tangent unit vector along flow
//   nIn:    2D normal unit vector pointing toward inner wall
void getDuctFrame(vec2 xy, out float sAlong, out float eta, out vec2 tDir, out vec2 nIn) {
    if (xy.x <= -0.15 && xy.y < 0.15) {
        sAlong = xy.x + 0.85;
        eta = (xy.y - (-0.55)) / W_HALF;
        tDir = vec2(1.0, 0.0);
        nIn = vec2(0.0, 1.0);
    } else if (xy.y >= 0.15 && xy.x > -0.15) {
        sAlong = 0.70 + 0.70 * (0.5 * PI) + (xy.y - 0.15);
        eta = (0.55 - xy.x) / W_HALF;
        tDir = vec2(0.0, 1.0);
        nIn = vec2(-1.0, 0.0);
    } else {
        vec2 v = xy - BEND_C;
        float r = max(length(v), 1e-4);
        float ang = clamp(atan(v.y, v.x), -0.5 * PI, 0.0);
        sAlong = 0.70 + (ang + 0.5 * PI) * R_BEND;
        eta = (R_BEND - r) / W_HALF;
        tDir = vec2(-sin(ang), cos(ang));
        nIn = vec2(-cos(ang), -sin(ang));
    }
}

// Effective separating streamline height eta_sep(s) around the baffle
float evalSepEta(float s) {
    float up = smoothstep(S_BAFFLE - 0.54, S_BAFFLE - 0.02, s);
    float down = exp(-max(s - S_BAFFLE, 0.0) / 0.62);
    float hump = (s < S_BAFFLE) ? up : down;
    return -1.0 + 1.08 * hump;
}

// Analytical divergence-free streamfunction Psi(s, eta, phase)
// Combining main deflected channel flow + coherent shedding baffle-tip vortex street
float evalStreamPsi(float s, float eta, float phase) {
    float etaSep = evalSepEta(s);
    float jetW = max(1.0 - etaSep, 0.42);
    // Base channel streamfunction: 0 along separating streamline, 1 at inner wall
    float psi = (eta - etaSep) / jetW;

    // 4 coherent alternating vortices peeling off the baffle tip into the leeward wake
    if (s > S_BAFFLE - 0.10 && s < 2.85) {
        for (int k = 0; k < 4; k++) {
            float fk = float(k);
            float uk = fract(phase + fk * 0.25);
            float amp = smoothstep(0.0, 0.14, uk) * (1.0 - smoothstep(0.74, 1.0, uk));
            if (amp > 0.002) {
                float sgn = (k == 0 || k == 2) ? 1.0 : -1.0;
                float sk = S_BAFFLE + 0.04 + uk * 1.48;
                float ek = mix(0.03, -0.32, smoothstep(0.0, 0.42, uk))
                         + 0.14 * sgn * smoothstep(0.08, 0.50, uk);
                vec2 dv = vec2(s - sk, (eta - ek) * W_HALF);
                float r2 = dot(dv, dv);
                psi += sgn * amp * 0.26 * exp(-r2 / 0.030);
            }
        }
    }
    return psi;
}

// 2D divergence-free velocity vector in duct XY plane (v_s, v_eta) and speed
vec2 evalVelocity2D(vec2 xy, float phase, out float speedOut) {
    const float h = 0.015;
    float s0, e0, sx, ex, sy, ey;
    vec2 td, ni;
    getDuctFrame(xy, s0, e0, td, ni);
    getDuctFrame(xy + vec2(h, 0.0), sx, ex, td, ni);
    getDuctFrame(xy + vec2(0.0, h), sy, ey, td, ni);

    float p0 = evalStreamPsi(s0, e0, phase);
    float px = evalStreamPsi(sx, ex, phase);
    float py = evalStreamPsi(sy, ey, phase);

    // u = (dPsi/dy, -dPsi/dx) -> strictly divergence-free
    vec2 v = vec2((py - p0) / h, -(px - p0) / h);
    speedOut = length(v);
    return v;
}

// Dual-phase flow-map seamless curl-warped turbulence (zero seam over 3.0s)
float ductTurbulence(vec3 q, float sAlong, float eta, float psi, float phase) {
    // Two staggered advection phases blended via sin^2 + cos^2 == 1.0
    float p0 = phase;
    float p1 = fract(phase + 0.5);
    float w0 = sq(sin(PI * p0));
    float w1 = 1.0 - w0;

    float L_adv = 1.65;
    float throatBoost = 1.0 + 0.34 * exp(-sq((sAlong - S_BAFFLE) / 0.32));

    // Coherent Lamb-Oseen vortex roll-up twist behind the baffle tip (4 vortices / 3.0s)
    vec2 vortexTwist = vec2(0.0);
    if (sAlong > S_BAFFLE - 0.08 && sAlong < 2.80) {
        for (int k = 0; k < 4; k++) {
            float fk = float(k);
            float uk = fract(phase + fk * 0.25);
            float amp = smoothstep(0.0, 0.14, uk) * (1.0 - smoothstep(0.74, 1.0, uk));
            if (amp > 0.002) {
                float sgn = (k == 0 || k == 2) ? 1.0 : -1.0;
                float sk = S_BAFFLE + 0.04 + uk * 1.48;
                float ek = mix(0.03, -0.32, smoothstep(0.0, 0.42, uk))
                         + 0.14 * sgn * smoothstep(0.08, 0.50, uk);
                vec2 dv = vec2(sAlong - sk, (eta - ek) * W_HALF);
                float r2 = dot(dv, dv);
                float wRot = sgn * amp * 2.6 * exp(-r2 / 0.036);
                vortexTwist += vec2(-dv.y, dv.x) * wRot;
            }
        }
    }

    vec3 flowCoord0 = vec3(sAlong * 2.2 - p0 * L_adv * throatBoost + vortexTwist.x * 1.8, psi * 2.4 + vortexTwist.y * 2.2, q.z * 3.1);
    vec3 flowCoord1 = vec3(sAlong * 2.2 - p1 * L_adv * throatBoost + vortexTwist.x * 1.8, psi * 2.4 + vortexTwist.y * 2.2, q.z * 3.1);

    // Secondary helical curl harmonic locked to integer multiples of TAU*phase
    float swirl = sin(sAlong * 5.8 - 2.0 * TAU * phase) * 0.15;
    flowCoord0.yz += vec2(swirl, cos(sAlong * 5.8 - 2.0 * TAU * phase) * 0.13);
    flowCoord1.yz += vec2(swirl, cos(sAlong * 5.8 - 2.0 * TAU * phase) * 0.13);

    float b0 = billowFbm3(flowCoord0 * 1.60);
    float b1 = billowFbm3(flowCoord1 * 1.60 + vec3(7.3, -4.1, 2.9));
    float fine0 = billowFbm3Low(flowCoord0 * 3.65 + vec3(-2.1, 5.4, 1.7));
    float fine1 = billowFbm3Low(flowCoord1 * 3.65 + vec3(5.2, 1.3, 4.6));
    float baseTurb = b0 * w0 + b1 * w1;
    float fineTurb = fine0 * w0 + fine1 * w1;
    return clamp(baseTurb * 0.82 + fineTurb * 0.24 - 0.03, 0.0, 1.0);
}

// Fast 2-octave turbulence for Beer-Lambert light shadow marching
float ductTurbulenceLow(vec3 q, float sAlong, float eta, float psi, float phase) {
    float p0 = phase;
    float p1 = fract(phase + 0.5);
    float w0 = sq(sin(PI * p0));
    float w1 = 1.0 - w0;
    float L_adv = 1.65;
    float wakeEnv = smoothstep(S_BAFFLE - 0.02, S_BAFFLE + 0.22, sAlong)
                  * (1.0 - smoothstep(2.25, 2.85, sAlong));
    float vArg = (sAlong - S_BAFFLE) * 8.4 - 3.0 * TAU * phase;
    float swirlS = wakeEnv * 0.18 * cos(vArg);
    vec3 f0 = vec3(sAlong * 2.1 - p0 * L_adv + swirlS, psi * 2.4, q.z * 3.1);
    vec3 f1 = vec3(sAlong * 2.1 - p1 * L_adv + swirlS, psi * 2.4, q.z * 3.1);
    return billowFbm3Low(f0 * 1.55) * w0 + billowFbm3Low(f1 * 1.55 + vec3(7.3, -4.1, 2.9)) * w1;
}

// Volumetric smoke density inside the duct and rising from the top outlet
float sampleDuctSmoke(vec3 p, float phase, bool highDetail, out float wakeFactor) {
    wakeFactor = 0.0;
    vec3 q = p - DUCT_OFFSET;

    // Quick bounding cull
    if (q.x < -0.92 || q.x > 0.96 || q.y < -0.92 || q.y > 1.76 || abs(q.z) > 0.36) return 0.0;

    // Clip smoke cleanly at cutaway plane when uOpen > 0 so cut baffle face & streamlines stay unobstructed
    float cutOpen = smoothstep(0.02, 0.50, sat(uOpen));
    float cutMask = 1.0;
    if (cutOpen > 0.001) {
        float zCut = mix(0.42, 0.06, cutOpen);
        if (q.z > zCut + 0.012) return 0.0;
        cutMask = smoothstep(zCut + 0.012, zCut - 0.030, q.z);
    }

    float sAlong, eta;
    vec2 tDir, nIn;
    getDuctFrame(q.xy, sAlong, eta, tDir, nIn);

    // Distance to interior fluid wall (strict boundary-layer clearance so smoke never bleeds into glass)
    float wallMask = 1.0;
    float outH = max(q.y - 0.85, 0.0);
    if (q.y <= 0.85) {
        // Inside duct: must stay strictly inside inner cavity with clean wall margin
        float dCenter = ductCenterDistXY(q.xy);
        float dCav = sdRoundBox2(vec2(dCenter, q.z), vec2(W_HALF), CORNER_R);
        if (dCav > -0.004) return 0.0;
        wallMask = smoothstep(-0.004, -0.072, dCav);
        // Emerge cleanly through the inlet mouth (-0.86) without a blunt cotton-ball cap
        wallMask *= smoothstep(-0.865, -0.805, q.x);
    } else {
        // Buoyant plume exiting vertical outlet (contracts smoothly from square duct to circular curls)
        float spread = max(W_HALF * 0.78 - outH * 0.14, 0.08);
        vec2 offOut = vec2(q.x - 0.55 - 0.065 * sin(outH * 4.6 - TAU * phase), q.z);
        float roundBlend = mix(CORNER_R, spread, smoothstep(0.0, 0.45, outH));
        float dOut = sdRoundBox2(offOut, vec2(spread), roundBlend);
        if (dOut > 0.04) return 0.0;
        wallMask = smoothstep(0.04, -0.11, dOut);
    }

    wallMask *= cutMask;
    if (wallMask <= 0.002) return 0.0;

    // Exclude solid baffle body & tip with clean physical boundary-layer clearance (zero bleed)
    float dBaf = sdBaffle(p);
    if (dBaf < 0.012) return 0.0;
    float bafEdge = smoothstep(0.012, 0.045, dBaf);

    float etaSep = evalSepEta(sAlong);
    float psi = evalStreamPsi(sAlong, eta, phase);

    // Smooth intake boundary-layer filaments at inlet merging into turbulent bend flow
    float inletZone = 1.0 - smoothstep(0.15, 0.85, sAlong);
    float intakeStreaks = mix(1.0, 0.80 + 0.20 * cos(eta * 16.0 + 0.5 * sin(sAlong * 5.0 - TAU * phase)), inletZone);
    float intakeZ = mix(1.0, 0.84 + 0.16 * cos(q.z * 18.0), inletZone);

    // Focus smoke into a continuous stream at inlet that widens into full bend eddies
    float inletFocus = mix(0.38, 0.48, smoothstep(0.0, 0.78, sAlong));
    float ribbonCore  = exp(-sq((psi - 0.48) / inletFocus)) * intakeStreaks * intakeZ;
    float ribbonShear = exp(-sq((psi - 0.14) / 0.20));
    float ribbonInner = 0.36 * exp(-sq((psi - 0.78) / 0.18)) * smoothstep(0.20, 0.70, sAlong);

    // Upstream baffle impingement curl (smoke hits baffle face and deflects)
    float impinge = exp(-sq((sAlong - (S_BAFFLE - 0.13)) / 0.16)) * smoothstep(0.25, -0.82, eta);

    // Leeward recirculation eddy directly behind the baffle + 4 coherent shed Kármán vortices
    float wakeVortices = 0.0;
    if (sAlong > S_BAFFLE - 0.04 && sAlong < 2.75) {
        // Persistent leeward recirculation pocket right behind baffle face
        vec2 dvRec = vec2(sAlong - (S_BAFFLE + 0.20), (eta + 0.36) * W_HALF);
        float rRec = length(dvRec);
        float angRec = atan(dvRec.y, dvRec.x);
        float spiralRec = 0.45 + 0.55 * sin(angRec * 2.0 + rRec * 26.0 - 2.0 * TAU * phase);
        wakeVortices = 0.62 * exp(-sq(rRec / 0.18)) * spiralRec;

        for (int k = 0; k < 4; k++) {
            float fk = float(k);
            float uk = fract(phase + fk * 0.25);
            float amp = smoothstep(0.0, 0.14, uk) * (1.0 - smoothstep(0.76, 1.0, uk));
            if (amp > 0.002) {
                float sgn = (k == 0 || k == 2) ? 1.0 : -1.0;
                float sk = S_BAFFLE + 0.05 + uk * 1.44;
                float ek = mix(-0.04, -0.34, smoothstep(0.0, 0.42, uk))
                         + 0.18 * sgn * smoothstep(0.08, 0.50, uk);
                vec2 dv = vec2(sAlong - sk, (eta - ek) * W_HALF);
                float r = length(dv);
                float ang = atan(dv.y, dv.x);
                float ringRad = mix(0.075, 0.165, uk);
                float spiral = 0.50 + 0.50 * sin(ang * 2.0 + r * 28.0 - sgn * TAU * phase);
                float ring = exp(-sq((r - ringRad) / 0.068)) * (0.55 + 0.45 * spiral)
                           + 0.38 * exp(-sq(r / 0.088));
                wakeVortices = max(wakeVortices, amp * ring);
            }
        }
    }
    float inWake = smoothstep(S_BAFFLE + 0.02, S_BAFFLE + 0.20, sAlong)
                 * (1.0 - smoothstep(2.30, 2.74, sAlong))
                 * smoothstep(etaSep + 0.18, etaSep - 0.62, eta);
    float wakeSmoke = max(wakeVortices * 0.92, inWake * 0.14);
    wakeFactor = sat(inWake + wakeVortices + 0.72 * ribbonShear);

    // Layered Z depth (cleaner boundary layer near inlet glass walls, fuller in bend & wake)
    float zSpread = mix(0.78, 1.0, smoothstep(0.0, 0.65, sAlong));
    float zProf = 1.0 - 0.48 * sq(q.z / (W_HALF * zSpread));
    if (zProf <= 0.02) return 0.0;

    float baseEnv = (ribbonCore * 0.68 + ribbonShear * 0.48 + ribbonInner + impinge * 0.58 + wakeSmoke * 0.86) * zProf;
    baseEnv *= wallMask * bafEdge;
    if (baseEnv <= 0.01) return 0.0;

    float turb = highDetail
        ? ductTurbulence(q, sAlong, eta, psi, phase)
        : ductTurbulenceLow(q, sAlong, eta, psi, phase);

    // Buoyant gradual taper into fine translucent curls above the outlet flange
    float outletFade = (1.0 - smoothstep(0.06, 0.84, outH + 0.30 * (1.0 - turb))) * exp(-outH * 0.65);
    baseEnv *= outletFade;
    if (baseEnv <= 0.01) return 0.0;

    // Non-saturating density ramp so dense core retains rich internal folds & crevices
    float carve = mix(0.46, 0.72, smoothstep(0.25, 1.95, sAlong));
    float field = baseEnv - carve * (1.0 - turb);
    float dens = smoothstep(0.08, 0.72, field) * (0.38 + 0.62 * turb);

    float densScale = mix(4.1, 3.1, smoothstep(0.5, 2.4, sAlong));
    float inspectThin = mix(1.0, 0.24, smoothstep(0.45, 0.95, sat(uOpen)));
    return dens * densScale * inspectThin;
}

// ----------------------------------------------------------------------------
// Lighting Rig & Studio Softbox Environment
// ----------------------------------------------------------------------------

struct LightRig {
    vec3 keyDir;
    vec3 keyCol;
    vec3 rimDir;
    vec3 rimCol;
    vec3 ambCool;
    vec3 ambWarm;
    float mieBoost;
    float bgScale;
};

LightRig getLightRig(int mode) {
    LightRig L;
    if (mode == 1) {
        // Strict neutral grayscale study (R == G == B)
        L.keyDir   = normalize(vec3(-0.74, 0.56, -0.37));
        L.keyCol   = vec3(2.85);
        L.rimDir   = normalize(vec3(-0.55, 0.42, -0.72));
        L.rimCol   = vec3(1.55);
        L.ambCool  = vec3(0.24);
        L.ambWarm  = vec3(0.22);
        L.mieBoost = 1.05;
        L.bgScale  = 0.85;
    } else if (mode == 2) {
        // Grazing raking key light from front-right
        L.keyDir   = normalize(vec3(0.92, 0.22, 0.32));
        L.keyCol   = vec3(1.00, 0.91, 0.76) * 3.15;
        L.rimDir   = normalize(vec3(-0.78, 0.32, -0.54));
        L.rimCol   = vec3(0.68, 0.82, 1.00) * 1.45;
        L.ambCool  = vec3(0.15, 0.20, 0.28);
        L.ambWarm  = vec3(0.36, 0.26, 0.16);
        L.mieBoost = 0.95;
        L.bgScale  = 0.75;
    } else if (mode == 3) {
        // Strong backlit Mie-scattering rim light
        L.keyDir   = normalize(vec3(-0.42, 0.34, -0.84));
        L.keyCol   = vec3(1.00, 0.80, 0.48) * 3.85;
        L.rimDir   = normalize(vec3(-0.34, 0.26, -0.90));
        L.rimCol   = vec3(1.00, 0.76, 0.40) * 2.40;
        L.ambCool  = vec3(0.14, 0.19, 0.28);
        L.ambWarm  = vec3(0.40, 0.26, 0.13);
        L.mieBoost = 1.85;
        L.bgScale  = 1.15;
    } else {
        // Mode 0: Hero studio-lab volumetric lighting
        L.keyDir   = normalize(vec3(-0.78, 0.48, -0.40));
        L.keyCol   = vec3(1.00, 0.84, 0.56) * 3.15;
        L.rimDir   = normalize(vec3(-0.56, 0.40, -0.72));
        L.rimCol   = vec3(0.86, 0.92, 1.00) * 1.90;
        L.ambCool  = vec3(0.14, 0.19, 0.28);
        L.ambWarm  = vec3(0.38, 0.26, 0.14);
        L.mieBoost = 1.40;
        L.bgScale  = 1.00;
    }
    return L;
}

// Studio softbox reflection environment for glass highlights & rim contrast
vec3 evalStudioEnv(vec3 d, vec3 p, float rough, LightRig L) {
    vec3 c = mix(vec3(0.024, 0.028, 0.036), vec3(0.11, 0.13, 0.16), smoothstep(-0.25, 0.80, d.y));
    vec3 a = safeNorm(d + vec3(0.04 * p.x, 0.02 * p.y, 0.05 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.05 + rough * 0.75;

    float topSoftbox = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.48) - 0.62, abs(uv.y - 0.14) - 0.72));
    float sideRim    = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.25) - 0.18, abs(uv.y + 0.08) - 1.35));
    float negFlag    = 1.0 - smoothstep(-blur, blur, max(abs(uv.y + 1.28) - 0.38, abs(uv.x) - 1.65));
    float above      = smoothstep(0.04, 0.22, a.y);

    vec3 keyBox  = (uLightMode == 1) ? vec3(1.95) : vec3(2.15, 2.04, 1.88);
    vec3 rimBox  = (uLightMode == 1) ? vec3(1.35) : vec3(1.22, 1.50, 1.92);
    c = c * (1.0 - 0.85 * negFlag * above) + above * (keyBox * topSoftbox + rimBox * sideRim);

    // Warm key specular lobe
    float sunDot = max(dot(d, L.keyDir), 0.0);
    c += L.keyCol * 0.28 * safePow(sunDot, 14.0);
    return c;
}

vec3 evalBackground(vec3 rd, vec2 uv, LightRig L) {
    vec3 baseLow  = vec3(0.012, 0.015, 0.020);
    vec3 baseHigh = vec3(0.026, 0.031, 0.040);
    vec3 bg = mix(baseLow, baseHigh, smoothstep(-0.30, 0.55, rd.y));

    // Soft studio radial backlight halo behind the elbow bend
    float glowCenter = exp(-dot(uv - vec2(-0.16, 0.08), uv - vec2(-0.16, 0.08)) * 2.4);
    float keyAlign = max(dot(rd, L.keyDir), 0.0);
    vec3 haloCol = (uLightMode == 1) ? vec3(0.13) : vec3(0.16, 0.13, 0.09);
    bg += haloCol * (glowCenter * 0.42 + safePow(keyAlign, 4.0) * 0.30) * L.bgScale;
    return bg;
}

// ----------------------------------------------------------------------------
// PBR Shading for Opaque Solids (Bench, Flanges, Cradle, Interior Baffle)
// ----------------------------------------------------------------------------

float D_GGX(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 0.0001);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    return (NoV / (NoV * (1.0 - k) + k)) * (NoL / (NoL * (1.0 - k) + k));
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * safePow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 shadeOpaque(vec3 p, vec3 n, vec3 rd, HitInfo hit, LightRig L, vec3 bgCol, float phase) {
    vec3 v = -rd;
    vec3 albedo = vec3(0.12);
    float rough = 0.5;
    float metal = 0.0;

    if (hit.matId == MAT_BENCH) {
        // Dark matte anodized optical lab bench with subtle brushed grain & grid marks
        float grain = fbm2(p.xz * vec2(12.0, 48.0));
        vec2 gridCell = abs(fract(p.xz * 2.5 + 0.5) - 0.5);
        float hole = smoothstep(0.032, 0.018, length(gridCell));
        albedo = mix(vec3(0.042, 0.046, 0.054), vec3(0.068, 0.074, 0.084), grain);
        albedo = mix(albedo, vec3(0.024, 0.026, 0.032), hole * 0.65);
        rough = mix(0.46, 0.64, grain);
        metal = 0.18;
    } else if (hit.matId == MAT_FLANGE) {
        // Brushed machined aluminum / stainless steel collar flanges
        float brush = fbm2(p.xy * vec2(42.0, 8.0) + p.z * 16.0);
        albedo = mix(vec3(0.30, 0.32, 0.35), vec3(0.46, 0.48, 0.52), brush);
        rough = mix(0.24, 0.38, brush);
        metal = 0.88;
    } else if (hit.matId == MAT_CRADLE) {
        // Matte dark anodized aluminum mounting cradle
        float micro = fbm2(p.xz * 28.0);
        albedo = mix(vec3(0.065, 0.070, 0.080), vec3(0.10, 0.11, 0.12), micro);
        rough = 0.42;
        metal = 0.65;
    } else {
        // MAT_BAFFLE: Dark matte anodized graphite vane inside the bend
        float brush = fbm2(p.xy * 34.0 + p.z * 12.0);
        albedo = mix(vec3(0.036, 0.040, 0.048), vec3(0.072, 0.078, 0.088), brush);
        rough = mix(0.46, 0.58, brush);
        metal = 0.45;
    }

    float shSolid = calcSolidShadow(p + n * 0.014, L.keyDir, 0.025, 3.6, 12.0);
    float ao = calcAO(p, n);

    // Volumetric smoke shadow cast onto bench & interior baffle
    float smokeTau = 0.0;
    for (int i = 0; i < 3; i++) {
        float sd = 0.18 + 0.34 * float(i);
        float wf;
        smokeTau += sampleDuctSmoke(p + L.keyDir * sd, phase, false, wf) * 0.20;
    }
    float shSmoke = exp(-smokeTau * 0.55);

    float sh = shSolid * shSmoke;

    vec3 h = safeNorm(L.keyDir + v);
    float NoL = max(dot(n, L.keyDir), 0.0);
    float NoV = max(dot(n, v), 0.001);
    float NoH = max(dot(n, h), 0.0);
    float VoH = max(dot(v, h), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metal);
    float D = D_GGX(NoH, rough);
    float G = G_SchlickGGX(NoV, NoL, rough);
    vec3  F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metal);
    vec3 direct = (kD * albedo / PI + spec) * L.keyCol * NoL * sh;

    // Studio environment reflection (gives metallic flanges & baffle crisp specular rims)
    vec3 reflDir = reflect(rd, n);
    vec3 envRefl = evalStudioEnv(reflDir, p, rough, L) * F_Schlick(NoV, F0) * (0.35 + 0.65 * ao);

    // Rim light on metallic edges & baffle tip
    float fres = safePow(1.0 - NoV, 3.5);
    float rimFacing = smoothstep(-0.20, 0.85, dot(n, L.rimDir));
    vec3 rim = L.rimCol * fres * rimFacing * (0.28 + 0.55 * metal) * shSolid;

    // Hemispheric & warm bench bounce fill
    vec3 hemi = mix(L.ambCool * 0.45, L.ambCool * 1.15, 0.5 + 0.5 * n.y) * albedo * (1.0 - 0.55 * metal) * ao;
    float nearBench = exp(-max(p.y, 0.0) * 1.6);
    vec3 bounce = albedo * L.ambWarm * clamp(0.5 - 0.5 * n.y, 0.0, 1.0) * nearBench * 0.55 * ao;

    vec3 col = direct + envRefl + rim + hemi + bounce;

    // Soft studio falloff on distant bench so there is zero harsh horizon line
    if (hit.matId == MAT_BENCH) {
        float dist = length(p.xz - vec2(0.0, 0.1));
        float farFade = smoothstep(1.9, 4.6, dist);
        float backFade = smoothstep(-0.6, -2.6, p.z);
        float blendBg = sat(max(farFade, backFade * 0.92));
        col = mix(col, bgCol, blendBg);
    }
    return col;
}

// ----------------------------------------------------------------------------
// Volumetric Smoke Raymarcher + uOpen Streamline Inspection
// ----------------------------------------------------------------------------

float hgPhase(float cosTheta, float g) {
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 0.001);
    return (1.0 - g2) / (4.0 * PI * safePow(denom, 1.5));
}

vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invR = 1.0 / (rd + sign(rd + 1e-7) * 1e-6);
    vec3 t0s = (bMin - ro) * invR;
    vec3 t1s = (bMax - ro) * invR;
    vec3 tSmaller = min(t0s, t1s);
    vec3 tBigger  = max(t0s, t1s);
    float tNear = max(max(tSmaller.x, tSmaller.y), tSmaller.z);
    float tFar  = min(min(tBigger.x, tBigger.y), tBigger.z);
    return vec2(max(tNear, 0.0), tFar);
}

// Analytical divergence-free streamline field for uOpen > 0.5 inspection
vec3 evalStreamlineOverlay(vec3 p, float phase, float visMask) {
    if (visMask <= 0.001) return vec3(0.0);
    vec3 q = p - DUCT_OFFSET;
    if (q.y > 0.85 || q.x < -0.85) return vec3(0.0);
    float dCav = sdDuctCavity(p);
    if (dCav > -0.022 || abs(q.z) > 0.14) return vec3(0.0);
    // Strict baffle clearance so streamlines never bleed across the solid baffle body
    float dBaf = sdBaffle(p);
    if (dBaf < 0.014) return vec3(0.0);
    float bafClear = smoothstep(0.014, 0.034, dBaf);

    float sAlong, eta;
    vec2 td, ni;
    getDuctFrame(q.xy, sAlong, eta, td, ni);
    float psi = evalStreamPsi(sAlong, eta, phase);
    float spd;
    evalVelocity2D(q.xy, phase, spd);

    // Crisp iso-Psi streamline ribbons (7 streamtubes across channel)
    float streamBand = abs(fract(psi * 4.0) - 0.5) * 2.0;
    float lineMask = smoothstep(0.24, 0.05, streamBand);

    // Travelling pulse packets moving strictly along stream direction
    float packet = smoothstep(0.15, 0.85, sin(sAlong * 10.5 - 3.0 * TAU * phase));
    float zSlice = exp(-sq((q.z - 0.01) / 0.055));

    // Speed-mapped diagnostic palette (cool cyan-teal slow -> warm amber-gold fast throat)
    float spdNorm = sat((spd - 1.0) / 3.0);
    vec3 velCol = (uLightMode == 1)
        ? vec3(mix(0.35, 0.95, spdNorm))
        : mix(vec3(0.06, 0.68, 0.98), vec3(1.00, 0.48, 0.08), spdNorm);

    return velCol * lineMask * (0.65 + 1.05 * packet) * zSlice * bafClear * visMask * 3.6;
}

void marchDuctSmoke(
    vec3 ro, vec3 rd, float tStartMin, float tMax, float jitter,
    LightRig L, float phase, float streamVis,
    out vec3 outScatter, out float outTrans
) {
    outScatter = vec3(0.0);
    outTrans = 1.0;

    // Tight world-space bounding box around duct cavity + rising outlet plume
    vec3 bMin = DUCT_OFFSET + vec3(-0.92, -0.92, -0.36);
    vec3 bMax = DUCT_OFFSET + vec3( 0.96,  1.76,  0.36);
    vec2 hitBox = intersectBox(ro, rd, bMin, bMax);

    float tStart = max(hitBox.x, tStartMin);
    float tEnd   = min(hitBox.y, tMax);
    if (tStart >= tEnd) return;

    const int STEPS = 60;
    float stepLen = (tEnd - tStart) / float(STEPS);
    float rayT = tStart + (0.5 + 0.22 * (jitter - 0.5)) * stepLen;

    float cosTheta = dot(rd, L.keyDir);
    float hgFwd  = hgPhase(cosTheta, 0.74);
    float hgBack = hgPhase(cosTheta, -0.20);

    float sigmaT = 2.75;

    for (int i = 0; i < STEPS; i++) {
        if (outTrans < 0.018) break;

        vec3 p = ro + rd * rayT;
        float wf = 0.0;
        float dens = sampleDuctSmoke(p, phase, true, wf);

        // Optional streamline inspection ribbons when uOpen > 0.5
        vec3 streamEmit = evalStreamlineOverlay(p, phase, streamVis);
        if (dens > 0.004 || dot(streamEmit, streamEmit) > 1e-5) {
            // 5-step Beer-Lambert self-shadowing + solid baffle shadow toward key light
            float tauL = 0.0;
            float sDist = 0.036;
            float bafShadow = 1.0;
            for (int j = 0; j < 5; j++) {
                vec3 lp = p + L.keyDir * sDist;
                float wfL;
                float sd = sampleDuctSmoke(lp, phase, false, wfL);
                tauL += sd * sDist * 1.95;
                if (sdBaffle(lp) < 0.015) bafShadow *= 0.20;
                sDist *= 1.65;
            }

            float wfD;
            float dLight = sampleDuctSmoke(p + L.keyDir * 0.048, phase, false, wfD);
            float ridgeSlope = sat((dens - dLight) * 0.65 + 0.5);

            float T_direct = exp(-tauL * 2.85) * bafShadow;
            float T_multi  = 0.13 * exp(-tauL * 0.68) + 0.03 * exp(-tauL * 0.18);
            float directAtten = T_direct + T_multi;

            float powder = 1.0 - 0.78 * exp(-dens * 1.35);
            float relief = mix(0.24, 1.48, ridgeSlope);

            // Luminous silver-lining forward scattering concentrated in thin eddy margins
            float thinRim = max(exp(-tauL * 0.55) - exp(-tauL * 2.80), 0.0);
            float thinMargin = mix(0.28, 1.0, sat(thinRim * 1.6 + (1.0 - sat(dens * 0.55))));
            vec3 ridgeCol = mix(vec3(0.52, 0.58, 0.68), L.keyCol * 0.42, sat(T_direct * 1.45));
            vec3 directLight = ridgeCol * directAtten * relief * (0.36 + hgBack * 1.75) * mix(0.48, 1.0, powder);

            vec3 mieRim = L.rimCol * (T_direct * hgFwd * 1.55 * thinMargin * L.mieBoost + thinRim * 0.95 * L.mieBoost);

            float topAO = smoothstep(0.30, 1.85, p.y);
            float creviceAO = mix(0.18, 1.0, sat(ridgeSlope * 0.74 + exp(-dens * 0.35) * 0.26));
            vec3 coolAmb = mix(L.ambCool * 0.18, L.ambCool * 0.92, topAO) * creviceAO;

            float nearBench = exp(-max(p.y, 0.0) * 1.4);
            vec3 benchBounce = L.ambWarm * nearBench * 0.16;

            vec3 smokeAlbedo = mix(vec3(0.58, 0.63, 0.70), vec3(0.75, 0.78, 0.82), wf * 0.55);
            vec3 scatterCol = smokeAlbedo * (directLight + coolAmb + benchBounce) + mieRim * 0.60;

            float effDens = max(dens, 0.0);
            float stepTrans = exp(-effDens * stepLen * sigmaT);
            outScatter += outTrans * ((1.0 - stepTrans) * scatterCol + streamEmit * stepLen * 2.2);
            outTrans *= stepTrans;
        }

        rayT += stepLen;
    }
}

// ----------------------------------------------------------------------------
// Glass Duct Ray Tracing (Fresnel Rim + Wall Thickness Absorption + Refraction)
// ----------------------------------------------------------------------------

// Raymarch the glass duct SDF cleanly with bisection refinement
float traceGlass(vec3 ro, vec3 rd, float tMin, float tMax) {
    float t = tMin;
    float tPrev = t;
    for (int i = 0; i < 96; i++) {
        float d = sdGlassDuct(ro + rd * t);
        if (d < 0.0007) {
            // 4-step bisection
            float a = tPrev, b = t;
            for (int k = 0; k < 4; k++) {
                float m = 0.5 * (a + b);
                if (sdGlassDuct(ro + rd * m) < 0.0) b = m;
                else a = m;
            }
            return 0.5 * (a + b);
        }
        tPrev = t;
        t += max(0.0003, d * 0.72);
        if (t > tMax) break;
    }
    return -1.0;
}

// ----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Krzysztof Narkowicz)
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

    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        // ~2.5x Macro close-up framed outside the front glass wall (z > 0.65),
        // focused cleanly on the interior baffle tip, shear layer & wake curls
        ta = DUCT_OFFSET + vec3(0.30, -0.20, 0.0);
        ro = DUCT_OFFSET + vec3(0.18, -0.10, 1.50);
        fl = 1.48;
    } else {
        // Hero framing: complete 90-degree elbow duct, both flanges, cradle, bench & rising plume
        ta = DUCT_OFFSET + vec3(0.02, 0.06, 0.0);
        ro = DUCT_OFFSET + vec3(-0.18, 0.24, 3.68);
        fl = 1.38;
    }

    vec3 ww = safeNorm(ta - ro);
    vec3 uu = safeNorm(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = safeNorm(uv.x * uu + uv.y * vv + fl * ww);

    LightRig L = getLightRig(uLightMode);
    vec3 bgCol = evalBackground(rd, uv, L);
    float jitter = ign(gl_FragCoord.xy);
    float streamVis = smoothstep(0.45, 0.95, sat(uOpen));

    // 1. Raymarch opaque scene (bench, flanges, cradle, interior baffle)
    float tOpaque = 18.0;
    bool hitOpaque = false;
    HitInfo hit;
    hit.d = 1e5;
    hit.matId = MAT_BENCH;

    float rayT = 0.05;
    float tPrev = rayT;
    for (int i = 0; i < 110; i++) {
        vec3 p = ro + rd * rayT;
        HitInfo h = mapOpaque(p);
        float thresh = 0.0008 * max(1.0, rayT * 0.4);
        if (h.d < thresh) {
            if (h.d < 0.0) {
                float a = tPrev, b = rayT;
                for (int k = 0; k < 4; k++) {
                    float m = 0.5 * (a + b);
                    if (mapOpaqueDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                tOpaque = 0.5 * (a + b);
                hit = mapOpaque(ro + rd * tOpaque);
            } else {
                tOpaque = rayT;
                hit = h;
            }
            hitOpaque = true;
            break;
        }
        tPrev = rayT;
        rayT += max(0.0003, h.d * 0.78);
        if (rayT > 18.0) break;
    }

    // 2. Trace glass wall if hit before opaque solid
    float tGlass = traceGlass(ro, rd, 0.05, tOpaque);
    bool hasGlass = (tGlass > 0.0);
    bool isFrontGlass = false;
    bool isRearGlass = false;

    vec3 glassSpec = vec3(0.0);
    vec3 glassTint = vec3(1.0);
    vec3 volRo = ro;
    vec3 rdInterior = rd;
    float volMaxT = tOpaque;

    if (hasGlass) {
        vec3 pG = ro + rd * tGlass;
        vec3 nG = calcGlassNormal(pG, 0.0014);
        float NoV = max(dot(-rd, nG), 0.001);
        float F_glass = 0.045 + 0.955 * safePow(1.0 - NoV, 4.8);

        vec3 reflDir = reflect(rd, nG);
        vec3 envR = evalStudioEnv(reflDir, pG, 0.03, L);
        float wallThick = clamp(T_WALL / max(abs(dot(rd, nG)), 0.24), T_WALL, 0.22);
        vec3 glassAbsorb = (uLightMode == 1)
            ? vec3(exp(-wallThick * 0.75))
            : exp(-vec3(0.48, 0.14, 0.18) * wallThick * 3.6);

        glassSpec = envR * F_glass * (0.85 + 0.42 * smoothstep(0.055, 0.18, wallThick));
        glassTint = glassAbsorb * (1.0 - F_glass * 0.62);

        // Distinguish front glass pane (in front of interior smoke) from rear glass pane (exposed when uOpen > 0)
        if (pG.z >= DUCT_OFFSET.z - 0.12) {
            isFrontGlass = true;
            vec3 refr = refract(rd, nG, 1.0 / 1.48);
            if (dot(refr, refr) > 0.01) {
                float curveWeight = 0.26 * (1.0 - abs(nG.z));
                rdInterior = safeNorm(mix(rd, refr, curveWeight));
            }
            volRo = pG + rdInterior * 0.012;
            volMaxT = max(tOpaque - tGlass - 0.012, 0.0);
        } else {
            isRearGlass = true;
            volMaxT = min(tOpaque, tGlass);
        }
    }

    // 3. Evaluate behind-smoke solid surface or background + rear glass wall catchlight
    //    Always composite rear glass wall even when a distant bench hit lies behind the duct.
    vec3 behindCol = bgCol;
    if (hitOpaque) {
        vec3 pO = ro + rd * tOpaque;
        float eps = (hit.matId == MAT_BENCH) ? 0.0022 : 0.0012;
        vec3 nO = calcOpaqueNormal(pO, eps);
        behindCol = shadeOpaque(pO, nO, rd, hit, L, bgCol, phase);
    }
    if (isRearGlass) {
        // Rear glass pane exposed behind smoke in cutaway mode (in front of far bench/backdrop)
        behindCol = behindCol * glassTint + glassSpec * 0.85;
    } else if (isFrontGlass && (!hitOpaque || hit.matId == MAT_BENCH)) {
        // Rear glass wall exit highlight behind the interior volume (clamped before bench hit)
        float maxBackT = min(2.2, max(volMaxT - 0.06, 0.0));
        if (maxBackT > 0.03) {
            float tBack = traceGlass(volRo + rdInterior * 0.06, rdInterior, 0.02, maxBackT);
            if (tBack > 0.0) {
                vec3 pB = volRo + rdInterior * (0.06 + tBack);
                vec3 nB = calcGlassNormal(pB, 0.0016);
                float NoVB = max(dot(-rdInterior, nB), 0.001);
                float F_back = 0.04 + 0.96 * safePow(1.0 - NoVB, 4.5);
                vec3 envB = evalStudioEnv(reflect(rdInterior, nB), pB, 0.04, L);
                behindCol = behindCol * (1.0 - 0.42 * F_back) + envB * F_back * 0.52;
            }
        }
    }

    // 4. Raymarch volumetric smoke inside the bent duct & outlet plume
    vec3 smokeScatter;
    float smokeTrans;
    marchDuctSmoke(volRo, rdInterior, 0.0, volMaxT, jitter, L, phase, streamVis, smokeScatter, smokeTrans);

    vec3 interiorCol = behindCol * smokeTrans + smokeScatter;
    vec3 col = isFrontGlass ? (interiorCol * glassTint + glassSpec) : interiorCol;

    // 5. Photographic exposure & ACES filmic tonemapping
    col *= 1.02;
    col = acesToneMap(col);
    col = min(col, vec3(0.985));

    // Gentle optical vignette
    float vig = 1.0 - 0.14 * dot(uv, uv);
    col *= clamp(vig, 0.84, 1.0);

    // Linear -> sRGB with clean dark floor (lumMin >= 4, %black < 2%)
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    col = max(col, vec3(0.022));

    // Strict R == G == B neutral grayscale study in uLightMode == 1
    if (uLightMode == 1) {
        float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(lum);
    }

    fragColor = vec4(col, 1.0);
}
