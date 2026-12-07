#version 300 es
// Study 17: Oolitic Limestone Grain Coats
// 3D museum hand specimen of grain-supported oolitic limestone (ooid grainstone)
// combining rough fractured "fish-roe" faces (where the fracture detours around
// intact protruding 3D spherical ooids while ooids centered on the detached rock
// half leave clean concave hemispherical sockets) and a beveled, polished
// petrographic cutaway slicing directly through the same 3D close-packed ooid
// lattice. The cut face exposes concentric radial-fibrous and dark micritic
// carbonate coats accreted around varied nuclei (angular quartz silt, dark
// micrite peloids, curved shell bioclasts), fringed by bright isopachous rim
// cement and locked in crystalline blocky sparry calcite cement.
// uOpen (0..1) acid-etches tactile micro-relief across the concentric coats and advances the cut.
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
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Hash without sine (David Hoskins)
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
        p = p * 2.03 + vec3(13.7, 5.9, 17.3);
        a *= 0.5;
    }
    return s;
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ----------------------------------------------------------------------
// Coherent 3D Close-Packed BCC Ooid Lattice (grain-supported carbonate shoal)
// Two sublattices per unit cell give dense, natural grain-supported packing!
// ----------------------------------------------------------------------
const float OOID_SCALE = 5.4;

struct OoidInfo {
    float sd1;      // signed distance to nearest ooid sphere (world units, <0 inside ooid)
    float sd2;      // signed distance to second-nearest ooid sphere (compaction contact seam)
    float rNorm;    // normalized radius from ooid center [0..1 inside ooid, >1 in sparite cement]
    vec3  siteW;    // 3D world-space center of winning ooid sphere
    vec3  rel;      // local vector from ooid center (normalized by radius)
    vec3  h3;       // deterministic per-ooid hash (x=tint/size, y=nucleus size, z=nucleus type)
};

void testOoidSite(vec3 pScaled, vec3 cellId, vec3 baseOff, float subSeed,
                  inout float bestSD, inout float secSD, inout vec3 bestSiteS,
                  inout vec3 bestRel, inout vec3 bestH3) {
    vec3 rnd = hash33(cellId + vec3(17.3 + subSeed * 31.0, 41.9, 29.1 + subSeed * 19.0));
    vec3 siteS = cellId + baseOff + (rnd - 0.5) * 0.24;
    vec3 dVec = pScaled - siteS;
    vec3 stretch = vec3(
        0.94 + 0.12 * rnd.x,
        0.98 + 0.10 * rnd.y,
        0.94 + 0.12 * rnd.z
    );
    float dist = length(dVec * stretch);
    // Dense BCC close-packing radius without deep neighbor-sphere sign-flip overlap
    float rad = mix(0.33, 0.405, rnd.x * 0.65 + rnd.y * 0.35);
    float sd = dist - rad;

    if (sd < bestSD) {
        secSD = bestSD;
        bestSD = sd;
        bestSiteS = siteS;
        bestRel = (dVec * stretch) / max(rad, 1e-4);
        bestH3 = rnd;
    } else if (sd < secSD) {
        secSD = sd;
    }
}

OoidInfo evalOoidLattice(vec3 pWorld) {
    vec3 invScale = vec3(1.0, 1.0 / 1.06, 1.0) / OOID_SCALE;
    vec3 pScaled = pWorld * vec3(1.0, 1.06, 1.0) * OOID_SCALE;
    vec3 baseCell = floor(pScaled);

    float bestSD = 10.0;
    float secSD  = 10.0;
    vec3  bestSiteS = baseCell;
    vec3  bestRel = vec3(0.0);
    vec3  bestH3  = vec3(0.5);

    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 cell = baseCell + vec3(float(x), float(y), float(z));
                // BCC Sublattice A (cell corner) & Sublattice B (cell body center)
                testOoidSite(pScaled, cell, vec3(0.25, 0.25, 0.25), 0.0, bestSD, secSD, bestSiteS, bestRel, bestH3);
                testOoidSite(pScaled, cell, vec3(0.75, 0.75, 0.75), 1.0, bestSD, secSD, bestSiteS, bestRel, bestH3);
            }
        }
    }

    OoidInfo oi;
    oi.sd1   = bestSD / OOID_SCALE;
    oi.sd2   = secSD  / OOID_SCALE;
    oi.rNorm = length(bestRel);
    oi.siteW = bestSiteS * invScale;
    oi.rel   = bestRel;
    oi.h3    = bestH3;
    return oi;
}

