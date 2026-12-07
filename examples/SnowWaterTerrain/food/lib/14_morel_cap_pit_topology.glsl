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
// 14_morel_cap_pit_topology.glsl
// Wild True Morel (Morchella esculenta / elata) Cap Pit Topology:
// Deeply Sculpted 3D Anastomosing Honeycomb Reticulum of Sinuous Pale-Buff
// Sterile Ridges, Vertically Elongated Concave Hymenial Pits (Alveoli),
// Secondary Cross-Septa, Mealy Furfuraceous Fluted Ivory Stipe, and Companion
// Longitudinal Cutaway Exposing the True Continuous Hollow Chamber
// ============================================================================

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
const float MAX_DIST = 14.0;
const float SURF_EPS = 0.00050;

const int MAT_BENCH   = 0;
const int MAT_MOREL_A = 1; // Tall upright hero morel
const int MAT_MOREL_B = 2; // Companion longitudinally halved hollow morel

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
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
        p = m * p * 2.03 + vec3(9.7, 4.3, 7.1);
        a *= 0.5;
    }
    return v;
}

// 3D Voronoi exact edge distance returning vec3(F1, edgeDist, cellId)
vec3 voronoi3DEdge(vec3 x) {
    vec3 n = floor(x);
    vec3 f = x - n;

    vec3 mr = vec3(0.0);
    float md = 8.0;
    vec3 bestCell = n;

    // Pass 1: find closest site
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = 0.14 + 0.72 * hash33(n + g);
                vec3 r = g + o - f;
                float d = dot(r, r);
                if (d < md) {
                    md = d;
                    mr = r;
                    bestCell = n + g;
                }
            }
        }
    }

    // Pass 2: exact perpendicular distance to Voronoi ridge bisector planes (Quilez)
    float edgeD = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = 0.14 + 0.72 * hash33(n + g);
                vec3 r = g + o - f;
                vec3 dr = r - mr;
                float dr2 = dot(dr, dr);
                if (dr2 > 1e-5) {
                    float d = 0.5 * (dot(r, r) - md) * inversesqrt(dr2);
                    edgeD = min(edgeD, d);
                }
            }
        }
    }
    return vec3(sqrt(max(md, 0.0)), max(edgeD, 0.0), hash13(bestCell + 13.7));
}

// Fast 3D Voronoi F2-F1 for secondary cross-septa inside deep pits
float voronoi3DSubRidge(vec3 x) {
    vec3 n = floor(x);
    vec3 f = x - n;
    float md1 = 8.0;
    float md2 = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = 0.16 + 0.68 * hash33(n + g);
                vec3 r = g + o - f;
                float d = dot(r, r);
                if (d < md1) {
                    md2 = md1;
                    md1 = d;
                } else if (d < md2) {
                    md2 = d;
                }
            }
        }
    }
    return sqrt(max(md2, 0.0)) - sqrt(max(md1, 0.0));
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
// True Morel (Morchella) Geometry & Anastomosing Pit Reticulum
// ----------------------------------------------------------------------------
// Local coordinates:
//   y in [0.0, 1.08]
//   Stipe (stem): y in [0.0, 0.44] (fluted creamy stalk, bulbous at base)
//   Cap (pileus): y in [0.38, 1.06] (ovoid-conical sponge-like honeycomb crown)

float morelCapRadius(float y) {
    // y in [0.38, 1.06] -> t in [0, 1]
    float t = clamp((y - 0.38) / 0.68, 0.0, 1.0);
    // Elongated conical-ovoid Morchella silhouette: widest near lower third, rounded conical apex
    float profile = sin(pow(clamp(t, 0.0001, 1.0), 0.62) * PI);
    float coneTaper = mix(1.06, 0.72, t);
    return max(0.285 * profile * coneTaper, 0.001);
}

float morelStipeRadius(float y) {
    // y in [0.0, 0.46] -> t in [0, 1]
    float t = clamp(y / 0.46, 0.0, 1.0);
    // Slightly bulbous fluted base, gracefully waisted mid-stipe, flares slightly at cap collar
    float baseBulb = 0.055 * exp(-t * t * 14.0);
    float collar   = 0.025 * exp(-pow((t - 1.0) / 0.22, 2.0));
    return 0.118 + baseBulb + collar - 0.015 * sin(t * PI);
}

