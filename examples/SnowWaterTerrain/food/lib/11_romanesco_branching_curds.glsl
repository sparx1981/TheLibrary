#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

// Keep the authored phase at the 1.2-second hero frame across a three-second loop.
float loopAngle(float rate) {
    return 6.28318530718 * fract((uTime - 1.2) / 3.0) + 1.2 * rate;
}

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 11_romanesco_branching_curds.glsl
// Romanesco Broccoli (Brassica oleracea var. botrytis): Three-Tier Recursive
// Logarithmic-Spiral Fibonacci Phyllotaxis (8/13 -> 5/8 -> 3/5) of Self-Similar
// Conical Meristem Spires, Curled Basal Leaves, and Optional Core Cutaway
// ============================================================================

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
const float MAX_DIST = 14.0;
const float SURF_EPS = 0.00050;

// Material IDs
const int MAT_BENCH = 0;
const int MAT_CURD  = 1;
const int MAT_LEAF  = 2;
const int MAT_CORE  = 3;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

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

float vnoise(vec3 p) {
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

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec3(11.3, 5.7, 8.1);
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// SDF Primitives & Blends (Quilez quadratic smin & rounded cone)
// ----------------------------------------------------------------------------

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Exact rounded conical spire with base at y = 0 (radius rb) and rounded tip at y = h (radius rt)
float sdSpireCone(vec3 p, float rb, float rt, float h) {
    vec2 q = vec2(length(p.xz), p.y);
    float b = (rb - rt) / max(h, 1e-5);
    float a = sqrt(max(1.0 - b * b, 1e-5));
    float k = dot(q, vec2(-b, a));
    if (k < 0.0) return length(q) - rb;
    if (k > a * h) return length(q - vec2(0.0, h)) - rt;
    return dot(q, vec2(a, b)) - rb;
}

// ----------------------------------------------------------------------------
// Recursive Logarithmic-Spiral Conical Phyllotaxis
// ----------------------------------------------------------------------------

struct CurdEval {
    float d;
    float tipFactor;    // 0 at deep crevice base, 1 at spire apex
    float tierFactor;   // fine modulation from secondary/tertiary meristems
    float spiralId;     // subtle per-floret color variation
};

// Analytic Level-3 tertiary micro-bud field packed in (3, 5) spirals on Level-2 spire
float evalTertiaryBuds(vec3 q, float rb, float h, out float tipL3) {
    float v = max(h - q.y, 1e-4);
    float r = length(q.xz);
    float s = length(vec2(r, v));
    float sNorm = clamp(s / max(h * 1.08, 1e-4), 0.0, 1.0);

    float phi = atan(q.z, q.x) / TAU;
    float lu = log(max(s, 0.0012)) / TAU;
    const float sinA = 0.48;
    const float sy = 0.58 * sinA;
    float a =  5.0 * phi + 3.0 * (lu / sy);
    float b = -3.0 * phi + 5.0 * (lu / sy);

    float w1 = 0.5 + 0.5 * cos(TAU * a);
    float w2 = 0.5 + 0.5 * cos(TAU * b);
    float w3 = 0.5 + 0.5 * cos(TAU * (a + b));
    float bud = pow(clamp(w1 * w2 * 0.62 + w3 * 0.38, 0.0, 1.0), 0.78);

    // Taper cleanly at apex and bottom
    float env = smoothstep(0.05, 0.20, sNorm) * (1.0 - smoothstep(0.84, 1.0, sNorm));
    tipL3 = bud * env;
    // Conservative Lipschitz-safe displacement proportional to slant distance s
    return -bud * env * s * 0.115;
}

// Level-2 secondary florets packed in (5, 8) Fibonacci spirals on a Level-1 tower cone
void evalLevel2Spire(vec3 p, float rb1, float h1, inout CurdEval res, bool needAttr) {
    // Inner structural heart of the Level-1 spire (recessed slightly so Level-2 spires stand proud!)
    float dCore = sdSpireCone(p, rb1 * 0.64, rb1 * 0.045, h1 * 0.94);

    // Conservative prune: Level-2 spires can extend at most +0.34*rb1 outside dCore
    if (dCore - rb1 * 0.38 > res.d + 0.015) return;

    float bestD = dCore;
    float bestTip = clamp(p.y / max(h1, 1e-4), 0.0, 1.0);
    float bestTier = 0.0;

    float v = max(h1 - p.y, 0.0012);
    float r = length(p.xz);
    float s = length(vec2(r, v));

    if (p.y > -rb1 * 0.25 && s > h1 * 0.025 && s < h1 * 1.38) {
        const float M2 = 5.0;
        const float N2 = 8.0;
        const float D2 = M2 * M2 + N2 * N2; // 89.0
        const float sinA = 0.45;
        const float cosA = sqrt(1.0 - sinA * sinA);
        const float sy = 0.62 * sinA;

        float phi = atan(p.z, p.x) / TAU;
        float lu = log(max(s, 0.0012)) / TAU;
        float a0 = floor( N2 * phi + M2 * (lu / sy) + 0.5);
        float b0 = floor(-M2 * phi + N2 * (lu / sy) + 0.5);

        for (int idx = 0; idx < 7; idx++) {
            float da = 0.0, db = 0.0;
            if (idx == 1) { da =  1.0; db =  0.0; }
            else if (idx == 2) { da = -1.0; db =  0.0; }
            else if (idx == 3) { da =  0.0; db =  1.0; }
            else if (idx == 4) { da =  0.0; db = -1.0; }
            else if (idx == 5) { da =  1.0; db =  1.0; }
            else if (idx == 6) { da = -1.0; db = -1.0; }

            float ia = a0 + da;
            float ib = b0 + db;

            float sPhi = (N2 * ia - M2 * ib) / D2;
            float sLu  = sy * (M2 * ia + N2 * ib) / D2;
            float sSite = exp(sLu * TAU);

            // Populate all the way up to the fine fractal tip (sSite down to 0.03*h1)
            if (sSite < h1 * 0.032 || sSite > h1 * 1.06) continue;

            float th = sPhi * TAU;
            vec2 dirXZ = vec2(cos(th), sin(th));

            float ySite = h1 - sSite * cosA;
            float rSite = sSite * sinA * 0.78;
            vec3 sitePos = vec3(dirXZ.x * rSite, ySite, dirXZ.y * rSite);

            float r2 = sSite * 0.255;
            float h2 = r2 * 2.05;

            vec3 dPos = p - sitePos;
            float bRad = h2 * 1.15 + max(bestD, 0.0) + 0.015;
            if (dot(dPos, dPos) > bRad * bRad) continue;

            // Tilt secondary mini-spires outward & upward along Level-1 slope
            vec3 axUp = normalize(vec3(dirXZ.x * 0.64, 0.77, dirXZ.y * 0.64));
            vec3 axTan = vec3(-dirXZ.y, 0.0, dirXZ.x);
            vec3 axBit = cross(axTan, axUp);

            vec3 q = vec3(dot(dPos, axTan), dot(dPos, axUp), dot(dPos, axBit));

            float d2 = sdSpireCone(q, r2 * 0.90, r2 * 0.14, h2);
            float t3 = 0.0;
            if (d2 < r2 * 0.45) {
                d2 = (d2 + evalTertiaryBuds(q, r2, h2, t3)) * 0.86;
            }

            float kBlend = r2 * 0.20;
            if (d2 < bestD + kBlend) {
                float localTip = clamp(q.y / max(h2, 1e-4), 0.0, 1.0);
                float w = smoothstep(bestD + kBlend, bestD - kBlend, d2);
                float mergedTip = clamp(localTip * 0.78 + 0.26 * (p.y / max(h1, 1e-4)) + 0.18 * t3, 0.0, 1.0);
                bestTip = mix(bestTip, mergedTip, w);
                bestTier = max(bestTier, t3 * w);
            }
            bestD = smin(bestD, d2, kBlend);
        }
    }

    if (bestD < res.d) {
        res.d = bestD;
        if (needAttr) {
            res.tipFactor = bestTip;
            res.tierFactor = bestTier;
        }
    }
}

// Level-1 primary conical fractal towers packed in (8, 13) Fibonacci spirals
CurdEval mapRomanescoHead(vec3 p, bool needAttr) {
    CurdEval res;
    res.d = MAX_DIST;
    res.tipFactor = 0.5;
    res.tierFactor = 0.0;
    res.spiralId = 0.5;

    vec3 hp = p;
    hp.y -= 0.15;
    // Subtle natural organic crown tilt
    hp.x -= 0.024 * hp.y * hp.y;
    hp.z += 0.015 * hp.y * hp.y;

    float sway = sin(loopAngle(0.65)) * 0.16;
    hp.xz = rot2(sway) * hp.xz;

    const float H0 = 0.92;
    const float R0 = 0.52;

    // Conservative outer sphere bound
    vec3 bc = hp - vec3(0.0, 0.42, 0.0);
    float bDist = length(bc) - 0.88;
    if (bDist > 0.20) {
        res.d = bDist;
        return res;
    }

    // Recessed inner core cone so the 8/13 primary fractal towers separate dramatically!
    float dHeart = sdSpireCone(hp, R0 * 0.56, 0.025, H0 * 0.93);
    res.d = dHeart;
    res.tipFactor = clamp(hp.y / H0, 0.0, 1.0);

    float v = max(H0 - hp.y, 0.002);
    float r = length(hp.xz);
    float s = length(vec2(r, v));

    if (hp.y > -0.08 && s > 0.028 && s < 1.38) {
        const float M1 = 8.0;
        const float N1 = 13.0;
        const float D1 = M1 * M1 + N1 * N1; // 233.0
        const float sinA = 0.49;
        const float cosA = sqrt(1.0 - sinA * sinA);
        const float sy = 0.60 * sinA;

        float phi = atan(hp.z, hp.x) / TAU;
        float lu = log(max(s, 0.002)) / TAU;
        float a0 = floor( N1 * phi + M1 * (lu / sy) + 0.5);
        float b0 = floor(-M1 * phi + N1 * (lu / sy) + 0.5);

        for (int idx = 0; idx < 7; idx++) {
            float da = 0.0, db = 0.0;
            if (idx == 1) { da =  1.0; db =  0.0; }
            else if (idx == 2) { da = -1.0; db =  0.0; }
            else if (idx == 3) { da =  0.0; db =  1.0; }
            else if (idx == 4) { da =  0.0; db = -1.0; }
            else if (idx == 5) { da =  1.0; db =  1.0; }
            else if (idx == 6) { da = -1.0; db = -1.0; }

            float ia = a0 + da;
            float ib = b0 + db;

            float sPhi = (N1 * ia - M1 * ib) / D1;
            float sLu  = sy * (M1 * ia + N1 * ib) / D1;
            float sSite = exp(sLu * TAU);

            // Florets cover from tiny apical spiral up to plump lower shoulder
            if (sSite < 0.042 || sSite > 0.96) continue;

            float th = sPhi * TAU;
            vec2 dirXZ = vec2(cos(th), sin(th));

            // Natural slightly domed Romanesco crown profile
            float dome = 1.0 + 0.10 * sin(smoothstep(0.15, 0.96, sSite) * PI);
            float ySite = H0 - sSite * cosA;
            float rSite = sSite * sinA * 0.78 * dome;
            vec3 sitePos = vec3(dirXZ.x * rSite, ySite, dirXZ.y * rSite);

            // Bold, proud self-similar Level-1 pyramidal towers!
            float bottomTaper = 1.0 - 0.16 * smoothstep(0.80, 0.96, sSite);
            float rb1 = sSite * 0.275 * bottomTaper;
            float h1  = rb1 * 1.98;

            vec3 dPos = hp - sitePos;
            float maxR = h1 * 1.15 + rb1 * 0.45 + max(res.d, 0.0) + 0.025;
            if (dot(dPos, dPos) > maxR * maxR) continue;

            // Outward tilt increases smoothly from upright crown apex to sculpted lower tiers
            float tiltOut = mix(0.32, 0.76, smoothstep(0.06, 0.92, sSite));
            float tiltUp  = sqrt(max(1.0 - tiltOut * tiltOut, 0.06));
            vec3 axUp = normalize(vec3(dirXZ.x * tiltOut, tiltUp, dirXZ.y * tiltOut));
            vec3 axTan = vec3(-dirXZ.y, 0.0, dirXZ.x);
            vec3 axBit = cross(axTan, axUp);

            float spin = fract(hash12(vec2(ia, ib))) * TAU;
            vec3 qRaw = vec3(dot(dPos, axTan), dot(dPos, axUp), dot(dPos, axBit));
            qRaw.xz = rot2(spin) * qRaw.xz;

            float prevD = res.d;
            evalLevel2Spire(qRaw, rb1, h1, res, needAttr);

            if (needAttr && res.d < prevD) {
                res.spiralId = hash12(vec2(ia * 1.37, ib * 2.13));
            }
        }
    }

    // Crisp underside boundary tucking cleanly above the broad basal leaf collar (prevents leaf/floret overlap noise)
    float dBottom = -(hp.y - 0.065);
    res.d = smax(res.d, dBottom, 0.028);

    return res;
}

// ----------------------------------------------------------------------------
// Curled Outer Basal Leaves & Fibrous Stem Base
// ----------------------------------------------------------------------------

float mapSingleLeaf(vec3 p, float ang, float sizeScale, float curlAmt, float breezePhase) {
    vec3 q = p;
    q.xz = rot2(ang) * q.xz;

    // Gentle living breeze flex at the outer curled tip
    float tipFlex = smoothstep(0.35, 0.92, q.x) * sin(loopAngle(1.5) + breezePhase) * 0.016;
    q.y += tipFlex;

    float len = 0.56 * sizeScale;
    float u = (q.x - 0.24) / len;

    // Exact positive bounding-box prune outside leaf neighborhood
    float bX = max(max(0.14 - q.x, q.x - (0.36 + len)), 0.0);
    float bY = max(max(-0.04 - q.y, q.y - 0.44), 0.0);
    float bZ = max(abs(q.z) - 0.36 * sizeScale, 0.0);
    float bDist = length(vec3(bX, bY, bZ));
    if (bDist > 0.08) return bDist + 0.04;

    float uc = clamp(u, 0.0, 1.0);
    // Broad, lush cupped Brassica outer leaf cradling the lower shoulder with smooth organic rounded tip (zero sqrt crease!)
    float archY = 0.028 + 0.27 * sin(uc * 2.10) - 0.11 * curlAmt * uc * uc;
    float tipRound = 1.0 - smoothstep(0.56, 1.0, uc) * 0.88;
    float width = (0.09 + 0.19 * sin(pow(max(uc, 0.0001), 0.72) * PI * 0.88)) * tipRound * sizeScale;
    float wNorm = clamp(abs(q.z) / max(width, 0.012), 0.0, 1.5);
    float cupY = -0.048 * (1.0 - wNorm * wNorm);
    // Organic savoy/brassica leaf margin undulation
    float nWave = fbm3(vec3(q.x * 5.8, q.z * 5.8, breezePhase)) - 0.5;
    float ruffle = (sin(uc * 14.0 + sign(q.z) * 1.4 + breezePhase) * 0.016 + nWave * 0.028)
                 * smoothstep(0.40, 1.0, wNorm) * smoothstep(0.10, 0.85, uc);

    float dy = q.y - (archY + cupY + ruffle);
    float dSide = abs(q.z) - width;
    float dLen  = max(-u, u - 1.0) * len;

    // Fleshy celadon-white central midrib spine & subtle curved lateral vein thickness
    float midrib = exp(-q.z * q.z * 260.0) * (1.0 - uc * 0.65) * 0.019;
    float thick = 0.0095 + midrib;

    vec3 dVec = vec3(max(dLen, 0.0), max(abs(dy) - thick, 0.0), max(dSide, 0.0));
    float d = length(dVec) + min(max(dLen, max(abs(dy) - thick, dSide)), 0.0);
    return d * 0.66;
}

float mapBasalLeaves(vec3 p, out float leafMidrib) {
    vec3 lp = p;
    float sway = sin(loopAngle(0.65)) * 0.16;
    lp.xz = rot2(sway) * lp.xz;
    leafMidrib = 0.0;

    // Strictly positive cylindrical bounding-slab prune (y in [0, 0.48], r <= 0.96)
    float dyOut = max(max(-0.02 - lp.y, lp.y - 0.48), 0.0);
    float drOut = max(length(lp.xz) - 0.96, 0.0);
    float slabDist = length(vec2(drOut, dyOut));
    if (slabDist > 0.05) {
        return slabDist + 0.02;
    }

    float d = MAX_DIST;
    const float angles[6] = float[6](-2.62, -1.56, -0.52, 0.54, 1.58, 2.64);
    const float scales[6] = float[6](0.94, 1.04, 0.88, 0.98, 1.05, 0.92);
    const float curls[6]  = float[6](1.05, 0.88, 1.18, 0.96, 0.82, 1.12);

    for (int i = 0; i < 6; i++) {
        float di = mapSingleLeaf(lp, angles[i], scales[i], curls[i], float(i) * 1.23);
        if (di < d) {
            d = di;
            vec2 qxz = rot2(angles[i]) * lp.xz;
            float u = clamp((qxz.x - 0.24) / (0.56 * scales[i]), 0.0, 1.0);
            float mainRib = exp(-qxz.y * qxz.y * 280.0) * (1.0 - u * 0.62);
            // Organic curved branching veins (domain-warped so never mechanical stripes)
            float vw = (fbm3(vec3(qxz * 7.5, float(i))) - 0.5) * 1.4;
            float vCoord = abs(qxz.y) * 14.0 - u * 9.5 + vw;
            float latVein = pow(0.5 + 0.5 * cos(vCoord * PI), 10.0)
                          * exp(-abs(qxz.y) * 4.5) * smoothstep(0.05, 0.25, abs(qxz.y)) * 0.38;
            leafMidrib = clamp(mainRib + latVein, 0.0, 1.0);
        }
    }
    return d;
}

float mapStemBase(vec3 p) {
    vec3 sp = p;
    float sway = sin(loopAngle(0.65)) * 0.16;
    sp.xz = rot2(sway) * sp.xz;
    vec3 q = sp - vec3(0.0, 0.075, 0.0);
    float r = length(q.xz) - (0.19 + 0.08 * q.y);
    float y = abs(q.y) - 0.075;
    return length(max(vec2(r, y), 0.0)) + min(max(r, y), 0.0) - 0.006;
}

// ----------------------------------------------------------------------------
// Combined Scene Map
// ----------------------------------------------------------------------------

struct SceneHit {
    float d;
    int matId;
    float tipFactor;
    float tierFactor;
    float spiralId;
    float leafMidrib;
};

SceneHit mapSceneFull(vec3 p, bool needAttr) {
    SceneHit hit;
    hit.d = p.y;
    hit.matId = MAT_BENCH;
    hit.tipFactor = 0.0;
    hit.tierFactor = 0.0;
    hit.spiralId = 0.5;
    hit.leafMidrib = 0.0;

    CurdEval curd = mapRomanescoHead(p, needAttr);
    float dHead = curd.d;

    // Optional uOpen front-right wedge cutaway exposing branched creamy cauliflower core
    bool isCutCore = false;
    float openAmt = clamp(uOpen, 0.0, 1.0);
    if (openAmt > 0.01) {
        vec3 cp = p;
        cp.xz = rot2(sin(loopAngle(0.65)) * 0.16) * cp.xz;
        // Front-right sector centered around +z / +x facing the camera!
        float aStart = 0.15;
        float aSpan  = openAmt * 1.48;
        float c1 = dot(cp.xz, vec2(cos(aStart), -sin(aStart)));        // > 0 inside wedge
        float c2 = dot(cp.xz, vec2(-cos(aStart + aSpan), sin(aStart + aSpan))); // > 0 inside wedge
        float dWedge = -min(c1, c2); // negative inside removed wedge, positive outside
        float dCarved = smax(dHead, dWedge, 0.008);
        if (dCarved > dHead + 0.0015 && abs(dWedge) < 0.03) {
            isCutCore = true;
        }
        dHead = dCarved;
    }

    if (dHead < hit.d) {
        hit.d = dHead;
        hit.matId = isCutCore ? MAT_CORE : MAT_CURD;
        hit.tipFactor = curd.tipFactor;
        hit.tierFactor = curd.tierFactor;
        hit.spiralId = curd.spiralId;
    }

    float lRib = 0.0;
    float dLeaves = mapBasalLeaves(p, lRib);
    if (dLeaves < hit.d) {
        hit.d = dLeaves;
        hit.matId = MAT_LEAF;
        hit.leafMidrib = lRib;
    }

    float dStem = mapStemBase(p);
    if (dStem < hit.d) {
        hit.d = dStem;
        hit.matId = MAT_CORE;
    }

    return hit;
}

float map(vec3 p) {
    return mapSceneFull(p, false).d;
}

float mapHeroOnly(vec3 p) {
    CurdEval curd = mapRomanescoHead(p, false);
    float d = curd.d;
    float openAmt = clamp(uOpen, 0.0, 1.0);
    if (openAmt > 0.01) {
        vec3 cp = p;
        cp.xz = rot2(sin(loopAngle(0.65)) * 0.16) * cp.xz;
        float aStart = 0.15;
        float aSpan  = openAmt * 1.48;
        float c1 = dot(cp.xz, vec2(cos(aStart), -sin(aStart)));
        float c2 = dot(cp.xz, vec2(-cos(aStart + aSpan), sin(aStart + aSpan)));
        d = smax(d, -min(c1, c2), 0.008);
    }
    float dummy = 0.0;
    d = min(d, mapBasalLeaves(p, dummy));
    d = min(d, mapStemBase(p));
    return d;
}

// Unit-sign tetrahedral SDF normal (Quilez)
vec3 calcNormal(vec3 p, float e) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * map(p + k.xyy * e) +
        k.yyx * map(p + k.yyx * e) +
        k.yxy * map(p + k.yxy * e) +
        k.xxx * map(p + k.xxx * e)
    );
}

