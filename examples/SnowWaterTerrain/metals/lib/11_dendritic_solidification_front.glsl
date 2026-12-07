#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI     = 3.14159265359;
const float TAU    = 6.28318530718;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities (Hoskins hash-without-sine)
// -----------------------------------------------------------------------------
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

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(13.1, 7.7);
        a *= 0.5;
    }
    return v;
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

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.02 + vec3(9.4, 17.2, 5.1);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Booleans (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdOctPrism(vec3 p, float r, float h) {
    const vec3 k = vec3(-0.9238795325, 0.3826834323, 0.4142135623);
    vec2 q = abs(p.xz);
    q -= 2.0 * min(dot(vec2(k.x, k.y), q), 0.0) * vec2(k.x, k.y);
    q -= 2.0 * min(dot(vec2(-k.x, k.y), q), 0.0) * vec2(-k.x, k.y);
    q -= vec2(clamp(q.x, -k.z * r, k.z * r), r);
    float d2 = length(q) * sign(q.y);
    float dy = abs(p.y) - h;
    return min(max(d2, dy), 0.0) + length(max(vec2(d2, dy), 0.0));
}

// -----------------------------------------------------------------------------
// Dendritic Solidification Microstructure Field
// Competing columnar grain colonies with [100] primary trunks, organic coarsening
// secondary arms, tertiary buds, and active mushy-zone solidification tips.
// -----------------------------------------------------------------------------
struct DendriteData {
    float trunkMask;     // 0..1 primary dendrite core
    float armMask;       // 0..1 secondary & tertiary dendrite arms
    float solidMask;     // 0..1 total solid dendritic crystal (vs interdendritic eutectic)
    float frontPos;      // height of advancing solidification front at this x
    float meltFrac;      // 0 = fully solid, 0..1 = mushy zone, 1 = liquid pool
    float colonyId;      // grain colony hash ID (for crystallographic specular glint)
    float colonyAngle;   // grain orientation tilt (radians)
    float boundaryMask;  // 1 near grain colony boundary (solid zone only)
    float relief;        // signed geometric relief in meters (used in SDF & normal)
};

// Front height profile across sectioned face width x
float getFrontHeight(float x) {
    float phase = getPhase();
    float wave = 0.024 * sin(x * 4.8 + TAU * phase)
               + 0.015 * cos(x * 10.6 - TAU * phase)
               + 0.032 * (fbm2(vec2(x * 3.1 + 4.1, 1.3)) - 0.5);
    // Thermal meniscus curves slightly higher near cooled outer crucible wall
    float wallChill = 0.075 * (x * x) / (0.62 * 0.62);
    float openShift = mix(0.0, -0.07, clamp(uOpen, 0.0, 1.0));
    return 0.76 + wallChill + wave + openShift;
}

// Evaluate columnar dendrite colonies on the sectioned plane (x, y)
DendriteData evalDendrites(vec2 xy) {
    DendriteData dd;
    float x = xy.x;
    float y = xy.y;
    float frontY = getFrontHeight(x);
    dd.frontPos = frontY;

    // 1. Organic competing columnar grain colonies (domain-warped 2D elongated Voronoi)
    vec2 warp = vec2(fbm2(xy * 5.0 + vec2(1.7, 4.2)) - 0.5, fbm2(xy * 4.2 + vec2(8.1, 2.3)) - 0.5);
    vec2 gPos = vec2(x / (1.0 + 0.24 * max(y - 0.12, 0.0)), y * 0.26) * 3.6 + warp * 0.34;
    vec2 gi = floor(gPos);
    vec2 gf = gPos - gi;

    float bestD = 1e5;
    float secondD = 1e5;
    vec2 winCell = vec2(0.0);
    vec2 winSeed = vec2(0.0);

    for (int ky = -1; ky <= 1; ky++) {
        for (int kx = -1; kx <= 1; kx++) {
            vec2 g = vec2(float(kx), float(ky));
            vec2 cell = gi + g;
            vec2 rnd = hash22(cell + vec2(3.71, 9.13));
            vec2 diff = g + 0.15 + 0.70 * rnd - gf;
            float dist = dot(diff, diff);
            if (dist < bestD) {
                secondD = bestD;
                bestD = dist;
                winCell = cell;
                winSeed = rnd;
            } else if (dist < secondD) {
                secondD = dist;
            }
        }
    }

    float edgeDist = sqrt(secondD) - sqrt(bestD);
    dd.colonyId = hash12(winCell + vec2(17.4, 5.2));

    // Each columnar colony has a crystallographic [100] growth angle within +/- 24 deg
    float baseFan = atan(x * 0.22, 1.0);
    float crysTilt = (winSeed.x - 0.5) * 0.68;
    dd.colonyAngle = baseFan + crysTilt;

    // Transform into colony's crystal-aligned coordinate frame
    vec2 colOrigin = vec2((winCell.x + 0.5) / 3.6, 0.12);
    vec2 cr = rot2(-dd.colonyAngle) * (xy - colOrigin);

    // Subtle organic solute-convection stem curvature
    float wobble = 0.008 * sin(cr.y * 14.0 + dd.colonyId * TAU)
                 + 0.004 * (fbm2(cr * 11.0 + dd.colonyId * 7.0) - 0.5);
    float u = cr.x + wobble;
    float v = cr.y;

    // 2. Primary dendrite trunks within each colony (varied spacing ~0.075..0.105m)
    float trunkSpacing = mix(0.074, 0.104, winSeed.y);
    float trunkCoord = u / trunkSpacing;
    float trunkIdx = floor(trunkCoord + 0.5);
    float trunkHash = hash12(vec2(trunkIdx + winCell.x * 11.0, winCell.y * 7.0 + 5.19));
    float trunkOff = (trunkHash - 0.5) * 0.24 * trunkSpacing;
    float du = (trunkCoord - trunkIdx) * trunkSpacing - trunkOff;

    // Advancing parabolic Ivantsov dendrite tip height around the solidification front
    float phase = getPhase();
    float tipPulse = 0.022 * sin(TAU * phase + trunkHash * TAU);
    float tipHeight = frontY + (trunkHash - 0.32) * 0.17 + tipPulse;
    float belowTip = tipHeight - y;

    // Rounded parabolic tip taper
    float tipTaper = smoothstep(-0.014, 0.085, belowTip);
    // Slight natural necking/coarsening down the primary stem
    float stemMod = 0.85 + 0.30 * noise2(vec2(v * 28.0, trunkHash * 19.0));
    float trunkHalfW = (0.011 + 0.006 * smoothstep(0.06, 0.55, belowTip)) * tipTaper * stemMod;

    // Smooth cylindrical profile for primary trunk (not a flat box!)
    float trunkNorm = abs(du) / max(trunkHalfW, 0.0008);
    float trunkCore = pow(max(1.0 - trunkNorm * trunkNorm, 0.0), 0.75) * smoothstep(-0.012, 0.024, belowTip);

    // 3. Secondary dendrite arms (organic cubic [010] side branches with Ostwald ripening)
    float sdas = mix(0.026, 0.038, smoothstep(0.0, 0.60, belowTip));
    float sideSign = (du >= 0.0) ? 1.0 : -1.0;
    float vStagger = v + 0.38 * sdas * sideSign + trunkHash * 0.14;
    float armIdx = floor(vStagger / sdas + 0.5);
    float armHash = hash12(vec2(trunkIdx * 17.3 + armIdx, dd.colonyId * 31.1 + sideSign * 3.7));
    // Some arms coarsen and win over neighbors (realistic competitive Ostwald ripening)
    float armVitality = smoothstep(0.12, 0.88, armHash);
    float dv = vStagger - armIdx * sdas - (armHash - 0.5) * 0.24 * sdas;

    // Parabolic dendrite envelope: arms grow longer behind the advancing tip
    float armReach = clamp((belowTip - 0.020) * 0.58, 0.0, trunkSpacing * 0.54) * mix(0.45, 1.18, armVitality);
    float distAlongArm = abs(du);
    float armFrac = clamp(distAlongArm / max(armReach, 0.002), 0.0, 1.0);
    // Slight bulb at the growing tip of secondary arms + smooth upward sweep
    float tipBulb = 1.0 + 0.22 * exp(-18.0 * (armFrac - 0.82) * (armFrac - 0.82));
    float armHalfW = mix(0.0082, 0.0044, armFrac) * tipBulb * mix(0.75, 1.15, armVitality) * smoothstep(0.012, 0.06, belowTip);

    float dvSwept = dv - distAlongArm * mix(0.10, 0.24, armHash);
    float armRadial = abs(dvSwept) / max(armHalfW, 0.0008);
    float secArm = pow(max(1.0 - armRadial * armRadial, 0.0), 0.72)
                 * smoothstep(armReach + 0.006, max(armReach - 0.010, 0.0), distAlongArm)
                 * smoothstep(0.014, 0.050, belowTip);

    // 4. Tertiary dendrite buds sprouting off mature secondary arms (clear in Macro C=1)
    float tertSpacing = 0.015;
    float tCoord = distAlongArm / tertSpacing;
    float tIdx = floor(tCoord + 0.5);
    float tHash = hash12(vec2(armIdx * 13.7 + tIdx, trunkIdx * 5.3 + sideSign));
    float dt = (tCoord - tIdx) * tertSpacing - (tHash - 0.5) * 0.22 * tertSpacing;
    float tertLen = clamp((belowTip - 0.10) * 0.16, 0.0, sdas * 0.42) * (1.0 - armFrac * 0.55) * mix(0.5, 1.15, tHash);
    float tRad = abs(dt) / 0.0036;
    float tertMask = pow(max(1.0 - tRad * tRad, 0.0), 0.75)
                   * smoothstep(tertLen + 0.003, max(tertLen * 0.15, 0.0), abs(dvSwept))
                   * smoothstep(0.010, 0.020, distAlongArm)
                   * smoothstep(0.08, 0.22, belowTip);

    // 5. Fine chilled equiaxed zone right against copper chill plate (y < 0.20)
    float chillBlend = 1.0 - smoothstep(0.12, 0.23, y);
    float chillGrains = smoothstep(0.30, 0.72, fbm2(xy * 32.0 + vec2(3.1, 1.7)));

    // Smooth-max capillary fillet blending between primary trunk and secondary/tertiary arms
    float armsCombined = max(secArm, tertMask * 0.85);
    float aVal = trunkCore;
    float bVal = armsCombined * 0.94;
    float hFillet = clamp(0.5 + 0.5 * (bVal - aVal) / 0.16, 0.0, 1.0);
    float solidCrystal = mix(aVal, bVal, hFillet) + 0.16 * hFillet * (1.0 - hFillet);
    // Coalescence deeper in solid ingot (arms thicken and partially merge via Ostwald ripening)
    float deepSolid = smoothstep(0.28, 0.72, belowTip);
    solidCrystal = clamp(solidCrystal + 0.16 * deepSolid * smoothstep(0.25, 0.75, fbm2(xy * 26.0)), 0.0, 1.0);
    solidCrystal = mix(solidCrystal, max(solidCrystal, chillGrains * 0.82), chillBlend * 0.65);

    // Melt fraction: 0 below solidus, 0..1 inside mushy zone, 1 in open liquid pool above tips
    float mushBand = smoothstep(frontY - 0.17, frontY + 0.08, y);
    float localMelt = clamp(mushBand * (1.0 - solidCrystal * 0.88), 0.0, 1.0);
    localMelt = max(localMelt, smoothstep(frontY + 0.09, frontY + 0.17, y));

    // Grain colony boundary only exists in the solid/mushy regions (NEVER inside open liquid!)
    float rawBound = (1.0 - smoothstep(0.015, 0.065, edgeDist)) * (1.0 - localMelt);
    dd.boundaryMask = rawBound * (1.0 - chillBlend * 0.7);
    solidCrystal *= mix(1.0, 0.62, dd.boundaryMask);

    dd.trunkMask = trunkCore;
    dd.armMask = armsCombined;
    dd.solidMask = clamp(solidCrystal, 0.0, 1.0);
    dd.meltFrac = localMelt;

    // Physical 3D relief:
    // - Below front: smooth etched relief (+7.5mm proud dendrite arms vs recessed interdendritic eutectic)
    // - At mushy front: dramatic 3D protruding dendrite tips (+20mm) emerging from recessed molten meniscus
    float mushZoneMask = smoothstep(frontY - 0.18, frontY - 0.02, y) * (1.0 - smoothstep(frontY + 0.10, frontY + 0.20, y));
    float poolRecess = -0.024 * smoothstep(frontY - 0.05, frontY + 0.12, y);
    float etchedRelief = 0.0080 * dd.solidMask - 0.0025 * dd.boundaryMask;
    float mushProtrusion = 0.022 * dd.solidMask * mushZoneMask;
    dd.relief = poolRecess + etchedRelief + mushProtrusion;

    return dd;
}

// -----------------------------------------------------------------------------
// Hero Geometry: Sectioned Directional-Solidification Ingot on Copper Chill Base
// Grounded on studio bench at y = 0.0
// -----------------------------------------------------------------------------
const float INGOT_R    = 0.58;
const float CHILL_H    = 0.12;
const float INGOT_TOP  = 1.08;
const float CUT_Z      = 0.14;

// Specimen angled slightly so 3/4 camera clearly reveals both cast outer shell and cutaway face
vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

vec3 dirToLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

vec3 dirFromLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(0.18) * q.xz;
    return q;
}

