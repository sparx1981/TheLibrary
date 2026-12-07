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
// 15_red_cabbage_folded_section.glsl
// Red Cabbage (Brassica oleracea var. capitata f. rubra) Folded Cross-Section:
// Tapered Ivory Meristematic Core Stalk, Seamless Phyllotactic Spiral of
// Buckled & S-Folded Concentric Leaf Laminations, Thickened Basal White
// Vascular Petioles Merging Organically Into Triple-Banded Aubergine/Magenta/
// Ivory Cut Blades, Carved 3D Inter-Leaf Crevices, and Waxy Blue-Bloom Outer Dome
// ============================================================================

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
const float MAX_DIST = 14.0;
const float SURF_EPS = 0.00048;

const int MAT_BENCH   = 0;
const int MAT_CABBAGE = 1;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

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
        p = m * p * 2.03 + vec3(6.7, 11.2, 4.3);
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// Math & SDF Helpers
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

// ----------------------------------------------------------------------------
// Red Cabbage Anatomy: Tapered Core & Seamless Buckled Folded Leaf Labyrinth
// ----------------------------------------------------------------------------

struct CabbageAnatomy {
    float d;
    float cutMask;      // 0 on outer waxy uncut leaves, 1 on sliced cross-section face
    float coreMask;     // 1 on dense creamy-ivory tapered central stalk core
    float creviceDepth; // 1 deep inside dark-violet inter-leaf air gap
    float pithBand;     // 1 along bright ivory-lavender vascular mesophyll core of each leaf
    float magentaBand;  // 1 along vivid anthocyanin magenta epidermis transition
    float outerVein;    // raised pale vascular veins on outer uncut cupped leaves
    float leafId;       // subtle per-whorl purple hue variation
};

// Tapered central meristematic cabbage stalk core SDF in 2D cross-section
float sdCabbageCore(vec2 xy) {
    float yNorm = clamp((xy.y + 0.60) / 0.68, 0.0, 1.0);
    // Natural conical stalk base with organic petiole attachment undulations along flanks
    float halfW = mix(0.145, 0.015, pow(yNorm, 0.80)) + 0.016 * sin(yNorm * PI * 3.5);
    float smoothX = sqrt(xy.x * xy.x + 0.0005);
    float dSide = smoothX - halfW;
    float dTop  = xy.y - 0.06;
    float dBot  = -0.62 - xy.y;
    float wobble = (fbm3(vec3(xy * 11.0, 1.3)) - 0.5) * 0.025;
    return smax(dSide, max(dTop, dBot), 0.040) + wobble;
}