// Fast 3D Voronoi blocky mosaic sparry calcite cement cells
// Returns vec3(crystalEdgeDist, crystalHashA, crystalHashB) for per-crystal cleavage orientation!
vec3 spariteCrystal(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    float d1 = 8.0, d2 = 8.0;
    vec2 cid = vec2(0.0);
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 g = vec3(float(x), float(y), float(z));
                vec3 rnd = hash33(i + g + vec3(63.1, 19.7, 82.4));
                vec3 r = g + 0.14 + 0.72 * rnd - f;
                float d = dot(r, r);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                    cid = rnd.xy;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    return vec3(sqrt(d2) - sqrt(d1), cid.x, cid.y);
}

// Angled polished petrographic saw-cut face slicing across the front-right of the limestone block
vec3 getCutNormal() {
    return normalize(vec3(0.32, 0.44, 0.84));
}

float cutawayPlane(vec3 p) {
    float off = mix(0.47, 0.36, sat(uOpen));
    return dot(p, getCutNormal()) - off;
}

// Coarse outer hand-specimen limestone block shape (irregular tabular geological slab)
float mapBlockCoarse(vec3 p) {
    vec3 q = p - vec3(-0.02, 0.38, -0.02);
    float dBox = -10.0;
    dBox = max(dBox, dot(q, normalize(vec3( 0.94, 0.14,  0.31))) - 0.86);
    dBox = max(dBox, dot(q, normalize(vec3(-0.95, 0.16,  0.26))) - 0.88);
    dBox = max(dBox, dot(q, normalize(vec3( 0.08, 0.18,  0.98))) - 0.74);
    dBox = max(dBox, dot(q, normalize(vec3(-0.14, 0.16, -0.97))) - 0.72);
    dBox = max(dBox, dot(q, normalize(vec3( 0.56, 0.22, -0.80))) - 0.82);
    dBox = max(dBox, dot(q, normalize(vec3(-0.60, 0.20, -0.77))) - 0.82);
    // Gently stepped natural sedimentary bedding top face
    float bedStep = 0.045 * smoothstep(-0.14, 0.22, q.x - 0.35 * q.z);
    dBox = max(dBox, q.y - (0.35 - bedStep));

    float fracWav = (fbm3(p * 3.0 + vec3(2.7, 6.4, 1.8)) - 0.5) * 0.075;
    float dRough = dBox + fracWav;
    return smax(dRough, -p.y, 0.014);
}