// ----------------------------------------------------------------------------
// Lighting, Shadows, AO, Subsurface Scattering, Studio Env
// ----------------------------------------------------------------------------

float calcSoftShadow(vec3 ro, vec3 rd, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 42; i++) {
        float h = mapHeroOnly(ro + rd * t);
        if (h < 0.0005) return 0.0;
        res = min(res, k * h / t);
        t += max(h * 0.72, 0.014);
        if (t > tMax || res < 0.01) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 N) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.010 + 0.044 * float(i);
        float d = map(p + N * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.85 * occ, 0.06, 1.0);
}

float calcSSS(vec3 p, vec3 N, vec3 L) {
    vec3 dir = normalize(L - N * 0.25);
    float acc = 0.0;
    acc += clamp(mapHeroOnly(p + dir * 0.045) / 0.045, 0.0, 1.0) * 0.50;
    acc += clamp(mapHeroOnly(p + dir * 0.12)  / 0.12,  0.0, 1.0) * 0.35;
    acc += clamp(mapHeroOnly(p + dir * 0.24)  / 0.24,  0.0, 1.0) * 0.15;
    return clamp(acc, 0.0, 1.0);
}

float benchContactShadow(vec3 p) {
    float r = length(p.xz);
    return mix(0.24, 1.0, smoothstep(0.24, 0.92, r));
}

