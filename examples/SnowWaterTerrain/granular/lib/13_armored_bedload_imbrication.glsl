#version 300 es
precision highp float;
precision highp int;

// =============================================================================
// Granular Study 13 — Armored Bedload Imbrication
// =============================================================================
// Fluvial gravel-bed longitudinal cutaway block demonstrating hydraulic bed
// armoring and upstream-dipping clast imbrication. Stream flow moves left to
// right (+X): flattened discoid/bladed river cobbles dip upstream (~28 deg),
// interlocking shingle-style like roof tiles to form a coarse 1-clast-thick
// surface armor over a visibly finer unsorted sand-and-pea-gravel sub-armor
// exposed on the vertical cutaway faces. Clear shallow stream water glides over
// the wet armor with wake streaks, animated caustics, sheltered downstream sand
// lee-shadows, and hopping saltating grains.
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
const vec2 BLOCK_HALF_XZ = vec2(1.18, 0.78);
const float SUBARMOR_TOP_Y = 0.42;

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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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
        p = rot * p * 2.03 + vec2(17.1, 31.3);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

// -----------------------------------------------------------------------------
// Fluvial Sub-Armor Bed Height & Water Surface
// -----------------------------------------------------------------------------
// Subtle downstream bed slope (+X is downstream) + longitudinal scour ripples
float subArmorBaseY(vec2 xz) {
    float slope = -0.045 * xz.x; // slight downstream gradient left->right
    float undul = 0.018 * sin(xz.x * 2.6 + 0.5) * cos(xz.y * 3.1 - 0.3)
                + 0.010 * (fbm2(xz * 3.2) - 0.5);
    return SUBARMOR_TOP_Y + slope + undul;
}

// Shallow clear water sheet height flowing left-to-right (+X)
float waterLevelY(vec2 xz) {
    float openVal = clamp(uOpen, 0.0, 1.0);
    float phase = fract(uTime / 3.0);
    // Water drains down slightly when uOpen == 1 to expose dry cobble imbrication facets
    float baseW = SUBARMOR_TOP_Y + 0.055 - 0.045 * xz.x - openVal * 0.095;
    float wave = 0.0055 * sin(xz.x * 16.0 - TAU * phase * 2.0 + sin(xz.y * 8.0) * 0.8)
               + 0.0030 * sin(xz.x * 29.0 - TAU * phase * 3.0 + xz.y * 14.0);
    return baseW + wave;
}

// -----------------------------------------------------------------------------
// Overlapping Upstream-Dipping Imbricated Cobbles (Multi-Layer Shingle Roof-Tiles)
// -----------------------------------------------------------------------------
// Flow is +X (left to right). Upstream-dipping imbrication means each flat cobble's
// upstream (-X) nose dips DOWN into the bed, while its downstream (+X) tail lifts UP
// and overlaps the upstream nose of the next downstream cobble!
struct CobbleHit {
    float d;
    vec3 cellId;
    vec3 localP;
    vec3 rad;
    float layer; // 0 = primary large armor cobbles, 1 = interstitial wedged chock pebbles
    float crevice;
};

