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
// 12_fig_syconium_cutaway.glsl
// Black Mission Fig (Ficus carica) Longitudinal Syconium Cutaway:
// Velvety Dark-Plum Pyriform Exocarp with Dusty-Lilac Bloom, Thin Spongy
// Ivory Receptacle Pith, Slender Radially Packed Ruby-Garnet Drupelet
// Filaments, Golden-Amber Achenes, Nectarous Central Lumen, and Basal Ostiole
// ============================================================================

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
const float MAX_DIST = 14.0;
const float SURF_EPS = 0.00048;

const int MAT_BENCH = 0;
const int MAT_FIG_A = 1;
const int MAT_FIG_B = 2;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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
        p = m * p * 2.03 + vec3(7.1, 11.4, 3.9);
        a *= 0.5;
    }
    return v;
}

// 2D Voronoi returning vec3(F1, F2 - F1, cellId)
vec3 voronoi2D(vec2 x) {
    vec2 n = floor(x);
    vec2 f = x - n;
    float md1 = 8.0;
    float md2 = 8.0;
    float id = 0.0;

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = 0.14 + 0.72 * hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
                id = hash12(n + g + vec2(13.7, 5.1));
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    float f1 = sqrt(max(md1, 0.0));
    float f2 = sqrt(max(md2, 0.0));
    return vec3(f1, f2 - f1, id);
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

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// ----------------------------------------------------------------------------
// Fig Syconium Local Geometry & Anatomy
// ----------------------------------------------------------------------------

float figRadiusAtY(float y) {
    // Graceful authentic Black Mission pyriform profile: plump belly, slender pinched neck
    float t = clamp((y + 0.44) / 0.94, 0.0, 1.0);
    float belly = sin(pow(clamp(t, 0.0001, 1.0), 0.56) * PI);
    // Slender tapering upper neck
    float neck = 0.055 * exp(-pow((t - 0.85) / 0.16, 2.0));
    // Slight pinching inward at the upper shoulder for classic teardrop shape
    float waist = 1.0 - 0.24 * exp(-pow((t - 0.72) / 0.18, 2.0));
    float r = 0.415 * belly * waist + neck;
    r *= 1.0 - 0.08 * exp(-t * t * 42.0);
    return max(r, 0.001);
}

struct FigAnatomy {
    float dOuter;
    float dCut;
    float cutMask;
    float cavityMask;
    float lumenMask;
    float drupeHeight;
    float drupeId;
    float seedMask;
    float ostioleMask;
    float stemMask;
    float skinRimMask;
};

void evalSyconiumRelief(vec3 q, out float reliefZ, out float cavityMask, out float lumenMask,
                        out float drupeHeight, out float drupeId, out float seedMask,
                        out float skinRimMask) {
    vec2 cCenter = vec2(0.0, -0.09);
    vec2 dv = q.xy - cCenter;
    float outerR = figRadiusAtY(clamp(q.y, -0.44, 0.48));
    // Smooth |x| to prevent any crease along x = 0 in the upper pith!
    float smoothX = sqrt(q.x * q.x + 0.0004);

    // Thin dark plum skin band right around cut perimeter
    skinRimMask = smoothstep(outerR - 0.026, outerR - 0.005, smoothX);

    // Realistic thin spongy ivory pith (~0.048 around belly, slightly thicker in upper neck)
    float pithThick = mix(0.046, 0.072, smoothstep(-0.18, 0.28, q.y));
    float cavRadius = max(outerR - pithThick, 0.0);
    float inCavity = cavRadius - smoothX;

    // Teardrop inner cavity reaches gracefully up into the upper neck shoulder
    float topArch = 0.30 - q.y - 0.48 * q.x * q.x;
    float botArch = (q.y + 0.385) + 0.12 * exp(-q.x * q.x * 140.0);
    float cavSdf = smin(inCavity, smin(topArch, botArch, 0.04), 0.03);

    float borderWarp = (fbm3(vec3(q.xy * 8.5, 1.2)) - 0.5) * 0.020;
    cavSdf += borderWarp;
    cavityMask = smoothstep(-0.010, 0.018, cavSdf);

    // Recessed organic central hollow lumen (soft irregular teardrop pocket, zero polar pinch or harsh bottom gash!)
    vec2 lPos = (q.xy - vec2(0.0, -0.10)) * vec2(1.42, 0.96);
    float lWarp = (fbm3(vec3(q.xy * 10.5, 4.7)) - 0.5) * 0.040;
    float lDist = length(lPos) + lWarp;
    // Gentle subtle depression only right at the very basal ostiole rim (y < -0.35)
    float ostDimple = length(vec2(q.x * 2.6, (q.y + 0.40) * 1.4));
    float lumenSdf = smin(lDist - 0.068, ostDimple - 0.028, 0.032);
    lumenMask = 1.0 - smoothstep(-0.02, 0.048, lumenSdf);

    // Slender, juicy radially-inward-pointing drupelet filaments (pedicels)
    float ang = atan(dv.y, dv.x);
    float rad = length(dv);
    // Smooth radial fade inside central hollow so polar coordinates NEVER pinch at rad = 0!
    float radialFade = smoothstep(0.038, 0.105, rad);
    float wCurl = (fbm3(vec3(q.xy * 11.0, 2.3)) - 0.5) * 0.28;

    // Fine slender radiating filaments: high angular count, soft sinuous radial strands
    float strandWave1 = 0.5 + 0.5 * sin(ang * 34.0 + wCurl * 5.2 + sin(rad * 16.0) * 0.8);
    float strandWave2 = 0.5 + 0.5 * sin(ang * 58.0 - wCurl * 4.0 + rad * 10.0);
    // Soft plump fleshy tear-drop swellings along the filaments (smooth F1 blobs, not blocky tiles!)
    vec2 blobUV = vec2(ang * 14.0 / PI + wCurl * 1.4, rad * 12.5);
    vec3 vBlob = voronoi2D(blobUV);
    float fleshySwell = smoothstep(0.68, 0.08, vBlob.x);

    // Organic jelly-like cellular micro-pulp inside the central lumen (Cartesian, pinch-free!)
    vec3 vCenter = voronoi2D(q.xy * 36.0 + vec2(wCurl * 2.0));
    float centerPulp = smoothstep(0.62, 0.12, vCenter.x);

    float radialDrupe = clamp(0.46 * strandWave1 + 0.22 * strandWave2 + 0.42 * fleshySwell, 0.0, 1.0);
    drupeHeight = mix(centerPulp * 0.55, radialDrupe, radialFade);
    drupeId = mix(vCenter.z, vBlob.z, radialFade);

    // Crisp tiny oval golden-amber achenes distributed organically inside the drupelets
    vec2 seedPos = q.xy * 27.5 + vec2(fbm3(vec3(q.xy * 7.5, 9.1)), fbm3(vec3(q.xy * 7.5, 2.8))) * 1.7;
    vec3 vSeed = voronoi2D(seedPos);
    float seedZone = smoothstep(0.055, 0.115, rad) * cavityMask * (1.0 - lumenMask * 0.88)
                   * smoothstep(0.014, 0.052, cavSdf);
    float hasSeed = step(0.52, vSeed.z);
    seedMask = smoothstep(0.22, 0.08, vSeed.x) * hasSeed * seedZone;

    // Gentle living nectar meniscus shimmer inside the syconium cavity
    float nectarWave = sin(loopAngle(1.45) + rad * 26.0 - q.y * 14.0) * 0.0020 * (lumenMask + 0.40 * cavityMask);

    // Sculpted 3D cut-face elevation (spongy fibrous pith + deep central lumen + plump radial drupelets)
    float pithSpongy = (fbm3(vec3(q.xy * 26.0, 0.5)) - 0.5) * 0.0055
                     + (vnoise(vec3(q.xy * 68.0, 2.1)) - 0.5) * 0.0024;
    float cavRecess  = -0.014 * cavityMask - 0.064 * lumenMask;
    float drupeBulge = (drupeHeight - 0.40) * 0.024 * cavityMask * (1.0 - lumenMask * 0.55);
    float seedBulge  = seedMask * 0.011;

    reliefZ = pithSpongy * (1.0 - cavityMask * 0.7) + cavRecess + drupeBulge + seedBulge + nectarWave;
}

FigAnatomy evalFigLocal(vec3 q, bool needDetail) {
    FigAnatomy a;
    a.cutMask = 0.0;
    a.cavityMask = 0.0;
    a.lumenMask = 0.0;
    a.drupeHeight = 0.5;
    a.drupeId = 0.5;
    a.seedMask = 0.0;
    a.ostioleMask = 0.0;
    a.stemMask = 0.0;
    a.skinRimMask = 0.0;

    vec3 bp = q;
    float neckBend = smoothstep(0.14, 0.54, bp.y);
    bp.x -= 0.042 * neckBend * neckBend;

    float bDist = length(bp - vec3(0.0, 0.02, 0.0)) - 0.68;
    if (bDist > 0.16) {
        a.dOuter = bDist;
        a.dCut = bDist;
        return a;
    }

    float yClamped = clamp(bp.y, -0.44, 0.48);
    float rTarget = figRadiusAtY(yClamped);
    float rXZ = length(bp.xz);

    // Subtle longitudinal skin ribs
    float angXZ = atan(bp.z, bp.x);
    float ribWave = cos(angXZ * 13.0 + fbm3(bp * 4.5) * 2.0);
    float ribAmp = 0.007 * smoothstep(-0.36, -0.08, bp.y) * (1.0 - smoothstep(0.24, 0.45, bp.y));
    float rSurf = rTarget + ribWave * ribAmp;

    float dBody;
    if (rXZ < rSurf && bp.y >= -0.44 && bp.y <= 0.48) {
        dBody = max(rXZ - rSurf, max(-0.44 - bp.y, bp.y - 0.48));
    } else {
        dBody = length(vec2(max(rXZ - rSurf, 0.0), bp.y - yClamped));
    }
    dBody *= 0.80;

    // Short curved woody-olive stem stub at top
    float dStem = sdCapsule(bp, vec3(0.0, 0.44, 0.0), vec3(0.048, 0.56, -0.012), 0.026);
    if (dStem < dBody + 0.025) {
        a.stemMask = smoothstep(0.44, 0.50, bp.y);
    }
    dBody = smin(dBody, dStem, 0.028);

    // Sunken basal ostiole (eye) at y = -0.44 with tiny overlapping scales
    vec3 ostP = bp - vec3(0.0, -0.445, 0.0);
    float ostR = length(ostP);
    float dOstDimple = -(ostR - 0.044);
    float ostRim = abs(length(ostP.xz) - 0.040);
    float ostBr = 0.005 * cos(angXZ * 7.0) * exp(-ostRim * 45.0);
    dBody = smax(dBody, dOstDimple, 0.015) - ostBr * smoothstep(0.08, 0.03, ostR);
    a.ostioleMask = smoothstep(0.08, 0.032, ostR);

    a.dOuter = dBody;

    float reliefZ = 0.0;
    if (needDetail || abs(bp.z) < 0.14) {
        evalSyconiumRelief(bp, reliefZ, a.cavityMask, a.lumenMask,
                           a.drupeHeight, a.drupeId, a.seedMask, a.skinRimMask);
    }
    float dPlane = bp.z - reliefZ;

    // Clean bevel at sliced skin edge
    float dCut = smax(dBody, dPlane, 0.009);
    a.cutMask = smoothstep(-0.014, 0.005, dPlane - dBody);
    a.dCut = dCut;
    return a;
}

// ----------------------------------------------------------------------------
// World-Space Transforms for Hero Cutaway Half & Companion Velvety Dome Half
// ----------------------------------------------------------------------------

vec3 toFigALocal(vec3 p) {
    // Front hero half resting cleanly above bench (no bottom clipping!)
    vec3 q = p - vec3(-0.20, 0.42, 0.16);
    float sway = sin(loopAngle(0.52)) * 0.055;
    q.xz = rot2(-0.26 + sway) * q.xz;
    // Tilt cut face upward ~30 deg so viewer sees deep into the ruby syconium
    q.yz = rot2(-0.52) * q.yz;
    // Graceful slight diagonal tilt
    q.xy = rot2(0.28) * q.xy;
    return q;
}

vec3 toFigBLocal(vec3 p) {
    // Companion rear half: resting dome-up to display the dark plum velvety skin + lilac bloom!
    // When uOpen > 0, rolls open to reveal book-matched twin syconium cutaways!
    float openAmt = clamp(uOpen, 0.0, 1.0);
    vec3 posB = mix(vec3(0.40, 0.18, -0.22), vec3(0.54, 0.40, -0.02), openAmt);
    vec3 q = p - posB;
    q.xz = rot2(0.62 - openAmt * 0.92) * q.xz;
    // At openAmt=0: +1.50 rad tilts the rounded dark purple dome UP toward camera (+y) and cut face DOWN onto slab!
    // At openAmt=1: -0.48 rad pivots cut face open toward viewer!
    float flipAng = mix(1.48, -0.48, openAmt);
    q.yz = rot2(flipAng) * q.yz;
    q.xy = rot2(-0.35) * q.xy;
    return q;
}

// ----------------------------------------------------------------------------
// Scene Map
// ----------------------------------------------------------------------------

struct SceneHit {
    float d;
    int matId;
    FigAnatomy fig;
    vec3 localP;
};

SceneHit mapSceneFull(vec3 p, bool needDetail) {
    SceneHit hit;
    hit.d = p.y;
    hit.matId = MAT_BENCH;
    hit.localP = p;

    vec3 qA = toFigALocal(p);
    FigAnatomy fA = evalFigLocal(qA, needDetail);
    if (fA.dCut < hit.d) {
        hit.d = fA.dCut;
        hit.matId = MAT_FIG_A;
        hit.fig = fA;
        hit.localP = qA;
    }

    vec3 qB = toFigBLocal(p);
    FigAnatomy fB = evalFigLocal(qB, needDetail);
    if (fB.dCut < hit.d) {
        hit.d = fB.dCut;
        hit.matId = MAT_FIG_B;
        hit.fig = fB;
        hit.localP = qB;
    }

    return hit;
}

float map(vec3 p) {
    return mapSceneFull(p, false).d;
}

float mapHeroOnly(vec3 p) {
    float dA = evalFigLocal(toFigALocal(p), false).dCut;
    float dB = evalFigLocal(toFigBLocal(p), false).dCut;
    return min(dA, dB);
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
        t += max(h * 0.75, 0.013);
        if (t > tMax || res < 0.01) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 N) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.009 + 0.036 * float(i);
        float d = map(p + N * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.4 * occ, 0.08, 1.0);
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
    float dA = length((p.xz - vec2(-0.18, 0.10)) * vec2(1.05, 1.15));
    float dB = length((p.xz - vec2(0.40, -0.22)) * vec2(0.95, 1.05));
    float sA = smoothstep(0.16, 0.60, dA);
    float sB = smoothstep(0.18, 0.62, dB);
    return mix(0.24, 1.0, min(sA, sB));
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
        vec3 base = mix(vec3(0.12, 0.115, 0.11), vec3(0.32, 0.30, 0.28), smoothstep(-0.20, 0.75, y));
        float keyBox = smoothstep(0.52, 0.90, dot(rd, normalize(vec3(-0.90, 0.25, 0.34))));
        return base + vec3(0.85, 0.74, 0.60) * keyBox;
    } else if (lightMode == 3) {
        vec3 base = mix(vec3(0.13, 0.12, 0.11), vec3(0.36, 0.33, 0.30), smoothstep(-0.25, 0.78, y));
        float sunHalo = pow(max(dot(rd, normalize(vec3(-0.18, 0.44, -0.88))), 0.0), 6.0);
        return base + vec3(1.10, 0.76, 0.50) * sunHalo * 0.78;
    } else {
        vec3 lowCol  = vec3(0.28, 0.26, 0.24);
        vec3 midCol  = vec3(0.42, 0.40, 0.37);
        vec3 highCol = vec3(0.56, 0.54, 0.51);
        vec3 base = mix(lowCol, midCol, smoothstep(-0.25, 0.18, y));
        base = mix(base, highCol, smoothstep(0.15, 0.80, y));
        float keyBox  = smoothstep(0.44, 0.88, dot(rd, normalize(vec3(-0.58, 0.64, 0.48))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.68, 0.44, 0.54))));
        float rimBox  = smoothstep(0.62, 0.94, dot(rd, normalize(vec3(0.42, 0.52, -0.72))));
        return base + vec3(0.70, 0.65, 0.58) * keyBox
                    + vec3(0.22, 0.24, 0.28) * fillBox
                    + vec3(0.40, 0.32, 0.26) * rimBox;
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

    float a = max(roughness * roughness, 0.012);
    float k = (roughness + 1.0);
    k = (k * k) * 0.125;

    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, k);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;

    // Powdery dusty-lilac epicuticular bloom sheen on velvety fig skin
    float fRim = pow(clamp(1.0 - NoV, 0.0, 1.0), 2.8);
    vec3 sheen = sheenAmt * fRim * sheenCol * 0.42;

    // Glossy viscous honey-nectar clearcoat on crimson drupelets
    float aC = max(coatR * coatR, 0.003);
    float Dc = D_GGX(NoH, aC);
    float Gc = G_Smith(NoV, NoL, 0.07);
    vec3 Fc = F_Schlick(VoH, vec3(0.050));
    vec3 coat = coatW * (Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4);

    float backLit = pow(clamp(dot(V, -L + N * 0.35), 0.0, 1.0), 2.5);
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
    m.sssCol = vec3(0.88, 0.10, 0.12);
    m.sssAmount = 0.0;
    m.sheenCol = vec3(0.58, 0.52, 0.72);
    m.sheen = 0.0;
    m.F0 = vec3(0.04);

    if (hit.matId == MAT_BENCH) {
        // Warm honed travertine limestone culinary prep surface
        float stoneL = fbm3(vec3(p.xz * 2.4, 1.3));
        float stoneM = fbm3(vec3(p.xz * 9.5 + vec2(stoneL * 0.8), 3.2));
        float pore = smoothstep(0.76, 0.88, vnoise(vec3(p.xz * 26.0, 2.7)));

        vec3 warmCream = vec3(0.58, 0.54, 0.48);
        vec3 warmTaupe = vec3(0.46, 0.425, 0.375);
        vec3 col = mix(warmTaupe, warmCream, 0.38 + 0.52 * stoneL);
        col = mix(col, vec3(0.38, 0.35, 0.30), pore * 0.22 + (1.0 - stoneM) * 0.10);

        // Crisp glistening ruby-honey nectar bead & micro-droplet near the lower ostiole
        vec2 dripCenter = vec2(-0.08, 0.44);
        float dripDist = length((p.xz - dripCenter) * vec2(1.1, 1.35)) + (stoneM - 0.5) * 0.028;
        float drip = 1.0 - smoothstep(0.052, 0.066, dripDist);
        float dripRim = smoothstep(0.036, 0.055, dripDist) * drip;
        col = mix(col, vec3(0.24, 0.022, 0.036), drip * (0.72 + 0.20 * dripRim));

        m.albedo = col;
        m.roughness = clamp(mix(0.62 + 0.15 * pore, 0.055, drip), 0.05, 0.86);
        m.coatWeight = drip * 0.96;
        m.coatRough = 0.038;
        m.F0 = vec3(0.038);
        return m;
    }

    vec3 q = hit.localP;
    FigAnatomy fig = hit.fig;

    // 1) OUTER EXOCARP (deep velvety Black Mission aubergine-plum skin, fine lenticels & sugar-stretch lines)
    float skinVar = fbm3(q * 6.5 + vec3(1.2, 3.4, 0.8));
    float neckGreen = smoothstep(0.16, 0.48, q.y + (skinVar - 0.5) * 0.14);
    vec3 deepPlum   = vec3(0.034, 0.013, 0.045);
    vec3 ripeBurg   = vec3(0.112, 0.026, 0.068);
    vec3 oliveNeck  = vec3(0.21, 0.26, 0.095);
    vec3 skinCol = mix(deepPlum, ripeBurg, 0.40 * skinVar + 0.34 * smoothstep(-0.38, 0.14, q.y));
    skinCol = mix(skinCol, oliveNeck, neckGreen * 0.78);

    // Subtle ripe vertical sugar-stretch striations along the plump belly
    float angEx = atan(q.z, q.x);
    float stretchLine = pow(0.5 + 0.5 * sin(angEx * 28.0 + fbm3(q * 9.0) * 3.5), 14.0)
                      * smoothstep(-0.34, -0.05, q.y) * (1.0 - smoothstep(0.12, 0.32, q.y));
    skinCol = mix(skinCol, vec3(0.32, 0.24, 0.18), stretchLine * 0.22);

    // Fine realistic pinhole lenticel speckles (delicate, high-frequency, never confetti!)
    float speckle = smoothstep(0.89, 0.96, vnoise(q * 115.0 + vec3(4.1, 2.3, 6.7)));
    skinCol = mix(skinCol, vec3(0.48, 0.42, 0.32), speckle * 0.30 * (1.0 - neckGreen * 0.4));

    vec3 stemCol = mix(vec3(0.24, 0.27, 0.12), vec3(0.40, 0.32, 0.20), smoothstep(0.49, 0.56, q.y));
    skinCol = mix(skinCol, stemCol, fig.stemMask);

    vec3 ostCol = mix(vec3(0.18, 0.04, 0.06), vec3(0.36, 0.26, 0.13), smoothstep(0.02, 0.065, length(q.xz)));
    skinCol = mix(skinCol, ostCol, fig.ostioleMask * 0.65);

    float skinRough = clamp(0.60 + 0.14 * skinVar - 0.10 * fig.ostioleMask, 0.42, 0.80);
    float skinSheen = 0.92 * (1.0 - fig.stemMask);

    // 2) CUTAWAY FACE: SPONGY FIBROUS IVORY RECEPTACLE PITH + DEEP RUBY-GARNET DRUPELETS + AMBER ACHENES
    // Arching vascular fiber strands curving down from the stem neck around the syconium cavity!
    float archCoord = abs(q.x) * 28.0 - q.y * 12.0 + (fbm3(vec3(q.xy * 12.0, 2.1)) - 0.5) * 3.2;
    float vascFiber = 0.5 + 0.5 * sin(archCoord * PI);
    float pithPore  = fbm3(vec3(q.xy * 34.0, 5.4));
    float pithFine  = vnoise(q * 110.0);

    vec3 pithCream  = vec3(0.76, 0.69, 0.57);
    vec3 pithIvory  = vec3(0.83, 0.77, 0.65);
    vec3 pithRose   = vec3(0.62, 0.24, 0.28);

    vec3 pithCol = mix(pithCream, pithIvory, 0.35 + 0.45 * pithPore + 0.20 * vascFiber);
    // Warm subtle spongy cellular variation & delicate vascular streaks in the upper neck
    pithCol *= 0.90 + 0.14 * vascFiber * (0.4 + 0.6 * pithPore);
    // Soft organic anthocyanin blush halo bleeding into the pith margin around the pulp
    float blushHalo = smoothstep(0.0, 0.82, fig.cavityMask + 0.28 * (1.0 - fig.skinRimMask)) * smoothstep(0.38, -0.10, q.y);
    pithCol = mix(pithCol, pithRose, blushHalo * 0.28 * (0.6 + 0.4 * pithPore));
    // Crisp dark aubergine-plum exocarp skin edge all around the perimeter
    pithCol = mix(pithCol, deepPlum * 1.15, fig.skinRimMask * 0.94);

    // Deep, jewel-like ruby-garnet-to-honey-amber syconium drupelet filaments
    vec3 deepGarnet   = vec3(0.10, 0.006, 0.015);
    vec3 richRuby     = vec3(0.38, 0.020, 0.036);
    vec3 crimsonTip   = vec3(0.62, 0.068, 0.082);
    vec3 honeyAmber   = vec3(0.56, 0.17, 0.040);

    vec3 pulpCol = mix(deepGarnet, richRuby, 0.18 + 0.82 * fig.drupeHeight);
    pulpCol = mix(pulpCol, crimsonTip, smoothstep(0.50, 0.95, fig.drupeHeight) * (0.42 + 0.58 * fig.drupeId));
    pulpCol = mix(pulpCol, honeyAmber, smoothstep(0.58, 0.95, fig.drupeId) * 0.38 * fig.drupeHeight);
    pulpCol = mix(pulpCol, vec3(0.065, 0.005, 0.012), fig.lumenMask * 0.80);

    // Warm translucent golden-honey achenes (crisp oval fig seeds)
    vec3 seedCol = mix(vec3(0.68, 0.40, 0.11), vec3(0.88, 0.64, 0.22), smoothstep(0.18, 0.85, fig.seedMask));
    pulpCol = mix(pulpCol, seedCol, smoothstep(0.14, 0.72, fig.seedMask));

    vec3 cutCol = mix(pithCol, pulpCol, fig.cavityMask);

    float pithRough = 0.70 + 0.10 * pithFine;
    float pulpRough = mix(0.13, 0.06, fig.lumenMask) + 0.05 * (1.0 - fig.drupeHeight);
    pulpRough = mix(pulpRough, 0.15, fig.seedMask);
    float cutRough = mix(pithRough, pulpRough, fig.cavityMask);

    float cutCoat = mix(0.05, 0.96, fig.cavityMask);
    float cutCoatRough = mix(0.28, 0.055, fig.cavityMask);

    float cm = fig.cutMask;
    m.albedo     = mix(skinCol, cutCol, cm);
    m.roughness  = clamp(mix(skinRough, cutRough, cm), 0.05, 0.86);
    m.F0         = mix(vec3(0.036), vec3(0.050), cm * fig.cavityMask);
    m.coatWeight = mix(0.05 + 0.25 * fig.ostioleMask, cutCoat, cm);
    m.coatRough  = mix(0.28, cutCoatRough, cm);
    m.sheen      = mix(skinSheen, 0.08 * (1.0 - fig.cavityMask), cm);
    m.sheenCol   = vec3(0.58, 0.52, 0.74);

    m.sssCol    = mix(vec3(0.90, 0.62, 0.46), vec3(0.98, 0.12, 0.10), fig.cavityMask);
    m.sssAmount = mix(0.12, mix(0.32, 0.92, fig.cavityMask), cm);

    float bFreq = mix(54.0, mix(78.0, 96.0, fig.cavityMask), cm);
    float bAmp  = mix(0.00018, mix(0.00020, 0.00011, fig.cavityMask), cm);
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

    for (int i = 0; i < 132; i++) {
        vec3 p = ro + rd * t;
        float d = map(p);
        float eps = SURF_EPS * (1.0 + 0.30 * t);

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
        float stepScale = (length(p - vec3(0.05, 0.35, 0.0)) < 1.05) ? 0.50 : 0.88;
        t += max(d * stepScale, eps * 0.35);
        if (t > MAX_DIST) break;
    }
    return -1.0;
}

