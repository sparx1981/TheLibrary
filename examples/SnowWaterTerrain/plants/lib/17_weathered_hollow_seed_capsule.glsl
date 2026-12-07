#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Quadratic smin/smax, tetrahedral SDF normals, and box/capsule primitives adapted from Inigo Quilez.
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-17-weathered-hollow-seed-capsule
//
// Weathered Hollow Seed Capsule — Mesh-to-Distance-Field Baking & Thin-Wall Error Study
// =====================================================================================
// Procedural botanical seed capsule with 5-carpel fibrous longitudinal ribs, sun-bleached
// weathered woody husk exterior, papery pale interior cavity with gnarled dry columella,
// delicate scalloped partial septa, nestled mahogany seeds, and a split-shell cutaway
// revealing a tapered wall that intentionally dips below one voxel thickness near the upper
// dehiscent rim.
//
// Standard Uniforms (renders a complete hero frame with uResolution alone):
//   uResolution      - viewport dimensions in pixels
//   uTime            - elapsed seconds (hero sampled at t = 1.2)
//   uOpen            - 0.0 = natural split-shell cutaway; 1.0 = widened cutaway + slice diagnostic
//   uLightMode       - 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit SSS
//   uCamMode         - 0 = Hero 3/4 framing, 1 = ~2.5x Macro thin-wall & fibrous rim close-up,
//                      2 = Reverse 3/4 back husk & opposite split-lip view,
//                      3 = Oblique grazing close-up along the split capsule lip & cavity
//
// Study-Specific Uniforms (all safely default to 0 / 0.0):
//   uDiagMode        - 0 = PBR Hero; 1 = Sampled 3D voxel-grid SDF reconstruction;
//                      2 = Sign disagreement & missed thin-wall segments overlay;
//                      3 = World-space distance error heatmap & cutaway slice isolines;
//                      4 = Split comparison (left: analytic geometry, right: sampled field)
//   uGridRes         - virtual uniform 3D voxel grid resolution (0 defaults to 64; try 32, 64, 128)
//   uNaiveStep       - 0 = conservative stepping + 5-step bisection; 1 = naive unrefined stepping
//   uSubvoxelOffset  - fractional grid offset in [0, 1)^3 for subvoxel alignment sweeps
//   uCamYaw          - optional azimuth offset in radians (default 0.0) for reverse/orbit inspection

precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
uniform int uDiagMode;
uniform int uGridRes;
uniform int uNaiveStep;
uniform vec3 uSubvoxelOffset;
uniform float uCamYaw;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// Uniform 3D voxel grid world-space bounds for virtual mesh-to-SDF baking
const vec3 GRID_MIN = vec3(-1.35, -0.05, -1.35);
const vec3 GRID_MAX = vec3( 1.35,  2.65,  1.35);
const float GRID_SIZE = 2.70;

// --- Utility & Procedural Noise (Hoskins Hash without Sine) ---

float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3D(vec3 p) {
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

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * noise3D(p);
        p = p * 2.05 + vec3(17.3, 31.1, 11.7);
        a *= 0.5;
    }
    return v;
}

float fbm4(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3D(p);
        p = p * 2.07 + vec3(13.1, 29.7, 19.3);
        a *= 0.5;
    }
    return v;
}

// Quilez quadratic polynomial smooth min / max
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

vec2 rayBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + vec3(1e-7) * sign(rd + vec3(1e-8)));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tSmall = min(t0, t1);
    vec3 tBig = max(t0, t1);
    float tNear = max(max(tSmall.x, tSmall.y), tSmall.z);
    float tFar = min(min(tBig.x, tBig.y), tBig.z);
    return vec2(tNear, tFar);
}

// --- Capsule Local Frame & Botanical Profile ---

// Natural resting cant on studio bench while keeping woody basal pedicel grounded cleanly
vec3 toCapsuleLocal(vec3 p) {
    vec3 q = p - vec3(0.0, 0.015, 0.0);
    // Gentle 7.5-degree natural organic lean
    q.xy = rot2(0.125) * q.xy;
    q.zy = rot2(-0.05) * q.zy;
    // Slight botanical spine bow along vertical axis
    float h = sat(q.y / 2.25);
    q.x -= 0.052 * sin(h * PI) - 0.022 * h * h;
    q.z -= 0.028 * sin(h * PI * 1.15);
    return q;
}

// Outer urn-ovoid radius profile R(y) + analytical slope dR/dy in one cheap pass
// (eliminates extra finite-difference calls inside 8-corner voxel sampling)
float capsuleProfileRadiusEx(float y, out float dRdy) {
    float rawT = (y - 0.24) / 2.02;
    float t = sat(rawT);
    float invSpan = (rawT > 0.001 && rawT < 0.999) ? (1.0 / 2.02) : 0.0;

    float sPi = max(sin(t * PI), 1e-5);
    float cPi = cos(t * PI);

    float bell = pow(sPi, 0.66);
    float dBell = 0.66 * pow(sPi, -0.34) * (cPi * PI);

    float shoulder = 0.77 * bell;
    float dShoulder = 0.77 * dBell;

    float lowerFull = 0.145 * sPi * (1.0 - t);
    float dLower = 0.145 * (cPi * PI * (1.0 - t) - sPi);

    float dtCrown = t - 0.90;
    float eCrown = exp(-(dtCrown * dtCrown) * 52.0);
    float crownFlare = 0.072 * eCrown;
    float dCrown = crownFlare * (-104.0 * dtCrown);

    float sNeck = smoothstep(0.0, 0.14, t);
    float baseNeck = 0.14 * (1.0 - sNeck);
    float dNeck = (t > 0.0 && t < 0.14) ? (-0.14 * 6.0 * (t / 0.14) * (1.0 - t / 0.14) / 0.14) : 0.0;

    dRdy = (dShoulder + dLower + dCrown + dNeck) * invSpan;
    return max(0.02, shoulder + lowerFull + crownFlare + baseNeck);
}

float capsuleProfileRadius(float y) {
    float unusedSlope;
    return capsuleProfileRadiusEx(y, unusedSlope);
}

// Intentional botanical wall-thickness taper (world units, true unit-gradient thickness):
// Sturdy woody base (~0.118) -> mid-wall (~0.062) -> upper shell (~0.036, solidly >1.7dx at 128^3, <1dx at 64^3)
// -> wafer-thin papery apical rim lip (~0.014, explicitly <1dx even at 128^3)!
float capsuleWallThickness(vec3 q) {
    float h = sat((q.y - 0.34) / 1.88);
    float lowerT = mix(0.118, 0.062, smoothstep(0.0, 0.42, h));
    float midT = mix(lowerT, 0.036, smoothstep(0.38, 0.78, h));
    float upperT = mix(midT, 0.014, smoothstep(0.76, 0.98, h));
    float ang = atan(q.z, q.x);
    float lobe = 0.5 + 0.5 * cos(5.0 * ang + 0.18 * q.y);
    float ribThick = mix(0.90, 1.08, lobe);
    return clamp(upperT * ribThick, 0.013, 0.135);
}

// Smooth outer shell SDF with analytical slope gradient normalization (|grad d| ~ 1.0)
float capsuleOuterSmooth(vec3 q, out float outAng, out float outLobe) {
    float rCyl = length(q.xz);
    float ang = atan(q.z, q.x);
    outAng = ang;

    float t = sat((q.y - 0.24) / 2.02);
    float dRdy;
    float profR = capsuleProfileRadiusEx(q.y, dRdy);

    // 5 prominent carpel lobes with deep pinched longitudinal dehiscence suture furrows
    float phase5 = 5.0 * ang + 0.18 * q.y;
    float c5 = cos(phase5);
    float s5 = sin(phase5);
    float lobeShape = 0.5 + 0.5 * c5;
    float suturePinch = pow(max(1.0 - lobeShape, 1e-6), 2.2);
    float ribAmp = 0.088 * sin(t * PI) + 0.028 * smoothstep(0.65, 0.98, t);
    float radialLobe = ribAmp * (0.48 * c5 - 0.48 * suturePinch);
    outLobe = lobeShape;

    // Gentle organic asymmetry
    float organicWarp = 0.019 * sin(2.0 * ang + q.y * 1.85) * sin(t * PI);
    float targetR = profR + radialLobe + organicWarp;

    // Approximate tangential slope dR/dAng for exact Euclidean gradient scaling
    float dRdAng = ribAmp * (-2.4 * s5) + 0.038 * cos(2.0 * ang + q.y * 1.85) * sin(t * PI);
    float angSlope = dRdAng / max(rCyl, 0.22);
    float invGrad = clamp(inversesqrt(1.0 + dRdy * dRdy + angSlope * angSlope * 0.35), 0.62, 1.0);

    float dRad = (rCyl - targetR) * invGrad;
    // Scalloped 5-pointed apical dehiscent crown tips
    float dTop = q.y - 2.26 + 0.068 * (1.0 - lobeShape);
    float dBot = 0.24 - q.y;
    float dCaps = max(dTop, dBot);

    return smax(dRad, dCaps, 0.056);
}

