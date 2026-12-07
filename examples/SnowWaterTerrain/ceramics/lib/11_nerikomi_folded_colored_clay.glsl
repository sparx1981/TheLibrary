#version 300 es
// Study 11: Nerikomi Folded Colored Clay
// Sculptural slab-built Japanese nerikomi (agateware) clay block and companion
// wire-cut wafer slice resting on a studio bench. Five oxide-stained porcelain
// and stoneware clay bodies (ivory, cobalt indigo, iron terracotta, celadon
// sage, and manganese charcoal) are laminated, chevron-folded, and inlaid with
// rolled uzumaki spiral canes in true 3D space so the folded strata pass
// continuously from the clear-glazed sculpted exterior straight across the
// matte wire-cut harp-striated cross-section and mirror onto the separated wafer.
// uOpen (0..1) slides the freshly wire-cut wafer further forward to expose the
// matched interior cross-section.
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

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Smooth absolute value for rounded clay folds
float sabs(float x, float eps) {
    return sqrt(x * x + eps * eps);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
    vec3 p3 = fract(p * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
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

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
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
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.02 + vec2(11.3, 19.7);
        a *= 0.5;
    }
    return s;
}

float fbm3(vec3 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(7.1, 13.4, 5.9);
        a *= 0.5;
    }
    return s;
}

// Signed distance to rounded box (Inigo Quilez)
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// ---------------------------------------------------------------------------
// Parametric Motion & Slice Separation
// ---------------------------------------------------------------------------
float sliceSlide() {
    float breath = 0.045 * sin(loopAngle(1.45));
    return 0.25 + 0.16 * sat(uOpen) + breath;
}

// Transform world point to main nerikomi block local coordinates
vec3 toBlockLocal(vec3 p) {
    vec3 q = p - vec3(-0.28, 0.42, -0.14);
    q.xz = rot2(-0.32) * q.xz;
    return q;
}

// Transform world point to companion separated wafer slice local coordinates
// Opened outward and tilted slightly beside the main block like a freshly sliced
// slab so BOTH matched wire-cut cross-section faces are cleanly visible!
vec3 toWaferLocal(vec3 p) {
    float sep = sliceSlide();
    vec3 q = p - vec3(0.46 + sep * 0.48, 0.36, 0.22 + sep * 0.30);
    // Rotate wafer so its freshly cut face opens toward the viewer-right
    float openAng = -1.18 - 0.16 * sat(uOpen) - (0.08 * sin(loopAngle(1.45)));
    q.xz = rot2(openAng) * q.xz;
    // Gently recline the wafer slightly backward so it rests stable on the bench
    q.yz = rot2(-0.14) * q.yz;
    // Map back into the loaf's cut-slice coordinate frame (cut >= 0)
    vec3 cutN = normalize(vec3(0.58, 0.0, 0.814));
    q += cutN * 0.33;
    return q;
}

// Shared organic sculpted nerikomi loaf profile (before wire-cutting)
float sdNerikomiLoaf(vec3 q) {
    // Hand-built gently bulging ceramic tea-caddy / slab loaf with pinched waist
    float waist = 0.032 * sin(q.y * 5.2 + 0.4) - 0.018 * sq(q.y);
    float sideSwell = 0.025 * cos(q.x * 3.0) * cos(q.z * 3.4);
    vec3 b = vec3(0.62 + waist, 0.37, 0.44 + waist * 0.8 + sideSwell);

    // Subtle handcrafted irregularity along edges
    float handVar = 0.008 * sin(q.x * 5.3 + q.z * 3.7) * cos(q.y * 4.1);
    float d = sdRoundBox(q, b, 0.052) + handVar;

    // Gentle carved shallow dish / tea-tray hollow on top face so folded clay curves through concavity
    vec3 qt = q - vec3(-0.08, 0.44, -0.04);
    float bowl = length(qt * vec3(1.18, 2.35, 1.42)) - 0.50;
    d = smax(d, -bowl, 0.055);

    // Subtle trimmed foot inset at bottom (y < -0.35)
    float footStep = smax(q.y + 0.355, sdRoundBox(q - vec3(0.0, -0.38, 0.0), vec3(0.55, 0.06, 0.37), 0.035), 0.018);
    d = min(d, max(d + 0.015, footStep));

    // Keep base flush at y = -0.42 (world y = 0.0)
    d = smax(d, -(q.y + 0.42), 0.008);
    return d;
}