struct MorelEval {
    float d;
    float capMask;     // 0 on stipe, 1 on honeycomb pileus cap
    float ridgeCrest;  // 0 deep inside dark hymenial pit, 1 on pale anastomosing ridge crest
    float pitId;       // per-pit organic sepia tint variation
    float hollowMask;  // 1 on exposed hollow interior chamber wall & sliced flesh edge
    float cutEdgeMask; // 1 right on sliced wall thickness cross-section
    float stipeFlute;  // longitudinal fold depth on stipe
};

MorelEval evalMorelLocal(vec3 p, bool isHalved, float openCut, bool needDetail) {
    MorelEval m;
    m.capMask = 0.0;
    m.ridgeCrest = 0.5;
    m.pitId = 0.5;
    m.hollowMask = 0.0;
    m.cutEdgeMask = 0.0;
    m.stipeFlute = 0.5;

    // Fast outer bounding capsule check
    float bDist = length(p - vec3(0.0, 0.54, 0.0)) - 0.68;
    if (bDist > 0.16) {
        m.d = bDist;
        return m;
    }

    // Subtle natural organic S-curve along fruiting body spine
    vec3 q = p;
    q.x -= 0.032 * sin(p.y * 4.2);
    q.z += 0.020 * sin(p.y * 3.1 + 0.8);

    float rXZ = length(q.xz);
    float ang = atan(q.z, q.x);

    // 1) OUTER CAP SILHOUETTE (y in [0.38, 1.06])
    float yCap = clamp(q.y, 0.38, 1.06);
    float rCap = morelCapRadius(yCap);
    // Gentle macro-lobe organic asymmetry on the cap
    float capMacroWobble = (fbm3(q * 3.2 + vec3(1.5, 0.0, 2.7)) - 0.5) * 0.028;
    rCap += capMacroWobble * smoothstep(0.38, 0.55, q.y);

    float dCapBase;
    if (rXZ < rCap && q.y >= 0.38 && q.y <= 1.06) {
        dCapBase = max(rXZ - rCap, max(0.38 - q.y, q.y - 1.06));
    } else {
        dCapBase = length(vec2(max(rXZ - rCap, 0.0), q.y - yCap));
    }
    dCapBase *= 0.82;

    // 2) ANASTOMOSING 3D HONEYCOMB PIT TOPOLOGY (Crinkled, fleshy, meandering wild Morchella folds!)
    float pitCarve = 0.0;
    if (dCapBase < 0.12 && q.y > 0.30) {
        // Two-scale organic sinuous warp melts straight Voronoi polygons into wild meandering morel folds!
        vec3 warp1 = vec3(
            fbm3(q * 6.8 + vec3(1.3, 4.1, 2.7)) - 0.5,
            fbm3(q * 6.8 + vec3(5.2, 1.9, 6.4)) - 0.5,
            fbm3(q * 6.8 + vec3(8.1, 7.3, 3.2)) - 0.5
        ) * 0.170;
        vec3 warp2 = vec3(
            vnoise(q * 19.0 + vec3(2.1, 5.4, 1.7)) - 0.5,
            vnoise(q * 19.0 + vec3(6.3, 2.8, 4.9)) - 0.5,
            vnoise(q * 19.0 + vec3(3.7, 8.2, 6.1)) - 0.5
        ) * 0.038;

        // Primary vertically-elongated anastomosing pit network
        vec3 pPit = (q + warp1 + warp2) * vec3(19.0, 11.4, 19.0);
        vec3 vPrim = voronoi3DEdge(pPit);
        float edge1 = vPrim.y;
        m.pitId = vPrim.z;

        // Organic varying ridge thickness + fleshy wrinkled/crinkled ridge tops & spongy pit walls!
        float ridgeVar = fbm3(q * 13.5 + vec3(3.2, 1.4, 5.7));
        float rThick = 0.052 + 0.032 * ridgeVar;
        float ridgeProfile = 1.0 - smoothstep(rThick, rThick + 0.19, edge1);
        float pitDepth = smoothstep(rThick + 0.015, rThick + 0.23, edge1);
        float concave = pitDepth * (0.72 + 0.28 * smoothstep(0.18, 0.42, edge1));

        // Secondary shallow meandering anastomosing cross-ribs subdividing deeper alveoli
        float edge2 = voronoi3DSubRidge((q + warp1 * 0.7 + warp2) * vec3(29.0, 23.0, 29.0));
        float subRib = (1.0 - smoothstep(0.032, 0.155, edge2)) * smoothstep(0.10, 0.23, edge1);

        // Multi-frequency organic fungal crinkle on ridge crests & velvety bump inside concave pits!
        float ridgeCrinkle = (fbm3(q * 36.0 + vec3(1.1, 3.7, 2.3)) - 0.5) * 0.0105 * (0.35 + 0.65 * ridgeProfile);
        float pitSpongy    = (vnoise(q * 62.0) - 0.5) * 0.0045;

        // Taper pit depth smoothly at cap-stipe collar & rounded apex
        float capEnv = smoothstep(0.37, 0.46, q.y) * (1.0 - 0.18 * smoothstep(0.96, 1.06, q.y));

        // Sculpted 3D relief: plump crinkled ridges (+0.009), deep velvety alveoli (-0.044), sub-septa (+0.012)
        pitCarve = (-0.009 * ridgeProfile + 0.044 * concave - 0.012 * subRib + ridgeCrinkle + pitSpongy) * capEnv;
        m.ridgeCrest = clamp(ridgeProfile * 0.88 + subRib * 0.36 + (1.0 - concave) * 0.14 + (ridgeCrinkle * 18.0), 0.0, 1.0);
    }
    float dCap = (dCapBase + pitCarve) * 0.58;

    // 3) FLUTED FURFURACEOUS STIPE (y in [0.0, 0.46])
    float yStipe = clamp(q.y, 0.0, 0.46);
    float rStipe = morelStipeRadius(yStipe);
    // Deep longitudinal organic folds/flutes along the stem (strongest near lower half)
    float fluteWarp = (fbm3(q * 7.5 + vec3(3.1, 0.8, 5.4)) - 0.5) * 0.55;
    float flute1 = cos(ang * 5.0 + fluteWarp * 2.2);
    float flute2 = cos(ang * 9.0 - fluteWarp * 1.8 + q.y * 4.0);
    float fluteEnv = smoothstep(0.45, 0.06, q.y);
    float fluteAmp = (0.015 * flute1 + 0.007 * flute2) * fluteEnv;
    // Fine mealy/bran-like furfuraceous bumps on stipe surface
    float mealBump = 0.0;
    if (needDetail || q.y < 0.48) {
        mealBump = (vnoise(q * 72.0) - 0.5) * 0.0045;
    }
    float rStipeMod = rStipe + fluteAmp + mealBump;

    float dStipe;
    if (rXZ < rStipeMod && q.y >= 0.0 && q.y <= 0.46) {
        dStipe = max(rXZ - rStipeMod, max(-q.y, q.y - 0.46));
    } else {
        dStipe = length(vec2(max(rXZ - rStipeMod, 0.0), q.y - yStipe));
    }
    dStipe *= 0.82;
    m.stipeFlute = clamp(0.5 + 0.5 * flute1, 0.0, 1.0);

    // Smooth botanical collar union of cap & stipe
    float dOuter = smin(dCap, dStipe, 0.022);
    m.capMask = smoothstep(0.36, 0.45, q.y + (dStipe - dCap) * 1.6);

    // 4) CONTINUOUS TRUE HOLLOW INTERIOR CHAMBER (Characteristic of true Morchella!)
    // Carved when isHalved == true (companion cutaway) OR openCut > 0.01 (uOpen on hero!)
    if (isHalved || openCut > 0.01) {
        // Inner hollow lumen follows both cap and stipe seamlessly from y = 0.03 to y = 0.94
        // Thick enough cap wall (0.102) so deep exterior alveoli NEVER puncture through!
        float innerR_cap   = max(morelCapRadius(clamp(q.y, 0.40, 0.96)) - 0.106, 0.010);
        float innerR_stipe = max(morelStipeRadius(clamp(q.y, 0.05, 0.46)) - 0.042, 0.022);
        float innerR = mix(innerR_stipe, innerR_cap, smoothstep(0.36, 0.48, q.y));
        float innerGran = (fbm3(q * 20.0 + vec3(2.2, 6.1, 1.4)) - 0.5) * 0.010;
        innerR += innerGran;

        float yIn = clamp(q.y, 0.05, 0.94);
        float dHollow;
        if (rXZ < innerR && q.y >= 0.05 && q.y <= 0.94) {
            dHollow = max(rXZ - innerR, max(0.05 - q.y, q.y - 0.94));
        } else {
            dHollow = length(vec2(max(rXZ - innerR, 0.0), q.y - yIn));
        }
        dHollow *= 0.80;

        // Subtract hollow cavity from solid outer body!
        float dShell = smax(dOuter, -dHollow, 0.012);

        // Longitudinal cutaway plane exposing the hollow interior!
        float cutZ = isHalved ? 0.0 : mix(0.38, -0.02, openCut);
        float dPlane = q.z - cutZ;
        float dCut = smax(dShell, dPlane, 0.007);

        // Classify whether hit is on the interior hollow chamber wall or sliced cross-section rim
        float onHollow = smoothstep(-0.016, 0.010, (-dHollow) - dOuter);
        float onCutRim = smoothstep(-0.012, 0.006, dPlane - dShell);
        m.hollowMask  = clamp(max(onHollow, onCutRim * 0.85), 0.0, 1.0);
        m.cutEdgeMask = onCutRim;
        m.d = dCut;
    } else {
        m.d = dOuter;
    }

    return m;
}

