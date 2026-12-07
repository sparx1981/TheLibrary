#version 300 es
// Smocked honeycomb pleats — deeply gathered celadon-sage fine linen pleats
// pinched alternately in staggered brick pairs by gleaming antique-gold and
// coral-rose silk tie-stitches, forming elastic 3D honeycomb diamond cells that
// release into flowing free-hanging accordion folds at the front hem.
// uOpen (0..1): stretches the smocked honeycomb laterally to demonstrate elastic expansion.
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

const float BASE_PX = 0.165;
const float BASE_PZ = 0.340;
const float CLOTH_THICK = 0.019;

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
        p = rot2(0.56) * p * 2.03 + vec2(12.7, -9.1);
        a *= 0.48;
    }
    return s;
}

float loopPhase() { return fract(uTime / 3.0); }

// Smooth elastic lateral stretch factor (0..1+) demonstrating smocking elasticity
float stretchAmt(float ph, float openAmt) {
    return 0.12 * (0.5 + 0.5 * sin(TAU * ph)) + 0.24 * openAmt;
}

// Active smocking mask: 1.0 inside smocked honeycomb panel (z <= 0.38),
// smoothly releasing to 0.0 into free-hanging accordion pleats at the front hem (z > 0.38)
float smockRegion(float z) {
    return 1.0 - smoothstep(0.32, 0.72, z);
}

// Pinch displacement amplitude A(z) for X(s, z) = s * px + A(z) * cos(PI * s)
float pinchAmp(float z, float px, float str) {
    float m = smockRegion(z);
    // Sharpened cosine pinch wave: +1 at even rows (z = 2k*PZ), -1 at odd rows (z = (2k+1)*PZ)
    float c = cos(PI * z / BASE_PZ);
    float shaped = tanh(1.45 * c) / tanh(1.45);
    // As fabric stretches laterally, pinch contrast relaxes slightly while staying strictly < 1/PI
    float maxRatio = mix(0.272, 0.205, sat(str * 2.2));
    return maxRatio * px * m * shaped;
}

// Invert monotonic map X(s, z) = s * px + A * cos(PI * s) -> material pleat phase s
// Uses 5 safeguarded Newton iterations (strictly monotonic since |PI * A / px| < 0.90)
float invertPleatPhase(float x, float z, float px, float A) {
    float s = x / px;
    // Smart first guess accounting for pinch shift
    s -= (A * cos(PI * s)) / max(px - PI * A * sin(PI * s), 0.10 * px);
    for (int i = 0; i < 4; i++) {
        float f  = s * px + A * cos(PI * s) - x;
        float df = px - PI * A * sin(PI * s);
        s -= f / max(df, 0.08 * px);
    }
    return s;
}

// Evaluate sculpted 3D smocked honeycomb cloth surface height y(x, z) and return material phase s
float clothSurfaceY(vec2 xz, float ph, float openAmt, out float sOut, out float pinchTightOut) {
    float str = stretchAmt(ph, openAmt);
    float px  = BASE_PX * (1.0 + str);
    float A   = pinchAmp(xz.y, px, str);
    float s   = invertPleatPhase(xz.x, xz.y, px, A);
    sOut = s;

    float m = smockRegion(xz.y);
    // Local derivative dX/ds normalized by px: small (~0.12) inside pinched waists,
    // large (~1.88) inside wide open honeycomb diamond hollows!
    float dXds = 1.0 - (PI * A / px) * sin(PI * s);
    float inPinch  = smoothstep(0.95, 0.20, dXds) * m;
    float inHollow = smoothstep(0.95, 1.75, dXds) * m;
    pinchTightOut = inPinch;

    // Primary accordion pleat wave: crests at integer s, valleys at s + 0.5
    float cPleat = cos(TAU * s); // +1 at crest, -1 at valley
    // Sharpened rounded couture pleat crest & deep sculpted valley
    float pleatHeight = 0.5 + 0.5 * cPleat;
    pleatHeight = pow(max(pleatHeight, 1e-5), 0.78);

    // Pleat amplitude relaxes slightly under stretch and flares softly in free skirt hem
    float baseAmp = mix(0.118, 0.088, sat(str * 2.0));
    float freeFlare = 1.0 - 0.16 * (1.0 - m);

    // Inside pinched stitch waists, the valley lifts up into a crisp compressed V-tuck;
    // inside open honeycomb cells, the center dips deeply into a sculpted diamond cup!
    float valleyLift = 0.048 * inPinch * (1.0 - pleatHeight);
    float hollowDip  = -0.022 * inHollow * (1.0 - pleatHeight);

    // Subtle localized thread-cinch dimple right under the silk tie stitch!
    float rowWave = sq(cos(PI * xz.y / BASE_PZ));
    float cinchDimple = -0.011 * inPinch * pow(max(rowWave, 1e-5), 6.0) * smoothstep(0.2, 0.85, pleatHeight);

    // Radiating secondary couture gather creases emerging from each pinched vertex
    float gatherRipple = 0.0052 * m * sin(TAU * s * 3.0) * sin(TAU * xz.y / BASE_PZ) * (0.35 + 0.65 * inPinch);

    // Subtle organic overall cloth drape wave resting on the atelier bench
    float drape = 0.024 + 0.014 * cos(xz.x * 0.9) * cos(xz.y * 0.85)
                + 0.010 * (1.0 - m) * sin(xz.x * 4.5 + TAU * ph) * smoothstep(0.42, 1.05, xz.y);

    return drape + baseAmp * freeFlare * pleatHeight + valleyLift + hollowDip + cinchDimple + gatherRipple;
}

