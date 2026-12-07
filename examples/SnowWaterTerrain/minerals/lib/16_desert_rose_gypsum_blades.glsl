#version 300 es
// Study 16: Desert Rose Gypsum Blades
// 3D evaporite rosette of interpenetrating lenticular monoclinic gypsum
// (CaSO4·2H2O) blades densely encrusted with fine windblown desert quartz sand.
// Thirty-two individually oriented beveled crystal petals form a multi-tiered
// central rosette with a fused satellite cluster resting on a wind-rippled
// desert sand bed. Sharp lenticular edges taper to paler evaporite margins that
// transmit warm amber light when backlit, while embedded quartz grains produce
// matte Oren-Nayar sandstone shading punctuated by tiny micro-facet glints.
// uOpen (0..1) fans the rosette petals slightly outward to expose deeper twin junctions.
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
const float TAU = 6.28318531;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Hash without sine (David Hoskins)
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

float hash13(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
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

float fbm3(vec3 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(11.3, 7.1, 17.9);
        a *= 0.5;
    }
    return s;
}

// Quadratic smooth min (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

// Fast 3D embedded quartz sand-grain cellular heightfield (3x3x3 lattice search, register-only)
// Returns vec3(grainDomeHeight, grainCellHash, interGrainSeam)
vec3 sandGrainField(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    float d1 = 4.0;
    float d2 = 4.0;
    float bestH = 0.0;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 g = vec3(float(x), float(y), float(z));
                vec3 rnd = hash33(i + g);
                vec3 r = g + 0.14 + 0.72 * rnd - f;
                float d = dot(r, r);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                    bestH = rnd.x;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    // Varied grain radius per quartz bead so sand looks naturally sorted, never uniform polka-dots!
    float radVar = mix(0.32, 0.56, bestH);
    float dome = sat(1.0 - sqrt(d1) / radVar);
    float seam = smoothstep(0.02, 0.16, sqrt(d2) - sqrt(d1));
    return vec3(dome * dome, bestH, seam);
}

// Single beveled lenticular monoclinic gypsum blade SDF in local blade coordinates:
//   q.x = outward radial length axis (0 at root, len at outer tip)
//   q.y = blade width axis (-halfW .. +halfW)
//   q.z = blade thickness normal
// Returns vec2(dist, edgeProximity 0..1 where 1 = razor-thin outer beveled rim)
vec2 sdGypsumBlade(vec3 q, float len, float halfW, float maxThick, float notchAmt, float bendAmt) {
    // Gentle monoclinic twin-curve along blade length (real desert rose blades stay crisp & nearly flat)
    float uRel = sat(q.x / max(len, 1e-4));
    q.z -= bendAmt * uRel * uRel * len;

    // Slight swallowtail twin crease along center line on select blades
    float twinV = notchAmt * smoothstep(0.58, 1.05, uRel) * exp(-sq(q.y / (halfW * 0.32)));

    // Normalized lenticular-monoclinic 2D blade outline (obovate diamond-almond shape)
    float cx = (q.x - 0.44 * len) / (0.56 * len);
    // Wider toward upper middle like a natural tabular gypsum petal
    float taperW = halfW * (0.72 + 0.36 * smoothstep(-0.7, 0.35, cx) - 0.14 * max(cx, 0.0));
    float cy = q.y / max(taperW, 1e-4);

    // Blend smooth lenticular arc with monoclinic beveled facet flats
    float rRound = length(vec2(cx, cy));
    float rFacet = max(abs(cx) * 0.84 + abs(cy) * 0.64, max(abs(cy) * 0.96, abs(cx) * 0.98));
    float r2D = mix(rRound, rFacet, 0.34) + twinV * 0.24;

    // Subtle organic evaporite rim serration
    float rimJag = (vnoise3(q * 22.0 + vec3(len * 7.0, halfW * 13.0, 2.1)) - 0.5) * 0.055;
    float dRim = (r2D + rimJag - 1.0) * min(0.56 * len, halfW);

    // Biconvex lenticular thickness profile: thicker at core, tapering sharply to beveled crystal edge
    float rClamp = sat(r2D);
    float halfT = mix(maxThick, 0.0055, pow(max(rClamp, 1e-4), 1.45));
    // Crisp monoclinic bevel slope along perimeter
    float dThick = abs(q.z) - halfT;
    float dBevel = (abs(q.z) * 0.94 + max(dRim + 0.055, 0.0) * 0.26) - (maxThick + 0.009);

    vec2 d2 = vec2(max(dRim, 0.0), max(dThick, 0.0));
    float dBox = length(d2) + min(max(dRim, dThick), 0.0);
    float d = max(dBox, dBevel);

    // Edge factor: 1.0 right along thin outer translucent gypsum margin
    float edgeFac = smoothstep(0.52, 0.98, r2D);
    return vec2(d, edgeFac);
}

