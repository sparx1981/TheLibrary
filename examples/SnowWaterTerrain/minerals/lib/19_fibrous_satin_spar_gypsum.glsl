#version 300 es
// Study 19: Fibrous Satin Spar Gypsum
// 3D antitaxial vein-filling fibrous gypsum (CaSO4·2H2O, satin spar) specimen
// pairing a gently arched silky-lustre main bundle and stepped {010} parallel
// fibre-cleavage ledges with a ragged fractured Triassic red-mudstone host-rock
// vein wall clinging perpendicular to the fibres on the right flank. Strictly
// parallel acicular gypsum fibres and a high-contrast Kajiya-Kay cylindrical
// reflection model produce satin spar's iconic luminous "cat's-eye" chatoyant
// pearl ribbon running perpendicular to the fibres and gliding dramatically along
// the arched bar as the studio light sweeps.
// uOpen (0..1) shifts the sweeping chatoyancy angle and steps out a front fibrous cleavage splinter.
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

float vnoise1(float x) {
    float i = floor(x);
    float f = x - i;
    float u = f * f * (3.0 - 2.0 * f);
    return mix(hash11(i), hash11(i + 1.0), u);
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

float fbm3(vec3 p) {
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(13.1, 7.3, 19.7);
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
// Curved Antitaxial Satin Spar Vein Fibre Frame
// Generous natural longitudinal arch focuses H·T = 0 into a razor-crisp vertical cat's-eye!
float veinArchY(float x) {
    return 0.56 * cos(clamp(x * 1.26, -1.42, 1.42)) + 0.06;
}

float veinArchSlopeY(float x) {
    float cx = clamp(x * 1.26, -1.42, 1.42);
    return -0.56 * 1.26 * sin(cx);
}

float veinShearZ(float x) {
    return 0.045 * sin(x * 1.35);
}

float veinShearSlopeZ(float x) {
    return 0.045 * 1.35 * cos(x * 1.35);
}

// Strictly parallel local fibre tangent T(p) curving smoothly over the arched bar
vec3 fibreTangentAt(vec3 p, vec3 n) {
    float archW = smoothstep(0.05, 0.36, p.y);
    vec3 rawT = normalize(vec3(1.0, veinArchSlopeY(p.x) * archW, veinShearSlopeZ(p.x)));
    vec3 proj = rawT - n * dot(rawT, n);
    float len = length(proj);
    return (len > 1e-3) ? (proj / len) : normalize(cross(n, vec3(0.0, 0.0, 1.0)));
}

// 1D Polar-Cross Fibre Coordinate: strictly constant along every parallel fibre!
// Eliminates contour wood-grain swirls completely so fibres run like straight hair-thin silk!
float fibreLineCoord(vec3 p) {
    float zRel = p.z - veinShearZ(p.x);
    float yArc = veinArchY(p.x);
    // Parameterize cleanly by angular arc over the curved bar cross-section
    float yOff = p.y - (yArc - 0.54);
    float ang = atan(zRel, max(yOff + 0.22, 0.05));
    return ang;
}

// ----------------------------------------------------------------------
// Sculptural Stepped Fibrous Satin Spar Bar + Cleaved Front Splinter SDF
// Returns dist; sets subMat:
//   1.0 = arched silky parallel-fibre satin spar bar & cleavage ledges
//   1.2 = cleaved front parallel-fibre gypsum splinter (own straight 1D fibre axis!)
//   1.5 = splintered left fractured fibre-bundle ends
float mapSatinSparBar(vec3 p, out float subMat) {
    float zRel = p.z - veinShearZ(p.x);
    float yTop = veinArchY(p.x);

    // Arched cylindrical/cabochon cross-section across width Z
    float halfW = 0.43 - 0.05 * sq(clamp(p.x / 0.90, -1.0, 1.0));
    float zNorm = zRel / max(halfW, 1e-4);
    float crownDrop = 0.20 * zNorm * zNorm;

    // Crisp continuous parallel {010} fibre-cleavage terrace steps running cleanly end-to-end!
    float step1 = smoothstep(0.18, 0.195, zRel) * 0.072;
    float step2 = smoothstep(0.30, 0.315, zRel) * 0.078;
    float stepRear = smoothstep(-0.26, -0.278, zRel) * 0.062;

    // Subtle 1D parallel bundle fluting strictly constant along X (zero swirling!)
    float fAng = fibreLineCoord(p);
    float bundleRib = (vnoise1(fAng * 38.0 + 4.2) - 0.5) * 0.0068
                    + (vnoise1(fAng * 96.0 + 11.7) - 0.5) * 0.0022;

    float dTop = (p.y - (yTop - crownDrop - step1 - step2 - stepRear)) * 0.88 + bundleRib;
    float dSide = (abs(zRel) - halfW) + (vnoise1(p.y * 42.0 + 2.3) - 0.5) * 0.007;

    // Left fractured splintery fibrous end (x ~ -0.82): crisp staggered needle-bundle steps!
    float endCell = floor(fAng * 22.0);
    float endStagger = (hash11(endCell * 17.3 + 5.1) - 0.5) * 0.14
                     + (vnoise1(fAng * 68.0) - 0.5) * 0.038;
    float dLeftEnd = (-p.x - 0.82) + endStagger;

    // Right vein-wall interface (x ~ +0.76) where parallel fibres terminate cleanly at host mudstone
    float wallWave = (vnoise2(vec2(zRel * 5.5, p.y * 5.5)) - 0.5) * 0.055;
    float dRightEnd = (p.x - 0.76) + wallWave;

    float dMain = smax(dTop, dSide, 0.016);
    dMain = smax(dMain, max(dLeftEnd, dRightEnd), 0.009);
    dMain = smax(dMain, -p.y, 0.010);

    // Natural cleaved parallel-fibre gypsum splinter shard resting beside the front-left shoulder
    // Slides slightly outward & reveals a clean fibrous cleavage gap when uOpen > 0!
    float open = sat(uOpen);
    vec3 sp = p - vec3(-0.24, 0.0, 0.45 + 0.13 * open);
    float spW = mix(0.068, 0.026, smoothstep(0.10, 0.46, abs(sp.x)));
    float spArch = 0.135 * cos(clamp(sp.x * 2.1, -1.35, 1.35)) + 0.015;
    float spBox = max(max(abs(sp.x) - 0.46, abs(sp.z) - spW), sp.y - spArch);
    // Purely 1D parallel cleavage ribs along splinter height/width (strictly straight along X!)
    spBox += (vnoise1(sp.y * 92.0 + sp.z * 38.0) - 0.5) * 0.0038;
    float spEndL = (-sp.x - 0.42) + (hash11(floor(sp.y * 65.0) * 11.3) - 0.5) * 0.085;
    float spEndR = ( sp.x - 0.42) + (hash11(floor(sp.y * 60.0) * 19.1) - 0.5) * 0.085;
    float dSplinter = smax(max(spBox, max(spEndL, spEndR)), -p.y, 0.007);

    float dFinal = min(dMain, dSplinter);
    if (dSplinter < dMain) {
        subMat = 1.2;
    } else {
        subMat = (dLeftEnd > max(dTop, dSide) - 0.007) ? 1.5 : 1.0;
    }
    return dFinal;
}

// Organic Ragged Fractured Triassic Red-Mudstone Host-Rock Vein Wall clinging to right end!
float mapHostRock(vec3 p) {
    float zRel = p.z - veinShearZ(p.x);
    float wallWave = (vnoise2(vec2(zRel * 5.5, p.y * 5.5)) - 0.5) * 0.055;

    vec3 q = p - vec3(0.88, 0.24, 0.02);
    float dIn = (0.76 - p.x) - wallWave;
    // Layered, angular sedimentary shale/mudstone cleavage planes
    float dOut1 = dot(q, normalize(vec3(0.92, 0.34,  0.18))) - 0.14;
    float dOut2 = dot(q, normalize(vec3(0.84, 0.38, -0.38))) - 0.16;
    float dOut3 = dot(q, normalize(vec3(0.32, 0.45,  0.83))) - 0.36;
    float dOut4 = dot(q, normalize(vec3(0.28, 0.42, -0.86))) - 0.36;
    float yCap = veinArchY(0.80) - 0.14 * sq(clamp(zRel / 0.40, -1.0, 1.0)) + 0.04 * sin(zRel * 9.0 + 0.8);
    float dTop = p.y - yCap;

    // Crisp layered sedimentary shale cleavage steps & fine rock chip relief
    float shaleBed = sin(p.y * 36.0 + 2.2 * fbm3(p * 7.0)) * 0.009;
    float crag = (fbm3(p * vec3(7.5, 13.0, 7.5) + vec3(2.3, 4.1, 7.2)) - 0.5) * 0.088
               + (vnoise3(p * 26.0) - 0.5) * 0.018;
    float d = max(max(dIn, max(dOut1, dOut2)), max(max(dOut3, dOut4), dTop)) + crag + shaleBed;
    return smax(d, -p.y, 0.012);
}

vec2 mapScene(vec3 p) {
    float bound = length(p - vec3(0.04, 0.30, 0.06)) - 1.52;
    if (bound > 0.95) return vec2(bound, 1.0);

    float subMat = 1.0;
    float dSpar = mapSatinSparBar(p, subMat);
    float dRock = mapHostRock(p);

    if (dRock < dSpar) {
        return vec2(dRock, 2.0);
    }
    return vec2(dSpar, subMat);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.00048, 0.00026 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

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
        t += clamp(h.x * 0.68, 0.00016, 0.22);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 52; i++) {
        float h = mapDist(p + l * t);
        if (h < 0.001) return 0.05;
        res = min(res, clamp(8.0 * h / t, 0.05, 1.0));
        t += clamp(h * 0.68, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.016 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.26 / float(i));
    }
    return clamp(ao, 0.14, 1.0);
}

float chatoyancySweep() {
    // At t=1.2, sin(1.2*1.45 - 1.74) = 0 -> places the razor cat's-eye dead-center on the crown!
    // At t=2.2, sin(2.2*1.45 - 1.74) = +0.99 -> glides the cat's-eye cleanly across the arch!
    float tSw = 0.92 * sin(loopAngle(1.45) - 1.74);
    return tSw + 0.48 * sat(uOpen);
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = chatoyancySweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-0.48 + 1.85 * sw, 3.10, 1.50) - p * 0.12);
        keyCol  = vec3(1.28);
        fillDir = normalize(vec3(2.8, 1.6, 1.0));
        fillCol = vec3(0.22);
        rimDir  = normalize(vec3(-0.5, 1.9, -3.0));
        rimCol  = vec3(0.40);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.3 + 1.0 * sw, 0.80, 1.20));
        keyCol  = vec3(1.68, 1.56, 1.40);
        fillDir = normalize(vec3(2.5, 1.1, 1.2));
        fillCol = vec3(0.14, 0.17, 0.22);
        rimDir  = normalize(vec3(1.2, 1.0, -2.9));
        rimCol  = vec3(0.38, 0.44, 0.52);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(-0.20 + 1.30 * sw, 1.20, -3.5));
        keyCol  = vec3(1.90, 1.72, 1.46);
        fillDir = normalize(vec3(-1.3, 1.8, 2.7));
        fillCol = vec3(0.18, 0.21, 0.26);
        rimDir  = normalize(vec3(2.0, 1.3, -2.4));
        rimCol  = vec3(1.15, 1.20, 1.26);
    } else {
        // Centered at keyDir.x = -0.48 so H.x = 0 right on the arched crown at t = 1.2!
        keyDir  = normalize(vec3(-0.48 + 2.05 * sw, 3.05, 1.48 - 0.22 * sw) - p * 0.12);
        keyCol  = vec3(1.34, 1.30, 1.24);
        fillDir = normalize(vec3(2.9, 1.6, 1.1));
        fillCol = vec3(0.18, 0.22, 0.28);
        rimDir  = normalize(vec3(-0.6, 1.9, -3.1));
        rimCol  = vec3(0.48, 0.54, 0.62);
    }
}

