#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-21-horsetail-whorled-joints
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic tonemapping curve adapted from Krzysztof Narkowicz (CC0 / MIT).
// SDF primitives (capsule, cylinder), smooth min/max, tetrahedral normals, and
// clearance-to-travel soft shadows adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// =============================================================================
// 21 · horsetail_whorled_joints — Equisetum (field horsetail) shoot architecture
// =============================================================================
// Botanical mechanisms modeled:
//   - Sharply fluted hollow internodes with 14 longitudinal silica-beaded ridges
//     (carinae) and U-shaped vallecular grooves.
//   - Dark-banded cylindrical nodal sheaths (ochrea) crowned by 14 pointed
//     black triangular scale teeth with papery ivory scarious margins.
//   - Tiered radial whorls of 11 slender 4-ribbed lateral branchlets emerging
//     beneath each node collar along smooth upward-arching curves (evaluated
//     across the nearest 3 angular sectors to eliminate sector-wall clipping),
//     each bearing miniature dark nodal ring swellings.
//   - Seamless 3.0 s elastic wind-wave ripple flexing the upper culm and whorls.
//   - uOpen = 1.0 telescopes the primary upper nodal joint at its intercalary
//     meristem and opens a longitudinal cutaway revealing the hollow central
//     pith cavity, transverse nodal diaphragm septum, and peripheral vallecular
//     air canals.
//
// Standard Uniforms:
//   uResolution : viewport dimensions in pixels
//   uTime       : elapsed seconds (3.0 s seamless wind cycle; Hero at t = 1.2)
//   uOpen       : 0.0 = intact shoot, 1.0 = telescoped joint & anatomical cutaway
//   uLightMode  : 0 = Hero, 1 = Neutral Clay (R==G==B), 2 = Grazing, 3 = Backlit
//   uCamMode    : 0 = Hero 3/4 framing, 1 = ~2.5x Macro nodal whorl close-up
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float LOOP_PERIOD  = 3.0;
const float N_RIBS       = 14.0;
const float SPLIT_Y      = 0.79;
const float OPEN_LIFT    = 0.115;

// Non-uniform acropetal node heights: short basal internode, longest mid-culm
// internode, progressively compressed upper nodes toward the apex bud.
float getNodeY(int idx, bool isPrimary) {
    if (isPrimary) {
        if (idx == 0) return 0.15;
        if (idx == 1) return 0.42;
        if (idx == 2) return 0.76;
        if (idx == 3) return 1.07;
        if (idx == 4) return 1.31;
        return 1.47;
    } else {
        if (idx == 0) return 0.13;
        if (idx == 1) return 0.36;
        if (idx == 2) return 0.64;
        return 0.85;
    }
}

// Material IDs
const float MAT_GROUND    = 0.0;
const float MAT_PEBBLE    = 1.0;
const float MAT_INTERNODE = 2.0;
const float MAT_SHEATH    = 3.0;
const float MAT_TOOTH     = 4.0;
const float MAT_BRANCH    = 5.0;
const float MAT_BR_NODE   = 6.0;
const float MAT_PITH      = 7.0;
const float MAT_MERISTEM  = 8.0;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins Hash without Sine)
// -----------------------------------------------------------------------------
float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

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

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 3; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Helpers & Tonemapping (Inigo Quilez & Krzysztof Narkowicz)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return max(a, b) + h * h * k * 0.25;
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Seamless 3.0 s Elastic Wind Spine
// -----------------------------------------------------------------------------
float getLoopAngle() {
    return fract(uTime / LOOP_PERIOD - 0.2) * TAU;
}

vec2 mainSpineXZ(float y, float windAng) {
    float h = clamp(y / 1.55, 0.0, 1.15);
    float flex = pow(max(h, 1e-6), 1.45);
    // Gentle botanical rest bow + elastic traveling wind wave
    float restX = -0.024 * h * h + 0.012 * sin(h * 2.4);
    float restZ =  0.018 * h * (1.0 - 0.35 * h);
    float wx = 0.072 * flex * sin(windAng - 2.15 * y)
             + 0.018 * flex * cos(2.0 * windAng - 3.4 * y + 0.4);
    float wz = 0.032 * flex * cos(windAng - 1.75 * y + 0.65);
    return vec2(restX + wx, restZ + wz);
}

vec2 compSpineXZ(float y, float windAng) {
    float h = clamp(y / 0.98, 0.0, 1.15);
    float flex = pow(max(h, 1e-6), 1.40);
    vec2 base = vec2(-0.33, -0.20);
    vec2 lean = vec2(-0.075 * h - 0.020 * h * h, 0.042 * h);
    float wx = 0.036 * flex * sin(windAng - 2.4 * y + 1.15);
    float wz = 0.020 * flex * cos(windAng - 2.0 * y + 1.80);
    return base + lean + vec2(wx, wz);
}

// -----------------------------------------------------------------------------
// Ground: Mossy Streamside Mud Hummock & Partially-Buried River Stones
// -----------------------------------------------------------------------------
float groundHeight(vec2 xz) {
    vec2 cMain = vec2(0.0, 0.0);
    vec2 cComp = vec2(-0.33, -0.20);
    float d2Main = dot(xz - cMain, xz - cMain);
    float d2Comp = dot(xz - cComp, xz - cComp);

    // Uneven mossy mud/silt hummock rising around the clump + gentle bank slope
    float bank = 0.032 * sin(xz.x * 0.90 + 0.25) * cos(xz.y * 0.75 - 0.15)
               - 0.022 * smoothstep(0.40, 2.3, length(xz));
    float hummock = 0.044 * exp(-dot(xz - vec2(-0.12, -0.07), xz - vec2(-0.12, -0.07)) * 3.8);
    // Localized root-crown mud mounds around each culm emergence
    float collar1 = 0.024 * exp(-d2Main * 34.0);
    float collar2 = 0.018 * exp(-d2Comp * 40.0);

    float ripple = 0.012 * (fbm2(xz * 2.6 + vec2(1.4, -0.8)) - 0.5);
    float clods  = 0.0045 * (noise2(xz * 18.0) - 0.5);
    float grit   = 0.0022 * (noise2(xz * 52.0) - 0.5);
    return bank + hummock + collar1 + collar2 + ripple + clods + grit;
}

