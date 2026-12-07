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
// 13_blood_orange_juice_vesicles.glsl
// Moro/Tarocco Blood Orange (Citrus x sinensis) Hesperidium Cross-Section:
// Oil-Gland Dimpled Orange-Ruby Flavedo, Fibrous Matte Ivory Albedo Pith,
// 10 Papery Radial Septa, Chevron-Packed Turgid 3D Spindle Juice Vesicles
// with Variegated Anthocyanin Ruby-to-Tangerine Translucency & Wet Meniscus
// ============================================================================

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
const float MAX_DIST = 14.0;
const float SURF_EPS = 0.00048;

const int MAT_BENCH = 0;
const int MAT_HALF  = 1; // Hero equatorial cross-section hemisphere
const int MAT_WEDGE = 2; // Companion translucent crescent wedge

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

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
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
        p = m * p * 2.03 + vec3(5.3, 9.1, 4.7);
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
            vec2 o = 0.16 + 0.68 * hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
                id = hash12(n + g + vec2(19.3, 7.7));
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    return vec3(sqrt(max(md1, 0.0)), sqrt(max(md2, 0.0)) - sqrt(max(md1, 0.0)), id);
}

// Fast 3D Voronoi F1 for citrus oil-gland zest dimples
float voronoi3DF1(vec3 x) {
    vec3 n = floor(x);
    vec3 f = x - n;
    float md = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = 0.15 + 0.70 * hash33(n + g);
                vec3 r = g + o - f;
                md = min(md, dot(r, r));
            }
        }
    }
    return sqrt(max(md, 0.0));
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
// Blood Orange Hesperidium Anatomy & Chevron Juice Vesicle Field
// ----------------------------------------------------------------------------
// Local citrus sphere: radius R_FRUIT = 0.56 (slightly oblate citrus spheroid)
// Cut face lies near z = 0 (hemisphere occupies z <= 0, facing +z).

const float R_FRUIT = 0.56;
const float N_SEGS  = 10.0;

struct CitrusAnatomy {
    float d;
    float cutMask;      // 0 on outer zest peel, 1 on sliced cross-section face
    float flavedoRim;   // 1 on outer orange-ruby zest edge of cut face
    float pithMask;     // 1 on spongy white albedo ring & central columella
    float septumMask;   // 1 on thin papery radial segment membranes
    float vesicleMask;  // 1 inside translucent juice carpel pockets
    float sacBulge;     // 0 in inter-vesicle valley, 1 at turgid sac crest
    float sacId;        // per-vesicle anthocyanin variation
    float segId;        // per-segment anthocyanin blush variation
    float oilDimple;    // outer peel oil-gland pore depth
    float radialNorm;   // r / R_FRUIT
};