// Outer shell with sculpted longitudinal fibrous vascular ribs & weathered dry woody flutes
float capsuleOuterSDF(vec3 q) {
    float ang, lobe;
    float dBase = capsuleOuterSmooth(q, ang, lobe);
    float t = sat((q.y - 0.24) / 2.02);
    float envelope = sin(t * PI);

    // Ridged longitudinal vascular ribs + secondary fibrous flutes
    float ridge1 = 1.0 - abs(sin(12.5 * ang + 0.35 * sin(q.y * 2.8 + ang * 2.0)));
    float ridge2 = cos(35.0 * ang - 0.42 * q.y);
    float fibers = 0.0135 * (ridge1 - 0.5) + 0.0045 * ridge2;
    // Subtle dried woody shrinkage ripples along height
    float dryRipple = 0.0040 * sin(q.y * 14.5 + 1.6 * cos(5.0 * ang));

    return dBase - (fibers + dryRipple) * envelope;
}

// Organic split-shell cutaway wedge SDF
// Positive = inside kept shell; Negative = inside removed cutaway opening.
// Rotated slightly toward front-right so Hero balances rich weathered exterior ribs (left/sides)
// with an inviting view into the hollow cavity, thin tapered rim, columella, and nestled seeds.
float capsuleCutWedgeSDF(vec3 q, float openAmt) {
    // At uOpen=0: natural ~64-deg dehiscent split; at uOpen=1: wide ~152-deg botanical half-section
    float halfAng = mix(0.56, 1.34, sat(openAmt));

    float h = sat((q.y - 0.36) / 1.88);
    // Gentle organic fibrous split wave along height (cleaner surgical line at uOpen=1)
    float edgeWave = mix(0.052, 0.012, sat(openAmt)) * sin(q.y * 4.6 + 0.5)
                   + mix(0.022, 0.004, sat(openAmt)) * sin(q.y * 10.8);
    // Teardrop dehiscence flare: narrower at bottom calyx, widening organically toward upper thin rim
    float localHalf = halfAng * (0.68 + 0.36 * smoothstep(0.0, 0.72, h)) + edgeWave;

    // Aim split opening toward front-right (offset slightly from camera so left exterior husk shines!)
    vec2 dirCut = normalize(vec2(0.52, 0.854));
    vec2 perpCut = vec2(-dirCut.y, dirCut.x);
    vec2 rel = vec2(dot(q.xz, dirCut), abs(dot(q.xz, perpCut)));

    float ca = cos(localHalf);
    float sa = sin(localHalf);
    vec2 nSide = vec2(-sa, ca);
    float dSide = dot(rel, nSide);

    // Organic U-shaped rounded bottom of the split tear (curves up gently toward the sides, no boxy shelf!)
    float yBotBase = mix(0.52, 0.34, sat(openAmt));
    float uCurve = 0.24 * rel.y * rel.y * mix(1.0, 0.35, sat(openAmt));
    float dBotKeep = (yBotBase + uCurve) - q.y;

    float dWedge = smax(dSide, dBotKeep, 0.045);
    float axisMargin = mix(-0.04, -0.02, sat(openAmt));
    dWedge = max(dWedge, axisMargin - rel.x);

    return dWedge;
}

// Grounded woody pedicel stem & closely-cupping dried calyx bracts
float capsuleBaseAndCalyxSDF(vec3 q) {
    float stem = sdCapsule(q, vec3(0.0, -0.04, 0.0), vec3(0.0, 0.34, 0.0), 0.11 + 0.058 * smoothstep(0.12, 0.34, q.y));
    float basePad = sdEllipsoid(q - vec3(0.0, 0.025, 0.0), vec3(0.175, 0.072, 0.165));
    // Fluted woody stem ribs
    float stemRib = 0.010 * cos(10.0 * atan(q.z, q.x)) * smoothstep(0.02, 0.32, q.y);
    float d = smin(stem - stemRib, basePad, 0.048);

    // 5 weathered woody calyx bracts cupping tightly along the lower capsule curve (tucked, organic, non-spiky)
    float ang = atan(q.z, q.x);
    float rCyl = length(q.xz);
    float sector = mod(ang + PI / 5.0, TAU / 5.0) - PI / 5.0;
    float tS = sat((q.y - 0.22) / 0.38);
    float sepalW = 0.26 * (1.0 - 0.68 * tS * tS);
    float sepalArc = abs(sector) * max(rCyl, 0.12) - sepalW * 0.52;
    // Hug the lower capsule belly closely and curl gently inward at tips instead of poking outward
    float hugR = capsuleProfileRadius(q.y) + 0.014 + 0.022 * sin(tS * PI);
    float sepalThick = mix(0.038, 0.020, tS);
    float dSepal = smax(abs(rCyl - hugR) - sepalThick, smax(sepalArc, max(0.22 - q.y, q.y - 0.58), 0.018), 0.015);
    d = smin(d, dSepal * 0.85, 0.038);
    return d;
}

// Interior botanical structure: gnarled dry central columella, gently waved papery septa, & nestled seeds
float capsuleInteriorSDF(vec3 q, out int interiorId) {
    interiorId = 0;

    // 1. Slender gnarled dry woody columella stalk rising from basal receptacle
    vec3 qc = q;
    qc.x -= 0.028 * sin(q.y * 4.0 + 0.4);
    qc.z -= 0.020 * cos(q.y * 3.3);
    float hCol = sat((q.y - 0.34) / 1.32);
    float rCol = mix(0.084, 0.028, hCol) + 0.006 * cos(5.0 * atan(qc.z, qc.x) + q.y * 2.2);
    float dCol = sdCapsule(qc, vec3(0.0, 0.34, 0.0), vec3(0.0, 1.62, 0.0), rCol);
    // Organic swollen placenta seed-attachment cushion & softly rounded stigma apex
    float dNode = sdEllipsoid(qc - vec3(0.0, 0.74, 0.0), vec3(0.095, 0.14, 0.095));
    float dTip = sdEllipsoid(qc - vec3(0.0, 1.63, 0.0), vec3(0.036, 0.055, 0.036));
    dCol = smin(dCol, dNode, 0.048);
    dCol = smin(dCol, dTip, 0.025);

    // 2. Delicate organically waved papery partial septa fused seamlessly into columella
    float dSepta = 1e5;
    for (int i = 0; i < 3; i++) {
        float sa = -2.65 + float(i) * 1.05;
        vec2 sdDir = vec2(cos(sa), sin(sa));
        vec2 sdPerp = vec2(-sdDir.y, sdDir.x);
        float along = dot(q.xz, sdDir);
        float warp = 0.040 * sin(along * 5.2 + q.y * 3.0 + float(i) * 1.7);
        float across = abs(dot(q.xz, sdPerp) - warp);
        float hS = sat((q.y - 0.42) / 1.02);
        // Softly scalloped parchment membrane radiating backward toward inner locule wall
        float maxReach = 0.28 * sin(hS * PI) * (1.12 - 0.42 * hS) + 0.016 * sin(q.y * 9.0 + float(i));
        // Sturdy representable root tapering gracefully to a thin papery rim (no floating fragments at 64^3)
        float sepThick = mix(0.022, 0.012, sat(along / 0.26));
        float dWing = smax(across - sepThick, smax(-0.02 - along, max(along - maxReach, max(0.44 - q.y, q.y - 1.44)), 0.016), 0.010);
        dSepta = min(dSepta, dWing);
    }
    float dStruct = smin(dCol, dSepta, 0.032);

    // 3. Three nestled dark mahogany-chestnut teardrop seeds resting in the lower hollow chamber
    vec3 s0 = q - vec3(-0.14, 0.62, 0.14);
    s0.xy = rot2(0.44) * s0.xy;
    float dSeed0 = sdEllipsoid(s0, vec3(0.084, 0.122, 0.070));

    vec3 s1 = q - vec3(0.16, 0.59, 0.11);
    s1.xy = rot2(-0.50) * s1.xy;
    s1.yz = rot2(0.26) * s1.yz;
    float dSeed1 = sdEllipsoid(s1, vec3(0.080, 0.115, 0.066));

    vec3 s2 = q - vec3(0.04, 0.57, 0.25);
    s2.yz = rot2(-0.52) * s2.yz;
    s2.xz = rot2(0.35) * s2.xz;
    float dSeed2 = sdEllipsoid(s2, vec3(0.076, 0.108, 0.064));

    float dSeeds = min(dSeed0, min(dSeed1, dSeed2));

    if (dSeeds < dStruct) {
        interiorId = 2; // nestled seed
        return dSeeds;
    }
    interiorId = 1; // columella / septa
    return dStruct;
}