float evalPebbles(vec3 p, out vec3 pebbleSeed, out float stoneProx) {
    float dMin = 1e5;
    pebbleSeed = vec3(0.0);
    stoneProx = 1e5;

    // 8 partially-buried angular/water-worn dark river cobbles & pebbles
    const int NUM_PEB = 8;
    vec4 pebs[8];
    pebs[0] = vec4( 0.15,  0.08, 0.064, 0.45);
    pebs[1] = vec4(-0.14,  0.13, 0.050, 1.25);
    pebs[2] = vec4( 0.25, -0.14, 0.074, 2.10);
    pebs[3] = vec4(-0.21, -0.03, 0.046, 0.85);
    pebs[4] = vec4( 0.04,  0.21, 0.042, 2.75);
    pebs[5] = vec4(-0.44,  0.02, 0.058, 1.70);
    pebs[6] = vec4(-0.13, -0.31, 0.054, 2.40);
    pebs[7] = vec4(-0.37, -0.34, 0.045, 0.95);

    for (int i = 0; i < NUM_PEB; i++) {
        vec4 pb = pebs[i];
        float gy = groundHeight(pb.xy);
        // Sunk noticeably into the wet mud bank (not sitting on top)
        float sink = (mod(float(i), 2.0) < 0.5) ? 0.06 : -0.04;
        vec3 c = vec3(pb.x, gy + pb.z * sink, pb.y);
        vec3 q = p - c;
        float ca = cos(pb.w), sa = sin(pb.w);
        q.xz = mat2(ca, -sa, sa, ca) * q.xz;

        // Asymmetric water-worn slate/basalt cobble shape
        float asym = 1.0 + 0.14 * sin(q.x * 26.0 + float(i) * 2.1) * cos(q.z * 22.0);
        vec3 sc = vec3(1.24 * asym, 0.48, 0.88);
        vec3 qs = q / sc;
        // Subtle bevelled cleavage facets + river wear
        float facet = 0.0038 * (noise3(q * 24.0 + float(i) * 5.7) - 0.5)
                    + 0.0018 * abs(q.x - q.z * 0.6);
        float d = (length(qs) - pb.z) * 0.48 + facet;
        stoneProx = min(stoneProx, max(length(p.xz - pb.xy) - pb.z * 1.15, 0.0));
        if (d < dMin) {
            dMin = d;
            pebbleSeed = vec3(float(i), pb.z, length(q));
        }
    }
    return dMin;
}

float sdGroundAndPebbles(vec3 p, out float matId, out vec3 pebbleInfo) {
    float dG = (p.y - groundHeight(p.xz)) * 0.86;
    matId = MAT_GROUND;
    pebbleInfo = vec3(0.0);

    // Bounding check for river-stone cluster
    if (length(p.xz + vec2(0.08, 0.05)) < 0.78 && p.y < 0.18 && p.y > -0.10) {
        float stoneProx;
        float dP = evalPebbles(p, pebbleInfo, stoneProx);
        // Subtle wet mud meniscus fillet where stones sink into silt
        float dBlend = smin(dG, dP, 0.0065);
        if (dP < dG + 0.001) {
            matId = MAT_PEBBLE;
            return dBlend;
        }
        return dBlend;
    }
    return dG;
}

// -----------------------------------------------------------------------------
// Curved Lateral Branchlet SDF (Smooth Parabola + 4 Ribs + Nodal Rings)
// -----------------------------------------------------------------------------
struct BranchHit {
    float d;
    float s;       // normalized parameter along branchlet [0, 1]
    float nodeMix; // 1.0 on miniature nodal sheath band
    float ribVal;  // [-1, 1] 4-rib cross-section relief
};

// Evaluates a single branchlet in its local meridian plane (u outward, v up, w lateral)
BranchHit evalSingleBranchlet(float u, float v, float w, float u0, float len,
                              float droop, float lift, float wCurve, float baseR) {
    BranchHit res;
    res.d = 1e5;
    res.s = 0.0;
    res.nodeMix = 0.0;
    res.ribVal = 0.0;

    float qx = u - u0;
    float qy = v;

    // Smooth parabolic arc in (x, y): x(s) = len * s, y(s) = len * (droop * s + lift * s^2)
    float s = clamp((0.68 * qx + 0.38 * max(qy, 0.0)) / max(len, 1e-4), 0.0, 1.0);
    for (int it = 0; it < 3; it++) {
        float px = len * s;
        float py = len * (droop * s + lift * s * s);
        float dx = len;
        float dy = len * (droop + 2.0 * lift * s);
        float ddy = 2.0 * len * lift;
        float f  = (px - qx) * dx + (py - qy) * dy;
        float fp = dx * dx + dy * dy + (py - qy) * ddy;
        s = clamp(s - f / max(fp, 1e-4), 0.0, 1.0);
    }

    vec2 cPos = vec2(u0 + len * s, len * (droop * s + lift * s * s));
    vec2 cTan = normalize(vec2(1.0, droop + 2.0 * lift * s));
    vec2 cNor = vec2(-cTan.y, cTan.x);

    vec2 deltaUV = vec2(u, v) - cPos;
    float dN = dot(deltaUV, cNor);
    float dT = dot(deltaUV, cTan);
    float dW = w - wCurve * s * (1.0 - 0.35 * s);

    // True 3D offset perpendicular to curve (plus endcap axial distance at s=0 or s=1)
    float radDist = length(vec2(dN, dW));
    float distToAxis = sqrt(radDist * radDist + dT * dT);

    // 4-ribbed Equisetum branchlet cross-section
    float phi = atan(dW, dN);
    float rib = cos(4.0 * phi);

    // Miniature jointed nodal rings along the branchlet (4 internodes per branchlet)
    float segPos = s * 4.2;
    float segFrac = fract(segPos);
    float inJoint = step(0.14, s) * step(s, 0.92);
    float nodeBand = exp(-pow((segFrac - 0.12) / 0.048, 2.0)) * inJoint;
    float nodeRing = exp(-pow((segFrac - 0.13) / 0.032, 2.0)) * inJoint;

    // Taper radius cleanly toward tip + delicate nodal collar flare
    float r = mix(baseR, baseR * 0.28, pow(max(s, 1e-6), 0.85));
    r += 0.0014 * nodeRing;
    r += 0.0010 * rib * (1.0 - 0.60 * nodeBand) * (1.0 - 0.45 * s);

    res.d = distToAxis - r;
    res.s = s;
    res.nodeMix = nodeBand;
    res.ribVal = rib;
    return res;
}

// -----------------------------------------------------------------------------
// Culm & Whorl Evaluation (Primary & Companion Shoots)
// -----------------------------------------------------------------------------
struct PlantInfo {
    float d;
    float matId;
    float ribVal;
    float toothEdge;   // 1.0 on delicate papery buff tooth margin
    float silicaBand;  // transverse silica micro-tubercle relief
    float sNode;       // normalized internode coordinate
    float nodeIdx;     // nearest node index for per-tier shading
    float branchS;     // normalized branchlet coordinate
    float cutWallMask; // cutaway cross-section mask
    float basalMud;    // wet mud / withered basal scale blend near soil exit
};

