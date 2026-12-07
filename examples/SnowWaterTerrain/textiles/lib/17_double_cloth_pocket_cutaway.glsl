#version 300 es
// Double-cloth pocket cutaway — two simultaneously woven 3D plain-weave cloth
// layers (Prussian indigo/cream and inverted madder-burgundy/ochre) that
// physically interchange faces along an L-shaped stitched seam wall, enclosing
// a hollow pocket opened by a lifting diagonal cutaway flap and interior tie threads.
// uOpen (0..1): curls the cutaway upper cloth flap higher to expose the pocket cavity.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

const float PITCH = 0.080;
const float YARN_R = 0.0225;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.52;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = rot2(0.57) * p * 2.03 + vec2(9.7, -11.3);
        a *= 0.48;
    }
    return s;
}

float loopPhase() { return fract(uTime / 3.0); }

// Smooth pocket interior mask: 0 in the L-shaped border (x < -0.42 or z < -0.42),
// 1 inside the hollow pocket (x > -0.42 && z > -0.42).
// Across the seam transition (0 -> 1), the two cloth systems physically interchange!
float pocketMask(vec2 xz) {
    float mx = smoothstep(-0.56, -0.26, xz.x);
    float mz = smoothstep(-0.56, -0.26, xz.y);
    return mx * mz;
}

// Layer heights for Cloth System A (indigo/cream) and Cloth System B (burgundy/ochre).
// Outside pocket (m=0): B is on TOP, A is on BOTTOM.
// Inside pocket (m=1):  A rises cleanly above the hollow pocket (gently arched & lifting
//                       toward the diagonal cutaway lip), while B stays flat on the bench.
void clothHeights(vec2 xz, float ph, float openAmt, out float yA, out float yB) {
    float m = pocketMask(xz);
    float gentle = 0.008 * sin(xz.x * 2.2) * cos(xz.y * 2.1);

    // Subtle elastic breathing lift of the upper pocket roof & cutaway lip
    float breathe = 0.024 * sin(TAU * ph) + 0.12 * openAmt;
    // Distance inside the pocket away from the stitched L-seam
    float inX = smoothstep(-0.34, 0.45, xz.x);
    float inZ = smoothstep(-0.34, 0.45, xz.y);
    float pocketArch = inX * inZ;
    // Extra gentle upward curl near the sheared diagonal mouth
    float lipCurl = smoothstep(-0.10, 0.85, xz.x * 0.70 + xz.y * 0.72) * pocketArch;

    float yBorderTop = 0.108 + gentle;
    float yBorderBot = 0.044 + gentle * 0.5;

    float yPocketTop = 0.122 + (0.135 + breathe) * pocketArch + (0.095 + 0.65 * breathe) * lipCurl + gentle;
    float yPocketBot = 0.044 + 0.003 * sin(xz.x * 4.0) * cos(xz.y * 4.0);

    yA = mix(yBorderBot, yPocketTop, m);
    yB = mix(yBorderTop, yPocketBot, m);
}

// Diagonal architectural cutaway boundary for Cloth System A (upper pocket flap)
// Positive = inside cloth A, negative = sheared away to expose pocket cavity & Cloth B
float clothACutMask(vec2 xz) {
    float diagCut = 0.74 - (xz.x * 0.70 + xz.y * 0.74);
    float boxCut  = min(1.06 - abs(xz.x), 0.98 - abs(xz.y));
    return min(diagCut, boxCut);
}

float clothBBounds(vec2 xz) {
    return min(1.06 - abs(xz.x), 0.98 - abs(xz.y));
}

struct ClothHit {
    float d;
    int matId;     // 1=A warp (indigo), 2=A weft (cream), 3=B warp (burgundy), 4=B weft (ochre), 5=tie thread
    float arc;
    float angle;
    vec3 tangent;
    float idSeed;
    vec2 crossUV;  // local normalized cross-section coords for realistic sheared 3-ply yarn tips
};