// Specimen outer rectangular cloth boundary (slightly undulating draped hem along front skirt!)
float clothBounds(vec2 xz, float ph, float openAmt) {
    float str = stretchAmt(ph, openAmt);
    float halfW = 1.18 * (1.0 + str * 0.85);
    float frontHem = 0.98 + 0.032 * sin(xz.x * 5.2) + 0.014 * sin(TAU * ph + xz.x * 3.0);
    float backEdge = -1.16;
    return max(abs(xz.x) - halfW, max(xz.y - frontHem, backEdge - xz.y));
}

struct SmockHit {
    float d;
    int matId;     // 1 = celadon linen cloth, 2 = antique-gold tie stitch, 3 = coral-rose accent tack
    float matS;    // intrinsic material phase s (across pleats)
    float matZ;    // intrinsic material z (along pleats)
    float arc;     // stitch arc length
    float angle;   // stitch circumferential angle
    vec3 tangent;  // stitch tangent
    float idSeed;
};

// True 3D multi-ply silk embroidery tie-stitches cinching each pinched pleat pair!
SmockHit evalTieStitches(vec3 p, float ph, float openAmt) {
    SmockHit h;
    h.d = 1e5;
    h.matId = 2;
    h.matS = 0.0;
    h.matZ = 0.0;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(1.0, 0.0, 0.0);
    h.idSeed = 0.0;

    // Tie stitches exist only inside the smocked rows (z in [-1.15, 0.44])
    if (p.z > 0.48 || p.z < -1.18) {
        h.d = max(p.z - 0.44, -1.14 - p.z);
        return h;
    }

    float str = stretchAmt(ph, openAmt);
    float px  = BASE_PX * (1.0 + str);

    // Nearest smocking row m (z_m = m * BASE_PZ)
    float fm = p.z / BASE_PZ;
    float rowM = clamp(floor(fm + 0.5), -3.0, 1.0);
    float rowZ = rowM * BASE_PZ;
    float lz = p.z - rowZ;
    if (abs(lz) > 0.09) {
        h.d = abs(lz) - 0.04;
        return h;
    }

    // Staggered brick-pattern pair centers:
    // Even rowM: pinches (2n, 2n+1) -> center at (2n + 0.5) * px
    // Odd rowM:  pinches (2n+1, 2n+2) -> center at (2n + 1.5) * px
    float parity = mod(abs(rowM), 2.0); // 0 or 1
    float pairOffset = (parity < 0.5) ? 0.5 : 1.5;
    float pairPitch = 2.0 * px;
    float fn = (p.x / px - pairOffset) * 0.5;
    float pairN = floor(fn + 0.5);
    float centerX = (2.0 * pairN + pairOffset) * px;

    // Keep stitches cleanly inside cloth width
    float halfW = 1.14 * (1.0 + str * 0.85);
    if (abs(centerX) > halfW - 0.06) return h;

    float lx = p.x - centerX;
    if (abs(lx) > 0.14) {
        h.d = abs(lx) - 0.09;
        return h;
    }

    // Compute exact pinched crest X & Y on left and right of this tie knot
    float A = pinchAmp(rowZ, px, str);
    float halfSpan = px * 0.5 - abs(A); // exact half-distance between the two pinched crests!
    float sDummy, pDummy;
    float yCrest = clothSurfaceY(vec2(centerX + halfSpan, rowZ), ph, openAmt, sDummy, pDummy);
    float seed = hash12(vec2(pairN + 13.0, rowM + 7.0));

    // Hand-sewn honeycomb smocking tack: two crisp twisted antique-gold horizontal cinch wraps
    // diving INTO the folded linen crests + a tight garnet-silk central locking whip-loop
    // cinching around both gold wraps right at the pinched waist!
    for (int bar = 0; bar < 3; bar++) {
        if (bar < 2) {
            float zOff = (bar == 0) ? -0.0085 : 0.0085;
            float span = halfSpan * 1.38;
            float u = clamp(lx, -span, span);
            float uNorm = u / max(span, 1e-4);

            // Arch snugly over the pinched waist and dive deeply INTO the linen cloth at the ends
            float archY = yCrest + 0.0112 * (1.0 - 1.65 * uNorm * uNorm);
            float zBar = rowZ + zOff * (1.0 - 0.30 * uNorm * uNorm);
            vec3 P = vec3(centerX + u, archY, zBar);
            vec3 rel = p - P;
            float dist = length(rel);

            float rBase = 0.0062;
            vec3 T = safeNorm(vec3(1.0, -0.036 * uNorm / max(span, 0.02), 0.0));
            vec3 side = safeNorm(cross(vec3(0.0, 1.0, 0.0), T));
            vec3 up = cross(T, side);
            float phi = atan(dot(rel, up), dot(rel, side));
            float arcLen = u + seed * 3.0 + float(bar) * 1.7;

            float plyLobe = abs(sin(0.5 * (arcLen * 175.0 + 3.0 * phi)));
            float rEff = rBase * (1.0 + 0.19 * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));
            float dBar = dist - rEff;

            if (dBar < h.d) {
                h.d = dBar;
                h.matId = 2;
                h.arc = arcLen;
                h.angle = phi;
                h.tangent = T;
                h.idSeed = seed;
            }
        } else {
            // Central garnet-silk vertical locking cinch loop wrapping cleanly around both gold wraps!
            float vz = clamp(lz, -0.0155, 0.0155);
            float vNorm = vz / 0.0155;
            float archY = yCrest + 0.0158 * (1.0 - 0.85 * vNorm * vNorm);
            vec3 P = vec3(centerX + vz * 0.18, archY, rowZ + vz);
            vec3 rel = p - P;
            float dist = length(rel);

            float rBase = 0.0052;
            vec3 T = safeNorm(vec3(0.18, -0.026 * vNorm / 0.0155, 1.0));
            vec3 side = safeNorm(cross(vec3(1.0, 0.0, 0.0), T));
            vec3 up = cross(T, side);
            float phi = atan(dot(rel, up), dot(rel, side));
            float arcLen = vz + seed * 4.1;

            float plyLobe = abs(sin(0.5 * (arcLen * 190.0 + 3.0 * phi)));
            float rEff = rBase * (1.0 + 0.18 * (pow(max(plyLobe, 1e-4), 0.62) - 0.66));
            float dLock = dist - rEff;

            if (dLock < h.d) {
                h.d = dLock;
                h.matId = 3;
                h.arc = arcLen;
                h.angle = phi;
                h.tangent = T;
                h.idSeed = seed;
            }
        }
    }

    return h;
}