vec3 studioSky(vec3 d, vec3 p, float rough) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float sw = chatoyancySweep();

    vec3 lowCol  = mix(vec3(0.016, 0.018, 0.022), vec3(0.022), neutral);
    vec3 highCol = mix(vec3(0.12, 0.14, 0.16), vec3(0.15), neutral);
    vec3 c = mix(lowCol, highCol, smoothstep(-0.22, 0.85, d.y));

    vec3 a = normalize(d + vec3(0.04 * p.x, 0.02 * p.y, 0.04 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.036 + rough * 0.80;
    float above = smoothstep(0.02, 0.18, a.y);

    float keyPanel = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.45 * sw) - 0.34, abs(uv.y + 0.24) - 0.58));
    float rimStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.12) - 0.16, abs(uv.y - 0.18) - 1.30));

    vec3 keyCol = mix(vec3(1.85, 1.80, 1.72), vec3(1.70), neutral);
    vec3 rimCol = mix(vec3(1.18, 1.30, 1.46), vec3(1.30), neutral);
    if (uLightMode == 2) keyPanel *= 0.24;
    else if (uLightMode == 3) { keyPanel *= 0.16; rimStrip *= 2.1; c *= 0.45; }

    return c + above * (keyCol * keyPanel + rimCol * rimStrip);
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
    float r = max(rough, 0.04);
    float r2 = r * r;
    float a2 = max(0.002, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(6.5, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.12) * (ndv + 0.12), 1e-4));
}