// Evaluate one 3D plain-woven cloth layer (System A if isA=true, System B if isA=false)
ClothHit evalClothLayer(vec3 p, float layerY, float boundDist, bool isA, float slopeX, float slopeZ) {
    ClothHit best;
    best.d = 1e5;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(1.0, 0.0, 0.0);
    best.idSeed = 0.0;
    best.crossUV = vec2(0.0);

    // Slope-corrected normal distance so steeply curved pocket walls keep round yarns!
    float invSlope = inversesqrt(1.0 + slopeX * slopeX + slopeZ * slopeZ);
    float dy = (p.y - layerY) * invSlope;
    // Fast conservative bounding slab around this cloth sheet
    float cutPad = max(-boundDist - 0.075, 0.0);
    float slabLB = length(vec2(max(abs(dy) - 0.055, 0.0), cutPad));
    if (slabLB > 0.03) {
        best.d = slabLB + 0.014;
        return best;
    }

    // Offset weave phase between System A and System B so threads nest cleanly at the seam interchange
    vec2 shift = isA ? vec2(0.0, 0.0) : vec2(0.5 * PITCH, 0.5 * PITCH);
    vec2 q = p.xz + shift;

    // 1. Warp yarns running along Z (spaced along X)
    float fx = q.x / PITCH;
    float baseIx = floor(fx + 0.5);
    float xStep = (fx >= baseIx) ? 1.0 : -1.0;

    for (int k = 0; k < 2; k++) {
        float ix = baseIx + float(k) * xStep;
        float xCenter = ix * PITCH - shift.x;
        if (abs(xCenter) > 1.05) continue;
        float lx = p.x - xCenter;
        if (abs(lx) > PITCH * 0.72) continue;

        float seed = hash12(vec2(ix, isA ? 11.3 : 53.7));
        // Clean perpendicular sheared yarn end at the diagonal cutaway (or outer swatch edge)
        float zMax = 0.96;
        if (isA) {
            float zDiag = (0.74 - 0.70 * xCenter) / 0.74 + 0.012 + 0.026 * seed;
            zMax = min(zMax, zDiag);
        }
        float zMin = -0.96;
        float dCap = max(p.z - zMax, zMin - p.z);
        if (dCap > 0.045) {
            best.d = min(best.d, dCap);
            continue;
        }

        float parity = (mod(abs(ix), 2.0) < 0.5) ? 1.0 : -1.0;
        float zClamped = clamp(p.z, zMin, zMax);
        float crimpPhase = PI * ((zClamped + shift.y) / PITCH);
        float crimpY = 0.0185 * parity * cos(crimpPhase);
        float dCrimpDz = -0.0185 * parity * (PI / PITCH) * sin(crimpPhase);

        float ly = dy - crimpY;
        float rad = length(vec2(lx, ly));
        float phi = atan(ly, lx);
        float arcLen = zClamped + seed * 3.7;
        float plyLobe = abs(sin(0.5 * (arcLen * 66.0 + 3.0 * phi)));
        float tipTaper = smoothstep(-0.002, 0.016, -dCap);
        float rEff = YARN_R * (1.0 + 0.18 * tipTaper * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));

        // Rounded solid yarn cap (bevel r = 0.004)
        float dCyl = rad - (rEff - 0.004);
        float dEnd = dCap + 0.004;
        float dYarn = length(max(vec2(dCyl, dEnd), 0.0)) + min(max(dCyl, dEnd), 0.0) - 0.004;

        if (dYarn < best.d) {
            best.d = dYarn;
            best.matId = isA ? 1 : 3;
            best.arc = arcLen;
            best.angle = phi;
            best.tangent = safeNorm(vec3(0.0, slopeZ + dCrimpDz, 1.0));
            best.idSeed = seed;
            best.crossUV = vec2(lx, ly) / YARN_R;
        }
    }

    // 2. Weft yarns running along X (spaced along Z)
    float fz = q.y / PITCH;
    float baseIz = floor(fz + 0.5);
    float zStep = (fz >= baseIz) ? 1.0 : -1.0;

    for (int k = 0; k < 2; k++) {
        float iz = baseIz + float(k) * zStep;
        float zCenter = iz * PITCH - shift.y;
        if (abs(zCenter) > 0.96) continue;
        float lz = p.z - zCenter;
        if (abs(lz) > PITCH * 0.72) continue;

        float seed = hash12(vec2(iz, isA ? 29.1 : 71.9));
        float xMax = 1.04;
        if (isA) {
            float xDiag = (0.74 - 0.74 * zCenter) / 0.70 + 0.012 + 0.026 * seed;
            xMax = min(xMax, xDiag);
        }
        float xMin = -1.04;
        float dCap = max(p.x - xMax, xMin - p.x);
        if (dCap > 0.045) {
            best.d = min(best.d, dCap);
            continue;
        }

        float parity = (mod(abs(iz), 2.0) < 0.5) ? -1.0 : 1.0;
        float xClamped = clamp(p.x, xMin, xMax);
        float crimpPhase = PI * ((xClamped + shift.x) / PITCH);
        float crimpY = 0.0185 * parity * cos(crimpPhase);
        float dCrimpDx = -0.0185 * parity * (PI / PITCH) * sin(crimpPhase);

        float ly = dy - crimpY;
        float rad = length(vec2(lz, ly));
        float phi = atan(ly, lz);
        float arcLen = xClamped + seed * 4.3;
        float plyLobe = abs(sin(0.5 * (arcLen * 66.0 - 3.0 * phi)));
        float tipTaper = smoothstep(-0.002, 0.016, -dCap);
        float rEff = YARN_R * (1.0 + 0.18 * tipTaper * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));

        float dCyl = rad - (rEff - 0.004);
        float dEnd = dCap + 0.004;
        float dYarn = length(max(vec2(dCyl, dEnd), 0.0)) + min(max(dCyl, dEnd), 0.0) - 0.004;

        if (dYarn < best.d) {
            best.d = dYarn;
            best.matId = isA ? 2 : 4;
            best.arc = arcLen;
            best.angle = phi;
            best.tangent = safeNorm(vec3(1.0, slopeX + dCrimpDx, 0.0));
            best.idSeed = seed;
            best.crossUV = vec2(lz, ly) / YARN_R;
        }
    }

    return best;
}

