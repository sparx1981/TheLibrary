#version 300 es
precision highp float;
precision highp int;

// =============================================================================
// Granular Study 11 — Binary Grain Segregation Drum
// =============================================================================
// Quasi-2D rotating horizontal tumbler cylinder half-filled with a bidisperse
// mixture of large warm terracotta ceramic spheres and small dark slate-cobalt
// fine grains. Counter-clockwise rotation drives a tilted dynamic avalanche
// surface (~33 deg repose) with kinetic sieving / percolation: small dense
// fines sink through the active shear layer into a segregated central core and
// radial petal arms, while coarse spheres migrate to the outer wall and cascade
// freely down the active surface layer.
// =============================================================================

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const float DRUM_R_IN = 0.96;
const float DRUM_R_OUT = 1.07;
const float DRUM_HALF_Z = 0.34;
const float DRUM_CY = 1.15;
const float BENCH_Y = 0.0;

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
        p = rot * p * 2.02 + vec2(13.7, 29.3);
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

float sdCappedCylinderZ(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// -----------------------------------------------------------------------------
// Drum Kinematics & Binary Segregation Concentration Field
// -----------------------------------------------------------------------------
// Seamless 3.0s loop: drum advances CCW by TAU / 6 per cycle (12 bolts repeat every TAU / 12)
float getDrumAngle() {
    float phase = fract(uTime / 3.0);
    return phase * (TAU / 6.0);
}

float getCutPlaneZ() {
    float openVal = clamp(uOpen, 0.0, 1.0);
    float ease = openVal * openVal * (3.0 - 2.0 * openVal);
    return DRUM_HALF_Z - 0.032 - ease * 0.14;
}

// Dynamic tilted free-surface height y_surf(x) in drum-local XY coordinates
float freeSurfaceY(float x) {
    float phase = fract(uTime / 3.0);
    float slope = -0.64 - 0.028 * sin(TAU * phase);
    float sCurve = 0.052 * sin(x * 2.7 + 0.22) - 0.030 * x * x * x;
    float ripple = 0.011 * sin(x * 11.5 - TAU * phase * 2.0) * (1.0 - smoothstep(0.58, 0.92, abs(x)));
    return -0.015 + slope * x + sCurve + ripple;
}

// Signed distance above free surface (negative = inside bed)
float bedSurfaceSigned(vec2 xy) {
    return (xy.y - freeSurfaceY(xy.x)) * 0.838;
}

// Thickness of the active rolling cascade layer along the top chord
float activeLayerThickness(vec2 xy) {
    float chordMask = smoothstep(0.94, 0.45, abs(xy.x));
    return 0.145 * (0.40 + 0.60 * chordMask);
}

// Probability [0..1] that a grain centered at drum-local `c` belongs to the fine slate fraction
float evalFineProb(vec3 c, float drumAng) {
    float r = length(c.xy);
    float dSurf = -bedSurfaceSigned(c.xy); // > 0 below free surface

    // Crescent/lens fine core located below mid-chord (slightly shifted down-left)
    vec2 coreCenter = vec2(-0.15, -0.26);
    vec2 q = rot2(0.57) * (c.xy - coreCenter);
    float coreDist = length(vec2(q.x * 1.02, q.y * 1.48));

    // Rotating 4-fold radial segregation petals radiating out of the core into the coarse shell
    vec2 xyRot = rot2(-drumAng) * c.xy;
    float pAng = atan(xyRot.y, xyRot.x);
    float petalWave = 0.5 + 0.5 * cos(pAng * 4.0 + r * 3.4);
    float petalArms = smoothstep(0.80, 0.34, r) * smoothstep(0.24, 0.46, r) * pow(petalWave, 2.1) * 0.72;

    // Gentle axial banding when uOpen slices deeper
    float axialMod = 0.055 * sin(c.z * 13.0 + 0.5);

    // Natural discrete mixing jitter at the core/coarse interface
    float nMix = (fbm2(xyRot * 5.2 + vec2(4.1, -2.3)) - 0.5) * 0.16;

    // Outer wall strongly excludes fines via kinetic sieving / Brazil-nut percolation
    float wallCoarse = smoothstep(0.68, 0.85, r);
    // Top of active avalanche layer is rich in rolling coarse beads
    float topCoarse = smoothstep(0.095, 0.025, dSurf);

    float coreMask = smoothstep(0.55 + axialMod + nMix, 0.33 + axialMod + nMix, coreDist);
    float fineP = clamp(coreMask + petalArms * (1.0 - wallCoarse * 0.92), 0.0, 1.0);
    fineP *= (1.0 - wallCoarse * 0.94);
    fineP *= (1.0 - topCoarse * 0.88);

    // Subtle secondary percolation band of fine grains sinking through the bottom of the active shear layer
    float chordMask = smoothstep(0.86, 0.38, abs(c.x));
    float percBand = smoothstep(0.05, 0.11, dSurf) * smoothstep(0.20, 0.12, dSurf) * chordMask;
    fineP = max(fineP, percBand * 0.62);

    return clamp(fineP, 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Intact Whole-Sphere 3D Packed Bead Evaluation (Cell-Center Containment)
// -----------------------------------------------------------------------------
// Evaluates whole, uncut 3D spheres in a clean unstretched coordinate frame.
// `layerMode`: 0 = fixed rotating bed (below shear boundary), 1 = active cascading top layer
struct GrainResult {
    float d;
    vec3 cellId;
    vec3 centerW;
    float isFine;
    float radius;
    float crevice;
};

GrainResult evalBeadZone(vec3 dp, float freq, float fillRad, bool wantFine, int layerMode, float drumAng, float cutZ) {
    GrainResult outG;
    outG.d = 1e5;
    outG.cellId = vec3(0.0);
    outG.centerW = dp;
    outG.isFine = wantFine ? 1.0 : 0.0;
    outG.radius = fillRad / freq;
    outG.crevice = 1.0;

    float phase = fract(uTime / 3.0);
    vec2 slopeDir = normalize(vec2(1.0, -0.64));
    // Periodic lattice shift in active layer: integer lattice cells per 3s cycle for seamless loop!
    float cellsPerCycle = wantFine ? 10.0 : 4.0;
    vec2 activeShift = slopeDir * (phase * cellsPerCycle / freq);

    // Transform query point into this layer's rigid unstretched lattice space
    vec3 q;
    if (layerMode == 0) {
        q = vec3(rot2(-drumAng) * dp.xy, dp.z);
    } else {
        // Align active layer lattice with the tilted avalanche chord
        vec2 tilted = rot2(0.569) * dp.xy;
        tilted.x -= phase * cellsPerCycle / freq;
        q = vec3(tilted, dp.z + 0.13);
    }

    vec3 sp = q * freq;
    vec3 ip = floor(sp);

    float d1 = 1e5;
    float d2 = 1e5;
    vec3 bestId = vec3(0.0);
    vec3 bestCW = dp;
    float bestR = fillRad / freq;

    float rWorldBase = fillRad / freq;

    // Two-sublattice BCC random close packing with tightened jitter to avoid sphere-sphere intersections
    float jitterAmp = wantFine ? 0.28 : 0.34;
    float jitterBase = 0.5 - 0.5 * jitterAmp;
    for (int sub = 0; sub < 2; sub++) {
        vec3 subOff = (sub == 0) ? vec3(0.0) : vec3(0.5, 0.5, 0.5);
        vec3 spSub = q * freq + subOff;
        vec3 ipSub = floor(spSub);
        vec3 seedOff = (wantFine ? vec3(31.7, 17.3, 9.1) : vec3(0.0)) + vec3(float(sub) * 73.1, float(sub) * 19.7, 0.0);

        for (int z = -1; z <= 1; z++) {
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    vec3 cid = ipSub + vec3(float(x), float(y), float(z));
                    vec3 rnd = hash33(cid + seedOff);
                    vec3 cLat = (cid - subOff + jitterBase + jitterAmp * rnd) / freq;
                    float rSphere = rWorldBase * (0.91 + 0.16 * rnd.x);

                    // Map cell center back to drum-local world coordinates
                    vec3 cDrum;
                    if (layerMode == 0) {
                        cDrum = vec3(rot2(drumAng) * cLat.xy, cLat.z);
                    } else {
                        vec2 unShift = vec2(cLat.x + phase * cellsPerCycle / freq, cLat.y);
                        cDrum = vec3(rot2(-0.569) * unShift, cLat.z - 0.13);
                    }

                    // Exact whole-sphere containment checks in drum-local space!
                    if (length(cDrum.xy) > DRUM_R_IN - rSphere * 0.88) continue;
                    if (cDrum.z > cutZ - rSphere * 0.85 || cDrum.z < -DRUM_HALF_Z + 0.048 + rSphere * 0.85) continue;

                    float dSurf = -bedSurfaceSigned(cDrum.xy);
                    float shearT = activeLayerThickness(cDrum.xy);
                    if (layerMode == 0) {
                        if (dSurf < shearT + rSphere * 0.20) continue;
                    } else {
                        if (dSurf < rSphere * 0.55 || dSurf > shearT + rSphere * 0.28) continue;
                    }

                    // Binary segregation species assignment per discrete sphere
                    float fProb = evalFineProb(cDrum, drumAng);
                    bool cellIsFine = (fProb > 0.48 + (rnd.z - 0.5) * 0.18);
                    if (cellIsFine != wantFine) continue;

                    float d = length(dp - cDrum) - rSphere;
                    if (d < d1) {
                        d2 = d1;
                        d1 = d;
                        bestId = cid + vec3(float(sub) * 197.0);
                        bestCW = cDrum;
                        bestR = rSphere;
                    } else if (d < d2) {
                        d2 = d;
                    }
                }
            }
        }
    }

    outG.d = d1;
    outG.cellId = bestId;
    outG.centerW = bestCW;
    outG.radius = bestR;
    outG.crevice = smoothstep(0.0, rWorldBase * 0.55, d2 - d1);
    return outG;
}

// -----------------------------------------------------------------------------
// Scene SDF
// -----------------------------------------------------------------------------
// Material IDs:
// 0 = bench
// 1 = brushed anodized drum housing / frame
// 2 = brass / machined accent bolts & hub rings
// 3 = rubberized drive rollers
// 4 = granular bed (coarse terracotta beads & fine slate beads)
// 5 = inner dark shadow backing behind grains

struct MapRes {
    float d;
    int mat;
    float aux;     // 0 = coarse bead, 1 = fine bead
    vec3 cellId;
    vec3 beadCenter;
    float crevice;
};

MapRes mapGranularBed(vec3 p) {
    MapRes res;
    res.d = 1e5;
    res.mat = 4;
    res.aux = 0.0;
    res.cellId = vec3(0.0);
    res.beadCenter = p;
    res.crevice = 1.0;

    vec3 dp = p - vec3(0.0, DRUM_CY, 0.0);
    float cutZ = getCutPlaneZ();

    // Conservative bounding shell for granular bed
    float dCylIn = length(dp.xy) - (DRUM_R_IN - 0.002);
    float dSurf = bedSurfaceSigned(dp.xy);
    float dFront = dp.z - cutZ;
    float dBack = -dp.z - (DRUM_HALF_Z - 0.045);
    float dBedBound = max(max(dCylIn, dSurf), max(dFront, dBack));

    if (dBedBound > 0.11) {
        res.d = dBedBound - 0.02;
        return res;
    }

    float drumAng = getDrumAngle();
    float dSurfDepth = -dSurf;
    float shearT = activeLayerThickness(dp.xy);

    // Solid dark-packed inner backing recessed well behind the front 2-3 bead layers so gaps between
    // whole front spheres reveal real deeper spheres rather than a flat wall
    float dBackCore = max(max(dCylIn + 0.045, dSurf + 0.085), max(dp.z - (cutZ - 0.145), dBack));

    // Evaluate intact coarse spheres (BCC freq = 10.6 -> radius ~0.042) and fine beads (freq = 25.0 -> radius ~0.0175)
    float bestD = 1e5;

    // 1. Fixed rotating bed layer
    if (dSurfDepth > shearT - 0.07) {
        GrainResult gc = evalBeadZone(dp, 10.6, 0.448, false, 0, drumAng, cutZ);
        if (gc.d < bestD) {
            bestD = gc.d;
            res.aux = 0.0;
            res.cellId = gc.cellId;
            res.beadCenter = gc.centerW;
            res.crevice = gc.crevice;
        }
        float fp = evalFineProb(dp, drumAng);
        if (fp > 0.15) {
            GrainResult gf = evalBeadZone(dp, 25.0, 0.422, true, 0, drumAng, cutZ);
            if (gf.d < bestD) {
                bestD = gf.d;
                res.aux = 1.0;
                res.cellId = gf.cellId;
                res.beadCenter = gf.centerW;
                res.crevice = gf.crevice;
            }
        }
    }

    // 2. Active cascading avalanche layer
    if (dSurfDepth < shearT + 0.08 && dSurfDepth > -0.06) {
        GrainResult gca = evalBeadZone(dp, 10.6, 0.448, false, 1, drumAng, cutZ);
        if (gca.d < bestD) {
            bestD = gca.d;
            res.aux = 0.0;
            res.cellId = gca.cellId + vec3(101.0);
            res.beadCenter = gca.centerW;
            res.crevice = gca.crevice;
        }
        float fp = evalFineProb(dp, drumAng);
        if (fp > 0.15) {
            GrainResult gfa = evalBeadZone(dp, 25.0, 0.422, true, 1, drumAng, cutZ);
            if (gfa.d < bestD) {
                bestD = gfa.d;
                res.aux = 1.0;
                res.cellId = gfa.cellId + vec3(101.0);
                res.beadCenter = gfa.centerW;
                res.crevice = gfa.crevice;
            }
        }
    }

    // 3. Discrete free-tumbling coarse beads hopping down the very top of the dynamic slope
    float phase = fract(uTime / 3.0);
    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float u = fract(fi * 0.149 + phase);
        float tx = mix(-0.74, 0.78, u);
        float ty = freeSurfaceY(tx) + 0.032 + 0.015 * abs(sin(u * PI * 6.0 + fi * 2.1));
        float tz = mix(-0.14, cutZ - 0.048, hash11(fi * 17.3 + 4.1));
        float rad = 0.039 + 0.006 * hash11(fi * 9.7);
        vec3 tc = vec3(tx, ty, tz);
        float dt = length(dp - tc) - rad;
        if (dt < bestD) {
            bestD = dt;
            res.aux = 0.0;
            res.cellId = vec3(fi * 13.1, 7.7, 3.3);
            res.beadCenter = tc;
            res.crevice = 1.0;
        }
    }

    if (dBackCore < bestD) {
        bestD = dBackCore;
        res.mat = 5;
        res.aux = evalFineProb(dp, drumAng);
    }

    res.d = bestD;
    return res;
}