// --- Exact Analytic Procedural Seed Capsule SDF ---
// Ground truth used both for Hero rendering and as the exact field sampled by the 3D voxel grid.
float capsuleAnalyticSDF(vec3 p, float openAmt) {
    vec3 q = toCapsuleLocal(p);

    // Coarse bounding sphere skip for fast empty-space & 8-corner voxel sampling
    float dBound = length(q - vec3(0.0, 1.15, 0.0)) - 1.32;
    if (dBound > 0.22) {
        return dBound;
    }

    float ang, lobe;
    float dOuterSmooth = capsuleOuterSmooth(q, ang, lobe);
    float dOuter = capsuleOuterSDF(q);
    float wallT = capsuleWallThickness(q);

    // Inner hollow chamber offset inward by tapered wallT
    float dInner = dOuterSmooth + wallT;
    dInner = max(dInner, 0.42 - q.y);
    // Natural apical dehiscence opening at the top crown
    float dApexPore = length(q.xz) - 0.18 - 0.08 * sat((q.y - 1.90) / 0.36);
    dInner = min(dInner, max(dApexPore, 1.96 - q.y));

    float dShell = smax(dOuter, -dInner, 0.005);

    // Split-shell cutaway wedge revealing hollow chamber & wall-thickness taper
    float dCut = capsuleCutWedgeSDF(q, openAmt);
    float dSplitShell = smax(dShell, -dCut, 0.006);

    // Grounded woody base & calyx bracts
    float dBase = capsuleBaseAndCalyxSDF(q);
    float dCapsule = smin(dSplitShell, dBase, 0.024);

    // Interior columella, septa & seeds
    int intId;
    float dInterior = capsuleInteriorSDF(q, intId);
    dCapsule = min(dCapsule, dInterior);

    return dCapsule;
}

// --- Virtual 3D Uniform Voxel Grid Sampler (Trilinear Baked Distance Field) ---
float getGridN() {
    return (uGridRes > 0) ? clamp(float(uGridRes), 16.0, 256.0) : 64.0;
}

float capsuleSampledSDF(vec3 p, float openAmt, float gridN, vec3 subOff) {
    float dx = GRID_SIZE / gridN;
    vec3 clampedP = clamp(p, GRID_MIN, GRID_MAX - vec3(dx * 0.001));
    float outsideDist = length(p - clampedP);

    vec3 g = (clampedP - GRID_MIN) / dx - subOff;
    vec3 i0 = floor(g);
    vec3 f = clamp(g - i0, 0.0, 1.0);
    vec3 baseP = GRID_MIN + (i0 + subOff) * dx;

    float d000 = capsuleAnalyticSDF(baseP + vec3(0.0, 0.0, 0.0) * dx, openAmt);
    float d100 = capsuleAnalyticSDF(baseP + vec3(1.0, 0.0, 0.0) * dx, openAmt);
    float d010 = capsuleAnalyticSDF(baseP + vec3(0.0, 1.0, 0.0) * dx, openAmt);
    float d110 = capsuleAnalyticSDF(baseP + vec3(1.0, 1.0, 0.0) * dx, openAmt);
    float d001 = capsuleAnalyticSDF(baseP + vec3(0.0, 0.0, 1.0) * dx, openAmt);
    float d101 = capsuleAnalyticSDF(baseP + vec3(1.0, 0.0, 1.0) * dx, openAmt);
    float d011 = capsuleAnalyticSDF(baseP + vec3(0.0, 1.0, 1.0) * dx, openAmt);
    float d111 = capsuleAnalyticSDF(baseP + vec3(1.0, 1.0, 1.0) * dx, openAmt);

    float dx00 = mix(d000, d100, f.x);
    float dx10 = mix(d010, d110, f.x);
    float dx01 = mix(d001, d101, f.x);
    float dx11 = mix(d011, d111, f.x);

    float dxy0 = mix(dx00, dx10, f.y);
    float dxy1 = mix(dx01, dx11, f.y);

    float dInterp = mix(dxy0, dxy1, f.z);
    return (outsideDist > 0.0) ? (outsideDist + max(dInterp, 0.0)) : dInterp;
}

// --- Raymarching (Analytic & Sampled, Conservative + Bisection vs Naive) ---

struct HitInfo {
    bool hit;
    float t;
    bool isBench;
};

HitInfo marchAnalytic(vec3 ro, vec3 rd, float openAmt) {
    HitInfo res;
    res.hit = false;
    res.t = 25.0;
    res.isBench = false;

    float tBench = (rd.y < -1e-5) ? (-ro.y / rd.y) : 1e5;
    if (tBench < 0.0 || tBench > 24.0) tBench = 1e5;

    vec2 box = rayBox(ro, rd, GRID_MIN, GRID_MAX);
    float tCap = 1e5;
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tEnd = min(box.y, tBench);
        float tPrev = t;
        const float hitEps = 0.0008;
        const float minStep = 0.00035; // < 0.5 * hitEps (prompt.md H.3)

        for (int i = 0; i < 115; i++) {
            vec3 p = ro + rd * t;
            float d = capsuleAnalyticSDF(p, openAmt);
            if (d < hitEps) {
                if (d < 0.0 && i > 0) {
                    float a = tPrev;
                    float b = t;
                    for (int k = 0; k < 5; k++) {
                        float m = 0.5 * (a + b);
                        if (capsuleAnalyticSDF(ro + rd * m, openAmt) < 0.0) b = m;
                        else a = m;
                    }
                    t = 0.5 * (a + b);
                }
                tCap = t;
                break;
            }
            tPrev = t;
            t += max(d * 0.52, minStep);
            if (t > tEnd) break;
        }
    }

    if (tCap < tBench && tCap < 24.0) {
        res.hit = true;
        res.t = tCap;
        res.isBench = false;
    } else if (tBench < 24.0) {
        res.hit = true;
        res.t = tBench;
        res.isBench = true;
    }
    return res;
}