// Structural binding-tie ("stitcher") yarns bridging the hollow pocket cavity
// between the lifted upper indigo cloth and the lower burgundy cloth
ClothHit evalTieThread(vec3 p, vec2 anchorXZ, float ph, float openAmt, float seed) {
    ClothHit h;
    h.d = 1e5;
    h.matId = 5;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(0.0, 1.0, 0.0);
    h.idSeed = seed;
    h.crossUV = vec2(0.0);

    vec2 dXZ = p.xz - anchorXZ;
    if (dot(dXZ, dXZ) > 0.06) {
        h.d = length(dXZ) - 0.14;
        return h;
    }

    float yTop, yBot;
    clothHeights(anchorXZ, ph, openAmt, yTop, yBot);
    // Two legs of a V-loop stitcher yarn emerging from upper cloth, hooking lower weft, rising back up
    vec3 pBot = vec3(anchorXZ.x, yBot + 0.015, anchorXZ.y);
    vec3 pTop1 = vec3(anchorXZ.x - 0.045, yTop - 0.01, anchorXZ.y - 0.032);
    vec3 pTop2 = vec3(anchorXZ.x + 0.045, yTop - 0.01, anchorXZ.y + 0.032);

    for (int leg = 0; leg < 2; leg++) {
        vec3 a = pBot;
        vec3 b = (leg == 0) ? pTop1 : pTop2;
        vec3 ba = b - a;
        float len = max(length(ba), 1e-5);
        float t = sat(dot(p - a, ba) / dot(ba, ba));
        // Slight inward tension bow
        vec3 bow = vec3(0.0, 0.0, (leg == 0 ? 1.0 : -1.0) * 0.014 * sin(PI * t));
        vec3 cp = a + ba * t + bow;
        vec3 rel = p - cp;
        float dist = length(rel);
        vec3 T = ba / len;
        vec3 side = safeNorm(cross(vec3(1.0, 0.0, 0.0), T));
        vec3 up = cross(T, side);
        float phi = atan(dot(rel, up), dot(rel, side));
        float arcLen = t * len + seed * 2.0;
        float r = 0.0155;
        float plyLobe = abs(sin(0.5 * (arcLen * 85.0 + 3.0 * phi)));
        float d = dist - r * (1.0 + 0.16 * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));
        if (d < h.d) {
            h.d = d;
            h.arc = arcLen;
            h.angle = phi;
            h.tangent = T;
        }
    }
    return h;
}