PlantInfo evalCulm(vec3 p, vec2 spineXZ, float windAng, float baseR, float topR,
                   float maxH, int numNodes, float nBranches, float brScale,
                   bool allowCutaway, bool isPrimary) {
    PlantInfo info;
    info.d = 1e5;
    info.matId = MAT_INTERNODE;
    info.ribVal = 0.0;
    info.toothEdge = 0.0;
    info.silicaBand = 0.0;
    info.sNode = 0.0;
    info.nodeIdx = 0.0;
    info.branchS = 0.0;
    info.cutWallMask = 0.0;
    info.basalMud = 0.0;

    // Local bent coordinate relative to spine
    vec3 q = vec3(p.x - spineXZ.x, p.y, p.z - spineXZ.y);
    float rXZ = length(q.xz);

    // Continuous conservative bounding volume skip for this shoot (zero AO discontinuity)
    float maxBranchReach = 0.52 * brScale + 0.02;
    float yTopBound = maxH + OPEN_LIFT * uOpen + 0.02;
    float firstWhorlY = getNodeY(1, isPrimary) - 0.10;
    float dStemHull = max(rXZ - (baseR + 0.018), max(-0.04 - q.y, q.y - yTopBound));
    float dWhorlHull = max(rXZ - maxBranchReach, max(firstWhorlY - q.y, q.y - (yTopBound - 0.02)));
    float dBound = min(dStemHull, dWhorlHull);
    if (dBound > 0.06) {
        info.d = dBound;
        return info;
    }

    // Telescoping joint offset at SPLIT_Y for primary shoot when uOpen > 0
    float lift = (allowCutaway) ? (OPEN_LIFT * uOpen) : 0.0;
    bool inOpenGap = allowCutaway && (uOpen > 0.005) && (q.y > SPLIT_Y) && (q.y <= SPLIT_Y + lift);
    float yCulm = (allowCutaway && uOpen > 0.005 && q.y > SPLIT_Y + lift) ? (q.y - lift) : q.y;

    // Tapered culm outer radius, subtle basal root-crown flare & pointed bud tip
    float hNorm = clamp(yCulm / maxH, 0.0, 1.0);
    float rCulm = mix(baseR, topR, pow(max(hNorm, 1e-6), 0.88));
    float tipFade = smoothstep(maxH - 0.14, maxH, yCulm);
    rCulm *= (1.0 - 0.88 * tipFade * tipFade);

    float gyBase = groundHeight(spineXZ);
    float yAboveSoil = q.y - gyBase;
    float basalFlare = 0.014 * exp(-max(yAboveSoil, 0.0) * 34.0);
    rCulm += basalFlare;

    float theta = atan(q.z, q.x);
    float sector = TAU / N_RIBS;

    // Find nearest non-uniform acropetal node index & signed distance dy
    int nearestIdx = 0;
    float bestAbsDy = 1e5;
    float yNode = getNodeY(0, isPrimary);
    for (int ni = 0; ni < 6; ni++) {
        if (ni >= numNodes) break;
        float yn = getNodeY(ni, isPrimary);
        float ad = abs(yCulm - yn);
        if (ad < bestAbsDy) {
            bestAbsDy = ad;
            nearestIdx = ni;
            yNode = yn;
        }
    }
    float dy = yCulm - yNode;

    // Local internode normalized position for sheath gradient shading
    float yPrev = (nearestIdx > 0) ? getNodeY(nearestIdx - 1, isPrimary) : 0.0;
    float localSpan = max(yNode - yPrev, 0.10);
    float sNodeLocal = clamp((yCulm - yPrev) / localSpan, 0.0, 1.0);

    // Subtle nodal constriction just below each sheath (stronger on mid nodes)
    float constrict = (0.0045 + 0.0018 * sin(float(nearestIdx) * 1.7))
                    * exp(-pow((dy + 0.014) / 0.015, 2.0));
    rCulm -= constrict;

    // 14 longitudinal silica-beaded ridges (carinae) and U-shaped vallecular grooves
    float ribCos = cos(N_RIBS * theta);
    float ribShape = pow(0.5 + 0.5 * ribCos, 1.45) * 2.0 - 1.0;
    float transSilica = sin(yCulm * 280.0) * 0.5 + 0.5;
    float ribDepth = 0.0042 * (1.0 - 0.75 * tipFade);
    float microTubercle = 0.00055 * transSilica * max(ribShape, 0.0) * (1.0 - tipFade);

    float rOuter = rCulm + ribDepth * ribShape + microTubercle;
    float dStemBody = rXZ - rOuter;
    if (inOpenGap) {
        // Leave gap clear around the exposed pale meristem socket
        dStemBody = max(dStemBody, min(q.y - SPLIT_Y, (SPLIT_Y + lift) - q.y) * 0.8 + 0.04);
    }
    // Cap top and bottom cleanly
    dStemBody = smax(dStemBody, yCulm - maxH, 0.008);
    dStemBody = smax(dStemBody, -0.05 - q.y, 0.01);

    // Meristem telescoping inner socket spanning the pulled joint
    float dMeristem = 1e5;
    if (allowCutaway && uOpen > 0.005 && q.y > SPLIT_Y - 0.025 && q.y < SPLIT_Y + lift + 0.025) {
        float rMer = baseR * 0.72;
        dMeristem = max(rXZ - rMer, max(SPLIT_Y - 0.02 - q.y, q.y - (SPLIT_Y + lift + 0.02)));
    }

    // Differentiated Nodal Sheath (Ochrea) + 14 Teeth per Node & Tooth Seed
    float dSheath = 1e5;
    float sheathToothEdge = 0.0;
    float sheathMat = MAT_SHEATH;
    float minNodeStart = getNodeY(0, isPrimary) - 0.04;
    if (yCulm > minNodeStart && yCulm < maxH - 0.02) {
        float toothIdx = mod(floor(theta / sector + 0.5) + N_RIBS * 2.0, N_RIBS);
        float tSeed = toothIdx * 19.3 + float(nearestIdx) * 37.1 + (isPrimary ? 0.0 : 113.0);
        float tVarLen = hash11(tSeed);
        float tVarWear = hash11(tSeed + 7.9);

        // Node-dependent sheath morphology:
        // Basal (0): taller, weathered darker collar, blunted worn teeth
        // Mid (1..2): crisp classic sheath with varied tooth heights
        // Upper (3+): tighter, shorter, greener collar hugging the culm
        float nodeTier = float(nearestIdx) / max(float(numNodes - 1), 1.0);
        float sheathBot = (nearestIdx == 0) ? -0.018 : mix(-0.012, -0.008, nodeTier);
        float collarTop = mix(0.046, 0.030, smoothstep(0.0, 0.85, nodeTier));
        float toothH    = mix(0.026, 0.044, smoothstep(0.0, 0.35, nodeTier))
                        * mix(1.0, 0.62, smoothstep(0.65, 1.0, nodeTier))
                        * (0.82 + 0.34 * tVarLen);

        float sTooth = fract(theta / sector + 0.5) - 0.5;
        float aTooth = abs(sTooth); // 0 at tooth tip, 0.5 at notch
        // Slightly weathered/blunted tip on basal & random older teeth
        float tipBlunt = (nearestIdx == 0) ? 0.10 : (0.04 * tVarWear);
        float toothProfile = pow(max(1.0 - 2.0 * aTooth, 0.0), 0.90);
        toothProfile = min(toothProfile, 1.0 - tipBlunt);
        float toothTop = collarTop + toothH * toothProfile;

        // Sheath flare tapers progressively tighter toward upper nodes
        float flareAmt = mix(0.0046, 0.0024, nodeTier);
        float sheathFlare = flareAmt * smoothstep(sheathBot, collarTop, dy)
                          - (flareAmt * 0.95) * smoothstep(collarTop + 0.004, collarTop + toothH, dy);
        float sheathRib = 0.0020 * ribCos * (1.0 - smoothstep(collarTop - 0.004, collarTop + toothH * 0.7, dy));
        float rSheathOut = rCulm + 0.0032 + sheathFlare + sheathRib;
        float rSheathIn  = rCulm - 0.0025;

        float dShRad = max(rXZ - rSheathOut, rSheathIn - rXZ);
        float dShBot = (sheathBot - dy);
        float dShTop = (dy - toothTop) / 3.5;

        dSheath = smax(dShRad, max(dShBot, dShTop), 0.0018);

        if (dy > collarTop - 0.004) {
            sheathMat = MAT_TOOTH;
            // Thinner, more naturalistic papery buff margin (muted on worn basal node 0)
            float edgeBand = smoothstep(0.27, 0.41, aTooth) * (1.0 - smoothstep(0.47, 0.50, aTooth))
                           * smoothstep(collarTop - 0.006, collarTop + 0.008, dy);
            float basalFade = (nearestIdx == 0) ? 0.28 : mix(0.95, 0.55, nodeTier);
            sheathToothEdge = edgeBand * basalFade * (0.72 + 0.28 * tVarWear);
        }
    }

    // Combine stem body, telescoping meristem, and sheath
    float dCulm = min(dStemBody, dSheath);
    float culmMat = (dSheath < dStemBody) ? sheathMat : MAT_INTERNODE;
    if (dMeristem < dCulm) {
        dCulm = dMeristem;
        culmMat = MAT_MERISTEM;
    }

    // Longitudinal Anatomical Cutaway & Hollow Internal Anatomy (uOpen > 0.0)
    // Spans across Node 2 (y=0.76), telescoped meristem (0.79..0.905), and lifted Node 3 (1.185)
    float cutMask = 0.0;
    if (allowCutaway && uOpen > 0.02 && q.y > 0.52 && q.y < 1.28) {
        float rPith = rCulm * 0.52;
        float dPithCav = rXZ - rPith;

        // Transverse nodal diaphragm septum at the node (y = yNode)
        float dSeptum = abs(dy) - (0.0065 + 0.0025 * smoothstep(0.0, rPith, rXZ));
        float dWithPith = smax(dCulm, -dPithCav, 0.0010);
        float dDiaphragm = max(rXZ - (rPith + 0.005), dSeptum);
        // Disable diaphragm inside the open meristem gap itself
        if (inOpenGap) dDiaphragm = 1e5;
        dCulm = min(dWithPith, dDiaphragm);

        // Ring of 14 peripheral vallecular air canals beneath the vallecular grooves
        float vAngle = (floor((theta - 0.5 * sector) / sector + 0.5) + 0.5) * sector;
        vec2 vCenter = vec2(cos(vAngle), sin(vAngle)) * (rCulm * 0.75);
        float dCanal = length(q.xz - vCenter) - (rCulm * 0.122);
        float canalActive = inOpenGap ? 0.0 : smoothstep(0.016, 0.040, abs(dy));
        dCanal = mix(1.0, dCanal, canalActive);
        dCulm = smax(dCulm, -dCanal, 0.0007);

        // Cutaway front wedge facing the camera
        float cutCenter = 1.32;
        float dAng = atan(sin(theta - cutCenter), cos(theta - cutCenter));
        float cutHalf = 0.98 * smoothstep(0.05, 0.85, uOpen);
        float dWedgeAng = (cutHalf - abs(dAng)) * max(rXZ, 0.016);
        float yCutTop = 1.12 + lift;
        float yCutBot = 0.56;
        float dCutBox = min(q.y - yCutBot, yCutTop - q.y);
        float dCut = min(dWedgeAng, dCutBox);

        float dBeforeCut = dCulm;
        dCulm = smax(dCulm, dCut, 0.0018);

        bool inCutWindow = (dCutBox > -0.002);
        if (inCutWindow && dDiaphragm < 0.0045 && rXZ < rPith + 0.004) {
            culmMat = MAT_PITH;
            cutMask = 3.0;
        } else if (inCutWindow && (rXZ < rPith + 0.0035 || dCanal < 0.0022)) {
            culmMat = MAT_PITH;
            cutMask = 2.0;
        } else if (inCutWindow && (abs(dWedgeAng) < 0.004 || dBeforeCut < dCulm - 0.0004)) {
            culmMat = MAT_PITH;
            cutMask = 1.0;
        }
    }

    // Differentiated Tiered Whorls of Lateral Branchlets
    // Node 0 (basal) is kept unbranched; Nodes 1..numNodes-1 progress from wide
    // sweeping lower-mid whorls to steep, shorter ascending apical shoots.
    float dBranches = 1e5;
    float brS = 0.0;
    float brNode = 0.0;
    float brRib = 0.0;

    if (q.y > firstWhorlY && q.y < maxH - 0.01 && rXZ > baseR * 0.55) {
        // Find nearest 2 whorl node indices above Node 0
        int n0 = 1;
        for (int ni = 1; ni < 5; ni++) {
            if (ni + 1 >= numNodes) break;
            float midY = 0.5 * (getNodeY(ni, isPrimary) + getNodeY(ni + 1, isPrimary));
            if (yCulm > midY) n0 = ni + 1;
        }
        int nStart = max(1, n0 - 1);
        int nEnd   = min(numNodes - 1, n0 + 1);

        for (int nIdx = 1; nIdx < 6; nIdx++) {
            if (nIdx < nStart || nIdx > nEnd) continue;
            float yN = getNodeY(nIdx, isPrimary);
            float yWorldNode = yN + ((allowCutaway && yN > SPLIT_Y) ? lift : 0.0);
            if (abs(q.y - yWorldNode) > 0.44 * brScale + 0.06) continue;

            // Tier-specific branchlet count, reach, & launch angle
            float tierFrac = float(nIdx - 1) / max(float(numNodes - 2), 1.0);
            float nTierBr = nBranches;
            float tierLen = 0.42 * brScale;
            float tierDroop = -0.04;
            float tierLift  = 0.24 * brScale;
            float tierRad   = 0.0080;

            if (isPrimary) {
                if (nIdx == 1) {
                    nTierBr = 10.0; tierLen = 0.46; tierDroop = -0.09; tierLift = 0.22; tierRad = 0.0086;
                } else if (nIdx == 2) {
                    nTierBr = 11.0; tierLen = 0.43; tierDroop = -0.02; tierLift = 0.24; tierRad = 0.0082;
                } else if (nIdx == 3) {
                    nTierBr = 10.0; tierLen = 0.33; tierDroop =  0.12; tierLift = 0.25; tierRad = 0.0074;
                } else if (nIdx == 4) {
                    nTierBr = 9.0;  tierLen = 0.21; tierDroop =  0.28; tierLift = 0.23; tierRad = 0.0066;
                } else {
                    nTierBr = 7.0;  tierLen = 0.105; tierDroop = 0.52; tierLift = 0.16; tierRad = 0.0056;
                }
            } else {
                // Companion shoot tiers
                if (nIdx == 1) {
                    nTierBr = 9.0; tierLen = 0.31; tierDroop = -0.03; tierLift = 0.18; tierRad = 0.0066;
                } else if (nIdx == 2) {
                    nTierBr = 9.0; tierLen = 0.25; tierDroop =  0.12; tierLift = 0.19; tierRad = 0.0060;
                } else {
                    nTierBr = 7.0; tierLen = 0.14; tierDroop =  0.34; tierLift = 0.16; tierRad = 0.0052;
                }
            }

            float brSector = TAU / nTierBr;
            float whorlOff = float(nIdx) * 0.53 * brSector + (isPrimary ? 0.18 : 0.72);
            float thRel = theta - whorlOff;
            float baseSec = floor(thRel / brSector + 0.5);

            // Nearest 3 angular sectors: k = -1, 0, +1
            for (int k = -1; k <= 1; k++) {
                float secRaw = baseSec + float(k);
                float secIdx = mod(secRaw + nTierBr * 4.0, nTierBr);
                float seed = secIdx * 13.7 + float(nIdx) * 41.3 + (isPrimary ? 0.0 : 97.0);
                float h1 = hash11(seed);
                float h2 = hash11(seed + 5.1);
                float h3 = hash11(seed + 9.7);

                // Occasional naturally sparse/short branchlet gap for organic asymmetry
                if (h3 > 0.93 && nIdx >= 3) continue;

                float brAngle = whorlOff + secRaw * brSector + (h1 - 0.5) * 0.12;

                // Clear front cutaway sector at open state
                if (allowCutaway && uOpen > 0.15 && nIdx >= 1 && nIdx <= 3) {
                    float dCutAng = abs(atan(sin(brAngle - 1.32), cos(brAngle - 1.32)));
                    if (dCutAng < 0.94 * smoothstep(0.15, 0.70, uOpen)) continue;
                }

                float ca = cos(brAngle), sa = sin(brAngle);
                float u =  ca * q.x + sa * q.z;
                float w = -sa * q.x + ca * q.z;
                float v = q.y - yWorldNode + 0.006;

                float sw = 0.058 * sin(windAng - 1.8 * yWorldNode - 1.2 * sin(brAngle) + h2 * 0.9);
                float droop = tierDroop + 0.11 * (h2 - 0.5) + sw * 0.7;
                float liftB = tierLift + 0.07 * (h3 - 0.5) + sw;
                float lenB  = tierLen * (0.78 + 0.36 * h1);
                float wCurv = 0.022 * (h3 - 0.5) + 0.012 * cos(windAng + brAngle);

                BranchHit bh = evalSingleBranchlet(
                    u, v, w, rCulm * 0.86, lenB, droop, liftB, wCurv, tierRad * (0.90 + 0.16 * h2)
                );

                if (bh.d < dBranches) {
                    dBranches = bh.d;
                    brS = bh.s;
                    brNode = bh.nodeMix;
                    brRib = bh.ribVal;
                }
            }
        }
    }

    // Smoothly fillet branchlet emergence collar into stem under the sheath
    float dCombined = smin(dCulm, dBranches, 0.0022);
    info.d = dCombined;
    info.silicaBand = transSilica;
    info.sNode = sNodeLocal;
    info.nodeIdx = float(nearestIdx);
    info.basalMud = (1.0 - smoothstep(0.0, 0.075, yAboveSoil));

    if (dBranches < dCulm - 0.0005) {
        info.matId = (brNode > 0.35) ? MAT_BR_NODE : MAT_BRANCH;
        info.ribVal = brRib;
        info.branchS = brS;
    } else {
        info.matId = culmMat;
        info.ribVal = ribShape;
        info.toothEdge = sheathToothEdge;
        info.cutWallMask = cutMask;
    }

    return info;
}

