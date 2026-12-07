#version 300 es
precision highp float;
precision highp int;

// =============================================================================
// Granular Study 15 — Vibrated Standing Grain Heaps
// =============================================================================
// Vertically vibrated circular laboratory electromagnetic shaker dish holding
// golden-amber bronze/mustard micro-beads driven above Gamma = A*w^2/g > 1.
// Subharmonic Faraday standing waves and convective heaping organize the thin
// granular layer into sharp-crested, repose-sloped hexagonal peaks and ridges
// separated by bare, swept-clean concentric-lathed dark aluminum plate troughs,
// with discrete ballistic hopping grains arcing above the sharpest crests.
// =============================================================================

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const float BENCH_Y = 0.0;
const float DISH_R_IN = 1.24;
const float DISH_R_OUT = 1.35;
const float DISH_FLOOR_Y = 0.24;
const float DISH_RIM_H = 0.15;

// -----------------------------------------------------------------------------
// Deterministic Hashes (David Hoskins, "Hash without Sine") & Noise
// -----------------------------------------------------------------------------
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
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
        v += a * vnoise2(p);
        p = rot * p * 2.02 + vec2(13.1, 29.7);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sdCappedCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// -----------------------------------------------------------------------------
// Subharmonic Faraday Standing-Wave Granular Heightfield
// -----------------------------------------------------------------------------
float getDishVibY() {
    float phase = fract(uTime / 3.0);
    // Subtle vertical shaker table oscillation (2 cycles per 3s loop)
    return DISH_FLOOR_Y + 0.012 * sin(TAU * phase * 2.0);
}

// Evaluates sharp-crested standing Faraday peaks & ridges above the vibrating dish floor!
// Returns height >= 0 above dishFloorY; values <= 0 mean the dark brushed metal floor is SWEPT BARE!
struct HeapEval {
    float height;      // heap thickness above shaker floor (0 = bare metal trough)
    float peakMask;    // 0..1 proximity to sharp crest apex
    float ridgeGrad;   // downslope convection striation intensity
};

HeapEval evalStandingHeaps(vec2 xz) {
    HeapEval he;
    float phase = fract(uTime / 3.0);
    float openVal = clamp(uOpen, 0.0, 1.0);
    float r = length(xz);

    // Subharmonic f/2 oscillation: primary hexagonal peaks and dual sub-peaks breathe out of phase!
    float subOsc = sin(TAU * phase);        // -1 .. +1
    float breathA = 0.84 + 0.26 * subOsc;
    float breathB = 0.62 - 0.26 * subOsc;

    // 3-wave hexagonal standing-wave lattice (k1, k2, k3 at 120 deg intervals)
    float k = 6.2;
    vec2 d1 = vec2(1.0, 0.0);
    vec2 d2 = vec2(-0.5, 0.8660254);
    vec2 d3 = vec2(-0.5, -0.8660254);

    // Slight organic symmetry break so heaps look like a real laboratory granular experiment
    vec2 q = xz + 0.035 * vec2(sin(xz.y * 2.4 + 0.3), cos(xz.x * 2.4 - 0.5));

    float w1 = cos(dot(q, d1) * k);
    float w2 = cos(dot(q, d2) * k);
    float w3 = cos(dot(q, d3) * k);

    // Hexagonal standing-wave sum: maxima at hex lattice nodes (+3), deep valleys (-1.5)
    float hexSum = (w1 + w2 + w3) / 3.0; // -0.5 .. +1.0
    // Dual subharmonic lattice (shifted by half-wavelength)
    float w1b = cos(dot(q, d1) * k + PI);
    float w2b = cos(dot(q, d2) * k + PI);
    float w3b = cos(dot(q, d3) * k + PI);
    float hexDual = (w1b + w2b + w3b) / 3.0;

    // Sharp conical/cusped Faraday peak profile (NOT smooth sine pudding!)
    // Thresholded cleanly at > 0.16 so valleys sweep completely bare down to the brushed aluminum dish!
    float rawA = max(0.0, hexSum - 0.16) / 0.84;
    // Sharpen peak crest (cone-like angle-of-repose sides with pointed cusp)
    float peakA = pow(rawA, 0.72) * 0.245 * breathA;

    float rawB = max(0.0, hexDual - 0.30) / 0.70;
    float peakB = pow(rawB, 0.78) * 0.155 * breathB;

    // Connecting thin star-like Faraday ridges radiating between neighboring peaks
    float ridgeNet = max(0.0, 1.0 - abs(w1 - w2) * 1.4) * smoothstep(-0.25, 0.5, w3);
    float ridgeH = pow(ridgeNet, 1.8) * 0.068 * (0.75 + 0.25 * cos(TAU * phase));

    float hexModeH = max(max(peakA, peakB), ridgeH);

    // Alternate uOpen == 1 regime: concentric & striped higher-frequency Faraday standing ridges!
    float ringWave = cos(r * 14.5 - 0.4 * sin(TAU * phase)) * 0.65 + 0.35 * cos(atan(xz.y, xz.x) * 6.0);
    float rawRing = max(0.0, ringWave - 0.12) / 0.88;
    float ringModeH = pow(rawRing, 0.74) * 0.22 * (0.88 + 0.16 * subOsc);

    float h = mix(hexModeH, ringModeH, openVal);

    // Radial containment near outer retaining wall (slight meniscus heap & clean cutoff inside rim)
    float wallFade = smoothstep(DISH_R_IN + 0.01, DISH_R_IN - 0.14, r);
    // Slight convective boundary rim accumulation right against wall
    float wallBeads = smoothstep(DISH_R_IN - 0.12, DISH_R_IN - 0.02, r) * step(r, DISH_R_IN - 0.005) * 0.032;
    h = h * wallFade + wallBeads;

    // Subtle convective avalanche striations on steep peak flanks
    float angLocal = atan(sin(dot(q, d2) * k), sin(dot(q, d1) * k));
    float stria = 0.005 * sin(angLocal * 12.0 + r * 18.0) * smoothstep(0.02, 0.12, h);
    h = max(0.0, h + stria);

    he.height = h;
    he.peakMask = smoothstep(0.11, 0.24, h);
    he.ridgeGrad = smoothstep(0.015, 0.10, h);
    return he;
}

