#version 300 es
precision highp float;
precision highp int;

// =============================================================================
// Granular Study 12 — Grain Arch at Hopper Throat
// =============================================================================
// Front-sectioned laboratory wedge silo hopper showing granular jamming:
// a self-supporting upward-convex masonry-like arch of interlocking mineral
// grains spans the converging throat orifice (~5 grain diameters wide),
// suspending the dense packed granular column above an open shadow void while
// detached loose grains fall continuously onto a small discharged repose cone.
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
const float THROAT_Y = 0.78;
const float THROAT_HALF_W = 0.275;
const float HOPPER_SLOPE = 0.54;
const float HOPPER_TOP_Y = 1.96;
const float HOPPER_HALF_Z = 0.29;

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
        p = rot * p * 2.03 + vec2(11.3, 27.1);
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
// Hopper Inner Profile & Jamming Arch Curve
// -----------------------------------------------------------------------------
float hopperInnerHalfX(float y) {
    float dy = max(y - THROAT_Y, 0.0);
    return THROAT_HALF_W + HOPPER_SLOPE * dy;
}

// Parabolic/catenary jamming arch centerline spanning the throat
float archCenterY(float x) {
    float nx = x / 0.335;
    float archLift = 0.255 * (1.0 - nx * nx * 0.88);
    return THROAT_Y + 0.055 + archLift;
}

float dischargedPileY(vec2 xz) {
    float r = length(xz);
    float openVal = clamp(uOpen, 0.0, 1.0);
    float baseR = 0.34 + 0.04 * openVal + 0.012 * sin(atan(xz.x, xz.y) * 5.0);
    float h = max(0.0, (baseR - r) * 0.68);
    h -= 0.010 * exp(-r * r * 110.0);
    return 0.055 + h;
}

// -----------------------------------------------------------------------------
// Explicit 3D Keystone Arch Grains (Primary Self-Supporting Force Chain)
// -----------------------------------------------------------------------------
struct ArchHit {
    float d;
    int grainIdx;
    vec3 centerW;
};

ArchHit evalArchKeystones(vec3 p) {
    ArchHit res;
    res.d = 1e5;
    res.grainIdx = -1;
    res.centerW = p;

    if (p.y < THROAT_Y - 0.15 || p.y > THROAT_Y + 0.60 || abs(p.x) > 0.65 || abs(p.z) > HOPPER_HALF_Z + 0.06) {
        return res;
    }

    float phase = fract(uTime / 3.0);
    float openVal = clamp(uOpen, 0.0, 1.0);
    float tremor = 0.003 * sin(TAU * phase * 3.0);

    // 7 primary front-row arch stones spanning x in [-0.305, +0.305], tightly wedged into walls
    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float u = (fi - 3.0) / 3.0; // -1..+1
        float gx = u * 0.305 + 0.006 * sin(fi * 3.7);
        float gy = archCenterY(gx) + 0.005 * cos(fi * 5.1);
        float centerDrop = exp(-u * u * 5.5) * openVal * 0.052;
        gy -= centerDrop + tremor * (1.0 - abs(u));
        float gz = HOPPER_HALF_Z - 0.064 - 0.018 * sin(fi * 2.4 + 0.6);

        float slope = -0.255 * 0.88 * (2.0 * gx / (0.335 * 0.335));
        float ang = atan(slope);

        vec3 cW = vec3(gx, gy, gz);
        vec3 q = p - cW;
        q.xy = rot2(-ang) * q.xy;
        q.xz = rot2(0.14 * sin(fi * 4.3)) * q.xz;

        vec3 rad = vec3(
            0.061 + 0.006 * sin(fi * 2.9),
            0.049 + 0.005 * cos(fi * 4.1),
            0.065 + 0.006 * sin(fi * 1.7)
        );

        float dEll = sdEllipsoid(q, rad);
        // Natural river-stone faceted cleavage & sedimentary flattening (eliminates smooth egg look!)
        float facet = 0.0046 * sin(q.x * 56.0 + fi * 1.3) * cos(q.y * 48.0 - fi * 2.1)
                    + 0.0034 * sin((q.x + q.z) * 44.0 + fi * 3.1)
                    + 0.0020 * (vnoise2(q.xy * 78.0 + vec2(fi * 5.7, 2.3)) - 0.5);
        float dGrain = dEll + facet;

        if (dGrain < res.d) {
            res.d = dGrain;
            res.grainIdx = i;
            res.centerW = cW;
        }
    }

    // Second row of arch stones recessed deeper in Z (creates genuine 3D tunnel arch depth!)
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float u = (fi - 2.5) / 2.5;
        float gx = u * 0.275;
        float gy = archCenterY(gx) + 0.014 - exp(-u * u * 5.0) * openVal * 0.036;
        float gz = HOPPER_HALF_Z - 0.185 + 0.016 * cos(fi * 3.1);
        float slope = -0.255 * 0.88 * (2.0 * gx / (0.335 * 0.335));
        float ang = atan(slope);

        vec3 cW = vec3(gx, gy, gz);
        vec3 q = p - cW;
        q.xy = rot2(-ang) * q.xy;
        vec3 rad = vec3(0.066, 0.052, 0.072);
        float dGrain = sdEllipsoid(q, rad) + 0.0025 * sin(q.x * 46.0 + fi * 2.3);

        if (dGrain < res.d) {
            res.d = dGrain;
            res.grainIdx = 10 + i;
            res.centerW = cW;
        }
    }

    return res;
}