SmockHit mapHero(vec3 p) {
    SmockHit best;
    best.d = FAR;
    best.matId = 0;
    best.matS = 0.0;
    best.matZ = 0.0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(1.0, 0.0, 0.0);
    best.idSeed = 0.0;

    // Conservative AABB around draped smocked panel
    vec3 bMin = vec3(-1.72, 0.00, -1.24);
    vec3 bMax = vec3( 1.72, 0.30,  1.12);
    vec3 bd = max(bMin - p, max(p - bMax, vec3(0.0)));
    float boxLB = length(bd);
    if (boxLB > 0.06) {
        best.d = boxLB + 0.01;
        return best;
    }

    float ph = loopPhase();
    float openAmt = sat(uOpen);

    // 1. Sculpted 3D pleated linen cloth thin-shell SDF (slope-corrected!)
    float sCenter, pinchC;
    float y0 = clothSurfaceY(p.xz, ph, openAmt, sCenter, pinchC);
    float sDummy, pDummy;
    const float eps = 0.005;
    float yx = clothSurfaceY(p.xz + vec2(eps, 0.0), ph, openAmt, sDummy, pDummy);
    float yz = clothSurfaceY(p.xz + vec2(0.0, eps), ph, openAmt, sDummy, pDummy);
    float gx = (yx - y0) / eps;
    float gz = (yz - y0) / eps;
    float invGrad = inversesqrt(1.0 + gx * gx + gz * gz);

    // Thin crisp couture cloth edge at the visible front hem (z > 0.65), slightly reinforced on the
    // hidden underside inside deep pinched valleys so steep grazing rays never punch a 1px pinhole!
    float underThick = mix(0.055, CLOTH_THICK * 0.5, smoothstep(0.55, 0.92, p.z));
    float dTop = (p.y - y0) * invGrad - CLOTH_THICK * 0.5;
    float dBot = (y0 - p.y) * invGrad - underThick;
    float dShell = max(dTop, dBot);
    float dBound = clothBounds(p.xz, ph, openAmt);
    float dCloth = max(dShell, dBound);

    if (dCloth < best.d) {
        best.d = dCloth;
        best.matId = 1;
        best.matS = sCenter;
        best.matZ = p.z;
        best.idSeed = pinchC;
    }

    // 2. Gleaming 3D silk smocking tie-stitches at every pinched diamond vertex
    SmockHit hStitch = evalTieStitches(p, ph, openAmt);
    if (hStitch.d < best.d) {
        best = hStitch;
    }

    best.d *= 0.58;
    return best;
}