CobbleHit evalImbricatedArmor(vec3 p) {
    CobbleHit best;
    best.d = 1e5;
    best.cellId = vec3(0.0);
    best.localP = vec3(0.0);
    best.rad = vec3(0.1);
    best.layer = 0.0;
    best.crevice = 1.0;

    // Conservative spatial prune outside the top armor band of the specimen block
    if (abs(p.x) > BLOCK_HALF_XZ.x + 0.24 || abs(p.z) > BLOCK_HALF_XZ.y + 0.24 ||
        p.y < SUBARMOR_TOP_Y - 0.22 || p.y > SUBARMOR_TOP_Y + 0.42) {
        return best;
    }

    float d1 = 1e5;
    float d2 = 1e5;

    // Layer 0: Coarse primary imbricated cobbles (2 staggered sub-rows for true shingle overlap!)
    // Row spacing in X (~0.21) is SHORTER than cobble length (~0.26) so downstream tails literally
    // overlap the upstream noses of the next row like roof tiles!
    for (int sub = 0; sub < 2; sub++) {
        vec2 freq = vec2(4.2, 4.6); // elongated staggered grid
        vec2 subShift = (sub == 0) ? vec2(0.0) : vec2(0.5, 0.5);
        vec2 sp = p.xz * freq + subShift;
        vec2 ip = floor(sp);

        for (int dz = -1; dz <= 1; dz++) {
            for (int dx = -1; dx <= 1; dx++) {
                vec2 cid2 = ip + vec2(float(dx), float(dz));
                vec3 rnd = hash33(vec3(cid2, float(sub) * 19.7 + 3.1));
                vec2 cXZ = (cid2 - subShift + 0.22 + 0.56 * rnd.xy) / freq;

                // Keep cobbles cleanly on the block top (allow slight natural overhang at edges,
                // cut flush cleanly on front cutaway plane only via whole-clast containment)
                if (abs(cXZ.x) > BLOCK_HALF_XZ.x - 0.08 || abs(cXZ.y) > BLOCK_HALF_XZ.y - 0.08) continue;

                // Slight height stepping per sub-layer so overlapping cobbles stack cleanly without Z-fighting
                float baseY = subArmorBaseY(cXZ);
                float cy = baseY + 0.036 + 0.022 * float(sub) + 0.016 * (rnd.z - 0.5);

                // Cobble dimensions: Zingg bladed/discoid river cobble (long a, medium b, flat c)
                float scale = 0.84 + 0.34 * hash12(cid2 + vec2(float(sub) * 11.3, 7.1));
                vec3 rad = vec3(0.128, 0.044, 0.094) * scale;

                // Upstream dip angle: ~27 deg +/- 6 deg (positive rotation in XY tips -X down, +X up!)
                float dipAng = 0.48 + (rnd.x - 0.5) * 0.20; // ~27.5 deg upstream dip
                float yawAng = (rnd.y - 0.5) * 0.42;        // slight cross-stream natural scatter
                float rollAng = (rnd.z - 0.5) * 0.22;

                vec3 q = p - vec3(cXZ.x, cy, cXZ.y);
                // Quick bounding sphere prune
                float maxR = rad.x + 0.015;
                if (dot(q, q) > (maxR + 0.12) * (maxR + 0.12)) continue;

                q.xz = rot2(-yawAng) * q.xz;
                q.yz = rot2(-rollAng) * q.yz;
                q.xy = rot2(-dipAng) * q.xy; // tilts local +X upward, -X downward into bed!

                // Subtle asymmetric river-worn cobble shaping (slightly flatter bottom, worn facets)
                float dEll = sdEllipsoid(q, rad);
                float rockWear = 0.0045 * sin(q.x * 28.0 + rnd.x * 9.0) * cos(q.z * 26.0 + rnd.y * 7.0);
                float dC = dEll + rockWear;

                if (dC < d1) {
                    d2 = d1;
                    d1 = dC;
                    best.d = dC;
                    best.cellId = vec3(cid2, float(sub) * 37.0);
                    best.localP = q;
                    best.rad = rad;
                    best.layer = 0.0;
                } else if (dC < d2) {
                    d2 = dC;
                }
            }
        }
    }

    // Layer 1: Medium wedged chock pebbles nestled in gaps & lee shadows between primary cobbles
    {
        vec2 freq = vec2(9.2, 9.6);
        vec2 sp = p.xz * freq + vec2(0.31, 0.73);
        vec2 ip = floor(sp);

        for (int dz = -1; dz <= 1; dz++) {
            for (int dx = -1; dx <= 1; dx++) {
                vec2 cid2 = ip + vec2(float(dx), float(dz));
                vec3 rnd = hash33(vec3(cid2, 91.3));
                if (rnd.z > 0.72) continue; // sparse natural wedged pebbles
                vec2 cXZ = (cid2 + 0.18 + 0.64 * rnd.xy) / freq;
                if (abs(cXZ.x) > BLOCK_HALF_XZ.x - 0.04 || abs(cXZ.y) > BLOCK_HALF_XZ.y - 0.04) continue;

                float cy = subArmorBaseY(cXZ) + 0.018 + 0.012 * rnd.z;
                vec3 rad = vec3(0.056, 0.025, 0.044) * (0.78 + 0.42 * rnd.x);
                float dipAng = 0.42 + (rnd.y - 0.5) * 0.28;

                vec3 q = p - vec3(cXZ.x, cy, cXZ.y);
                q.xz = rot2((rnd.z - 0.5) * 0.6) * q.xz;
                q.xy = rot2(-dipAng) * q.xy;
                float dC = sdEllipsoid(q, rad);

                if (dC < d1) {
                    d2 = d1;
                    d1 = dC;
                    best.d = dC;
                    best.cellId = vec3(cid2, 173.0);
                    best.localP = q;
                    best.rad = rad;
                    best.layer = 1.0;
                } else if (dC < d2) {
                    d2 = dC;
                }
            }
        }
    }

    best.crevice = smoothstep(0.0, 0.032, d2 - d1);
    return best;
}

