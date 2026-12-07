#version 300 es
// Hash without Sine adapted from David Hoskins. See THIRD_PARTY_NOTICES.md.
// Quadratic smin, capsule primitives, tetrahedral SDF normals, and soft shadow
// clearance-to-travel adapted from Inigo Quilez.
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-19-venus-flytrap-interlocking-cilia
//
// Venus Flytrap Interlocking Cilia (Dionaea muscipula)
// ===================================================
// Snap-buckling bilobed carnivorous leaf trap rising on a winged petiole from a damp
// sphagnum-peat bog mound. Opposite marginal cilia carry an exact half-pitch (+0.5)
// angular phase offset so opposing curved teeth weave cleanly past one another without
// intersecting as the lobes snap-buckle from convex-cocked to a concave cage bowl,
// enclosing six tapered mechanosensory trigger hairs on the ruby-crimson lamina.
//
// Standard Uniforms (renders a complete hero frame with uResolution alone):
//   uResolution - viewport dimensions in pixels
//   uTime       - elapsed seconds (3.0 s snap-and-recock loop; hero sampled at t = 1.2)
//   uOpen       - 0.0 = animated snap cycle; 1.0 = wide convex-cocked open state
//   uLightMode  - 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit SSS
//   uCamMode    - 0 = Hero 3/4 view, 1 = ~2.5x Macro interlocking cilia & cavity view

precision highp float;
precision highp int;

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// --- Utility & Procedural Noise (Hoskins Hash without Sine) ---

float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

vec3 sat(vec3 x) {
    return clamp(x, 0.0, 1.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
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

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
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

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = p * 2.07 + vec2(13.7, 29.3);
        a *= 0.5;
    }
    return v;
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

// Organic cellular dots / moss tufts
float cellBumps(vec2 p) {
    vec2 n = floor(p);
    vec2 f = p - n;
    float dMin = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = vec2(hash12(n + g), hash12(n + g + vec2(37.1, 91.7)));
            vec2 r = g + (0.15 + 0.70 * o) - f;
            dMin = min(dMin, dot(r, r));
        }
    }
    return sat(1.0 - sqrt(dMin));
}

// --- SDF Primitives & Smooth Booleans (Inigo Quilez) ---

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = sat(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    return length(pa - ba * h) - r;
}

float sdTaperedCapsule(vec3 p, vec3 a, vec3 b, float r1, float r2, out float hOut) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = sat(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    hOut = h;
    return length(pa - ba * h) - mix(r1, r2, h);
}

// --- Trap Kinematics & Anatomy Constants ---

const vec3  TRAP_CENTER = vec3(0.0, 0.35, 0.04);
const float TRAP_PITCH  = -0.22; // Tilt trap gently upward toward camera
const float LOBE_LZ     = 0.54;
const float LOBE_W0     = 0.49;
const int   CILIA_HALF  = 7;     // 15 cilia per lobe (-7 .. +7)
const float CILIA_SPAN  = 1.08;  // Half-angle span along rim leaving clean apex & basal notches
const float CILIA_DPHI  = (2.0 * CILIA_SPAN) / 14.0;

void getTrapKinematics(out float closure, out float openAng, out float buckle, out float ciliaTilt) {
    float phase = fract(uTime / 3.0 - 0.2);

    // Asymmetric 3.0s snap-and-recock loop:
    // t=0.0 (p=0.00): 0.14 (open, poised)
    // t=1.2 (p=0.20): 0.54 (mid-closure: cilia actively crossing & interlocking)
    // t=2.2 (p=0.37): 0.92 (snapped closed cage)
    // t=3.3..5.7:     smooth hydraulic recock back to 0.14
    float c = 0.14;
    c = mix(c, 0.54, smoothstep(0.02, 0.20, phase));
    c = mix(c, 0.92, smoothstep(0.21, 0.34, phase));
    c = mix(c, 0.14, smoothstep(0.55, 0.95, phase));

    // uOpen = 1.0 cocks lobes wide open (convex-buckled)
    closure = mix(c, 0.0, sat(uOpen));

    // Angle of each lobe chord plane from the vertical midplane (x = 0)
    openAng = mix(1.04, 0.14, closure);

    // Gaussian curvature snap-flip:
    // negative = convex inner crimson dome (cocked open)
    // positive = concave inner crimson cage bowl (snapped shut)
    buckle = mix(-0.48, 1.0, smoothstep(0.14, 0.65, closure));

    // Marginal cilia lean inward relative to the lobe plane to interdigitate across mouth
    ciliaTilt = mix(0.56, 0.92, sat(closure * 1.12));
}