// ----------------------------------------------------------------------------
// World-Space Transforms for Hero Upright Morel & Companion Cutaway Morel
// ----------------------------------------------------------------------------

vec3 toMorelALocal(vec3 p) {
    // Tall proud upright hero morel slightly left-of-center with subtle organic breeze sway
    vec3 q = p - vec3(-0.22, 0.0, 0.08);
    float sway = sin(loopAngle(0.72)) * 0.032;
    // Gentle living breeze sway bending mostly in the upper cap
    q.x -= sway * q.y * q.y;
    q.xz = rot2(-0.24 + sin(loopAngle(0.45)) * 0.08) * q.xz;
    // Slight natural growth lean
    q.xy = rot2(0.055) * q.xy;
    return q;
}

vec3 toMorelBLocal(vec3 p) {
    // Companion longitudinally-halved morel resting completely intact & notch-free on the walnut board
    vec3 q = p - vec3(0.47, 0.27, 0.07);
    q.xz = rot2(0.34) * q.xz;
    q.xy = rot2(-1.18) * q.xy;
    q.yz = rot2(-0.66) * q.yz;
    q.y += 0.48;
    return q;
}

// ----------------------------------------------------------------------------
// Scene Map
// ----------------------------------------------------------------------------

struct SceneHit {
    float d;
    int matId;
    MorelEval morel;
    vec3 localP;
};