// -----------------------------------------------------------------------------
// Fine Unsorted Sub-Armor Matrix (3D Voronoi Sand & Pea-Gravel Exposed on Cutaway)
// -----------------------------------------------------------------------------
struct FineSample {
    float edge;
    vec3 cellId;
    vec3 dir;
    float isPea;
};

FineSample evalSubArmorGrains(vec3 p, float freq) {
    vec3 sp = p * freq;
    vec3 ip = floor(sp);
    vec3 fp = sp - ip;

    float d1 = 10.0;
    float d2 = 10.0;
    vec3 bestId = vec3(0.0);
    vec3 bestRel = vec3(0.0, 1.0, 0.0);

    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 nb = vec3(float(x), float(y), float(z));
                vec3 cid = ip + nb;
                vec3 rnd = hash33(cid);
                vec3 rel = fp - (nb + 0.16 + 0.68 * rnd);
                float d = dot(rel, rel);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                    bestId = cid;
                    bestRel = rel;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }

    FineSample fs;
    fs.edge = smoothstep(0.0, 0.25, sqrt(d2) - sqrt(d1));
    fs.cellId = bestId;
    fs.dir = normalize(bestRel + vec3(1e-6));
    fs.isPea = step(0.82, hash33(bestId).z);
    return fs;
}

// -----------------------------------------------------------------------------
// Scene SDF
// -----------------------------------------------------------------------------
// Materials:
// 0 = studio slate bench
// 1 = dark anodized plinth tray beneath specimen block
// 2 = exposed fine sub-armor sediment block (sand + pea gravel)
// 3 = coarse upstream-dipping imbricated armor cobbles
// 4 = saltating hopping bedload pebbles in current

struct MapRes {
    float d;
    int mat;
    vec3 cellId;
    vec3 localP;
    float aux;
    float crevice;
};