// Full specimen SDF with physically exact "fish-roe" fracture relief:
//   - Ooids whose 3D center lies INSIDE the block protrude cleanly as intact rounded spheres!
//   - Ooids whose 3D center lies OUTSIDE on the broken-off rock half carve concave hemispherical sockets!
// Zero flat-topped caps and zero floating detached fragments!
vec2 mapScene(vec3 p) {
    float bound = length(p - vec3(-0.02, 0.38, -0.02)) - 1.50;
    if (bound > 0.95) return vec2(bound, 1.0);

    float dRoughBase = mapBlockCoarse(p);
    float dCut = cutawayPlane(p);

    float dRough = dRoughBase;
    if (abs(dRoughBase) < 0.16 && dCut < 0.12) {
        OoidInfo oi = evalOoidLattice(p);
        // Evaluate coarse block SDF at the ooid's actual 3D sphere center!
        float centerDepth = mapBlockCoarse(oi.siteW);
        float baseFade = smoothstep(0.03, 0.10, p.y);
        if (centerDepth < -0.004 && oi.siteW.y > 0.07) {
            // Center sits inside our specimen -> protrude cleanly as an intact 3D spherical ooid dome!
            float dProtrude = smin(dRoughBase, oi.sd1, 0.0045);
            dRough = mix(dRoughBase, dProtrude, baseFade);
        } else if (centerDepth >= 0.008 && centerDepth < 0.062 && oi.sd2 > 0.004) {
            // Center sat on the detached fracture half -> concave hemispherical ooid mold/socket!
            float dSocket = smax(dRoughBase, -oi.sd1, 0.0035);
            dRough = mix(dRoughBase, dSocket, baseFade * 0.90);
        }
        float matRough = (vnoise3(p * 44.0) - 0.5) * 0.003 * smoothstep(-0.004, 0.012, oi.sd1);
        dRough += matRough;
    }

    // Polished petrographic cutaway face with subtle recessed intergranular pores & uOpen acid-etch relief
    float dCutMod = dCut;
    if (abs(dCut) < 0.030 && dRoughBase < 0.07) {
        OoidInfo oi = evalOoidLattice(p);
        float poreZone = smoothstep(0.013, 0.028, oi.sd1) * smoothstep(0.013, 0.028, oi.sd2);
        float poreMask = poreZone * smoothstep(0.68, 0.88, vnoise3(p * 24.0 + vec3(5.2, 1.9, 8.7)));
        dCutMod += poreMask * 0.0065;

        float open = sat(uOpen);
        if (open > 0.01 && oi.rNorm < 1.0) {
            float coatWave = sin(oi.rNorm * 34.0 + oi.h3.x * 6.0);
            float etch = (0.5 - 0.5 * coatWave) * smoothstep(0.24, 0.38, oi.rNorm) * 0.0030 * open;
            dCutMod += etch;
        }
    }

    // Crisp beveled intersection between rough fish-roe exterior and polished petrographic section
    float dFinal = smax(dRough, dCutMod, 0.0085);
    float matId = (dCutMod > dRough - 0.0042) ? 2.0 : 1.0;
    return vec2(dFinal, matId);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

float mapDistCoarse(vec3 p) {
    float bound = length(p - vec3(-0.02, 0.38, -0.02)) - 1.50;
    if (bound > 0.95) return bound;
    return smax(mapBlockCoarse(p), cutawayPlane(p), 0.0085);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.0005, 0.00028 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Conservative raymarching with 5-step binary bisection on sign crossing
vec2 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        float hitEps = max(0.00038, 0.00022 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.62, 0.00016, 0.20);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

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
        float h = 0.015 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.26 / float(i));
    }
    return clamp(ao, 0.14, 1.0);
}

float inspectSweep() {
    return 0.62 * sin(loopAngle(1.20));
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = inspectSweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-2.1 + 1.0 * sw, 3.2, 2.2) - p * 0.12);
        keyCol  = vec3(1.28);
        fillDir = normalize(vec3(2.8, 1.7, 0.9));
        fillCol = vec3(0.30);
        rimDir  = normalize(vec3(-0.5, 2.2, -3.0));
        rimCol  = vec3(0.45);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.7, 0.82, 1.10 + 0.7 * sw));
        keyCol  = vec3(1.75, 1.60, 1.38);
        fillDir = normalize(vec3(2.6, 1.2, 1.3));
        fillCol = vec3(0.16, 0.19, 0.24);
        rimDir  = normalize(vec3(1.2, 1.0, -2.9));
        rimCol  = vec3(0.38, 0.44, 0.50);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(-0.8 + 0.6 * sw, 1.50, -3.5));
        keyCol  = vec3(1.92, 1.76, 1.50);
        fillDir = normalize(vec3(-1.3, 1.8, 2.6));
        fillCol = vec3(0.24, 0.26, 0.30);
        rimDir  = normalize(vec3(2.2, 1.4, -2.3));
        rimCol  = vec3(1.16, 1.20, 1.26);
    } else {
        keyDir  = normalize(vec3(-1.9 + 1.30 * sw, 3.05, 2.35 - 0.52 * sw) - p * 0.12);
        keyCol  = vec3(1.36, 1.28, 1.15);
        fillDir = normalize(vec3(2.9, 1.7, 0.9));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = normalize(vec3(-0.7, 2.1, -3.0));
        rimCol  = vec3(0.56, 0.60, 0.65);
    }
}