float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-6);
}

float G_Smith(float NoV, float NoL, float k) {
    float gv = NoV / (NoV * (1.0 - k) + k);
    float gl = NoL / (NoL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float x = clamp(1.0 - cosTheta, 0.0, 1.0);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 sampleStudioEnv(vec3 rd, int lightMode) {
    float y = clamp(rd.y, -1.0, 1.0);
    if (lightMode == 1) {
        vec3 base = mix(vec3(0.20), vec3(0.56), smoothstep(-0.25, 0.72, y));
        float keyBox = smoothstep(0.45, 0.88, dot(rd, normalize(vec3(-0.55, 0.65, 0.48))));
        float fillBox = smoothstep(0.52, 0.90, dot(rd, normalize(vec3(0.65, 0.42, 0.55))));
        return base + vec3(0.52) * keyBox + vec3(0.22) * fillBox;
    } else if (lightMode == 2) {
        vec3 base = mix(vec3(0.11, 0.115, 0.11), vec3(0.32, 0.33, 0.31), smoothstep(-0.20, 0.75, y));
        float keyBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(-0.88, 0.28, 0.34))));
        return base + vec3(0.75, 0.68, 0.56) * keyBox;
    } else if (lightMode == 3) {
        vec3 base = mix(vec3(0.12, 0.13, 0.12), vec3(0.38, 0.39, 0.35), smoothstep(-0.25, 0.78, y));
        float sunHalo = pow(max(dot(rd, normalize(vec3(-0.20, 0.45, -0.86))), 0.0), 6.0);
        return base + vec3(0.95, 0.86, 0.60) * sunHalo * 0.72;
    } else {
        vec3 lowCol  = vec3(0.20, 0.205, 0.195);
        vec3 midCol  = vec3(0.34, 0.35, 0.335);
        vec3 highCol = vec3(0.49, 0.51, 0.485);
        vec3 base = mix(lowCol, midCol, smoothstep(-0.25, 0.18, y));
        base = mix(base, highCol, smoothstep(0.15, 0.82, y));
        float keyBox  = smoothstep(0.42, 0.88, dot(rd, normalize(vec3(-0.58, 0.64, 0.48))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.68, 0.42, 0.55))));
        float rimBox  = smoothstep(0.62, 0.94, dot(rd, normalize(vec3(0.45, 0.52, -0.70))));
        return base + vec3(0.68, 0.66, 0.60) * keyBox
                    + vec3(0.22, 0.25, 0.28) * fillBox
                    + vec3(0.36, 0.35, 0.28) * rimBox;
    }
}