HitInfo marchSampled(vec3 ro, vec3 rd, float openAmt, float gridN, vec3 subOff, bool naive) {
    HitInfo res;
    res.hit = false;
    res.t = 25.0;
    res.isBench = false;

    float tBench = (rd.y < -1e-5) ? (-ro.y / rd.y) : 1e5;
    if (tBench < 0.0 || tBench > 24.0) tBench = 1e5;

    float dx = GRID_SIZE / gridN;
    vec2 box = rayBox(ro, rd, GRID_MIN, GRID_MAX);
    float tCap = 1e5;
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tEnd = min(box.y, tBench);
        float tPrev = t;

        if (naive) {
            // Naive unrefined sphere tracing on sampled grid: raw step with ~1-voxel floor and no refinement/bisection.
            for (int i = 0; i < 64; i++) {
                float d = capsuleSampledSDF(ro + rd * t, openAmt, gridN, subOff);
                if (d < 0.0010) {
                    tCap = t;
                    break;
                }
                t += max(d * 1.15, 0.92 * dx);
                if (t > tEnd) break;
            }
        } else {
            // Conservative stepping + near-zero sub-voxel cap + single grazing local-min bracket + 5-step bisection
            const float hitEps = 0.0009;
            const float minStep = 0.00035; // < 0.5 * hitEps
            float tPrevPrev = t;
            float dPrev = 1e5;
            bool bracketUsed = false;
            for (int i = 0; i < 144; i++) {
                float d = capsuleSampledSDF(ro + rd * t, openAmt, gridN, subOff);
                if (d < hitEps) {
                    if (d < 0.0 && i > 0) {
                        float a = tPrev;
                        float b = t;
                        for (int k = 0; k < 5; k++) {
                            float m = 0.5 * (a + b);
                            if (capsuleSampledSDF(ro + rd * m, openAmt, gridN, subOff) < 0.0) b = m;
                            else a = m;
                        }
                        t = 0.5 * (a + b);
                    }
                    tCap = t;
                    break;
                }
                // Catch grazing-angle zero crossings over thin representable lips (bounded to 1 lean bracket per ray)
                if (!bracketUsed && i > 1 && dPrev < 0.20 * dx && d > dPrev) {
                    bracketUsed = true;
                    float lo = tPrevPrev;
                    float hi = t;
                    float tBest = tPrev;
                    float dBest = dPrev;
                    for (int k = 0; k < 3; k++) {
                        float m1 = lo + (hi - lo) * 0.35;
                        float m2 = lo + (hi - lo) * 0.65;
                        float dm1 = capsuleSampledSDF(ro + rd * m1, openAmt, gridN, subOff);
                        float dm2 = capsuleSampledSDF(ro + rd * m2, openAmt, gridN, subOff);
                        if (dm1 < dBest) { dBest = dm1; tBest = m1; }
                        if (dm2 < dBest) { dBest = dm2; tBest = m2; }
                        if (dm1 < dm2) hi = m2;
                        else lo = m1;
                    }
                    if (dBest < hitEps) {
                        if (dBest < 0.0) {
                            float a = tPrevPrev;
                            float b = tBest;
                            for (int k = 0; k < 5; k++) {
                                float m = 0.5 * (a + b);
                                if (capsuleSampledSDF(ro + rd * m, openAmt, gridN, subOff) < 0.0) b = m;
                                else a = m;
                            }
                            tBest = 0.5 * (a + b);
                        }
                        tCap = tBest;
                        break;
                    }
                }
                tPrevPrev = tPrev;
                tPrev = t;
                dPrev = d;
                float stepLen = d * 0.48;
                if (d < 1.0 * dx) {
                    stepLen = min(stepLen, 0.20 * dx);
                }
                t += max(stepLen, minStep);
                if (t > tEnd) break;
            }
        }
    }

    if (tCap < tBench && tCap < 24.0) {
        res.hit = true;
        res.t = tCap;
        res.isBench = false;
    } else if (tBench < 24.0) {
        res.hit = true;
        res.t = tBench;
        res.isBench = true;
    }
    return res;
}

// --- Unit-Sign Tetrahedral SDF Normals (Quilez / prompt.md H.2) ---

vec3 calcNormalAnalytic(vec3 p, float openAmt) {
    const float e = 0.00075;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * capsuleAnalyticSDF(p + k.xyy * e, openAmt) +
        k.yyx * capsuleAnalyticSDF(p + k.yyx * e, openAmt) +
        k.yxy * capsuleAnalyticSDF(p + k.yxy * e, openAmt) +
        k.xxx * capsuleAnalyticSDF(p + k.xxx * e, openAmt)
    );
}

// Cell-bridging tetrahedral gradient over the trilinear 3D voxel grid (e = 0.45*dx)
// Eliminates harsh C^0 trilinear voxel-face diamond faceting while faithfully reflecting grid resolution
vec3 calcNormalSampled(vec3 p, float openAmt, float gridN, vec3 subOff) {
    float e = max(0.0020, (GRID_SIZE / gridN) * 0.45);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * capsuleSampledSDF(p + k.xyy * e, openAmt, gridN, subOff) +
        k.yyx * capsuleSampledSDF(p + k.yyx * e, openAmt, gridN, subOff) +
        k.yxy * capsuleSampledSDF(p + k.yxy * e, openAmt, gridN, subOff) +
        k.xxx * capsuleSampledSDF(p + k.xxx * e, openAmt, gridN, subOff)
    );
}

// --- Soft Shadows & AO (prompt.md H.4: zero zebra banding) ---

float calcSoftShadow(vec3 ro, vec3 rd, float openAmt, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 40; i++) {
        vec3 p = ro + rd * t;
        float h = capsuleAnalyticSDF(p, openAmt);
        if (h < 0.0006) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.65, 0.015, 0.25);
        if (t > tMax) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 N, float openAmt) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.025 + 0.065 * float(i);
        float d = min(p.y + N.y * h, capsuleAnalyticSDF(p + N * h, openAmt));
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 1.85 * occ);
}

// --- Studio Environment & PBR Shading ---

vec3 studioEnv(vec3 rd) {
    float y = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
    // Warm-neutral museum botanical studio cyclorama
    vec3 lowCol = vec3(0.24, 0.225, 0.205);
    vec3 midCol = vec3(0.42, 0.415, 0.405);
    vec3 topCol = vec3(0.62, 0.64, 0.66);

    if (uLightMode == 1) {
        lowCol = vec3(0.24);
        midCol = vec3(0.42);
        topCol = vec3(0.64);
    } else if (uLightMode == 2) {
        lowCol = vec3(0.17, 0.165, 0.16);
        midCol = vec3(0.29, 0.295, 0.30);
        topCol = vec3(0.45, 0.47, 0.49);
    } else if (uLightMode == 3) {
        lowCol = vec3(0.20, 0.175, 0.15);
        midCol = vec3(0.36, 0.33, 0.29);
        topCol = vec3(0.56, 0.53, 0.49);
    }

    vec3 env = mix(lowCol, midCol, smoothstep(0.0, 0.48, y));
    env = mix(env, topCol, smoothstep(0.48, 1.0, y));

    vec3 boxDir = normalize(vec3(-0.35, 0.85, 0.38));
    float sb = pow(max(dot(rd, boxDir), 0.0), 14.0);
    vec3 sbCol = (uLightMode == 1) ? vec3(0.38) : vec3(0.42, 0.40, 0.36);
    env += sbCol * sb;

    if (uLightMode == 3) {
        vec3 backDir = normalize(vec3(0.15, 0.34, -0.92));
        float glow = pow(max(dot(rd, backDir), 0.0), 7.0);
        env += vec3(0.75, 0.56, 0.34) * glow;
    }

    return env;
}

float ggxD(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / (PI * denom * denom + 1e-5);
}

float schlickG(float ndv, float ndl, float rough) {
    float k = rough + 1.0;
    k = (k * k) * 0.125;
    float gv = ndv / (ndv * (1.0 - k) + k);
    float gl = ndl / (ndl * (1.0 - k) + k);
    return gv * gl;
}

vec3 evalLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, float f0, float shadow) {
    vec3 H = normalize(L + V);
    float ndl = max(dot(N, L), 0.0);
    float ndv = max(dot(N, V), 0.001);
    float ndh = max(dot(N, H), 0.0);
    float vdh = max(dot(V, H), 0.0);

    float D = ggxD(ndh, rough);
    float G = schlickG(ndv, ndl, rough);
    float F = f0 + (1.0 - f0) * pow(max(1.0 - vdh, 0.0), 5.0);

    vec3 spec = vec3(D * G * F / (4.0 * ndv * ndl + 0.001));
    vec3 diff = (1.0 - F) * albedo / PI;
    return (diff + spec) * lightCol * ndl * shadow;
}

// Narkowicz ACES Filmic Tone Mapping Curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// Scientific perceptually-ordered error heatmap (indigo -> teal -> emerald -> gold -> scarlet-white)
vec3 errorHeatmap(float t) {
    t = sat(t);
    vec3 c0 = vec3(0.08, 0.11, 0.24);
    vec3 c1 = vec3(0.07, 0.44, 0.58);
    vec3 c2 = vec3(0.24, 0.72, 0.46);
    vec3 c3 = vec3(0.96, 0.78, 0.18);
    vec3 c4 = vec3(0.96, 0.18, 0.16);
    vec3 c5 = vec3(1.00, 0.94, 0.86);

    vec3 col = mix(c0, c1, smoothstep(0.00, 0.22, t));
    col = mix(col, c2, smoothstep(0.22, 0.46, t));
    col = mix(col, c3, smoothstep(0.46, 0.72, t));
    col = mix(col, c4, smoothstep(0.72, 0.92, t));
    col = mix(col, c5, smoothstep(0.92, 1.00, t));
    return col;
}