SceneHit mapSceneFull(vec3 p, bool needDetail) {
    SceneHit hit;
    hit.d = p.y;
    hit.matId = MAT_BENCH;
    hit.localP = p;

    float openAmt = clamp(uOpen, 0.0, 1.0);

    // Hero upright morel A
    vec3 qA = toMorelALocal(p);
    MorelEval mA = evalMorelLocal(qA, false, openAmt, needDetail);
    if (mA.d < hit.d) {
        hit.d = mA.d;
        hit.matId = MAT_MOREL_A;
        hit.morel = mA;
        hit.localP = qA;
    }

    // Companion halved hollow morel B
    vec3 qB = toMorelBLocal(p);
    MorelEval mB = evalMorelLocal(qB, true, 0.0, needDetail);
    if (mB.d < hit.d) {
        hit.d = mB.d;
        hit.matId = MAT_MOREL_B;
        hit.morel = mB;
        hit.localP = qB;
    }

    return hit;
}

float map(vec3 p) {
    return mapSceneFull(p, false).d;
}

float mapHeroOnly(vec3 p) {
    float openAmt = clamp(uOpen, 0.0, 1.0);
    float dA = evalMorelLocal(toMorelALocal(p), false, openAmt, false).d;
    float dB = evalMorelLocal(toMorelBLocal(p), true, 0.0, false).d;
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
    for (int i = 0; i < 44; i++) {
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
        float h = 0.010 + 0.040 * float(i);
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
    float dA = length(p.xz - vec2(-0.22, 0.08));
    float dB = length((p.xz - vec2(0.42, 0.02)) * vec2(0.72, 1.35));
    float sA = smoothstep(0.14, 0.50, dA);
    float sB = smoothstep(0.16, 0.58, dB);
    return mix(0.22, 1.0, min(sA, sB));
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
        return base + vec3(0.52) * keyBox + vec3(0.22) * fillBox;
    } else if (lightMode == 2) {
        vec3 base = mix(vec3(0.10, 0.095, 0.09), vec3(0.28, 0.27, 0.25), smoothstep(-0.20, 0.75, y));
        float keyBox = smoothstep(0.52, 0.90, dot(rd, normalize(vec3(-0.92, 0.24, 0.30))));
        return base + vec3(0.88, 0.76, 0.60) * keyBox;
    } else if (lightMode == 3) {
        vec3 base = mix(vec3(0.11, 0.105, 0.095), vec3(0.35, 0.33, 0.29), smoothstep(-0.25, 0.78, y));
        float sunHalo = pow(max(dot(rd, normalize(vec3(-0.18, 0.44, -0.88))), 0.0), 6.0);
        return base + vec3(1.10, 0.84, 0.52) * sunHalo * 0.78;
    } else {
        // Warm moody woodland-culinary studio backdrop
        vec3 lowCol  = vec3(0.20, 0.19, 0.175);
        vec3 midCol  = vec3(0.34, 0.325, 0.30);
        vec3 highCol = vec3(0.49, 0.475, 0.445);
        vec3 base = mix(lowCol, midCol, smoothstep(-0.25, 0.18, y));
        base = mix(base, highCol, smoothstep(0.15, 0.80, y));
        float keyBox  = smoothstep(0.44, 0.88, dot(rd, normalize(vec3(-0.56, 0.64, 0.50))));
        float fillBox = smoothstep(0.50, 0.90, dot(rd, normalize(vec3(0.68, 0.44, 0.54))));
        float rimBox  = smoothstep(0.60, 0.94, dot(rd, normalize(vec3(0.40, 0.52, -0.72))));
        return base + vec3(0.72, 0.66, 0.56) * keyBox
                    + vec3(0.22, 0.24, 0.26) * fillBox
                    + vec3(0.42, 0.36, 0.26) * rimBox;
    }
}