vec3 evalDirectLight(
    vec3 N, vec3 V, vec3 L, vec3 Lcol,
    vec3 albedo, float roughness, vec3 F0,
    float coatW, float coatR,
    vec3 sssCol, float sssAmt, float sheenAmt
) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.02);
    float k = (roughness + 1.0);
    k = (k * k) * 0.125;

    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, k);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;

    float fRim = pow(clamp(1.0 - NoV, 0.0, 1.0), 3.0);
    vec3 sheen = sheenAmt * fRim * vec3(0.62, 0.74, 0.54) * 0.22;

    float aC = max(coatR * coatR, 0.012);
    float Dc = D_GGX(NoH, aC);
    float Gc = G_Smith(NoV, NoL, 0.12);
    vec3 Fc = F_Schlick(VoH, vec3(0.042));
    vec3 coat = coatW * (Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4);

    float backLit = pow(clamp(dot(V, -L + N * 0.38), 0.0, 1.0), 2.8);
    float wrapDiff = clamp((dot(N, L) + 0.45) / 1.45, 0.0, 1.0);
    vec3 sss = sssCol * sssAmt * (0.35 * wrapDiff + 0.85 * backLit) * 0.55;

    return ((diff + spec + coat + sheen) * NoL + sss) * Lcol;
}

// Narkowicz ACES filmic curve
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Material Evaluation
// ----------------------------------------------------------------------------