void evalCrossSectionFace(vec2 xy, out float reliefZ, inout CitrusAnatomy a) {
    float r = length(xy);
    float ang = atan(xy.y, xy.x);
    a.radialNorm = clamp(r / R_FRUIT, 0.0, 1.2);

    // Subtle organic wave on segment dividers & albedo border
    float organicW = (fbm3(vec3(xy * 5.2, 1.4)) - 0.5) * 0.025;
    float angW = ang + organicW * 0.45 * smoothstep(0.05, 0.45, r);

    // 10 radial carpels (segments)
    float segFloat = (angW + PI) / TAU * N_SEGS;
    float segIdx = floor(segFloat);
    float segFrac = fract(segFloat) - 0.5; // [-0.5, +0.5] across each carpel
    a.segId = hash12(vec2(segIdx, 4.31));

    // Distance to nearest radial septum membrane (in physical units)
    float segHalfAng = PI / N_SEGS;
    float dAng = (0.5 - abs(segFrac)) * (TAU / N_SEGS); // angle to nearest septum
    float distToSeptum = r * sin(max(dAng, 0.0));

    // Radial zones:
    // - Central spongy star-shaped columella (r < 0.062)
    // - Juice carpel zone (r in [0.068, 0.472])
    // - White fibrous albedo pith (r in [0.472, 0.532])
    // - Outer flavedo zest rim (r in [0.532, 0.560])
    float rWarp = r + (fbm3(vec3(xy * 8.0, 2.7)) - 0.5) * 0.016;
    float starCore = 0.052 + 0.015 * cos(segFrac * TAU);
    float outerPulpR = 0.492 - 0.014 * smoothstep(0.32, 0.50, abs(segFrac)); // rounded carpel dorsal arch!

    // Carpel pocket interior SDF (positive inside juicy vesicle chamber)
    float dInner = rWarp - starCore;
    float dOuter = outerPulpR - rWarp;
    float dSep   = distToSeptum - 0.0068;
    float carpelSdf = smin(min(dInner, dOuter), dSep, 0.013);

    a.vesicleMask = smoothstep(-0.004, 0.010, carpelSdf);
    a.flavedoRim  = smoothstep(R_FRUIT - 0.036, R_FRUIT - 0.012, rWarp);
    // White pith includes outer albedo ring + central spongy columella
    float outerPith = smoothstep(outerPulpR - 0.010, outerPulpR + 0.012, rWarp) * (1.0 - a.flavedoRim);
    float corePith  = 1.0 - smoothstep(starCore - 0.006, starCore + 0.016, rWarp);
    a.pithMask = clamp(outerPith + corePith, 0.0, 1.0);
    // Thin papery translucent radial membranes between segments
    a.septumMask = (1.0 - smoothstep(0.003, 0.015, distToSeptum))
                 * smoothstep(starCore - 0.01, starCore + 0.03, rWarp)
                 * (1.0 - smoothstep(outerPulpR - 0.01, outerPulpR + 0.02, rWarp));

    // TURGID 3D CHEVRON-PACKED SPINDLE JUICE VESICLES!
    // Rotate xy into this segment's canonical frame (+x radial outward, y across segment)
    float segCenterAng = (segIdx + 0.5) / N_SEGS * TAU - PI;
    vec2 segXY = rot2(-segCenterAng) * xy;
    // Slight organic flow warp inside the carpel
    vec2 flowW = vec2(
        fbm3(vec3(xy * 11.0, 3.1)) - 0.5,
        fbm3(vec3(xy * 11.0, 7.5)) - 0.5
    ) * 0.022;
    segXY += flowW;

    // Chevron alignment: vesicles grow from the dorsal (outer) wall inward at ~32 deg chevron angle!
    float chevU = segXY.x * 0.85 - abs(segXY.y) * 0.52;
    float chevV = segXY.y * 0.85 + sign(segXY.y + 1e-4) * segXY.x * 0.34;
    // Anisotropic spindle aspect ratio (~2.8:1 elongated teardrop sacs!)
    vec2 vesUV = vec2(chevU * 14.5, chevV * 37.0) + vec2(segIdx * 3.7, segIdx * 5.3);
    vec3 vSac = voronoi2D(vesUV);

    // Secondary smaller nested micro-vesicles tucked near outer arc and crevices
    vec2 vesUV2 = vec2(chevU * 23.0 + 4.1, chevV * 54.0 + 2.3);
    vec3 vSac2 = voronoi2D(vesUV2);

    // Plump rounded turgid capsule profile: high-curvature glossy teardrop sac catching crisp specular glints!
    float dome1 = pow(smoothstep(0.012, 0.26, vSac.y), 0.62) * (1.0 - 0.42 * vSac.x * vSac.x);
    float dome2 = smoothstep(0.02, 0.24, vSac2.y) * 0.20;
    a.sacBulge = clamp(dome1 * 0.90 + dome2 * 0.22, 0.0, 1.0);
    a.sacId = vSac.z;

    // Subtle glistening surface-tension meniscus shimmer driven by uTime
    float shimmer = sin(loopAngle(1.6) + segXY.x * 32.0 + segXY.y * 20.0) * 0.0014 * a.vesicleMask;

    // True 3D sculpted cut-face relief: plump rounded sacs (+0.025) with deep glistening crevices!
    float pithMicro = (fbm3(vec3(xy * 26.0, 0.8)) - 0.5) * 0.0045;
    float sacElev   = (a.sacBulge - 0.30) * 0.026 * a.vesicleMask;
    float sepElev   = a.septumMask * 0.0045;
    float coreDip   = -0.007 * corePith * (1.0 - smoothstep(0.0, 0.045, r));

    reliefZ = pithMicro + sacElev + sepElev + coreDip + shimmer;
}