vec3 evalDirectLight(
    vec3 N, vec3 V, vec3 L, vec3 Lcol,
    vec3 albedo, float roughness, vec3 F0,
    float coatW, float coatR,
    vec3 sssCol, float sssAmt, float sheenAmt
) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a = max(roughness * roughness, 0.018);
    float k = (roughness + 1.0);
    k = (k * k) * 0.125;

    float D = D_GGX(NoH, a);
    float G = G_Smith(NoV, NoL, k);
    vec3 F = F_Schlick(VoH, F0);

    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;

    // Fine velvety spore-bearing sheen on morel pit walls & ridges
    float fRim = pow(clamp(1.0 - NoV, 0.0, 1.0), 3.0);
    vec3 sheen = sheenAmt * fRim * vec3(0.68, 0.58, 0.44) * 0.26;

    // Subtle damp organic clearcoat on worn ridge crests
    float aC = max(coatR * coatR, 0.010);
    float Dc = D_GGX(NoH, aC);
    float Gc = G_Smith(NoV, NoL, 0.12);
    vec3 Fc = F_Schlick(VoH, vec3(0.042));
    vec3 coat = coatW * (Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4);

    // Warm golden-amber fungal tissue translucency along thin hollow walls & ridge edges
    float backLit = pow(clamp(dot(V, -L + N * 0.36), 0.0, 1.0), 2.6);
    float wrapDiff = clamp((dot(N, L) + 0.42) / 1.42, 0.0, 1.0);
    vec3 sss = sssCol * sssAmt * (0.36 * wrapDiff + 0.90 * backLit) * 0.55;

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
    float sheen;
    vec3 bumpN;
};