void evalFoldedCrossSection(vec2 xy, out float reliefZ, inout CabbageAnatomy a) {
    float openAmt = clamp(uOpen, 0.0, 1.0);

    // 1) CENTRAL MERISTEMATIC CORE STALK
    float dCore = sdCabbageCore(xy);
    a.coreMask = 1.0 - smoothstep(-0.008, 0.018, dCore);

    // 2) SEAMLESS CONCENTRIC BUCKLED & S-FOLDED LEAF LAMINATIONS
    vec2 heartCenter = vec2(0.0, 0.09);
    float rHead = length(xy * vec2(0.96, 1.04));

    // Buckling envelope: dramatic labyrinthine S-folds & mushroom lobes in the mid-crown,
    // smoothly conforming to the spherical outer rind and the rigid tapered central core!
    float coreProx = smoothstep(0.01, 0.14, max(dCore, 0.0));
    float rimFade  = 1.0 - smoothstep(0.45, 0.60, rHead);
    float crownBoost = mix(0.72, 1.18, smoothstep(-0.25, 0.35, xy.y));
    float midEnv = coreProx * rimFade * crownBoost;

    // Two-stage nested curl-like domain warp with variable-amplitude crown buckling for lush organic cabbage lobes!
    vec2 w1 = vec2(
        fbm3(vec3(xy * 3.8 + vec2(1.7, 3.2), 0.9)) - 0.5,
        fbm3(vec3(xy * 3.8 + vec2(6.1, 2.4), 2.5)) - 0.5
    );
    vec2 xyW1 = xy + w1 * (0.28 * midEnv);
    vec2 w2 = vec2(
        fbm3(vec3(xyW1 * 7.6 + vec2(3.5, 7.1), 4.1)) - 0.5,
        fbm3(vec3(xyW1 * 7.6 + vec2(9.2, 1.8), 6.3)) - 0.5
    );
    vec2 qFold = xyW1 + w2 * (0.125 * midEnv);

    // Distance field wrapping cleanly around both the tapered core stalk and the upper crown heart
    vec2 relFold = qFold - heartCenter;
    float dHeart = length(relFold * vec2(0.90, 1.06));
    float coreWrap = max(sdCabbageCore(qFold), 0.0);
    float psiDist = mix(coreWrap * 1.14 + 0.06, dHeart, smoothstep(-0.34, 0.14, qFold.y));

    // Continuous smooth periodic angular undulation (ZERO branch-cut seam anywhere!)
    float angFold = atan(relFold.y, relFold.x);
    float smoothUndul = 0.038 * sin(angFold * 2.0 + dHeart * 4.8)
                      + 0.022 * cos(angFold * 3.0 - dHeart * 3.4);

    // Seamless 1-turn-per-whorl phyllotactic spiral with subtle non-uniform organic whorl spacing!
    float whorlFreq = 22.0;
    float nonUniform = 0.016 * sin(psiDist * 14.0 + smoothUndul * 8.0);
    float leafPhase = (psiDist + smoothUndul + nonUniform) * whorlFreq + (angFold / TAU);
    float leafCycle = fract(leafPhase);
    float leafIdx   = floor(leafPhase);
    a.leafId = hash13(vec3(mod(leafIdx, 32.0), 2.3, 7.1));

    // Distance to nearest inter-leaf air crevice: 0 in crevice, 0.5 at leaf blade center
    float dCrevice = min(leafCycle, 1.0 - leafCycle);
    float centerBud = 1.0 - smoothstep(0.015, 0.058, dHeart);
    dCrevice = mix(dCrevice, 0.44, centerBud);

    // Carved 3D inter-leaf crevice width:
    // Taper gently at the outer 3% rind edge so the circular outer silhouette stays razor-clean (zero jagged teeth!)
    float outerRimClean = 1.0 - smoothstep(0.555, 0.598, rHead);
    float gapWidth = mix(0.108, 0.200, openAmt * smoothstep(0.22, 0.56, rHead));
    float crownLoosen = smoothstep(0.02, 0.44, xy.y) * 0.044;
    float petioleFuse = smoothstep(0.004, 0.080, max(dCore, 0.0));
    float gw = (gapWidth + crownLoosen) * petioleFuse * outerRimClean;

    float crevice = (1.0 - smoothstep(0.0, max(gw, 0.001), dCrevice)) * (1.0 - a.coreMask) * petioleFuse * outerRimClean;
    a.creviceDepth = crevice;

    // ORGANIC BASAL PETIOLE THICKENING & TRIPLE-BANDED LEAF CROSS-SECTION!
    // Real red cabbage leaves have THICK creamy-ivory vascular petioles near the stalk that
    // taper organically into crisp slender ivory-lavender midveins weaving through every folded purple blade!
    float nearStalk = exp(-max(dCore, 0.0) * 6.5) * smoothstep(0.18, -0.36, xy.y);
    float lowerZone = smoothstep(0.36, -0.40, xy.y);
    float vMod = fbm3(vec3(qFold * 15.0, 3.3));

    // Width of the luminous ivory vascular core inside each leaf blade:
    // Thick white petiole near stalk (0.38) -> medium crisp ivory vein in mid-head (0.20) -> fine lavender vein at crown (0.11)!
    float pithHalfW = clamp(0.11 + 0.13 * lowerZone + 0.20 * nearStalk + (vMod - 0.5) * 0.08, 0.07, 0.42);
    float pithCore = smoothstep(0.50 - pithHalfW, 0.485, dCrevice);
    // Occasional thick branching lateral vascular ribs inside individual whorls (stay strictly inside blades!)
    float ribPulse = smoothstep(0.54, 0.78, fbm3(vec3(qFold * 6.5, 5.2))) * smoothstep(0.25, -0.30, xy.y);
    float pithThick = clamp(pithCore + ribPulse * smoothstep(0.20, 0.45, dCrevice) * 0.55, 0.0, 1.0);
    a.pithBand = pithThick * (1.0 - a.coreMask) * (1.0 - crevice);

    // Vivid luminous anthocyanin magenta-fuchsia epidermis halo flanking the white mesophyll spine!
    float bladeBody = smoothstep(gw * 1.15, 0.42, dCrevice);
    a.magentaBand = clamp((bladeBody - a.pithBand * 0.65) * 1.35 * (1.0 - a.coreMask), 0.0, 1.0);

    // Subtle crisp animated sap-sheen wave across sliced face
    float sapWave = sin(loopAngle(1.45) + leafPhase * 0.65 - xy.y * 8.0) * 0.0010 * (1.0 - crevice);

    // TRUE 3D SCULPTED CUT-FACE ELEVATION:
    // Deep carved dark inter-leaf crevices (-0.032) + crisp slightly convex sliced leaf blades (+0.006)
    // + delicate longitudinal vascular fiber micro-relief across the crisp central core stalk!
    float knifeMicro = (fbm3(vec3(xy * 24.0, 1.2)) - 0.5) * 0.0028;
    float stalkFiber = (fbm3(vec3(xy.x * 38.0, xy.y * 9.0, 4.2)) - 0.5) * 0.0052 * a.coreMask;
    float gapCarve   = -0.032 * pow(crevice, 0.82) * (1.0 + 0.55 * openAmt * smoothstep(0.22, 0.56, rHead));
    float bladeArch  = 0.0065 * smoothstep(gw, 0.42, dCrevice) * (1.0 - a.coreMask);
    float coreProud  = 0.0045 * a.coreMask + stalkFiber;

    reliefZ = knifeMicro + gapCarve + bladeArch + coreProud + sapWave;
}