// ----------------------------------------------------------------------
// Shade Fibrous Satin Spar Gypsum (High-Contrast Cat's-Eye Silky Lustre!)
// ----------------------------------------------------------------------
vec3 shadeSatinSpar(vec3 p, vec3 n, vec3 rd, float matId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.014, keyDir, 3.2);
    float ao = calcAO(p, n);

    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir) * 0.5 + 0.5, 0.0);
    float ndr = max(dot(n, rimDir), 0.0);

    // ------------------------------------------------------------------
    // Material 2.0: Ragged Triassic Red-Mudstone Host-Rock Vein Wall
    // Layered sedimentary red-shale bedding, gritty siltstone & white gypsum stringers!
    // ------------------------------------------------------------------
    if (abs(matId - 2.0) < 0.25) {
        float m1 = fbm3(p * vec3(11.0, 22.0, 11.0) + vec3(3.2, 5.7, 1.4));
        float m2 = vnoise3(p * 82.0);
        float m3 = vnoise3(p * 175.0);
        // Fine white fibrous gypsum veinlet stringers + frosted crystal rim right at vein wall contact!
        float veinlet = exp(-abs(p.x - 0.86 + 0.038 * sin(p.z * 9.0 + p.y * 8.0)) * 105.0) * smoothstep(0.36, 0.72, m1);
        float frostRim = smoothstep(0.83, 0.75, p.x) * smoothstep(0.30, 0.72, m2);

        vec3 nRock = normalize(n + vec3(
            vnoise3(p * 74.0 + vec3(1.0, 0.0, 0.0)) - 0.5,
            vnoise3(p * 74.0 + vec3(0.0, 1.0, 0.0)) - 0.5,
            vnoise3(p * 74.0 + vec3(0.0, 0.0, 1.0)) - 0.5
        ) * 0.32);

        vec3 mudCol = mix(vec3(0.16, 0.062, 0.044), vec3(0.36, 0.148, 0.098), m1);
        mudCol *= (0.76 + 0.38 * m2) * (0.90 + 0.20 * m3);
        mudCol = mix(mudCol, vec3(0.66, 0.62, 0.57), sat(0.72 * veinlet + 0.45 * frostRim));

        if (uLightMode == 1) {
            float l = dot(mudCol, vec3(0.2126, 0.7152, 0.0722));
            mudCol = vec3(sat(0.09 + l * 1.18));
        }

        float diffM = orenNayar(nRock, v, keyDir, 0.90) * sh;
        vec3 hemiM = (uLightMode == 1) ? vec3(0.06) : vec3(0.062, 0.050, 0.048);
        float specM = ggxSpec(nRock, v, keyDir, 0.60) * sh * (0.08 + 0.14 * frostRim);
        vec3 colM = ao * mudCol * (keyCol * diffM + fillCol * ndf * 0.48 + rimCol * ndr * 0.34 + hemiM) + keyCol * specM;
        return max(colM, vec3(0.0));
    }

    // ------------------------------------------------------------------
    // Material 1.0, 1.2 & 1.5: Strictly-Parallel Fibrous Satin Spar Gypsum
    // ------------------------------------------------------------------
    bool isEndTips  = (abs(matId - 1.5) < 0.15);
    bool isSplinter = (abs(matId - 1.2) < 0.15);

    vec3 T;
    float fCoord;
    if (isSplinter) {
        // Front cleaved splinter has its OWN strictly straight parallel fibre axis along X!
        vec3 rawTS = normalize(vec3(1.0, -0.22 * sin(clamp((p.x + 0.24) * 2.1, -1.35, 1.35)), 0.0));
        vec3 projS = rawTS - n * dot(rawTS, n);
        T = (length(projS) > 1e-3) ? normalize(projS) : vec3(1.0, 0.0, 0.0);
        // Purely 1D vertical-horizontal cross-section coordinate -> ZERO oval swirls on splinter!
        fCoord = p.y * 4.4 + (p.z - 0.45) * 1.8 + 5.1;
    } else {
        T = fibreTangentAt(p, n);
        fCoord = fibreLineCoord(p);
    }
    vec3 B = normalize(cross(n, T));
    float fwAng = min(abs(fwidth(fCoord)), 0.08);
    float fineRes = 1.0 - smoothstep(0.0022, 0.011, fwAng);
    float medRes  = 1.0 - smoothstep(0.0065, 0.025, fwAng);

    // Multi-scale strictly parallel acicular gypsum fibres!
    // 1. Coarse parallel fibre bundles (always legible in hero!)
    float bId    = floor(fCoord * 36.0);
    float bFract = fract(fCoord * 36.0);
    float bundleTone = hash11(bId * 17.3 + 1.9);
    // Crisp dark hairline cleavage seams strictly between parallel fibre bundles!
    float bundleSeam = smoothstep(0.09, 0.015, min(bFract, 1.0 - bFract)) * smoothstep(0.45, 0.85, hash11(bId * 31.1 + 7.4)) * medRes;

    // 2. Medium individual hair-like crystal fibres (strictly straight along X!)
    float mId    = floor(fCoord * 135.0);
    float mFract = fract(fCoord * 135.0);
    float medFib = mix(0.5, hash11(mId * 23.7 + 4.3), medRes);
    float medGroove = mix(0.5, 0.5 + 0.5 * cos(mFract * 6.28318), medRes);

    // 3. Ultra-fine silky micro-fibrils (razor-crisp in Macro C=1!)
    float fineFib = mix(0.5, 0.5 + 0.5 * sin(fCoord * 420.0 + bundleTone * 6.28), fineRes);

    // Very gentle longitudinal opacity/translucency variation along each fibre (never breaks straightness!)
    float alongBreath = vnoise2(vec2(p.x * 3.2, bId * 0.7));
    float fibreVal = 0.36 * bundleTone + 0.36 * medFib + 0.28 * fineFib;

    // Subtle faint median antitaxial suture perpendicular to fibres (near x = -0.02)
    float sutDist = abs(p.x + 0.02 + 0.025 * sin(fCoord * 5.0));
    float medianSuture = exp(-sq(sutDist / 0.020)) * (0.35 + 0.65 * vnoise3(p * 16.0));
    // Subtle warm terracotta dust stain right at the host-rock contact (x -> 0.78)
    float wallContact = smoothstep(0.58, 0.80, p.x) * (0.45 + 0.55 * vnoise3(p * 14.0));

    // Perturb normal purely along cross-fibre bitangent B (keeps H·T = 0 cat's-eye RAZOR SHARP!)
    float cylTilt = ((medGroove - 0.5) * 0.24 + (fineFib - 0.5) * 0.14 + (bundleTone - 0.5) * 0.10) * (isEndTips ? 0.35 : 1.0);
    vec3 nFib = normalize(n + B * cylTilt);
    // Tiny per-bundle fibre misalignment (~2 deg) gives individual silk threads living sparkle!
    vec3 Tjitter = normalize(T + B * ((bundleTone - 0.5) * 0.042));

    // Authentic Translucent Pearlescent Satin Spar Body vs Cat's-Eye Contrast!
    // Deep silky translucent silver-alabaster flanks make the perpendicular snow-white cat's-eye POP!
    vec3 colDeepPearl = mix(vec3(0.135, 0.148, 0.168), vec3(0.245, 0.250, 0.262), fibreVal);
    // Subtle warm ivory-champagne tint along median suture & right mudstone vein contact
    colDeepPearl = mix(colDeepPearl, vec3(0.30, 0.20, 0.14), 0.32 * medianSuture + 0.52 * wallContact);
    // Crisp dark hairline cleavage shadows between parallel fibre bundles
    colDeepPearl *= (1.0 - 0.55 * bundleSeam) * (0.90 + 0.20 * alongBreath);

    if (isEndTips) {
        float tipGrain = vnoise2(vec2(p.z * 95.0, p.y * 95.0));
        colDeepPearl = mix(vec3(0.22, 0.22, 0.225), vec3(0.38, 0.37, 0.36), tipGrain);
    }

    if (uLightMode == 1) {
        float l = dot(colDeepPearl, vec3(0.2126, 0.7152, 0.0722));
        colDeepPearl = vec3(sat(0.09 + l * 1.10));
    }

    // ------------------------------------------------------------------
    // Signature Kajiya-Kay / Gaussian Cylindrical-Fibre Chatoyancy ("Cat's-Eye" Band!)
    // Peaks RAZOR-SHARPLY strictly where half-vector H is perpendicular to fibre tangent T (H·T = 0)!
    // ------------------------------------------------------------------
    vec3 hKey  = normalize(keyDir + v);
    vec3 hFill = normalize(fillDir + v);
    vec3 hRim  = normalize(rimDir + v);

    float thKey   = dot(Tjitter, hKey);
    float faceVis = smoothstep(-0.08, 0.26, dot(n, keyDir)) * (0.22 + 0.78 * sh);

    // High-contrast Gaussian cat's-eye ribbon profile in thKey = H·T:
    //   1. Blazing razor-crisp central pearl cat's-eye line (sigma = 0.075)
    //   2. Gleaming silky satin band shoulder (sigma = 0.19)
    //   3. Soft pearlescent longitudinal sheen (sigma = 0.42)
    float catRazor  = exp(-sq(thKey / 0.075)) * faceVis;
    float catRibbon = exp(-sq(thKey / 0.190)) * faceVis;
    float catHalo   = exp(-sq(thKey / 0.420)) * faceVis;

    // Individual parallel silk fibres shimmer crisply across the glowing cat's-eye ribbon!
    float fibreShimmer = 0.65 + 0.68 * fibreVal + 0.32 * medGroove;

    float thFill    = dot(Tjitter, hFill);
    float fillSheen = exp(-sq(thFill / 0.24)) * ndf;

    float thRim    = dot(Tjitter, hRim);
    float rimSheen = exp(-sq(thRim / 0.18)) * (0.30 + 0.70 * ndr);

    float chatMask = isEndTips ? 0.10 : (1.0 - 0.48 * bundleSeam);

    vec3 catCoreCol = (uLightMode == 1) ? vec3(0.96) : vec3(1.00, 0.985, 0.955);
    vec3 catHaloCol = (uLightMode == 1) ? vec3(0.72) : vec3(0.84, 0.88, 0.93);

    vec3 chatoyancy = chatMask * fibreShimmer * (
        catCoreCol * keyCol * (catRazor * 1.55 + catRibbon * 0.72) +
        catHaloCol * keyCol * catHalo * 0.22 +
        catHaloCol * fillCol * fillSheen * 0.22 +
        catCoreCol * rimCol * rimSheen * (uLightMode == 3 ? 1.05 : 0.34)
    );

    // Translucent gypsum warm-ivory internal subsurface piping — modulated by parallel fibres
    // & cleavage seams so individual glowing crystal bundles stay razor-crisp in Backlit L=3!
    float ndlWrap = sat((dot(nFib, keyDir) + 0.38) / 1.38);
    float backTrans = pow(max(sat(dot(v, -keyDir + n * 0.36)), 1e-4), 2.3);
    float edgeThin = smoothstep(0.12, 0.44, abs(p.z)) + smoothstep(-0.58, -0.84, p.x);
    float sssGain = (uLightMode == 3) ? 1.15 : ((uLightMode == 2) ? 0.38 : 0.18);
    vec3 sssTint = (uLightMode == 1) ? vec3(0.42) : vec3(0.95, 0.80, 0.62);
    float sssFibreMod = (0.58 + 0.56 * fibreVal) * (1.0 - 0.65 * bundleSeam);
    vec3 sssGlow = sssTint * (0.24 + 0.76 * sat(edgeThin)) * sssFibreMod * keyCol * backTrans * sssGain;

    vec3 hemi = (uLightMode == 1)
        ? mix(vec3(0.05), vec3(0.15), 0.5 + 0.5 * n.y)
        : mix(vec3(0.045, 0.050, 0.058), vec3(0.125, 0.138, 0.155), 0.5 + 0.5 * n.y);
    if (uLightMode == 3) hemi *= 0.46;

    float diffKey = isEndTips ? (orenNayar(nFib, v, keyDir, 0.80) * sh) : (ndlWrap * (0.30 + 0.70 * sh));
    vec3 diffuse = colDeepPearl * (
        keyCol * diffKey * 0.65 +
        fillCol * ndf * 0.42 +
        rimCol * ndr * 0.32 +
        hemi
    );

    // Subtle dielectric gypsum Fresnel glaze (n = 1.52 -> F0 = 0.043)
    float cosI = sat(dot(nFib, v));
    float F = 0.043 + 0.957 * pow(max(1.0 - cosI, 1e-5), 5.0);
    vec3 envRefl = studioSky(reflect(rd, nFib), p, isEndTips ? 0.48 : 0.22) * (0.40 + 0.60 * sh);

    vec3 col = ao * (diffuse + sssGlow) * (1.0 - 0.34 * F) + chatoyancy * (0.58 + 0.42 * ao) + F * envRefl * 0.48;
    return max(col, vec3(0.0));
}