// --- Material & Botanical Surface Shading ---

vec3 shadeSpecimenPBR(
    vec3 p, vec3 N, vec3 V, bool isBench, float openAmt,
    bool clayOverride, vec3 overrideAlbedo, float gridOverlayAmt, float dx
) {
    vec3 albedo = vec3(0.5);
    float rough = 0.72;
    float f0 = 0.032;
    float sssStrength = 0.0;
    float localWallT = 0.12;
    float velvetStrength = 0.0;

    if (isBench) {
        float grain = fbm3(vec3(p.xz * 3.2, 1.7));
        float fineG = noise3D(vec3(p.xz * 18.0, 4.1));
        float radial = exp(-dot(p.xz, p.xz) * 0.055);
        albedo = mix(vec3(0.32, 0.31, 0.295), vec3(0.50, 0.48, 0.455), radial);
        albedo *= (0.93 + 0.10 * grain + 0.04 * fineG);
        rough = 0.80;
        f0 = 0.025;
        if (uLightMode == 1 || clayOverride) {
            float g = dot(albedo, vec3(0.299, 0.587, 0.114));
            albedo = vec3(g);
        }
    } else {
        vec3 q = toCapsuleLocal(p);
        float ang, lobe;
        float dOuterSmooth = capsuleOuterSmooth(q, ang, lobe);
        float dOuter = capsuleOuterSDF(q);
        localWallT = capsuleWallThickness(q);
        float dInner = max(dOuterSmooth + localWallT, 0.42 - q.y);
        float dCut = capsuleCutWedgeSDF(q, openAmt);
        float dBase = capsuleBaseAndCalyxSDF(q);
        int intId;
        float dInterior = capsuleInteriorSDF(q, intId);

        // Smooth, unbiased botanical zone masks (eliminates bright inner-wall pixel bleed in dark outer grooves!)
        bool isInteriorStruct = (dInterior < 0.007);
        float baseMask = (1.0 - smoothstep(0.005, 0.014, dBase)) * (1.0 - smoothstep(0.54, 0.64, q.y));
        float cutRimMask = (1.0 - smoothstep(0.004, 0.013, abs(dCut))) * (1.0 - baseMask);
        float innerMask = smoothstep(-0.003, 0.003, abs(dOuter) - abs(dInner)) * (1.0 - baseMask) * (1.0 - cutRimMask);

        // High-frequency longitudinal woody vascular fibers, dry checks & fine parchment grain
        vec2 cAng = vec2(cos(ang), sin(ang));
        float fibers = fbm4(vec3(cAng * 18.0, q.y * 2.4));
        float fineFibers = fbm4(vec3(cAng * 58.0 + fibers * 1.9, q.y * 6.0));
        float ultraFibers = fbm3(vec3(cAng * 128.0 + fineFibers * 2.2, q.y * 12.5));
        // Sharp ridged longitudinal vascular fiber bundles + subtle dry transverse woody checks
        float vascA = pow(max(1.0 - abs(sin(36.0 * ang + fibers * 2.8 + q.y * 1.4)), 1e-6), 2.2);
        float vascB = pow(max(1.0 - abs(sin(86.0 * ang + fineFibers * 3.4 - q.y * 2.2)), 1e-6), 2.5);
        float microStrand = 0.56 * vascA + 0.44 * vascB;
        float microGrain = noise3D(vec3(cAng * 115.0, q.y * 30.0));
        float weatherNoise = fbm3(q * 3.6 + vec3(2.1, 0.0, 5.4));
        float weatherPatch = fbm4(q * 14.5 + vec3(5.7, 2.3, 1.4));
        float speckle = fbm3(q * 38.0 + vec3(7.3, 1.9, 4.1));
        float crackField = fbm3(vec3(cAng * 44.0 + fibers * 1.5, q.y * 3.5 + 3.3));
        float crackMask = smoothstep(0.72, 0.86, crackField);
        float dryCheck = smoothstep(0.76, 0.90, noise3D(vec3(cAng * 16.0, q.y * 44.0 + fibers * 2.0)));

        // Tactile normal perturbation with NaN-safe tangent frame guard on vertical split rims
        if (!clayOverride) {
            vec3 tAxis = normalize(vec3(-sin(ang), 0.0, cos(ang)));
            vec3 bRaw = cross(N, tAxis);
            vec3 bAxis = (dot(bRaw, bRaw) > 1e-6) ? normalize(bRaw) : vec3(0.0, 1.0, 0.0);
            float bumpAmt = mix(0.32, 0.085, innerMask);
            bumpAmt = mix(bumpAmt, 0.16, cutRimMask);
            float fdx = (fineFibers - 0.5) * 1.15 + (ultraFibers - 0.5) * 1.0 + (microStrand - 0.38) * 0.90 - crackMask * 0.72;
            float fdy = (fibers - 0.5) * 0.42 + (microGrain - 0.5) * 0.40 - dryCheck * 0.45;
            N = normalize(N + (tAxis * fdx + bAxis * fdy) * bumpAmt);
        }

        if (isInteriorStruct) {
            if (intId == 2) {
                // Nestled dark mahogany-chestnut teardrop seeds with rich satin sheen
                float seedVar = fbm3(q * 22.0);
                vec3 seedDark = vec3(0.16, 0.055, 0.028);
                vec3 seedWarm = vec3(0.36, 0.145, 0.058);
                albedo = mix(seedDark, seedWarm, smoothstep(0.25, 0.80, seedVar));
                float hilum = smoothstep(0.57, 0.62, q.y) * smoothstep(0.68, 0.62, q.y);
                albedo = mix(albedo, vec3(0.66, 0.54, 0.36), hilum * 0.28);
                rough = 0.32;
                f0 = 0.048;
                sssStrength = 0.06;
            } else {
                // Gnarled dry woody central columella & papery partial septa
                vec3 colDark = vec3(0.38, 0.28, 0.17);
                vec3 colPale = vec3(0.68, 0.58, 0.42);
                albedo = mix(colDark, colPale, smoothstep(0.22, 0.82, fibers * 0.7 + fineFibers * 0.3));
                albedo *= (0.85 + 0.24 * weatherNoise);
                rough = 0.82;
                f0 = 0.024;
                sssStrength = 0.38;
                velvetStrength = 0.20;
            }
        } else {
            // Compute exterior weathered woody husk, inner papery endocarp, cut rim & woody base,
            // then blend smoothly so transitions across the split lip and deep sutures are artifact-free!
            float hGrad = sat((q.y - 0.30) / 1.92);

            // 1. Exterior weathered woody husk (crisp fibrous grain, reduced blurry blotchiness)
            vec3 deepSuture = vec3(0.10, 0.064, 0.040);
            vec3 darkBark = vec3(0.21, 0.140, 0.088);
            vec3 weatheredWood = vec3(0.37, 0.275, 0.182);
            vec3 bleachedDrift = vec3(0.56, 0.49, 0.39);
            float sutureCrease = pow(max(1.0 - lobe, 1e-6), 3.8);
            float vascRib = 1.0 - abs(sin(12.5 * ang + 0.35 * sin(q.y * 2.8 + ang * 2.0)));
            vec3 extCol = mix(darkBark, weatheredWood, smoothstep(0.16, 0.82, weatherNoise * 0.42 + vascRib * 0.38 + fineFibers * 0.34));
            float bleachMask = smoothstep(0.48, 0.86, weatherPatch * 0.38 + ultraFibers * 0.34 + microStrand * 0.24 + lobe * 0.18 + hGrad * 0.16);
            extCol = mix(extCol, bleachedDrift, bleachMask * 0.68);
            extCol = mix(extCol, deepSuture, sutureCrease * 0.84);
            extCol *= (0.72 + 0.24 * fineFibers + 0.18 * ultraFibers + 0.26 * microStrand) * (0.90 + 0.18 * microGrain);
            extCol = mix(extCol, vec3(0.075, 0.048, 0.032), clamp(crackMask * 0.72 + dryCheck * 0.28, 0.0, 0.82));
            extCol *= mix(0.84, 1.08, smoothstep(0.30, 0.76, speckle));
            float extRough = mix(0.90, 0.68, lobe * 0.36 + microStrand * 0.44);

            // 2. Matte velvety cream-parchment hollow endocarp interior
            float hIn = sat((q.y - 0.42) / 1.78);
            vec3 deepCup = vec3(0.46, 0.37, 0.25);
            vec3 paleParch = vec3(0.75, 0.67, 0.52);
            vec3 inCol = mix(deepCup, paleParch, smoothstep(0.0, 0.68, hIn));
            float vein = 0.5 + 0.5 * cos(30.0 * ang + fibers * 2.2);
            inCol *= (0.87 + 0.14 * fineFibers + 0.08 * ultraFibers + 0.06 * vein + 0.05 * microStrand) * (0.92 + 0.14 * weatherNoise);
            float seamIn = pow(max(1.0 - lobe, 1e-6), 3.4);
            inCol *= (1.0 - 0.28 * seamIn);

            // 3. Exposed 3-layer cleaved fibrous wood cross-section along split capsule lip
            float wallPos = sat(-dOuter / max(localWallT, 0.005));
            vec3 outerEpiderm = vec3(0.18, 0.115, 0.068);
            vec3 woodyCore = vec3(0.60, 0.45, 0.26);
            vec3 innerLayer = vec3(0.80, 0.72, 0.56);
            vec3 rimCol = mix(outerEpiderm, woodyCore, smoothstep(0.06, 0.24, wallPos));
            rimCol = mix(rimCol, innerLayer, smoothstep(0.70, 0.96, wallPos));
            // Fine fibrous vascular bundle specks exposed on cleaved lip face
            float poreSpeck = 0.82 + 0.32 * ultraFibers + 0.16 * microStrand;
            rimCol *= poreSpeck;

            // 4. Weathered gnarled woody pedicel & tucked calyx bracts
            vec3 baseCol = mix(vec3(0.14, 0.095, 0.062), vec3(0.32, 0.23, 0.15), smoothstep(0.20, 0.68, fibers));
            baseCol = mix(baseCol, vec3(0.48, 0.41, 0.32), smoothstep(0.55, 0.88, fineFibers * 0.65 + weatherNoise * 0.45));

            // Smooth anatomical composition
            albedo = mix(extCol, inCol, innerMask);
            albedo = mix(albedo, rimCol, cutRimMask);
            albedo = mix(albedo, baseCol, baseMask);

            rough = mix(extRough, 0.92, innerMask);
            rough = mix(rough, 0.68, cutRimMask);
            rough = mix(rough, 0.86, baseMask);

            f0 = mix(0.024, 0.014, innerMask);
            f0 = mix(f0, 0.030, cutRimMask);

            sssStrength = mix(0.80, 0.92, innerMask);
            sssStrength = mix(sssStrength, 0.64, cutRimMask) * (1.0 - baseMask);
            velvetStrength = mix(0.12, 0.28, innerMask) * (1.0 - baseMask);
        }

        if (clayOverride) {
            albedo = overrideAlbedo;
            rough = 0.60;
            sssStrength = 0.0;
            velvetStrength = 0.0;
        }

        // Optional subtle 3D voxel lattice grid lines on sampled reconstructions
        if (gridOverlayAmt > 0.001) {
            vec3 gCoord = (p - GRID_MIN) / dx - uSubvoxelOffset;
            vec3 cellDist = abs(fract(gCoord + 0.5) - 0.5);
            float minEdge = min(min(cellDist.x, cellDist.y), cellDist.z);
            float line = 1.0 - smoothstep(0.0, 0.072, minEdge);
            vec3 gridTint = (uLightMode == 1) ? vec3(0.28) : vec3(0.16, 0.40, 0.52);
            albedo = mix(albedo, gridTint, line * gridOverlayAmt * 0.42);
        }

        if (uLightMode == 1) {
            albedo = isBench ? albedo : vec3(0.52);
            rough = 0.58;
            sssStrength = 0.0;
            velvetStrength = 0.0;
        }
    }

    // --- Studio Lighting Rig per uLightMode ---
    vec3 keyDir, fillDir, rimDir;
    vec3 keyCol, fillCol, rimCol;
    float envGain = 1.0;

    if (uLightMode == 1) {
        keyDir = normalize(vec3(-0.62, 0.72, 0.55));
        fillDir = normalize(vec3(0.75, 0.38, 0.48));
        rimDir = normalize(vec3(0.42, 0.62, -0.78));
        keyCol = vec3(2.45);
        fillCol = vec3(0.74);
        rimCol = vec3(0.95);
        envGain = 0.84;
    } else if (uLightMode == 2) {
        // Dramatic low-angle raking key light carving longitudinal woody ribs & thin rim
        keyDir = normalize(vec3(-0.92, 0.22, 0.32));
        fillDir = normalize(vec3(0.80, 0.40, 0.42));
        rimDir = normalize(vec3(0.54, 0.48, -0.69));
        keyCol = vec3(3.25, 2.94, 2.52);
        fillCol = vec3(0.48, 0.54, 0.64);
        rimCol = vec3(1.15, 1.05, 0.92);
        envGain = 0.72;
    } else if (uLightMode == 3) {
        // Strong warm backlight driving thin-wall translucency through the tapered shell
        keyDir = normalize(vec3(0.22, 0.40, -0.89));
        fillDir = normalize(vec3(-0.56, 0.52, 0.64));
        rimDir = normalize(vec3(-0.76, 0.44, -0.48));
        keyCol = vec3(3.80, 3.00, 2.05);
        fillCol = vec3(0.84, 0.90, 1.02);
        rimCol = vec3(1.75, 1.42, 0.98);
        envGain = 0.82;
    } else {
        keyDir = normalize(vec3(-0.44, 0.74, 0.50));
        fillDir = normalize(vec3(0.76, 0.38, 0.48));
        rimDir = normalize(vec3(0.46, 0.60, -0.76));
        keyCol = vec3(2.70, 2.54, 2.30);
        fillCol = vec3(0.72, 0.78, 0.88);
        rimCol = vec3(1.24, 1.15, 1.00);
        envGain = 0.88;
    }

    float shK = isBench ? 11.0 : 5.5;
    float shKey = calcSoftShadow(p + N * 0.014, keyDir, openAmt, 0.025, 7.5, shK);
    // Soft ambient studio light wrap prevents harsh floating light-spot blotches inside the concave cavity
    if (!isBench) shKey = mix(0.22, 1.0, shKey);
    float shRim = calcSoftShadow(p + N * 0.014, rimDir, openAmt, 0.025, 6.5, 8.0);
    float ao = calcAO(p, N, openAmt);

    vec3 Lo = vec3(0.0);
    Lo += evalLight(N, V, keyDir, keyCol, albedo, rough, f0, shKey);
    Lo += evalLight(N, V, fillDir, fillCol, albedo, rough, f0, 0.65 + 0.35 * ao);
    Lo += evalLight(N, V, rimDir, rimCol, albedo, rough, f0, shRim);

    vec3 R = reflect(-V, N);
    vec3 envDiff = studioEnv(N) * 0.62 + studioEnv(normalize(N + vec3(0.0, 0.7, 0.0))) * 0.38;
    vec3 envSpec = studioEnv(R);
    float fres = f0 + (1.0 - f0) * pow(max(1.0 - max(dot(N, V), 0.0), 0.0), 5.0);

    float specAtten = (1.0 - rough) * (1.0 - rough);
    Lo += albedo * envDiff * ao * envGain * 0.84;
    Lo += envSpec * fres * specAtten * mix(ao, 1.0, 0.35) * envGain * 0.45;

    // Subtle warm tabletop bounce onto underside of capsule (prevents crushed dark bases)
    if (!isBench) {
        float downMask = sat(-N.y * 0.5 + 0.5);
        float benchProx = exp(-p.y * 1.10);
        vec3 bounceTint = (uLightMode == 1) ? vec3(0.26) : vec3(0.32, 0.28, 0.23);
        Lo += albedo * bounceTint * downMask * (0.40 + 0.60 * benchProx) * mix(ao, 1.0, 0.25);
    }

    // Physically grounded Beer-Lambert thin-wall subsurface translucency
    if (!isBench && sssStrength > 0.001) {
        float trans = exp(-localWallT * 30.0);
        float backView = pow(sat(dot(V, -keyDir + N * 0.30)), 2.4);
        float wrap = sat((dot(N, keyDir) + 0.45) / 1.45);
        float rimTrans = pow(sat(dot(V, -rimDir + N * 0.25)), 2.2);
        vec3 sssTint = vec3(1.00, 0.62, 0.24);
        float modeBoost = (uLightMode == 3) ? 2.85 : 0.68;
        Lo += albedo * sssTint * keyCol * (backView * 0.76 + wrap * 0.16) * trans * sssStrength * modeBoost * 0.62;
        Lo += albedo * sssTint * rimCol * rimTrans * trans * sssStrength * 0.26;
    }

    // Velvety parchment sheen on inner cavity walls
    if (!isBench && velvetStrength > 0.001) {
        float grazing = pow(max(1.0 - max(dot(N, V), 0.0), 0.0), 2.5);
        vec3 velvetCol = vec3(0.42, 0.34, 0.23);
        Lo += velvetCol * grazing * velvetStrength * ao * 0.36;
    }

    if (isBench) {
        float benchFade = smoothstep(5.0, 17.5, length(p.xz));
        Lo = mix(Lo, studioEnv(-V), benchFade);
    }

    return Lo;
}