CitrusAnatomy evalHalfOrangeLocal(vec3 q, bool needDetail) {
    CitrusAnatomy a;
    a.cutMask = 0.0;
    a.flavedoRim = 0.0;
    a.pithMask = 0.0;
    a.septumMask = 0.0;
    a.vesicleMask = 0.0;
    a.sacBulge = 0.5;
    a.sacId = 0.5;
    a.segId = 0.5;
    a.oilDimple = 0.0;
    a.radialNorm = 0.0;

    // Fast outer bounding sphere
    float bDist = length(q) - (R_FRUIT + 0.08);
    if (bDist > 0.16) {
        a.d = bDist;
        return a;
    }

    // Slightly oblate natural citrus spheroid with subtle organic waviness
    vec3 sp = q * vec3(1.0, 1.0, 1.06);
    float dSphere = (length(sp) - R_FRUIT) * 0.94;
    float organicLobe = (fbm3(q * 3.8) - 0.5) * 0.010;

    // Dense 3D oil-gland dimples on outer citrus peel (flavedo)
    float dimple = 0.0;
    if (abs(dSphere) < 0.06 && q.z < 0.05) {
        float vf = voronoi3DF1(q * 34.0);
        // Sunken circular oil-gland pore pits!
        dimple = smoothstep(0.32, 0.06, vf);
        a.oilDimple = dimple;
    }
    float dOuter = dSphere + organicLobe + dimple * 0.0048;

    // Equatorial cross-section cut plane at z = 0 (solid lies in z <= reliefZ)
    float reliefZ = 0.0;
    if (needDetail || abs(q.z) < 0.10) {
        evalCrossSectionFace(q.xy, reliefZ, a);
    }
    float dPlane = q.z - reliefZ;

    // Crisp freshly sliced bevel
    float dCut = smax(dOuter, dPlane, 0.006);
    a.cutMask = smoothstep(-0.010, 0.004, dPlane - dOuter);
    a.d = dCut;
    return a;
}

// Companion translucent blood orange crescent wedge (approx 48 deg slice of the sphere)
CitrusAnatomy evalWedgeLocal(vec3 q, bool needDetail) {
    CitrusAnatomy a;
    a.cutMask = 0.0;
    a.flavedoRim = 0.0;
    a.pithMask = 0.0;
    a.septumMask = 0.0;
    a.vesicleMask = 0.0;
    a.sacBulge = 0.5;
    a.sacId = 0.5;
    a.segId = 0.5;
    a.oilDimple = 0.0;
    a.radialNorm = 0.0;

    float bDist = length(q) - (R_FRUIT + 0.08);
    if (bDist > 0.16) {
        a.d = bDist;
        return a;
    }

    vec3 sp = q * vec3(1.0, 1.0, 1.05);
    float dSphere = (length(sp) - R_FRUIT * 0.94) * 0.94;
    float dimple = 0.0;
    if (abs(dSphere) < 0.05) {
        dimple = smoothstep(0.32, 0.06, voronoi3DF1(q * 34.0));
        a.oilDimple = dimple;
    }
    float dOuter = dSphere + dimple * 0.0045;

    // Wedge defined by two flat planar cuts meeting at the orange axis (x-axis)
    // Keep y >= 0 (flat bottom cut) and tilted top cut (angle 50 deg), plus front/back face!
    float dBottom = -q.y;
    // Second plane slicing a 52-degree citrus wedge
    float dTop = dot(q.yz, vec2(sin(0.92), -cos(0.92)));
    // Wait: make a classic quarter-moon half-slice crescent!
    // Front cut at z = +0.075, back cut at z = -0.075, bottom cut at y = 0 (keep y <= 0? no, keep y >= 0, arch downward!)
    float reliefF = 0.0;
    float reliefB = 0.0;
    if (needDetail || abs(q.z) < 0.14 || abs(q.y - 0.04) < 0.08) {
        evalCrossSectionFace(q.xy, reliefF, a);
        reliefB = reliefF * 0.6;
    }
    // Sculpt longitudinal spindle-vesicle ridges along the top flat chord cut (q.y ~ 0.04)
    // so the top slice shows true wet radial sacs + white pith margins instead of a blank band!
    float chordVes = 0.0;
    float rChord = length(q.xz);
    float onTopChord = smoothstep(0.015, 0.042, q.y);
    if (onTopChord > 0.01 && abs(q.x) < 0.455 && abs(q.x) > 0.055) {
        vec3 vTop = voronoi2D(vec2(q.x * 16.0, q.z * 42.0));
        float topDome = pow(smoothstep(0.015, 0.25, vTop.y), 0.65);
        chordVes = (topDome - 0.35) * 0.014;
        if (needDetail) {
            float topMask = smoothstep(0.02, 0.036, q.y);
            float topPulp = smoothstep(0.052, 0.075, abs(q.x)) * (1.0 - smoothstep(0.445, 0.470, abs(q.x)));
            a.vesicleMask = mix(a.vesicleMask, topPulp, topMask);
            a.pithMask    = mix(a.pithMask, (1.0 - topPulp) * (1.0 - smoothstep(0.49, 0.51, abs(q.x))), topMask);
            a.flavedoRim  = mix(a.flavedoRim, smoothstep(0.485, 0.515, abs(q.x)), topMask);
            a.sacBulge    = mix(a.sacBulge, topDome, topMask);
            a.sacId       = mix(a.sacId, vTop.z, topMask);
        }
    }
    float dFront = q.z - (0.075 + reliefF * 0.72);
    float dBack  = -q.z - (0.075 + reliefB * 0.50);
    float dChord = q.y - (0.04 + chordVes);

    float dSlice = max(max(dFront, dBack), dChord);
    float dWedge = smax(dOuter, dSlice, 0.007);
    a.cutMask = smoothstep(-0.012, 0.004, dSlice - dOuter);
    a.d = dWedge;
    return a;
}