// Dark neutral studio slate bench (y = 0)
vec3 shadeBench(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float grain = hash12(floor(p.xz * 260.0)) - 0.5;
    float slate = fbm3(vec3(p.xz * 2.2, 1.7));
    vec3 baseCol = (uLightMode == 1)
        ? vec3(0.16 + 0.03 * slate) * (1.0 + 0.015 * grain)
        : mix(vec3(0.098, 0.106, 0.118), vec3(0.145, 0.155, 0.168), slate) * (1.0 + 0.015 * grain);

    float contact = smoothstep(0.45, 1.15, length((p.xz - vec2(0.04, 0.02)) / vec2(1.12, 0.62)));
    float raySh = softShadow(p + vec3(0.0, 0.010, 0.0), keyDir, 3.4);
    float sh = min(0.20 + 0.80 * contact, 0.22 + 0.78 * raySh);

    float r2 = dot(p.xz - vec2(0.0, 0.04), p.xz - vec2(0.0, 0.04));
    float pool = 0.45 + 0.62 * exp(-0.18 * r2);

    vec3 n = vec3(0.0, 1.0, 0.0);
    float spec = ggxSpec(n, -rd, keyDir, 0.54) * sh * 0.10;
    vec3 env = studioSky(reflect(rd, n), p, 0.64) * 0.030 * sh;

    vec3 col = baseCol * (0.28 + 0.72 * sh) * pool * (uLightMode == 3 ? 0.58 : 1.0) + keyCol * spec + env;
    float fog = smoothstep(5.0, 15.0, length(p.xz));
    vec3 bg = (uLightMode == 1) ? vec3(0.085) : vec3(0.052, 0.058, 0.068);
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
    float camSway = 0.14 * sin(loopAngle(1.15));
    if (uCamMode == 1) {
        // ~2.5x macro framing BOTH the blazing perpendicular cat's-eye silk ribbon crossing
        // razor-straight parallel gypsum fibres AND the crisp stepped {010} cleavage terrace!
        eye   = vec3(0.18 + 0.08 * camSway, 1.06, 1.34);
        at    = vec3(-0.04, 0.36, 0.14);
        focal = 3.25;
    } else {
        // Hero 3/4 museum view showcasing the arched silky bar, high-contrast cat's-eye ribbon,
        // parallel cleavage steps, front fibrous splinter, and fractured red mudstone vein wall!
        eye   = vec3(0.42 + 0.24 * camSway, 1.54, 2.38 - 0.10 * camSway);
        at    = vec3(0.02, 0.26, 0.02);
        focal = 2.44;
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
            return (uLightMode == 1) ? vec3(0.085) : vec3(0.052, 0.058, 0.068);
        }
        return shadeBench(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    return shadeSatinSpar(p, n, rd, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.84 : ((uLightMode == 3) ? 0.92 : 0.92);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