// -----------------------------------------------------------------------------
// Intact Whole-Pebble Packed Grain Lattice (Cell-Center Containment)
// -----------------------------------------------------------------------------
struct PackHit {
    float d;
    vec3 cellId;
    vec3 centerW;
    float crevice;
};

// Evaluates intact whole 3D rounded pebbles in either upper hopper (zone=0) or discharged cone (zone=1)
PackHit evalWholePebbles(vec3 p, float freq, int zone) {
    PackHit res;
    res.d = 1e5;
    res.cellId = vec3(0.0);
    res.centerW = p;
    res.crevice = 1.0;

    vec3 sp = p * freq;
    vec3 ip = floor(sp);

    float d1 = 1e5;
    float d2 = 1e5;
    vec3 bestId = vec3(0.0);
    vec3 bestCW = p;
    float rBase = 0.46 / freq;

    // Two-sublattice BCC dense random close packing so pebbles interlock tightly in 3D
    for (int sub = 0; sub < 2; sub++) {
        vec3 subOff = (sub == 0) ? vec3(0.0) : vec3(0.5, 0.5, 0.5);
        vec3 spSub = p * freq + subOff;
        vec3 ipSub = floor(spSub);
        vec3 seedOff = (zone == 1 ? vec3(41.2, 13.7, 7.9) : vec3(0.0)) + vec3(float(sub) * 61.3, float(sub) * 29.1, 0.0);

        for (int z = -1; z <= 1; z++) {
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    vec3 cid = ipSub + vec3(float(x), float(y), float(z));
                    vec3 rnd = hash33(cid + seedOff);
                    vec3 cW = (cid - subOff + 0.28 + 0.44 * rnd) / freq;
                    float rPeb = rBase * (0.86 + 0.24 * rnd.x);

                    // Whole-pebble containment inside zone boundaries (no half-sliced grains!)
                    if (zone == 0) {
                        float inX = hopperInnerHalfX(cW.y);
                        float archFloor = archCenterY(cW.x) + 0.056;
                        float topY = HOPPER_TOP_Y - 0.14 + 0.095 * cos(cW.x * 1.9) - 0.02 * cW.x * cW.x;
                        if (abs(cW.x) > inX - rPeb * 0.78) continue;
                        if (cW.y < archFloor + rPeb * 0.40 || cW.y > topY - rPeb * 0.35) continue;
                        if (cW.z > HOPPER_HALF_Z - rPeb * 0.80 || cW.z < -HOPPER_HALF_Z + rPeb * 0.80) continue;
                    } else {
                        float pileH = dischargedPileY(cW.xz);
                        if (cW.y > pileH - rPeb * 0.25 || cW.y < 0.056 + rPeb * 0.60) continue;
                        if (length(cW.xz) > 0.38 - rPeb * 0.8) continue;
                    }

                    vec3 q = p - cW;
                    float archAng = (zone == 0) ? atan(-0.42 * cW.x) : (rnd.y - 0.5) * 1.2;
                    q.xy = rot2(-archAng + (rnd.z - 0.5) * 0.5) * q.xy;
                    vec3 eRad = vec3(rPeb * 1.12, rPeb * 0.88, rPeb * 0.98);
                    // Subtle faceted stone angularity on every packed river pebble
                    float rockFacet = 0.0026 * sin(q.x * 62.0 + rnd.x * 9.0) * cos(q.y * 58.0 + rnd.y * 7.0);
                    float d = sdEllipsoid(q, eRad) + rockFacet;

                    if (d < d1) {
                        d2 = d1;
                        d1 = d;
                        bestId = cid + vec3(float(sub) * 193.0);
                        bestCW = cW;
                    } else if (d < d2) {
                        d2 = d;
                    }
                }
            }
        }
    }

    res.d = d1;
    res.cellId = bestId;
    res.centerW = bestCW;
    res.crevice = smoothstep(0.0, rBase * 0.55, d2 - d1);
    return res;
}