// -----------------------------------------------------------------------------
// Intact Whole-Bead 3D Granular Microstructure (On Heaps + Scattered Valley Beads)
// -----------------------------------------------------------------------------
struct BeadHit {
    float d;
    vec3 cellId;
    vec3 centerW;
    float crevice;
    float isAirborne;
};

// Whole spherical amber/mustard micro-beads covering the standing peaks AND dancing across bare valleys
BeadHit evalGranularBeads(vec3 p, float dishY, float heapH) {
    BeadHit res;
    res.d = 1e5;
    res.cellId = vec3(0.0);
    res.centerW = p;
    res.crevice = 1.0;
    res.isAirborne = 0.0;

    float rXZ = length(p.xz);
    if (rXZ > DISH_R_IN + 0.04 || p.y < dishY - 0.02 || p.y > dishY + 0.52) {
        return res;
    }

    float freq = 34.0; // fine ~15mm visual beads (~0.0148 radius), crisp in both Hero & 2.5x Macro!
    float rBase = 0.50 / freq;
    float d1 = 1e5;
    float d2 = 1e5;

    // Evaluate surface-hugging whole beads when near the heap surface or bare shaker floor
    float surfY = dishY + heapH;
    if (abs(p.y - surfY) < 0.075 || (heapH < 0.025 && p.y < dishY + 0.065)) {
        // Two-sublattice BCC packing for solid, contiguous whole-sphere aprons (zero exposed flat core!)
        for (int sub = 0; sub < 2; sub++) {
            vec3 subOff = (sub == 0) ? vec3(0.0) : vec3(0.5, 0.5, 0.5);
            vec3 sp = vec3(p.x, p.y - dishY, p.z) * freq + subOff;
            vec3 ip = floor(sp);

            for (int z = -1; z <= 1; z++) {
                for (int y = -1; y <= 1; y++) {
                    for (int x = -1; x <= 1; x++) {
                        vec3 cid = ip + vec3(float(x), float(y), float(z));
                        vec3 rnd = hash33(cid + vec3(float(sub) * 53.1, float(sub) * 17.7, 3.1));
                        vec3 cLocal = (cid - subOff + 0.26 + 0.48 * rnd) / freq;
                        if (length(cLocal.xz) > DISH_R_IN - rBase) continue;

                        float cHeapH = evalStandingHeaps(cLocal.xz).height;
                        float rBead = rBase * (0.88 + 0.20 * rnd.x);

                        if (cHeapH < 0.008) {
                            // Bare swept metal trough: only sparse scattered individual dancing beads!
                            if (sub == 1 || cid.y != 0.0 || rnd.z > 0.14) continue;
                            float phase = fract(uTime / 3.0);
                            float bounce = 0.012 * abs(sin(TAU * phase * 2.0 + rnd.y * TAU));
                            cLocal.y = rBead + bounce;
                        } else {
                            // Inside standing grain heap: extend cleanly down to dish floor so apron is 100% solid beads!
                            if (cLocal.y < rBead * 0.52 || cLocal.y > cHeapH - rBead * 0.08) continue;
                        }

                        vec3 cW = vec3(cLocal.x, dishY + cLocal.y, cLocal.z);
                        float d = length(p - cW) - rBead;
                        if (d < d1) {
                            d2 = d1;
                            d1 = d;
                            res.d = d;
                            res.cellId = cid + vec3(float(sub) * 191.0);
                            res.centerW = cW;
                            res.isAirborne = 0.0;
                        } else if (d < d2) {
                            d2 = d;
                        }
                    }
                }
            }
        }
    }

    // Ballistic ejected micro-beads hovering mid-air above the tallest vibrating Faraday crests!
    if (p.y > dishY + 0.12 && p.y < dishY + 0.48 && rXZ < DISH_R_IN - 0.12) {
        float phase = fract(uTime / 3.0);
        // 2D coarse grid of peak crest emitters
        float eFreq = 3.2;
        vec2 esp = p.xz * eFreq;
        vec2 eip = floor(esp);
        for (int dz = -1; dz <= 1; dz++) {
            for (int dx = -1; dx <= 1; dx++) {
                vec2 ecid = eip + vec2(float(dx), float(dz));
                vec3 ernd = hash33(vec3(ecid, 77.3));
                vec2 eXZ = (ecid + 0.15 + 0.70 * ernd.xy) / eFreq;
                if (length(eXZ) > DISH_R_IN - 0.14) continue;
                HeapEval ehe = evalStandingHeaps(eXZ);
                if (ehe.height < 0.12) continue;

                // Two ballistic grains arcing above each active peak!
                for (int k = 0; k < 2; k++) {
                    float fk = float(k);
                    float u = fract(phase * 2.0 + ernd.z + fk * 0.47);
                    float arcH = 4.0 * u * (1.0 - u) * (0.09 + 0.07 * hash11(ecid.x * 7.1 + fk * 13.3));
                    vec2 drift = (hash33(vec3(ecid, fk * 19.1)).xy - 0.5) * 0.09 * u;
                    vec3 cW = vec3(eXZ.x + drift.x, dishY + ehe.height + 0.015 + arcH, eXZ.y + drift.y);
                    float rAir = rBase * (0.95 + 0.18 * fk);
                    float d = length(p - cW) - rAir;
                    if (d < d1) {
                        d2 = d1;
                        d1 = d;
                        res.d = d;
                        res.cellId = vec3(ecid, 400.0 + fk * 31.0);
                        res.centerW = cW;
                        res.isAirborne = 1.0;
                    }
                }
            }
        }
    }

    res.crevice = smoothstep(0.0, rBase * 0.55, d2 - d1);
    return res;
}