vec3 studioSky(vec3 d, vec3 p, float rough) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float sw = inspectSweep();

    vec3 lowCol  = mix(vec3(0.020, 0.022, 0.025), vec3(0.028), neutral);
    vec3 highCol = mix(vec3(0.15, 0.165, 0.18), vec3(0.18), neutral);
    vec3 c = mix(lowCol, highCol, smoothstep(-0.22, 0.85, d.y));

    vec3 a = normalize(d + vec3(0.05 * p.x, 0.02 * p.y, 0.05 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.035 + rough * 0.85;
    float above = smoothstep(0.02, 0.20, a.y);

    float keyPanel = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.45 - 0.38 * sw) - 0.44, abs(uv.y + 0.24) - 0.58));
    float rimStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.15) - 0.16, abs(uv.y - 0.18) - 1.30));
    float negFlag  = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.24) - 0.22, abs(uv.y + 0.10) - 1.10));

    vec3 keyCol = mix(vec3(2.15, 2.05, 1.88), vec3(1.90), neutral);
    vec3 rimCol = mix(vec3(1.26, 1.40, 1.58), vec3(1.42), neutral);

    if (uLightMode == 2) keyPanel *= 0.28;
    else if (uLightMode == 3) { keyPanel *= 0.18; rimStrip *= 2.2; c *= 0.48; }

    float flagAtten = 1.0 - 0.78 * negFlag * above;
    return c * flagAtten + above * (keyCol * keyPanel + rimCol * rimStrip);
}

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

float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.036);
    float r2 = r * r;
    float a2 = max(0.0018, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(7.5, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.12) * (ndv + 0.12), 1e-4));
}