// ----------------------------------------------------------------------------
// World-Space Transforms
// ----------------------------------------------------------------------------

vec3 toHalfLocal(vec3 p) {
    // Hero blood orange hemisphere resting cleanly on the slate without bottom clipping
    vec3 q = p - vec3(-0.26, 0.52, 0.06);
    float sway = sin(loopAngle(0.50)) * 0.06;
    q.xz = rot2(-0.34 + sway) * q.xz;
    // Tilt cut face upward ~28 deg so viewer sees both the glowing radial sacs & dimpled zest rim
    q.yz = rot2(-0.48) * q.yz;
    return q;
}

vec3 toWedgeLocal(vec3 p) {
    // Companion translucent crescent slice cleanly separated beside the hemisphere; slides out on uOpen
    float openAmt = clamp(uOpen, 0.0, 1.0);
    vec3 posW = mix(vec3(0.56, 0.49, 0.20), vec3(0.76, 0.49, 0.26), openAmt);
    vec3 q = p - posW;
    q.xz = rot2(0.54 + openAmt * 0.20) * q.xz;
    q.yz = rot2(-0.20) * q.yz;
    q.xy = rot2(-0.10) * q.xy;
    return q;
}

// ----------------------------------------------------------------------------
// Scene Map
// ----------------------------------------------------------------------------

struct SceneHit {
    float d;
    int matId;
    CitrusAnatomy citrus;
    vec3 localP;
};

SceneHit mapSceneFull(vec3 p, bool needDetail) {
    SceneHit hit;
    hit.d = p.y;
    hit.matId = MAT_BENCH;
    hit.localP = p;

    vec3 qH = toHalfLocal(p);
    CitrusAnatomy cH = evalHalfOrangeLocal(qH, needDetail);
    if (cH.d < hit.d) {
        hit.d = cH.d;
        hit.matId = MAT_HALF;
        hit.citrus = cH;
        hit.localP = qH;
    }

    vec3 qW = toWedgeLocal(p);
    CitrusAnatomy cW = evalWedgeLocal(qW, needDetail);
    if (cW.d < hit.d) {
        hit.d = cW.d;
        hit.matId = MAT_WEDGE;
        hit.citrus = cW;
        hit.localP = qW;
    }

    return hit;
}

float map(vec3 p) {
    return mapSceneFull(p, false).d;
}

float mapHeroOnly(vec3 p) {
    float dH = evalHalfOrangeLocal(toHalfLocal(p), false).d;
    float dW = evalWedgeLocal(toWedgeLocal(p), false).d;
    return min(dH, dW);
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
// Lighting, Shadows, AO, Subsurface Translucency, Studio Env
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
        float h = 0.008 + 0.036 * float(i);
        float d = map(p + N * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.35 * occ, 0.08, 1.0);
}