float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.00085;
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
    const float hitEps = 0.0006;
    for (int i = 0; i < 170; i++) {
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
        t += max(d * 0.72, 0.00022);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.016;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 0.55 || t > 2.8) break;
        float h = mapDist(p);
        if (h < 0.0004) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.008, 0.10);
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.008 + 0.024 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 4.0 * occ);
}

void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir  = safeNorm(vec3(-0.62, 0.68, 0.50));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(0.75, 0.45, 0.30));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(0.18, 0.35, -0.92));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        keyDir  = safeNorm(vec3(-0.94, 0.22, 0.26));
        keyCol  = vec3(1.98, 1.66, 1.24);
        fillDir = safeNorm(vec3(0.68, 0.52, 0.42));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(0.30, 0.32, -0.88));
        rimCol  = vec3(0.38, 0.44, 0.54);
    } else if (mode == 3) {
        keyDir  = safeNorm(vec3(0.18, 0.38, -0.91));
        keyCol  = vec3(1.90, 1.58, 1.22);
        fillDir = safeNorm(vec3(-0.55, 0.58, 0.55));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(-0.28, 0.24, -0.92));
        rimCol  = vec3(0.85, 0.68, 0.46);
    } else {
        keyDir  = safeNorm(vec3(-0.60, 0.68, 0.48));
        keyCol  = vec3(1.32, 1.24, 1.12);
        fillDir = safeNorm(vec3(0.76, 0.46, 0.30));
        fillCol = vec3(0.26, 0.32, 0.40);
        rimDir  = safeNorm(vec3(0.22, 0.34, -0.91));
        rimCol  = vec3(0.46, 0.40, 0.34);
    }
}

// Dark warm taupe-slate couture atelier worktable
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float tex1 = fbm2(p.xz * 2.8);
    float tex2 = vnoise(p.xz * 32.0);
    vec3 base = mix(vec3(0.058, 0.054, 0.056), vec3(0.096, 0.090, 0.094), 0.65 * tex1 + 0.35 * tex2);
    if (mode == 1) {
        base = vec3(mix(0.07, 0.12, 0.65 * tex1 + 0.35 * tex2));
    }

    float sh = calcShadow(p + vec3(0.0, 0.005, 0.0), keyDir, 15.0);
    float under = exp(-sq(max(abs(p.x) - 1.28, 0.0) * 5.0) - sq(max(abs(p.z + 0.08) - 1.08, 0.0) * 5.0));
    float benchAO = 1.0 - 0.46 * under;

    vec3 n = safeNorm(vec3((tex2 - 0.5) * 0.03, 1.0, (tex1 - 0.5) * 0.03));
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.14) : vec3(0.11, 0.112, 0.120);
    vec3 col = base * (amb * benchAO + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.52);

    float distFade = smoothstep(2.4, 8.2, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.095) : vec3(0.058, 0.056, 0.062);
    return mix(col, horizon, distFade * 0.72);
}