// Wire-cut plane signed distance in loaf local coordinates:
// negative = main block side, positive = separated wafer side
// Includes subtle 3D hand-pulled brass wire-harp bow & scalloped drag undulation!
float wireCutSigned(vec3 q) {
    vec3 cutN = normalize(vec3(0.58, 0.0, 0.814));
    vec3 cutU = normalize(vec3(-0.814, 0.0, 0.58));
    float uCut = dot(q, cutU);
    float wireWave = 0.015 * sin(q.y * 9.5 + 0.7) + 0.006 * sin(uCut * 7.8 - q.y * 4.5);
    // Tactile scalloped harp-wire chatter ripple etched directly into the cut SDF
    float harpRipple = 0.0022 * sin(q.y * 78.0 + 3.4 * sin(uCut * 4.6));
    return dot(q, cutN) - 0.255 + wireWave + harpRipple;
}

// ---------------------------------------------------------------------------
// 3D True Volumetric Nerikomi Folded Clay Field
// Returns:
//   albedo, seamGroove (0..1 differential shrinkage micro-groove),
//   clayRoughMod, caneHighlight
// ---------------------------------------------------------------------------
struct ClaySample {
    vec3 albedo;
    float seam;
    float grain;
    float bandId;
};

ClaySample evalNerikomiClay(vec3 q) {
    // Gentle 3D hand-kneading distortion
    vec3 w = q;
    float n1 = fbm3(q * 2.4 + vec3(1.3, 4.1, 2.7)) - 0.5;
    float n2 = fbm3(q * 2.4 + vec3(9.2, 2.3, 6.4)) - 0.5;
    w.xy += 0.075 * vec2(n1, n2);
    w.z  += 0.055 * (fbm3(q * 2.1 + vec3(4.7, 8.1, 1.5)) - 0.5);

    // Stage 1: Accordion / chevron fold (rounded V-pleats folded through the 3D loaf)
    vec3 f1 = w;
    f1.y += 0.22 * sabs(f1.x - 0.06 + 0.14 * sin(f1.z * 3.2), 0.055);
    f1.x += 0.14 * sin(f1.y * 4.8 + f1.z * 2.6);

    // Stage 2: Second orthogonal press-fold (classic Japanese folded slab lamination)
    float fold2 = sabs(f1.y - 0.04 - 0.12 * cos(f1.x * 4.1 - f1.z * 2.2), 0.048);
    float strata = fold2 * 5.8 + 0.42 * sin(f1.x * 6.2 + f1.z * 3.8) + 0.28 * f1.z;

    // Stage 3: Two embedded rolled uzumaki (spiral) nerikomi canes running through the cut axis
    vec3 cutN = normalize(vec3(0.58, 0.0, 0.814));
    vec3 cutU = normalize(vec3(-0.814, 0.0, 0.58));
    vec3 cutV = vec3(0.0, 1.0, 0.0);

    vec2 planeUV = vec2(dot(w, cutU), dot(w, cutV));
    float alongCut = dot(w, cutN);

    // Cane A (upper-left spiral whorl) — exact integer angular winding (1.0/TAU) so ZERO branch cut!
    vec2 cA = planeUV - vec2(-0.20, 0.08) + 0.045 * vec2(sin(alongCut * 3.2), cos(alongCut * 2.8));
    float rA = length(cA);
    float angA = atan(cA.y, cA.x);
    float spiralA = rA * 7.8 + angA / TAU + 0.12 * sin(alongCut * 3.8);

    // Cane B (lower-right counter-rotating spiral whorl) — exact integer angular winding (-1.0/TAU)
    vec2 cB = planeUV - vec2(0.18, -0.09) + 0.04 * vec2(cos(alongCut * 3.0), sin(alongCut * 3.4));
    float rB = length(cB);
    float angB = atan(cB.y, cB.x);
    float spiralB = rB * 8.2 - angB / TAU + 0.10 * cos(alongCut * 3.5);

    // Clean clay-wrapper casing boundaries (NO phase-sweep rainbow ghosting across cane rims!)
    // Inside r < rInner: pure spiral cane; around rInner..rOuter: dark charcoal + ivory clay wrapper jacket!
    float inCaneA = smoothstep(0.185, 0.175, rA);
    float inCaneB = smoothstep(0.165, 0.155, rB);
    float wrapIvoryA = smoothstep(0.215, 0.205, rA) * (1.0 - inCaneA);
    float wrapIvoryB = smoothstep(0.195, 0.185, rB) * (1.0 - inCaneB);
    float wrapDarkA  = smoothstep(0.232, 0.220, rA) * smoothstep(0.202, 0.214, rA);
    float wrapDarkB  = smoothstep(0.212, 0.200, rB) * smoothstep(0.182, 0.194, rB);
    float caneRimSeam = exp(-sq((rA - 0.180) / 0.008)) + exp(-sq((rA - 0.224) / 0.008))
                      + exp(-sq((rB - 0.160) / 0.008)) + exp(-sq((rB - 0.204) / 0.008));

    // Fine 3D clay bleed / feathering along boundaries
    float bleed = (fbm3(q * 18.0) - 0.5) * 0.042;
    float baseCycle = strata * 0.36;
    // Select cane vs laminated field cleanly without sweeping phase across intermediate values
    float phaseCycle = (rA < 0.185) ? spiralA : ((rB < 0.165) ? spiralB : baseCycle);
    float pCycle = fract(phaseCycle + bleed);

    // Authentic kiln-fired ceramic oxide-stained clay palette (deepened for crisp Macro dynamic range):
    vec3 cIvory      = vec3(0.79, 0.74, 0.65); // warm stoneware-porcelain ivory
    vec3 cCobalt     = vec3(0.085, 0.175, 0.36); // rich cobalt-indigo stained clay
    vec3 cTerracotta = vec3(0.54, 0.21, 0.11); // deep iron-oxide burnt terracotta
    vec3 cCeladon    = vec3(0.35, 0.47, 0.40); // mineral iron-celadon sage clay
    vec3 cCharcoal   = vec3(0.095, 0.085, 0.078); // manganese-iron black slip separator

    // Multi-band stratigraphic mapping with crisp clay-to-clay joins
    float eps = 0.011;
    vec3 col = cIvory;
    float id = 0.0;

    // Band 1: Thin charcoal dividing line [0.00 .. 0.05]
    float m1 = smoothstep(0.048 - eps, 0.048 + eps, pCycle);
    col = mix(cCharcoal, cIvory, m1);

    // Band 2: Deep cobalt indigo ribbon [0.24 .. 0.42]
    float m2a = smoothstep(0.24 - eps, 0.24 + eps, pCycle);
    float m2b = smoothstep(0.42 - eps, 0.42 + eps, pCycle);
    float cobaltBand = m2a * (1.0 - m2b);
    col = mix(col, cCobalt, cobaltBand);

    // Band 3: Celadon sage [0.50 .. 0.66]
    float m3a = smoothstep(0.50 - eps, 0.50 + eps, pCycle);
    float m3b = smoothstep(0.66 - eps, 0.66 + eps, pCycle);
    float celadonBand = m3a * (1.0 - m3b);
    col = mix(col, cCeladon, celadonBand);

    // Band 4: Thin charcoal accent [0.66 .. 0.71]
    float m4a = smoothstep(0.66 - eps, 0.66 + eps, pCycle);
    float m4b = smoothstep(0.708 - eps, 0.708 + eps, pCycle);
    col = mix(col, cCharcoal, m4a * (1.0 - m4b));

    // Band 5: Warm iron terracotta band [0.74 .. 0.90]
    float m5a = smoothstep(0.74 - eps, 0.74 + eps, pCycle);
    float m5b = smoothstep(0.90 - eps, 0.90 + eps, pCycle);
    float terraBand = m5a * (1.0 - m5b);
    col = mix(col, cTerracotta, terraBand);

    // Apply clean pressed clay wrapper jackets around both spiral canes!
    float wrapIvory = sat(wrapIvoryA + wrapIvoryB);
    float wrapDark  = sat(wrapDarkA + wrapDarkB);
    col = mix(col, cIvory, wrapIvory * 0.95);
    col = mix(col, cCharcoal, wrapDark * 0.96);

    // Compute exact proximity to clay-join boundaries for differential shrinkage micro-grooves
    float dJoin = min(abs(pCycle - 0.048), abs(pCycle - 0.24));
    dJoin = min(dJoin, min(abs(pCycle - 0.42), abs(pCycle - 0.50)));
    dJoin = min(dJoin, min(abs(pCycle - 0.66), abs(pCycle - 0.74)));
    dJoin = min(dJoin, abs(pCycle - 0.90));
    float seam = smoothstep(0.022, 0.002, dJoin) * (1.0 - wrapIvory * 0.8);
    seam = max(seam, sat(caneRimSeam) * 0.85);

    // Natural mineral body variation, fine grog pores & iron speckles inside stained clay
    float bodyVar = fbm3(q * 11.5);
    float fineGrain = vnoise3(q * 58.0);
    float ironSpeck = smoothstep(0.84, 0.95, vnoise3(q * 42.0 + vec3(5.2)));
    col *= 0.88 + 0.22 * bodyVar;
    col = mix(col, col * 0.40, ironSpeck * 0.62);
    // Subtle darkening in microscopic clay join seam
    col *= 1.0 - 0.18 * seam;

    id = cobaltBand * 1.0 + terraBand * 2.0 + celadonBand * 3.0;

    ClaySample cs;
    cs.albedo = col;
    cs.seam = seam;
    cs.grain = fineGrain;
    cs.bandId = id;
    return cs;
}