// Evaluate a single oriented blade with conservative bounding-sphere early reject
void evalBlade(
    vec3 p, vec3 root, float azim, float elev, float roll,
    float len, float halfW, float maxThick, float notchAmt, float bendAmt,
    inout float bestD, inout float bestEdge, inout float bestId, float idVal
) {
    // Blade geometric center for tight bounding sphere culling
    float ca = cos(azim), sa = sin(azim);
    float ce = cos(elev), se = sin(elev);
    vec3 dirOut = vec3(ca * ce, se, sa * ce);
    vec3 center = root + dirOut * (0.44 * len);
    float boundR = max(0.60 * len, halfW) + maxThick + 0.04;

    vec3 diff = p - center;
    float cullR = boundR + max(bestD, 0.0);
    if (dot(diff, diff) > cullR * cullR) return;

    // Build orthonormal crystal blade basis:
    // U = outward radial length axis, V = blade width tangent, W = blade face normal
    vec3 side0 = normalize(vec3(-sa, 0.0, ca));
    vec3 up0   = cross(side0, dirOut);
    float cr = cos(roll), sr = sin(roll);
    vec3 V = side0 * cr + up0 * sr;
    vec3 W = -side0 * sr + up0 * cr;

    vec3 rel = p - root;
    vec3 q = vec3(dot(rel, dirOut), dot(rel, V), dot(rel, W));

    vec2 res = sdGypsumBlade(q, len, halfW, maxThick, notchAmt, bendAmt);
    // Crisp crystal interpenetration (very tiny root-only contact, sharp dihedral seams!)
    if (res.x < bestD) {
        bestD = res.x;
        bestEdge = res.y;
        bestId = idVal;
    }
}