SurfaceMat evalMaterial(vec3 p, vec3 N, SceneHit hit) {
    SurfaceMat m;
    m.bumpN = N;
    m.coatWeight = 0.0;
    m.coatRough = 0.25;
    m.sssCol = vec3(0.84, 0.56, 0.28);
    m.sssAmount = 0.0;
    m.sheen = 0.0;
    m.F0 = vec3(0.038);

    if (hit.matId == MAT_BENCH) {
        // Warm dark oiled walnut culinary prep surface (alias-free smooth wood grain)
        float distFade = 1.0 - smoothstep(1.0, 3.2, length(p.xz));
        float woodWarp = fbm3(vec3(p.x * 1.4, p.z * 4.2, 1.4));
        float grain = fbm3(vec3(p.x * 2.2, p.z * 11.0 + woodWarp * 2.2, 3.1));
        float fineG = vnoise(vec3(p.x * 14.0, p.z * 34.0, 2.3));
        vec3 darkWalnut = vec3(0.14, 0.105, 0.080);
        vec3 midWalnut  = vec3(0.24, 0.180, 0.132);
        vec3 col = mix(darkWalnut, midWalnut, mix(0.45, 0.20 + 0.65 * grain + 0.15 * woodWarp, distFade));
        col += (fineG - 0.5) * 0.020 * distFade;

        float nearBase = 1.0 - smoothstep(0.15, 0.68, min(length(p.xz - vec2(-0.22, 0.08)), length(p.xz - vec2(0.46, 0.06))));
        float crumb = smoothstep(0.80, 0.90, vnoise(vec3(p.xz * 48.0, 6.2))) * nearBase;
        col = mix(col, vec3(0.09, 0.07, 0.055), crumb * 0.55);

        m.albedo = col;
        m.roughness = clamp(0.56 + 0.14 * (1.0 - grain) * distFade + 0.18 * crumb, 0.38, 0.86);
        m.F0 = vec3(0.036);
        return m;
    }

    vec3 q = hit.localP;
    MorelEval mr = hit.morel;

    // 1) HONEYCOMB PILEUS CAP (Rich wild Morchella espresso-umber alveoli & worn toasted-ochre crinkled ridges!)
    float capVar = fbm3(q * 8.5 + vec3(1.8, 3.2, 2.4));
    float sporeGrain = vnoise(q * 125.0);
    float fineMottle = fbm3(q * 28.0 + vec3(4.1, 2.9, 6.2));

    vec3 deepEspresso = vec3(0.042, 0.022, 0.012);
    vec3 warmUmber    = vec3(0.165, 0.092, 0.046);
    vec3 toastedOchre = vec3(0.35, 0.22, 0.115);
    vec3 paleBuff     = vec3(0.55, 0.40, 0.225);
    vec3 toastedTip   = vec3(0.24, 0.145, 0.078); // Subtle darkened aging along the sharpest exposed ridge edges!

    float crest = clamp(mr.ridgeCrest, 0.0, 1.0);
    vec3 capCol = mix(deepEspresso, warmUmber, smoothstep(0.08, 0.50, crest));
    capCol = mix(capCol, toastedOchre, smoothstep(0.46, 0.80, crest));
    capCol = mix(capCol, paleBuff, smoothstep(0.72, 0.94, crest) * (0.58 + 0.42 * capVar));
    // Authentic wild black/blonde morel darkened edge-blush on the highest weathered ridge tips!
    float tipToast = smoothstep(0.86, 0.99, crest) * smoothstep(0.42, 0.82, fineMottle);
    capCol = mix(capCol, toastedTip, tipToast * 0.46);
    capCol *= (0.84 + 0.28 * mr.pitId) * (0.90 + 0.20 * fineMottle) * (1.0 - 0.18 * smoothstep(0.72, 1.05, q.y));

    float capRough = mix(0.86, 0.44, smoothstep(0.38, 0.92, crest)) + (sporeGrain - 0.5) * 0.10;
    float capCoat  = smoothstep(0.62, 0.96, crest) * 0.22;
    float capSheen = mix(0.62, 0.26, crest);

    // 2) FLUTED FURFURACEOUS STIPE (Creamy ivory-parchment stem with mealy granules & ochre base tint)
    float meal = vnoise(q * 92.0);
    float stipeVar = fbm3(q * 10.0 + vec3(4.1, 2.3, 1.7));
    vec3 stipeIvory = vec3(0.78, 0.72, 0.59);
    vec3 stipeOchre = vec3(0.60, 0.49, 0.34);
    vec3 stipeBase  = vec3(0.44, 0.34, 0.22);

    vec3 stipeCol = mix(stipeOchre, stipeIvory, 0.40 + 0.45 * mr.stipeFlute + 0.15 * stipeVar);
    // Darker earthy tan tint near soil-kissed bulbous base
    stipeCol = mix(stipeBase, stipeCol, smoothstep(0.0, 0.16, q.y));
    // Tiny pale mealy furfuraceous granules catching light on stipe
    float branDot = smoothstep(0.74, 0.88, meal);
    stipeCol = mix(stipeCol, vec3(0.86, 0.80, 0.66), branDot * 0.32);

    float stipeRough = clamp(0.66 + 0.14 * (1.0 - mr.stipeFlute) - 0.10 * branDot, 0.44, 0.86);

    // Combine cap & stipe cleanly across collar
    vec3 extCol   = mix(stipeCol, capCol, mr.capMask);
    float extRough = mix(stipeRough, capRough, mr.capMask);
    float extCoat  = mix(0.06, capCoat, mr.capMask);
    float extSheen = mix(0.30, capSheen, mr.capMask);

    // 3) CONTINUOUS HOLLOW INTERIOR CHAMBER WALL & WARM ORGANIC SLICED FLESH (never stark CAD white!)
    float innerGran = fbm3(q * 32.0 + vec3(1.5, 4.2, 2.8));
    float innerFine = vnoise(q * 92.0);
    vec3 hollowBuff  = vec3(0.66, 0.58, 0.44) * (0.84 + 0.26 * innerGran);
    vec3 cutFlesh    = vec3(0.76, 0.69, 0.54) * (0.90 + 0.16 * innerFine);
    vec3 intCol = mix(hollowBuff, cutFlesh, mr.cutEdgeMask * 0.65);
    // Warm earthy oxidation/tan tint along outer cap-wall rim of sliced section
    intCol = mix(intCol, vec3(0.54, 0.42, 0.28), mr.capMask * (1.0 - mr.cutEdgeMask) * 0.25);
    intCol *= mix(0.80, 1.04, smoothstep(0.0, 0.85, mr.cutEdgeMask));

    float hm = mr.hollowMask;
    m.albedo     = mix(extCol, intCol, hm);
    m.roughness  = clamp(mix(extRough, mix(0.72, 0.46, mr.cutEdgeMask), hm), 0.28, 0.88);
    m.coatWeight = mix(extCoat, 0.16 * mr.cutEdgeMask, hm);
    m.coatRough  = 0.22;
    m.sheen      = mix(extSheen, 0.25, hm);
    m.sssCol     = mix(vec3(0.90, 0.68, 0.36), vec3(0.78, 0.42, 0.16), mr.capMask * (1.0 - hm));
    m.sssAmount  = mix(0.45, 0.32 + 0.38 * crest, mr.capMask * (1.0 - hm));

    // Tactile wild-mushroom granular & velvety micro-bump (stronger organic fungal detail in macro!)
    float bFreq = mix(88.0, 120.0, mr.capMask);
    float bAmp  = mix(0.00026, 0.00028, mr.capMask);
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

    for (int i = 0; i < 145; i++) {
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
        float stepScale = (length(p - vec3(0.08, 0.48, 0.04)) < 1.20) ? 0.36 : 0.88;
        t += max(d * stepScale, eps * 0.35);
        if (t > MAX_DIST) break;
    }
    return -1.0;
}