vec3 worldToTrap(vec3 p) {
    vec3 q = p - TRAP_CENTER;
    q.yz *= rot2(TRAP_PITCH);
    return q;
}

// Evaluate one half-trap lobe (side = +1.0 right, -1.0 left), its 15 phase-offset cilia,
// and its 3 inner trigger hairs.
// matCode: 2 = lobe (blends outer green / rim / inner crimson via auxData), 4 = cilia, 5 = trigger hairs
float sdTrapHalf(
    vec3 tp,
    float side,
    float openAng,
    float buckle,
    float ciliaTilt,
    out int matCode,
    out vec4 auxData // x: dOuter, y: uNorm, z: zNorm, w: nRel (lobe) or param 0..1 (cilia/hair)
) {
    // Midrib bows slightly downward at center for organic boat-keel silhouette
    float znMid = clamp(tp.z / LOBE_LZ, -1.2, 1.2);
    float midSag = -0.050 * (1.0 - znMid * znMid);

    // Mirror X into lobe-local positive side (+1 right, -1 left)
    vec3 q = vec3(tp.x * side, tp.y - midSag, tp.z);

    float sa = sin(openAng);
    float ca = cos(openAng);
    float u = q.x * sa + q.y * ca;
    float n = -q.x * ca + q.y * sa;
    float z = q.z;

    float zn = clamp(z / LOBE_LZ, -1.0, 1.0);
    float wMax = max(LOBE_W0 * (1.0 + 0.07 * zn), 0.05);

    // Smooth D-shaped elliptical boundary in (u, z) anchored cleanly inside midrib
    float uScaled = max(u + 0.014, 0.0) / wMax;
    float zScaled = z / LOBE_LZ;
    float rEll = length(vec2(uScaled, zScaled));
    float gradEll = length(vec2(uScaled / wMax, zScaled / LOBE_LZ));
    float dOuter = (rEll - 1.0) / max(gradEll, 0.35);

    if (u < -0.014) {
        dOuter = max(dOuter, -u - 0.022);
        dOuter = max(dOuter, abs(z) - LOBE_LZ);
    }

    float un = sat(u / max(wMax * sqrt(max(1.0 - zn * zn, 0.001)), 0.04));

    // Snap-buckling curved shell surface n_surf(u, z)
    float archZ = max(1.0 - 0.72 * zn * zn, 0.0);
    float archU = sin(PI * un);
    float nSurf = -buckle * 0.130 * archU * archZ;

    // Gradient-normalized shell thickness
    float dNdU = -buckle * 0.130 * (PI / max(wMax, 0.15)) * cos(PI * un) * archZ;
    float nNormFactor = inversesqrt(1.0 + dNdU * dNdU);

    // Rolled nectar rim, scalloped cilia sockets, & radial venation ridges
    float uEdgeFade = smoothstep(0.02, 0.13, u);
    float rimBand = exp(-pow((dOuter + 0.015) / 0.019, 2.0)) * uEdgeFade;

    float phiApprox = atan(z / LOBE_LZ, max(u, 0.02) / LOBE_W0);
    float phaseOffset = (side < 0.0) ? 0.5 : 0.0;
    float veinWave = 0.5 + 0.5 * cos((phiApprox - phaseOffset * CILIA_DPHI) * (TAU / CILIA_DPHI));
    float socketSwell = 0.0038 * pow(veinWave, 2.0) * rimBand * step(abs(phiApprox), CILIA_SPAN + 0.08);
    float halfThick = 0.012 + 0.010 * rimBand + socketSwell;
    float outerVein = 0.0038 * veinWave * smoothstep(0.06, 0.28, u) * smoothstep(0.04, -0.04, dOuter);

    float nRel = (n - nSurf) * nNormFactor;
    float dShellVert = abs(nRel + 0.5 * outerVein) - (halfThick + 0.5 * outerVein);

    vec2 rimVec = vec2(max(dOuter, 0.0), max(dShellVert, 0.0));
    float dLobe = length(rimVec) + min(max(dOuter, dShellVert), 0.0) - 0.002;
    dLobe = max(dLobe, -u - 0.004);

    // --- Interlocking Marginal Cilia (half-pitch phase offset, 3-segment flared roots) ---
    float fIdx = (phiApprox / CILIA_DPHI) - phaseOffset;
    int iCenter = int(clamp(round(fIdx), float(-CILIA_HALF), float(CILIA_HALF)));

    float dCilia = 1e5;
    float bestCiliaT = 0.0;

    for (int k = -1; k <= 1; k++) {
        int idx = clamp(iCenter + k, -CILIA_HALF, CILIA_HALF);
        float phi = (float(idx) + phaseOffset) * CILIA_DPHI;
        if (abs(phi) > CILIA_SPAN + 0.09) continue;

        float cP = cos(phi);
        float sP = sin(phi);
        float zBase = LOBE_LZ * sP;
        float wBase = LOBE_W0 * (1.0 + 0.07 * sP);
        float uBase = wBase * cP;

        vec2 rimN2 = normalize(vec2(cP / max(wBase, 0.1), sP / LOBE_LZ));
        vec3 basePos = vec3(uBase, 0.0, zBase);
        vec3 fwd = normalize(vec3(rimN2.x * cos(ciliaTilt), sin(ciliaTilt), rimN2.y * cos(ciliaTilt)));
        vec3 bendDir = normalize(vec3(-rimN2.x * sin(ciliaTilt), cos(ciliaTilt), -rimN2.y * sin(ciliaTilt)));

        float lenScale = 1.0 - 0.42 * pow(abs(phi) / CILIA_SPAN, 2.0);
        float jitter = (hash11(float(idx) * 19.3 + side * 7.1) - 0.5);
        float cLen = (0.360 + 0.018 * jitter) * lenScale;

        // 3-segment flared-root cilium: broad conical buttress tapering into slender arcing spine
        vec3 pRoot     = basePos - fwd * 0.014;
        vec3 pShoulder = basePos + fwd * (0.18 * cLen) + bendDir * (0.006 * lenScale);
        vec3 pMid      = basePos + fwd * (0.54 * cLen) + bendDir * (0.038 * lenScale);
        vec3 pTip      = basePos + fwd * (0.94 * cLen) + bendDir * (0.110 * lenScale);

        float rRoot = mix(0.025, 0.031, lenScale);
        float rShoulder = 0.0138;
        float rMid = 0.0085;
        float rTip = 0.0018;

        float h1, h2, h3;
        float dSeg1 = sdTaperedCapsule(vec3(u, n, z), pRoot,     pShoulder, rRoot,     rShoulder, h1);
        float dSeg2 = sdTaperedCapsule(vec3(u, n, z), pShoulder, pMid,      rShoulder, rMid,      h2);
        float dSeg3 = sdTaperedCapsule(vec3(u, n, z), pMid,      pTip,      rMid,      rTip,      h3);

        float dOne = min(dSeg1, min(dSeg2, dSeg3));
        if (dOne < dCilia) {
            dCilia = dOne;
            if (dSeg1 <= dSeg2 && dSeg1 <= dSeg3) {
                bestCiliaT = 0.18 * h1;
            } else if (dSeg2 <= dSeg3) {
                bestCiliaT = 0.18 + 0.36 * h2;
            } else {
                bestCiliaT = 0.54 + 0.46 * h3;
            }
        }
    }

    // Smooth organic fillet blending the flared root into the scalloped nectar rim
    float dLobeCilia = smin(dLobe, dCilia, 0.018);

    // --- 3 Mechanosensory Trigger Hairs on Inner Crimson Face ---
    float dHairs = 1e5;
    float bestHairT = 0.0;
    for (int j = 0; j < 3; j++) {
        vec2 hz = (j == 0) ? vec2(0.18, -0.145) :
                  (j == 1) ? vec2(0.18,  0.145) :
                             vec2(0.285, 0.000);
        float hZn = clamp(hz.y / LOBE_LZ, -0.95, 0.95);
        float hW  = LOBE_W0 * (1.0 + 0.07 * hZn) * sqrt(max(1.0 - hZn * hZn, 0.01));
        float hUn = sat(hz.x / max(hW, 0.05));
        float hArchZ = max(1.0 - 0.72 * hZn * hZn, 0.0);
        float hNSurf = -buckle * 0.130 * sin(PI * hUn) * hArchZ;

        vec3 hBase = vec3(hz.x, hNSurf + 0.010, hz.y);
        float localSlope = -buckle * 0.130 * (PI / max(LOBE_W0, 0.2)) * cos(PI * hUn) * hArchZ;
        vec3 hDir = normalize(vec3(-localSlope, 1.0, (j == 2 ? 0.0 : (j == 0 ? -0.07 : 0.07))));
        vec3 hTip = hBase + hDir * 0.115;

        float hParam;
        float dShaft = sdTaperedCapsule(vec3(u, n, z), hBase, hTip, 0.0066, 0.0018, hParam);
        float dPapilla = length(vec3(u, n, z) - hBase) - 0.012;
        float dOneHair = smin(dShaft, dPapilla, 0.004);
        if (dOneHair < dHairs) {
            dHairs = dOneHair;
            bestHairT = hParam;
        }
    }

    float dFinal = min(dLobeCilia, dHairs);
    auxData = vec4(dOuter, un, zn, nRel);

    if (dHairs < dLobeCilia - 0.0005) {
        matCode = 5;
        auxData.w = bestHairT;
    } else if (dCilia < dLobe - 0.002) {
        matCode = 4;
        auxData.w = bestCiliaT;
    } else {
        matCode = 2; // Smoothly blends inner crimson vs outer green in shading via nRel & dOuter
    }

    return dFinal;
}