// Full Desert Rose specimen SDF:
// Returns vec4(dist, matId, bladeEdgeFactor, bladeId)
// matId: 1.0 = sand-encrusted gypsum blades, 2.0 = cemented sandstone base core
vec4 mapSpecimenFull(vec3 p, bool withFineSand) {
    float bound = length(p - vec3(0.05, 0.44, 0.0)) - 1.52;
    if (bound > 0.90) return vec4(bound, 1.0, 0.0, 0.0);

    float open = sat(uOpen);
    float bestD = 10.0;
    float bestEdge = 0.0;
    float bestId = 0.0;

    // Core cemented sand-gypsum nucleation heart deep inside the rosette
    vec3 coreC = vec3(-0.04, 0.30, -0.02);
    float dCore = length((p - coreC) / vec3(1.15, 0.80, 1.05)) - 0.28 + (vnoise3(p * 11.0) - 0.5) * 0.04;
    bestD = dCore;
    float matId = 2.0;

    // ------------------------------------------------------------------
    // Primary Desert Rose Rosette: 26 radiating lenticular blades across 3 tiers
    // ------------------------------------------------------------------
    vec3 mainHub = vec3(-0.06, 0.30, -0.02);

    // Tier 1: 7 steeply upright inner crown blades forming the tight sculptural heart
    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float h1 = hash11(fi * 17.3 + 1.1);
        float h2 = hash11(fi * 31.7 + 4.2);
        float h3 = hash11(fi * 47.1 + 8.9);
        float azim = fi * (TAU / 7.0) + 0.35 + (h1 - 0.5) * 0.36;
        float elev = mix(0.86, 1.24, h2) - 0.14 * open;
        float roll = (h3 - 0.5) * 0.65;
        float len   = mix(0.46, 0.64, h1);
        float halfW = len * mix(0.44, 0.56, h2);
        float thick = mix(0.026, 0.036, h3);
        vec3 root = mainHub + vec3(cos(azim), 0.10 * h2, sin(azim)) * 0.05;
        evalBlade(p, root, azim, elev, roll, len, halfW, thick, (mod(fi, 2.0) < 0.5 ? 0.65 : 0.15), (h2 - 0.5) * 0.10, bestD, bestEdge, bestId, fi + 1.0);
    }

    // Tier 2: 10 prominent mid-tier flaring rosette blades (primary sculptural silhouette)
    for (int i = 0; i < 10; i++) {
        float fi = float(i);
        float h1 = hash11(fi * 23.1 + 19.4);
        float h2 = hash11(fi * 41.3 + 27.2);
        float h3 = hash11(fi * 59.7 + 33.8);
        float azim = fi * (TAU / 10.0) + 0.18 + (h1 - 0.5) * 0.28;
        float elev = mix(0.36, 0.76, h2) - 0.18 * open;
        float roll = (h3 - 0.5) * 0.85;
        float len   = mix(0.62, 0.86, h1);
        float halfW = len * mix(0.42, 0.55, h3);
        float thick = mix(0.030, 0.044, h2);
        vec3 root = mainHub + vec3(cos(azim), -0.02 + 0.08 * h1, sin(azim)) * 0.08;
        evalBlade(p, root, azim, elev, roll, len, halfW, thick, (mod(fi, 3.0) < 0.5 ? 0.80 : 0.20), (h1 - 0.5) * 0.12, bestD, bestEdge, bestId, fi + 10.0);
    }

    // Tier 3: 9 broad low-angle outer skirt blades grounding the rosette onto the sand bed
    for (int i = 0; i < 9; i++) {
        float fi = float(i);
        float h1 = hash11(fi * 29.7 + 51.3);
        float h2 = hash11(fi * 53.9 + 62.1);
        float h3 = hash11(fi * 71.3 + 74.5);
        float azim = fi * (TAU / 9.0) + 0.48 + (h1 - 0.5) * 0.26;
        float elev = mix(0.04, 0.34, h2) - 0.08 * open;
        float roll = (h3 - 0.5) * 0.72;
        float len   = mix(0.68, 0.94, h1);
        float halfW = len * mix(0.44, 0.58, h2);
        float thick = mix(0.034, 0.048, h3);
        vec3 root = mainHub + vec3(cos(azim), -0.08 + 0.04 * h2, sin(azim)) * 0.11;
        evalBlade(p, root, azim, elev, roll, len, halfW, thick, (mod(fi, 2.0) < 0.5 ? 0.55 : 0.10), (h3 - 0.5) * 0.09, bestD, bestEdge, bestId, fi + 22.0);
    }

    // ------------------------------------------------------------------
    // Secondary Fused Satellite Rosette Bud on Front-Right Flank (7 blades)
    // ------------------------------------------------------------------
    vec3 satHub = vec3(0.56, 0.22, 0.34);
    for (int i = 0; i < 7; i++) {
        float fi = float(i);
        float h1 = hash11(fi * 37.3 + 88.2);
        float h2 = hash11(fi * 61.1 + 95.7);
        float azim = fi * (TAU / 7.0) - 0.30 + (h1 - 0.5) * 0.32;
        float elev = mix(0.18, 0.96, h2) - 0.12 * open;
        float roll = (h1 - 0.5) * 0.80;
        float len   = mix(0.32, 0.48, h1);
        float halfW = len * mix(0.44, 0.56, h2);
        float thick = mix(0.022, 0.032, h1);
        vec3 root = satHub + vec3(cos(azim), 0.04 * h2, sin(azim)) * 0.04;
        evalBlade(p, root, azim, elev, roll, len, halfW, thick, 0.40, (h2 - 0.5) * 0.08, bestD, bestEdge, bestId, fi + 35.0);
    }

    if (bestId > 0.5) matId = 1.0;

    // Multi-scale sintered quartz sand grain crust + crisp monoclinic gypsum terrace steps near edges!
    if (bestD < 0.06) {
        float coarseSand = (vnoise3(p * 34.0 + vec3(2.4, 8.1, 5.7)) - 0.5) * 0.0058;
        // Subtle monoclinic gypsum cleavage terrace steps along cleaner outer bevel margins
        float stepBand = sin(bestEdge * 22.0 + bestId * 2.7 + vnoise3(p * 18.0) * 1.4);
        float clevStep = smoothstep(0.65, 0.95, stepBand) * smoothstep(0.45, 0.92, bestEdge) * 0.0028;
        float crust = coarseSand - clevStep;
        if (withFineSand && bestD < 0.025) {
            // Mix two grain scales (varied-size desert quartz grains, zero polka-dot uniformity!)
            vec3 sg1 = sandGrainField(p * 64.0);
            vec3 sg2 = sandGrainField(p * 118.0 + vec3(7.3, 2.9, 5.1));
            float sandWeight = mix(1.0, 0.44, bestEdge);
            float beads = sg1.x * 0.62 + sg2.x * 0.38;
            crust -= (beads - 0.24) * 0.0044 * sandWeight;
        }
        bestD += crust;
    }

    // Ground specimen cleanly at y = 0.008 so lower petals sit embedded in the desert sand bed
    float dClip = max(bestD, -p.y - 0.005);
    return vec4(dClip, matId, bestEdge, bestId);
}