CabbageAnatomy evalCabbageLocal(vec3 q, bool needDetail) {
    CabbageAnatomy a;
    a.cutMask = 0.0;
    a.coreMask = 0.0;
    a.creviceDepth = 0.0;
    a.pithBand = 0.0;
    a.magentaBand = 0.0;
    a.outerVein = 0.0;
    a.leafId = 0.5;

    float bDist = length(q) - 0.76;
    if (bDist > 0.16) {
        a.d = bDist;
        return a;
    }

    vec3 sp = q * vec3(0.97, 1.05, 0.98);
    float rSp = length(sp);
    float leafWarp = (fbm3(q * 3.2 + vec3(1.4, 2.7, 0.9)) - 0.5) * 0.036;

    // Overlapping cupped outer leaf ridges & prominent pale vascular veins on the rounded back dome!
    float outerRelief = 0.0;
    if (abs(rSp - 0.61) < 0.09 && q.z < 0.06) {
        float angY = atan(q.z, q.x);
        float shellOverlap = sin(angY * 5.0 + q.y * 4.2 + leafWarp * 14.0) * 0.5 + 0.5;
        float veinWarp = (fbm3(q * 7.0 + vec3(3.1, 1.2, 5.4)) - 0.5) * 1.5;
        float mainVein = pow(0.5 + 0.5 * cos(angY * 10.0 + veinWarp), 14.0);
        float subVein  = pow(0.5 + 0.5 * cos((angY * 20.0 - q.y * 15.0) + veinWarp * 1.8), 10.0) * 0.55;
        float vMask = clamp(mainVein + subVein, 0.0, 1.0) * smoothstep(0.52, -0.35, q.y);
        a.outerVein = vMask;
        outerRelief = -0.011 * shellOverlap - 0.008 * vMask;
    }

    float dHead = (rSp - 0.61) * 0.94 + leafWarp + outerRelief;

    // Trimmed fibrous stalk stub at bottom
    vec3 sq = q - vec3(0.0, -0.58, -0.04);
    float dStub = length(max(vec2(length(sq.xz) - 0.135, abs(sq.y) - 0.065), 0.0))
                + min(max(length(sq.xz) - 0.135, abs(sq.y) - 0.065), 0.0) - 0.010;
    dHead = smin(dHead, dStub, 0.035);

    float reliefZ = 0.0;
    if (needDetail || abs(q.z) < 0.12) {
        evalFoldedCrossSection(q.xy, reliefZ, a);
    }
    float dPlane = q.z - reliefZ;

    float dCut = smax(dHead, dPlane, 0.006);
    a.cutMask = smoothstep(-0.012, 0.004, dPlane - dHead);
    a.d = dCut;
    return a;
}