// Winged petiole + central midrib spine sweeping smoothly from bog mound to trap base
float sdPetioleAndMidrib(vec3 p, vec3 tp) {
    float zn = clamp(tp.z / LOBE_LZ, -1.0, 1.0);
    float midSag = -0.050 * (1.0 - zn * zn);
    vec3 mp = vec3(tp.x, tp.y - midSag, tp.z);
    float rMid = 0.036 * (1.0 - 0.24 * zn * zn) * mix(1.06, 0.62, 0.5 + 0.5 * zn);
    // Smooth tapered midrib extending cleanly past the apex join so no dimple forms at +LOBE_LZ
    float hMid;
    float dMidrib = sdTaperedCapsule(mp, vec3(0.0, -0.003, -LOBE_LZ * 0.98), vec3(0.0, -0.001, LOBE_LZ * 0.98), rMid * 1.05, rMid * 0.72, hMid);

    // Trap attachment point in world space
    vec3 trapBaseLocal = vec3(0.0, -0.006, -LOBE_LZ);
    trapBaseLocal.yz *= rot2(-TRAP_PITCH);
    vec3 pAttach = TRAP_CENTER + trapBaseLocal;

    // Sweeping petiole anchored deep inside the sphagnum mound
    vec3 pBog = vec3(0.0, -0.09, -1.45);
    vec3 pMid = vec3(0.0,  0.08, -0.96);

    vec3 d1 = p - pBog;
    vec3 b1 = pMid - pBog;
    float t1 = sat(dot(d1, b1) / dot(b1, b1));
    vec3 c1 = pBog + b1 * t1;

    vec3 d2 = p - pMid;
    vec3 b2 = pAttach - pMid;
    float t2 = sat(dot(d2, b2) / dot(b2, b2));
    vec3 c2 = pMid + b2 * t2;

    bool useFirst = length(p - c1) < length(p - c2);
    vec3 closest = useFirst ? c1 : c2;
    float sPet = useFirst ? (0.5 * t1) : (0.5 + 0.5 * t2);

    vec3 tang = normalize(useFirst ? b1 : b2);
    vec3 upPet = normalize(cross(vec3(1.0, 0.0, 0.0), tang));
    vec3 qPet = p - closest;
    float px = qPet.x;
    float py = dot(qPet, upPet);
    float pz = dot(qPet, tang);

    // Broad horizontal leaf-like petiole wings tapering smoothly into both bog and trap neck
    float wingEnv = smoothstep(0.05, 0.35, sPet) * (1.0 - 0.72 * smoothstep(0.62, 1.0, sPet));
    float wingW = 0.026 + 0.098 * wingEnv;
    float wingH = 0.012 + 0.013 * exp(-px * px / 0.0014);
    float cupY = 0.022 * pow(sat(abs(px) / max(wingW, 0.02)), 1.5);
    float dWing = length(vec2(max(abs(px) - wingW, 0.0), py - cupY)) - wingH;
    float dEnd = max(0.0, abs(pz) - 0.015);
    float dPetiole = length(vec2(max(dWing, 0.0), dEnd)) + min(max(dWing, dEnd), 0.0);
    dPetiole = max(dPetiole, length(p - closest) - max(wingW, 0.08) - 0.03);

    return smin(dMidrib, dPetiole, 0.032);
}