vec3 shadeHero(vec3 p, vec3 n, vec3 rd, SmockHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.008, keyDir, 14.0);
    float ao = calcAO(p, n);

    // 1. Gleaming 3-ply silk embroidery tie-stitches (2 = burnished antique gold, 3 = deep garnet silk)
    if (hit.matId == 2 || hit.matId == 3) {
        float plyLobe = abs(sin(0.5 * (hit.arc * 168.0 + 3.0 * hit.angle)));
        float plyCleft = smoothstep(0.03, 0.55, plyLobe);
        float silkFib = 0.5 + 0.5 * cos(hit.arc * 320.0 + hit.angle * 22.0);
        float dyeVar = 0.94 + 0.12 * hit.idSeed;

        vec3 albedo = (hit.matId == 2)
            ? vec3(0.58, 0.36, 0.075) * dyeVar
            : vec3(0.46, 0.075, 0.080) * dyeVar;
        vec3 sssTint = (hit.matId == 2) ? vec3(0.95, 0.68, 0.20) : vec3(0.88, 0.22, 0.18);

        float grooveAO = mix(0.40, 1.08, plyCleft);
        albedo *= grooveAO * (0.86 + 0.26 * silkFib);
        if (mode == 1) {
            albedo = vec3((hit.matId == 2 ? 0.62 : 0.24) * grooveAO * (0.86 + 0.26 * silkFib));
            sssTint = vec3(0.55);
        }

        vec3 tDir = safeNorm(hit.tangent);
        vec3 bDir = safeNorm(cross(n, tDir));
        vec3 nMicro = safeNorm(n + bDir * ((silkFib - 0.5) * 0.18));

        float wrapDiff = sat((dot(nMicro, keyDir) + 0.22) / 1.22);
        float ndf = max(dot(nMicro, fillDir), 0.0);
        float ndr = max(dot(nMicro, rimDir), 0.0);

        // Lustrous silk Kajiya-Kay anisotropic sheen!
        vec3 hKey = safeNorm(keyDir + v);
        float th = dot(tDir, hKey);
        float sinTH = sqrt(max(1.0 - th * th, 1e-5));
        float silkSpec = pow(sinTH, 26.0) * max(dot(nMicro, keyDir), 0.0) * sh * plyCleft;

        vec3 amb = (mode == 1) ? vec3(0.14) : vec3(0.08, 0.075, 0.072);
        vec3 col = albedo * (amb + keyCol * wrapDiff * (0.12 + 0.88 * sh) + fillCol * ndf * 0.60 + rimCol * ndr * 0.42) * ao;
        col += mix(albedo, vec3(1.0, 0.96, 0.86), 0.55) * keyCol * silkSpec * 0.85 * ao;
        if (mode == 3) {
            float rim = pow(max(1.0 - sat(dot(n, v)), 1e-5), 2.4);
            col += sssTint * rim * keyCol * 0.45;
        }
        return col;
    }

    // 2. Fine woven celadon-sage linen batiste mapped in INTRINSIC MATERIAL SPACE (matS, matZ)!
    // Because we evaluate the micro-weave in (matS, matZ), the linen threads physically
    // compress, curve, and bend WITH the pinched honeycomb pleats!
    vec2 uvCloth = vec2(hit.matS * 15.5, hit.matZ * 78.0);
    // Subtle natural flax slub variation along individual threads
    float slubX = vnoise(vec2(floor(uvCloth.x) * 0.37, uvCloth.y * 0.08));
    float slubY = vnoise(vec2(uvCloth.x * 0.08, floor(uvCloth.y) * 0.37));

    vec2 cell = floor(uvCloth);
    vec2 f    = fract(uvCloth) - 0.5;
    float parity = (mod(cell.x + cell.y, 2.0) < 0.5) ? 1.0 : -1.0;

    // Plain-weave over/under linen thread micro-height
    float warpH = cos(PI * f.x) * (0.65 + 0.35 * parity * cos(PI * f.y));
    float weftH = cos(PI * f.y) * (0.65 - 0.35 * parity * cos(PI * f.x));
    float isWarp = smoothstep(-0.08, 0.08, warpH - weftH);
    float threadArch = max(warpH, weftH);
    float microSlub = mix(slubY, slubX, isWarp);

    // Subtle warp/weft two-tone shot-linen richness (eucalyptus-celadon warp + slightly warmer mist-sage weft)
    vec3 warpCol = vec3(0.25, 0.43, 0.44) * (0.92 + 0.16 * slubX);
    vec3 weftCol = vec3(0.36, 0.52, 0.49) * (0.92 + 0.16 * slubY);
    vec3 albedo  = mix(weftCol, warpCol, isWarp);
    // Crisp weave micro-crevice darkening & slub texture
    float weaveMod = 0.78 + 0.28 * sat(threadArch) + 0.10 * (microSlub - 0.5);
    albedo *= weaveMod;

    // Subtle shadowed deepening + radiating stitch-tension gather creases right around each pinched vertex
    float rowNear = exp(-sq(sin(PI * p.z / BASE_PZ)) * 22.0) * smockRegion(p.z);
    float pinchAO = 1.0 - 0.16 * hit.idSeed * (1.0 - sat(n.y)) - 0.14 * hit.idSeed * rowNear;
    albedo *= pinchAO;

    vec3 sssTint = vec3(0.56, 0.78, 0.72);
    if (mode == 1) {
        albedo = vec3(mix(0.46, 0.54, isWarp) * weaveMod * pinchAO);
        sssTint = vec3(0.58);
    }

    // Perturb surface normal crisply with woven warp/weft yarn curvature + radiating needle-cinch puckers!
    vec3 tX = safeNorm(cross(vec3(0.0, 0.0, 1.0), n));
    vec3 tZ = safeNorm(cross(n, tX));
    float slopeU = -sin(PI * f.x) * isWarp * 0.28;
    float slopeV = -sin(PI * f.y) * (1.0 - isWarp) * 0.28;
    float pucker = sin(TAU * hit.matS * 5.0) * sin(TAU * p.z / BASE_PZ) * hit.idSeed * rowNear * 0.14;
    vec3 nMicro = safeNorm(n + tX * (slopeU + pucker) + tZ * slopeV);

    float wrapDiff = sat((dot(nMicro, keyDir) + 0.22) / 1.22);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    // Subtle woven linen sheen (soft Charlie/velvet sheen along grazing pleat crests!)
    float cosV = sat(dot(n, v));
    float sheenRim = pow(max(1.0 - cosV, 1e-5), 2.8);
    vec3 hKey = safeNorm(keyDir + v);
    float spec = pow(max(dot(nMicro, hKey), 0.0), 16.0) * 0.14 * sh;

    vec3 amb = (mode == 1)
        ? vec3(0.11 + 0.08 * n.y)
        : mix(vec3(0.052, 0.056, 0.062), vec3(0.135, 0.150, 0.158), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.08 + 0.92 * sh)
                + fillCol * ndf * 0.58
                + rimCol * ndr * 0.42;

    vec3 col = albedo * (amb + direct) * ao;
    col += mix(albedo, vec3(0.95, 0.98, 0.96), 0.42) * keyCol * spec * ao;

    // Soft grazing linen sheen + warm subsurface translucency through thin folded pleats in Backlit mode!
    float rimStr = (mode == 3) ? 0.88 : 0.26;
    vec3 rimColMix = (mode == 1) ? vec3(0.55) : mix(albedo * 1.4, sssTint, 0.55);
    col += rimColMix * sheenRim * (0.25 + 0.75 * sh) * rimStr * keyCol * 0.48;

    if (mode == 3) {
        // Thin folded linen batiste glows softly warm-celadon along grazing backlit crests
        // while deep honeycomb valleys stay rich and shadowed!
        float backLight = pow(sat(dot(v, -keyDir) + 0.35), 2.4);
        float thinCrest = pow(sat(n.y), 1.6) * (0.35 + 0.65 * sheenRim);
        col += sssTint * backLight * thinCrest * keyCol * 0.28 * ao;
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
        // ~2.5x Macro close-up directly on a central honeycomb diamond cell and its four
        // pinched gold-and-garnet silk tie-stitches, revealing intrinsic curved linen weave
        eye   = vec3(0.30 + sway * 0.35, 0.68, 0.58);
        at    = vec3(0.00, 0.09, -0.09);
        focal = 3.15;
    } else {
        // Hero 3/4 oblique couture framing filling the frame with sculpted 3D honeycomb
        // pockets releasing cleanly into flowing accordion pleats along the front hem
        eye   = vec3(0.58 + sway, 1.30, 1.60);
        at    = vec3(0.00, 0.07, 0.07);
        focal = 2.48;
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
        vec3 bg = (uLightMode == 1) ? vec3(0.095) : vec3(0.058, 0.056, 0.064);
        return bg * (0.85 + 0.30 * sat(rd.y + 0.2));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    SmockHit hit = mapHero(p);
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