// ---------------------------------------------------------------------------
// Scene SDF (Main Nerikomi Block + Separated Companion Wafer Slice)
// Returns vec2(dist, objId): objId 1 = main block, 2 = companion wafer
// ---------------------------------------------------------------------------
vec2 mapHero(vec3 p) {
    // 1. Main block: loaf clipped by wire-cut plane (keep negative side)
    vec3 qb = toBlockLocal(p);
    float dLoafB = sdNerikomiLoaf(qb);
    float cutB = wireCutSigned(qb);
    float dBlock = smax(dLoafB, cutB, 0.006);

    // 2. Companion wafer slice: loaf clipped to thin slab [cut >= 0, cut <= 0.15], flush with bench y >= 0
    vec3 qw = toWaferLocal(p);
    float dLoafW = sdNerikomiLoaf(qw);
    float cutW = wireCutSigned(qw);
    float dWafer = smax(dLoafW, -cutW, 0.006);
    dWafer = smax(dWafer, cutW - 0.155, 0.012);
    // Keep resting cleanly on studio bench y = 0
    dWafer = smax(dWafer, -p.y, 0.008);

    if (dBlock < dWafer) return vec2(dBlock, 1.0);
    return vec2(dWafer, 2.0);
}

float mapDist(vec3 p) {
    return mapHero(p).x;
}