// Shade the oolitic limestone specimen (polished petrographic cutaway + rough fish-roe fracture!)
vec3 shadeOolite(vec3 p, vec3 n, vec3 rd, float matId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.015, keyDir, 3.2);
    float ao = calcAO(p, n);
    OoidInfo oi = evalOoidLattice(p);

    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir) * 0.5 + 0.5, 0.0);
    float ndr = max(dot(n, rimDir), 0.0);
    float macroBed = fbm3(p * vec3(2.8, 9.0, 2.8) + vec3(1.5, 3.2, 4.1));

    // Rich, warm Bath / Cotswold oolitic limestone palette (linear RGB, balanced contrast!)
    vec3 colIvoryOoid   = vec3(0.56, 0.47, 0.34);   // warm honey-ivory radial calcite cortex
    vec3 colWarmOchre   = vec3(0.38, 0.275, 0.175); // warm iron-tinted ooid coat
    vec3 colDarkMicrite = vec3(0.145, 0.105, 0.072);// crisp dark micrite concentric ring & peloid
    vec3 colSparite     = vec3(0.215, 0.205, 0.195);// translucent cooler grey-taupe blocky sparite
    vec3 colRimCement   = vec3(0.62, 0.56, 0.46);   // crisp thin isopachous dogtooth rim fringe
    vec3 colQuartzNuc   = vec3(0.38, 0.40, 0.41);   // glassy translucent detrital quartz silt nucleus

    // ------------------------------------------------------------------
    // Material 2.0: Polished Petrographic Cutaway Section
    // ------------------------------------------------------------------
    if (abs(matId - 2.0) < 0.5) {
        float contactMid = 0.5 * (oi.sd2 - oi.sd1);
        float insideOoid = smoothstep(0.0018, -0.0016, oi.sd1) * smoothstep(-0.001, 0.0025, contactMid);

        // Local radial tangent on cut plane for radial-fibrous calcite optical sheen
        vec3 radDir = oi.rel / max(oi.rNorm, 1e-4);
        vec3 tanRaw = radDir - n * dot(radDir, n);
        float tanLen = length(tanRaw);
        vec3 radT = (tanLen > 1e-3) ? (tanRaw / tanLen) : normalize(cross(n, vec3(0.0, 1.0, 0.02)));
        vec3 radB = cross(n, radT);

        // Organic radial warp on concentric cortical layers
        float coatWarp = (vnoise3(oi.rel * 4.5 + oi.h3 * 19.0) - 0.5) * 0.048;
        float rCoat = oi.rNorm + coatWarp;

        // Per-ooid nucleus radius & type: ~22% are superficial ooids (larger nucleus, 1-2 coats!)
        bool isSuperficial = (oi.h3.x > 0.78);
        float nucRad = isSuperficial ? mix(0.56, 0.72, oi.h3.y) : mix(0.22, 0.44, oi.h3.y);
        float nucType = oi.h3.z;

        float nucDist;
        vec3 nucCol;
        float nucGloss = 0.12;
        if (nucType < 0.40) {
            // Dark rounded micrite peloid nucleus with micro-speckle
            nucDist = oi.rNorm + (vnoise3(oi.rel * 6.0 + oi.h3 * 11.0) - 0.5) * 0.075 - nucRad;
            nucCol = mix(colDarkMicrite * 0.58, colDarkMicrite * 1.12, vnoise3(p * 78.0));
            nucGloss = 0.28;
        } else if (nucType < 0.74) {
            // Angular detrital quartz silt nucleus
            vec3 qr = oi.rel;
            qr.xz = rot2(oi.h3.x * 6.28) * qr.xz;
            qr.xy = rot2(oi.h3.y * 6.28) * qr.xy;
            float qPoly = max(max(abs(qr.x) * 1.15, abs(qr.y) * 0.95), abs(qr.z) * 1.10);
            qPoly = max(qPoly, (abs(qr.x) + abs(qr.y) + abs(qr.z)) * 0.66);
            nucDist = qPoly - nucRad * 0.88;
            nucCol = mix(colQuartzNuc * 0.74, vec3(0.52, 0.54, 0.53), vnoise3(p * 88.0));
            nucGloss = 0.055;
        } else {
            // Tiny curved shell/bioclast fragment nucleus (classic skeletal-core ooid!)
            vec3 sr = oi.rel;
            sr.xz = rot2(oi.h3.x * 6.28) * sr.xz;
            float arcR = abs(length(sr.xz - vec2(0.18, 0.0)) - 0.34);
            float arcSpan = max(sr.x - 0.08, abs(sr.y) - 0.22);
            nucDist = max(arcR - 0.068, arcSpan);
            nucCol = mix(vec3(0.68, 0.63, 0.52), vec3(0.42, 0.36, 0.28), vnoise3(p * 82.0));
            nucGloss = 0.095;
        }
        float inNucleus = smoothstep(0.024, -0.024, nucDist);

        // Non-uniform episodic concentric cortical carbonate coats (thick radial-calcite layers
        // separated by razor-thin dark micrite growth-pause rings — never uniform bullseyes!)
        float numCoats = isSuperficial ? mix(14.0, 20.0, oi.h3.y) : mix(22.0, 40.0, oi.h3.x);
        float coatU = max(rCoat - nucRad, 0.0);
        // Non-linear accretion phase warp produces naturally irregular layer thicknesses!
        float coatPhase = coatU * numCoats + 1.35 * sin(coatU * 9.5 + oi.h3.y * 6.28) + oi.h3.z * 5.2;
        float ringPrimary = 0.5 + 0.5 * sin(coatPhase);
        float ringSecond  = 0.5 + 0.5 * sin(coatPhase * 1.85 + 1.4 * cos(coatPhase * 0.55));
        float darkLam     = smoothstep(0.76, 0.96, 1.0 - ringPrimary) * (0.65 + 0.35 * vnoise3(p * 54.0));
        float thinPause   = smoothstep(0.86, 0.98, 1.0 - ringSecond);
        float brightLam   = smoothstep(0.48, 0.86, ringPrimary);

        // Anti-aliased radial-fibrous aragonite/calcite crystal spokes inside cortex
        float angRad = atan(dot(oi.rel, radB), dot(oi.rel, radT) + 1e-7);
        float pFW = min(length(fwidth(p)), 0.04);
        float spokeRes = 1.0 - smoothstep(0.0020, 0.011, pFW);
        float radialSpokes = mix(0.5,
            0.60 * (0.5 + 0.5 * sin(angRad * 34.0 + oi.h3.x * 9.0)) +
            0.40 * (0.5 + 0.5 * sin(angRad * 72.0 - oi.h3.y * 7.0)),
            spokeRes);

        vec3 ooidTone = mix(colIvoryOoid, colWarmOchre, 0.24 + 0.56 * oi.h3.x + 0.20 * macroBed);
        vec3 cortexCol = mix(ooidTone, colIvoryOoid * 1.10, 0.48 * brightLam);
        cortexCol = mix(cortexCol, colDarkMicrite, 0.72 * darkLam + 0.34 * thinPause);
        cortexCol *= (0.88 + 0.24 * radialSpokes) * (0.93 + 0.14 * vnoise3(p * 95.0));

        // Crisp dark micritized outer envelope on every ooid perimeter
        float outerEnv = exp(-sq((oi.rNorm - 0.968) / 0.036));
        cortexCol = mix(cortexCol, colDarkMicrite * 0.74, 0.76 * outerEnv);

        vec3 ooidCol = mix(cortexCol, nucCol, inNucleus);

        // Intergranular two-stage translucent crystalline sparry calcite cement (sparite):
        float inPlaneVis = smoothstep(0.86, 0.52, abs(dot(radDir, n)));
        float rimFringe = exp(-sq((oi.sd1 - 0.0040) / 0.0040)) * smoothstep(-0.001, 0.0015, oi.sd1) * inPlaneVis;

        vec3 spar = spariteCrystal(p * 34.0);
        // Very delicate crystal-boundary hairline (crystalline mosaic, never thick cartoon Voronoi outlines!)
        float sparSeam = 1.0 - smoothstep(0.006, 0.042, spar.x);
        // Per-crystal rhombohedral calcite cleavage-twinning striae!
        float clevAng = spar.y * 3.14159 + spar.z * 2.0;
        vec3 cutU = normalize(cross(n, vec3(0.0, 1.0, 0.02)));
        vec3 cutV = cross(n, cutU);
        vec2 cUV = vec2(dot(p, cutU), dot(p, cutV));
        float twinCoord = cUV.x * cos(clevAng) + cUV.y * sin(clevAng);
        float twinLines = mix(0.5, 0.5 + 0.5 * sin(twinCoord * 240.0 + spar.y * 12.0), spokeRes);
        float twinSharp = smoothstep(0.82, 0.98, twinLines);

        // Translucent smoky-honey to clear-pearl calcite crystal tone variation
        vec3 sparClear = vec3(0.28, 0.275, 0.265);
        vec3 sparDeep  = vec3(0.145, 0.140, 0.135);
        vec3 sparCol = mix(sparDeep, sparClear, 0.30 + 0.70 * spar.y);
        sparCol = mix(sparCol, vec3(0.36, 0.35, 0.33), 0.24 * twinSharp);
        sparCol = mix(sparCol, vec3(0.095, 0.090, 0.085), 0.34 * sparSeam);
        sparCol = mix(sparCol, colRimCement, 0.66 * rimFringe);

        // Residual unfilled intergranular vuggy pores
        float poreZone = smoothstep(0.013, 0.028, oi.sd1) * smoothstep(0.013, 0.028, oi.sd2);
        float poreMask = poreZone * smoothstep(0.68, 0.88, vnoise3(p * 24.0 + vec3(5.2, 1.9, 8.7)));
        sparCol = mix(sparCol, vec3(0.042, 0.038, 0.034), 0.78 * poreMask);

        vec3 albedo = mix(sparCol, ooidCol, insideOoid);

        // Micro-normal: rhombohedral calcite cleavage facet tilt per sparite crystal + concentric etch bevel
        vec3 sparN = normalize(n + (hash33(floor(p * 34.0 + spar.y * 13.0)) - 0.5) * 0.16
                                 + (cutU * cos(clevAng) + cutV * sin(clevAng)) * (twinLines - 0.5) * 0.04);
        float ringSlope = cos(coatPhase) * (0.016 + 0.048 * sat(uOpen)) * (1.0 - inNucleus);
        vec3 ooidN = normalize(n + radT * ringSlope);
        vec3 nPol = normalize(mix(sparN, ooidN, insideOoid));

        // Subtle silky radial-calcite sheen in ooid cortices
        vec3 hKey = normalize(keyDir + v);
        float th = dot(radT, hKey);
        float sinTH = sqrt(max(0.0, 1.0 - th * th));
        float radialSheen = pow(max(sinTH, 1e-4), 14.0) * insideOoid * (1.0 - inNucleus) * ndl * sh;

        // Crisp crystalline calcite cleavage flash in blocky sparite cement
        float sparGlint = ggxSpec(sparN, v, keyDir, 0.065) * (1.0 - insideOoid) * (1.0 - poreMask) * sh;

        if (uLightMode == 1) {
            float l = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(sat(0.08 + l * 1.35));
        }

        vec3 hemi = (uLightMode == 1)
            ? mix(vec3(0.045), vec3(0.15), 0.5 + 0.5 * n.y)
            : mix(vec3(0.055, 0.048, 0.042), vec3(0.13, 0.135, 0.145), 0.5 + 0.5 * n.y);
        if (uLightMode == 3) hemi *= 0.48;

        vec3 diff = albedo * (keyCol * ndl * sh * 1.02 + fillCol * ndf * 0.48 + rimCol * ndr * 0.32 + hemi);

        // Polished calcite dielectric Fresnel clearcoat (n ≈ 1.58 -> F0 ≈ 0.051)
        float cosI = sat(dot(nPol, v));
        float F = 0.051 + 0.949 * pow(max(1.0 - cosI, 1e-5), 5.0);
        float roughCoat = mix(0.058, mix(0.095, nucGloss, inNucleus), insideOoid) + 0.35 * poreMask + 0.07 * sat(uOpen);
        vec3 env = studioSky(reflect(rd, nPol), p, roughCoat) * (0.48 + 0.52 * sh) * (1.0 - 0.75 * poreMask);

        float specKey  = ggxSpec(nPol, v, keyDir, roughCoat) * sh;
        float specFill = ggxSpec(nPol, v, fillDir, 0.16);
        float specRim  = ggxSpec(nPol, v, rimDir, 0.09);
        vec3 specDirect = keyCol * (specKey * 0.85 + sparGlint * 0.72) + fillCol * specFill * 0.28 + rimCol * specRim * (uLightMode == 3 ? 1.48 : 0.46);

        vec3 sheenCol = (uLightMode == 1) ? vec3(0.45) : vec3(0.86, 0.76, 0.58);
        vec3 col = ao * (diff + sheenCol * keyCol * radialSheen * 0.30) * (1.0 - 0.35 * F)
                 + F * (env * 0.95 + specDirect);
        return max(col, vec3(0.0));
    }

    // ------------------------------------------------------------------
    // Material 1.0: Rough Fractured "Fish-Roe" Oolitic Limestone Exterior
    // Fine gritty carbonate micro-grain + intact smooth satin ooid pearls & sockets!
    // ------------------------------------------------------------------
    float centerDepth = mapBlockCoarse(oi.siteW);
    bool isSocket = (centerDepth >= 0.002);
    float onOoid = smoothstep(0.009, -0.004, oi.sd1);
    float fineGrain = vnoise3(p * 86.0);
    float microPit  = vnoise3(p * 185.0);

    vec3 nRough = normalize(n + vec3(
        vnoise3(p * 95.0 + vec3(2.1, 0.0, 0.0)) - 0.5,
        vnoise3(p * 95.0 + vec3(0.0, 2.1, 0.0)) - 0.5,
        vnoise3(p * 95.0 + vec3(0.0, 0.0, 2.1)) - 0.5
    ) * mix(0.28, 0.075, onOoid));

    vec3 domeCol = mix(colIvoryOoid * 0.96, colWarmOchre * 1.15, 0.35 * oi.h3.x + 0.45 * macroBed);
    vec3 cementCol = mix(vec3(0.22, 0.185, 0.145), vec3(0.36, 0.31, 0.24), fineGrain);
    vec3 roughAlbedo = mix(cementCol, domeCol, onOoid * (isSocket ? 0.32 : 0.96));

    if (isSocket && oi.sd1 < 0.012) {
        roughAlbedo = mix(roughAlbedo, colDarkMicrite * 1.12, 0.56 * onOoid);
    }
    roughAlbedo *= (0.84 + 0.28 * fineGrain) * (0.91 + 0.18 * microPit);

    if (uLightMode == 1) {
        float l = dot(roughAlbedo, vec3(0.2126, 0.7152, 0.0722));
        roughAlbedo = vec3(sat(0.10 + l * 1.30));
    }

    float diffRough = orenNayar(nRough, v, keyDir, 0.82) * sh;
    vec3 hemiR = (uLightMode == 1)
        ? mix(vec3(0.045), vec3(0.15), 0.5 + 0.5 * n.y)
        : mix(vec3(0.06, 0.05, 0.042), vec3(0.135, 0.135, 0.130), 0.5 + 0.5 * n.y);
    if (uLightMode == 3) hemiR *= 0.48;

    float domeSpec = ggxSpec(nRough, v, keyDir, mix(0.55, 0.30, onOoid)) * sh * 0.17;
    vec3 colR = ao * roughAlbedo * (keyCol * diffRough * 1.14 + fillCol * ndf * 0.50 + rimCol * ndr * 0.36 + hemiR)
              + keyCol * domeSpec;
    return max(colR, vec3(0.0));
}