MapRes mapHero(vec3 p) {
    MapRes best;
    best.d = 1e5;
    best.mat = 1;
    best.aux = 0.0;
    best.cellId = vec3(0.0);
    best.beadCenter = p;
    best.crevice = 1.0;

    vec3 dp = p - vec3(0.0, DRUM_CY, 0.0);
    float rXY = length(dp.xy);
    float drumAng = getDrumAngle();

    // 1. Hollow cylindrical drum shell (anodized dark slate aluminum)
    float dOuter = sdCappedCylinderZ(dp, DRUM_R_OUT, DRUM_HALF_Z) - 0.012;
    float dInner = length(dp.xy) - DRUM_R_IN;
    float dShell = max(dOuter, -dInner);
    float dBackPlate = sdCappedCylinderZ(dp - vec3(0.0, 0.0, -DRUM_HALF_Z + 0.022), DRUM_R_OUT - 0.008, 0.024);
    float dDrumBody = min(dShell, dBackPlate);

    // Front stepped retaining flange ring
    float dFlangeOuter = sdCappedCylinderZ(dp - vec3(0.0, 0.0, DRUM_HALF_Z - 0.012), DRUM_R_OUT + 0.028, 0.022) - 0.006;
    float dFlangeHole = length(dp.xy) - (DRUM_R_IN - 0.002);
    float dFlange = max(dFlangeOuter, -dFlangeHole);
    dDrumBody = min(dDrumBody, dFlange);

    float groove = smoothstep(0.04, 0.0, abs(dp.z)) * 0.006;
    dDrumBody += groove * smoothstep(DRUM_R_OUT - 0.03, DRUM_R_OUT, rXY);

    best.d = dDrumBody;
    best.mat = 1;

    // Central machined brass/steel drive hub boss & rotating cross-key on the inner back drum plate
    {
        float dHub = sdCappedCylinderZ(dp - vec3(0.0, 0.0, -DRUM_HALF_Z + 0.056), 0.14, 0.022) - 0.005;
        float dHubCap = sdCappedCylinderZ(dp - vec3(0.0, 0.0, -DRUM_HALF_Z + 0.076), 0.062, 0.012) - 0.003;
        if (dHub < best.d) {
            best.d = dHub;
            best.mat = 1;
        }
        if (dHubCap < best.d) {
            best.d = dHubCap;
            best.mat = 2;
        }
        // Subtle inner drum radial baffle ribs (3 low profile ribs rotating on back plate)
        vec2 rpB = rot2(-drumAng) * dp.xy;
        float rAng = atan(rpB.y, rpB.x);
        float sec3 = TAU / 3.0;
        float a3 = mod(rAng + sec3 * 0.5, sec3) - sec3 * 0.5;
        vec2 ribXY = vec2(rXY - 0.54, a3 * max(rXY, 0.15));
        float dRib = sdBox(vec3(ribXY.x, ribXY.y, dp.z - (-DRUM_HALF_Z + 0.048)), vec3(0.36, 0.012, 0.008)) - 0.002;
        if (dRib < best.d) {
            best.d = dRib;
            best.mat = 1;
        }
    }

    // 2. Rotating brass indexing bolts (12 around front flange) + brass pointer lug
    if (abs(rXY - (DRUM_R_IN + 0.068)) < 0.095 && abs(dp.z - (DRUM_HALF_Z + 0.014)) < 0.075) {
        vec2 bp = rot2(-drumAng) * dp.xy;
        float ang = atan(bp.y, bp.x);
        float sector = TAU / 12.0;
        float aMod = mod(ang + sector * 0.5, sector) - sector * 0.5;
        vec2 boltLocal = vec2(rXY - (DRUM_R_IN + 0.068), aMod * (DRUM_R_IN + 0.068));
        float dBolt = length(vec3(boltLocal, dp.z - (DRUM_HALF_Z + 0.016))) - 0.022;
        float dSocket = length(vec3(boltLocal, dp.z - (DRUM_HALF_Z + 0.036))) - 0.011;
        dBolt = max(dBolt, -dSocket);
        if (dBolt < best.d) {
            best.d = dBolt;
            best.mat = 2;
        }
    }

    {
        vec2 tp = rot2(-drumAng) * dp.xy;
        float dTick = sdBox(vec3(tp - vec2(0.0, DRUM_R_IN + 0.068), dp.z - (DRUM_HALF_Z + 0.018)), vec3(0.013, 0.038, 0.009)) - 0.002;
        if (dTick < best.d) {
            best.d = dTick;
            best.mat = 2;
        }
    }

    // 3. Twin drive rollers & laboratory cradle frame resting on bench
    {
        vec3 rp = vec3(abs(p.x) - 0.58, p.y - 0.21, p.z);
        float dRoller = sdCappedCylinderZ(rp, 0.145, DRUM_HALF_Z + 0.05) - 0.008;
        float rAng = atan(rp.y, rp.x) + drumAng * (DRUM_R_OUT / 0.145);
        dRoller += 0.0025 * sin(rAng * 24.0) * smoothstep(0.11, 0.145, length(rp.xy));
        if (dRoller < best.d) {
            best.d = dRoller;
            best.mat = 3;
        }

        float dAxle = sdCappedCylinderZ(rp, 0.042, DRUM_HALF_Z + 0.12) - 0.004;
        if (dAxle < best.d) {
            best.d = dAxle;
            best.mat = 2;
        }

        vec3 sp = vec3(abs(p.x) - 0.58, p.y - 0.13, abs(p.z) - (DRUM_HALF_Z + 0.095));
        float dBlock = sdBox(sp, vec3(0.115, 0.13, 0.032)) - 0.008;
        float dBase = sdBox(p - vec3(0.0, 0.036, 0.0), vec3(0.86, 0.036, DRUM_HALF_Z + 0.135)) - 0.008;
        float dCradle = smin(dBlock, dBase, 0.015);
        if (dCradle < best.d) {
            best.d = dCradle;
            best.mat = 1;
        }
    }

    // 4. Granular bed
    MapRes gRes = mapGranularBed(p);
    if (gRes.d < best.d) {
        best = gRes;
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
    for (int i = 0; i < 40; i++) {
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
    return clamp(1.0 - 2.30 * occ, 0.08, 1.0);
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
        bot = vec3(0.11, 0.12, 0.14);
        mid = vec3(0.22, 0.24, 0.28);
        top = vec3(0.42, 0.44, 0.50);
    } else if (mode == 3) {
        bot = vec3(0.12, 0.13, 0.15);
        mid = vec3(0.36, 0.38, 0.42);
        top = vec3(0.76, 0.72, 0.68);
    } else {
        bot = vec3(0.14, 0.145, 0.16);
        mid = vec3(0.32, 0.34, 0.38);
        top = vec3(0.62, 0.65, 0.70);
    }
    vec3 env = mix(bot, mid, smoothstep(0.25, 0.55, y));
    env = mix(env, top, smoothstep(0.52, 0.92, y));
    float softbox = smoothstep(0.68, 0.96, dot(dir, normalize(vec3(-0.25, 0.88, 0.38))));
    env += (mode == 1 ? vec3(0.45) : vec3(0.52, 0.50, 0.47)) * softbox;
    return env;
}

void getLights(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir = normalize(vec3(0.58, 0.72, 0.55));
        keyCol = vec3(2.55);
        fillDir = normalize(vec3(-0.68, 0.42, 0.48));
        fillCol = vec3(0.95);
        rimDir = normalize(vec3(-0.22, 0.55, -0.82));
        rimCol = vec3(0.90);
    } else if (mode == 2) {
        keyDir = normalize(vec3(0.92, 0.22, 0.28));
        keyCol = vec3(3.15, 2.75, 2.25);
        fillDir = normalize(vec3(-0.72, 0.35, 0.55));
        fillCol = vec3(0.58, 0.66, 0.80);
        rimDir = normalize(vec3(-0.40, 0.68, -0.62));
        rimCol = vec3(1.15, 1.22, 1.35);
    } else if (mode == 3) {
        keyDir = normalize(vec3(-0.28, 0.52, -0.80));
        keyCol = vec3(3.25, 2.95, 2.55);
        fillDir = normalize(vec3(0.48, 0.42, 0.76));
        fillCol = vec3(0.88, 0.92, 1.00);
        rimDir = normalize(vec3(0.65, 0.58, -0.48));
        rimCol = vec3(1.45, 1.35, 1.22);
    } else {
        keyDir = normalize(vec3(0.55, 0.74, 0.62));
        keyCol = vec3(2.75, 2.58, 2.38);
        fillDir = normalize(vec3(-0.72, 0.44, 0.52));
        fillCol = vec3(0.78, 0.86, 0.98);
        rimDir = normalize(vec3(-0.28, 0.64, -0.76));
        rimCol = vec3(1.15, 1.20, 1.30);
    }
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // 2.5x Macro: tight inspection of fine segregated slate core, coarse terracotta boundary & cascading layer
        ro = vec3(0.08, DRUM_CY - 0.14, 1.66);
        ta = vec3(-0.10, DRUM_CY - 0.17, DRUM_HALF_Z - 0.05);
        fov = 1.68;
    } else {
        // Hero 3/4 view with comfortable framing margin around the entire drum & roller cradle
        ro = vec3(0.68, 1.62, 3.74);
        ta = vec3(0.0, 1.08, 0.02);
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
        float stepScale = (length(p - vec3(0.0, DRUM_CY, 0.0)) < 1.25) ? 0.55 : 0.85;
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
        float shKey = calcSoftShadow(p + N * 0.012, keyDir, 5.5, 14.0);

        if (isBench) {
            float r = length(p.xz);
            float tex = fbm2(p.xz * 4.5) * 0.6 + fbm2(p.xz * 18.0) * 0.4;
            vec3 albedo = mix(vec3(0.14, 0.148, 0.16), vec3(0.20, 0.21, 0.225), tex);
            if (uLightMode == 1) albedo = vec3(mix(0.16, 0.22, tex));

            vec3 bN = normalize(vec3(
                (vnoise2(p.xz * 35.0 + vec2(0.1, 0.0)) - vnoise2(p.xz * 35.0 - vec2(0.1, 0.0))) * 0.04,
                1.0,
                (vnoise2(p.xz * 35.0 + vec2(0.0, 0.1)) - vnoise2(p.xz * 35.0 - vec2(0.0, 0.1))) * 0.04
            ));

            float diffK = max(dot(bN, keyDir), 0.0) * shKey;
            float diffF = max(dot(bN, fillDir), 0.0);
            float diffR = max(dot(bN, rimDir), 0.0);
            vec3 Hk = normalize(keyDir + V);
            float specK = ggxD(max(dot(bN, Hk), 0.0), 0.56) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.04) * 0.24 * shKey;
            vec3 envD = evalStudioEnv(bN, uLightMode) * 0.42 * ao;
            vec3 envS = evalStudioEnv(reflect(-V, bN), uLightMode) * fresnelSchlick(max(dot(bN, V), 0.0), 0.035) * 0.22 * ao;

            col = albedo * (keyCol * diffK / PI + fillCol * diffF / PI * 0.55 + rimCol * diffR / PI * 0.35 + envD);
            col += keyCol * specK + envS;

            float fade = smoothstep(3.6, 10.0, r);
            vec3 bg = evalStudioEnv(vec3(rd.x, max(rd.y, 0.03), rd.z), uLightMode) * 0.82;
            col = mix(col, bg, fade);
        } else {
            MapRes m = mapHero(p);
            vec3 dp = p - vec3(0.0, DRUM_CY, 0.0);

            if (m.mat == 4) {
                // Intact whole 3D binary beads: exact spherical normal + tactile micro-ceramic / basalt grain
                bool isFine = (m.aux > 0.5);
                vec3 hCell = hash33(m.cellId);
                vec3 sphN = normalize(dp - m.beadCenter + vec3(1e-6));
                vec3 locRel = (dp - m.beadCenter) * (isFine ? 220.0 : 120.0);
                float mTex = fbm2(locRel.xy + hCell.xy * 19.0) - 0.5;
                float mPore = vnoise2(locRel.xz * 2.4 + hCell.yz * 27.0) - 0.5;
                vec3 gN = normalize(sphN + vec3(mTex + mPore * 0.4, -mTex * 0.7, mPore * 0.6) * (isFine ? 0.16 : 0.11));

                vec3 albedo;
                float rough;
                float f0;
                if (isFine) {
                    // Segregated fine core: dark basalt-indigo / magnetite mineral beads with subtle specular variance
                    vec3 cDark = vec3(0.068, 0.088, 0.132);
                    vec3 cMid = vec3(0.145, 0.185, 0.255);
                    vec3 cSpeck = vec3(0.30, 0.34, 0.42);
                    albedo = mix(cDark, cMid, hCell.x);
                    if (hCell.y > 0.84) albedo = mix(albedo, cSpeck, 0.58);
                    albedo *= 0.90 + 0.20 * (mTex + 0.5);
                    rough = mix(0.24, 0.42, hCell.z);
                    f0 = 0.065;
                } else {
                    // Outer coarse ring & cascading top beads: kiln-fired terracotta / burnt-amber ceramic spheres
                    vec3 t1 = vec3(0.68, 0.27, 0.11);
                    vec3 t2 = vec3(0.84, 0.45, 0.19);
                    vec3 t3 = vec3(0.52, 0.19, 0.085);
                    vec3 tCream = vec3(0.86, 0.66, 0.44);
                    albedo = mix(t1, t2, hCell.x);
                    if (hCell.y < 0.20) albedo = mix(albedo, t3, 0.65);
                    else if (hCell.y > 0.88) albedo = mix(albedo, tCream, 0.48);
                    // Subtle kiln-speckle mineral mottling on ceramic glaze
                    albedo *= mix(0.88, 1.10, mTex + 0.5);
                    rough = mix(0.20, 0.36, hCell.z);
                    f0 = 0.052;
                }

                if (uLightMode == 1) {
                    albedo = isFine ? vec3(mix(0.15, 0.26, hCell.x)) : vec3(mix(0.56, 0.74, hCell.x));
                }

                float totalAO = ao * mix(0.55, 1.04, m.crevice);

                float diffK = orenNayar(gN, V, keyDir, rough + 0.20) * shKey;
                float diffF = orenNayar(gN, V, fillDir, rough + 0.20);
                float diffR = orenNayar(gN, V, rimDir, rough + 0.20);

                vec3 Hk = normalize(keyDir + V);
                vec3 Hr = normalize(rimDir + V);
                float specK = ggxD(max(dot(gN, Hk), 0.0), rough) * fresnelSchlick(max(dot(Hk, V), 0.0), f0) * 0.45 * shKey;
                float specR = ggxD(max(dot(gN, Hr), 0.0), rough + 0.08) * fresnelSchlick(max(dot(Hr, V), 0.0), f0) * 0.26;

                float wrapK = max(0.0, (dot(gN, keyDir) + 0.4) / 1.4);
                vec3 bounceCol = (uLightMode == 1) ? vec3(0.32) : (isFine ? vec3(0.14, 0.18, 0.28) : vec3(0.70, 0.30, 0.11));
                vec3 multiBounce = bounceCol * albedo * (0.20 * wrapK * (0.4 + 0.6 * shKey) + 0.12 * ao);

                vec3 envD = evalStudioEnv(gN, uLightMode) * 0.38 * totalAO;
                vec3 envS = evalStudioEnv(reflect(-V, gN), uLightMode) * fresnelSchlick(max(dot(gN, V), 0.0), f0) * 0.30 * totalAO;

                col = albedo * totalAO * (
                    keyCol * diffK / PI +
                    fillCol * diffF / PI * 0.58 +
                    rimCol * diffR / PI * 0.42 +
                    envD
                );
                col += multiBounce + keyCol * specK + rimCol * specR + envS;

                if (uLightMode == 3) {
                    float rimF = pow(1.0 - max(dot(gN, V), 0.0), 3.0);
                    col += (isFine ? vec3(0.45, 0.56, 0.74) : vec3(1.0, 0.66, 0.38)) * rimF * 0.38 * totalAO;
                }
            } else if (m.mat == 5) {
                // Deep inter-bead shadow cavity backing inside the granular pack
                vec3 deepCol = mix(vec3(0.14, 0.06, 0.03), vec3(0.04, 0.05, 0.075), m.aux);
                if (uLightMode == 1) deepCol = vec3(mix(0.12, 0.07, m.aux));
                col = deepCol * (0.45 + 0.55 * ao) * evalStudioEnv(N, uLightMode);
            } else {
                // Laboratory Tumbler Hardware
                vec3 baseCol;
                float metallic;
                float rough;

                if (m.mat == 1) {
                    // Precision concentric-turned anodized aluminum drum housing + inner wall dust trail!
                    float rDrum = length(dp.xy);
                    float lathe = 0.5 + 0.5 * sin(rDrum * 240.0) * 0.45 + 0.55 * vnoise2(vec2(atan(dp.y, dp.x) * 18.0, rDrum * 70.0 + dp.z * 40.0));
                    baseCol = mix(vec3(0.135, 0.15, 0.172), vec3(0.21, 0.23, 0.258), lathe);
                    metallic = 0.80;
                    rough = mix(0.28, 0.42, lathe);

                    // Faint warm terracotta abrasion dust veil on the inner drum cavity walls just above the avalanche slope!
                    if (rDrum < DRUM_R_IN + 0.012 && dp.z < DRUM_HALF_Z - 0.025) {
                        float dAboveSurf = bedSurfaceSigned(dp.xy);
                        float dustBand = smoothstep(0.42, 0.02, max(dAboveSurf, 0.0)) * smoothstep(0.25, 0.85, fbm2(dp.xy * 7.5 + vec2(getDrumAngle() * 2.0, 1.3)));
                        baseCol = mix(baseCol, vec3(0.40, 0.26, 0.17), dustBand * 0.30);
                        metallic *= (1.0 - dustBand * 0.45);
                        rough = mix(rough, 0.72, dustBand * 0.45);
                    }
                    if (uLightMode == 1) baseCol = vec3(mix(0.19, 0.28, lathe));
                } else if (m.mat == 2) {
                    baseCol = vec3(0.76, 0.58, 0.28);
                    metallic = 0.90;
                    rough = 0.24;
                    if (uLightMode == 1) baseCol = vec3(0.62);
                } else {
                    baseCol = vec3(0.08, 0.085, 0.095);
                    metallic = 0.04;
                    rough = 0.72;
                    if (uLightMode == 1) baseCol = vec3(0.12);
                }

                vec3 F0 = mix(vec3(0.04), baseCol, metallic);
                vec3 Hk = normalize(keyDir + V);
                vec3 Hr = normalize(rimDir + V);

                float NdotK = max(dot(N, keyDir), 0.0);
                float NdotF = max(dot(N, fillDir), 0.0);
                float NdotR = max(dot(N, rimDir), 0.0);

                vec3 Fk = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(Hk, V), 0.0), 0.0, 1.0), 5.0);
                vec3 specK = ggxD(max(dot(N, Hk), 0.0), rough) * Fk * 0.35 * NdotK * shKey;
                vec3 specR = ggxD(max(dot(N, Hr), 0.0), rough + 0.05) * F0 * 0.28 * NdotR;

                vec3 diffCol = baseCol * (1.0 - metallic);
                vec3 envD = evalStudioEnv(N, uLightMode) * 0.42 * ao;
                vec3 Fenv = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(N, V), 0.0), 0.0, 1.0), 5.0);
                vec3 envS = evalStudioEnv(reflect(-V, N), uLightMode) * Fenv * (1.0 - rough * 0.65) * 0.75 * ao;

                col = diffCol * (
                    keyCol * NdotK * shKey / PI +
                    fillCol * NdotF / PI * 0.55 +
                    rimCol * NdotR / PI * 0.38 +
                    envD
                );
                col += keyCol * specK + rimCol * specR + envS;

                // Subtle diagonal acrylic viewing-window specular glint across the empty upper drum cavity
                // (never obscures the granular beads; anchors the transparent front plate visually!)
                if (m.mat == 1 && length(dp.xy) < DRUM_R_IN - 0.02 && dp.z < -DRUM_HALF_Z + 0.10) {
                    float glintBand = smoothstep(0.28, 0.0, abs(dp.x * 0.72 - dp.y * 0.68 + 0.16));
                    float glintEdge = smoothstep(0.75, 0.94, length(dp.xy)) * 0.45;
                    vec3 glassTint = (uLightMode == 1) ? vec3(0.12) : vec3(0.13, 0.15, 0.18);
                    col += glassTint * (glintBand * 0.42 + glintEdge * 0.35);
                }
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