// -----------------------------------------------------------------------------
// Scene SDF
// -----------------------------------------------------------------------------
// Materials:
// 0 = studio bench
// 1 = gunmetal steel hopper walls & frame
// 2 = brass cutaway bezel / rivets
// 3 = jammed arch keystone grains
// 4 = packed upper hopper bed + discharged repose cone + falling grains
// 5 = deep shadowed inner bed core behind front pebbles

struct MapRes {
    float d;
    int mat;
    float aux;
    vec3 cellId;
    vec3 centerW;
    float crevice;
};

MapRes mapHero(vec3 p) {
    MapRes best;
    best.d = 1e5;
    best.mat = 1;
    best.aux = 0.0;
    best.cellId = vec3(0.0);
    best.centerW = p;
    best.crevice = 1.0;

    // -------------------------------------------------------------------------
    // 1. Front-Sectioned Wedge Hopper Assembly & Support Frame
    // -------------------------------------------------------------------------
    {
        float absX = abs(p.x);
        float wallThick = 0.066;
        float innerX = hopperInnerHalfX(p.y);
        float invNorm = 1.0 / sqrt(1.0 + HOPPER_SLOPE * HOPPER_SLOPE);

        float dWallInner = (innerX - absX) * invNorm;
        float dWallOuter = (absX - (innerX + wallThick)) * invNorm;
        float dWallY = max(THROAT_Y - 0.05 - p.y, p.y - HOPPER_TOP_Y);
        float dWallZ = abs(p.z) - (HOPPER_HALF_Z + 0.022);
        float dSideWalls = max(max(dWallInner, dWallOuter), max(dWallY, dWallZ)) - 0.006;

        // Vertical throat nozzle lips
        float dLip = sdBox(vec3(absX - (THROAT_HALF_W + 0.035), p.y - (THROAT_Y - 0.055), p.z),
                           vec3(0.035, 0.072, HOPPER_HALF_Z + 0.025)) - 0.005;
        dSideWalls = smin(dSideWalls, dLip, 0.012);

        // Top horizontal rim flange
        float topInnerX = hopperInnerHalfX(HOPPER_TOP_Y);
        float dTopLip = sdBox(vec3(absX - (topInnerX + 0.065), p.y - HOPPER_TOP_Y, p.z),
                              vec3(0.065, 0.022, HOPPER_HALF_Z + 0.03)) - 0.005;
        dSideWalls = smin(dSideWalls, dTopLip, 0.010);

        // Back wall enclosing the rear of the hopper
        float dBackWall = max(
            sdBox(vec3(p.x, p.y - 1.35, p.z + HOPPER_HALF_Z + 0.026), vec3(innerX + wallThick, 0.64, 0.024)),
            absX - (innerX + wallThick)
        ) - 0.006;

        float dHopper = min(dSideWalls, dBackWall);

        // Side support stanchions & cross braces
        float dLeg = sdBox(vec3(absX - 0.88, p.y - 0.68, p.z + 0.04), vec3(0.046, 0.68, 0.080)) - 0.008;
        float dBrace = sdBox(vec3(absX - 0.68, p.y - 1.24, p.z + 0.04), vec3(0.24, 0.044, 0.062)) - 0.006;
        // Catch tray resting on bench (wide enough to contain discharged cone completely)
        float dTrayBase = sdBox(p - vec3(0.0, 0.028, 0.0), vec3(0.98, 0.028, 0.48)) - 0.007;
        float dTrayRim = max(
            sdBox(p - vec3(0.0, 0.056, 0.0), vec3(0.98, 0.032, 0.48)),
            -sdBox(p - vec3(0.0, 0.072, 0.0), vec3(0.92, 0.038, 0.42))
        ) - 0.004;

        float dFrame = min(min(dLeg, dBrace), min(dTrayBase, dTrayRim));
        best.d = min(dHopper, dFrame);
        best.mat = 1;

        // Brass cutaway bezel along front sectioned hopper walls
        float dBezel = max(
            max(dWallInner - 0.002, dWallOuter - 0.002),
            max(dWallY + 0.002, abs(p.z - (HOPPER_HALF_Z + 0.026)) - 0.011)
        ) - 0.003;
        if (dBezel < best.d) {
            best.d = dBezel;
            best.mat = 2;
        }

        // Brass mounting bolts on side stanchions
        vec3 boltP = vec3(absX - 0.88, p.y - 1.24, p.z - 0.050);
        float dBolt = length(boltP) - 0.024;
        if (dBolt < best.d) {
            best.d = dBolt;
            best.mat = 2;
        }
    }

    // -------------------------------------------------------------------------
    // 2. Primary Jammed Keystone Arch Spanning the Throat
    // -------------------------------------------------------------------------
    ArchHit ah = evalArchKeystones(p);
    if (ah.d < best.d) {
        best.d = ah.d;
        best.mat = 3;
        best.aux = float(ah.grainIdx);
        best.centerW = ah.centerW;
        best.crevice = 1.0;
    }

    // -------------------------------------------------------------------------
    // 3. Packed Granular Bed Above the Arch (Whole Uncut 3D Pebbles)
    // -------------------------------------------------------------------------
    {
        float innerX = hopperInnerHalfX(p.y);
        float archRoof = archCenterY(p.x) + 0.055;
        float topY = HOPPER_TOP_Y - 0.14 + 0.095 * cos(p.x * 1.9) - 0.02 * p.x * p.x;
        float dColBound = max(max(abs(p.x) - innerX, abs(p.z) - HOPPER_HALF_Z), max(archRoof - p.y, p.y - topY));

        if (dColBound < 0.09) {
            PackHit pk = evalWholePebbles(p, 10.2, 0);
            if (pk.d < best.d) {
                best.d = pk.d;
                best.mat = 4;
                best.aux = 0.0;
                best.cellId = pk.cellId;
                best.centerW = pk.centerW;
                best.crevice = pk.crevice;
            }
            // Recessed dark inner backing well behind the front 2-3 pebble layers
            float dInnerCore = max(
                max(abs(p.x) - (innerX - 0.055), p.z - (HOPPER_HALF_Z - 0.165)),
                max((archRoof + 0.085) - p.y, p.y - (topY - 0.075))
            );
            if (dInnerCore < best.d) {
                best.d = dInnerCore;
                best.mat = 5;
            }
        } else if (dColBound - 0.02 < best.d) {
            best.d = dColBound - 0.02;
            best.mat = 4;
        }
    }

    // -------------------------------------------------------------------------
    // 4. Falling Trickle Grains Below the Open Arch Cavity (Continuous 3s Loop)
    // -------------------------------------------------------------------------
    {
        float phase = fract(uTime / 3.0);
        float openVal = clamp(uOpen, 0.0, 1.0);
        for (int i = 0; i < 11; i++) {
            float fi = float(i);
            float u = fract(phase * 2.0 + fi * 0.091);
            float yStart = THROAT_Y + 0.02 - 0.05 * hash11(fi * 5.3);
            float yEnd = 0.24;
            float gy = mix(yStart, yEnd, u * u);
            float spread = (0.11 + 0.07 * openVal) * (0.35 + 0.65 * u);
            float gx = (hash11(fi * 19.7 + 1.3) - 0.5) * 2.0 * spread;
            float gz = (hash11(fi * 11.3 + 7.1) - 0.5) * 0.16;

            vec3 cW = vec3(gx, gy, gz);
            vec3 q = p - cW;
            q.xy = rot2(u * TAU * 1.5 + fi) * q.xy;
            q.yz = rot2(u * PI + fi * 1.7) * q.yz;
            float rad = 0.028 + 0.008 * hash11(fi * 23.1);
            float dF = sdEllipsoid(q, vec3(rad * 1.15, rad * 0.84, rad));
            if (dF < best.d) {
                best.d = dF;
                best.mat = 4;
                best.aux = 1.0 + fi;
                best.cellId = vec3(fi * 4.3, fi * 9.1, 2.7);
                best.centerW = cW;
                best.crevice = 1.0;
            }
        }
    }

    // -------------------------------------------------------------------------
    // 5. Discharged Repose Cone Resting Cleanly Inside Catch Tray
    // -------------------------------------------------------------------------
    {
        float rXZ = length(p.xz);
        float pileH = dischargedPileY(p.xz);
        float dPileBound = max(max(p.y - pileH, 0.054 - p.y), rXZ - 0.39);

        if (dPileBound < 0.08) {
            PackHit pk = evalWholePebbles(p, 13.0, 1);
            if (pk.d < best.d) {
                best.d = pk.d;
                best.mat = 4;
                best.aux = 0.5;
                best.cellId = pk.cellId;
                best.centerW = pk.centerW;
                best.crevice = pk.crevice;
            }
            // Keep inner backing strictly deep inside pile apex so ZERO flat core shows at pile rim!
            float dConeCore = max(max(p.y - (pileH - 0.072), 0.068 - p.y), rXZ - 0.18);
            if (dConeCore < best.d) {
                best.d = dConeCore;
                best.mat = 5;
            }
        } else if (dPileBound - 0.02 < best.d) {
            best.d = dPileBound - 0.02;
            best.mat = 4;
        }
    }

    // -------------------------------------------------------------------------
    // 6. Scattered Stray Bounced Pebbles Across the Catch Tray Floor
    // -------------------------------------------------------------------------
    if (p.y > 0.045 && p.y < 0.12 && abs(p.x) < 0.86 && abs(p.z) < 0.39) {
        for (int i = 0; i < 12; i++) {
            float fi = float(i);
            float ang = fi * 2.39996 + 0.4;
            float dist = 0.36 + 0.36 * hash11(fi * 11.7 + 2.3);
            vec2 sXZ = vec2(cos(ang) * dist * 1.25, sin(ang) * dist * 0.72);
            if (abs(sXZ.x) > 0.84 || abs(sXZ.y) > 0.35) continue;
            float rS = 0.016 + 0.008 * hash11(fi * 7.3);
            vec3 cW = vec3(sXZ.x, 0.056 + rS * 0.75, sXZ.y);
            vec3 q = p - cW;
            q.xz = rot2(fi * 1.7) * q.xz;
            float dS = sdEllipsoid(q, vec3(rS * 1.2, rS * 0.78, rS));
            if (dS < best.d) {
                best.d = dS;
                best.mat = 4;
                best.aux = 0.5;
                best.cellId = vec3(fi * 19.1, 4.7, 8.3);
                best.centerW = cW;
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
    float t = 0.022;
    for (int i = 0; i < 42; i++) {
        float h = mapHeroDist(ro + rd * t);
        if (h < 0.0008) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.72, 0.014, 0.18);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.016 + 0.056 * float(i);
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.25 * occ, 0.08, 1.0);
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
        bot = vec3(0.18);
        mid = vec3(0.36);
        top = vec3(0.62);
    } else if (mode == 2) {
        bot = vec3(0.12, 0.125, 0.14);
        mid = vec3(0.24, 0.255, 0.285);
        top = vec3(0.45, 0.47, 0.52);
    } else if (mode == 3) {
        bot = vec3(0.14, 0.15, 0.17);
        mid = vec3(0.42, 0.44, 0.48);
        top = vec3(0.80, 0.76, 0.70);
    } else {
        bot = vec3(0.16, 0.165, 0.18);
        mid = vec3(0.34, 0.36, 0.39);
        top = vec3(0.64, 0.67, 0.72);
    }
    vec3 env = mix(bot, mid, smoothstep(0.24, 0.54, y));
    env = mix(env, top, smoothstep(0.52, 0.90, y));
    float sb = smoothstep(0.68, 0.96, dot(dir, normalize(vec3(0.25, 0.85, 0.42))));
    env += (mode == 1 ? vec3(0.42) : vec3(0.48, 0.46, 0.44)) * sb;
    return env;
}

void getLights(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir = normalize(vec3(0.52, 0.64, 0.62));
        keyCol = vec3(2.60);
        fillDir = normalize(vec3(-0.66, 0.36, 0.58));
        fillCol = vec3(0.95);
        rimDir = normalize(vec3(-0.20, 0.52, -0.82));
        rimCol = vec3(0.88);
    } else if (mode == 2) {
        keyDir = normalize(vec3(0.94, 0.16, 0.26));
        keyCol = vec3(3.25, 2.80, 2.30);
        fillDir = normalize(vec3(-0.75, 0.32, 0.56));
        fillCol = vec3(0.58, 0.68, 0.82);
        rimDir = normalize(vec3(-0.35, 0.62, -0.70));
        rimCol = vec3(1.10, 1.18, 1.32);
    } else if (mode == 3) {
        keyDir = normalize(vec3(-0.22, 0.42, -0.88));
        keyCol = vec3(3.30, 3.00, 2.60);
        fillDir = normalize(vec3(0.42, 0.38, 0.82));
        fillCol = vec3(0.95, 0.98, 1.05);
        rimDir = normalize(vec3(0.62, 0.52, -0.58));
        rimCol = vec3(1.35, 1.28, 1.18);
    } else {
        keyDir = normalize(vec3(0.52, 0.62, 0.64));
        keyCol = vec3(2.80, 2.62, 2.40);
        fillDir = normalize(vec3(-0.70, 0.36, 0.58));
        fillCol = vec3(0.82, 0.90, 1.02);
        rimDir = normalize(vec3(-0.24, 0.58, -0.78));
        rimCol = vec3(1.12, 1.18, 1.28);
    }
}