// -----------------------------------------------------------------------------
// Scene SDF
// -----------------------------------------------------------------------------
// Materials:
// 0 = dark studio bench
// 1 = concentric-lathed brushed dark aluminum shaker dish floor & rim
// 2 = brass hex perimeter fasteners & shaker collar ring
// 3 = rubber isolation shaker pedestal
// 4 = golden-amber / mustard spherical micro-beads (standing heaps + airborne hops)
// 5 = inner densely-packed granular core just beneath surface beads

struct MapRes {
    float d;
    int mat;
    vec3 cellId;
    vec3 centerW;
    float crevice;
    float aux;
};

MapRes mapHero(vec3 p) {
    MapRes best;
    best.d = 1e5;
    best.mat = 1;
    best.cellId = vec3(0.0);
    best.centerW = p;
    best.crevice = 1.0;
    best.aux = 0.0;

    float dishY = getDishVibY();
    float rXZ = length(p.xz);

    // 1. Precision Machined Circular Electromagnetic Shaker Dish
    {
        // Dish base slab (top surface strictly at y = dishY)
        float dBase = sdCappedCylinderY(p - vec3(0.0, dishY - 0.036, 0.0), DISH_R_OUT, 0.036) - 0.006;
        // Low chamfered outer retaining rim wall
        float dRimOuter = sdCappedCylinderY(p - vec3(0.0, dishY + DISH_RIM_H * 0.5 - 0.01, 0.0), DISH_R_OUT, DISH_RIM_H * 0.5) - 0.008;
        float dRimInner = rXZ - DISH_R_IN;
        float dRim = max(dRimOuter, -dRimInner);
        float dDish = min(dBase, dRim);
        best.d = dDish;
        best.mat = 1;

        // 8 Satin-brass hex bolts inset around the top lip of the shaker rim
        if (abs(rXZ - (DISH_R_IN + 0.056)) < 0.065 && abs(p.y - (dishY + DISH_RIM_H - 0.005)) < 0.05) {
            float ang = atan(p.z, p.x);
            float sec = TAU / 8.0;
            float aMod = mod(ang + sec * 0.5, sec) - sec * 0.5;
            vec2 bLocal = vec2(rXZ - (DISH_R_IN + 0.056), aMod * (DISH_R_IN + 0.056));
            float dBolt = length(vec3(bLocal.x, p.y - (dishY + DISH_RIM_H - 0.004), bLocal.y)) - 0.022;
            if (dBolt < best.d) {
                best.d = dBolt;
                best.mat = 2;
            }
        }

        // Brass electromagnetic drive collar beneath dish
        float dCollar = sdCappedCylinderY(p - vec3(0.0, dishY - 0.095, 0.0), 0.72, 0.032) - 0.005;
        if (dCollar < best.d) {
            best.d = dCollar;
            best.mat = 2;
        }

        // Heavy dark-neoprene / cast-iron shaker pedestal resting on bench y = 0
        float dPed = sdCappedCylinderY(p - vec3(0.0, 0.085, 0.0), 0.84, 0.085) - 0.012;
        // Cooling ribs around pedestal
        float rib = 0.008 * sin(p.y * 120.0) * smoothstep(0.02, 0.14, p.y);
        dPed += rib;
        if (dPed < best.d) {
            best.d = dPed;
            best.mat = 3;
        }
    }

    // 2. Standing Faraday Grain Heaps (Whole 3D Micro-Beads + Dense Inner Core)
    if (rXZ < DISH_R_IN + 0.03 && p.y > dishY - 0.015 && p.y < dishY + 0.52) {
        HeapEval he = evalStandingHeaps(p.xz);

        // Dense inner packed core recessed well beneath outer bead shell (zero peeking at heap base!)
        if (he.height > 0.036) {
            float dCoreY = p.y - (dishY + he.height - 0.032);
            float dCore = max(dCoreY * 0.72, rXZ - (DISH_R_IN - 0.020));
            if (dCore < best.d) {
                best.d = dCore;
                best.mat = 5;
                best.aux = he.peakMask;
            }
        }

        BeadHit bh = evalGranularBeads(p, dishY, he.height);
        if (bh.d < best.d) {
            best.d = bh.d;
            best.mat = 4;
            best.cellId = bh.cellId;
            best.centerW = bh.centerW;
            best.crevice = bh.crevice;
            best.aux = bh.isAirborne;
        }
    }

    return best;
}