float calcSSS(vec3 p, vec3 N, vec3 L) {
    vec3 dir = normalize(L - N * 0.22);
    float acc = 0.0;
    acc += clamp(mapHeroOnly(p + dir * 0.045) / 0.045, 0.0, 1.0) * 0.45;
    acc += clamp(mapHeroOnly(p + dir * 0.13)  / 0.13,  0.0, 1.0) * 0.35;
    acc += clamp(mapHeroOnly(p + dir * 0.28)  / 0.28,  0.0, 1.0) * 0.20;
    return clamp(acc, 0.0, 1.0);
}

float benchContactShadow(vec3 p) {
    float dH = length((p.xz - vec2(-0.20, 0.05)) * vec2(1.0, 1.05));
    float dW = length((p.xz - vec2(0.46, 0.02)) * vec2(1.1, 1.45));
    float sH = smoothstep(0.18, 0.64, dH);
    float sW = smoothstep(0.10, 0.46, dW);
    return mix(0.24, 1.0, min(sH, sW));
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
        vec3 base = mix(vec3(0.20), vec3(0.56), smoothstep(-0.25, 0.72, y));
        float keyBox = smoothstep(0.42, 0.88, dot(rd, normalize(vec3(-0.58, 0.65, 0.48))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.65, 0.42, 0.55))));
        return base + vec3(0.54) * keyBox + vec3(0.22) * fillBox;
    } else if (lightMode == 2) {
        vec3 base = mix(vec3(0.10, 0.105, 0.115), vec3(0.28, 0.29, 0.30), smoothstep(-0.20, 0.75, y));
        float keyBox = smoothstep(0.52, 0.90, dot(rd, normalize(vec3(-0.90, 0.24, 0.34))));
        return base + vec3(0.88, 0.76, 0.62) * keyBox;
    } else if (lightMode == 3) {
        vec3 base = mix(vec3(0.11, 0.11, 0.12), vec3(0.35, 0.34, 0.35), smoothstep(-0.25, 0.78, y));
        float sunHalo = pow(max(dot(rd, normalize(vec3(-0.15, 0.42, -0.89))), 0.0), 6.0);
        return base + vec3(1.18, 0.76, 0.44) * sunHalo * 0.85;
    } else {
        // Cool honed charcoal-slate culinary studio making crimson & tangerine pop!
        vec3 lowCol  = vec3(0.18, 0.185, 0.195);
        vec3 midCol  = vec3(0.30, 0.31, 0.325);
        vec3 highCol = vec3(0.45, 0.46, 0.475);
        vec3 base = mix(lowCol, midCol, smoothstep(-0.25, 0.18, y));
        base = mix(base, highCol, smoothstep(0.15, 0.80, y));
        float keyBox  = smoothstep(0.44, 0.88, dot(rd, normalize(vec3(-0.56, 0.64, 0.50))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.68, 0.44, 0.54))));
        float rimBox  = smoothstep(0.60, 0.94, dot(rd, normalize(vec3(0.40, 0.50, -0.74))));
        return base + vec3(0.75, 0.71, 0.65) * keyBox
                    + vec3(0.24, 0.27, 0.32) * fillBox
                    + vec3(0.45, 0.35, 0.26) * rimBox;
    }
}

vec3 evalDirectLight(
    vec3 N, vec3 V, vec3 L, vec3 Lcol,
    vec3 albedo, float roughness, vec3 F0,
    float coatW, float coatR,
    vec3 sssCol, float sssAmt
) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.010);
    float k = (roughness + 1.0);
    k = (k * k) * 0.125;

    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, k);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;

    // Ultra-crisp wet citrus juice meniscus clearcoat
    float aC = max(coatR * coatR, 0.0022);
    float Dc = D_GGX(NoH, aC);
    float Gc = G_Smith(NoV, NoL, 0.06);
    vec3 Fc = F_Schlick(VoH, vec3(0.048));
    vec3 coat = coatW * (Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4);

    // Beer-Lambert jewel-like stained-glass citrus subsurface transmission!
    float backLit = pow(clamp(dot(V, -L + N * 0.32), 0.0, 1.0), 2.4);
    float wrapDiff = clamp((dot(N, L) + 0.48) / 1.48, 0.0, 1.0);
    vec3 sss = sssCol * sssAmt * (0.36 * wrapDiff + 1.15 * backLit) * 0.65;

    return ((diff + spec + coat) * NoL + sss) * Lcol;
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
    vec3 bumpN;
};