// -----------------------------------------------------------------------------
// Scene SDF Dispatch
// -----------------------------------------------------------------------------
float mapScene(vec3 p, float windAng, out float dg, out float dp, out PlantInfo pInfo) {
    float gMat;
    vec3 pebInfo;
    dg = sdGroundAndPebbles(p, gMat, pebInfo);

    // Primary Equisetum culm (6 graduated acropetal nodes)
    vec2 sp1 = mainSpineXZ(p.y, windAng);
    PlantInfo pi1 = evalCulm(p, sp1, windAng, 0.054, 0.035, 1.56, 6, 11.0, 1.0, true, true);

    // Shorter companion Equisetum shoot (4 graduated nodes, distinct rhythm)
    vec2 sp2 = compSpineXZ(p.y, windAng);
    PlantInfo pi2 = evalCulm(p, sp2, windAng, 0.040, 0.025, 0.98, 4, 9.0, 0.72, false, false);

    if (pi1.d <= pi2.d) {
        dp = pi1.d;
        pInfo = pi1;
    } else {
        dp = pi2.d;
        pInfo = pi2;
    }

    // Smooth basal soil-emergence fillet grounding culms into the wet mud collar
    float nearBase = step(p.y, 0.14);
    if (nearBase > 0.5 && gMat < 0.5) {
        return smin(dg, dp, 0.012);
    }
    return min(dg, dp);
}