// Studio bench surface (y = 0)
vec3 shadeBench(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float grain = hash12(floor(p.xz * 260.0)) - 0.5;
    float slate = fbm3(vec3(p.xz * 2.2, 1.7));
    vec3 baseCol = (uLightMode == 1)
        ? vec3(0.20 + 0.03 * slate) * (1.0 + 0.015 * grain)
        : mix(vec3(0.130, 0.136, 0.144), vec3(0.180, 0.186, 0.194), slate) * (1.0 + 0.015 * grain);

    float contact = smoothstep(0.62, 1.24, length(p.xz - vec2(-0.02, -0.02)));
    float raySh = softShadow(p + vec3(0.0, 0.010, 0.0), keyDir, 3.2);
    float sh = min(0.20 + 0.80 * contact, 0.22 + 0.78 * raySh);

    float r2 = dot(p.xz - vec2(-0.04, 0.04), p.xz - vec2(-0.04, 0.04));
    float pool = 0.44 + 0.62 * exp(-0.18 * r2);

    vec3 n = vec3(0.0, 1.0, 0.0);
    float spec = ggxSpec(n, -rd, keyDir, 0.54) * sh * 0.11;
    vec3 env = studioSky(reflect(rd, n), p, 0.62) * 0.034 * sh;

    vec3 col = baseCol * (0.28 + 0.72 * sh) * pool * (uLightMode == 3 ? 0.58 : 1.0) + keyCol * spec + env;
    float fog = smoothstep(5.0, 15.0, length(p.xz));
    vec3 bg = (uLightMode == 1) ? vec3(0.10) : vec3(0.066, 0.072, 0.080);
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
        // ~2.5x petrographic macro straddling the beveled rim: intact protruding fish-roe ooid domes
        // & plucked sockets above, dense sliced concentric coated ooids, nuclei & sparite below!
        eye   = vec3(0.46 + 0.07 * camSway, 1.16, 1.24);
        at    = vec3(0.04, 0.48, 0.16);
        focal = 3.50;
    } else {
        // Hero 3/4 view showing rough fractured fish-roe limestone flanks & polished ooid section
        eye   = vec3(0.76 + 0.28 * camSway, 1.56, 2.34 - 0.10 * camSway);
        at    = vec3(0.00, 0.36, 0.02);
        focal = 2.42;
    }

    vec3 fwd = normalize(at - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float scale = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / scale;
    vec3 rd = normalize(focal * fwd + uv.x * right + uv.y * up);

    float groundT = (rd.y < -0.001) ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = trace(eye, rd, groundT);

    if (hit.y < 0.0) {
        if (groundT >= FAR) {
            return (uLightMode == 1) ? vec3(0.10) : vec3(0.066, 0.072, 0.080);
        }
        return shadeBench(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    return shadeOolite(p, n, rd, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.80 : ((uLightMode == 2 || uLightMode == 3) ? 1.02 : 0.90);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