// ----------------------------------------------------------------------------
// World-Space Transform
// ----------------------------------------------------------------------------

vec3 toCabbageLocal(vec3 p) {
    // Bold 3/4 sculptural oblique angle displaying BOTH the labyrinthine folded cut face
    // AND a lush crescent of the cupped, veined, waxy blue-bloom outer purple cabbage leaves!
    vec3 q = p - vec3(-0.08, 0.57, 0.04);
    float sway = sin(loopAngle(0.52)) * 0.075;
    q.xz = rot2(0.32 + sway) * q.xz;
    q.yz = rot2(-0.40) * q.yz;
    q.xy = rot2(0.04) * q.xy;
    return q;
}

// ----------------------------------------------------------------------------
// Scene Map
// ----------------------------------------------------------------------------

struct SceneHit {
    float d;
    int matId;
    CabbageAnatomy cab;
    vec3 localP;
};

SceneHit mapSceneFull(vec3 p, bool needDetail) {
    SceneHit hit;
    hit.d = p.y;
    hit.matId = MAT_BENCH;
    hit.localP = p;

    vec3 q = toCabbageLocal(p);
    CabbageAnatomy c = evalCabbageLocal(q, needDetail);
    if (c.d < hit.d) {
        hit.d = c.d;
        hit.matId = MAT_CABBAGE;
        hit.cab = c;
        hit.localP = q;
    }

    return hit;
}

float map(vec3 p) {
    return mapSceneFull(p, false).d;
}

float mapHeroOnly(vec3 p) {
    return evalCabbageLocal(toCabbageLocal(p), false).d;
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
        t += max(h * 0.72, 0.013);
        if (t > tMax || res < 0.01) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 N) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.008 + 0.036 * float(i);
        float d = map(p + N * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.45 * occ, 0.06, 1.0);
}

float calcSSS(vec3 p, vec3 N, vec3 L) {
    vec3 dir = normalize(L - N * 0.25);
    float acc = 0.0;
    acc += clamp(mapHeroOnly(p + dir * 0.04) / 0.04, 0.0, 1.0) * 0.50;
    acc += clamp(mapHeroOnly(p + dir * 0.11) / 0.11, 0.0, 1.0) * 0.35;
    acc += clamp(mapHeroOnly(p + dir * 0.22) / 0.22, 0.0, 1.0) * 0.15;
    return clamp(acc, 0.0, 1.0);
}