ClothHit mapHero(vec3 p) {
    ClothHit best;
    best.d = FAR;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(1.0, 0.0, 0.0);
    best.idSeed = 0.0;
    best.crossUV = vec2(0.0);

    // Conservative AABB bound around entire double-cloth swatch
    vec3 bMin = vec3(-1.18, 0.00, -1.10);
    vec3 bMax = vec3( 1.18, 0.72,  1.10);
    vec3 bd = max(bMin - p, max(p - bMax, vec3(0.0)));
    float boxLB = length(bd);
    if (boxLB > 0.08) {
        best.d = boxLB + 0.01;
        return best;
    }

    float ph = loopPhase();
    float openAmt = sat(uOpen);

    float yA, yB;
    clothHeights(p.xz, ph, openAmt, yA, yB);

    // Finite-difference local sheet slopes for accurate yarn tangents
    float yAx, yBx, yAz, yBz;
    clothHeights(p.xz + vec2(0.01, 0.0), ph, openAmt, yAx, yBx);
    clothHeights(p.xz + vec2(0.0, 0.01), ph, openAmt, yAz, yBz);
    float sAx = (yAx - yA) * 100.0, sAz = (yAz - yA) * 100.0;
    float sBx = (yBx - yB) * 100.0, sBz = (yBz - yB) * 100.0;

    // Cloth System A (indigo warp / cream weft) — has diagonal cutaway exposing pocket interior
    float cutA = clothACutMask(p.xz);
    ClothHit hA = evalClothLayer(p, yA, cutA, true, sAx, sAz);
    if (hA.d < best.d) best = hA;

    // Cloth System B (burgundy warp / ochre weft) — complete lower pocket floor & top border
    float bB = clothBBounds(p.xz);
    ClothHit hB = evalClothLayer(p, yB, bB, false, sBx, sBz);
    if (hB.d < best.d) best = hB;

    // Three interior binding-tie ("stitcher") warp loops visibly bridging the open pocket chamber
    ClothHit t1 = evalTieThread(p, vec2(0.16, 0.44), ph, openAmt, 0.31);
    if (t1.d < best.d) best = t1;

    ClothHit t2 = evalTieThread(p, vec2(0.44, 0.14), ph, openAmt, 0.77);
    if (t2.d < best.d) best = t2;

    ClothHit t3 = evalTieThread(p, vec2(0.06, 0.10), ph, openAmt, 0.53);
    if (t3.d < best.d) best = t3;

    best.d *= 0.72;
    return best;
}

float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0010;
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

float traceHero(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    float tPrev = t;
    const float hitEps = 0.0007;
    for (int i = 0; i < 128; i++) {
        if (t > tMax) break;
        vec3 p = ro + rd * t;
        float d = mapDist(p);
        if (d < hitEps) {
            if (d < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                return 0.5 * (a + b);
            }
            return t;
        }
        tPrev = t;
        t += max(d * 0.76, 0.0003);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.020;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 0.95 || t > 3.0) break;
        float h = mapDist(p);
        if (h < 0.0005) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.010, 0.12);
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.010 + 0.026 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 3.8 * occ);
}