// Organic damp sphagnum-peat bog mound around y = 0
float getBogHeight(vec2 xz) {
    float h = -0.055;
    vec2 m1 = xz - vec2(-0.04, -0.58);
    h += 0.110 * exp(-dot(m1, m1) / 1.40);
    vec2 m2 = xz - vec2(-0.62, 0.15);
    h += 0.048 * exp(-dot(m2, m2) / 0.45);
    h += 0.038 * (fbm2(xz * 1.35 + vec2(3.1, 7.4)) - 0.5);
    vec2 warp = xz + 0.14 * vec2(fbm2(xz * 2.6), fbm2(xz * 2.6 + vec2(9.2, 4.1)));
    float mossBroad = fbm2(warp * 4.5);
    float mossFibrous = fbm2(warp * 15.0);
    float mossMask = smoothstep(-0.045, 0.045, h);
    h += (0.022 * mossBroad + 0.009 * mossFibrous) * mossMask;
    return h;
}

float mapScene(vec3 p, out int matId, out vec4 auxOut) {
    float hBog = getBogHeight(p.xz);
    float dBog = (p.y - hBog) * 0.72;

    matId = 0;
    auxOut = vec4(0.0);
    float dBest = dBog;

    // Tight bounding sphere skip around trap + winged petiole
    float dBound = length(p - vec3(0.0, 0.34, -0.25)) - 1.48;
    if (dBound > dBest + 0.05) {
        return min(dBest, dBound);
    }

    float closure, openAng, buckle, ciliaTilt;
    getTrapKinematics(closure, openAng, buckle, ciliaTilt);
    vec3 tp = worldToTrap(p);

    float dPet = sdPetioleAndMidrib(p, tp);
    if (dPet < dBest) {
        dBest = dPet;
        matId = 1;
    }

    int matR, matL;
    vec4 auxR, auxL;
    float dR = sdTrapHalf(tp,  1.0, openAng, buckle, ciliaTilt, matR, auxR);
    float dL = sdTrapHalf(tp, -1.0, openAng, buckle, ciliaTilt, matL, auxL);

    float dLobes = min(dR, dL);
    int winLobeMat = (dR < dL) ? matR : matL;
    vec4 winLobeAux = (dR < dL) ? auxR : auxL;

    // Blend lobe bases smoothly into the central midrib
    float dPlant = smin(dPet, dLobes, 0.022);
    if (dPlant < dBest) {
        dBest = dPlant;
        if (dLobes < dPet + 0.008) {
            matId = winLobeMat;
            auxOut = winLobeAux;
        } else {
            matId = 1;
            auxOut = vec4(0.0);
        }
    }

    return dBest;
}