// --- Oblique Cutaway Diagnostic Slice Plane Evaluator ---
// Tilted ~38 degrees toward the viewer through the thin-wall zone so analytic vs sampled
// zero contours, isoline rings, distance error heatmap, and sign flips read clearly!
bool evalDiagnosticSlice(
    vec3 ro, vec3 rd, float tLimit, float openAmt, float gridN, vec3 subOff,
    int mode, out vec3 sliceCol, out float sliceAlpha
) {
    sliceCol = vec3(0.0);
    sliceAlpha = 0.0;

    // Tilted plane centered directly on the capsule's tilted centerline at mid-upper thin-wall height
    vec3 sliceCenter = vec3(-0.16, 1.44, 0.06);
    vec3 sliceN = normalize(vec3(0.08, 0.76, 0.64));

    float denom = dot(rd, sliceN);
    if (abs(denom) < 1e-4) return false;
    float tS = dot(sliceCenter - ro, sliceN) / denom;
    if (tS <= 0.01 || tS >= tLimit) return false;

    vec3 ps = ro + rd * tS;
    vec3 rel = ps - sliceCenter;
    float rDisc = length(rel);
    float maxR = (mode == 0) ? 0.88 : 0.96;
    if (rDisc > maxR) return false;

    float dA = capsuleAnalyticSDF(ps, openAmt);
    // Clip slice cleanly to a tight scientific halo around the capsule so it never juts into empty space
    if (dA > 0.24) return false;
    float dS = capsuleSampledSDF(ps, openAmt, gridN, subOff);
    float dx = GRID_SIZE / gridN;
    float absErr = abs(dS - dA);
    bool signMismatch = (dA * dS < 0.0);

    // Crisp anti-aliased contours for analytic (dA = 0) and sampled (dS = 0)
    float aa = max(0.0038, 0.0016 * tS);
    float cAnalytic = 1.0 - smoothstep(0.0, aa * 1.55, abs(dA));
    float cSampled = 1.0 - smoothstep(0.0, aa * 1.55, abs(dS));

    // Distance isoline rings spaced at max(dx, 0.045)
    float isoStep = max(dx, 0.045);
    float isoFrac = abs(fract(dS / isoStep + 0.5) - 0.5) * isoStep;
    float isoLine = 1.0 - smoothstep(0.0, aa * 1.2, isoFrac);

    float discMask = (1.0 - smoothstep(maxR - 0.035, maxR, rDisc)) * (1.0 - smoothstep(0.18, 0.24, dA));
    float ringRim = 1.0 - smoothstep(0.0, 0.012, abs(dA - 0.18));

    if (mode == 2) {
        // Sign disagreement slice: dark slate + deep amber/cyan sign flips + white/cyan zero contours
        vec3 base = mix(vec3(0.07, 0.09, 0.12), vec3(0.14, 0.17, 0.22), step(0.0, dA));
        base *= (1.0 - 0.28 * isoLine);
        if (signMismatch) {
            vec3 flipCol = (dA < 0.0) ? vec3(0.95, 0.28, 0.01) : vec3(0.02, 0.58, 0.85);
            base = mix(base, flipCol, 0.94);
        }
        base = mix(base, vec3(0.95, 0.96, 0.98), cAnalytic * 0.92);
        base = mix(base, vec3(0.06, 0.88, 0.88), cSampled * 0.84);
        base += vec3(0.45, 0.50, 0.58) * ringRim * 0.45;
        sliceCol = base;
        sliceAlpha = discMask * (signMismatch ? 0.92 : 0.72);
    } else if (mode == 3) {
        // World-space distance error heatmap normalized by fixed 0.032 world units (so 32->64->128 error drops visibly!)
        float errNorm = absErr / 0.032;
        vec3 hm = errorHeatmap(errNorm);
        hm *= (1.0 - 0.42 * isoLine);
        hm = mix(hm, vec3(1.00, 1.00, 1.00), cAnalytic * 0.94);
        hm = mix(hm, vec3(0.08, 0.92, 0.96), cSampled * 0.84);
        hm += vec3(0.55) * ringRim * 0.45;
        sliceCol = hm;
        sliceAlpha = discMask * 0.82;
    } else {
        // Embedded scientific diagnostic cross-section when uOpen == 1.0 in Hero mode
        float errNorm = absErr / 0.032;
        vec3 base = mix(vec3(0.10, 0.13, 0.18), errorHeatmap(errNorm), 0.72);
        base *= (1.0 - 0.34 * isoLine);
        if (signMismatch) {
            base = mix(base, vec3(0.88, 0.06, 0.14), 0.90);
        }
        base = mix(base, vec3(0.96, 0.95, 0.92), cAnalytic * 0.94);
        base = mix(base, vec3(0.10, 0.88, 0.94), cSampled * 0.84);
        base += vec3(0.72, 0.68, 0.62) * ringRim * 0.42;
        sliceCol = base;
        sliceAlpha = discMask * smoothstep(0.15, 0.85, openAmt) * 0.74;
    }

    return sliceAlpha > 0.001;
}