// Material IDs: 1 = copper chill plinth, 2 = cast ingot shell, 3 = sectioned dendritic face, 4 = molten top pool
vec2 mapHeroMat(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Machined Octagonal Copper Chill Base Plinth (y = 0.0 .. CHILL_H)
    vec3 pChill = p - vec3(0.0, CHILL_H * 0.5, 0.0);
    float dChill = sdOctPrism(pChill, 0.74, CHILL_H * 0.5 - 0.014) - 0.014;
    // Recessed circular seating channel around ingot base
    float dRingGroove = abs(length(p.xz) - 0.635) - 0.013;
    float dGrooveBox = max(dRingGroove, CHILL_H - 0.015 - p.y);
    dChill = smax(dChill, -dGrooveBox, 0.004);
    // Four perimeter thermocouple / clamp bolt pockets on chill plate corners
    vec2 pBolt = abs(p.xz);
    float dClampHole = max(length(pBolt - vec2(0.49, 0.49)) - 0.036, CHILL_H - 0.042 - p.y);
    dChill = smax(dChill, -dClampHole, 0.004);
    dChill = max(dChill, -p.y);

    // 2. Main Cylindrical Alloy Ingot Body (y = CHILL_H .. INGOT_TOP)
    float hNorm = clamp((p.y - CHILL_H) / (INGOT_TOP - CHILL_H), 0.0, 1.0);
    float rDraft = INGOT_R * (0.96 + 0.05 * hNorm);
    vec3 pIng = p - vec3(0.0, 0.5 * (CHILL_H + INGOT_TOP), 0.0);
    float dCyl = sdCylinder(pIng, rDraft - 0.018, 0.5 * (INGOT_TOP - CHILL_H) - 0.018) - 0.018;
    // Outer ceramic-mold casting rings / micro-stipple
    dCyl += 0.0020 * sin(p.y * 44.0) + 0.0022 * (noise3(p * 16.0) - 0.5);

    // 3. Top molten meniscus depression inside crucible rim
    float rTop = length(p.xz);
    float rimWidth = 0.068;
    float insideRim = smoothstep(rDraft - rimWidth + 0.012, rDraft - rimWidth - 0.042, rTop);
    float phase = getPhase();
    float poolRipple = 0.0045 * sin(rTop * 24.0 - TAU * phase) * insideRim
                     + 0.0035 * (fbm2(p.xz * 7.0 + vec2(0.20 * sin(TAU * phase), 0.20 * cos(TAU * phase))) - 0.5) * insideRim;
    float dPoolDish = (p.y - (INGOT_TOP - 0.058 * insideRim + poolRipple));

    // 4. Front Cutaway Plane exposing the 3D Dendritic Solidification Front
    float cutPlaneZ = CUT_Z - 0.065 * (p.y - CHILL_H);

    float relief = 0.0;
    float dCutRaw = p.z - cutPlaneZ;
    if (abs(dCutRaw) < 0.08 && p.y > CHILL_H - 0.03 && p.y < INGOT_TOP + 0.04 && abs(p.x) < 0.68) {
        DendriteData dd = evalDendrites(p.xy);
        float rimFeather = smoothstep(rDraft - 0.01, rDraft - 0.072, abs(p.x))
                         * smoothstep(CHILL_H, CHILL_H + 0.035, p.y)
                         * smoothstep(INGOT_TOP + 0.01, INGOT_TOP - 0.045, p.y);
        relief = dd.relief * rimFeather;
    }

    float dCut = p.z - (cutPlaneZ + relief);
    float dIngot = smax(dCyl, dCut, 0.008);
    dIngot = smax(dIngot, dPoolDish, 0.012);

    float matId = 2.0;
    if (dCut > dCyl - 0.004 && dCut >= dPoolDish - 0.004) {
        matId = 3.0; // sectioned dendritic solidification face
    } else if (dPoolDish > dCyl - 0.005 && insideRim > 0.35 && p.y > INGOT_TOP - 0.095) {
        matId = 4.0; // molten top alloy meniscus pool
    }

    if (dChill < dIngot) {
        return vec2(dChill, 1.0);
    }
    return vec2(dIngot, matId);
}