float mapDist(vec3 p) {
    return mapSpecimenFull(p, true).x;
}

float mapDistCoarse(vec3 p) {
    return mapSpecimenFull(p, false).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.00055, 0.00032 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Conservative raymarching with 5-step binary bisection on sign crossing
vec4 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec4 h = mapSpecimenFull(p, true);
        float hitEps = max(0.00042, 0.00024 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapSpecimenFull(ro + rd * t, true);
            }
            return vec4(t, h.y, h.z, h.w);
        }
        tPrev = t;
        t += clamp(h.x * 0.68, 0.00018, 0.22);
        if (t > maxT) break;
    }
    return vec4(maxT, -1.0, 0.0, 0.0);
}

// Clean soft shadow over coarse specimen geometry (smooth penumbra, no contour rings)
float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 52; i++) {
        float h = mapDistCoarse(p + l * t);
        if (h < 0.001) return 0.04;
        res = min(res, clamp(8.0 * h / t, 0.04, 1.0));
        t += clamp(h * 0.65, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.016 * float(i * i);
        float d = mapDistCoarse(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.28 / float(i));
    }
    return clamp(ao, 0.12, 1.0);
}

// Smooth Saharan sun/inspection sweep so shadows rake across blades & quartz grains glint
float sunSweep() {
    return 0.55 * sin(loopAngle(1.15));
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = sunSweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-2.4 + 1.0 * sw, 2.8, 2.1) - p * 0.12);
        keyCol  = vec3(1.36);
        fillDir = normalize(vec3(2.8, 1.7, 0.9));
        fillCol = vec3(0.32);
        rimDir  = normalize(vec3(0.6, 2.1, -3.1));
        rimCol  = vec3(0.46);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.8, 0.72, 1.05 + 0.8 * sw));
        keyCol  = vec3(1.88, 1.62, 1.28);
        fillDir = normalize(vec3(2.6, 1.2, 1.2));
        fillCol = vec3(0.18, 0.21, 0.26);
        rimDir  = normalize(vec3(1.3, 1.0, -2.8));
        rimCol  = vec3(0.42, 0.46, 0.52);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(-0.7 + 0.7 * sw, 1.25, -3.6));
        keyCol  = vec3(2.10, 1.72, 1.26);
        fillDir = normalize(vec3(-1.2, 1.9, 2.8));
        fillCol = vec3(0.24, 0.26, 0.30);
        rimDir  = normalize(vec3(2.4, 1.3, -2.2));
        rimCol  = vec3(1.22, 1.08, 0.92);
    } else {
        keyDir  = normalize(vec3(-2.3 + 1.25 * sw, 2.65, 2.15 - 0.55 * sw) - p * 0.12);
        keyCol  = vec3(1.48, 1.35, 1.15);
        fillDir = normalize(vec3(2.9, 1.8, 0.8));
        fillCol = vec3(0.26, 0.31, 0.38);
        rimDir  = normalize(vec3(0.9, 2.0, -3.1));
        rimCol  = vec3(0.68, 0.64, 0.58);
    }
}