float mapDist(vec3 p, float windAng) {
    float dg, dp;
    PlantInfo pInfo;
    return mapScene(p, windAng, dg, dp, pInfo);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float windAng, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * eps, windAng) +
        k.yyx * mapDist(p + k.yyx * eps, windAng) +
        k.yxy * mapDist(p + k.yxy * eps, windAng) +
        k.xxx * mapDist(p + k.xxx * eps, windAng)
    );
}

// -----------------------------------------------------------------------------
// Soft Shadows & Ambient Occlusion (Inigo Quilez clearance-to-travel)
// -----------------------------------------------------------------------------
float softShadow(vec3 p, vec3 N, vec3 rd, float windAng, float k) {
    vec3 ro = p + N * 0.010;
    float res = 1.0;
    float t = 0.018;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t, windAng);
        if (h < 0.0007) return 0.0;
        res = min(res, k * h / t);
        t += max(h * 0.70, 0.014);
        if (t > 4.2) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 N, float windAng) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.016 + 0.055 * float(i);
        float d = mapDist(p + N * h, windAng);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.3 * occ, 0.18, 1.0);
}

// -----------------------------------------------------------------------------
// Streamside Misty Environment & Lighting Setup
// -----------------------------------------------------------------------------
vec3 sampleEnv(vec3 dir, int lightMode) {
    float y = clamp(dir.y, -0.35, 1.0);
    if (lightMode == 1) {
        // Neutral studio gradient for clay/grayscale mode
        float t = smoothstep(-0.15, 0.75, y);
        return mix(vec3(0.28), vec3(0.56), t);
    }
    if (lightMode == 2) {
        // Crisp cool-slate misty dawn with warm grazing horizon band
        vec3 low  = vec3(0.24, 0.29, 0.30);
        vec3 hor  = vec3(0.46, 0.52, 0.50);
        vec3 high = vec3(0.20, 0.27, 0.33);
        vec3 col  = mix(low, hor, smoothstep(-0.20, 0.08, y));
        return mix(col, high, smoothstep(0.08, 0.80, y));
    }
    if (lightMode == 3) {
        // Warm amber-mist backlit morning atmosphere
        vec3 low  = vec3(0.26, 0.31, 0.28);
        vec3 hor  = vec3(0.68, 0.62, 0.46);
        vec3 high = vec3(0.28, 0.38, 0.42);
        vec3 col  = mix(low, hor, smoothstep(-0.20, 0.06, y));
        col = mix(col, high, smoothstep(0.06, 0.78, y));
        float sunGlow = pow(max(dot(normalize(dir), normalize(vec3(0.22, 0.24, -0.94))), 0.0), 6.0);
        return col + vec3(0.55, 0.40, 0.18) * sunGlow;
    }
    // Hero (lightMode == 0): Cool pale-celadon & slate streamside morning mist
    vec3 low  = vec3(0.32, 0.38, 0.37);
    vec3 hor  = vec3(0.62, 0.69, 0.67);
    vec3 high = vec3(0.42, 0.52, 0.56);
    vec3 col  = mix(low, hor, smoothstep(-0.22, 0.08, y));
    return mix(col, high, smoothstep(0.08, 0.85, y));
}