// Tetrahedral SDF normal (unit-sign weights, no eps^2 underflow)
vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0008;
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Conservative raymarch with bisection refinement
vec2 traceHero(vec3 ro, vec3 rd, float tMax) {
    float t = 0.04;
    float tPrev = t;
    const float hitEps = 0.0005;

    for (int i = 0; i < 120; i++) {
        if (t > tMax) break;
        vec2 h = mapHero(ro + rd * t);
        if (h.x < hitEps) {
            if (h.x < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapHero(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.72, 0.0002, 0.24);
    }
    return vec2(-1.0, 0.0);
}

// Soft shadow without ph zebra banding
float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 11.0 * h / t);
        t += max(h * 0.78, 0.014);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.022 * float(i);
        float d = min(mapDist(p + n * h), p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.3 * occ, 0.14, 1.0);
}

// ---------------------------------------------------------------------------
// Studio Lighting & GGX BRDF
// ---------------------------------------------------------------------------
vec3 getKeyDir(int lightMode, vec3 p) {
    if (lightMode == 2) {
        // Grazing raking light across the wire-cut cross-section and clay seams
        return safeNorm(vec3(3.6, 0.82, 0.45) - p * 0.12);
    } else if (lightMode == 3) {
        // Dramatic backlit rim light
        return safeNorm(vec3(-1.4, 1.85, -3.4) - p * 0.12);
    } else if (lightMode == 1) {
        return safeNorm(vec3(-1.9, 2.5, 2.2) - p * 0.12);
    }
    // Hero warm-neutral studio softbox from front-left-above
    return safeNorm(vec3(-1.85, 2.65, 2.25) - p * 0.12);
}

