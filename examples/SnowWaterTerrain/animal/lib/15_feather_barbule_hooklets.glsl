#version 300 es
// Feather barbule hooklets (Pennaceous avian vane interlock mechanism)
// Detailed standalone procedural GLSL ES 3.00 study of iridescent fibrous primary
// feather barbs (rami), tapered curved scrolled proximal bow-barbules with cellular
// keratin striations and overhanging dorsal catch rails, and segmented distal
// hook-barbules bearing fine dorsal cilia and exact crossing-aligned curved golden-amber
// J-shaped hamuli (hooklets) clasping underneath each scroll lip.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Material IDs
const float MAT_STAGE    = 0.0;
const float MAT_BARB     = 1.0; // Primary feather barb (ramus) with fibrous iridescent cortex
const float MAT_PROXIMAL = 2.0; // Tapered scrolled proximal bow-barbule (parchment-pearl rail)
const float MAT_DISTAL   = 3.0; // Segmented cellular distal hook-barbule & dorsal cilia
const float MAT_HOOKLET  = 4.0; // Curved translucent amber-gold hooklets (hamuli)

// -----------------------------------------------------------------------------
// Hash & Procedural Noise (David Hoskins)
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    return mix(
        mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
        mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
        f.z
    );
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * noise3(p);
        p = p * 2.05 + vec3(13.1, 7.7, 19.3);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Helpers (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

vec2 sdCapsuleT(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return vec2(length(pa - ba * h) - mix(ra, rb, h), h);
}

// -----------------------------------------------------------------------------
// Aerodynamic Flex & Exact Crisscross Interlock Geometry (3.0s seamless loop)
// -----------------------------------------------------------------------------
const float Z_FRONT    = -0.46;
const float Z_REAR     =  0.46;
const float BARB_PITCH =  0.185;
const float PROX_SLOPE =  0.55; // dx/dz = -0.55
const float DIST_SLOPE =  0.55; // dx/dz = +0.55

float vanePhase() {
    return fract(uTime / 3.0);
}

float vaneArchY(float x) {
    float ph = vanePhase();
    float flex = 0.018 * sin(TAU * ph - x * 1.4);
    return 0.28 + 0.055 * cos(x * 0.78) + flex;
}

float unzipFactor(float x) {
    float ph = vanePhase();
    float wave = 0.5 + 0.5 * sin(TAU * ph - 0.5);
    float openAmt = clamp(uOpen, 0.0, 1.0);
    float edgeLift = smoothstep(0.32 - 1.15 * openAmt, 0.98 - 0.45 * openAmt, x);
    return clamp(edgeLift * (0.45 + 0.55 * openAmt) + 0.06 * wave * smoothstep(-0.3, 0.9, x), 0.0, 1.0);
}

float proximalRailY(float x, float z, float uz) {
    float zStart = Z_REAR + 0.030 * uz;
    float zEnd   = -0.26;
    float s = clamp((zStart - z) / (zStart - zEnd), 0.0, 1.0);
    float yBase = vaneArchY(x) - 0.044 + 0.026 * sin(s * PI * 0.88) - 0.012 * uz * s;
    float bladeH = mix(0.050, 0.022, smoothstep(0.05, 0.96, s));
    return yBase + bladeH + 0.003;
}

// -----------------------------------------------------------------------------
// 1. Sculpted Fibrous Primary Feather Barbs (Rami)
//    Teardrop dorsal keel, fine longitudinal keratin cortex fibrils, and sculpted
//    basal barbule attachment sockets along the inner wall.
// -----------------------------------------------------------------------------
vec3 sdPrimaryBarbs(vec3 p) {
    float ph = vanePhase();
    float openAmt = clamp(uOpen, 0.0, 1.0);
    float shearX = 0.022 * sin(TAU * ph);

    float dBest = 1e5;
    float aux = 0.0;

    for (int bi = 0; bi < 2; bi++) {
        float side = (bi == 0) ? -1.0 : 1.0;
        float uz = unzipFactor(p.x);
        float bz = side * (0.48 + 0.045 * uz * (0.45 + 0.55 * openAmt))
                 + 0.020 * sin(p.x * 0.9 + side * 0.4);
        float by = vaneArchY(p.x) + ((bi == 0) ? 0.006 : -0.014);

        vec3 q = vec3(p.x + ((bi == 0) ? shearX : -shearX), p.y - by, p.z - bz);
        float yNorm = clamp(q.y / 0.11, -1.0, 1.0);
        // Sculpted blade-like ramus with crisper dorsal keratin keel crest
        float rx = mix(0.052, 0.022, smoothstep(-0.65, 0.95, yNorm));
        vec2 e = vec2(q.z / rx, q.y / 0.098);
        float dCross = (length(e) - 1.0) * min(rx, 0.098);

        // Multi-scale longitudinal keratin cortex micro-fluting + fibrous striations
        // (faded smoothly at extreme dorsal/ventral crests so zero detached contour threads form)
        float crestFade = smoothstep(0.92, 0.50, abs(yNorm));
        float stria = (sin(q.y * 165.0 + q.z * 70.0 + p.x * 2.5) * 0.0014
                    + sin(q.y * 340.0 - q.z * 110.0) * 0.0005) * crestFade;
        // Raised periodic attachment bosses where barbules root into the ramus wall
        float nodeWave = 0.5 + 0.5 * cos((p.x + ((bi == 0) ? 0.0 : 0.09)) * (TAU / BARB_PITCH));
        float attach = 0.0048 * pow(nodeWave, 2.0) * exp(-((q.y - 0.018) * (q.y - 0.018)) / (0.032 * 0.032));

        float dBarb = dCross + stria - attach;
        dBarb = smax(dBarb, abs(p.x) - 1.65, 0.04);

        if (dBarb < dBest) {
            dBest = dBarb;
            aux = clamp(yNorm * 0.5 + 0.5, 0.0, 1.0);
        }
    }
    return vec3(dBest * 0.80, MAT_BARB, aux);
}

// -----------------------------------------------------------------------------
// 2. Tapered Curved Scrolled Proximal Bow-Barbules (catch rails)
//    Organic curved leaf-tapered ends (no blunt rectangular cuts!), crisp cellular
//    keratin transverse joints, and a deeply sculpted overhanging C-scroll catch rail!
// -----------------------------------------------------------------------------
vec3 sdProximalBarbule(vec3 p, float idx) {
    float xRoot = idx * BARB_PITCH;
    float uz = unzipFactor(xRoot);
    float zStart = Z_REAR + 0.030 * uz;
    float zEnd   = -0.26;

    float s = clamp((zStart - p.z) / (zStart - zEnd), 0.0, 1.0);
    float xCenter = xRoot + (zStart - p.z) * PROX_SLOPE;
    float yBase = vaneArchY(xCenter) - 0.044 + 0.026 * sin(s * PI * 0.88) - 0.012 * uz * s;

    float dx = p.x - xCenter;
    float dy = p.y - yBase;
    if (abs(dx) > 0.11 || abs(dy) > 0.12 || p.z < zEnd - 0.06 || p.z > zStart + 0.06) {
        return vec3(length(vec3(
            max(abs(dx) - 0.055, 0.0),
            max(abs(dy) - 0.065, 0.0),
            max(max(zEnd - p.z, p.z - zStart), 0.0)
        )) + 0.02, MAT_PROXIMAL, 0.0);
    }

    float invLen = inversesqrt(1.0 + PROX_SLOPE * PROX_SLOPE);
    float lat = dx * invLen;

    // Graceful organic taper toward the free tip (s -> 1) so ends look like real feather lamellae!
    float tipTaper = smoothstep(1.02, 0.72, s);
    float bladeH = mix(0.050, 0.022, smoothstep(0.05, 0.96, s)) * mix(0.45, 1.0, tipTaper);
    float thick  = mix(0.0068, 0.0040, s);

    // Curved C-scroll bow profile overhanging cleanly at lat = +0.022
    float yFrac = clamp((dy + bladeH) / max(2.0 * bladeH, 0.01), 0.0, 1.0);
    float scrollCurve = 0.017 * yFrac * yFrac;
    float bowLat = lat - scrollCurve;

    // Curved organic tip termination instead of a flat vertical chop
    float curvedEnd = zEnd + 0.042 * (1.0 - yFrac) * (1.0 - yFrac);
    float dEnds = max(p.z - zStart, curvedEnd - p.z);

    float dBlade = max(abs(bowLat) - thick, abs(dy) - bladeH);
    dBlade = smax(dBlade, dEnds, 0.012);

    // Rolled cylindrical overhanging dorsal catch rail at lat = +0.022
    vec2 railOff = vec2(lat - 0.022, dy - (bladeH + 0.003));
    float railR  = mix(0.0120, 0.0082, smoothstep(0.1, 0.95, s)) * mix(0.55, 1.0, tipTaper);
    float dRail  = length(railOff) - railR;
    dRail = smax(dRail, dEnds + 0.008, 0.009);

    // Crisp cellular keratin segmentation grooves + fine longitudinal trough striae!
    float cellNode = 0.0014 * sin(s * 54.0);
    float longStria = 0.0008 * sin(yFrac * 24.0);
    float dProx = smin(dBlade, dRail, 0.0048) + cellNode + longStria;

    float railMask = smoothstep(0.020, 0.0, length(railOff) - railR);
    float segHighlight = 0.5 + 0.5 * sin(s * 54.0);
    return vec3(dProx * 0.90, MAT_PROXIMAL, clamp(0.22 * segHighlight + 0.78 * railMask, 0.0, 1.0));
}

// -----------------------------------------------------------------------------
// 3. Segmented Distal Hook-Barbules + Dorsal Cilia + Sleek Curved J-Hooklets!
// -----------------------------------------------------------------------------
vec3 sdDistalBarbuleWithHooklets(vec3 p, float idx) {
    float ph = vanePhase();
    float shear = 0.026 * sin(TAU * ph);
    float xRoot = idx * BARB_PITCH + shear;
    float uz = unzipFactor(xRoot);

    float zStart = Z_FRONT - 0.025 * uz;
    float zEnd   = 0.34;
    float s = clamp((p.z - zStart) / (zEnd - zStart), 0.0, 1.0);

    float xCenter = xRoot + (p.z - zStart) * DIST_SLOPE;
    float liftY = 0.050 * uz * smoothstep(0.12, 0.85, s);
    float yCenter = vaneArchY(xCenter) + 0.044 + 0.016 * sin(s * PI * 0.85) - 0.010 * s + liftY;

    float dx = p.x - xCenter;
    float dy = p.y - yCenter;
    if (abs(dx) > 0.14 || dy > 0.10 || dy < -0.15 || p.z < zStart - 0.07 || p.z > zEnd + 0.07) {
        vec3 boxD = vec3(
            max(abs(dx) - 0.075, 0.0),
            max(max(dy - 0.065, -0.12 - dy), 0.0),
            max(max(zStart - p.z, p.z - zEnd), 0.0)
        );
        return vec3(length(boxD) + 0.02, MAT_DISTAL, 0.0);
    }

    float invLen = inversesqrt(1.0 + DIST_SLOPE * DIST_SLOPE);
    float lat = dx * invLen;

    // Segmented pennulum shaft: wider sculpted basal blade tapering into jointed cellular rod!
    float hBlade = mix(0.028, 0.0095, smoothstep(0.0, 0.65, s));
    float wBlade = mix(0.0095, 0.0068, smoothstep(0.0, 0.88, s));
    // Distinct cellular keratin nodes (bamboo-like imbricated avian barbule joints!)
    float cellWave = pow(0.5 + 0.5 * cos(s * 16.0 * TAU), 4.0);
    float nodeFlare = 1.0 + 0.22 * cellWave * smoothstep(0.12, 0.90, s);
    vec2 shaftE = vec2(lat / (wBlade * nodeFlare), dy / (hBlade * nodeFlare));
    float dShaft = (length(shaftE) - 1.0) * min(wBlade, hBlade);

    // Fine sculpted dorsal cilia barbs projecting gracefully up-and-forward from cellular nodes!
    float ciliaPulse = pow(max(0.0, sin((s * 16.0 - dy * 14.0) * TAU)), 6.0);
    float ciliaEnv = smoothstep(0.22, 0.88, s) * smoothstep(-0.002, 0.014, dy) * smoothstep(0.032, 0.012, dy);
    dShaft -= 0.0042 * ciliaPulse * ciliaEnv;
    // Longitudinal keratin micro-striations
    dShaft += 0.0007 * sin(dy * 240.0 + lat * 200.0);

    float dEnds = max(zStart - p.z, p.z - zEnd);
    dShaft = smax(dShaft, dEnds, 0.008);

    float dBest = dShaft;
    float matBest = MAT_DISTAL;
    float auxBest = clamp(s * 0.65 + cellWave * 0.35, 0.0, 1.0);

    // -------------------------------------------------------------------------
    // Sleek, Tapered, Crossing-Aligned Curved J-Shaped Hooklets (Hamuli)!
    // -------------------------------------------------------------------------
    if (dy < 0.024 && p.z > -0.28 && p.z < 0.34) {
        float dHooks = 1e5;
        float hookAux = 0.0;

        float jEst = floor(((xRoot + (p.z - zStart) * DIST_SLOPE) - (Z_REAR - p.z) * PROX_SLOPE) / BARB_PITCH + 0.5);

        for (int hj = -1; hj <= 1; hj++) {
            float jp = jEst + float(hj);
            float uzP = unzipFactor(jp * BARB_PITCH);
            float zPStart = Z_REAR + 0.030 * uzP;
            float zCross = (jp * BARB_PITCH + zPStart * PROX_SLOPE - xRoot + zStart * DIST_SLOPE) / (PROX_SLOPE + DIST_SLOPE);

            if (zCross < -0.22 || zCross > 0.28) continue;

            float sc = clamp((zCross - zStart) / (zEnd - zStart), 0.0, 1.0);
            float xCross = xRoot + (zCross - zStart) * DIST_SLOPE;
            float yDistCross = vaneArchY(xCross) + 0.044 + 0.016 * sin(sc * PI * 0.85) - 0.010 * sc
                             + 0.050 * uz * smoothstep(0.12, 0.85, sc);
            float yRailCross = proximalRailY(xCross, zCross, uzP);

            vec3 hp = p - vec3(xCross, yDistCross, zCross);
            if (dot(hp, hp) > 0.020) continue;

            vec2 railN = normalize(vec2(1.0, PROX_SLOPE));
            vec2 railT = vec2(-railN.y, railN.x);
            vec3 qh = vec3(dot(hp.xz, railN), hp.y, dot(hp.xz, railT));

            float drop = clamp((yDistCross - yRailCross) + 0.014, 0.036, 0.064);
            float openCurl = 0.007 * uz;

            // Sleeker, sharper, organically tapered claw-hooklet wrapping cleanly under the scroll rail!
            vec3 h0 = vec3( 0.005, -0.003,  0.000);
            vec3 h1 = vec3( 0.033, -drop * 0.34, 0.002);
            vec3 h2 = vec3( 0.039 + openCurl, -drop * 0.86, 0.003);
            vec3 h3 = vec3( 0.024 + openCurl * 0.5, -drop * 1.12, 0.003);
            vec3 h4 = vec3( 0.013, -drop * 0.84, 0.002);

            vec2 c0 = sdCapsuleT(qh, h0, h1, 0.0078, 0.0064);
            vec2 c1 = sdCapsuleT(qh, h1, h2, 0.0064, 0.0054);
            vec2 c2 = sdCapsuleT(qh, h2, h3, 0.0054, 0.0042);
            vec2 c3 = sdCapsuleT(qh, h3, h4, 0.0042, 0.0022);

            float dh = smin(smin(c0.x, c1.x, 0.0038), smin(c2.x, c3.x, 0.0038), 0.0038);
            float tH = c0.y * 0.25;
            float dm = c0.x;
            if (c1.x < dm) { dm = c1.x; tH = 0.25 + c1.y * 0.25; }
            if (c2.x < dm) { dm = c2.x; tH = 0.50 + c2.y * 0.25; }
            if (c3.x < dm) { dm = c3.x; tH = 0.75 + c3.y * 0.25; }

            if (dh < dHooks) {
                dHooks = dh;
                hookAux = tH;
            }
        }

        float dJoin = smin(dBest, dHooks, 0.0042);
        if (dHooks < dBest + 0.002) {
            dBest = dJoin;
            matBest = MAT_HOOKLET;
            auxBest = hookAux;
        } else {
            dBest = dJoin;
        }
    }

    return vec3(dBest * 0.90, matBest, auxBest);
}

// -----------------------------------------------------------------------------
// Complete Feather Vane Interlock Hero SDF
// -----------------------------------------------------------------------------
vec3 mapHeroFull(vec3 p) {
    if (abs(p.x) > 1.85 || abs(p.z) > 0.75 || p.y > 0.62 || p.y < 0.04) {
        vec3 q = max(abs(p - vec3(0.0, 0.29, 0.0)) - vec3(1.70, 0.26, 0.62), 0.0);
        return vec3(length(q) + 0.04, MAT_BARB, 0.0);
    }

    vec3 best = sdPrimaryBarbs(p);

    float xProxEst = p.x - (Z_REAR - p.z) * PROX_SLOPE;
    float fProx = floor(xProxEst / BARB_PITCH + 0.5);
    for (int k = 0; k < 3; k++) {
        float off = (k == 0) ? 0.0 : ((k == 1) ? -1.0 : 1.0);
        float idx = fProx + off;
        if (idx < -10.0 || idx > 10.0) continue;
        vec3 sp = sdProximalBarbule(p, idx);
        if (sp.x < best.x) best = sp;
    }

    float ph = vanePhase();
    float shear = 0.026 * sin(TAU * ph);
    float xDistEst = p.x - (p.z - Z_FRONT) * DIST_SLOPE - shear;
    float fDist = floor(xDistEst / BARB_PITCH + 0.5);
    for (int k = 0; k < 3; k++) {
        float off = (k == 0) ? 0.0 : ((k == 1) ? -1.0 : 1.0);
        float idx = fDist + off;
        if (idx < -10.0 || idx > 10.0) continue;
        vec3 sd = sdDistalBarbuleWithHooklets(p, idx);
        if (sd.x < best.x) best = sd;
    }

    return best;
}

float mapHero(vec3 p) {
    return mapHeroFull(p).x;
}

float mapFloor(vec3 p) {
    return p.y + 0.02;
}

float mapScene(vec3 p) {
    return min(mapFloor(p), mapHero(p));
}

// -----------------------------------------------------------------------------
// Unit-Weight Tetrahedral Normals (Quilez)
// -----------------------------------------------------------------------------
vec3 calcNormalHero(vec3 p) {
    const float h = 0.00038;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * h) +
        k.yyx * mapHero(p + k.yyx * h) +
        k.yxy * mapHero(p + k.yxy * h) +
        k.xxx * mapHero(p + k.xxx * h)
    );
}