vec3 mineralGrainColor(vec3 rnd, bool isArchKeystone) {
    vec3 c;
    if (rnd.x < 0.24) {
        c = mix(vec3(0.66, 0.42, 0.24), vec3(0.78, 0.54, 0.32), rnd.y);
    } else if (rnd.x < 0.48) {
        c = mix(vec3(0.74, 0.64, 0.50), vec3(0.84, 0.76, 0.62), rnd.y);
    } else if (rnd.x < 0.72) {
        c = mix(vec3(0.56, 0.30, 0.20), vec3(0.68, 0.40, 0.26), rnd.y);
    } else if (rnd.x < 0.88) {
        c = mix(vec3(0.36, 0.38, 0.42), vec3(0.48, 0.50, 0.54), rnd.y);
    } else {
        c = mix(vec3(0.52, 0.45, 0.36), vec3(0.64, 0.56, 0.45), rnd.y);
    }
    if (isArchKeystone) {
        // Subtle warm terracotta/ochre emphasis so the jammed force-chain arch reads immediately
        c = mix(c, vec3(0.78, 0.48, 0.24), 0.36);
    }
    return c;
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // 2.5x Macro directly on the wedged jamming arch at the hopper throat + open shadow cavity below
        ro = vec3(0.18, THROAT_Y + 0.14, 1.48);
        ta = vec3(0.0, THROAT_Y + 0.15, 0.14);
        fov = 1.65;
    } else {
        // Hero 3/4 view framing the complete hopper from upper rim to catch tray with clean margin
        ro = vec3(0.66, 1.32, 3.86);
        ta = vec3(0.0, 0.98, 0.0);
        fov = 1.44;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLights(uLightMode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 col = evalStudioEnv(rd, uLightMode) * 0.84;

    float t = 0.0;
    float tMax = 15.0;
    float hitEps = (uCamMode == 1) ? 0.0005 : 0.0008;
    bool hit = false;
    float tPrev = 0.0;

    for (int i = 0; i < 150; i++) {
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
        float stepScale = (p.y < 2.15 && abs(p.x) < 1.25 && abs(p.z) < 0.72) ? 0.56 : 0.85;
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
        float shKey = calcSoftShadow(p + N * 0.012, keyDir, 5.5, 13.0);

        if (isBench) {
            float r = length(p.xz);
            float tex = fbm2(p.xz * 4.2) * 0.6 + fbm2(p.xz * 16.0) * 0.4;
            vec3 albedo = mix(vec3(0.16, 0.165, 0.175), vec3(0.23, 0.235, 0.245), tex);
            if (uLightMode == 1) albedo = vec3(mix(0.18, 0.24, tex));

            float diffK = max(dot(N, keyDir), 0.0) * shKey;
            float diffF = max(dot(N, fillDir), 0.0);
            float diffR = max(dot(N, rimDir), 0.0);
            vec3 Hk = normalize(keyDir + V);
            float specK = ggxD(max(dot(N, Hk), 0.0), 0.58) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.04) * 0.22 * shKey;
            vec3 envD = evalStudioEnv(N, uLightMode) * 0.44 * ao;

            col = albedo * (keyCol * diffK / PI + fillCol * diffF / PI * 0.55 + rimCol * diffR / PI * 0.35 + envD) + keyCol * specK;
            float fade = smoothstep(3.8, 10.5, r);
            vec3 bg = evalStudioEnv(vec3(rd.x, max(rd.y, 0.03), rd.z), uLightMode) * 0.84;
            col = mix(col, bg, fade);
        } else {
            MapRes m = mapHero(p);

            if (m.mat == 3 || m.mat == 4) {
                bool isArch = (m.mat == 3);
                vec3 rnd = isArch
                    ? hash33(vec3(m.aux * 3.1 + 1.7, m.aux * 7.3 + 2.1, m.aux * 5.9))
                    : hash33(m.cellId);

                // Tactile rocky stone normal: multi-scale mineral grain + sedimentary micro-pitting
                vec3 loc = p - m.centerW;
                float mX = fbm2(loc.xy * 75.0 + rnd.xy * 14.0) - 0.5;
                float mY = fbm2(loc.yz * 75.0 + rnd.yz * 14.0) - 0.5;
                float grit = (vnoise2(loc.xz * 190.0 + rnd.zx * 23.0) - 0.5) * 0.65;
                vec3 gN = normalize(N + vec3(mX + grit, mY - grit * 0.6, mX * 0.5 + grit * 0.5) * 0.28);

                vec3 albedo = mineralGrainColor(rnd, isArch);
                // Sedimentary stratification + fine mineral crystal speckling inside every stone
                float strata = 0.5 + 0.5 * sin(dot(loc, normalize(rnd - 0.5 + vec3(0.01))) * 95.0 + fbm2(loc.xy * 36.0) * 3.0);
                float speck = vnoise2(loc.xy * 185.0 + rnd.xy * 31.0);
                float mineralTex = fbm2(p.xy * 32.0 + rnd.xy * 15.0);
                albedo *= mix(0.82, 1.15, mineralTex) * mix(0.90, 1.10, strata);
                albedo = mix(albedo, albedo * vec3(0.58, 0.55, 0.52), smoothstep(0.76, 0.92, speck) * 0.45);
                // Hairline quartz mineral veins on ~30% of stones
                if (rnd.z > 0.70) {
                    float vein = smoothstep(0.0045, 0.0008, abs(loc.x * 0.7 - loc.y * 0.6 + 0.008 * sin(loc.z * 70.0)));
                    albedo = mix(albedo, vec3(0.88, 0.85, 0.78), vein * 0.55);
                }

                if (isArch) {
                    // Subtle chalky mineral-abrasion contact powder right at jammed stone-to-stone & wall friction cusps!
                    float contactWear = smoothstep(0.72, 0.24, ao);
                    albedo = mix(albedo, vec3(0.84, 0.76, 0.64), contactWear * 0.26);
                }

                if (uLightMode == 1) {
                    albedo = vec3(mix(isArch ? 0.54 : 0.40, isArch ? 0.76 : 0.62, rnd.y) * mix(0.90, 1.10, strata));
                }

                float rough = mix(0.52, 0.76, rnd.z);
                float totalAO = ao * mix(0.50, 1.04, m.crevice);

                float diffK = orenNayar(gN, V, keyDir, rough) * shKey;
                float diffF = orenNayar(gN, V, fillDir, rough);
                float diffR = orenNayar(gN, V, rimDir, rough);

                vec3 Hk = normalize(keyDir + V);
                float specK = ggxD(max(dot(gN, Hk), 0.0), rough * 0.78) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.045) * 0.24 * shKey;
                // Subtle quartz micro-facet glints on crushed rock grains
                float glint = pow(max(dot(gN, Hk), 0.0), 64.0) * smoothstep(0.68, 0.95, speck) * 0.55 * shKey;

                float wrapK = max(0.0, (dot(N, keyDir) + 0.42) / 1.42);
                vec3 bounceTint = (uLightMode == 1) ? vec3(0.42) : vec3(0.68, 0.46, 0.26);
                vec3 multiBounce = bounceTint * albedo * (0.20 * wrapK * (0.4 + 0.6 * shKey) + 0.14 * ao);

                vec3 envD = evalStudioEnv(gN, uLightMode) * 0.36 * totalAO;
                vec3 envS = evalStudioEnv(reflect(-V, gN), uLightMode) * fresnelSchlick(max(dot(gN, V), 0.0), 0.04) * 0.20 * totalAO;

                col = albedo * totalAO * (
                    keyCol * diffK / PI +
                    fillCol * diffF / PI * 0.56 +
                    rimCol * diffR / PI * 0.40 +
                    envD
                );
                col += multiBounce + keyCol * (specK + glint) + envS;

                if (uLightMode == 3) {
                    float rimF = pow(1.0 - max(dot(N, V), 0.0), 3.0);
                    col += vec3(0.95, 0.78, 0.55) * albedo * rimF * 0.55 * totalAO;
                }
            } else if (m.mat == 5) {
                vec3 deepCol = (uLightMode == 1) ? vec3(0.11) : vec3(0.14, 0.10, 0.07);
                col = deepCol * (0.45 + 0.55 * ao) * evalStudioEnv(N, uLightMode);
            } else {
                vec3 baseCol;
                float metallic;
                float rough;
                if (m.mat == 1) {
                    // Vertical grain-abrasion brush tracks along inner hopper walls + brushed gunmetal frame
                    float brush = fbm2(vec2(p.x * 10.0 + p.z * 10.0, p.y * 55.0));
                    float vScratch = vnoise2(vec2(p.x * 95.0, p.y * 8.0));
                    baseCol = mix(vec3(0.13, 0.15, 0.175), vec3(0.22, 0.245, 0.275), brush * 0.7 + vScratch * 0.3);
                    float innerDust = smoothstep(0.08, -0.02, abs(p.x) - hopperInnerHalfX(p.y)) * smoothstep(THROAT_Y - 0.14, THROAT_Y + 0.35, p.y);
                    // Subtle warm sandstone dust trail on the rear back-wall directly behind the open throat
                    float throatGlow = smoothstep(0.36, 0.0, abs(p.x)) * smoothstep(0.32, 0.0, abs(p.y - THROAT_Y));
                    baseCol = mix(baseCol, vec3(0.40, 0.34, 0.27), (innerDust * 0.30 + throatGlow * 0.14));
                    metallic = mix(0.78, 0.36, innerDust * 0.5);
                    rough = mix(0.32, 0.52, brush);
                    if (uLightMode == 1) baseCol = vec3(mix(0.19, 0.29, brush));
                } else {
                    // Machined satin brass cutaway trim with engraved millimeter scale ticks near throat!
                    float brush = vnoise2(p.xy * 65.0);
                    baseCol = mix(vec3(0.68, 0.51, 0.23), vec3(0.82, 0.64, 0.33), brush);
                    float tick = smoothstep(0.006, 0.001, abs(fract(p.y * 12.0) - 0.5) / 12.0) * step(p.y, THROAT_Y + 0.72) * step(THROAT_Y - 0.04, p.y);
                    baseCol = mix(baseCol, vec3(0.24, 0.18, 0.09), tick * 0.55);
                    metallic = 0.88;
                    rough = 0.25;
                    if (uLightMode == 1) baseCol = vec3(mix(0.58, 0.28, tick * 0.55));
                }

                vec3 F0 = mix(vec3(0.04), baseCol, metallic);
                vec3 Hk = normalize(keyDir + V);
                vec3 Hr = normalize(rimDir + V);
                float NdotK = max(dot(N, keyDir), 0.0);
                float NdotF = max(dot(N, fillDir), 0.0);
                float NdotR = max(dot(N, rimDir), 0.0);

                vec3 Fk = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(Hk, V), 0.0), 0.0, 1.0), 5.0);
                vec3 specK = ggxD(max(dot(N, Hk), 0.0), rough) * Fk * 0.36 * NdotK * shKey;
                vec3 specR = ggxD(max(dot(N, Hr), 0.0), rough + 0.06) * F0 * 0.26 * NdotR;

                vec3 diffCol = baseCol * (1.0 - metallic);
                vec3 envD = evalStudioEnv(N, uLightMode) * 0.42 * ao;
                vec3 Fenv = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(N, V), 0.0), 0.0, 1.0), 5.0);
                vec3 envS = evalStudioEnv(reflect(-V, N), uLightMode) * Fenv * (1.0 - rough * 0.62) * 0.72 * ao;

                col = diffCol * (
                    keyCol * NdotK * shKey / PI +
                    fillCol * NdotF / PI * 0.55 +
                    rimCol * NdotR / PI * 0.38 +
                    envD
                );
                col += keyCol * specK + rimCol * specR + envS;
            }
        }
    }

    col *= 1.02;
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