float benchContactShadow(vec3 p) {
    float r = length((p.xz - vec2(-0.02, -0.06)) * vec2(0.95, 1.10));
    return mix(0.24, 1.0, smoothstep(0.22, 0.78, r));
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
        vec3 base = mix(vec3(0.22), vec3(0.58), smoothstep(-0.25, 0.72, y));
        float keyBox = smoothstep(0.42, 0.88, dot(rd, normalize(vec3(-0.58, 0.65, 0.48))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.65, 0.42, 0.55))));
        return base + vec3(0.52) * keyBox + vec3(0.22) * fillBox;
    } else if (lightMode == 2) {
        vec3 base = mix(vec3(0.13, 0.125, 0.12), vec3(0.32, 0.31, 0.30), smoothstep(-0.20, 0.75, y));
        float keyBox = smoothstep(0.52, 0.90, dot(rd, normalize(vec3(-0.92, 0.24, 0.30))));
        return base + vec3(0.86, 0.78, 0.68) * keyBox;
    } else if (lightMode == 3) {
        vec3 base = mix(vec3(0.14, 0.13, 0.14), vec3(0.38, 0.36, 0.38), smoothstep(-0.25, 0.78, y));
        float sunHalo = pow(max(dot(rd, normalize(vec3(-0.18, 0.45, -0.87))), 0.0), 6.0);
        return base + vec3(1.12, 0.82, 0.76) * sunHalo * 0.78;
    } else {
        vec3 lowCol  = vec3(0.29, 0.28, 0.265);
        vec3 midCol  = vec3(0.44, 0.425, 0.405);
        vec3 highCol = vec3(0.59, 0.575, 0.55);
        vec3 base = mix(lowCol, midCol, smoothstep(-0.25, 0.18, y));
        base = mix(base, highCol, smoothstep(0.15, 0.80, y));
        float keyBox  = smoothstep(0.44, 0.88, dot(rd, normalize(vec3(-0.56, 0.64, 0.50))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.68, 0.44, 0.54))));
        float rimBox  = smoothstep(0.60, 0.94, dot(rd, normalize(vec3(0.42, 0.52, -0.72))));
        return base + vec3(0.72, 0.68, 0.62) * keyBox
                    + vec3(0.24, 0.26, 0.30) * fillBox
                    + vec3(0.42, 0.36, 0.38) * rimBox;
    }
}

vec3 evalDirectLight(
    vec3 N, vec3 V, vec3 L, vec3 Lcol,
    vec3 albedo, float roughness, vec3 F0,
    float coatW, float coatR,
    vec3 sssCol, float sssAmt,
    vec3 sheenCol, float sheenAmt
) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.014);
    float k = (roughness + 1.0);
    k = (k * k) * 0.125;

    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, k);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;

    float fRim = pow(clamp(1.0 - NoV, 0.0, 1.0), 2.8);
    vec3 sheen = sheenAmt * fRim * sheenCol * 0.45;

    float aC = max(coatR * coatR, 0.005);
    float Dc = D_GGX(NoH, aC);
    float Gc = G_Smith(NoV, NoL, 0.09);
    vec3 Fc = F_Schlick(VoH, vec3(0.044));
    vec3 coat = coatW * (Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4);

    float backLit = pow(clamp(dot(V, -L + N * 0.36), 0.0, 1.0), 2.5);
    float wrapDiff = clamp((dot(N, L) + 0.42) / 1.42, 0.0, 1.0);
    vec3 sss = sssCol * sssAmt * (0.36 * wrapDiff + 0.96 * backLit) * 0.62;

    return ((diff + spec + coat + sheen) * NoL + sss) * Lcol;
}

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
    vec3 sheenCol;
    float sheen;
    vec3 bumpN;
};