vec3 studioEnv(vec3 rd, float rough, int lightMode) {
    float h = sat(rd.y * 0.5 + 0.5);
    vec3 base = (lightMode == 1)
        ? mix(vec3(0.09), vec3(0.24), h)
        : mix(vec3(0.075, 0.078, 0.086), vec3(0.22, 0.24, 0.27), h);

    // Overhead studio softbox + crisp vertical gallery reflection strips for clear-glaze contrast!
    float stripL = smoothstep(0.91, 0.992, dot(normalize(vec3(rd.x, rd.y * 0.35, rd.z)), normalize(vec3(-0.56, 0.32, 0.76))))
                 * smoothstep(0.05, 0.30, rd.y) * smoothstep(0.95, 0.65, rd.y);
    vec3 l1 = normalize(vec3(-0.48, 0.72, 0.50));
    float s1 = pow(max(dot(rd, l1), 0.0), mix(92.0, 5.0, rough));
    // Cool right rim softbox
    vec3 l2 = normalize(vec3(0.75, 0.42, 0.48));
    float s2 = pow(max(dot(rd, l2), 0.0), mix(52.0, 4.0, rough));
    // Back studio strip light
    vec3 l3 = normalize(vec3(-0.15, 0.55, -0.82));
    float s3 = pow(max(dot(rd, l3), 0.0), mix(34.0, 4.0, rough));

    float sharp = smoothstep(0.25, 0.04, rough);
    if (lightMode == 1) {
        base += vec3(1.25) * (s1 + stripL * 1.15 * sharp) + vec3(0.48) * s2 + vec3(0.32) * s3;
    } else if (lightMode == 3) {
        base += vec3(0.35, 0.38, 0.44) * s1 + vec3(0.30, 0.34, 0.42) * s2 + vec3(1.75, 1.56, 1.30) * s3;
    } else {
        base += vec3(1.34, 1.28, 1.18) * (s1 + stripL * 1.25 * sharp) + vec3(0.48, 0.55, 0.66) * s2 + vec3(0.38, 0.40, 0.45) * s3;
    }
    return base;
}

float ggxSpec(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float NoH = max(dot(N, H), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoL = max(dot(N, L), 1e-4);
    float a = max(rough * rough, 0.0025);
    float a2 = a * a;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);
    float k = sq(rough + 1.0) * 0.125;
    float Gv = NoV / (NoV * (1.0 - k) + k);
    float Gl = NoL / (NoL * (1.0 - k) + k);
    return (D * Gv * Gl) / max(4.0 * NoV * NoL, 1e-4);
}