float mapHeroDist(vec3 p) {
    return mapHero(p).d;
}

float mapScene(vec3 p) {
    return min(mapHeroDist(p), p.y - BENCH_Y);
}

vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * eps) +
        k.yyx * mapScene(p + k.yyx * eps) +
        k.yxy * mapScene(p + k.yxy * eps) +
        k.xxx * mapScene(p + k.xxx * eps)
    );
}

float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.016;
    for (int i = 0; i < 42; i++) {
        float h = mapHeroDist(ro + rd * t);
        if (h < 0.0007) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.68, 0.010, 0.16);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.014 + 0.044 * float(i);
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.35 * occ, 0.08, 1.0);
}

// -----------------------------------------------------------------------------
// PBR & Lighting
// -----------------------------------------------------------------------------
float fresnelSchlick(float cosTheta, float f0) {
    return f0 + (1.0 - f0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

float ggxD(float NdotH, float rough) {
    float a = max(rough * rough, 0.002);
    float a2 = a * a;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-6);
}

float orenNayar(vec3 N, vec3 V, vec3 L, float rough) {
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.0);
    if (NdotL <= 0.0) return 0.0;
    float s2 = rough * rough;
    float A = 1.0 - 0.5 * (s2 / (s2 + 0.33));
    float B = 0.45 * (s2 / (s2 + 0.09));
    vec3 lp = normalize(L - N * dot(L, N) + vec3(1e-5));
    vec3 vp = normalize(V - N * dot(V, N) + vec3(1e-5));
    float cosPhi = max(0.0, dot(lp, vp));
    float sinAlpha = sqrt(max(0.0, 1.0 - min(NdotL, NdotV) * min(NdotL, NdotV)));
    float tanBeta = sqrt(max(0.0, 1.0 - max(NdotL, NdotV) * max(NdotL, NdotV))) / max(max(NdotL, NdotV), 0.05);
    return NdotL * (A + B * cosPhi * sinAlpha * tanBeta);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 evalStudioEnv(vec3 dir, int mode) {
    float y = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 bot, mid, top;
    if (mode == 1) {
        bot = vec3(0.16);
        mid = vec3(0.32);
        top = vec3(0.58);
    } else if (mode == 2) {
        bot = vec3(0.10, 0.11, 0.13);
        mid = vec3(0.22, 0.24, 0.28);
        top = vec3(0.44, 0.46, 0.52);
    } else if (mode == 3) {
        bot = vec3(0.13, 0.14, 0.16);
        mid = vec3(0.38, 0.40, 0.44);
        top = vec3(0.78, 0.74, 0.68);
    } else {
        bot = vec3(0.13, 0.14, 0.16);
        mid = vec3(0.30, 0.32, 0.36);
        top = vec3(0.58, 0.62, 0.68);
    }
    vec3 env = mix(bot, mid, smoothstep(0.24, 0.54, y));
    env = mix(env, top, smoothstep(0.52, 0.90, y));
    float sb = smoothstep(0.68, 0.96, dot(dir, normalize(vec3(0.30, 0.86, 0.32))));
    env += (mode == 1 ? vec3(0.45) : vec3(0.54, 0.51, 0.46)) * sb;
    return env;
}

void getLights(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir = normalize(vec3(0.62, 0.62, 0.48));
        keyCol = vec3(2.60);
        fillDir = normalize(vec3(-0.68, 0.42, 0.52));
        fillCol = vec3(0.92);
        rimDir = normalize(vec3(-0.24, 0.52, -0.82));
        rimCol = vec3(0.95);
    } else if (mode == 2) {
        // Dramatic low raking light carving sharp shadow triangles behind every standing Faraday peak!
        keyDir = normalize(vec3(0.94, 0.22, 0.24));
        keyCol = vec3(3.30, 2.85, 2.30);
        fillDir = normalize(vec3(-0.72, 0.36, 0.56));
        fillCol = vec3(0.56, 0.66, 0.82);
        rimDir = normalize(vec3(-0.35, 0.58, -0.72));
        rimCol = vec3(1.18, 1.24, 1.38);
    } else if (mode == 3) {
        // Backlit rim light illuminating golden peaks & airborne hopping beads against the dark brushed dish
        keyDir = normalize(vec3(-0.22, 0.42, -0.88));
        keyCol = vec3(3.35, 3.00, 2.55);
        fillDir = normalize(vec3(0.44, 0.42, 0.78));
        fillCol = vec3(0.88, 0.92, 1.00);
        rimDir = normalize(vec3(0.64, 0.52, -0.56));
        rimCol = vec3(1.42, 1.32, 1.20);
    } else {
        // Hero: warm crisp side-elevated key casting sculpted shadows from peaks onto the bare metal floor
        keyDir = normalize(vec3(0.68, 0.58, 0.46));
        keyCol = vec3(2.85, 2.66, 2.40);
        fillDir = normalize(vec3(-0.70, 0.44, 0.52));
        fillCol = vec3(0.76, 0.86, 1.00);
        rimDir = normalize(vec3(-0.26, 0.58, -0.78));
        rimCol = vec3(1.22, 1.26, 1.36);
    }
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // 2.5x Macro low-angle close-up on the central sharp Faraday peak, bare swept brushed-metal trough,
        // scattered valley beads, and ballistic airborne grains!
        ro = vec3(0.52, 0.66, 1.08);
        ta = vec3(0.02, 0.34, 0.02);
        fov = 1.65;
    } else {
        // Hero 3/4 elevated view showcasing the full circular shaker dish with clean margin
        ro = vec3(0.58, 2.04, 2.94);
        ta = vec3(0.0, 0.25, 0.02);
        fov = 1.46;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLights(uLightMode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 col = evalStudioEnv(rd, uLightMode) * 0.80;

    float t = 0.0;
    float tMax = 14.0;
    float hitEps = (uCamMode == 1) ? 0.00045 : 0.00075;
    bool hit = false;
    float tPrev = 0.0;

    for (int i = 0; i < 155; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < hitEps) {
            if (d < 0.0 && i > 0) {
                float a = tPrev;
                float b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
            }
            hit = true;
            break;
        }
        tPrev = t;
        float stepScale = (length(p.xz) < 1.5 && p.y < 0.85) ? 0.52 : 0.85;
        t += clamp(d * stepScale, hitEps * 0.40, 0.32);
        if (t > tMax) break;
    }

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 V = -rd;
        float dHero = mapHeroDist(p);
        bool isBench = (p.y - BENCH_Y) <= (dHero + 0.0012);

        float nEps = (uCamMode == 1) ? 0.0005 : 0.0010;
        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormal(p, nEps);
        float ao = calcAO(p, N);
        float shKey = calcSoftShadow(p + N * 0.011, keyDir, 5.0, 15.0);

        if (isBench) {
            float r = length(p.xz);
            float tex = fbm2(p.xz * 4.2) * 0.6 + fbm2(p.xz * 16.0) * 0.4;
            vec3 albedo = mix(vec3(0.13, 0.14, 0.155), vec3(0.19, 0.20, 0.22), tex);
            if (uLightMode == 1) albedo = vec3(mix(0.15, 0.21, tex));

            float diffK = max(dot(N, keyDir), 0.0) * shKey;
            float diffF = max(dot(N, fillDir), 0.0);
            float diffR = max(dot(N, rimDir), 0.0);
            vec3 Hk = normalize(keyDir + V);
            float specK = ggxD(max(dot(N, Hk), 0.0), 0.56) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.04) * 0.22 * shKey;
            vec3 envD = evalStudioEnv(N, uLightMode) * 0.42 * ao;

            col = albedo * (keyCol * diffK / PI + fillCol * diffF / PI * 0.55 + rimCol * diffR / PI * 0.35 + envD) + keyCol * specK;
            float fade = smoothstep(3.4, 9.5, r);
            vec3 bg = evalStudioEnv(vec3(rd.x, max(rd.y, 0.03), rd.z), uLightMode) * 0.80;
            col = mix(col, bg, fade);
        } else {
            MapRes m = mapHero(p);

            if (m.mat == 4) {
                // -------------------------------------------------------------
                // Luminous Amber-Glass & Natural Mustard/Bronze Standing Micro-Beads
                // -------------------------------------------------------------
                vec3 hCell = hash33(m.cellId);
                vec3 sphN = normalize(p - m.centerW + vec3(1e-6));
                // Subtle natural seed/glass micro-variation so spheres never look like uniform plastic BBs
                vec3 locB = (p - m.centerW) * 260.0;
                float seedTex = fbm2(locB.xy + hCell.xy * 17.0) - 0.5;
                vec3 gN = normalize(sphN + vec3(seedTex, -seedTex * 0.6, seedTex * 0.4) * 0.075);

                // Rich amber-honey / toasted-mustard / bronze-ochre granular bead palette
                vec3 gHoney = vec3(0.84, 0.58, 0.17);
                vec3 gPale  = vec3(0.92, 0.74, 0.34);
                vec3 gAmber = vec3(0.62, 0.32, 0.09);
                vec3 gUmber = vec3(0.42, 0.21, 0.07);
                vec3 albedo = mix(gHoney, gPale, hCell.x);
                if (hCell.y < 0.26) albedo = mix(albedo, gAmber, 0.68);
                else if (hCell.y > 0.90) albedo = mix(albedo, gUmber, 0.55);
                albedo *= 0.90 + 0.20 * (seedTex + 0.5);
                if (m.aux > 0.5) albedo *= 1.12;

                if (uLightMode == 1) {
                    albedo = vec3(mix(0.48, 0.78, hCell.x));
                }

                float rough = mix(0.14, 0.30, hCell.z);
                float totalAO = ao * mix(0.52, 1.04, m.crevice);

                float diffK = orenNayar(gN, V, keyDir, rough + 0.16) * shKey;
                float diffF = orenNayar(gN, V, fillDir, rough + 0.16);
                float diffR = orenNayar(gN, V, rimDir, rough + 0.16);

                vec3 Hk = normalize(keyDir + V);
                vec3 Hr = normalize(rimDir + V);
                float specK = ggxD(max(dot(gN, Hk), 0.0), rough) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.062) * 0.62 * shKey;
                float specR = ggxD(max(dot(gN, Hr), 0.0), rough + 0.05) * fresnelSchlick(max(dot(Hr, V), 0.0), 0.062) * 0.34;

                // Subtle translucent amber internal glow on sunlit & backlit bead rims!
                float wrapK = max(0.0, (dot(gN, keyDir) + 0.45) / 1.45);
                float rimFres = pow(1.0 - max(dot(gN, V), 0.0), 2.8);
                vec3 bounceTint = (uLightMode == 1) ? vec3(0.40) : vec3(0.88, 0.52, 0.13);
                vec3 multiBounce = bounceTint * albedo * (0.24 * wrapK * (0.4 + 0.6 * shKey) + 0.14 * ao + 0.16 * rimFres * shKey);

                vec3 envD = evalStudioEnv(gN, uLightMode) * 0.38 * totalAO;
                vec3 envS = evalStudioEnv(reflect(-V, gN), uLightMode) * fresnelSchlick(max(dot(gN, V), 0.0), 0.062) * 0.38 * totalAO;

                col = albedo * totalAO * (
                    keyCol * diffK / PI +
                    fillCol * diffF / PI * 0.58 +
                    rimCol * diffR / PI * 0.44 +
                    envD
                );
                col += multiBounce + keyCol * specK + rimCol * specR + envS;

                if (uLightMode == 3) {
                    col += vec3(1.0, 0.76, 0.32) * rimFres * 0.55 * totalAO;
                }
            } else if (m.mat == 5) {
                // Densely packed inner golden bead core directly under surface spheres
                vec3 coreCol = (uLightMode == 1) ? vec3(0.30) : vec3(0.42, 0.26, 0.09);
                float diffK = max(dot(N, keyDir), 0.0) * shKey;
                col = coreCol * (keyCol * diffK / PI + evalStudioEnv(N, uLightMode) * 0.42) * ao;
            } else {
                // -------------------------------------------------------------
                // Concentric-Lathed Brushed Dark Aluminum Shaker Plate, Brass Bolts & Pedestal
                // -------------------------------------------------------------
                vec3 baseCol;
                float metallic;
                float rough;
                vec3 sN = N;

                if (m.mat == 1) {
                    // Fine concentric lathe-turned machined aluminum dish floor (unmistakable in swept valleys!)
                    float r = length(p.xz);
                    float lathe = 0.5 + 0.5 * sin(r * 420.0) * 0.45 + 0.55 * vnoise2(vec2(r * 160.0, atan(p.z, p.x) * 6.0));
                    baseCol = mix(vec3(0.11, 0.125, 0.145), vec3(0.18, 0.20, 0.225), lathe);
                    metallic = 0.84;
                    rough = mix(0.24, 0.36, lathe);
                    // Subtle radial brushed normal ring anisotropy on floor
                    if (N.y > 0.85) {
                        vec2 radDir = normalize(p.xz + vec2(1e-5));
                        float ringSlope = cos(r * 420.0) * 0.018;
                        sN = normalize(vec3(radDir.x * ringSlope, 1.0, radDir.y * ringSlope));
                    }
                    // Precision degree index engravings around the top anodized shaker rim!
                    if (r > DISH_R_IN + 0.005 && p.y > getDishVibY() + DISH_RIM_H - 0.025) {
                        float ang = atan(p.z, p.x);
                        float tickAng = abs(fract(ang * 36.0 / TAU + 0.5) - 0.5);
                        float tickMask = smoothstep(0.08, 0.02, tickAng) * smoothstep(DISH_R_IN + 0.01, DISH_R_IN + 0.03, r) * smoothstep(DISH_R_OUT - 0.01, DISH_R_OUT - 0.03, r);
                        baseCol = mix(baseCol, vec3(0.46, 0.48, 0.52), tickMask * 0.55);
                    }
                    if (uLightMode == 1) baseCol = vec3(mix(0.16, 0.24, lathe));
                } else if (m.mat == 2) {
                    baseCol = vec3(0.76, 0.58, 0.28);
                    metallic = 0.90;
                    rough = 0.24;
                    if (uLightMode == 1) baseCol = vec3(0.60);
                } else {
                    baseCol = vec3(0.085, 0.09, 0.10);
                    metallic = 0.12;
                    rough = 0.68;
                    if (uLightMode == 1) baseCol = vec3(0.12);
                }

                vec3 F0 = mix(vec3(0.04), baseCol, metallic);
                vec3 Hk = normalize(keyDir + V);
                vec3 Hr = normalize(rimDir + V);
                float NdotK = max(dot(sN, keyDir), 0.0);
                float NdotF = max(dot(sN, fillDir), 0.0);
                float NdotR = max(dot(sN, rimDir), 0.0);

                vec3 Fk = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(Hk, V), 0.0), 0.0, 1.0), 5.0);
                vec3 specK = ggxD(max(dot(sN, Hk), 0.0), rough) * Fk * 0.42 * NdotK * shKey;
                vec3 specR = ggxD(max(dot(sN, Hr), 0.0), rough + 0.06) * F0 * 0.28 * NdotR;

                vec3 diffCol = baseCol * (1.0 - metallic);
                vec3 envD = evalStudioEnv(sN, uLightMode) * 0.42 * ao;
                vec3 Fenv = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(sN, V), 0.0), 0.0, 1.0), 5.0);
                vec3 envS = evalStudioEnv(reflect(-V, sN), uLightMode) * Fenv * (1.0 - rough * 0.58) * 0.78 * ao;

                col = diffCol * (
                    keyCol * NdotK * shKey / PI +
                    fillCol * NdotF / PI * 0.55 +
                    rimCol * NdotR / PI * 0.38 +
                    envD
                );
                col += keyCol * specK + rimCol * specR + envS;

                // Warm golden reflected bounce cast from the standing amber heaps onto adjacent bare metal valleys!
                if (m.mat == 1 && N.y > 0.85 && length(p.xz) < DISH_R_IN) {
                    float nearHeap = evalStandingHeaps(p.xz + normalize(p.xz + vec2(1e-4)) * 0.08).height
                                   + evalStandingHeaps(p.xz - normalize(p.xz + vec2(1e-4)) * 0.08).height;
                    float warmProx = clamp((1.0 - ao) * 1.4 + nearHeap * 2.2, 0.0, 1.0);
                    vec3 goldBounce = (uLightMode == 1) ? vec3(0.10) : vec3(0.28, 0.17, 0.04);
                    col += goldBounce * warmProx * (0.28 + 0.45 * shKey);
                }
            }
        }
    }

    col *= 1.04;
    col = acesToneMap(col);

    vec2 q = gl_FragCoord.xy / uResolution.xy;
    float vig = 0.89 + 0.11 * pow(max(16.0 * q.x * q.y * (1.0 - q.x) * (1.0 - q.y), 1e-6), 0.16);
    col *= vig;

    col = pow(max(col, 0.0), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    fragColor = vec4(col, 1.0);
}