void setupCamera(int camMode, out vec3 ro, out vec3 ta, out float focal) {
    float drift = sin(loopAngle(0.50)) * 0.08;
    if (camMode == 1) {
        // ~2.5x macro close-up into the deep anastomosing pit labyrinth & fluted cap collar
        ro = vec3(-0.02 + drift * 0.35, 0.72, 0.92);
        ta = vec3(-0.22, 0.64, 0.08);
        focal = 1.72;
    } else {
        // Hero 3/4 editorial botanical composition: tall hero morel + hollow halved companion
        ro = vec3(0.20 + drift, 0.86, 2.28);
        ta = vec3(0.06, 0.48, 0.02);
        focal = 1.56;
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

        float normEps = (uCamMode == 1) ? 0.00038 : 0.00064;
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
            keyDir  = normalize(vec3(-0.62, 0.64, 0.45));
            keyCol  = vec3(2.45);
            fillDir = normalize(vec3(0.68, 0.44, 0.58));
            fillCol = vec3(0.68);
            rimDir  = normalize(vec3(0.46, 0.56, -0.68));
            rimCol  = vec3(0.95);
        } else if (uLightMode == 2) {
            // Dramatic raking light carving every anastomosing ridge & deep alveolus cavity
            keyDir  = normalize(vec3(-0.92, 0.24, 0.30));
            keyCol  = vec3(3.05, 2.68, 2.18);
            fillDir = normalize(vec3(0.58, 0.62, 0.52));
            fillCol = vec3(0.42, 0.44, 0.48);
            rimDir  = normalize(vec3(0.60, 0.44, -0.66));
            rimCol  = vec3(1.00, 0.86, 0.66);
            shadowK = 14.0;
        } else if (uLightMode == 3) {
            // Backlit forest-sun rim glowing through thin hollow walls & buff ridge edges
            keyDir  = normalize(vec3(-0.18, 0.48, -0.86));
            keyCol  = vec3(3.60, 2.85, 1.95);
            fillDir = normalize(vec3(-0.28, 0.50, 0.82));
            fillCol = vec3(0.72, 0.72, 0.76);
            rimDir  = normalize(vec3(0.62, 0.46, -0.62));
            rimCol  = vec3(1.70, 1.32, 0.90);
            shadowK = 8.0;
        } else {
            keyDir  = normalize(vec3(-0.60, 0.64, 0.48));
            keyCol  = vec3(2.55, 2.38, 2.08);
            fillDir = normalize(vec3(0.70, 0.44, 0.56));
            fillCol = vec3(0.55, 0.58, 0.64);
            rimDir  = normalize(vec3(0.48, 0.55, -0.68));
            rimCol  = vec3(1.25, 1.06, 0.80);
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
                               mat.sssCol, sssKey, mat.sheen);
        col += evalDirectLight(N, V, fillDir, fillCol * ao,
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.5, mat.coatRough,
                               mat.sssCol, mat.sssAmount * 0.16, mat.sheen * 0.5);
        col += evalDirectLight(N, V, rimDir, rimCol * mix(0.32, 1.0, ao),
                               mat.albedo, mat.roughness, mat.F0,
                               mat.coatWeight * 0.75, mat.coatRough,
                               mat.sssCol, sssRim, mat.sheen * 0.7);

        vec3 R = reflect(-V, N);
        vec3 envSpec = sampleStudioEnv(R, uLightMode);
        vec3 envDiff = sampleStudioEnv(N, uLightMode);
        float NoV = max(dot(N, V), 0.001);
        vec3 Fenv = mat.F0 + (max(vec3(1.0 - mat.roughness), mat.F0) - mat.F0)
                  * pow(clamp(1.0 - NoV, 0.0, 1.0), 5.0);

        vec3 multiBounceAO = mix(mat.albedo * vec3(0.88, 0.65, 0.42) * 0.44, vec3(1.0), ao);
        if (uLightMode == 1) multiBounceAO = vec3(mix(0.24, 1.0, ao));

        vec3 iblDiff = envDiff * mat.albedo * multiBounceAO * 0.54;
        float specOcc = clamp(ao * 0.85 + 0.15, 0.0, 1.0);
        vec3 iblSpec = envSpec * Fenv * (1.0 - mat.roughness * 0.72) * specOcc * 0.54;
        vec3 iblCoat = envSpec * F_Schlick(NoV, vec3(0.042)) * mat.coatWeight * (1.0 - mat.coatRough) * specOcc * 0.48;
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