void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir  = safeNorm(vec3(-0.48, 0.78, 0.56));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(0.75, 0.48, -0.35));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(0.20, 0.38, -0.90));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        keyDir  = safeNorm(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(1.95, 1.64, 1.24);
        fillDir = safeNorm(vec3(-0.62, 0.52, 0.45));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(-0.30, 0.30, -0.88));
        rimCol  = vec3(0.36, 0.42, 0.50);
    } else if (mode == 3) {
        keyDir  = safeNorm(vec3(-0.22, 0.42, -0.88));
        keyCol  = vec3(1.88, 1.58, 1.22);
        fillDir = safeNorm(vec3(0.58, 0.60, 0.55));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(0.35, 0.24, -0.90));
        rimCol  = vec3(0.82, 0.64, 0.44);
    } else {
        keyDir  = safeNorm(vec3(-0.46, 0.76, 0.56));
        keyCol  = vec3(1.30, 1.22, 1.12);
        fillDir = safeNorm(vec3(0.76, 0.46, 0.28));
        fillCol = vec3(0.28, 0.33, 0.40);
        rimDir  = safeNorm(vec3(0.18, 0.36, -0.91));
        rimCol  = vec3(0.46, 0.40, 0.34);
    }
}

// Honed architectural warm slate-stone tailor's cutting bench
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float stone = fbm2(p.xz * 2.6);
    float fine  = vnoise(p.xz * 26.0);
    // Very faint hairline tailor's cutting-mat rule lines
    vec2 g = abs(fract(p.xz * 2.0 + 0.5) - 0.5);
    float rule = (1.0 - smoothstep(0.004, 0.012, min(g.x, g.y))) * 0.09;

    vec3 base = mix(vec3(0.048, 0.046, 0.050), vec3(0.088, 0.084, 0.086), 0.65 * stone + 0.35 * fine);
    base += vec3(0.042, 0.040, 0.038) * rule;
    if (mode == 1) {
        base = vec3(mix(0.06, 0.105, 0.65 * stone + 0.35 * fine) + 0.035 * rule);
    }

    float sh = calcShadow(p + vec3(0.0, 0.006, 0.0), keyDir, 15.0);
    // Soft contact AO under the swatch footprint
    float under = exp(-sq(max(abs(p.x) - 1.06, 0.0) * 6.5) - sq(max(abs(p.z) - 0.98, 0.0) * 6.5));
    float benchAO = 1.0 - 0.48 * under;

    vec3 n = safeNorm(vec3((fine - 0.5) * 0.03, 1.0, (stone - 0.5) * 0.03));
    vec3 v = -rd;
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.14) : vec3(0.11, 0.115, 0.122);
    vec3 col = base * (amb * benchAO + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.52);

    vec3 hKey = safeNorm(keyDir + v);
    float spec = pow(max(dot(n, hKey), 0.0), 26.0) * 0.05 * sh;
    col += keyCol * spec;

    float distFade = smoothstep(2.4, 8.2, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.075) : vec3(0.045, 0.044, 0.048);
    return mix(col, horizon, distFade * 0.75);
}