float mapDist(vec3 p) {
    int m;
    vec4 a;
    return mapScene(p, m, a);
}

// Unit-sign tetrahedral SDF normals (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Clearance-to-travel soft shadow (Inigo Quilez), no ph banding
float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0008) return 0.0;
        res = min(res, k * h / t);
        t += max(h * 0.60, 0.015);
        if (t > tMax) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.018 + 0.055 * float(i);
        float d = mapDist(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 2.1 * occ);
}

// Conservative raymarcher with 5-step binary bisection on overshoot
float raymarch(vec3 ro, vec3 rd, float tMax, out int matId, out vec4 auxOut) {
    float t = 0.02;
    matId = -1;
    auxOut = vec4(0.0);

    float prevT = t;

    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        int m;
        vec4 a;
        float d = mapScene(p, m, a);

        if (d < 0.0) {
            float lo = prevT;
            float hi = t;
            for (int b = 0; b < 5; b++) {
                float mid = 0.5 * (lo + hi);
                float dm = mapDist(ro + rd * mid);
                if (dm < 0.0) hi = mid;
                else lo = mid;
            }
            float tHit = 0.5 * (lo + hi);
            mapScene(ro + rd * tHit, matId, auxOut);
            return tHit;
        }

        if (d < 0.0009) {
            matId = m;
            auxOut = a;
            return t;
        }

        prevT = t;
        bool nearTrap = length(p - vec3(0.0, 0.34, -0.25)) < 1.56;
        float stepScale = nearTrap ? 0.45 : 0.68;
        t += max(d * stepScale, 0.0004);
        if (t > tMax) break;
    }
    return -1.0;
}

// --- PBR Microfacet & Tonemapping Helpers ---

float DistributionGGX(float NdotH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float denom = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * denom * denom, 1e-6);
}

float GeometrySchlickGGX(float NdotV, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    return NdotV / max(NdotV * (1.0 - k) + k, 1e-5);
}

float GeometrySmith(float NdotV, float NdotL, float rough) {
    return GeometrySchlickGGX(NdotV, rough) * GeometrySchlickGGX(NdotL, rough);
}

vec3 FresnelSchlick(float cosTheta, vec3 F0) {
    float m = sat(1.0 - cosTheta);
    float m2 = m * m;
    return F0 + (1.0 - F0) * (m2 * m2 * m);
}

// ACES Filmic (Krzysztof Narkowicz)
vec3 acesFilm(vec3 x) {
    float a = 2.51;
    float b = 0.03;
    float c = 2.43;
    float d = 0.59;
    float e = 0.14;
    return sat((x * (a * x + b)) / (x * (c * x + d) + e));
}