SurfaceMat evalMaterial(vec3 p, vec3 N, SceneHit hit) {
    SurfaceMat m;
    m.bumpN = N;
    m.coatWeight = 0.0;
    m.coatRough = 0.25;
    m.sssCol = vec3(0.95, 0.14, 0.06);
    m.sssAmount = 0.0;
    m.F0 = vec3(0.04);

    if (hit.matId == MAT_BENCH) {
        // Cool dark honed stoneware slate + glistening spilled ruby citrus juice puddle & beads
        float stoneL = fbm3(vec3(p.xz * 2.5, 1.2));
        float stoneF = vnoise(vec3(p.xz * 28.0, 5.1));
        vec3 baseCol = mix(vec3(0.15, 0.155, 0.165), vec3(0.22, 0.225, 0.235), stoneL);
        baseCol += (stoneF - 0.5) * 0.022;

        // Crisp glossy spilled blood-orange ruby juice meniscus puddle & beaded micro-droplets
        float jWarp = (fbm3(vec3(p.xz * 7.5, 2.3)) - 0.5) * 0.065;
        float dPud  = length((p.xz - vec2(0.16, 0.44)) * vec2(0.95, 1.32)) + jWarp;
        float puddle1 = 1.0 - smoothstep(0.155, 0.172, dPud);
        float pudRim  = smoothstep(0.125, 0.160, dPud) * puddle1; // Beer-Lambert dark liquid meniscus rim!
        float drop1   = 1.0 - smoothstep(0.021, 0.026, length(p.xz - vec2(-0.08, 0.60)));
        float drop2   = 1.0 - smoothstep(0.014, 0.018, length(p.xz - vec2(0.45, 0.52)));
        float drop3   = 1.0 - smoothstep(0.010, 0.013, length(p.xz - vec2(0.04, 0.66)));
        float wetJuice = clamp(puddle1 + drop1 + drop2 + drop3, 0.0, 1.0);

        vec3 juiceTint = mix(vec3(0.26, 0.016, 0.024), vec3(0.14, 0.008, 0.015), pudRim);
        m.albedo = mix(baseCol, juiceTint, wetJuice * 0.78);
        m.roughness = clamp(mix(0.58 + 0.14 * stoneL, 0.035, wetJuice), 0.03, 0.84);
        m.coatWeight = wetJuice * 0.98;
        m.coatRough = 0.025;
        m.F0 = vec3(0.042);
        return m;
    }

    vec3 q = hit.localP;
    CitrusAnatomy c = hit.citrus;

    // 1) OUTER FLAVEDO (Rich sunset-tangerine peel blushing deeply into blood-orange crimson with dimpled oil glands!)
    float peelBlush = fbm3(q * 3.6 + vec3(2.1, 0.7, 3.8));
    vec3 sunsetOrange = vec3(0.84, 0.22, 0.016);
    vec3 bloodBlush   = vec3(0.38, 0.028, 0.032);
    vec3 peelCol = mix(sunsetOrange, bloodBlush, smoothstep(0.34, 0.70, peelBlush));
    peelCol *= 1.0 - 0.26 * c.oilDimple;
    float peelRough = clamp(0.28 + 0.16 * c.oilDimple, 0.18, 0.54);
    float peelCoat  = 0.44 * (1.0 - 0.5 * c.oilDimple);

    // 2) CUT CROSS-SECTION FACE:
    // White fibrous matte albedo pith & central columella
    float pithFiber = fbm3(vec3(q.xy * 26.0, 1.8));
    vec3 pithCol = vec3(0.86, 0.83, 0.75) * (0.90 + 0.14 * pithFiber);
    // Faint rose-orange staining right at the pith-to-vesicle rim
    pithCol = mix(pithCol, vec3(0.82, 0.44, 0.36), smoothstep(0.46, 0.48, c.radialNorm * R_FRUIT) * 0.18);

    // Thin papery translucent septa (slightly tinted by underlying ruby juice!)
    vec3 septumCol = vec3(0.84, 0.68, 0.62);

    // VARIEGATED BLOOD ORANGE JUICE VESICLES!
    // Large-scale anthocyanin blush gradient across segments + per-vesicle cellular richness!
    float anthoField = fbm3(vec3(q.xy * 4.2 + vec2(1.4, -0.8), 2.1));
    float rimAntho   = smoothstep(0.18, 0.84, c.radialNorm); // Moro/Tarocco concentrates ruby near outer rim!
    float anthoAmt   = clamp(0.28 + 0.48 * rimAntho + 0.42 * (anthoField - 0.45) + 0.26 * (c.segId - 0.5) + 0.22 * (c.sacId - 0.5), 0.0, 1.0);

    vec3 tangerineGold = vec3(0.66, 0.125, 0.008);
    vec3 scarletRed    = vec3(0.35, 0.016, 0.014);
    vec3 rubyGarnet    = vec3(0.13, 0.005, 0.012);
    vec3 blackCherry   = vec3(0.055, 0.002, 0.009);

    vec3 vesCol = mix(tangerineGold, scarletRed, smoothstep(0.08, 0.44, anthoAmt));
    vesCol = mix(vesCol, rubyGarnet, smoothstep(0.36, 0.74, anthoAmt));
    vesCol = mix(vesCol, blackCherry, smoothstep(0.72, 1.0, anthoAmt) * 0.80);

    // Rich juicy translucent internal depth shading across each bulging turgid sac
    vesCol *= mix(0.36, 1.28, smoothstep(0.06, 0.92, c.sacBulge));
    float wallGlint = smoothstep(0.18, 0.04, abs(c.sacBulge - 0.30)) * 0.08;
    vesCol += vec3(0.32, 0.06, 0.04) * wallGlint;

    // Combine cut-face layers
    vec3 cutCol = pithCol;
    cutCol = mix(cutCol, vesCol, c.vesicleMask);
    cutCol = mix(cutCol, septumCol, c.septumMask * 0.76);
    cutCol = mix(cutCol, peelCol, c.flavedoRim * 0.94);

    // Dramatic roughness & gloss contrast: dry matte pith vs dripping glossy turgid vesicles!
    float cutRough = mix(0.76, 0.075, c.vesicleMask);
    cutRough = mix(cutRough, 0.44, c.septumMask * 0.80);
    cutRough = mix(cutRough, peelRough, c.flavedoRim);

    float cutCoat = mix(0.02, 0.98, c.vesicleMask);
    cutCoat = mix(cutCoat, 0.32, c.septumMask * 0.75);
    cutCoat = mix(cutCoat, peelCoat, c.flavedoRim);

    float cm = c.cutMask;
    m.albedo     = mix(peelCol, cutCol, cm);
    m.roughness  = clamp(mix(peelRough, cutRough, cm), 0.045, 0.86);
    m.F0         = mix(vec3(0.040), mix(vec3(0.032), vec3(0.050), c.vesicleMask), cm);
    m.coatWeight = mix(peelCoat, cutCoat, cm);
    m.coatRough  = mix(0.20, mix(0.26, 0.032, c.vesicleMask), cm);

    // Jewel-like stained-glass ruby-to-amber subsurface color (stronger on thin companion wedge!)
    vec3 vesSSS = mix(vec3(1.0, 0.34, 0.05), vec3(0.96, 0.07, 0.07), anthoAmt);
    float wedgeBoost = (hit.matId == MAT_WEDGE) ? 1.35 : 1.0;
    m.sssCol    = mix(vec3(0.95, 0.35, 0.08), mix(vec3(0.88, 0.78, 0.62), vesSSS, c.vesicleMask), cm);
    m.sssAmount = clamp(mix(0.22, mix(0.28, 0.96 * wedgeBoost, c.vesicleMask), cm), 0.0, 1.35);

    // Subtle micro-bump on fibrous albedo & outer peel grain (keep wet vesicles glass-smooth!)
    float bAmp = mix(0.00018, mix(0.00024, 0.00005, c.vesicleMask), cm);
    vec3 e = vec3(0.0018, 0.0, 0.0);
    float n0 = vnoise(q * 82.0);
    vec3 g = vec3(
        vnoise((q + e.xyy) * 82.0) - n0,
        vnoise((q + e.yxy) * 82.0) - n0,
        vnoise((q + e.yyx) * 82.0) - n0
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

    for (int i = 0; i < 135; i++) {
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
        float stepScale = (length(p - vec3(0.10, 0.42, 0.05)) < 1.15) ? 0.52 : 0.88;
        t += max(d * stepScale, eps * 0.35);
        if (t > MAX_DIST) break;
    }
    return -1.0;
}

void setupCamera(int camMode, out vec3 ro, out vec3 ta, out float focal) {
    float drift = sin(loopAngle(0.52)) * 0.08;
    if (camMode == 1) {
        // ~2.5x macro close-up across 3 radial carpels, papery septa & chevron-packed spindle vesicles
        ro = vec3(-0.12 + drift * 0.35, 0.90, 1.00);
        ta = vec3(-0.24, 0.50, 0.06);
        focal = 1.72;
    } else {
        // Hero 3/4 editorial framing showing full cross-section hemisphere + translucent crescent wedge
        ro = vec3(0.22 + drift, 1.28, 2.38);
        ta = vec3(0.08, 0.46, 0.06);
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
            // Grazing raking light carving every bulging spindle juice sac & dimpled peel pore
            keyDir  = normalize(vec3(-0.92, 0.24, 0.30));
            keyCol  = vec3(3.05, 2.65, 2.18);
            fillDir = normalize(vec3(0.58, 0.62, 0.52));
            fillCol = vec3(0.42, 0.45, 0.50);
            rimDir  = normalize(vec3(0.58, 0.44, -0.68));
            rimCol  = vec3(1.00, 0.76, 0.58);
            shadowK = 14.0;
        } else if (uLightMode == 3) {
            // Dramatic stained-glass backlighting illuminating the translucent ruby-tangerine vesicles!
            keyDir  = normalize(vec3(-0.18, 0.46, -0.87));
            keyCol  = vec3(3.85, 2.70, 1.75);
            fillDir = normalize(vec3(-0.28, 0.50, 0.82));
            fillCol = vec3(0.70, 0.72, 0.78);
            rimDir  = normalize(vec3(0.60, 0.46, -0.64));
            rimCol  = vec3(1.75, 1.18, 0.78);
            shadowK = 8.0;
        } else {
            // Mode 0: Sculpted dramatic citrus lighting catching sharp wet specular highlights across every sac dome!
            keyDir  = normalize(vec3(-0.68, 0.56, 0.48));
            keyCol  = vec3(2.80, 2.58, 2.26);
            fillDir = normalize(vec3(0.70, 0.44, 0.56));
            fillCol = vec3(0.42, 0.46, 0.54);
            rimDir  = normalize(vec3(0.46, 0.54, -0.70));
            rimCol  = vec3(1.45, 1.05, 0.76);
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
                               mat.sssCol, sssKey);
        col += evalDirectLight(N, V, fillDir, fillCol * ao,
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.5, mat.coatRough,
                               mat.sssCol, mat.sssAmount * 0.16);
        col += evalDirectLight(N, V, rimDir, rimCol * mix(0.32, 1.0, ao),
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.80, mat.coatRough,
                               mat.sssCol, sssRim);

        // Indirect IBL + juicy ruby internal bounce
        vec3 R = reflect(-V, N);
        vec3 envSpec = sampleStudioEnv(R, uLightMode);
        vec3 envDiff = sampleStudioEnv(N, uLightMode);
        float NoV = max(dot(N, V), 0.001);
        vec3 Fenv = mat.F0 + (max(vec3(1.0 - mat.roughness), mat.F0) - mat.F0)
                  * pow(clamp(1.0 - NoV, 0.0, 1.0), 5.0);

        vec3 multiBounceAO = mix(mat.albedo * vec3(0.95, 0.28, 0.22) * 0.42, vec3(1.0), ao);
        if (uLightMode == 1) multiBounceAO = vec3(mix(0.24, 1.0, ao));

        vec3 iblDiff = envDiff * mat.albedo * multiBounceAO * 0.52;
        float specOcc = clamp(ao * 0.85 + 0.15, 0.0, 1.0);
        vec3 iblSpec = envSpec * Fenv * (1.0 - mat.roughness * 0.68) * specOcc * 0.60;
        vec3 iblCoat = envSpec * F_Schlick(NoV, vec3(0.048)) * mat.coatWeight * (1.0 - mat.coatRough) * specOcc * 0.72;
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