struct SurfaceMat {
    vec3 albedo;
    float roughness;
    vec3 F0;
    float coatWeight;
    float coatRough;
    vec3 sssCol;
    float sssAmount;
    float sheen;
    vec3 bumpN;
};

SurfaceMat evalMaterial(vec3 p, vec3 N, SceneHit hit) {
    SurfaceMat m;
    m.bumpN = N;
    m.coatWeight = 0.0;
    m.coatRough = 0.25;
    m.sssCol = vec3(0.55, 0.75, 0.18);
    m.sssAmount = 0.0;
    m.sheen = 0.0;
    m.F0 = vec3(0.04);

    if (hit.matId == MAT_BENCH) {
        // Honed warm charcoal-slate culinary prep stone
        float stoneLarge = fbm3(vec3(p.xz * 2.2, 1.7));
        float stoneFine  = vnoise(vec3(p.xz * 24.0, 4.3));
        float mineralVein = smoothstep(0.46, 0.52, abs(fbm3(vec3(p.xz * 3.8 + vec2(stoneLarge * 0.9), 2.1)) - 0.5));
        vec3 baseCol = mix(vec3(0.16, 0.165, 0.16), vec3(0.23, 0.235, 0.225), stoneLarge);
        baseCol = mix(baseCol, vec3(0.29, 0.285, 0.27), (1.0 - mineralVein) * 0.24);
        baseCol += (stoneFine - 0.5) * 0.022;
        m.albedo = baseCol;
        m.roughness = clamp(0.60 + 0.16 * stoneLarge - 0.06 * stoneFine, 0.42, 0.85);
        m.F0 = vec3(0.036);
        return m;
    }

    vec3 lp = p;
    lp.xz = rot2(sin(loopAngle(0.65)) * 0.16) * lp.xz;

    if (hit.matId == MAT_LEAF) {
        // Rich dark blue-emerald Brassica basal leaves with prominent pale celadon midrib & branching veins
        float leafTex = fbm3(lp * 13.0);
        float microCell = vnoise(lp * 78.0);
        vec3 deepLeaf = vec3(0.032, 0.115, 0.072);
        vec3 midLeaf  = vec3(0.068, 0.195, 0.105);
        vec3 veinCol  = vec3(0.56, 0.66, 0.42);

        vec3 col = mix(deepLeaf, midLeaf, 0.42 * leafTex + 0.32 * smoothstep(0.04, 0.34, p.y));
        col = mix(col, veinCol, hit.leafMidrib * 0.72);
        m.albedo = col;
        m.roughness = clamp(0.68 + 0.14 * microCell - 0.10 * hit.leafMidrib, 0.48, 0.86);
        m.coatWeight = 0.03;
        m.coatRough = 0.38;
        m.sheen = 0.80;
        m.sssCol = vec3(0.28, 0.60, 0.16);
        m.sssAmount = 0.34;

        vec3 e = vec3(0.0025, 0.0, 0.0);
        float n0 = vnoise(lp * 58.0);
        vec3 g = vec3(
            vnoise((lp + e.xyy) * 58.0) - n0,
            vnoise((lp + e.yxy) * 58.0) - n0,
            vnoise((lp + e.yyx) * 58.0) - n0
        ) / e.x;
        m.bumpN = normalize(N - g * 0.00022);
        return m;
    }

    if (hit.matId == MAT_CORE) {
        // Crisp pale cream-ivory branched cauliflower stem / vascular curd core
        float branch = fbm3(vec3(lp.x * 14.0, lp.y * 8.0, lp.z * 14.0));
        float fine   = vnoise(lp * 68.0);
        vec3 cream     = vec3(0.82, 0.84, 0.68);
        vec3 paleGreen = vec3(0.56, 0.70, 0.30);
        float edgeMask = smoothstep(0.18, 0.50, length(lp.xz));
        m.albedo = mix(cream, paleGreen, edgeMask * 0.65) * (0.90 + 0.14 * branch);
        m.roughness = clamp(0.30 + 0.14 * fine, 0.18, 0.52);
        m.coatWeight = 0.42;
        m.coatRough = 0.15;
        m.sssCol = vec3(0.82, 0.88, 0.46);
        m.sssAmount = 0.52;
        return m;
    }

    // MAT_CURD: Rich botanical Romanesco chartreuse-to-sage depth (deep olive crevices -> vivid lime-gold tips)
    float fineGran = vnoise(lp * 92.0);
    float medVar   = fbm3(lp * 12.0 + vec3(2.4, 1.3, 4.1));
    float heightMask = smoothstep(0.14, 0.98, p.y);

    vec3 creviceOlive  = vec3(0.11, 0.23, 0.055);
    vec3 midChartreuse = vec3(0.34, 0.58, 0.105);
    vec3 brightLime    = vec3(0.58, 0.79, 0.155);
    vec3 apexGold      = vec3(0.75, 0.86, 0.24);

    float tip = clamp(hit.tipFactor, 0.0, 1.0);
    vec3 col = mix(creviceOlive, midChartreuse, smoothstep(0.12, 0.58, tip));
    col = mix(col, brightLime, smoothstep(0.48, 0.88, tip));
    col = mix(col, apexGold, smoothstep(0.78, 1.0, tip) * (0.45 + 0.55 * heightMask));

    col *= 0.89 + 0.20 * hit.spiralId;
    col = mix(col, brightLime * 1.10, hit.tierFactor * 0.28);
    col *= 0.93 + 0.14 * medVar;

    float dewField = vnoise(lp * 52.0 + vec3(0.0, sin(loopAngle(0.4)) * 0.08, 0.0));
    float dew = smoothstep(0.78, 0.90, dewField) * smoothstep(0.35, 0.85, tip);

    m.albedo = col;
    m.roughness = clamp(0.48 - 0.14 * tip + 0.10 * fineGran - 0.22 * dew, 0.16, 0.70);
    m.F0 = vec3(0.042);
    m.coatWeight = 0.20 + 0.55 * dew + 0.12 * tip;
    m.coatRough = mix(0.26, 0.10, dew);
    m.sheen = 0.34;
    m.sssCol = vec3(0.66, 0.90, 0.18);
    m.sssAmount = 0.38 + 0.48 * tip;

    vec3 e = vec3(0.0018, 0.0, 0.0);
    float n0 = vnoise(lp * 96.0);
    vec3 g = vec3(
        vnoise((lp + e.xyy) * 96.0) - n0,
        vnoise((lp + e.yxy) * 96.0) - n0,
        vnoise((lp + e.yyx) * 96.0) - n0
    ) / e.x;
    m.bumpN = normalize(N - g * 0.00014);
    return m;
}