// Studio ceramic bench (neutral warm-slate potter's slab with subtle dusting)
vec3 shadeBench(vec3 p, vec3 keyDir, vec3 rd, int lightMode) {
    float r = length(p.xz);
    float dust = fbm2(p.xz * 2.2) * 0.08 + fbm2(p.xz * 9.0) * 0.035;
    float clayTrace = smoothstep(1.35, 0.35, r) * smoothstep(0.45, 0.82, fbm2(p.xz * 4.5 + vec2(3.1)));

    vec3 col = (lightMode == 1)
        ? vec3(0.18 + dust * 0.35)
        : mix(vec3(0.125, 0.132, 0.146), vec3(0.18, 0.175, 0.17), dust * 2.4);
    if (lightMode != 1) {
        // Subtle faint porcelain dust near the freshly wire-cut wafer
        col = mix(col, vec3(0.28, 0.26, 0.23), clayTrace * 0.25);
    }

    vec3 N = vec3(0.0, 1.0, 0.0);
    float sh = calcShadow(p + N * 0.005, keyDir);
    float ao = calcAO(p, N);
    float ndl = max(dot(N, keyDir), 0.0);

    vec3 fillDir = safeNorm(vec3(2.4, 1.8, 1.1));
    float ndf = max(dot(N, fillDir), 0.0);

    vec3 keyCol = (lightMode == 1) ? vec3(1.05) :
                  (lightMode == 2) ? vec3(1.55, 1.42, 1.24) :
                  (lightMode == 3) ? vec3(1.45, 1.32, 1.12) :
                                     vec3(1.18, 1.13, 1.05);
    vec3 fillCol = (lightMode == 1) ? vec3(0.26) : vec3(0.24, 0.28, 0.35);
    vec3 amb = (lightMode == 1) ? vec3(0.16) : vec3(0.12, 0.13, 0.15);

    vec3 lit = col * (amb * ao + keyCol * ndl * mix(0.24, 1.0, sh) + fillCol * ndf * 0.45 * ao);

    // Subtle matte bench grazing sheen
    float fres = 0.02 + 0.14 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-5), 4.0);
    lit += fres * studioEnv(reflect(rd, N), 0.58, lightMode) * (0.25 + 0.75 * sh) * ao;

    // Smooth atmospheric studio horizon fade
    float fog = smoothstep(2.6, 13.5, r);
    vec3 bg = (lightMode == 1) ? vec3(0.14) : vec3(0.095, 0.105, 0.122);
    vec3 outCol = mix(lit, bg, fog);
    if (lightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
    return outCol;
}