void getLighting(int lightMode,
                 out vec3 keyDir, out vec3 keyCol,
                 out vec3 fillDir, out vec3 fillCol,
                 out vec3 backDir, out vec3 backCol) {
    if (lightMode == 1) {
        keyDir  = normalize(vec3(-0.62, 0.72, 0.48));
        keyCol  = vec3(2.25);
        fillDir = normalize(vec3(0.75, 0.45, 0.35));
        fillCol = vec3(0.85);
        backDir = normalize(vec3(0.25, 0.38, -0.89));
        backCol = vec3(0.75);
    } else if (lightMode == 2) {
        // Dramatic low-angle raking key light highlighting silica ridges & teeth
        keyDir  = normalize(vec3(-0.94, 0.14, 0.31));
        keyCol  = vec3(3.45, 2.95, 2.25);
        fillDir = normalize(vec3(0.76, 0.48, 0.42));
        fillCol = vec3(0.32, 0.42, 0.52);
        backDir = normalize(vec3(0.32, 0.32, -0.89));
        backCol = vec3(0.75, 0.85, 0.78);
    } else if (lightMode == 3) {
        // Strong warm backlight driving botanical SSS through internode walls & teeth
        keyDir  = normalize(vec3(-0.55, 0.62, 0.55));
        keyCol  = vec3(1.15, 1.22, 1.24);
        fillDir = normalize(vec3(0.72, 0.42, 0.54));
        fillCol = vec3(0.58, 0.68, 0.74);
        backDir = normalize(vec3(0.22, 0.24, -0.94));
        backCol = vec3(3.85, 3.05, 1.92);
    } else {
        // Hero: Crisp cool misty streamside morning light
        keyDir  = normalize(vec3(-0.62, 0.72, 0.48));
        keyCol  = vec3(2.55, 2.48, 2.34);
        fillDir = normalize(vec3(0.75, 0.45, 0.38));
        fillCol = vec3(0.74, 0.86, 0.94);
        backDir = normalize(vec3(0.26, 0.38, -0.89));
        backCol = vec3(1.05, 1.15, 1.02);
    }
}