// --- Main Rendering ---

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;
    float openAmt = sat(uOpen);
    float gridN = getGridN();
    float dx = GRID_SIZE / gridN;
    vec3 subOff = uSubvoxelOffset;
    bool naiveStep = (uNaiveStep != 0);

    // Seamless 6.0s repeatable botanical inspection sway (centered so hero t=1.2 lands at exact 0.20 rad)
    float phase = fract(uTime / 6.0);
    float sway = (uDiagMode == 4) ? 0.0 : sin(TAU * (phase - 0.2)) * 0.24;
    vec3 target = vec3(0.02, 1.12, 0.0);
    float camDist = 5.45;
    float camElev = 1.66;
    float focal = 2.08;
    float baseAz = 0.20 + sway;

    if (uCamMode == 1) {
        // ~2.5x Macro framing the weathered fibrous exterior ribs, tapering thin split-shell wall & interior
        target = vec3(-0.08, 1.48, 0.30);
        camDist = 2.15;
        camElev = 1.64;
        focal = 2.15;
        baseAz = -0.08 + sway * 0.40;
    } else if (uCamMode == 2) {
        // Reverse 3/4 view inspecting back weathered husk & opposite split-lip / cavity edge
        target = vec3(-0.04, 1.12, 0.0);
        camDist = 5.45;
        camElev = 1.72;
        focal = 2.08;
        baseAz = 2.48 + sway;
    } else if (uCamMode == 3) {
        // Oblique grazing close-up sighting tangentially along the right split capsule lip & cavity wall
        target = vec3(0.24, 1.48, 0.22);
        camDist = 2.55;
        camElev = 1.78;
        focal = 2.15;
        baseAz = 1.42 + sway * 0.35;
    }
    baseAz += uCamYaw;

    vec3 ro = vec3(
        target.x + sin(baseAz) * camDist,
        camElev,
        target.z + cos(baseAz) * camDist
    );

    vec3 ww = normalize(target - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    vec3 col = studioEnv(rd);

    if (uDiagMode == 0) {
        // --- MODE 0: Photorealistic Botanical Hero (+ tilted thin-wall slice when uOpen > 0.5) ---
        HitInfo hA = marchAnalytic(ro, rd, openAmt);
        if (hA.hit) {
            vec3 p = ro + rd * hA.t;
            vec3 N = hA.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalAnalytic(p, openAmt);
            col = shadeSpecimenPBR(p, N, -rd, hA.isBench, openAmt, false, vec3(0.5), 0.0, dx);
        }
        if (openAmt > 0.5) {
            vec3 sCol;
            float sAlpha;
            float tLim = hA.hit ? hA.t : 24.0;
            if (evalDiagnosticSlice(ro, rd, tLim, openAmt, gridN, subOff, 0, sCol, sAlpha)) {
                col = mix(col, sCol, sAlpha);
            }
        }
    } else if (uDiagMode == 1) {
        // --- MODE 1: Sampled Trilinear 3D Voxel-Grid SDF Reconstruction ---
        HitInfo hS = marchSampled(ro, rd, openAmt, gridN, subOff, naiveStep);
        if (hS.hit) {
            vec3 p = ro + rd * hS.t;
            vec3 N = hS.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalSampled(p, openAmt, gridN, subOff);
            col = shadeSpecimenPBR(p, N, -rd, hS.isBench, openAmt, false, vec3(0.5), 0.85, dx);
        }
    } else if (uDiagMode == 2) {
        // --- MODE 2: Sign Disagreement & Missed Thin-Wall Segments Overlay ---
        HitInfo hA = marchAnalytic(ro, rd, openAmt);
        HitInfo hS = marchSampled(ro, rd, openAmt, gridN, subOff, naiveStep);

        bool aCap = hA.hit && !hA.isBench;
        bool sCap = hS.hit && !hS.isBench;

        if (aCap) {
            vec3 pA = ro + rd * hA.t;
            vec3 NA = calcNormalAnalytic(pA, openAmt);

            bool missedWall = (!sCap) || (hS.t - hA.t > max(1.15 * dx, 0.045));
            vec3 pIn = pA - NA * min(0.28 * dx, 0.012);
            float dAIn = capsuleAnalyticSDF(pIn, openAmt);
            float dSIn = capsuleSampledSDF(pIn, openAmt, gridN, subOff);
            bool signFlip = (dAIn * dSIn < 0.0);

            // Darker cool slate clay so saturated crimson & amber error overlays pop after ACES
            vec3 clay = shadeSpecimenPBR(pA, NA, -rd, false, openAmt, true, vec3(0.30, 0.33, 0.38), 0.38, dx);

            if (missedWall) {
                float hatch = 0.5 + 0.5 * sin((gl_FragCoord.x + gl_FragCoord.y) * 0.42);
                vec3 missCol = mix(vec3(0.46, 0.008, 0.025), vec3(0.84, 0.018, 0.048), hatch);
                col = mix(clay * 0.25, missCol, 0.92);
            } else if (signFlip) {
                vec3 flipCol = vec3(0.94, 0.28, 0.01);
                col = mix(clay * 0.32, flipCol, 0.86);
            } else {
                col = clay;
            }
        } else if (sCap) {
            vec3 pS = ro + rd * hS.t;
            vec3 NS = calcNormalSampled(pS, openAmt, gridN, subOff);
            col = shadeSpecimenPBR(pS, NS, -rd, false, openAmt, true, vec3(0.04, 0.58, 0.84), 0.5, dx);
        } else if (hA.hit && hA.isBench) {
            vec3 p = ro + rd * hA.t;
            col = shadeSpecimenPBR(p, vec3(0.0, 1.0, 0.0), -rd, true, openAmt, true, vec3(0.42), 0.0, dx);
        }

        vec3 sCol;
        float sAlpha;
        float tLim = aCap ? hA.t : (hA.hit ? hA.t : 24.0);
        if (evalDiagnosticSlice(ro, rd, tLim, openAmt, gridN, subOff, 2, sCol, sAlpha)) {
            col = mix(col, sCol, sAlpha);
        }
    } else if (uDiagMode == 3) {
        // --- MODE 3: World-Space Distance Error Heatmap & Slice Isolines ---
        HitInfo hA = marchAnalytic(ro, rd, openAmt);
        if (hA.hit) {
            vec3 p = ro + rd * hA.t;
            if (hA.isBench) {
                col = shadeSpecimenPBR(p, vec3(0.0, 1.0, 0.0), -rd, true, openAmt, true, vec3(0.36), 0.0, dx);
            } else {
                vec3 N = calcNormalAnalytic(p, openAmt);
                float dA = capsuleAnalyticSDF(p, openAmt);
                float dS = capsuleSampledSDF(p, openAmt, gridN, subOff);
                // Fixed world-space normalization (0.032 world units) so 32^3 -> 64^3 -> 128^3 error reduction is true!
                float errNorm = abs(dS - dA) / 0.032;
                vec3 hmCol = errorHeatmap(errNorm);
                float ndl = 0.45 + 0.55 * max(dot(N, normalize(vec3(-0.55, 0.72, 0.55))), 0.0);
                float ao = calcAO(p, N, openAmt);
                col = hmCol * (0.45 + 0.75 * ndl * ao);
                vec3 gCoord = (p - GRID_MIN) / dx - subOff;
                vec3 cellD = abs(fract(gCoord + 0.5) - 0.5);
                float gLine = 1.0 - smoothstep(0.0, 0.06, min(min(cellD.x, cellD.y), cellD.z));
                col = mix(col, vec3(0.06, 0.08, 0.12), gLine * 0.25);
            }
        }
        vec3 sCol;
        float sAlpha;
        float tLim = hA.hit ? hA.t : 24.0;
        if (evalDiagnosticSlice(ro, rd, tLim, openAmt, gridN, subOff, 3, sCol, sAlpha)) {
            col = mix(col, sCol, sAlpha);
        }
    } else {
        // --- MODE 4: Split-Screen Comparison (Left: Analytic Geometry | Right: Sampled Voxel Field) ---
        float splitX = 0.0;
        if (uv.x < splitX) {
            HitInfo hA = marchAnalytic(ro, rd, openAmt);
            if (hA.hit) {
                vec3 p = ro + rd * hA.t;
                vec3 N = hA.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalAnalytic(p, openAmt);
                col = shadeSpecimenPBR(p, N, -rd, hA.isBench, openAmt, false, vec3(0.5), 0.0, dx);
            }
        } else {
            HitInfo hS = marchSampled(ro, rd, openAmt, gridN, subOff, naiveStep);
            HitInfo hA = marchAnalytic(ro, rd, openAmt);
            if (hS.hit) {
                vec3 p = ro + rd * hS.t;
                vec3 N = hS.isBench ? vec3(0.0, 1.0, 0.0) : calcNormalSampled(p, openAmt, gridN, subOff);
                col = shadeSpecimenPBR(p, N, -rd, hS.isBench, openAmt, false, vec3(0.5), 0.65, dx);
            }
            if (hA.hit && !hA.isBench && (!hS.hit || hS.isBench || (hS.t - hA.t > max(1.15 * dx, 0.045)))) {
                col = mix(col, vec3(0.95, 0.16, 0.34), 0.45);
            }
        }
        float divDist = abs(uv.x - splitX) * uResolution.y;
        float divLine = 1.0 - smoothstep(0.6, 1.8, divDist);
        col = mix(col, vec3(0.92, 0.90, 0.86), divLine * 0.85);
    }

    // Subtle studio vignette
    float vig = 1.0 - 0.13 * dot(uv, uv);
    col *= vig;

    // ACES filmic tone mapping & sRGB gamma encoding
    col = acesToneMap(col * 1.08);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    // Enforce strict pure grayscale (R == G == B) in uLightMode == 1
    if (uLightMode == 1) {
        float luma = dot(col, vec3(0.299, 0.587, 0.114));
        col = vec3(luma);
    }

    fragColor = vec4(col, 1.0);
}