// Oren-Nayar rough diffuse reflectance (essential for dry matte sand-encrusted mineral!)
float orenNayar(vec3 n, vec3 v, vec3 l, float rough) {
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.001);
    float s2 = rough * rough;
    float A = 1.0 - 0.5 * (s2 / (s2 + 0.33));
    float B = 0.45 * (s2 / (s2 + 0.09));
    vec3 vp = normalize(v - n * ndv + vec3(1e-5));
    vec3 lp = normalize(l - n * ndl + vec3(1e-5));
    float cosPhi = max(0.0, dot(vp, lp));
    float sinA = sqrt(max(0.0, 1.0 - ndl * ndl));
    float sinB = sqrt(max(0.0, 1.0 - ndv * ndv));
    float alpha = max(sinA, sinB);
    float tanBeta = min(sinA / max(ndl, 0.05), sinB / max(ndv, 0.05));
    return ndl * (A + B * cosPhi * alpha * tanBeta);
}

// GGX microfacet specular
float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.04);
    float r2 = r * r;
    float a2 = max(0.002, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(6.5, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.12) * (ndv + 0.12), 1e-4));
}

// Shade sand-encrusted monoclinic gypsum blades & sandstone core
vec3 shadeDesertRose(vec3 p, vec3 n, vec3 rd, float matId, float edgeFac, float bladeId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.015, keyDir, 3.0);
    float ao = calcAO(p, n);

    // Multi-scale sintered quartz sand grain micro-detail (varied-size natural desert sand!)
    vec3 grainMed  = sandGrainField(p * 64.0);
    vec3 grainFine = sandGrainField(p * 138.0 + vec3(4.3, 9.1, 2.7));
    float macroVar = fbm3(p * 5.2 + vec3(bladeId * 0.7, 1.2, 3.4));
    float growthBand = 0.5 + 0.5 * sin(edgeFac * 22.0 + macroVar * 3.2 + bladeId * 2.7);
    float clevLine   = smoothstep(0.76, 0.96, 1.0 - growthBand) * smoothstep(0.42, 0.94, edgeFac);

    // Perturb shading normal with crisp multi-scale granular sand + crystalline gypsum rim striae
    vec3 grainPert = vec3(
        vnoise3(p * 125.0 + vec3(1.7, 0.0, 0.0)) - 0.5,
        vnoise3(p * 125.0 + vec3(0.0, 1.7, 0.0)) - 0.5,
        vnoise3(p * 125.0 + vec3(0.0, 0.0, 1.7)) - 0.5
    ) + 0.45 * vec3(
        vnoise3(p * 255.0 + vec3(5.2, 0.0, 0.0)) - 0.5,
        vnoise3(p * 255.0 + vec3(0.0, 5.2, 0.0)) - 0.5,
        vnoise3(p * 255.0 + vec3(0.0, 0.0, 5.2)) - 0.5
    );
    vec3 nSand = normalize(n + grainPert * mix(0.22, 0.11, edgeFac));

    // Authentic Saharan / Chihuahuan desert rose palette (linear RGB):
    // Deep iron-oxide stained rose-terracotta crevices -> warm sand-ochre blades -> pale gypsum crystal bevels!
    vec3 colIronClay   = vec3(0.27, 0.135, 0.082);  // richer iron-oxide terracotta in core & grain pits
    vec3 colSandBuff   = vec3(0.49, 0.315, 0.200);  // warm Saharan desert rose sand-ochre
    vec3 colRoseGold   = vec3(0.57, 0.355, 0.230);  // subtle rose-terracotta blade tone
    vec3 colGypsumEdge = vec3(0.69, 0.575, 0.445);  // pale evaporite monoclinic gypsum margin

    float bladeTint = hash11(bladeId * 13.7 + 2.3);
    vec3 baseCol = mix(colSandBuff, colRoseGold, 0.45 * bladeTint + 0.55 * macroVar);
    float rootDark = smoothstep(0.62, 0.14, length(p - vec3(-0.04, 0.32, 0.0)));
    baseCol = mix(baseCol, colIronClay, 0.48 * rootDark + 0.28 * (1.0 - ao));

    // Evaporite crystal zoning + sharp monoclinic terrace cleavage lines along outer beveled rims
    baseCol = mix(baseCol, colGypsumEdge, 0.46 * smoothstep(0.54, 0.96, edgeFac));
    baseCol *= (0.93 + 0.13 * growthBand) * (1.0 - 0.16 * clevLine);

    // Individual protruding sand grain tonal contrast + iron-oxide rim dust tucked in inter-grain seams!
    float grainTone = mix(0.84, 1.18, grainMed.y * 0.58 + grainFine.y * 0.42);
    float interGrainDust = (1.0 - grainMed.z) * mix(0.85, 0.25, edgeFac);
    baseCol *= mix(1.0, grainTone, 0.60 * grainMed.x + 0.40 * grainFine.x);
    baseCol = mix(baseCol, colIronClay * 0.95, 0.28 * interGrainDust);

    if (abs(matId - 2.0) < 0.5) {
        baseCol = mix(colIronClay, colSandBuff * 0.80, macroVar);
    }

    if (uLightMode == 1) {
        float l = dot(baseCol, vec3(0.2126, 0.7152, 0.0722));
        baseCol = vec3(sat(0.09 + l * 1.18));
    }

    // Dry matte Oren-Nayar sandstone diffuse + warm inter-petal desert bounce light
    float diffKey  = orenNayar(nSand, v, keyDir, 0.88) * sh;
    float diffFill = max(dot(nSand, fillDir) * 0.5 + 0.5, 0.0);
    float diffRim  = max(dot(nSand, rimDir), 0.0);

    vec3 bounceCol = (uLightMode == 1)
        ? mix(vec3(0.055), vec3(0.16), 0.5 + 0.5 * n.y)
        : mix(vec3(0.095, 0.054, 0.034), vec3(0.135, 0.118, 0.105), 0.5 + 0.5 * n.y);
    if (uLightMode == 3) bounceCol *= 0.50;

    // Translucent evaporite gypsum rim transmission glow
    float thinBlade = pow(max(sat(edgeFac), 1e-4), 1.65);
    float backDot = pow(max(sat(dot(v, -keyDir + n * 0.42)), 1e-4), 2.2);
    float rimWrap = pow(max(sat(dot(v, -rimDir + n * 0.32)), 1e-4), 2.2);
    float sssGain = (uLightMode == 3) ? 1.15 : ((uLightMode == 2) ? 0.48 : 0.26);
    vec3 sssTint = (uLightMode == 1) ? vec3(0.42) : vec3(0.92, 0.54, 0.24);
    vec3 sssGlow = sssTint * (0.12 + 0.88 * thinBlade) * (keyCol * backDot * sssGain + rimCol * rimWrap * 0.28);

    // Subtle dry-crystal sheen + fwidth-filtered quartz sand micro-facet sparkle + silky gypsum rim glint!
    float pFW = min(length(fwidth(p)), 0.05);
    float sparkFade = 1.0 - smoothstep(0.004, 0.016, pFW);
    vec3 hKey = normalize(v + keyDir);
    vec3 cellId = floor(p * 125.0);
    vec3 microN = normalize(n + (hash33(cellId) - 0.5) * 1.25);
    float quartzSpark = pow(max(dot(microN, hKey), 0.0), 38.0) * smoothstep(0.46, 0.88, grainFine.y) * sh * sparkFade;
    float drySpec = ggxSpec(nSand, v, keyDir, 0.62) * sh * 0.11;
    float edgeSpec = ggxSpec(nSand, v, keyDir, 0.30) * sh * thinBlade * 0.18;

    vec3 specCol = (uLightMode == 1) ? vec3(0.75) : vec3(1.0, 0.94, 0.84);

    vec3 col = ao * baseCol * (
        keyCol * diffKey * 1.15 +
        fillCol * diffFill * 0.50 +
        rimCol * diffRim * 0.36 +
        bounceCol
    ) + sssGlow * (0.45 + 0.55 * ao)
      + specCol * keyCol * (drySpec + edgeSpec + quartzSpark * 0.78);

    return max(col, vec3(0.0));
}