vec3 shadeHero(vec3 p, vec3 n, vec3 rd, ClothHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.010, keyDir, 14.0);
    float ao = calcAO(p, n);

    float plyFreq = (hit.matId == 5) ? 85.0 : 62.0;
    float twistSign = (hit.matId == 2 || hit.matId == 4) ? -1.0 : 1.0;
    float plyLobe = abs(sin(0.5 * (hit.arc * plyFreq * twistSign + 3.0 * hit.angle)));
    float plyCleft = smoothstep(0.03, 0.55, plyLobe);

    // Multi-frequency spun wool/linen micro-fibrils
    float fibWarp = 1.6 * vnoise(vec2(hit.arc * 24.0, hit.angle * 5.0));
    float fib1 = 0.5 + 0.5 * cos(hit.arc * 175.0 * twistSign + hit.angle * 22.0 + fibWarp);
    float fib2 = 0.5 + 0.5 * cos(hit.arc * 340.0 * twistSign + hit.angle * 44.0 - fibWarp * 1.3);
    float staple = 0.62 * fib1 + 0.38 * fib2;
    float grain = vnoise(vec2(hit.arc * 105.0 + hit.idSeed * 17.0, hit.angle * 26.0));
    float dyeVar = 0.92 + 0.16 * hit.idSeed;

    // Distinct four-yarn double-cloth palette:
    // System A: Prussian indigo warp (1) + warm unbleached cream weft (2)
    // System B: Madder burgundy-terracotta warp (3) + golden weld-ochre weft (4)
    // Tie stitcher (5): warm spun ivory-gold binding thread
    vec3 albedo, sssTint;
    float sheenAmt = 0.36;
    if (hit.matId == 1) {
        albedo  = vec3(0.075, 0.145, 0.275) * dyeVar;
        sssTint = vec3(0.18, 0.34, 0.58);
    } else if (hit.matId == 2) {
        albedo  = vec3(0.74, 0.67, 0.54) * dyeVar;
        sssTint = vec3(0.92, 0.80, 0.58);
    } else if (hit.matId == 3) {
        albedo  = vec3(0.46, 0.11, 0.10) * dyeVar;
        sssTint = vec3(0.84, 0.26, 0.18);
    } else if (hit.matId == 4) {
        albedo  = vec3(0.72, 0.50, 0.19) * dyeVar;
        sssTint = vec3(0.95, 0.68, 0.26);
    } else {
        albedo  = vec3(0.84, 0.74, 0.48) * dyeVar;
        sssTint = vec3(0.96, 0.84, 0.52);
        sheenAmt = 0.48;
    }

    float grooveAO = mix(0.46, 1.07, plyCleft);
    float fibMod = 0.82 + 0.26 * staple + 0.14 * (grain - 0.5);

    // Authentic 3-ply bundled yarn cross-section on sheared cutaway ends!
    vec3 tDir = safeNorm(hit.tangent);
    float endFace = smoothstep(0.42, 0.84, abs(dot(n, tDir)));
    vec2 cu = rot2(hit.idSeed * TAU) * hit.crossUV;
    // Distance to 3 tightly packed sub-ply circles inside the sheared yarn bundle
    float dP0 = length(cu - vec2( 0.0,    0.42));
    float dP1 = length(cu - vec2(-0.37, -0.22));
    float dP2 = length(cu - vec2( 0.37, -0.22));
    float minPly = min(dP0, min(dP1, dP2));
    float plyBundle = 1.0 - smoothstep(0.32, 0.54, minPly);
    // Stippled microscopic cut wool fibre dots inside each of the 3 bundled plies
    float cutDots = vnoise(cu * 18.0 + hit.idSeed * 19.0) * 0.6 + vnoise(cu * 36.0 - hit.idSeed * 11.0) * 0.4;
    float endMod = mix(0.44, 1.12, plyBundle) * (0.76 + 0.44 * cutDots);

    // Crisp mechanical crease shading along the L-shaped layer-interchange seam wall
    float pm = pocketMask(p.xz);
    float seamCrease = 4.0 * pm * (1.0 - pm);
    float seamAO = 1.0 - 0.22 * seamCrease * (1.0 - sat(n.y));

    float totalMod = mix(grooveAO * fibMod, endMod, endFace) * seamAO;
    albedo *= totalMod;

    if (mode == 1) {
        float lv = (hit.matId == 1) ? 0.16 : ((hit.matId == 2) ? 0.68 : ((hit.matId == 3) ? 0.28 : ((hit.matId == 4) ? 0.50 : 0.76)));
        albedo = vec3(lv * dyeVar * totalMod);
        sssTint = vec3(0.55);
    }

    vec3 bDir = safeNorm(cross(n, tDir));
    float fibSlope = sin(hit.arc * 175.0 * twistSign + hit.angle * 22.0 + fibWarp);
    vec3 sidePerturb = bDir * (fibSlope * 0.22 + (grain - 0.5) * 0.12);
    vec3 endPerturb  = vec3((cutDots - 0.5) * 0.28, (plyBundle - 0.5) * 0.22, (cutDots - 0.5) * 0.28);
    vec3 nMicro = safeNorm(n + mix(sidePerturb, endPerturb, endFace));

    float wrapDiff = sat((dot(nMicro, keyDir) + 0.24) / 1.24);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    vec3 hKey = safeNorm(keyDir + v);
    float th = dot(tDir, hKey);
    float sinTH = sqrt(max(1.0 - th * th, 1e-5));
    float kkSpec = pow(sinTH, 18.0) * max(dot(nMicro, keyDir), 0.0) * sh * (0.35 + 0.65 * staple) * plyCleft;

    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.5);
    float fuzzBreakup = 0.72 + 0.50 * vnoise(vec2(hit.arc * 130.0, hit.angle * 18.0));

    // Deepen interior pocket cavity ambient slightly so the hollow chamber reads dramatically
    float ph = loopPhase();
    float openAmt = sat(uOpen);
    float yA, yB;
    clothHeights(p.xz, ph, openAmt, yA, yB);
    float inPocketShadow = (p.y < yA - 0.04) ? smoothstep(0.0, 0.22, clothACutMask(p.xz)) * pocketMask(p.xz) : 0.0;
    float cavityAO = mix(1.0, 0.30, inPocketShadow);

    vec3 amb = (mode == 1)
        ? vec3(0.12 + 0.07 * n.y)
        : mix(vec3(0.055, 0.048, 0.045), vec3(0.13, 0.138, 0.152), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.08 + 0.92 * sh)
                + fillCol * ndf * 0.58
                + rimCol * ndr * 0.38;

    vec3 col = albedo * (amb * cavityAO + direct) * ao;
    col += mix(albedo, vec3(1.0, 0.96, 0.90), 0.38) * keyCol * kkSpec * sheenAmt * ao;

    float fuzzStrength = (mode == 3) ? 0.92 : 0.32;
    vec3 fuzzCol = (mode == 1) ? vec3(0.55) : mix(albedo * 1.4, sssTint, 0.50);
    col += fuzzCol * fuzzRim * fuzzBreakup * (0.25 + 0.75 * sh) * fuzzStrength * keyCol * 0.50;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.35), 2.3) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * 0.44;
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