float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.015;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        t += max(h, 0.0085);
        if (res < 0.01 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.006 + 0.022 * float(i * i) / 25.0;
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.16, 1.0);
}

// -----------------------------------------------------------------------------
// Dark-Field Museum Microscopy Studio Lighting & PBR Shading
// -----------------------------------------------------------------------------
vec3 evalEnv(vec3 rd, int lightMode) {
    float y = clamp(rd.y, -1.0, 1.0);
    vec3 lowCol  = vec3(0.024, 0.028, 0.038);
    vec3 midCol  = vec3(0.058, 0.066, 0.084);
    vec3 highCol = vec3(0.125, 0.138, 0.168);

    if (lightMode == 1) {
        lowCol  = vec3(0.056);
        midCol  = vec3(0.122);
        highCol = vec3(0.210);
    } else if (lightMode == 2) {
        lowCol  = vec3(0.022, 0.026, 0.036);
        midCol  = vec3(0.050, 0.058, 0.074);
        highCol = vec3(0.105, 0.118, 0.144);
    } else if (lightMode == 3) {
        lowCol  = vec3(0.032, 0.036, 0.046);
        midCol  = vec3(0.076, 0.084, 0.102);
        highCol = vec3(0.158, 0.168, 0.194);
    }

    vec3 env = mix(lowCol, midCol, smoothstep(-0.25, 0.22, y));
    env = mix(env, highCol, smoothstep(0.20, 0.85, y));

    vec3 keyDir = (lightMode == 2) ? normalize(vec3(-0.92, 0.18,  0.34))
                : (lightMode == 3) ? normalize(vec3( 0.06, 0.30,  0.95))
                :                    normalize(vec3(-0.52, 0.68,  0.50));
    vec3 fillDir = normalize(vec3(0.75, 0.45, -0.48));
    vec3 rimDir  = normalize(vec3(0.18, 0.36,  0.91));

    vec3 keyTint  = (lightMode == 1) ? vec3(1.0) : vec3(1.06, 0.98, 0.85);
    vec3 fillTint = (lightMode == 1) ? vec3(0.84) : vec3(0.70, 0.84, 1.04);
    vec3 rimTint  = (lightMode == 1) ? vec3(0.95) : vec3(1.10, 0.90, 0.66);

    env += smoothstep(0.84, 0.97, dot(rd, keyDir))  * 0.92 * keyTint;
    env += smoothstep(0.76, 0.95, dot(rd, fillDir)) * 0.36 * fillTint;
    env += smoothstep(0.84, 0.97, dot(rd, rimDir))  * ((lightMode == 3) ? 1.40 : 0.72) * rimTint;
    return env;
}