// ---------------------------------------------------------------------------
// Specimen Shading: Clear-Glazed Exterior vs. Raw Wire-Cut Cross-Section
// ---------------------------------------------------------------------------
vec3 shadeNerikomi(vec3 p, vec3 n, vec3 rd, float objId) {
    vec3 q = (objId < 1.5) ? toBlockLocal(p) : toWaferLocal(p);
    float cutDist = wireCutSigned(q);

    // Determine whether this point lies on the freshly wire-cut cross-section
    // or the unglazed foot base vs. the clear-glazed sculpted exterior
    float onCutFace = (objId < 1.5)
        ? smoothstep(-0.024, -0.002, cutDist)
        : smoothstep(0.024, 0.002, cutDist);
    float onBase = smoothstep(-0.33, -0.375, q.y);
    float rawClayMask = sat(max(onCutFace, onBase));
    float glazeMask = 1.0 - rawClayMask;

    // Evaluate true 3D folded clay stratigraphy
    ClaySample cs = evalNerikomiClay(q);

    // Wire-harp drag striations + torn clay drag-crumbs on the freshly cut face (curved parallel arcs)
    vec3 cutU = normalize(vec3(-0.814, 0.0, 0.58));
    float uCut = dot(q, cutU);
    float harpArc = q.y * 78.0 + 3.4 * sin(uCut * 4.6) + 1.6 * fbm2(vec2(uCut * 7.0, q.y * 7.0));
    float wireStriation = sin(harpArc) * 0.5 + 0.5;
    float fineDrag = sin(harpArc * 2.9 + 1.7) * 0.5 + 0.5;
    float dragPore = smoothstep(0.76, 0.94, vnoise3(q * 68.0 + vec3(2.1, 8.4, 1.3)));

    // Micro-bump normal perturbation from:
    //  1) Differential clay-join shrinkage micro-grooves
    //  2) Crisp brass-wire harp chatter & drag grooves on the matte cut cross-section
    //  3) Fine raw stoneware/porcelain drag pores
    float eps = 0.0026;
    float h0 = -cs.seam * 0.015 + rawClayMask * (wireStriation * 0.0135 + fineDrag * 0.0052 + cs.grain * 0.0055 - dragPore * 0.0085);
    ClaySample csX = evalNerikomiClay(q + vec3(eps, 0.0, 0.0));
    ClaySample csY = evalNerikomiClay(q + vec3(0.0, eps, 0.0));
    ClaySample csZ = evalNerikomiClay(q + vec3(0.0, 0.0, eps));

    float hx = -csX.seam * 0.015 + rawClayMask * (sin(q.y * 78.0 + 3.4 * sin((uCut - 0.814 * eps) * 4.6)) * 0.0068 + csX.grain * 0.0055);
    float hy = -csY.seam * 0.015 + rawClayMask * (sin((q.y + eps) * 78.0 + 3.4 * sin(uCut * 4.6)) * 0.0068 + csY.grain * 0.0055);
    float hz = -csZ.seam * 0.015 + rawClayMask * (sin(q.y * 78.0 + 3.4 * sin((uCut + 0.58 * eps) * 4.6)) * 0.0068 + csZ.grain * 0.0055);

    vec3 gradLocal = vec3(hx - h0, hy - h0, hz - h0) / eps;
    vec3 gradWorld = gradLocal;
    float invYaw = (objId < 1.5) ? 0.32 : (1.18 + 0.16 * sat(uOpen));
    gradWorld.xz = rot2(invYaw) * gradWorld.xz;
    vec3 nMicro = safeNorm(n - (gradWorld - n * dot(gradWorld, n)) * mix(0.24, 0.88, rawClayMask));

    // Albedo adjustments: raw cut clay is drier/chalkier with subtle wire-drag shadow troughs;
    // clear-glazed exterior is deeper, richer, wet-saturated with gleaming clearcoat!
    vec3 rawAlbedo = mix(cs.albedo, vec3(0.76, 0.72, 0.66), 0.10) * (0.88 + 0.17 * wireStriation - 0.14 * dragPore);
    vec3 glazedAlbedo = pow(max(cs.albedo, vec3(1e-4)), vec3(1.24)) * 1.04;
    glazedAlbedo = mix(glazedAlbedo, glazedAlbedo * vec3(0.84, 0.93, 0.88), cs.seam * 0.42);

    vec3 albedo = mix(glazedAlbedo, rawAlbedo, rawClayMask);

    // Crisp Roughness & Clearcoat contrast (ultra-gloss clear glaze vs dry chalky raw wire-cut clay!)
    float rough = mix(0.11 + 0.06 * cs.seam, 0.86 + 0.08 * (1.0 - wireStriation), rawClayMask);
    float coatWeight = mix(0.98, 0.0, rawClayMask);
    float coatRough = 0.042 + 0.032 * cs.seam;

    vec3 keyDir = getKeyDir(uLightMode, p);
    vec3 fillDir = safeNorm(vec3(2.4, 1.75, 0.9) - p * 0.14);
    vec3 rimDir = safeNorm(vec3(-0.9, 1.5, -2.8) - p * 0.14);

    vec3 keyCol, fillCol, rimCol;
    if (uLightMode == 1) {
        keyCol = vec3(1.12);
        fillCol = vec3(0.28);
        rimCol = vec3(0.32);
        float lumBand = dot(cs.albedo, vec3(0.299, 0.587, 0.114));
        albedo = vec3(mix(0.28, 0.62, lumBand)) * (1.0 - 0.16 * cs.seam);
        coatWeight = mix(0.70, 0.0, rawClayMask);
    } else if (uLightMode == 2) {
        keyCol = vec3(1.92, 1.76, 1.52);
        fillCol = vec3(0.22, 0.28, 0.38);
        rimCol = vec3(0.35, 0.42, 0.55);
    } else if (uLightMode == 3) {
        fillDir = safeNorm(vec3(1.6, 1.5, 2.5) - p * 0.12);
        keyCol = vec3(2.10, 1.88, 1.58);
        fillCol = vec3(0.32, 0.36, 0.44);
        rimCol = vec3(0.22, 0.26, 0.32);
    } else {
        keyCol = vec3(1.30, 1.24, 1.14);
        fillCol = vec3(0.28, 0.34, 0.42);
        rimCol = vec3(0.38, 0.42, 0.48);
    }

    float sh = calcShadow(p + n * 0.005, keyDir);
    float ao = calcAO(p, n);
    vec3 V = -rd;

    float NoL = max(dot(nMicro, keyDir), 0.0);
    float NoF = max(dot(nMicro, fillDir), 0.0);
    float NoR = max(dot(nMicro, rimDir), 0.0);
    float NoV = max(dot(nMicro, V), 0.0);

    // Subtle warm bounce from the bench underneath & soft wrap for matte clay
    float wrapClay = sat((dot(nMicro, keyDir) + 0.18 * rawClayMask) / (1.0 + 0.18 * rawClayMask));
    vec3 amb = (uLightMode == 1)
        ? vec3(0.11 + 0.09 * max(nMicro.y, 0.0))
        : mix(vec3(0.065, 0.062, 0.066), vec3(0.16, 0.17, 0.19), 0.5 + 0.5 * nMicro.y);

    vec3 diff = albedo * (amb + keyCol * mix(NoL, wrapClay, 0.5 * rawClayMask) * sh + fillCol * NoF * 0.55 + rimCol * NoR * 0.32);

    // Base dielectric specular
    float f0 = mix(0.042, 0.024, rawClayMask);
    float fres = f0 + (1.0 - f0) * pow(max(1.0 - NoV, 1e-5), 5.0);
    vec3 envBase = studioEnv(reflect(rd, nMicro), rough, uLightMode);
    float spKey = ggxSpec(nMicro, V, keyDir, rough) * sh;
    float spFill = ggxSpec(nMicro, V, fillDir, rough);
    vec3 spec = fres * mix(0.62, 0.22, rawClayMask) * (envBase * (0.35 + 0.65 * sh) + keyCol * spKey * 0.72 + fillCol * spFill * 0.35);

    // Crisp transparent overglaze clearcoat (only on glazed exterior & sculpted dish!)
    if (coatWeight > 0.01) {
        float coatFres = 0.046 + 0.954 * pow(max(1.0 - NoV, 1e-5), 5.0);
        vec3 envCoat = studioEnv(reflect(rd, nMicro), coatRough, uLightMode);
        float spCoatKey = ggxSpec(nMicro, V, keyDir, coatRough) * sh;
        float spCoatFill = ggxSpec(nMicro, V, fillDir, coatRough);
        spec += coatWeight * coatFres * (envCoat * (0.42 + 0.58 * sh) * 0.85 + keyCol * spCoatKey * 1.15 + fillCol * spCoatFill * 0.45);
    }

    vec3 col = max(vec3(0.0), ao * diff + mix(ao, 1.0, 0.42 * glazeMask) * spec);
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
    }
    return col;
}

// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

vec3 renderSample(vec2 offset) {
    float orbit = 0.12 * sin(loopAngle(1.15));
    vec3 eye, at;
    float focal;

    if (uCamMode == 1) {
        // ~2.5x Macro close-up directly onto the exposed wire-cut cross-section corner
        // showing seamless spiral cane, chevron folds, harp striations & clear-glazed rim
        eye = vec3(0.32 + orbit * 0.35, 0.86, 1.18);
        at  = vec3(-0.18, 0.46, 0.04);
        focal = 3.05;
    } else {
        // Hero 3/4 ceramic studio view framing BOTH the sculpted nerikomi loaf's
        // fully exposed raw wire-cut face AND its opened companion wafer beside it
        eye = vec3(0.74 + orbit, 1.54, 2.55);
        at  = vec3(0.06, 0.38, 0.02);
        focal = 2.55;
    }

    vec3 fwd = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = traceHero(eye, rd, groundT);
    vec3 keyDir = getKeyDir(uLightMode, vec3(0.0, 0.4, 0.0));

    if (hit.x < 0.0) {
        if (groundT >= FAR) {
            vec3 sky = studioEnv(rd, 0.65, uLightMode) * 0.32;
            vec3 bg = (uLightMode == 1) ? vec3(0.14) : vec3(0.095, 0.105, 0.122);
            vec3 outCol = mix(bg, sky, smoothstep(-0.02, 0.45, rd.y));
            if (uLightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
            return outCol;
        }
        return shadeBench(eye + rd * groundT, keyDir, rd, uLightMode);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p);
    return shadeNerikomi(p, n, rd, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24, 0.18));
    vec3 c1 = renderSample(vec2(0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);
    vec3 mapped = acesToneMap(lin * 0.98);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