vec3 renderSample(vec2 subOff) {
    float ph = loopPhase();
    float sway = 0.03 * sin(TAU * ph);

    vec3 eye, at;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro close-up right at the pocket cutaway mouth, 3-ply sheared yarn ends,
        // interior stitcher tie threads, and L-shaped layer-interchange seam
        eye   = vec3(0.92 + sway * 0.35, 0.52, 0.98);
        at    = vec3(0.16, 0.17, 0.22);
        focal = 3.12;
    } else {
        // Hero 3/4 oblique view framing the entire double-cloth cutaway specimen tightly
        eye   = vec3(1.14 + sway, 0.90, 1.34);
        at    = vec3(0.00, 0.14, 0.08);
        focal = 2.66;
    }

    vec3 fwd   = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up    = cross(right, fwd);

    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + subOff) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    float t = traceHero(eye, rd, groundT);

    if (t < 0.0) {
        if (groundT < FAR) {
            return shadeBench(eye + rd * groundT, rd, uLightMode);
        }
        vec3 bg = (uLightMode == 1) ? vec3(0.075) : vec3(0.045, 0.044, 0.050);
        return bg * (0.85 + 0.30 * sat(rd.y + 0.2));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    ClothHit hit = mapHero(p);
    return shadeHero(p, n, rd, hit, uLightMode);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24,  0.18));
    vec3 c1 = renderSample(vec2( 0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);

    vec3 mapped = acesToneMap(lin * 1.06);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