MapRes mapHero(vec3 p) {
    MapRes best;
    best.d = 1e5;
    best.mat = 1;
    best.cellId = vec3(0.0);
    best.localP = vec3(0.0);
    best.aux = 0.0;
    best.crevice = 1.0;

    // 1. Sleek machined specimen plinth base resting on bench
    float dPlinth = sdBox(p - vec3(0.0, 0.032, 0.0), vec3(BLOCK_HALF_XZ.x + 0.045, 0.032, BLOCK_HALF_XZ.y + 0.045)) - 0.008;
    best.d = dPlinth;
    best.mat = 1;

    // 2. Fine unsorted sub-armor fluvial sediment block (visible on front & side cutaway walls!)
    {
        float topY = subArmorBaseY(p.xz);
        // Subtle sand-shadow lee tails deposited slightly downstream (+X) between cobbles
        float leeRipple = 0.012 * sin(p.x * 11.0 + sin(p.z * 7.5)) * (0.5 + 0.5 * fbm2(p.xz * 4.5));
        topY += leeRipple;

        vec3 bCenter = vec3(0.0, 0.062 + 0.5 * (topY - 0.062), 0.0);
        vec3 bHalf = vec3(BLOCK_HALF_XZ.x, max(0.02, 0.5 * (topY - 0.062)), BLOCK_HALF_XZ.y);
        float dBlock = sdBox(p - bCenter, bHalf) - 0.006;

        // Subtle organic granular relief + embedded 3D pea-gravel bumps on the vertical cutaway faces!
        if (dBlock < 0.045 && dBlock > -0.045) {
            float granBump = (fbm2(vec2(p.x + p.z, p.y) * 32.0) - 0.5) * 0.0085
                           + (vnoise2(vec2(p.x * 1.3 - p.z, p.y) * 72.0) - 0.5) * 0.0038;
            // Stratified horizontal alluvial bedding laminae in sub-armor cross-section
            float bedding = 0.0038 * sin(p.y * 48.0 + fbm2(p.xz * 3.8) * 2.6);
            dBlock += granBump + bedding;

            // Discrete protruding 3D pea-gravel clasts embedded along the front (+Z) cutaway wall
            if (p.z > BLOCK_HALF_XZ.y - 0.045 && p.y > 0.09 && p.y < topY - 0.025 && abs(p.x) < BLOCK_HALF_XZ.x - 0.04) {
                vec2 pCell = floor(vec2(p.x, p.y) * 18.0);
                vec3 pRnd = hash33(vec3(pCell, 51.3));
                if (pRnd.z > 0.58) {
                    vec2 pC = (pCell + 0.22 + 0.56 * pRnd.xy) / 18.0;
                    float pRad = 0.014 + 0.010 * pRnd.x;
                    float dPea = sdEllipsoid(p - vec3(pC.x, pC.y, BLOCK_HALF_XZ.y - 0.002), vec3(pRad * 1.25, pRad * 0.82, pRad * 0.85));
                    dBlock = min(dBlock, dPea);
                }
            }
        }

        if (dBlock < best.d) {
            best.d = dBlock;
            best.mat = 2;
            best.aux = topY - p.y; // depth below armor interface
        }
    }

    // 3. Coarse upstream-dipping imbricated armor cobbles
    CobbleHit ch = evalImbricatedArmor(p);
    if (ch.d < best.d) {
        best.d = ch.d;
        best.mat = 3;
        best.cellId = ch.cellId;
        best.localP = ch.localP;
        best.aux = ch.layer;
        best.crevice = ch.crevice;
    }

    // 4. Tiny saltating pebbles hopping left-to-right over the wet armor in the current
    {
        float phase = fract(uTime / 3.0);
        for (int i = 0; i < 6; i++) {
            float fi = float(i);
            float u = fract(phase + fi * 0.167);
            float sx = mix(-BLOCK_HALF_XZ.x + 0.10, BLOCK_HALF_XZ.x - 0.10, u);
            float sz = mix(-BLOCK_HALF_XZ.y + 0.16, BLOCK_HALF_XZ.y - 0.16, hash11(fi * 17.3 + 2.1));
            // Parabolic saltation hops (2 hops across the block)
            float hop = abs(sin(u * PI * 3.0 + fi * 1.3));
            float sy = subArmorBaseY(vec2(sx, sz)) + 0.105 + 0.055 * hop;
            vec3 q = p - vec3(sx, sy, sz);
            q.xy = rot2(u * TAU * 3.0 + fi) * q.xy;
            float rSalt = 0.017 + 0.005 * hash11(fi * 9.7);
            float dS = sdEllipsoid(q, vec3(rSalt * 1.25, rSalt * 0.72, rSalt));
            if (dS < best.d) {
                best.d = dS;
                best.mat = 4;
                best.cellId = vec3(fi * 7.1, 3.3, 1.9);
                best.localP = q;
                best.crevice = 1.0;
            }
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
    float t = 0.018;
    for (int i = 0; i < 40; i++) {
        float h = mapHeroDist(ro + rd * t);
        if (h < 0.0007) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.68, 0.012, 0.16);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.015 + 0.048 * float(i);
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.35 * occ, 0.08, 1.0);
}

// -----------------------------------------------------------------------------
// PBR, Wet River Lithology & Animated Water Caustics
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

// Flowing stream caustic network advecting left-to-right (+X)
float evalWaterCaustic(vec2 xz) {
    float phase = fract(uTime / 3.0);
    // Seamless periodic scroll in X: 2*PI multiple over 3.0s
    vec2 p1 = vec2(xz.x * 5.2 - phase * 2.0, xz.y * 6.8);
    vec2 p2 = vec2(xz.x * 8.4 - phase * 3.0, xz.y * 9.5 + 3.1);
    float w1 = sin(p1.x * PI + sin(p1.y * 2.5)) * cos(p1.y * 2.2 + cos(p1.x * PI * 0.5));
    float w2 = sin(p2.x * PI - cos(p2.y * 2.1)) * cos(p2.y * 1.9 - sin(p2.x * PI * 0.5));
    float c = 1.0 - abs(w1 * 0.6 + w2 * 0.4);
    return pow(clamp(c, 0.0, 1.0), 4.0);
}

vec3 evalRiverCobbleAlbedo(vec3 cid, vec3 lp) {
    vec3 rnd = hash33(cid);
    float lith = rnd.x;
    vec3 col;

    if (lith < 0.28) {
        // Blue-grey fluvial greywacke / slate cobble with pale quartz hairline vein
        col = mix(vec3(0.24, 0.28, 0.33), vec3(0.38, 0.42, 0.46), rnd.y);
        float vein = smoothstep(0.012, 0.002, abs(lp.x * 0.7 + lp.z * 0.5 + 0.02 * sin(lp.z * 32.0)));
        col = mix(col, vec3(0.76, 0.77, 0.74), vein * step(0.45, rnd.z) * 0.65);
    } else if (lith < 0.52) {
        // Warm iron-stained red-ochre sandstone / jasper cobble
        col = mix(vec3(0.52, 0.26, 0.16), vec3(0.68, 0.39, 0.23), rnd.y);
        float band = 0.5 + 0.5 * sin(lp.y * 75.0 + fbm2(lp.xz * 22.0) * 3.5);
        col *= mix(0.86, 1.12, band);
    } else if (lith < 0.72) {
        // Olive-buff quartzite / chert river cobble
        col = mix(vec3(0.48, 0.44, 0.32), vec3(0.66, 0.60, 0.45), rnd.y);
    } else if (lith < 0.87) {
        // Pale milky quartz cobble
        col = mix(vec3(0.66, 0.64, 0.58), vec3(0.80, 0.77, 0.70), rnd.y);
    } else {
        // Fine crystalline salt-and-pepper granodiorite cobble (multi-scale quartz + feldspar + dark biotite!)
        float c1 = vnoise2(lp.xz * 240.0 + rnd.xy * 19.0);
        float c2 = vnoise2(lp.xy * 360.0 + rnd.yz * 27.0);
        float c3 = fbm2(lp.xz * 85.0 + rnd.zx * 13.0);
        vec3 feldspar = mix(vec3(0.66, 0.61, 0.54), vec3(0.76, 0.72, 0.66), c3);
        vec3 biotite = vec3(0.16, 0.17, 0.19);
        vec3 quartz = vec3(0.82, 0.81, 0.78);
        col = mix(feldspar, biotite, smoothstep(0.62, 0.78, c1));
        col = mix(col, quartz, smoothstep(0.72, 0.86, c2) * 0.55);
    }

    // Natural mineral grain mottling + subtle dark algal/silt biofilm tint near cobble underside
    float mineralNoise = fbm2(lp.xz * 42.0 + rnd.yz * 11.0);
    float microGrit = vnoise2(lp.xz * 180.0 + rnd.xy * 33.0);
    col *= mix(0.84, 1.12, mineralNoise) * mix(0.92, 1.08, microGrit);
    return col;
}

vec3 evalStudioEnv(vec3 dir, int mode) {
    float y = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 bot, mid, top;
    if (mode == 1) {
        bot = vec3(0.16);
        mid = vec3(0.34);
        top = vec3(0.62);
    } else if (mode == 2) {
        bot = vec3(0.10, 0.12, 0.14);
        mid = vec3(0.24, 0.26, 0.30);
        top = vec3(0.48, 0.50, 0.55);
    } else if (mode == 3) {
        bot = vec3(0.14, 0.16, 0.18);
        mid = vec3(0.42, 0.46, 0.50);
        top = vec3(0.82, 0.78, 0.72);
    } else {
        bot = vec3(0.14, 0.16, 0.18);
        mid = vec3(0.34, 0.38, 0.42);
        top = vec3(0.64, 0.70, 0.76);
    }
    vec3 env = mix(bot, mid, smoothstep(0.24, 0.54, y));
    env = mix(env, top, smoothstep(0.52, 0.90, y));
    float sb = smoothstep(0.68, 0.96, dot(dir, normalize(vec3(-0.32, 0.85, 0.35))));
    env += (mode == 1 ? vec3(0.44) : vec3(0.52, 0.52, 0.50)) * sb;
    return env;
}

void getLights(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir = normalize(vec3(-0.55, 0.72, 0.50));
        keyCol = vec3(2.60);
        fillDir = normalize(vec3(0.68, 0.42, 0.45));
        fillCol = vec3(0.95);
        rimDir = normalize(vec3(0.25, 0.52, -0.82));
        rimCol = vec3(0.92);
    } else if (mode == 2) {
        // Low upstream grazing light raking across every overlapping cobble edge!
        keyDir = normalize(vec3(-0.92, 0.24, 0.30));
        keyCol = vec3(3.25, 2.82, 2.30);
        fillDir = normalize(vec3(0.70, 0.38, 0.52));
        fillCol = vec3(0.62, 0.72, 0.88);
        rimDir = normalize(vec3(0.38, 0.58, -0.72));
        rimCol = vec3(1.15, 1.24, 1.38);
    } else if (mode == 3) {
        keyDir = normalize(vec3(0.22, 0.44, -0.86));
        keyCol = vec3(3.30, 3.02, 2.60);
        fillDir = normalize(vec3(-0.45, 0.44, 0.76));
        fillCol = vec3(0.92, 0.96, 1.04);
        rimDir = normalize(vec3(-0.62, 0.52, -0.56));
        rimCol = vec3(1.38, 1.30, 1.20);
    } else {
        // Hero: directional key from upstream-front-left so every imbricated cobble face catches crisp light
        // while its overhanging downstream lip casts a bold shadow onto the next cobble!
        keyDir = normalize(vec3(-0.58, 0.68, 0.52));
        keyCol = vec3(2.82, 2.68, 2.46);
        fillDir = normalize(vec3(0.72, 0.42, 0.48));
        fillCol = vec3(0.80, 0.90, 1.04);
        rimDir = normalize(vec3(0.28, 0.56, -0.78));
        rimCol = vec3(1.18, 1.24, 1.34);
    }
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // 2.5x Macro right at the front cutaway corner: overlapping upstream-tilted wet cobbles
        // directly over the exposed fine sand-and-pea-gravel sub-armor!
        ro = vec3(0.38, 0.78, 1.48);
        ta = vec3(-0.04, 0.36, 0.44);
        fov = 1.65;
    } else {
        // Hero low 3/4 view framing the complete fluvial cutaway block with comfortable margin
        ro = vec3(0.72, 1.50, 3.12);
        ta = vec3(0.0, 0.30, 0.02);
        fov = 1.48;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLights(uLightMode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 col = evalStudioEnv(rd, uLightMode) * 0.82;

    float t = 0.0;
    float tMax = 14.0;
    float hitEps = (uCamMode == 1) ? 0.0005 : 0.0008;
    bool hit = false;
    float tPrev = 0.0;

    for (int i = 0; i < 145; i++) {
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
        float stepScale = (abs(p.x) < 1.45 && abs(p.z) < 1.05 && p.y < 0.9) ? 0.55 : 0.85;
        t += clamp(d * stepScale, hitEps * 0.42, 0.35);
        if (t > tMax) break;
    }

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 V = -rd;
        float dHero = mapHeroDist(p);
        bool isBench = (p.y - BENCH_Y) <= (dHero + 0.0012);

        float nEps = (uCamMode == 1) ? 0.00055 : 0.0011;
        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormal(p, nEps);
        float ao = calcAO(p, N);
        float shKey = calcSoftShadow(p + N * 0.012, keyDir, 5.0, 14.0);
        float pixFoot = max(length(fwidth(p)), 0.0005);

        if (isBench) {
            float r = length(p.xz);
            float tex = fbm2(p.xz * 4.5) * 0.6 + fbm2(p.xz * 18.0) * 0.4;
            vec3 albedo = mix(vec3(0.14, 0.15, 0.165), vec3(0.21, 0.22, 0.235), tex);
            if (uLightMode == 1) albedo = vec3(mix(0.16, 0.22, tex));

            float diffK = max(dot(N, keyDir), 0.0) * shKey;
            float diffF = max(dot(N, fillDir), 0.0);
            float diffR = max(dot(N, rimDir), 0.0);
            vec3 Hk = normalize(keyDir + V);
            float specK = ggxD(max(dot(N, Hk), 0.0), 0.54) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.04) * 0.24 * shKey;
            vec3 envD = evalStudioEnv(N, uLightMode) * 0.44 * ao;

            col = albedo * (keyCol * diffK / PI + fillCol * diffF / PI * 0.55 + rimCol * diffR / PI * 0.35 + envD) + keyCol * specK;
            float fade = smoothstep(3.4, 9.5, r);
            vec3 bg = evalStudioEnv(vec3(rd.x, max(rd.y, 0.03), rd.z), uLightMode) * 0.82;
            col = mix(col, bg, fade);
        } else {
            MapRes m = mapHero(p);
            float wY = waterLevelY(p.xz);
            float subDepth = wY - p.y; // > 0 when submerged under shallow stream water
            float openVal = clamp(uOpen, 0.0, 1.0);
            bool onTop = (N.y > 0.35);

            if (m.mat == 3 || m.mat == 4) {
                // -------------------------------------------------------------
                // Imbricated Wet River Cobbles (or Hopping Saltating Clasts)
                // -------------------------------------------------------------
                vec3 albedo = evalRiverCobbleAlbedo(m.cellId, m.localP);

                // Wetness: cobbles are glossy wet below & near the stream line, slightly drier at crests when uOpen=1
                float wetness = smoothstep(-0.085, 0.015, subDepth) * (1.0 - 0.55 * openVal);
                // Wet darkening (physical refractive index matching lowers internal scatter albedo)
                albedo *= mix(1.0, 0.68, wetness * 0.72);

                if (uLightMode == 1) {
                    vec3 rnd = hash33(m.cellId);
                    albedo = vec3(mix(0.32, 0.70, rnd.y));
                }

                // Micro-mineral rock normal texture (natural wet river-worn stone grit)
                float detailFade = 1.0 - smoothstep(0.005, 0.025, pixFoot);
                float mx = fbm2(m.localP.xz * 65.0 + m.cellId.xy * 7.0) - 0.5;
                float mz = fbm2(m.localP.xy * 65.0 + m.cellId.yz * 7.0) - 0.5;
                float pit = (vnoise2(m.localP.xz * 145.0 + m.cellId.yx * 13.0) - 0.5) * 0.45;
                vec3 gN = normalize(N + vec3(mx + pit, 0.0, mz - pit) * (0.24 * detailFade));

                float rough = mix(0.54, 0.22, wetness);
                float totalAO = ao * mix(0.58, 1.04, m.crevice);

                float diffK = orenNayar(gN, V, keyDir, rough + 0.15) * shKey;
                float diffF = orenNayar(gN, V, fillDir, rough + 0.15);
                float diffR = orenNayar(gN, V, rimDir, rough + 0.15);

                vec3 Hk = normalize(keyDir + V);
                vec3 Hr = normalize(rimDir + V);
                float f0 = mix(0.04, 0.055, wetness);
                float specK = ggxD(max(dot(gN, Hk), 0.0), rough) * fresnelSchlick(max(dot(Hk, V), 0.0), f0) * mix(0.30, 0.85, wetness) * shKey;
                float specR = ggxD(max(dot(gN, Hr), 0.0), rough + 0.08) * fresnelSchlick(max(dot(Hr, V), 0.0), f0) * 0.35;

                // Animated shallow-stream caustics & smooth physical capillary waterline meniscus
                // (eliminates hard waterline step seams across wet cobbles!)
                float waterMask = smoothstep(-0.008, 0.020, subDepth) * smoothstep(0.18, 0.45, N.y) * (1.0 - openVal);
                float meniscus = exp(-subDepth * subDepth * 14000.0) * smoothstep(0.15, 0.45, N.y) * (1.0 - openVal);
                float caust = 0.0;
                if (waterMask > 0.01) {
                    caust = evalWaterCaustic(p.xz) * waterMask * shKey;
                }

                vec3 envD = evalStudioEnv(gN, uLightMode) * 0.36 * totalAO;
                vec3 envS = evalStudioEnv(reflect(-V, gN), uLightMode) * fresnelSchlick(max(dot(gN, V), 0.0), f0) * mix(0.24, 0.64, wetness) * totalAO;

                col = albedo * totalAO * (
                    keyCol * diffK / PI +
                    fillCol * diffF / PI * 0.56 +
                    rimCol * diffR / PI * 0.42 +
                    envD
                );
                col += keyCol * specK + rimCol * specR + envS;
                vec3 caustTint = (uLightMode == 1) ? vec3(0.42) : vec3(0.45, 0.62, 0.68);
                col += caustTint * caust * 0.52;

                // Smooth clearcoat flowing water sheen + subtle bright capillary meniscus glint at waterline
                if (waterMask > 0.005 || meniscus > 0.02) {
                    float phase = fract(uTime / 3.0);
                    float wFlowX = sin(p.x * 22.0 - TAU * phase * 2.0 + p.z * 5.0) * 0.08;
                    float wFlowZ = cos(p.z * 26.0 + p.x * 10.0 - TAU * phase * 2.0) * 0.06;
                    vec3 wN = normalize(vec3(wFlowX, 1.0, wFlowZ));
                    float wFres = fresnelSchlick(max(dot(wN, V), 0.0), 0.028);
                    float wSpec = ggxD(max(dot(wN, Hk), 0.0), 0.085) * wFres * 0.38 * shKey;
                    // Smooth Beer-Lambert shallow river absorption
                    vec3 absorb = exp(-vec3(2.4, 1.4, 1.1) * max(subDepth, 0.0));
                    if (uLightMode != 1) col *= mix(vec3(1.0), absorb, 0.42 * waterMask);
                    vec3 waterAdd = evalStudioEnv(reflect(-V, wN), uLightMode) * wFres * 0.42 + keyCol * wSpec;
                    col += waterAdd * waterMask;
                    // Subtle capillary meniscus rim highlight right where water clings to emergent stones
                    vec3 menCol = (uLightMode == 1) ? vec3(0.30) : vec3(0.32, 0.38, 0.42);
                    col += menCol * meniscus * (0.28 + 0.55 * shKey) * wFres * 3.0;
                }
            } else if (m.mat == 2) {
                // -------------------------------------------------------------
                // Fine Unsorted Sub-Armor Sand & Pea-Gravel Matrix (Cutaway & Interstices)
                // -------------------------------------------------------------
                FineSample fg = evalSubArmorGrains(p, 58.0);
                FineSample fgFine = evalSubArmorGrains(p + vec3(4.1, 2.3, -1.7), 135.0);
                vec3 h1 = hash33(fg.cellId);

                float detailFade = 1.0 - smoothstep(0.004, 0.024, pixFoot);
                vec3 gN = normalize(N + fg.dir * (0.38 * detailFade) + fgFine.dir * (0.18 * detailFade));

                // Fine fluvial sand & dark pea-gravel mix (dramatically finer than top armor cobbles!)
                vec3 sandCol;
                if (fg.isPea > 0.5) {
                    // Occasional tiny dark-grey or warm-ochre pea gravel clast inside the fine matrix
                    sandCol = mix(vec3(0.24, 0.25, 0.27), vec3(0.52, 0.36, 0.24), h1.x);
                } else {
                    sandCol = mix(vec3(0.46, 0.38, 0.29), vec3(0.64, 0.54, 0.41), h1.y);
                }

                // Subtle horizontal alluvial stratification bands along the vertical cutaway face
                float strata = 0.5 + 0.5 * sin(p.y * 34.0 + fbm2(p.xz * 4.0) * 2.2);
                sandCol *= mix(0.84, 1.12, strata);

                // Capillary wetness darkening near top armor interface
                float wetGrad = smoothstep(0.26, 0.0, m.aux) * (1.0 - 0.45 * openVal);
                sandCol *= mix(1.0, 0.68, wetGrad * 0.65);

                if (uLightMode == 1) {
                    sandCol = vec3(mix(0.32, 0.56, h1.y) * mix(0.88, 1.08, strata));
                }

                float crevAO = mix(1.0, mix(0.50, 1.04, fg.edge), detailFade);
                float totalAO = ao * crevAO;

                float rough = mix(0.76, 0.34, wetGrad);
                float diffK = orenNayar(gN, V, keyDir, rough) * shKey;
                float diffF = orenNayar(gN, V, fillDir, rough);
                float diffR = orenNayar(gN, V, rimDir, rough);
                vec3 Hk = normalize(keyDir + V);
                float specK = ggxD(max(dot(gN, Hk), 0.0), mix(0.55, 0.22, wetGrad)) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.04) * 0.32 * shKey;
                vec3 envD = evalStudioEnv(gN, uLightMode) * 0.36 * totalAO;

                col = sandCol * totalAO * (
                    keyCol * diffK / PI +
                    fillCol * diffF / PI * 0.55 +
                    rimCol * diffR / PI * 0.38 +
                    envD
                ) + keyCol * specK;

                // Subtle animated water caustics on exposed top sand lee-tails between cobbles
                if (subDepth > 0.0 && onTop && openVal < 0.9) {
                    float caust = evalWaterCaustic(p.xz) * smoothstep(0.0, 0.02, subDepth) * shKey;
                    vec3 caustTint = (uLightMode == 1) ? vec3(0.42) : vec3(0.45, 0.62, 0.68);
                    col += caustTint * caust * 0.45 * (1.0 - openVal);
                }
            } else {
                // Dark anodized specimen plinth tray
                float brush = vnoise2(p.xz * 48.0);
                vec3 baseCol = mix(vec3(0.12, 0.13, 0.145), vec3(0.18, 0.19, 0.21), brush);
                if (uLightMode == 1) baseCol = vec3(0.18);
                vec3 Hk = normalize(keyDir + V);
                float NdotK = max(dot(N, keyDir), 0.0);
                float specK = ggxD(max(dot(N, Hk), 0.0), 0.34) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.45) * 0.38 * NdotK * shKey;
                vec3 envS = evalStudioEnv(reflect(-V, N), uLightMode) * 0.28 * ao;
                col = baseCol * (keyCol * NdotK * shKey / PI + fillCol * max(dot(N, fillDir), 0.0) / PI * 0.5 + evalStudioEnv(N, uLightMode) * 0.40 * ao) + keyCol * specK + envS;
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