// ----------------------------------------------------------------------------
// Raymarching with Binary Bisection & Camera
// ----------------------------------------------------------------------------

float raymarch(vec3 ro, vec3 rd, out SceneHit hit) {
    float t = 0.0;
    float tPrev = 0.0;
    hit.d = MAX_DIST;
    hit.matId = MAT_BENCH;

    for (int i = 0; i < 145; i++) {
        vec3 p = ro + rd * t;
        float d = map(p);
        float eps = SURF_EPS * (1.0 + 0.28 * t);

        if (d < 0.0) {
            float lo = tPrev;
            float hi = t;
            for (int b = 0; b < 5; b++) {
                float mid = 0.5 * (lo + hi);
                if (map(ro + rd * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            hit = mapSceneFull(ro + rd * t, true);
            return t;
        }
        if (d < eps) {
            hit = mapSceneFull(p, true);
            return t;
        }

        tPrev = t;
        float stepScale = (length(p - vec3(0.0, 0.52, 0.0)) < 1.08) ? 0.40 : 0.88;
        t += max(d * stepScale, eps * 0.35);
        if (t > MAX_DIST) break;
    }
    return -1.0;
}

void setupCamera(int camMode, out vec3 ro, out vec3 ta, out float focal) {
    float drift = sin(loopAngle(0.48)) * 0.085;
    if (camMode == 1) {
        // ~2.5x macro close-up clearly outside the crown, showcasing nested 3-tier golden spirals
        ro = vec3(0.28 + drift * 0.35, 0.94, 1.24);
        ta = vec3(0.0, 0.58, 0.08);
        focal = 1.90;
    } else {
        // Hero 3/4 sculptural framing showing complete conical Romanesco crown + curled leaves
        ro = vec3(0.52 + drift, 1.18, 2.52);
        ta = vec3(0.0, 0.46, 0.0);
        focal = 1.56;
    }
}

// ----------------------------------------------------------------------------
// Main
// ----------------------------------------------------------------------------

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / max(uResolution.y, 1.0);

    vec3 ro, ta;
    float focal;
    setupCamera(uCamMode, ro, ta, focal);

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    SceneHit hit;
    float t = raymarch(ro, rd, hit);

    vec3 col;

    if (t < 0.0) {
        col = sampleStudioEnv(rd, uLightMode);
        float vig = 1.0 - 0.16 * dot(uv, uv);
        col *= max(vig, 0.68);
    } else {
        vec3 p = ro + rd * t;
        vec3 V = -rd;
        bool isBench = (hit.matId == MAT_BENCH);

        float normEps = (uCamMode == 1) ? 0.00040 : 0.00068;
        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormal(p, normEps);

        SurfaceMat mat = evalMaterial(p, N, hit);
        N = mat.bumpN;

        if (uLightMode == 1) {
            float lum = dot(mat.albedo, vec3(0.2126, 0.7152, 0.0722));
            mat.albedo = vec3(lum);
            mat.sssCol = vec3(0.72);
        }

        vec3 keyDir, keyCol;
        vec3 fillDir, fillCol;
        vec3 rimDir, rimCol;
        float shadowK = 11.0;

        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.62, 0.66, 0.42));
            keyCol  = vec3(2.45);
            fillDir = normalize(vec3(0.68, 0.42, 0.58));
            fillCol = vec3(0.68);
            rimDir  = normalize(vec3(0.48, 0.58, -0.65));
            rimCol  = vec3(0.95);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.24, 0.30));
            keyCol  = vec3(2.95, 2.68, 2.24);
            fillDir = normalize(vec3(0.58, 0.60, 0.54));
            fillCol = vec3(0.42, 0.46, 0.50);
            rimDir  = normalize(vec3(0.60, 0.44, -0.66));
            rimCol  = vec3(0.95, 0.90, 0.72);
            shadowK = 15.0;
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.22, 0.50, -0.84));
            keyCol  = vec3(3.45, 3.10, 2.15);
            fillDir = normalize(vec3(-0.32, 0.48, 0.82));
            fillCol = vec3(0.70, 0.74, 0.78);
            rimDir  = normalize(vec3(0.65, 0.48, -0.58));
            rimCol  = vec3(1.65, 1.55, 1.05);
            shadowK = 8.0;
        } else {
            keyDir  = normalize(vec3(-0.68, 0.58, 0.44));
            keyCol  = vec3(2.75, 2.62, 2.32);
            fillDir = normalize(vec3(0.70, 0.44, 0.55));
            fillCol = vec3(0.44, 0.50, 0.58);
            rimDir  = normalize(vec3(0.50, 0.56, -0.66));
            rimCol  = vec3(1.35, 1.28, 0.95);
        }

        float shKey = calcSoftShadow(p + N * 0.008, keyDir, 0.02, 4.2, shadowK);
        float ao = isBench ? benchContactShadow(p) : calcAO(p, N);
        if (isBench) {
            shKey = mix(shKey, shKey * ao, 0.55);
        }

        float sssKey = (!isBench && mat.sssAmount > 0.01) ? mat.sssAmount * calcSSS(p, N, keyDir) : 0.0;
        float sssRim = (!isBench && mat.sssAmount > 0.01) ? mat.sssAmount * calcSSS(p, N, rimDir) : 0.0;

        col = vec3(0.0);
        col += evalDirectLight(N, V, keyDir, keyCol * mix(0.16, 1.0, shKey),
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight, mat.coatRough,
                               mat.sssCol, sssKey, mat.sheen);
        col += evalDirectLight(N, V, fillDir, fillCol * ao,
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.5, mat.coatRough,
                               mat.sssCol, mat.sssAmount * 0.15, mat.sheen * 0.5);
        col += evalDirectLight(N, V, rimDir, rimCol * mix(0.32, 1.0, ao),
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.75, mat.coatRough,
                               mat.sssCol, sssRim, mat.sheen * 0.7);

        vec3 R = reflect(-V, N);
        vec3 envSpec = sampleStudioEnv(R, uLightMode);
        vec3 envDiff = sampleStudioEnv(N, uLightMode);
        float NoV = max(dot(N, V), 0.001);
        vec3 Fenv = mat.F0 + (max(vec3(1.0 - mat.roughness), mat.F0) - mat.F0)
                  * pow(clamp(1.0 - NoV, 0.0, 1.0), 5.0);

        vec3 multiBounceAO = mix(mat.albedo * vec3(0.75, 0.88, 0.35) * 0.42, vec3(1.0), ao);
        if (uLightMode == 1) multiBounceAO = vec3(mix(0.24, 1.0, ao));

        vec3 iblDiff = envDiff * mat.albedo * multiBounceAO * 0.56;
        float specOcc = clamp(ao * 0.85 + 0.15, 0.0, 1.0);
        vec3 iblSpec = envSpec * Fenv * (1.0 - mat.roughness * 0.70) * specOcc * 0.55;
        vec3 iblCoat = envSpec * F_Schlick(NoV, vec3(0.042)) * mat.coatWeight * (1.0 - mat.coatRough) * specOcc * 0.45;
        col += iblDiff + iblSpec + iblCoat;

        if (isBench) {
            float radialDist = length(p.xz);
            float fog = smoothstep(2.0, 5.6, radialDist);
            vec3 bg = sampleStudioEnv(rd, uLightMode);
            col = mix(col, bg, fog);
        }
    }

    col *= 1.05;
    col = acesFilm(col);
    col = mix(vec3(0.0045), vec3(0.86), col);
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }

    fragColor = vec4(col, 1.0);
}