// -----------------------------------------------------------------------------
// GGX Microfacet PBR + Mineral Silica Specular + Botanical SSS
// -----------------------------------------------------------------------------
vec3 shadeSurface(vec3 p, vec3 V, float windAng, float dg, float dp, PlantInfo pInfo) {
    bool isGroundOrPebble = (dg <= dp + 0.0005);

    vec3 keyDir, keyCol, fillDir, fillCol, backDir, backCol;
    getLighting(uLightMode, keyDir, keyCol, fillDir, fillCol, backDir, backCol);

    vec3 N = calcNormal(p, windAng, isGroundOrPebble ? 0.0014 : 0.00055);
    vec3 Nf = faceforward(N, -V, N);

    vec3 albedo = vec3(0.52);
    float roughness = 0.50;
    float F0 = 0.04;
    vec3 sssTint = vec3(0.0);
    float sssGain = 0.0;
    float thickHint = 0.85;
    bool isGroundOnly = false;

    if (isGroundOrPebble) {
        float gMat;
        vec3 pebInfo;
        sdGroundAndPebbles(p, gMat, pebInfo);
        float stoneProx = 1e5;
        if (length(p.xz + vec2(0.08, 0.05)) < 0.78) {
            vec3 tmpPeb;
            evalPebbles(p, tmpPeb, stoneProx);
        }

        float dMainXZ = length(p.xz);
        float dCompXZ = length(p.xz - vec2(-0.33, -0.20));
        float culmRim = max(exp(-dMainXZ * dMainXZ * 95.0), exp(-dCompXZ * dCompXZ * 115.0));
        float stoneRim = exp(-stoneProx * stoneProx * 380.0);
        float wetRim = clamp(culmRim * 0.95 + stoneRim * 0.80, 0.0, 1.0);

        if (gMat > 0.5) {
            // Partially-buried dark water-worn basalt/slate river cobble
            float speck = noise3(p * 42.0 + pebInfo.x * 7.3);
            float vein  = smoothstep(0.60, 0.78, noise3(p * 14.0 + pebInfo.x * 3.7));
            vec3 stoneDark = vec3(0.048, 0.054, 0.058);
            vec3 stoneMid  = vec3(0.128, 0.132, 0.125);
            albedo = mix(stoneDark, stoneMid, speck * 0.72 + vein * 0.28);
            // Wet-mud meniscus darkening where stone sinks into the streamside silt
            float sinkZone = smoothstep(0.032, 0.0, p.y - groundHeight(p.xz));
            albedo = mix(albedo, vec3(0.038, 0.036, 0.032), sinkZone * 0.68);
            roughness = mix(0.46, 0.18, sinkZone);
            F0 = mix(0.040, 0.062, sinkZone);
        } else {
            isGroundOnly = true;
            // Mossy streamside mud hummock & wet river silt
            float siltFbm = fbm2(p.xz * 7.5);
            float clod    = noise2(p.xz * 22.0);
            float grit    = noise2(p.xz * 58.0);
            float hummockMask = smoothstep(0.90, 0.14, length(p.xz + vec2(0.10, 0.06)));
            float mossNoise = fbm2(p.xz * 4.4 + vec2(3.1, -2.4));
            float moss = smoothstep(0.46, 0.72, mossNoise + 0.18 * hummockMask) * hummockMask;

            vec3 mudDark = vec3(0.042, 0.040, 0.035);
            vec3 siltMid = vec3(0.132, 0.122, 0.104);
            vec3 mossDeep = vec3(0.052, 0.118, 0.038);
            vec3 mossTip  = vec3(0.095, 0.175, 0.055);
            vec3 mossCol  = mix(mossDeep, mossTip, clod);

            albedo = mix(mudDark, siltMid, siltFbm * 0.58 + grit * 0.42);
            albedo = mix(albedo, mossCol, moss * 0.68 * (1.0 - wetRim * 0.55));
            // Wet-rim mud darkening around culm crowns & buried stones
            albedo = mix(albedo, vec3(0.036, 0.034, 0.029), wetRim * 0.72);
            roughness = mix(0.56, 0.20, clamp(wetRim * 0.85 + (1.0 - siltFbm) * 0.35, 0.0, 1.0));
            roughness = mix(roughness, 0.74, moss * 0.65);
            F0 = mix(0.038, 0.060, wetRim);
        }
    } else {
        float micro = noise3(p * 55.0);
        float ribMask = smoothstep(-0.25, 0.65, pInfo.ribVal);

        if (pInfo.matId == MAT_INTERNODE) {
            // Vibrant jade-viridian grooves & chartreuse-olive silica-beaded ridges
            vec3 grooveCol = vec3(0.068, 0.225, 0.055);
            vec3 ridgeCol  = vec3(0.185, 0.405, 0.095);
            vec3 silicaCol = vec3(0.320, 0.495, 0.185);
            albedo = mix(grooveCol, ridgeCol, ribMask);
            albedo = mix(albedo, silicaCol, pInfo.silicaBand * ribMask * 0.36);
            albedo *= (0.92 + 0.16 * micro);

            // Withered dark-brown basal sheath / mud-stained root crown at soil exit
            vec3 basalWither = vec3(0.062, 0.048, 0.032);
            albedo = mix(albedo, basalWither, pInfo.basalMud * 0.88);

            // Distinct crisp mineral-silica specular highlights on the fluted ridges
            roughness = mix(0.50, 0.22, ribMask);
            roughness = mix(roughness, 0.36, pInfo.basalMud);
            F0 = mix(0.030, 0.056, ribMask);
            sssTint = vec3(0.45, 0.82, 0.16);
            sssGain = mix(0.62, 0.38, ribMask) * (1.0 - pInfo.basalMud * 0.85);
            thickHint = 0.42;
        } else if (pInfo.matId == MAT_SHEATH) {
            // Differentiated nodal sheath: weathered dark umber at base, fresher olive-sepia higher up
            float isBasal = 1.0 - smoothstep(0.0, 1.2, pInfo.nodeIdx);
            float isUpper = smoothstep(2.0, 4.5, pInfo.nodeIdx);
            vec3 sheathOlive = mix(vec3(0.105, 0.145, 0.058), vec3(0.135, 0.205, 0.072), isUpper);
            vec3 sheathSepia = mix(vec3(0.046, 0.036, 0.028), vec3(0.036, 0.030, 0.024), isBasal);
            albedo = mix(sheathSepia, sheathOlive, smoothstep(0.62, 0.96, pInfo.sNode) * (0.28 + 0.25 * isUpper));
            albedo = mix(albedo, vec3(0.052, 0.042, 0.028), pInfo.basalMud * 0.65);
            albedo *= (0.90 + 0.18 * micro);
            roughness = mix(0.44, 0.54, isBasal);
            F0 = 0.038;
            sssTint = vec3(0.42, 0.30, 0.12);
            sssGain = 0.14;
            thickHint = 0.72;
        } else if (pInfo.matId == MAT_TOOTH) {
            // Charcoal-umber triangular scale teeth with delicate buff-parchment papery margins
            float isBasal = 1.0 - smoothstep(0.0, 1.2, pInfo.nodeIdx);
            vec3 toothDark = mix(vec3(0.038, 0.032, 0.026), vec3(0.052, 0.042, 0.032), isBasal);
            vec3 toothBuff = mix(vec3(0.460, 0.430, 0.340), vec3(0.220, 0.195, 0.145), isBasal);
            albedo = mix(toothDark, toothBuff, pInfo.toothEdge);
            roughness = mix(0.48, 0.58, pInfo.toothEdge);
            F0 = 0.034;
            sssTint = mix(vec3(0.38, 0.24, 0.10), vec3(0.84, 0.74, 0.48), pInfo.toothEdge);
            sssGain = mix(0.14, 0.66, pInfo.toothEdge);
            thickHint = mix(0.66, 0.20, pInfo.toothEdge);
        } else if (pInfo.matId == MAT_BRANCH) {
            // Slender 4-ribbed chartreuse-jade lateral branchlets
            vec3 brBase = vec3(0.095, 0.275, 0.058);
            vec3 brTip  = vec3(0.220, 0.445, 0.105);
            albedo = mix(brBase, brTip, pInfo.branchS);
            albedo = mix(albedo, albedo * 1.24, ribMask * 0.5);
            roughness = mix(0.42, 0.25, ribMask);
            F0 = mix(0.034, 0.052, ribMask);
            sssTint = vec3(0.52, 0.88, 0.18);
            sssGain = mix(0.30, 0.64, pInfo.branchS);
            thickHint = mix(0.48, 0.20, pInfo.branchS);
        } else if (pInfo.matId == MAT_BR_NODE) {
            // Miniature dark olive-sepia nodal sheath rings on branchlets
            albedo = vec3(0.115, 0.095, 0.048) * (0.92 + 0.16 * micro);
            roughness = 0.46;
            F0 = 0.036;
            sssTint = vec3(0.48, 0.34, 0.14);
            sssGain = 0.18;
            thickHint = 0.62;
        } else if (pInfo.matId == MAT_MERISTEM) {
            // Smooth pale lime-ivory intercalary meristem inside telescoped joint
            albedo = vec3(0.52, 0.62, 0.34) * (0.94 + 0.12 * micro);
            roughness = 0.30;
            F0 = 0.042;
            sssTint = vec3(0.70, 0.88, 0.35);
            sssGain = 0.55;
            thickHint = 0.38;
        } else {
            // MAT_PITH: Distinct cutaway cortex wall (1.0), pith/canal cavity (2.0), & diaphragm (3.0)
            if (pInfo.cutWallMask > 2.5) {
                albedo = vec3(0.72, 0.68, 0.52); // bright ivory nodal diaphragm septum
                roughness = 0.48;
            } else if (pInfo.cutWallMask > 1.5) {
                albedo = vec3(0.24, 0.23, 0.16); // recessed hollow pith/canal wall
                roughness = 0.58;
            } else {
                albedo = vec3(0.34, 0.52, 0.19); // fresh chartreuse-sage cut cortex wall
                roughness = 0.44;
            }
            albedo *= (0.92 + 0.16 * micro);
            F0 = 0.032;
            sssTint = vec3(0.68, 0.72, 0.36);
            sssGain = 0.36;
            thickHint = 0.42;
        }
    }

    // LightMode 1: Neutral matte clay albedo (~0.52), mute SSS/sheen
    if (uLightMode == 1) {
        float lumA = dot(albedo, vec3(0.299, 0.587, 0.114));
        albedo = vec3(clamp(0.40 + lumA * 0.30, 0.32, 0.64));
        if (!isGroundOrPebble && pInfo.matId == MAT_SHEATH) albedo = vec3(0.34);
        if (!isGroundOrPebble && pInfo.matId == MAT_TOOTH)  albedo = mix(vec3(0.30), vec3(0.58), pInfo.toothEdge);
        if (isGroundOnly) albedo = vec3(0.44);
        roughness = 0.56;
        F0 = 0.032;
        sssGain = 0.0;
    }

    float ao = calcAO(p, Nf, windAng);
    float dMainXZ = length(p.xz);
    float dCompXZ = length(p.xz - vec2(-0.33, -0.20));
    float baseOccl = max(exp(-dMainXZ * dMainXZ * 38.0), exp(-dCompXZ * dCompXZ * 48.0));
    float contactAO = 1.0 - 0.52 * baseOccl * smoothstep(0.20, 0.0, p.y);
    float totalAO = ao * (isGroundOrPebble ? contactAO : 1.0);

    float wrap = isGroundOrPebble ? 0.08 : 0.20;
    float ndlKey  = max(0.0, (dot(Nf, keyDir)  + wrap) / (1.0 + wrap));
    float ndlFill = max(0.0, (dot(Nf, fillDir) + wrap) / (1.0 + wrap));
    float ndlBack = max(0.0, (dot(Nf, backDir) + wrap) / (1.0 + wrap));

    float sh = (ndlKey > 0.001 || sssGain > 0.001)
             ? softShadow(p, Nf, keyDir, windAng, 9.0)
             : 1.0;

    vec3 diff = (albedo / PI) * (
        keyCol * ndlKey * sh +
        fillCol * ndlFill * (0.42 + 0.58 * totalAO) +
        backCol * ndlBack * 0.28 * totalAO
    );

    // GGX Microfacet Specular (crisp silica highlights along carinae)
    float ndv = max(dot(Nf, V), 1e-4);
    float ndlRaw = max(dot(Nf, keyDir), 0.0);
    vec3 H = normalize(keyDir + V);
    float ndh = max(dot(Nf, H), 0.0);
    float vdh = max(dot(V, H), 0.0);
    float r2 = roughness * roughness;
    float a2 = r2 * r2;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    float D = a2 / (PI * denom * denom + 1e-5);
    float F = F0 + (1.0 - F0) * pow(max(1.0 - vdh, 0.0), 5.0);
    float kG = (roughness + 1.0);
    kG = kG * kG * 0.125;
    float G = (ndv / (ndv * (1.0 - kG) + kG)) * (ndlRaw / (ndlRaw * (1.0 - kG) + kG) + 1e-4);
    vec3 spec = vec3(D * F * G / (4.0 * ndv * ndlRaw + 1e-4)) * ndlRaw * keyCol * sh;

    // Backlight specular glint on silica ridges & teeth
    vec3 Hb = normalize(backDir + V);
    float ndhb = max(dot(Nf, Hb), 0.0);
    float vdhb = max(dot(V, Hb), 0.0);
    float denB = ndhb * ndhb * (a2 - 1.0) + 1.0;
    float Db = a2 / (PI * denB * denB + 1e-5);
    float Fb = F0 + (1.0 - F0) * pow(max(1.0 - vdhb, 0.0), 5.0);
    float ndlB = max(dot(Nf, backDir), 0.0);
    spec += vec3(Db * Fb * 0.42) * ndlB * backCol * totalAO;

    // Beer-Lambert Botanical Subsurface Scattering
    float backScatter = max(dot(-Nf, backDir), 0.0) * 0.72
                      + 0.36 * pow(max(dot(V, -backDir), 0.0), 3.0);
    float keyScatter  = max(dot(-Nf, keyDir), 0.0) * 0.38
                      + 0.24 * pow(max(dot(V, -keyDir), 0.0), 3.0);
    float sssMult = (uLightMode == 3) ? 1.75 : 0.85;
    vec3 sss = albedo * sssTint * sssGain * sssMult * exp(-thickHint * 0.95) * (
        backCol * backScatter + keyCol * keyScatter * (0.38 + 0.62 * sh)
    ) * (0.40 + 0.60 * totalAO);

    // Ambient sky + cool damp ground bounce
    vec3 R = reflect(-V, Nf);
    float fresEnv = F0 + (1.0 - F0) * pow(max(1.0 - ndv, 0.0), 5.0);
    vec3 envSky = sampleEnv(Nf, uLightMode);
    vec3 dampBounce = (uLightMode == 1)
        ? vec3(0.24)
        : vec3(0.11, 0.145, 0.125) * (0.5 + 0.5 * clamp(-Nf.y, 0.0, 1.0));
    vec3 amb = albedo * (envSky * 0.66 + dampBounce * 0.42) * totalAO;
    vec3 envSpec = sampleEnv(R, uLightMode) * fresEnv * (1.0 - roughness * 0.72) * totalAO;

    vec3 col = amb + diff + spec + sss + envSpec;

    // Soft horizon mist fade on distant silt
    if (isGroundOnly) {
        float distFade = smoothstep(2.4, 7.8, length(p.xz));
        vec3 hor = sampleEnv(normalize(vec3(p.x, 0.05, p.z)), uLightMode);
        col = mix(col, hor, distFade);
    }

    return col;
}