// Muted charcoal-olive misty botanical studio backdrop
vec3 evalBackdrop(vec3 rd, vec3 keyDir, vec3 backDir) {
    float grad = sat(rd.y * 0.65 + 0.35);
    vec3 lowCol  = vec3(0.036, 0.048, 0.034);
    vec3 highCol = vec3(0.082, 0.106, 0.076);
    vec3 col = mix(lowCol, highCol, grad);

    float backDot = max(dot(rd, backDir), 0.0);
    float halo = pow(backDot, 4.0) * 0.14;
    if (uLightMode == 3) {
        col += vec3(0.24, 0.17, 0.06) * halo * 1.9;
    } else if (uLightMode == 2) {
        col *= 0.85;
        col += vec3(0.11, 0.12, 0.09) * pow(max(dot(rd, keyDir), 0.0), 5.0);
    } else {
        col += vec3(0.11, 0.14, 0.09) * halo;
    }

    if (uLightMode == 1) {
        col = vec3(0.12 + 0.07 * grad);
    }
    return col;
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);

    // Camera setup:
    // 0 = Hero 3/4 framing full trap, both lobes, all cilia tips, and winged petiole with ~15-20% margins
    // 1 = Macro tight framing onto weaving interlocking cilia, tapered bases on rolled rim, & trigger hairs
    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        ro = vec3(0.58, 0.88, 0.84);
        ta = vec3(-0.01, 0.68, 0.02);
        fl = 2.02;
    } else {
        ro = vec3(1.96, 1.44, 2.50);
        ta = vec3(-0.03, 0.42, -0.18);
        fl = 1.94;
    }

    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    vec3 rd = normalize(uv.x * cu + uv.y * cv + fl * cw);

    // Lighting rig by uLightMode (calibrated for rich linear botanical albedos & zero clipping)
    vec3 keyDir, keyCol, backDir, backCol, skyCol, bounceCol;
    float sssBoost = 1.0;

    if (uLightMode == 1) {
        // Neutral Grayscale clay check
        keyDir    = normalize(vec3(-0.52, 0.80, 0.68));
        keyCol    = vec3(2.20);
        backDir   = normalize(vec3(-0.30, 0.46, -0.84));
        backCol   = vec3(0.70);
        skyCol    = vec3(0.42);
        bounceCol = vec3(0.24);
        sssBoost  = 0.0;
    } else if (uLightMode == 2) {
        // Grazing raking light
        keyDir    = normalize(vec3(-0.88, 0.22, 0.42));
        keyCol    = vec3(2.90, 2.65, 2.20);
        backDir   = normalize(vec3(0.45, 0.32, -0.83));
        backCol   = vec3(0.85, 0.95, 0.72);
        skyCol    = vec3(0.20, 0.26, 0.21);
        bounceCol = vec3(0.12, 0.16, 0.08);
        sssBoost  = 0.80;
    } else if (uLightMode == 3) {
        // Strong warm backlight SSS (translucent chartreuse rims, cilia & ruby glow, no highlight clip)
        keyDir    = normalize(vec3(0.55, 0.72, 0.42));
        keyCol    = vec3(0.95, 0.92, 0.84);
        backDir   = normalize(vec3(-0.26, 0.40, -0.88));
        backCol   = vec3(3.15, 2.40, 1.25);
        skyCol    = vec3(0.22, 0.29, 0.21);
        bounceCol = vec3(0.14, 0.19, 0.09);
        sssBoost  = 2.15;
    } else {
        // Hero 3/4 daylight conservatory lighting
        keyDir    = normalize(vec3(-0.48, 0.82, 0.72));
        keyCol    = vec3(2.35, 2.24, 2.02);
        backDir   = normalize(vec3(-0.32, 0.48, -0.82));
        backCol   = vec3(1.30, 1.22, 0.80);
        skyCol    = vec3(0.30, 0.38, 0.30);
        bounceCol = vec3(0.16, 0.22, 0.09);
        sssBoost  = 1.05;
    }

    int matId;
    vec4 aux;
    float t = raymarch(ro, rd, 9.5, matId, aux);

    vec3 bgCol = evalBackdrop(rd, keyDir, backDir);
    vec3 col = bgCol;

    if (t > 0.0 && matId >= 0) {
        vec3 p = ro + rd * t;
        vec3 N = calcNormal(p);
        vec3 V = -rd;
        bool isGround = (matId == 0);

        // Rich physically grounded linear botanical albedos
        vec3 albedo = vec3(0.52);
        float rough = 0.45;
        vec3 sssTint = vec3(0.28, 0.46, 0.08);
        float sssThick = 0.06;

        if (isGround) {
            vec2 warp = p.xz + 0.12 * vec2(fbm2(p.xz * 2.6), fbm2(p.xz * 2.6 + vec2(9.2, 4.1)));
            float mossMacro = fbm2(warp * 3.6);
            float mossMid   = fbm2(warp * 10.5);
            float mossMicro = fbm2(p.xz * 28.0);
            float hMask = sat((p.y + 0.04) / 0.11);

            vec3 peatDark  = vec3(0.036, 0.026, 0.017);
            vec3 mossOlive = vec3(0.050, 0.095, 0.026);
            vec3 sphagTip  = vec3(0.118, 0.188, 0.044);

            albedo = mix(peatDark, mossOlive, smoothstep(0.18, 0.66, hMask * 0.60 + mossMacro * 0.50));
            albedo = mix(albedo, sphagTip, smoothstep(0.50, 0.88, mossMid * 0.7 + mossMicro * 0.35) * hMask);
            rough = mix(0.48, 0.88, smoothstep(0.25, 0.75, mossMid * 0.6 + mossMicro * 0.4));
            sssThick = 0.0;
        } else if (matId == 1) {
            // Winged green petiole & midrib keel
            float noiseTex = fbm3(p * 18.0);
            albedo = mix(vec3(0.048, 0.185, 0.028), vec3(0.105, 0.265, 0.045), noiseTex);
            rough = 0.36 + 0.10 * noiseTex;
            sssTint = vec3(0.24, 0.46, 0.08);
            sssThick = 0.065;
        } else if (matId == 2) {
            // Smooth continuous transition between outer green epidermis, rolled nectar rim, and inner crimson lamina
            float dRim = aux.x;
            float uNorm = aux.y;
            float zNorm = aux.z;
            float nRel = aux.w;

            float rimMask = smoothstep(-0.070, -0.008, dRim) * smoothstep(0.04, 0.16, uNorm);
            float innerFaceMask = smoothstep(-0.002, 0.006, nRel) * (1.0 - smoothstep(-0.072, -0.020, dRim)) * smoothstep(0.04, 0.14, uNorm);

            // Outer green epidermis with radial venation
            float veinPattern = 0.5 + 0.5 * cos(atan(zNorm, max(uNorm, 0.04)) * 28.0);
            float microTex = fbm3(p * 26.0);
            vec3 outerGreen = mix(vec3(0.040, 0.168, 0.024), vec3(0.095, 0.245, 0.040), 0.55 * veinPattern + 0.45 * microTex);
            vec3 nectarRim  = vec3(0.175, 0.315, 0.052);
            vec3 outerCol   = mix(outerGreen, nectarRim, rimMask * 0.88);
            outerCol = mix(outerCol, vec3(0.125, 0.270, 0.048), (1.0 - smoothstep(0.0, 0.18, uNorm)) * 0.45);

            // Inner deep ruby-carmine anthocyanin digestive zone with radiating veins & gland stippling
            float glandCell = cellBumps(vec2(uNorm, zNorm) * 72.0);
            float blotch = fbm3(p * 12.0);
            float innerVein = 0.5 + 0.5 * cos(atan(zNorm, max(uNorm, 0.04)) * 28.0);
            vec3 deepClaret    = vec3(0.062, 0.002, 0.006);
            vec3 brightCarmine = vec3(0.205, 0.011, 0.018);
            // Deeper anthocyanin near midrib/center, rich carmine across trigger zone
            float radialGlow = smoothstep(0.08, 0.58, uNorm) * (1.0 - 0.35 * smoothstep(0.65, 0.95, uNorm));
            vec3 innerCol = mix(deepClaret, brightCarmine, 0.25 + 0.45 * radialGlow + 0.30 * blotch);
            // Subtle dark-carmine radiating venation on the inner lamina
            innerCol *= mix(0.84, 1.08, innerVein);
            // Crisp dark crimson digestive-gland stippling
            innerCol = mix(innerCol, vec3(0.032, 0.001, 0.003), smoothstep(0.56, 0.90, glandCell) * 0.74);
            // Golden-olive transition into chartreuse allurement band just inside rolled rim
            float rimBlend = smoothstep(-0.086, -0.022, dRim) * smoothstep(0.04, 0.16, uNorm);
            innerCol = mix(innerCol, nectarRim, rimBlend);

            albedo = mix(outerCol, innerCol, innerFaceMask);
            float outerRough = mix(0.36, 0.28, rimMask) + 0.07 * microTex;
            float innerRough = 0.22 - 0.07 * smoothstep(0.65, 0.95, glandCell);
            rough = mix(outerRough, max(innerRough, 0.14), innerFaceMask);

            vec3 outerSSS = mix(vec3(0.20, 0.44, 0.06), vec3(0.42, 0.54, 0.09), rimMask);
            vec3 innerSSS = vec3(0.78, 0.055, 0.055);
            sssTint = mix(outerSSS, innerSSS, innerFaceMask);
            sssThick = mix(mix(0.038, 0.018, rimMask), 0.024, innerFaceMask);
        } else if (matId == 4) {
            // Marginal interlocking cilia (chartreuse socket to luminous lime-amber tip)
            float cT = aux.w;
            vec3 baseCol = vec3(0.165, 0.305, 0.048);
            vec3 tipCol  = vec3(0.295, 0.415, 0.082);
            albedo = mix(baseCol, tipCol, smoothstep(0.15, 0.95, cT));
            rough = mix(0.30, 0.22, cT);
            sssTint = vec3(0.46, 0.60, 0.10);
            sssThick = mix(0.024, 0.009, cT);
        } else {
            // matId == 5: Trigger hairs (pale amber-ivory mechanosensory trichomes)
            float hT = aux.w;
            albedo = mix(vec3(0.24, 0.28, 0.09), vec3(0.52, 0.45, 0.20), smoothstep(0.1, 0.85, hT));
            rough = 0.24;
            sssTint = vec3(0.75, 0.64, 0.24);
            sssThick = 0.010;
        }

        if (uLightMode == 1) {
            albedo = vec3(0.52);
            rough = 0.62;
        }

        vec3 F0 = (uLightMode == 1) ? vec3(0.025) : vec3(0.04);

        vec3 H = normalize(V + keyDir);
        float NdotV = max(dot(N, V), 0.001);
        float NdotL = max(dot(N, keyDir), 0.0);
        float NdotH = max(dot(N, H), 0.0);
        float HdotV = max(dot(H, V), 0.0);

        float shKey = calcSoftShadow(p + N * 0.014, keyDir, 3.2, 16.0);
        float occ = calcAO(p, N);

        float D = DistributionGGX(NdotH, rough);
        float G = GeometrySmith(NdotV, NdotL, rough);
        vec3  F = FresnelSchlick(HdotV, F0);
        vec3  spec = (D * G * F) / max(4.0 * NdotV * NdotL, 0.001);
        vec3  kD = vec3(1.0) - F;

        vec3 Lo = (kD * albedo / PI + spec) * keyCol * NdotL * shKey;

        // Rim / Backlight contribution
        vec3 Hb = normalize(V + backDir);
        float NdotLb = max(dot(N, backDir), 0.0);
        float NdotHb = max(dot(N, Hb), 0.0);
        float shBack = (uLightMode == 3) ? calcSoftShadow(p + N * 0.014, backDir, 2.8, 12.0) : 1.0;
        float Db = DistributionGGX(NdotHb, rough);
        float Gb = GeometrySmith(NdotV, NdotLb, rough);
        vec3  Fb = FresnelSchlick(max(dot(Hb, V), 0.0), F0);
        vec3  specBack = (Db * Gb * Fb) / max(4.0 * NdotV * NdotLb, 0.001);
        Lo += (kD * albedo / PI + specBack) * backCol * NdotLb * shBack * 0.30;

        // Beer-Lambert botanical subsurface scattering
        if (!isGround && sssBoost > 0.0) {
            float transKey  = exp(-sssThick * 30.0) * pow(sat(dot(V, -keyDir + N * 0.45)), 2.2);
            float transBack = exp(-sssThick * 26.0) * pow(sat(dot(V, -backDir + N * 0.40)), 2.0);
            float wrapBack  = sat(0.40 + 0.60 * dot(-N, backDir)) * exp(-sssThick * 32.0);
            vec3 sssContrib = sssTint * (
                keyCol  * (transKey * 0.34) +
                backCol * (transBack * 0.72 + wrapBack * 0.25)
            ) * sssBoost * (0.45 + 0.55 * occ);
            Lo += sssContrib;
        }

        // Hemisphere sky + bog-moss bounce so shadows stay luminous
        float hemi = 0.5 + 0.5 * N.y;
        vec3 ambient = mix(bounceCol, skyCol, hemi) * albedo * (0.38 + 0.62 * occ);
        if (!isGround && uLightMode != 1) {
            float fres = pow(sat(1.0 - NdotV), 4.0);
            ambient += skyCol * fres * 0.12 * occ;
        }

        col = ambient + Lo;

        // Soft misty bog depth blend eliminating any sharp distant ground horizon edge
        float fogT = smoothstep(2.0, 5.2, t);
        col = mix(col, bgCol, fogT);
    }

    // ACES Filmic tonemapping + sRGB gamma
    col = acesFilm(col * 0.88);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
    }

    fragColor = vec4(col, 1.0);
}