SurfaceMat evalMaterial(vec3 p, vec3 N, SceneHit hit) {
    SurfaceMat m;
    m.bumpN = N;
    m.coatWeight = 0.0;
    m.coatRough = 0.25;
    m.sssCol = vec3(0.92, 0.12, 0.54);
    m.sssAmount = 0.0;
    m.sheenCol = vec3(0.46, 0.56, 0.82);
    m.sheen = 0.0;
    m.F0 = vec3(0.04);

    if (hit.matId == MAT_BENCH) {
        // Alias-free pale blond ash-wood butcher board
        float distFade = 1.0 - smoothstep(1.0, 3.2, length(p.xz));
        float woodW = fbm3(vec3(p.x * 1.4, p.z * 4.5, 2.1));
        float grain = fbm3(vec3(p.x * 2.2, p.z * 11.5 + woodW * 2.4, 3.7));
        float fineG = vnoise(vec3(p.x * 14.0, p.z * 32.0, 4.1));
        vec3 ashLight = vec3(0.68, 0.62, 0.53);
        vec3 ashMid   = vec3(0.55, 0.49, 0.40);
        vec3 col = mix(ashMid, ashLight, mix(0.48, 0.20 + 0.65 * grain + 0.15 * woodW, distFade));
        col += (fineG - 0.5) * 0.020 * distFade;

        // Subtle anthocyanin purple juice stain on wood near cut base
        float stainDist = length((p.xz - vec2(0.08, 0.45)) * vec2(1.0, 1.5)) + (woodW - 0.5) * 0.06;
        float stain = 1.0 - smoothstep(0.08, 0.22, stainDist);
        col = mix(col, vec3(0.44, 0.14, 0.36), stain * 0.30);

        m.albedo = col;
        m.roughness = clamp(mix(0.58 + 0.12 * (1.0 - grain) * distFade, 0.22, stain * 0.6), 0.20, 0.84);
        m.coatWeight = stain * 0.35;
        m.coatRough = 0.15;
        m.F0 = vec3(0.036);
        return m;
    }

    vec3 q = hit.localP;
    CabbageAnatomy c = hit.cab;

    // 1) OUTER UNCUT WAXY CUPPED LEAVES (Deep plum-indigo with powdery slate-blue epicuticular bloom!)
    float outerVar = fbm3(q * 5.2 + vec3(1.2, 2.8, 0.7));
    vec3 deepIndigo = vec3(0.055, 0.022, 0.105);
    vec3 royalPlum  = vec3(0.155, 0.036, 0.175);
    vec3 veinLav    = vec3(0.46, 0.32, 0.48);

    vec3 outerCol = mix(deepIndigo, royalPlum, 0.38 + 0.48 * outerVar);
    outerCol = mix(outerCol, veinLav, c.outerVein * 0.58);
    float stubMask = smoothstep(-0.52, -0.58, q.y) * (1.0 - smoothstep(0.08, 0.16, length(q.xz)));
    outerCol = mix(outerCol, vec3(0.76, 0.72, 0.62), stubMask * 0.85);

    float outerRough = clamp(0.54 + 0.14 * outerVar - 0.08 * c.outerVein, 0.36, 0.78);
    float outerSheen = 0.96 * (1.0 - stubMask);

    // 2) SLICED FOLDED CROSS-SECTION FACE (Deep wine-aubergine, rich anthocyanin magenta & living fibrous ivory core!)
    float fineCell = vnoise(q * 94.0);
    float fiberTex = fbm3(vec3(q.x * 32.0, q.y * 7.5, 2.4));
    float stalkVein = pow(0.5 + 0.5 * sin(q.x * 86.0 + fbm3(vec3(q.xy * 11.0, 1.9)) * 4.5), 3.0);

    vec3 darkCrevice   = vec3(0.025, 0.005, 0.045);
    vec3 deepAubergine = vec3(0.078, 0.010, 0.125);
    vec3 vividMagenta  = vec3(0.36, 0.028, 0.25);
    vec3 paleLavender  = vec3(0.78, 0.65, 0.78);
    vec3 crispIvory    = vec3(0.86, 0.83, 0.75);

    vec3 bladeCol = mix(deepAubergine, vec3(0.16, 0.016, 0.185), c.leafId * 0.65);
    bladeCol = mix(bladeCol, vividMagenta, smoothstep(0.10, 0.80, c.magentaBand) * 0.90);
    vec3 mesophyllCol = mix(paleLavender, crispIvory, smoothstep(0.25, 0.85, c.pithBand));
    bladeCol = mix(bladeCol, mesophyllCol, smoothstep(0.10, 0.78, c.pithBand) * 0.92);
    bladeCol = mix(bladeCol, darkCrevice, smoothstep(0.12, 0.85, c.creviceDepth) * 0.95);

    // Living fibrous tapered meristematic central stalk core:
    // Creamy-sage vascular bundles, fine vertical pith fibers & subtle lilac-rose anthocyanin blush near upper flanks!
    vec3 corePith  = mix(vec3(0.72, 0.72, 0.61), vec3(0.86, 0.83, 0.74), 0.35 + 0.45 * fiberTex + 0.20 * stalkVein);
    vec3 coreBlush = vec3(0.68, 0.48, 0.64);
    float stalkEdgeBlush = smoothstep(0.15, 0.75, 1.0 - c.coreMask) + smoothstep(-0.22, 0.06, q.y) * 0.38;
    vec3 coreCol = mix(corePith, coreBlush, clamp(stalkEdgeBlush * 0.32, 0.0, 0.42));
    // Subtle darker fibrous woody-base pith right at the trimmed bottom cut edge
    coreCol = mix(coreCol, vec3(0.62, 0.60, 0.48), smoothstep(-0.46, -0.59, q.y) * 0.48);

    vec3 cutCol = mix(bladeCol, coreCol, smoothstep(0.14, 0.82, c.coreMask));

    float cutRough = mix(0.22 + 0.08 * fineCell, 0.76, c.creviceDepth);
    cutRough = mix(cutRough, 0.34 + 0.08 * fineCell, c.coreMask);
    float cutCoat = mix(0.64, 0.05, c.creviceDepth);

    float cm = c.cutMask;
    m.albedo     = mix(outerCol, cutCol, cm);
    m.roughness  = clamp(mix(outerRough, cutRough, cm), 0.15, 0.84);
    m.F0         = mix(vec3(0.038), vec3(0.044), cm);
    m.coatWeight = mix(0.08, cutCoat, cm);
    m.coatRough  = mix(0.28, 0.13, cm);
    m.sheen      = mix(outerSheen, 0.08, cm);
    m.sheenCol   = vec3(0.46, 0.56, 0.84);

    vec3 cutSSS = mix(vec3(0.94, 0.10, 0.54), vec3(0.90, 0.82, 0.70), c.coreMask);
    m.sssCol    = mix(vec3(0.75, 0.14, 0.54), cutSSS, cm);
    m.sssAmount = mix(0.24, mix(0.68, 0.38, max(c.coreMask, c.creviceDepth)), cm);

    float bFreq = mix(52.0, 96.0, cm);
    float bAmp  = mix(0.00020, 0.00012, cm);
    vec3 e = vec3(0.0018, 0.0, 0.0);
    float n0 = vnoise(q * bFreq);
    vec3 g = vec3(
        vnoise((q + e.xyy) * bFreq) - n0,
        vnoise((q + e.yxy) * bFreq) - n0,
        vnoise((q + e.yyx) * bFreq) - n0
    ) / e.x;
    m.bumpN = normalize(N - g * bAmp);
    return m;
}