// -----------------------------------------------------------------------------
// Camera Setup & Main Raymarcher
// -----------------------------------------------------------------------------
void getCamera(int camMode, float windAng, out vec3 ro, out vec3 ta, out float fov) {
    if (camMode == 1) {
        // ~2.5x Macro close-up centered on primary Node 2 (y = 0.76)
        vec2 sp = mainSpineXZ(0.79, windAng);
        ta  = vec3(sp.x, 0.79 + 0.5 * OPEN_LIFT * uOpen, sp.y);
        ro  = ta + vec3(0.18, 0.09, 0.74);
        fov = 1.62;
    } else {
        // Hero 3/4 framing covering mossy mud bank, buried stones, companion shoot, and full primary culm
        ta  = vec3(-0.08, 0.81, -0.04);
        ro  = vec3(0.32, 0.94, 2.44);
        fov = 1.35;
    }
}

void main() {
    vec2 res = (uResolution.x > 1.0 && uResolution.y > 1.0) ? uResolution : vec2(1200.0, 900.0);
    vec2 uv = (gl_FragCoord.xy - 0.5 * res) / res.y;

    float windAng = getLoopAngle();

    vec3 ro, ta;
    float fov;
    getCamera(uCamMode, windAng, ro, ta, fov);

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + fov * ww);

    float t = 0.02;
    float prevT = t;
    float tMax = 16.0;
    bool hit = false;
    float dg = 1e5, dp = 1e5;
    PlantInfo pInfo;

    const float HIT_EPS  = 0.0007;
    const float MIN_STEP = 0.00030; // < 0.5 * HIT_EPS

    // Tight sky-ray skip when ray rises clear above both shoots
    vec3 oc = ro - vec3(-0.06, 0.82, -0.04);
    float bSky = dot(oc, rd);
    bool skyMiss = (rd.y > 0.01) && (dot(oc, oc) - bSky * bSky > 1.15);

    for (int i = 0; i < 210; i++) {
        if (skyMiss) break;
        vec3 p = ro + rd * t;
        if (p.y > 1.78 && rd.y > 0.0) break;

        float d = mapScene(p, windAng, dg, dp, pInfo);
        if (d < HIT_EPS) {
            hit = true;
            break;
        }
        prevT = t;
        // Conservative step factor (0.45) near slender fluted stems & branchlets
        float stepScale = (dp < 0.045 && dp <= dg) ? 0.45 : 0.88;
        t += max(d * stepScale, MIN_STEP);
        if (t > tMax) break;
    }

    // Ground fallback if ray missed shoots and heads downward
    if (!hit && rd.y < -0.002) {
        vec3 pCur = ro + rd * t;
        if (length(pCur.xz) > 0.85 && dot(pCur.xz, rd.xz) >= 0.0) {
            t = max(t, (0.04 - ro.y) / rd.y);
        }
        for (int i = 0; i < 40; i++) {
            vec3 pg = ro + rd * t;
            float gMat;
            vec3 pebInfo;
            float d = sdGroundAndPebbles(pg, gMat, pebInfo);
            if (d < HIT_EPS) {
                hit = true;
                dg = d;
                dp = 1e5;
                break;
            }
            prevT = t;
            t += max(d * 0.90, MIN_STEP);
            if (t > 22.0) break;
        }
    }

    vec3 col;
    if (hit) {
        float dHit = min(dg, dp);
        // 5-step binary bisection on overshoot
        if (dHit < 0.0) {
            float lo = prevT;
            float hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if (mapDist(ro + rd * mid, windAng) < 0.0) hi = mid; else lo = mid;
            }
            t = 0.5 * (lo + hi);
            mapScene(ro + rd * t, windAng, dg, dp, pInfo);
        }
        vec3 p = ro + rd * t;
        col = shadeSurface(p, -rd, windAng, dg, dp, pInfo);
    } else {
        col = sampleEnv(rd, uLightMode);
    }

    col *= 1.08;
    col = acesToneMap(col);

    // Subtle studio vignette keeping edges well above lumMin threshold
    vec2 q = gl_FragCoord.xy / res;
    float vig = 0.91 + 0.09 * pow(max(16.0 * q.x * q.y * (1.0 - q.x) * (1.0 - q.y), 1e-6), 0.18);
    col *= vig;

    // sRGB gamma encoding
    col = pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2));

    // Strict R == G == B for neutral clay mode
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
    }

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