float D_GGX(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    return (NoV / (NoV * (1.0 - k) + k)) * (NoL / (NoL * (1.0 - k) + k));
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float f = clamp(1.0 - cosTheta, 0.0, 1.0);
    float f2 = f * f;
    return F0 + (1.0 - F0) * (f2 * f2 * f);
}

vec3 keratinIridescence(float NoV, float phaseShift) {
    float t = clamp(NoV, 0.0, 1.0);
    float ang = 2.8 * (1.0 - t) + phaseShift;
    return 0.5 + 0.5 * cos(vec3(0.0, 2.05, 4.15) + ang);
}

vec3 shadeLight(
    vec3 N, vec3 V, vec3 L, vec3 lightCol,
    vec3 albedo, float rough, vec3 F0,
    float sssAmt, vec3 sssTint,
    float clearcoat, float ccRough
) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float D = D_GGX(NoH, rough);
    float G = G_SchlickGGX(NoV, NoL, rough);
    vec3  F = F_Schlick(VoH, F0);
    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;
    vec3 outCol = (diff + spec) * NoL * lightCol;

    if (clearcoat > 0.001) {
        float Dc = D_GGX(NoH, ccRough);
        float Gc = G_SchlickGGX(NoV, NoL, ccRough);
        float fc = clamp(1.0 - VoH, 0.0, 1.0);
        float Fc = 0.04 + 0.96 * (fc * fc * fc * fc * fc);
        outCol += vec3((Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4)) * clearcoat * NoL * lightCol;
    }

    if (sssAmt > 0.001) {
        float wrap = clamp((dot(N, L) + 0.58) / 1.58, 0.0, 1.0);
        float back = clamp(dot(V, -L) * 0.5 + 0.5, 0.0, 1.0);
        back = back * back * sqrt(back);
        outCol += sssTint * sssAmt * (wrap * 0.42 + back * 0.96) * lightCol;
    }
    return outCol;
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
// Single Pixel Sample
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 uv) {
    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro focused tightly on the segmented amber distal hook-barbules,
        // fine dorsal cilia, and curved golden hamuli clasping around scrolled parchment rails!
        ro = vec3( 0.36, 0.56, -0.34);
        ta = vec3(-0.02, 0.30,  0.04);
        focal = 2.24;
    } else {
        ro = vec3( 0.36, 1.18, -1.48);
        ta = vec3( 0.04, 0.28,  0.00);
        focal = 1.85;
    }

    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    vec3 rd = normalize(cu * uv.x + cv * uv.y + cw * focal);

    float t = 0.0;
    float tPrev = 0.0;
    float tMax = 11.0;
    bool hit = false;

    for (int i = 0; i < 165; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        float hitEps = 0.00036 * (1.0 + t * 0.22);
        if (d < hitEps) {
            if (d < 0.0 && i > 0) {
                float a = tPrev;
                float b = t;
                for (int j = 0; j < 4; j++) {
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
        t += clamp(d * 0.56, 0.00018, 0.20);
        if (t > tMax) break;
    }

    vec3 col = evalEnv(rd, uLightMode) * 0.78;

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 hInfo = mapHeroFull(p);
        float dHero = hInfo.x;
        float dFloor = mapFloor(p);
        bool isFloor = (dFloor <= dHero + 0.001);

        vec3 N = isFloor ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;
        float matId = isFloor ? MAT_STAGE : hInfo.y;
        float aux   = isFloor ? 0.0 : hInfo.z;
        float NoV   = max(dot(N, V), 0.0);

        vec3 albedo = vec3(0.45);
        float rough = 0.45;
        vec3 F0 = vec3(0.045);
        float clearcoat = 0.0;
        float ccRough = 0.14;
        float sssAmt = 0.0;
        vec3 sssTint = vec3(0.0);

        if (matId == MAT_STAGE) {
            float grain = fbm3(p * 14.0);
            float rad = smoothstep(3.0, 0.25, length(p.xz));
            vec3 baseSt = mix(vec3(0.036, 0.040, 0.052), vec3(0.092, 0.098, 0.116), rad);
            albedo = baseSt * (0.94 + 0.12 * grain);
            rough = 0.80 + 0.08 * grain;
            F0 = vec3(0.026);
        } else if (matId == MAT_BARB) {
            // Fibrous kingfisher-indigo & bronze-emerald iridescent primary feather barb!
            float fibril = noise3(vec3(p.x * 36.0, p.y * 145.0, p.z * 145.0));
            vec3 iri = keratinIridescence(NoV, 2.3 + 0.5 * p.x);
            vec3 bronzeUmber = vec3(0.14, 0.09, 0.06);
            vec3 deepKing    = vec3(0.04, 0.10, 0.17);
            vec3 ridgeCol = mix(bronzeUmber, deepKing, smoothstep(0.15, 0.82, aux));
            albedo = mix(ridgeCol, ridgeCol * 0.62 + iri * vec3(0.08, 0.24, 0.34), 0.44) * (0.84 + 0.28 * fibril);
            rough = 0.28 + 0.12 * fibril;
            F0 = vec3(0.052, 0.064, 0.076);
            clearcoat = 0.34;
            ccRough = 0.14;
            sssAmt = 0.08;
            sssTint = vec3(0.26, 0.40, 0.50);
        } else if (matId == MAT_PROXIMAL) {
            // Translucent warm smoked-parchment & mother-of-pearl proximal scroll rail!
            float stria = noise3(vec3(p.x * 85.0, p.y * 120.0, p.z * 85.0));
            vec3 bladeCol = vec3(0.28, 0.25, 0.23);
            vec3 railCol  = vec3(0.62, 0.57, 0.49);
            albedo = mix(bladeCol, railCol, aux) * (0.88 + 0.20 * stria);
            rough = 0.36;
            F0 = vec3(0.044);
            clearcoat = 0.24;
            ccRough = 0.16;
            sssAmt = 0.40;
            sssTint = vec3(0.80, 0.72, 0.58);
        } else if (matId == MAT_DISTAL) {
            // Segmented tortoiseshell-bronze to translucent honey-amber distal barbule!
            float stria = noise3(p * 92.0);
            vec3 nodeDark = vec3(0.24, 0.11, 0.045);
            vec3 shaftAmb = vec3(0.56, 0.30, 0.10);
            albedo = mix(shaftAmb, nodeDark, smoothstep(0.58, 0.94, aux) * 0.65) * (0.88 + 0.22 * stria);
            rough = 0.26;
            F0 = vec3(0.052);
            clearcoat = 0.40;
            ccRough = 0.11;
            sssAmt = 0.54;
            sssTint = vec3(0.92, 0.56, 0.18);
        } else {
            // MAT_HOOKLET: Glowing translucent honey-gold curved hamuli claws!
            vec3 rootBrown = vec3(0.54, 0.26, 0.07);
            vec3 tipHoney  = vec3(0.94, 0.64, 0.18);
            albedo = mix(rootBrown, tipHoney, smoothstep(0.10, 0.88, aux));
            rough = 0.18;
            F0 = vec3(0.058);
            clearcoat = 0.54;
            ccRough = 0.08;
            sssAmt = 0.82;
            sssTint = vec3(1.00, 0.72, 0.22);
        }

        if (uLightMode == 1) {
            float gLum = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(gLum);
            F0 = vec3(0.044);
            sssTint = vec3(gLum * 0.85);
            sssAmt *= 0.28;
        }

        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.52, 0.68,  0.50));
            fillDir = normalize(vec3( 0.75, 0.45, -0.48));
            rimDir  = normalize(vec3( 0.18, 0.36,  0.91));
            keyCol  = vec3(2.85);
            fillCol = vec3(0.74);
            rimCol  = vec3(1.15);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.18,  0.34));
            fillDir = normalize(vec3( 0.76, 0.32, -0.56));
            rimDir  = normalize(vec3( 0.15, 0.28,  0.95));
            keyCol  = vec3(3.45, 3.05, 2.50);
            fillCol = vec3(0.46, 0.56, 0.72);
            rimCol  = vec3(1.12, 1.00, 0.84);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3( 0.06, 0.30,  0.95));
            fillDir = normalize(vec3(-0.55, 0.56, -0.62));
            rimDir  = normalize(vec3( 0.30, 0.38,  0.87));
            keyCol  = vec3(3.95, 3.55, 2.85);
            fillCol = vec3(0.56, 0.70, 0.90);
            rimCol  = vec3(1.95, 1.62, 1.18);
        } else {
            keyDir  = normalize(vec3(-0.52, 0.68,  0.50));
            fillDir = normalize(vec3( 0.75, 0.45, -0.48));
            rimDir  = normalize(vec3( 0.18, 0.36,  0.91));
            keyCol  = vec3(3.15, 2.94, 2.60);
            fillCol = vec3(0.60, 0.76, 0.96);
            rimCol  = vec3(1.48, 1.28, 0.98);
        }

        float sh = calcSoftShadow(p + N * 0.008, keyDir, 2.6, 14.0);
        float ao = calcAO(p, N);

        vec3 lit = vec3(0.0);
        lit += shadeLight(N, V, keyDir,  keyCol * mix(0.16, 1.0, sh), albedo, rough, F0, sssAmt, sssTint, clearcoat, ccRough);
        lit += shadeLight(N, V, fillDir, fillCol * ao, albedo, rough, F0, sssAmt * 0.45, sssTint, clearcoat * 0.5, ccRough);
        lit += shadeLight(N, V, rimDir,  rimCol * (0.45 + 0.55 * ao), albedo, rough, F0, sssAmt * 1.15, sssTint, clearcoat, ccRough);

        vec3 R = reflect(-V, N);
        vec3 envDiff = evalEnv(N, uLightMode);
        vec3 envSpec = evalEnv(R, uLightMode);
        vec3 Fv = F_Schlick(NoV, F0);
        lit += (1.0 - Fv) * albedo * envDiff * 0.40 * ao;
        lit += Fv * envSpec * (1.0 - rough * 0.72) * 0.50 * ao;

        float fog = 1.0 - exp(-0.025 * t * t);
        col = mix(lit, evalEnv(rd, uLightMode) * 0.78, clamp(fog, 0.0, 0.86));
    }
    return col;
}

void main() {
    float minRes = min(uResolution.x, uResolution.y);
    vec2 baseUv = (gl_FragCoord.xy - 0.5 * uResolution) / minRes;
    float px = 1.0 / minRes;

    vec3 col = 0.5 * (
        renderSample(baseUv + vec2(-0.28, -0.18) * px) +
        renderSample(baseUv + vec2( 0.28,  0.18) * px)
    );

    col *= 1.06;
    col = acesToneMap(col);
    float vig = 1.0 - 0.14 * dot(baseUv, baseUv);
    col *= clamp(vig, 0.78, 1.0);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