// ----------------------------------------------------------------------------
// Raymarching & Camera
// ----------------------------------------------------------------------------

float raymarch(vec3 ro, vec3 rd, out SceneHit hit) {
    float t = 0.0;
    float tPrev = 0.0;
    hit.d = MAX_DIST;
    hit.matId = MAT_BENCH;

    for (int i = 0; i < 140; i++) {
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
        float stepScale = (length(p - vec3(-0.04, 0.57, 0.04)) < 0.92) ? 0.45 : 0.88;
        t += max(d * stepScale, eps * 0.35);
        if (t > MAX_DIST) break;
    }
    return -1.0;
}

void setupCamera(int camMode, out vec3 ro, out vec3 ta, out float focal) {
    float drift = sin(loopAngle(0.50)) * 0.085;
    if (camMode == 1) {
        // ~2.5x macro close-up into the swirling concentric S-folded magenta/ivory labyrinth & fibrous core
        ro = vec3(-0.30 + drift * 0.35, 0.88, 0.96);
        ta = vec3(-0.06, 0.58, 0.06);
        focal = 1.72;
    } else {
        // Hero 3/4 culinary editorial view showcasing BOTH the folded labyrinth AND the waxy blue-bloom outer dome!
        ro = vec3(0.94 + drift, 1.12, 2.08);
        ta = vec3(-0.04, 0.51, -0.05);
        focal = 1.54;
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

        float normEps = (uCamMode == 1) ? 0.00038 : 0.00062;
        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormal(p, normEps);

        SurfaceMat mat = evalMaterial(p, N, hit);
        N = mat.bumpN;

        if (uLightMode == 1) {
            float lum = dot(mat.albedo, vec3(0.2126, 0.7152, 0.0722));
            mat.albedo = vec3(lum);
            mat.sssCol = vec3(0.72);
            mat.sheenCol = vec3(0.75);
        }

        vec3 keyDir, keyCol;
        vec3 fillDir, fillCol;
        vec3 rimDir, rimCol;
        float shadowK = 10.0;

        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.60, 0.66, 0.45));
            keyCol  = vec3(2.40);
            fillDir = normalize(vec3(0.68, 0.44, 0.58));
            fillCol = vec3(0.68);
            rimDir  = normalize(vec3(0.45, 0.56, -0.68));
            rimCol  = vec3(0.95);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.24, 0.30));
            keyCol  = vec3(3.00, 2.68, 2.30);
            fillDir = normalize(vec3(0.58, 0.62, 0.52));
            fillCol = vec3(0.44, 0.46, 0.52);
            rimDir  = normalize(vec3(0.58, 0.44, -0.68));
            rimCol  = vec3(0.98, 0.80, 0.88);
            shadowK = 14.0;
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.18, 0.48, -0.86));
            keyCol  = vec3(3.65, 2.75, 2.40);
            fillDir = normalize(vec3(-0.28, 0.52, 0.82));
            fillCol = vec3(0.74, 0.72, 0.78);
            rimDir  = normalize(vec3(0.62, 0.46, -0.62));
            rimCol  = vec3(1.65, 1.15, 1.25);
            shadowK = 8.0;
        } else {
            keyDir  = normalize(vec3(-0.58, 0.66, 0.48));
            keyCol  = vec3(2.55, 2.42, 2.22);
            fillDir = normalize(vec3(0.70, 0.44, 0.56));
            fillCol = vec3(0.56, 0.58, 0.66);
            rimDir  = normalize(vec3(0.48, 0.55, -0.68));
            rimCol  = vec3(1.25, 1.02, 1.08);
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
                               mat.sssCol, sssKey, mat.sheenCol, mat.sheen);
        col += evalDirectLight(N, V, fillDir, fillCol * ao,
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.5, mat.coatRough,
                               mat.sssCol, mat.sssAmount * 0.16, mat.sheenCol, mat.sheen * 0.5);
        col += evalDirectLight(N, V, rimDir, rimCol * mix(0.32, 1.0, ao),
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.75, mat.coatRough,
                               mat.sssCol, sssRim, mat.sheenCol, mat.sheen * 0.7);

        vec3 R = reflect(-V, N);
        vec3 envSpec = sampleStudioEnv(R, uLightMode);
        vec3 envDiff = sampleStudioEnv(N, uLightMode);
        float NoV = max(dot(N, V), 0.001);
        vec3 Fenv = mat.F0 + (max(vec3(1.0 - mat.roughness), mat.F0) - mat.F0)
                  * pow(clamp(1.0 - NoV, 0.0, 1.0), 5.0);

        vec3 multiBounceAO = mix(mat.albedo * vec3(0.86, 0.34, 0.72) * 0.42, vec3(1.0), ao);
        if (uLightMode == 1) multiBounceAO = vec3(mix(0.24, 1.0, ao));

        vec3 iblDiff = envDiff * mat.albedo * multiBounceAO * 0.52;
        float specOcc = clamp(ao * 0.85 + 0.15, 0.0, 1.0);
        vec3 iblSpec = envSpec * Fenv * (1.0 - mat.roughness * 0.70) * specOcc * 0.56;
        vec3 iblCoat = envSpec * F_Schlick(NoV, vec3(0.044)) * mat.coatWeight * (1.0 - mat.coatRough) * specOcc * 0.56;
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