// Wind-rippled fine desert sand specimen bed (y = 0)
vec3 shadeSandBed(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    // Natural anastomosing wind-blown desert sand ripples (broken up organically & fading softly in distance)
    float distR = length(p.xz);
    float warpR = fbm3(vec3(p.xz * 1.35, 2.3));
    float ripPhase = p.x * 6.8 + p.z * 3.1 + 3.2 * warpR;
    float ripH = sin(ripPhase) * (0.55 + 0.45 * sin(p.z * 1.9 - p.x * 0.7 + 2.0 * warpR));
    float ripFade = smoothstep(0.72, 1.65, distR) * (1.0 - smoothstep(3.2, 7.5, distR));
    float ripGrad = cos(ripPhase) * 0.042 * ripFade;

    // Smooth fine desert sand bed without aliased pixel-speckle noise
    float bedFW = min(length(fwidth(p.xz)), 0.05);
    float detailFade = 1.0 - smoothstep(0.005, 0.022, bedFW);
    float fineSand = (vnoise3(vec3(p.xz * 78.0, 1.2)) - 0.5) * detailFade;
    float sandVar = fbm3(vec3(p.xz * 2.4, 3.1));

    vec3 n = normalize(vec3(-ripGrad * 0.85, 1.0, -ripGrad * 0.38) + vec3(fineSand * 0.05, 0.0, fineSand * 0.04));

    vec3 baseCol = (uLightMode == 1)
        ? vec3(0.22 + 0.03 * sandVar + 0.014 * ripH) * (1.0 + 0.04 * fineSand)
        : mix(vec3(0.165, 0.140, 0.122), vec3(0.235, 0.195, 0.164), sandVar * 0.7 + 0.15 * ripH)
          * (1.0 + 0.05 * fineSand);

    float contact = smoothstep(0.55, 1.25, length(p.xz - vec2(0.06, 0.06)));
    float raySh = softShadow(p + vec3(0.0, 0.012, 0.0), keyDir, 3.5);
    float sh = min(0.24 + 0.76 * contact, 0.20 + 0.80 * raySh);

    float r2 = dot(p.xz - vec2(0.0, 0.05), p.xz - vec2(0.0, 0.05));
    float pool = 0.42 + 0.64 * exp(-0.18 * r2);

    float diff = orenNayar(n, -rd, keyDir, 0.88) * sh;
    float bedSpec = ggxSpec(n, -rd, keyDir, 0.58) * sh * 0.08;

    vec3 amb = (uLightMode == 1) ? vec3(0.09) : vec3(0.085, 0.080, 0.075);
    vec3 col = baseCol * (amb + keyCol * diff * 0.82 + fillCol * 0.32) * pool * (uLightMode == 3 ? 0.58 : 1.0)
             + keyCol * bedSpec;

    float fog = smoothstep(5.2, 15.0, length(p.xz));
    vec3 bg = (uLightMode == 1) ? vec3(0.11) : vec3(0.085, 0.078, 0.072);
    return mix(col, bg, fog);
}