void setupCamera(int camMode, out vec3 ro, out vec3 ta, out float focal) {
    float drift = sin(loopAngle(0.52)) * 0.075;
    if (camMode == 1) {
        // ~2.5x macro close-up directly into the crimson radial drupelets, seeds & nectar lumen
        ro = vec3(-0.08 + drift * 0.35, 0.72, 0.98);
        ta = vec3(-0.18, 0.37, 0.14);
        focal = 1.75;
    } else {
        // Hero 3/4 editorial studio view with generous headroom above stem & full twin fig composition
        ro = vec3(0.20 + drift, 1.18, 2.15);
        ta = vec3(0.05, 0.37, -0.02);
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
        float vig = 1.0 - 0.15 * dot(uv, uv);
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
            mat.sssCol = vec3(0.70);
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
            rimCol  = vec3(0.92);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.24, 0.30));
            keyCol  = vec3(3.00, 2.60, 2.15);
            fillDir = normalize(vec3(0.58, 0.62, 0.52));
            fillCol = vec3(0.44, 0.46, 0.50);
            rimDir  = normalize(vec3(0.58, 0.45, -0.68));
            rimCol  = vec3(0.95, 0.78, 0.64);
            shadowK = 14.0;
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.20, 0.48, -0.85));
            keyCol  = vec3(3.60, 2.55, 1.85);
            fillDir = normalize(vec3(-0.28, 0.52, 0.80));
            fillCol = vec3(0.74, 0.74, 0.80);
            rimDir  = normalize(vec3(0.62, 0.48, -0.62));
            rimCol  = vec3(1.65, 1.20, 0.90);
            shadowK = 8.0;
        } else {
            keyDir  = normalize(vec3(-0.58, 0.66, 0.48));
            keyCol  = vec3(2.55, 2.38, 2.12);
            fillDir = normalize(vec3(0.70, 0.44, 0.56));
            fillCol = vec3(0.56, 0.58, 0.65);
            rimDir  = normalize(vec3(0.48, 0.55, -0.68));
            rimCol  = vec3(1.25, 0.98, 0.76);
        }

        float shKey = calcSoftShadow(p + N * 0.008, keyDir, 0.02, 4.0, shadowK);
        float ao = isBench ? benchContactShadow(p) : calcAO(p, N);
        if (isBench) {
            shKey = mix(shKey, shKey * ao, 0.55);
        }

        float sssKey = (!isBench && mat.sssAmount > 0.01) ? mat.sssAmount * calcSSS(p, N, keyDir) : 0.0;
        float sssRim = (!isBench && mat.sssAmount > 0.01) ? mat.sssAmount * calcSSS(p, N, rimDir) : 0.0;

        col = vec3(0.0);
        col += evalDirectLight(N, V, keyDir, keyCol * mix(0.18, 1.0, shKey),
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

        vec3 multiBounceAO = mix(mat.albedo * vec3(0.95, 0.36, 0.30) * 0.40, vec3(1.0), ao);
        if (uLightMode == 1) multiBounceAO = vec3(mix(0.24, 1.0, ao));

        vec3 iblDiff = envDiff * mat.albedo * multiBounceAO * 0.52;
        float specOcc = clamp(ao * 0.85 + 0.15, 0.0, 1.0);
        vec3 iblSpec = envSpec * Fenv * (1.0 - mat.roughness * 0.70) * specOcc * 0.58;
        vec3 iblCoat = envSpec * F_Schlick(NoV, vec3(0.050)) * mat.coatWeight * (1.0 - mat.coatRough) * specOcc * 0.62;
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