float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-sign tetrahedral normal (Prompt Rule H.2)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.0007;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Hero-only soft shadow (Prompt Rule H.4)
float softShadowHero(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.002 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.014 + 0.048 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.1 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
// Calibrated Physical Blackbody Thermal Emission Ramp (deep cherry -> fiery molten amber)
// Tuned for rich molten contrast so convection eddies & advancing dendrite tips never wash out!
// -----------------------------------------------------------------------------
vec3 blackbodyGlow(float temp01) {
    float t = clamp(temp01, 0.0, 1.0);
    vec3 c0 = vec3(0.0);
    vec3 c1 = vec3(0.28, 0.012, 0.002); // dull cherry red
    vec3 c2 = vec3(0.86, 0.13, 0.008);  // forging crimson-orange
    vec3 c3 = vec3(1.26, 0.36, 0.032);  // fiery molten orange-amber
    vec3 c4 = vec3(1.62, 0.72, 0.12);   // incandescent liquidus gold-orange (never pastel cream!)
    vec3 col = mix(c0, c1, smoothstep(0.00, 0.28, t));
    col = mix(col, c2, smoothstep(0.24, 0.56, t));
    col = mix(col, c3, smoothstep(0.52, 0.84, t));
    col = mix(col, c4, smoothstep(0.80, 1.00, t));
    return col;
}

// -----------------------------------------------------------------------------
// Studio Environment & GGX Microfacet PBR
// -----------------------------------------------------------------------------
vec3 sampleStudioEnv(vec3 dir, float rough, int lightMode) {
    vec3 d = normalize(dir);
    float y = d.y;

    vec3 botCol = vec3(0.036, 0.039, 0.046);
    vec3 midCol = vec3(0.105, 0.115, 0.132);
    vec3 topCol = vec3(0.24, 0.26, 0.30);

    vec3 env = mix(botCol, midCol, smoothstep(-0.25, 0.15, y));
    env = mix(env, topCol, smoothstep(0.12, 0.85, y));

    float sharp = mix(48.0, 3.2, rough);
    vec3 s1 = normalize(vec3(-0.42, 0.76, 0.49));
    vec3 s2 = normalize(vec3( 0.78, 0.44, 0.45));
    vec3 s3 = normalize(vec3(-0.14, 0.56, -0.82));

    float b1 = pow(max(dot(d, s1), 0.0), sharp);
    float b2 = pow(max(dot(d, s2), 0.0), sharp * 0.72);
    float b3 = pow(max(dot(d, s3), 0.0), sharp * 0.85);

    if (lightMode == 2) {
        vec3 sg = normalize(vec3(0.92, 0.22, 0.32));
        env += vec3(2.35, 2.15, 1.90) * pow(max(dot(d, sg), 0.0), sharp * 0.9);
        env += vec3(0.45, 0.52, 0.62) * b1 * 0.45;
    } else if (lightMode == 3) {
        env += vec3(2.75, 2.85, 3.05) * b3;
        env += vec3(0.55, 0.58, 0.64) * b2 * 0.5;
    } else {
        env += vec3(2.05, 1.94, 1.80) * b1;
        env += vec3(0.84, 0.94, 1.10) * b2;
        env += vec3(1.14, 1.18, 1.28) * b3;
    }

    if (lightMode != 1) {
        float warmRef = pow(max(dot(d, normalize(vec3(0.0, 0.65, 0.25))), 0.0), 4.0);
        env += vec3(0.10, 0.04, 0.008) * warmRef;
    } else {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

float D_GGX(float NdotH, float alpha) {
    float a2 = alpha * alpha;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_SmithGGX(float NdotV, float NdotL, float roughness) {
    float r = roughness + 1.0;
    float k = (r * r) * 0.125;
    float gv = NdotV / max(NdotV * (1.0 - k) + k, 1e-5);
    float gl = NdotL / max(NdotL * (1.0 - k) + k, 1e-5);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float f = pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
    return F0 + (1.0 - F0) * f;
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 diffCol, vec3 F0, float roughness, float metallic) {
    float NdotL = max(dot(N, L), 0.0);
    if (NdotL <= 0.0) return vec3(0.0);
    float NdotV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NdotH = max(dot(N, H), 0.0);
    float HdotV = max(dot(H, V), 0.0);

    float alpha = max(roughness * roughness, 0.012);
    float D = D_GGX(NdotH, alpha);
    float G = G_SmithGGX(NdotV, NdotL, roughness);
    vec3 F = F_Schlick(HdotV, F0);

    vec3 spec = (D * G * F) / max(4.0 * NdotV * NdotL, 1e-4);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    return (kD * diffCol * INV_PI + spec) * lightCol * NdotL;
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
// Main Render
// -----------------------------------------------------------------------------
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);
    float phase = getPhase();
    float drift = sin(TAU * phase) * 0.065;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // ~2.5x macro close-up locked onto the advancing dendritic solidification front
        ro = vec3(0.46 + drift * 0.45, 0.86, 1.18 - drift * 0.25);
        ta = vec3(-0.02, 0.70, 0.05);
        fov = 2.75;
    } else {
        // True 3/4 establishing view showing curved outer ingot shell, full chill plinth & cutaway dendrites
        ro = vec3(1.54 + drift, 1.58, 2.58 - drift * 0.35);
        ta = vec3(0.0, 0.48, 0.0);
        fov = 1.88;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    // Conservative raymarching with binary bisection on overshoot
    float t = 0.0;
    float tPrev = 0.0;
    bool hit = false;
    const float hitEps = 0.0005;
    for (int i = 0; i < 160; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < 0.0) {
            float lo = tPrev, hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if (mapScene(ro + rd * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            hit = true;
            break;
        }
        if (d < hitEps) {
            hit = true;
            break;
        }
        tPrev = t;
        t += clamp(d * 0.58, 0.0002, 0.22);
        if (t > 18.0) break;
    }

    vec3 bgCol = sampleStudioEnv(rd, 0.76, uLightMode) * 0.48;
    float vig = 1.0 - 0.24 * dot(uv, uv);
    vec3 col = bgCol * clamp(vig, 0.58, 1.0);

    if (hit) {
        vec3 p = ro + rd * t;
        vec2 hm = mapHeroMat(p);
        float dHero = hm.x;
        float matId = hm.y;
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;

        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.38, 0.78, 0.49));
            fillDir = normalize(vec3( 0.78, 0.42, 0.46));
            rimDir  = normalize(vec3(-0.18, 0.55, -0.82));
            keyCol  = vec3(2.45);
            fillCol = vec3(1.05);
            rimCol  = vec3(1.15);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3( 0.90, 0.22, 0.38));
            fillDir = normalize(vec3(-0.55, 0.72, 0.42));
            rimDir  = normalize(vec3(-0.20, 0.48, -0.85));
            keyCol  = vec3(3.10, 2.88, 2.60);
            fillCol = vec3(0.68, 0.76, 0.88);
            rimCol  = vec3(1.12, 1.16, 1.24);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.16, 0.50, -0.85));
            fillDir = normalize(vec3( 0.74, 0.52, 0.42));
            rimDir  = normalize(vec3(-0.78, 0.42, 0.46));
            keyCol  = vec3(3.15, 3.22, 3.35);
            fillCol = vec3(0.84, 0.82, 0.80);
            rimCol  = vec3(0.95, 1.02, 1.12);
        } else {
            keyDir  = normalize(vec3(-0.38, 0.78, 0.49));
            fillDir = normalize(vec3( 0.78, 0.42, 0.46));
            rimDir  = normalize(vec3(-0.16, 0.54, -0.82));
            keyCol  = vec3(2.50, 2.42, 2.32);
            fillCol = vec3(0.92, 1.00, 1.14);
            rimCol  = vec3(1.20, 1.26, 1.36);
        }

        vec3 shOrig = p + N * 0.014;
        float shKey = softShadowHero(shOrig, keyDir, 5.0, 8.5);
        float shFill = softShadowHero(shOrig, fillDir, 5.0, 6.0);
        float ao = calcAO(p, N);

        if (isBench) {
            float g1 = fbm2(p.xz * 3.8 + vec2(2.4, 5.1));
            float g2 = noise2(p.xz * 34.0);
            vec3 benchCol = vec3(0.050, 0.053, 0.060) * mix(0.82, 1.18, g1) * mix(0.92, 1.08, g2);
            float rough = clamp(0.42 + (g1 - 0.5) * 0.12, 0.30, 0.56);
            vec3 F0 = vec3(0.04);

            vec3 lit = evalDirectLight(N, V, keyDir, keyCol * shKey, benchCol, F0, rough, 0.0)
                     + evalDirectLight(N, V, fillDir, fillCol * shFill, benchCol, F0, rough, 0.0)
                     + evalDirectLight(N, V, rimDir, rimCol * (0.35 + 0.65 * shKey), benchCol, F0, rough, 0.0);

            if (uLightMode != 1) {
                float dGlow = length(p - vec3(0.14, 0.0, 0.45));
                float bounce = 0.20 / (0.45 + dGlow * dGlow * 1.4);
                lit += benchCol * vec3(1.6, 0.52, 0.10) * bounce * ao;
            }

            vec3 R = reflect(-V, N);
            vec3 envSpec = sampleStudioEnv(R, rough, uLightMode);
            vec3 envDiff = sampleStudioEnv(N, 0.92, uLightMode);
            vec3 F = F_Schlick(max(dot(N, V), 0.0), F0);
            float prox = smoothstep(0.0, 0.55, dHero);
            lit += benchCol * envDiff * ao * 0.72 + envSpec * F * ao * mix(0.20, 0.52, prox);

            float fog = 1.0 - exp(-0.020 * t * t);
            col = mix(lit, bgCol, clamp(fog, 0.0, 1.0));
        } else {
            vec3 pLoc = toLocal(p);
            vec3 diffCol = vec3(0.08);
            vec3 F0 = vec3(0.72, 0.75, 0.79);
            float rough = 0.28;
            float metallic = 0.94;
            vec3 emissive = vec3(0.0);
            vec3 mN = N;

            if (matId < 1.5) {
                // 1. Machined Industrial Copper Chill Base Plinth (deep rich brushed copper)
                float lathe = sin(length(pLoc.xz) * 280.0) * 0.5 + 0.5;
                float patina = fbm3(pLoc * 8.5 + vec3(1.2, 4.5, 2.7));
                vec3 cuBright = vec3(0.86, 0.44, 0.26);
                vec3 cuPatina = vec3(0.52, 0.25, 0.16);
                F0 = mix(cuBright, cuPatina, smoothstep(0.38, 0.80, patina));
                diffCol = vec3(0.14, 0.06, 0.03) * mix(0.80, 1.18, patina);
                rough = clamp(0.24 + 0.15 * patina + 0.04 * lathe, 0.18, 0.44);
                metallic = 0.96;

                vec2 radDir = normalize(pLoc.xz + vec2(1e-5));
                vec3 tangLoc = vec3(radDir.x, 0.0, radDir.y);
                mN = normalize(N + dirFromLocal(tangLoc) * (lathe - 0.5) * 0.055);
            } else if (matId < 2.5) {
                // 2. As-Cast Outer Ingot Shell (dark oxidized nickel-alloy foundry skin)
                float sand = fbm3(pLoc * 24.0);
                float fine = noise3(pLoc * 85.0);
                float heatGrad = smoothstep(0.58, 1.04, pLoc.y);

                vec3 coolShell = vec3(0.46, 0.49, 0.54);
                vec3 hotScale  = vec3(0.24, 0.20, 0.19);
                F0 = mix(coolShell, hotScale, heatGrad * 0.70) * mix(0.84, 1.14, sand);
                diffCol = vec3(0.07, 0.075, 0.085) * mix(0.75, 1.25, sand);
                rough = clamp(0.46 + 0.18 * sand + 0.08 * fine, 0.32, 0.74);
                metallic = mix(0.86, 0.58, heatGrad * 0.55);

                vec3 bump = vec3(
                    noise3(pLoc * 55.0 + vec3(0.2, 0.0, 0.0)) - 0.5,
                    noise3(pLoc * 55.0 + vec3(0.0, 0.2, 0.0)) - 0.5,
                    noise3(pLoc * 55.0 + vec3(0.0, 0.0, 0.2)) - 0.5
                );
                mN = normalize(N + bump * 0.15);

                float shellTemp = smoothstep(0.84, 1.08, pLoc.y) * 0.48;
                if (uLightMode != 1) {
                    emissive = blackbodyGlow(shellTemp) * 0.38;
                }
            } else if (matId < 3.5) {
                // 3. Sectioned Dendritic Solidification Front Face
                DendriteData dd = evalDendrites(pLoc.xy);

                const float eps = 0.0014;
                float rC = dd.solidMask;
                float rX = evalDendrites(pLoc.xy + vec2(eps, 0.0)).solidMask;
                float rY = evalDendrites(pLoc.xy + vec2(0.0, eps)).solidMask;
                vec2 grad = vec2(rX - rC, rY - rC) / eps;

                // Colony-specific crystallographic micro-facet orientation tilt (solid zone only)
                float grainTiltX = (hash12(vec2(dd.colonyId * 31.0, 2.7)) - 0.5) * 0.28;
                float grainTiltY = (hash12(vec2(dd.colonyId * 31.0, 8.9)) - 0.5) * 0.22;
                vec3 locPerturb = vec3(-grad.x * 0.009 + grainTiltX * dd.solidMask,
                                       -grad.y * 0.009 + grainTiltY * dd.solidMask,
                                       0.0);

                // Subtle fluid convection ripples & thermal plumes in the upper molten zone
                vec2 flowP = pLoc.xy * 7.2 + vec2(0.24 * cos(TAU * phase), -0.28 * sin(TAU * phase));
                float conv = fbm2(flowP + 1.35 * vec2(fbm2(flowP + 3.1), fbm2(flowP + 6.7)));
                float convFine = fbm2(flowP * 2.4 + vec2(-0.18 * sin(TAU * phase), 0.22 * cos(TAU * phase)));
                float convX = fbm2(flowP + vec2(0.08, 0.0)) - conv;
                float convY = fbm2(flowP + vec2(0.0, 0.08)) - conv;
                locPerturb += vec3(-convX, -convY, 0.0) * 1.9 * dd.meltFrac;

                // Fine lamellar eutectic micro-texture inside recessed interdendritic valleys
                float eutLam = sin((pLoc.x * 220.0 + pLoc.y * 165.0) + 2.4 * fbm2(pLoc.xy * 45.0)) * 0.5 + 0.5;
                float microEtch = (noise2(pLoc.xy * 190.0) - 0.5) * 0.09 * (1.0 - dd.meltFrac)
                                + (eutLam - 0.5) * 0.08 * (1.0 - dd.solidMask) * (1.0 - dd.meltFrac);
                mN = normalize(N + dirFromLocal(locPerturb + vec3(microEtch, -microEtch, 0.0)));

                // Metallurgical segregation: bright silver-nickel dendrite arms vs copper-bronze lamellar eutectic
                float colonyTone = mix(0.82, 1.18, dd.colonyId);
                vec3 dendriteF0 = vec3(0.86, 0.89, 0.93) * colonyTone;
                vec3 eutecticF0 = mix(vec3(0.36, 0.28, 0.22), vec3(0.56, 0.44, 0.34), eutLam * 0.7);
                vec3 meltF0     = mix(vec3(0.86, 0.56, 0.30), vec3(0.26, 0.16, 0.11), smoothstep(0.42, 0.76, conv));

                F0 = mix(eutecticF0, dendriteF0, dd.solidMask);
                F0 = mix(F0, meltF0, dd.meltFrac * 0.92);

                diffCol = mix(vec3(0.08, 0.058, 0.042), vec3(0.15, 0.16, 0.18), dd.solidMask);
                diffCol = mix(diffCol, vec3(0.10, 0.045, 0.015), dd.meltFrac);
                F0 *= (1.0 - 0.24 * dd.boundaryMask);

                rough = mix(0.48 - 0.08 * eutLam, 0.18, dd.solidMask);
                rough = mix(rough, mix(0.13, 0.46, smoothstep(0.46, 0.78, conv)), dd.meltFrac);
                metallic = mix(0.84, 0.96, max(dd.solidMask, dd.meltFrac * (1.0 - smoothstep(0.52, 0.78, conv))));

                // High-contrast molten thermal convection: fiery incandescent channels + cooler dark-crimson eddies
                float relH = pLoc.y - dd.frontPos;
                float baseTemp = smoothstep(-0.24, 0.15, relH);
                float channelBoost = (1.0 - dd.solidMask) * smoothstep(-0.19, 0.04, relH) * 0.38;
                float eddyCool = (smoothstep(0.38, 0.76, conv) * 0.46 + (1.0 - convFine) * 0.16) * dd.meltFrac;
                float temp = clamp(baseTemp * 0.74 + channelBoost + dd.meltFrac * 0.24 - eddyCool, 0.0, 1.0);
                // Slightly cooler solid dendrite tips stay readable as metallic silhouettes in the glowing mush
                temp *= mix(1.0, 0.56, dd.solidMask * smoothstep(-0.08, 0.08, relH));

                if (uLightMode != 1) {
                    emissive = blackbodyGlow(temp) * smoothstep(-0.24, -0.02, relH);
                }
            } else {
                // 4. Molten Alloy Top Meniscus Pool (deep swirling fiery amber liquid + dark oxidized dross ribbons)
                vec2 pFlow = pLoc.xz * 5.2 + vec2(0.24 * cos(TAU * phase), 0.24 * sin(TAU * phase));
                float swirl = fbm2(pFlow + 1.65 * vec2(fbm2(pFlow + 3.1), fbm2(pFlow + 7.4)));
                float drossMask = smoothstep(0.44, 0.72, swirl);

                F0 = mix(vec3(0.90, 0.58, 0.30), vec3(0.18, 0.14, 0.12), drossMask);
                diffCol = mix(vec3(0.13, 0.06, 0.018), vec3(0.05, 0.042, 0.040), drossMask);
                rough = mix(0.12, 0.58, drossMask);
                metallic = mix(0.96, 0.30, drossMask);

                float temp = clamp(0.86 - 0.54 * drossMask + 0.14 * (1.0 - swirl), 0.0, 1.0);
                if (uLightMode != 1) {
                    emissive = blackbodyGlow(temp) * mix(0.96, 0.20, drossMask);
                }
            }

            vec3 lit = evalDirectLight(mN, V, keyDir, keyCol * shKey, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, fillDir, fillCol * shFill, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, rimDir, rimCol, diffCol, F0, rough, metallic);

            vec3 R = reflect(-V, mN);
            float NdotV = max(dot(mN, V), 0.0);
            vec3 F_env = F_Schlick(NdotV, F0);

            vec3 envSharp = sampleStudioEnv(R, rough, uLightMode);
            vec3 envBroad = sampleStudioEnv(R, min(0.88, rough * 1.9 + 0.14), uLightMode);
            vec3 envSpec = mix(envSharp, envBroad, 0.32);

            float specAO = clamp(pow(ao, 0.82), 0.15, 1.0);
            lit += envSpec * F_env * specAO * 1.12;

            vec3 envDiff = sampleStudioEnv(mN, 0.94, uLightMode);
            lit += diffCol * envDiff * ao * 0.50;

            lit += emissive;
            col = lit;
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    col *= 0.92;
    col = acesToneMap(col) * 0.90;
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));

    fragColor = vec4(col, 1.0);
}