// Krzysztof Narkowicz ACES filmic curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return sat((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)));
}

vec3 render(vec2 offset) {
    vec3 eye, at;
    float focal;
    float camSway = 0.16 * sin(loopAngle(1.15));
    if (uCamMode == 1) {
        // ~2.5x macro peering directly into the razor-sharp intersecting rosette blades & sintered sand grains
        eye   = vec3(0.42 + 0.08 * camSway, 1.16, 1.12);
        at    = vec3(-0.02, 0.42, 0.04);
        focal = 3.25;
    } else {
        // Hero 3/4 sculptural view showing full multi-tiered rosette & fused satellite cluster
        eye   = vec3(0.62 + 0.28 * camSway, 1.66, 2.38 - 0.10 * camSway);
        at    = vec3(0.04, 0.36, 0.04);
        focal = 2.38;
    }

    vec3 fwd = normalize(at - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float scale = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / scale;
    vec3 rd = normalize(focal * fwd + uv.x * right + uv.y * up);

    float groundT = (rd.y < -0.001) ? min(FAR, -eye.y / rd.y) : FAR;
    vec4 hit = trace(eye, rd, groundT);

    if (hit.y < 0.0) {
        if (groundT >= FAR) {
            return (uLightMode == 1) ? vec3(0.11) : vec3(0.085, 0.078, 0.072);
        }
        return shadeSandBed(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    return shadeDesertRose(p, n, rd, hit.y, hit.z, hit.w);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.90 : ((uLightMode == 2 || uLightMode == 3) ? 1.02 : 0.95);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
