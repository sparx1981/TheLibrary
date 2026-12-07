#version 300 es
// Leno weave (gauze weave) — paired ground and copper-terracotta douping warps
// twisting around each other between spaced indigo weft picks to lock an open,
// slip-resistant architectural mesh suspended above a dark walnut studio bench.
// uOpen (0..1): opens twist throat clearance and elevates the tensioned gauze.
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

const float PITCH_X = 0.42;
const float PITCH_Z = 0.44;
const float R_GROUND = 0.033;
const float R_DOUPE  = 0.032;
const float R_WEFT   = 0.043;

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
        p = rot2(0.55) * p * 2.02 + vec2(13.1, -9.4);
        a *= 0.48;
    }
    return s;
}

// Smooth seamless 3.0s loop parameters
float loopPhase() { return fract(uTime / 3.0); }

// Gently arched tensioned gauze datum height above the studio worktable (y=0)
float gauzeArchY(vec2 xz, float ph, float openAmt) {
    float breathe = 0.022 * sin(TAU * ph);
    float ripple  = 0.014 * sin(TAU * ph - xz.y * 2.4 + xz.x * 0.7);
    float dome    = 0.055 * cos(clamp(xz.x * 0.68, -1.4, 1.4)) * cos(clamp(xz.y * 0.62, -1.4, 1.4));
    return 0.34 + 0.08 * openAmt + dome + breathe + ripple;
}

// Parametric curve for ground warp (isDoupe=false) or crossing douping warp (isDoupe=true)
// inside a local warp-pair column (lx = x - ix*PITCH_X, z = world z)
vec2 warpPosXZ(float z, float pairSign, bool isDoupe, float ph, float openAmt) {
    float u = z / PITCH_Z;
    float s = sin(PI * u);
    float c = cos(PI * u);
    float c2 = cos(TAU * u);
    // Smoothly converge warp pair neatly into the lease rod collars at z = +-1.26
    float endTaper = 1.0 - smoothstep(1.00, 1.26, abs(z));
    float pulse = 1.0 + 0.07 * sin(TAU * ph - z * 1.8) + 0.22 * openAmt;
    float ax = 0.068 * pulse * (0.28 + 0.72 * endTaper);
    // Snug figure-8 throat at inter-pick twist (u = k + 0.5)
    float crossTight = mix(1.0, 0.52 + 0.14 * openAmt, s * s);
    float ay = (0.068 + 0.011 * openAmt) * crossTight * endTaper;
    // Slight dip toward rod centerline at extreme ends so warps seat cleanly into the bar
    float rodSeat = -0.010 * (1.0 - endTaper);

    if (isDoupe) {
        float lx = -pairSign * ax * c;
        float ly =  ay * c2 + rodSeat;
        return vec2(lx, ly);
    } else {
        float lx =  pairSign * (0.58 * ax) * c;
        float ly = -0.92 * ay * c2 + rodSeat;
        return vec2(lx, ly);
    }
}

vec2 warpDerivXZ(float z, float pairSign, bool isDoupe, float ph, float openAmt) {
    const float h = 0.002;
    return (warpPosXZ(z + h, pairSign, isDoupe, ph, openAmt)
          - warpPosXZ(z - h, pairSign, isDoupe, ph, openAmt)) / (2.0 * h);
}

// Closest distance to a 3D parametric warp yarn with 3-ply helical cable grooves
struct YarnHit {
    float d;
    int matId;     // 1 = ground warp, 2 = douping warp, 3 = weft pick, 4 = brass rod
    float arc;     // arc length along yarn
    float angle;   // circumferential angle around yarn axis
    vec3 tangent;  // world tangent along yarn
    float idSeed;  // per-yarn random seed
};

YarnHit evalWarpStrand(vec3 q, float colX, float pairSign, bool isDoupe, float ph, float openAmt, float colId) {
    YarnHit h;
    h.d = 1e5;
    h.matId = isDoupe ? 2 : 1;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(0.0, 0.0, 1.0);
    h.idSeed = hash12(vec2(colId, isDoupe ? 17.3 : 3.7));

    float lx = q.x - colX;
    // Fast lateral AABB bound before Newton projection
    if (abs(lx) > 0.16 && abs(q.y) > 0.16) {
        h.d = length(vec2(max(abs(lx) - 0.10, 0.0), max(abs(q.y) - 0.10, 0.0)));
        return h;
    }

    // Clamp to swatch Z span meeting the front and back brass lease rods cleanly
    float zc = clamp(q.z, -1.23, 1.23);
    for (int it = 0; it < 2; it++) {
        vec2 cxy = warpPosXZ(zc, pairSign, isDoupe, ph, openAmt);
        vec2 dxy = warpDerivXZ(zc, pairSign, isDoupe, ph, openAmt);
        vec3 P = vec3(cxy.x, cxy.y, zc);
        vec3 T = vec3(dxy.x, dxy.y, 1.0);
        vec3 diff = P - vec3(lx, q.y, q.z);
        float stepZ = dot(diff, T) / max(dot(T, T), 1e-5);
        zc = clamp(zc - stepZ, -1.23, 1.23);
    }

    vec2 cxy = warpPosXZ(zc, pairSign, isDoupe, ph, openAmt);
    vec2 dxy = warpDerivXZ(zc, pairSign, isDoupe, ph, openAmt);
    vec3 P = vec3(cxy.x, cxy.y, zc);
    vec3 T = safeNorm(vec3(dxy.x, dxy.y, 1.0));
    vec3 rel = vec3(lx, q.y, q.z) - P;
    float dist = length(rel);

    float baseR = isDoupe ? R_DOUPE : R_GROUND;
    // Slight organic slub variation along yarn
    float slub = 1.0 + 0.055 * sin(zc * 11.5 + h.idSeed * TAU) + 0.03 * cos(zc * 27.0 + h.idSeed * 13.0);
    float r = baseR * slub;

    // Local frame for 3-ply helical twist grooves
    vec3 refUp = abs(T.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 side = safeNorm(cross(refUp, T));
    vec3 up   = cross(T, side);
    float phi = atan(dot(rel, up), dot(rel, side));

    // Arc length approximation along curved warp
    float arcLen = zc * 1.15 + h.idSeed * 3.1;
    // Ground warp is Z-plied, douping warp is S-plied for physical realism
    float twistSign = isDoupe ? -1.0 : 1.0;
    float plyPhase = arcLen * 54.0 * twistSign + 3.0 * phi;
    // Sharp V-cleft between three rounded plies (abs-sine profile)
    float plyLobe = abs(sin(0.5 * plyPhase));
    float plyProfile = 0.22 * r * (pow(max(plyLobe, 1e-4), 0.62) - 0.68);
    // Fine diagonal spun micro-fibrils carved into each ply
    float fibrilPhase = arcLen * 150.0 * twistSign + 21.0 * phi;
    float microRib = 0.036 * r * cos(fibrilPhase);

    h.d = dist - (r + plyProfile + microRib);
    h.arc = arcLen;
    h.angle = phi;
    h.tangent = T;
    return h;
}

// Weft pick running along X at z = rowZ
YarnHit evalWeftPick(vec3 q, float rowZ, float ph, float openAmt, float rowId) {
    YarnHit h;
    h.d = 1e5;
    h.matId = 3;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(1.0, 0.0, 0.0);
    h.idSeed = hash12(vec2(rowId, 41.7));

    float lz = q.z - rowZ;
    if (abs(lz) > 0.14 && abs(q.y) > 0.14) {
        h.d = length(vec2(max(abs(lz) - 0.08, 0.0), max(abs(q.y) - 0.08, 0.0)));
        return h;
    }

    float xc = clamp(q.x, -1.42, 1.42);
    // Subtle organic reed-beat undulation and gentle vertical crimp at each warp pair
    float colPhase = xc / PITCH_X;
    float crimp = 0.008 * cos(TAU * colPhase) + 0.004 * sin(TAU * ph + rowId * 1.3);
    float zWave = 0.006 * sin(xc * 5.2 + rowId * 2.1 + 0.4 * sin(TAU * ph));
    vec3 P = vec3(xc, crimp, rowZ + zWave);
    vec3 rel = q - P;
    float dist = length(rel);

    // Subtle slubbed flax-indigo weft radius, slightly pinched where warp pairs clamp it
    float nearWarp = exp(-sq(fract(colPhase + 0.5) - 0.5) * 18.0);
    float slub = 1.0 + 0.065 * sin(xc * 9.3 + h.idSeed * TAU) - 0.06 * nearWarp * (1.0 - 0.4 * openAmt);
    float r = R_WEFT * slub;

    float phi = atan(rel.y, rel.z);
    float arcLen = xc + h.idSeed * 4.7;
    float plyPhase = arcLen * 42.0 + 3.0 * phi;
    float plyLobe = abs(sin(0.5 * plyPhase));
    float plyProfile = 0.21 * r * (pow(max(plyLobe, 1e-4), 0.62) - 0.68);
    float microRib = 0.034 * r * cos(arcLen * 125.0 + 20.0 * phi);

    h.d = dist - (r + plyProfile + microRib);
    h.arc = arcLen;
    h.angle = phi;
    h.tangent = safeNorm(vec3(1.0, -0.008 * TAU / PITCH_X * sin(TAU * colPhase), 0.006 * 5.2 * cos(xc * 5.2 + rowId * 2.1)));
    return h;
}

// Turned antique brass loom lease rods framing the back and front edges of the gauze
float evalLeaseRods(vec3 q) {
    float rodZ = 1.28;
    float dz = abs(abs(q.z) - rodZ);
    float dy = q.y + 0.01;
    float radial = length(vec2(dz, dy));
    // Turned brass decorative bead collars + recessed lathe grooves near the ends
    float endRing = 0.014 * exp(-sq((abs(q.x) - 1.50) / 0.032))
                  - 0.005 * exp(-sq((abs(q.x) - 1.44) / 0.015))
                  - 0.005 * exp(-sq((abs(q.x) - 1.56) / 0.015));
    float endTaper = -0.010 * smoothstep(1.58, 1.70, abs(q.x));
    float dCyl = radial - (0.046 + endRing + endTaper);
    float dCap = abs(q.x) - 1.70;
    return max(dCyl, dCap);
}

// Warp-tie lashing loops wrapping each ground & douping warp cleanly OVER and AROUND the brass lease rods
YarnHit evalRodLashings(vec3 q, float colX, float pairSign, float colId) {
    YarnHit h;
    h.d = 1e5;
    h.matId = 1;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(0.0, 1.0, 0.0);
    h.idSeed = 0.5;

    float rodZ = 1.28;
    float dz = abs(q.z) - rodZ;
    float dy = q.y + 0.01;
    if (abs(dz) > 0.12 || abs(dy) > 0.12) {
        h.d = length(vec2(max(abs(dz) - 0.08, 0.0), max(abs(dy) - 0.08, 0.0)));
        return h;
    }

    float lx = q.x - colX;
    float ringR = 0.062; // seats snugly around the 0.046 brass lease rod!
    float radYZ = length(vec2(dz, dy));
    float ringAng = atan(dy, dz);

    for (int s = 0; s < 2; s++) {
        bool isDoupe = (s == 1);
        float xOff = (isDoupe ? -1.0 : 1.0) * pairSign * 0.022;
        float dx = lx - xOff;
        float dist = length(vec2(dx, radYZ - ringR));
        float r = (isDoupe ? R_DOUPE : R_GROUND) * 0.90;
        float phi = atan(radYZ - ringR, dx);
        float seed = hash12(vec2(colId, isDoupe ? 17.3 : 3.7));
        float arcLen = ringAng * ringR + seed * 3.1;
        float twistSign = isDoupe ? -1.0 : 1.0;
        float plyLobe = abs(sin(0.5 * (arcLen * 56.0 * twistSign + 3.0 * phi)));
        float plyProfile = 0.20 * r * (pow(max(plyLobe, 1e-4), 0.62) - 0.68);
        float dLoop = dist - (r + plyProfile);
        if (dLoop < h.d) {
            h.d = dLoop;
            h.matId = isDoupe ? 2 : 1;
            h.arc = arcLen;
            h.angle = phi;
            h.tangent = safeNorm(vec3(0.0, cos(ringAng), -sin(ringAng) * sign(q.z)));
            h.idSeed = seed;
        }
    }
    return h;
}

// Continuous curved indigo weft selvedge U-turn loops joining adjacent weft picks at x = +-1.42
YarnHit evalWeftSelvedgeLoops(vec3 q, float ph) {
    YarnHit h;
    h.d = 1e5;
    h.matId = 3;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(0.0, 0.0, 1.0);
    h.idSeed = 0.4;

    float edgeX = 1.42;
    float absX = abs(q.x);
    if (absX < edgeX - 0.08) {
        h.d = (edgeX - 0.06) - absX;
        return h;
    }

    float sideSign = (q.x >= 0.0) ? 1.0 : -1.0;
    // Left selvedge connects pairs (-2,-1) and (0,+1); right selvedge connects (-1,0) and (+1,+2)
    float pairMid0 = (sideSign < 0.0) ? -1.5 * PITCH_Z : -0.5 * PITCH_Z;
    float pairMid1 = (sideSign < 0.0) ?  0.5 * PITCH_Z :  1.5 * PITCH_Z;
    float midZ = (abs(q.z - pairMid0) < abs(q.z - pairMid1)) ? pairMid0 : pairMid1;

    float Rloop = 0.5 * PITCH_Z;
    vec2 relXZ = vec2(absX - edgeX, q.z - midZ);
    // Only outer semicircle (relXZ.x >= 0) forms the U-turn bight
    float ang = atan(relXZ.y, max(relXZ.x, 0.0));
    vec2 closestXZ = vec2(cos(ang), sin(ang)) * Rloop;
    float dXZ = length(relXZ - closestXZ);
    // Subtle organic wave matching weft picks
    float yOff = 0.004 * sin(TAU * ph + midZ * 2.0);
    vec3 rel = vec3(relXZ.x - closestXZ.x, q.y - yOff, relXZ.y - closestXZ.y);
    float dist = length(rel);

    float r = R_WEFT * 0.94;
    vec3 T = safeNorm(vec3(-sin(ang) * sideSign, 0.0, cos(ang)));
    vec3 radDir = safeNorm(vec3(cos(ang) * sideSign, 0.0, sin(ang)));
    float phi = atan(rel.y, dot(rel, radDir));
    float arcLen = ang * Rloop + 4.7;
    float plyLobe = abs(sin(0.5 * (arcLen * 42.0 + 3.0 * phi)));
    float plyProfile = 0.20 * r * (pow(max(plyLobe, 1e-4), 0.62) - 0.68);

    h.d = dist - (r + plyProfile);
    h.arc = arcLen;
    h.angle = phi;
    h.tangent = T;
    return h;
}

// Full hero scene evaluation
YarnHit mapHero(vec3 p) {
    YarnHit best;
    best.d = FAR;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(1.0, 0.0, 0.0);
    best.idSeed = 0.0;

    float ph = loopPhase();
    float openAmt = sat(uOpen);

    // Quick AABB conservative lower bound for the suspended gauze assembly
    vec3 bMin = vec3(-1.74, 0.14, -1.40);
    vec3 bMax = vec3( 1.74, 0.72,  1.40);
    vec3 bd = max(bMin - p, max(p - bMax, vec3(0.0)));
    float boxLB = length(bd);
    if (boxLB > 0.12) {
        best.d = boxLB + 0.02;
        return best;
    }

    float arch = gauzeArchY(p.xz, ph, openAmt);
    vec3 q = vec3(p.x, p.y - arch, p.z);

    // 1. Turned brass lease rods at front and back warp ends
    float dRod = evalLeaseRods(q);
    if (dRod < best.d) {
        best.d = dRod;
        best.matId = 4;
        best.arc = q.x;
        best.angle = atan(q.y + 0.01, abs(q.z) - 1.28);
        best.tangent = vec3(1.0, 0.0, 0.0);
        best.idSeed = 0.5;
    }

    // 2. Paired twisted leno warps (7 columns: ix = -3..+3)
    float fx = q.x / PITCH_X;
    float baseIx = clamp(floor(fx + 0.5), -3.0, 3.0);
    float sideStep = (fx >= baseIx) ? 1.0 : -1.0;

    for (int k = 0; k < 2; k++) {
        float ix = baseIx + float(k) * sideStep;
        if (ix < -3.0 || ix > 3.0) continue;
        float colX = ix * PITCH_X;
        if (abs(q.x - colX) - 0.13 >= best.d) continue;
        // Mirror twist chirality across alternating columns (opposed leno)
        float pairSign = (mod(abs(ix), 2.0) < 0.5) ? 1.0 : -1.0;

        YarnHit hg = evalWarpStrand(q, colX, pairSign, false, ph, openAmt, ix + 10.0);
        if (hg.d < best.d) best = hg;

        YarnHit hd = evalWarpStrand(q, colX, pairSign, true, ph, openAmt, ix + 20.0);
        if (hd.d < best.d) best = hd;

        // Loom lashing loops wrapping each warp pair around front & back brass lease rods
        if (abs(abs(q.z) - 1.28) < 0.14) {
            YarnHit hl = evalRodLashings(q, colX, pairSign, ix + 10.0);
            if (hl.d < best.d) best = hl;
        }
    }

    // 3. Spaced horizontal weft picks (5 picks: iz = -2..+2) + curved selvedge U-turns
    float fz = q.z / PITCH_Z;
    float baseIz = clamp(floor(fz + 0.5), -2.0, 2.0);
    float zStep = (fz >= baseIz) ? 1.0 : -1.0;

    for (int k = 0; k < 2; k++) {
        float iz = baseIz + float(k) * zStep;
        if (iz < -2.0 || iz > 2.0) continue;
        float rowZ = iz * PITCH_Z;
        if (abs(q.z - rowZ) - 0.10 >= best.d) continue;

        YarnHit hw = evalWeftPick(q, rowZ, ph, openAmt, iz + 30.0);
        if (hw.d < best.d) best = hw;
    }

    if (abs(q.x) > 1.32 && abs(q.z) < 1.18) {
        YarnHit hs = evalWeftSelvedgeLoops(q, ph);
        if (hs.d < best.d) best = hs;
    }

    // Conservative Lipschitz safety scale for the arched + plied SDF
    best.d *= 0.86;
    return best;
}

float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0012;
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Raymarch hero specimen with bisection on sign change
float traceHero(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    float tPrev = t;
    const float hitEps = 0.0008;
    for (int i = 0; i < 110; i++) {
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
        t += max(d * 0.78, 0.00035);
    }
    return -1.0;
}

// Soft shadows over hero-only SDF (no ph zebra banding)
float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 1.2 || t > 3.6) break;
        float h = mapDist(p);
        if (h < 0.0006) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.012, 0.14);
    }
    return sat(res);
}

// Ambient occlusion for tight yarn-crossing crevices
float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.028 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 3.6 * occ);
}

// Studio lighting setup across all 4 modes
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        // Neutral Grayscale
        keyDir  = safeNorm(vec3(-0.55, 0.78, 0.52));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(0.75, 0.45, -0.35));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(0.15, 0.35, -0.92));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        // Grazing raking warm light
        keyDir  = safeNorm(vec3(-0.92, 0.25, 0.30));
        keyCol  = vec3(1.95, 1.62, 1.22);
        fillDir = safeNorm(vec3(0.65, 0.55, 0.45));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(0.35, 0.28, -0.88));
        rimCol  = vec3(0.38, 0.44, 0.52);
    } else if (mode == 3) {
        // Backlit translucent studio glow
        keyDir  = safeNorm(vec3(0.18, 0.42, -0.90));
        keyCol  = vec3(1.85, 1.56, 1.20);
        fillDir = safeNorm(vec3(-0.55, 0.62, 0.55));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(-0.25, 0.22, -0.94));
        rimCol  = vec3(0.85, 0.68, 0.46);
    } else {
        // Hero studio lighting
        keyDir  = safeNorm(vec3(-0.52, 0.78, 0.48));
        keyCol  = vec3(1.32, 1.24, 1.12);
        fillDir = safeNorm(vec3(0.78, 0.48, -0.25));
        fillCol = vec3(0.26, 0.32, 0.40);
        rimDir  = safeNorm(vec3(0.25, 0.34, -0.90));
        rimCol  = vec3(0.45, 0.40, 0.34);
    }
}

// Dark oiled walnut weaver's worktable receiving crisp leno lattice shadows
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    // Subtle oiled dark walnut wood grain with fine porous streaks
    vec2 wp = p.xz * vec2(1.6, 8.8);
    float warp = fbm2(p.xz * 2.1) * 1.5;
    float rings = 0.5 + 0.5 * sin(wp.y + warp * 4.8);
    float fine = fbm2(p.xz * vec2(14.0, 68.0));
    float pore = smoothstep(0.62, 0.92, vnoise(p.xz * vec2(26.0, 140.0)));
    vec3 woodBase = mix(vec3(0.036, 0.026, 0.020), vec3(0.082, 0.058, 0.044), 0.52 * rings + 0.48 * fine);
    woodBase *= (1.0 - 0.24 * pore);
    if (mode == 1) {
        woodBase = vec3(mix(0.055, 0.105, 0.52 * rings + 0.48 * fine) * (1.0 - 0.22 * pore));
    }

    // Crisp cast shadow of the open leno mesh onto the table
    float sh = calcShadow(p + vec3(0.0, 0.008, 0.0), keyDir, mode == 2 ? 12.0 : 18.0);
    // Soft ambient shadow directly under the gauze swath
    float underSwath = exp(-sq(max(abs(p.x) - 1.35, 0.0) * 1.8) - sq(max(abs(p.z) - 1.22, 0.0) * 1.8));
    float tableAO = 1.0 - 0.24 * underSwath;

    vec3 n = safeNorm(vec3((fine - 0.5) * 0.04, 1.0, (rings - 0.5) * 0.03));
    vec3 v = -rd;
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.14) : vec3(0.11, 0.115, 0.125);
    // In backlit mode, softly illuminate the studio backdrop table from behind
    vec3 backGlow = vec3(0.0);
    if (mode == 3) {
        float pool = exp(-sq(p.x * 0.55) - sq((p.z + 1.2) * 0.45));
        backGlow = vec3(0.32, 0.26, 0.20) * pool * (0.25 + 0.75 * sh);
    }

    vec3 diff = woodBase * (amb * tableAO + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.55 + backGlow);

    // Soft satin oil sheen on bench
    vec3 hKey = safeNorm(keyDir + v);
    float spec = pow(max(dot(n, hKey), 0.0), 28.0) * (0.045 + 0.10 * (1.0 - rings)) * sh;
    float fres = 0.02 + 0.06 * pow(max(1.0 - max(dot(n, v), 0.0), 1e-5), 4.0);
    vec3 envRefl = (mode == 1) ? vec3(0.18) : vec3(0.16, 0.17, 0.19);

    vec3 col = diff + keyCol * spec + envRefl * fres * tableAO;

    // Gentle studio cyclorama vignette fade into warm charcoal horizon
    float distFade = smoothstep(2.6, 8.8, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.09) : vec3(0.055, 0.052, 0.056);
    col = mix(col, horizon, distFade * 0.72);
    return col;
}

// Shade yarns (3-ply twisted flax/cotton/silk) and turned brass rods
vec3 shadeHero(vec3 p, vec3 n, vec3 rd, YarnHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.012, keyDir, 14.0);
    float ao = calcAO(p, n);

    // Turned antique burnished brass loom lease rods with patinated lathe rings
    if (hit.matId == 4) {
        float lathe = 0.5 + 0.5 * sin(hit.arc * 165.0);
        float brush = fbm2(vec2(hit.arc * 18.0, hit.angle * 4.0));
        float patina = exp(-sq((abs(hit.arc) - 1.44) / 0.022)) + exp(-sq((abs(hit.arc) - 1.56) / 0.022));
        vec3 brass = mix(vec3(0.42, 0.28, 0.10), vec3(0.76, 0.56, 0.22), 0.62 * brush + 0.38 * lathe);
        brass *= (1.0 - 0.42 * sat(patina));
        if (mode == 1) brass = vec3(mix(0.24, 0.46, 0.62 * brush + 0.38 * lathe) * (1.0 - 0.42 * sat(patina)));

        vec3 nBrass = safeNorm(n + vec3((lathe - 0.5) * 0.06, 0.0, (brush - 0.5) * 0.04));
        float ndl = max(dot(nBrass, keyDir), 0.0);
        float ndf = max(dot(nBrass, fillDir), 0.0);
        vec3 hKey = safeNorm(keyDir + v);
        vec3 hFill = safeNorm(fillDir + v);
        float spK = pow(max(dot(nBrass, hKey), 0.0), 68.0) * sh;
        float spBroad = pow(max(dot(nBrass, hKey), 0.0), 18.0) * sh;
        float spF = pow(max(dot(nBrass, hFill), 0.0), 22.0);
        vec3 refl = reflect(rd, nBrass);
        float envBand = smoothstep(0.15, 0.85, refl.y) * 0.65
                      + smoothstep(0.55, 0.92, dot(refl, safeNorm(vec3(-0.55, 0.65, 0.50)))) * 0.90;
        vec3 envCol = (mode == 1) ? vec3(0.16 + 0.62 * envBand)
                                  : mix(vec3(0.10, 0.08, 0.06), vec3(0.96, 0.90, 0.78), sat(envBand));
        float fres = 0.55 + 0.45 * pow(max(1.0 - max(dot(nBrass, v), 0.0), 1e-5), 3.0);
        vec3 col = brass * (0.09 + 0.24 * ndl * sh + 0.12 * ndf) * ao
                 + brass * envCol * fres * 0.65 * (0.35 + 0.65 * ao)
                 + mix(brass, vec3(1.0, 0.94, 0.80), 0.35) * (1.85 * spK * keyCol + 0.32 * spBroad * keyCol + 0.45 * spF * fillCol);
        return col;
    }

    // Yarn material properties:
    // matId 1: Ground warp — warm unbleached raw flax-ecru
    // matId 2: Douping (crossing) warp — rich burnt copper-terracotta
    // matId 3: Weft pick — deep woad-indigo linen
    float twistSign = (hit.matId == 2) ? -1.0 : 1.0;
    float plyFreq = (hit.matId == 3) ? 42.0 : 54.0;
    float plyLobe = abs(sin(0.5 * (hit.arc * plyFreq * twistSign + 3.0 * hit.angle)));
    float plyCleft = smoothstep(0.02, 0.52, plyLobe);

    // Multi-scale diagonal staple fibres spinning around each individual ply
    float fibWarp = 1.8 * vnoise(vec2(hit.arc * 22.0, hit.angle * 5.0));
    float fib1 = 0.5 + 0.5 * cos(hit.arc * 155.0 * twistSign + hit.angle * 24.0 + fibWarp);
    float fib2 = 0.5 + 0.5 * cos(hit.arc * 310.0 * twistSign + hit.angle * 48.0 - fibWarp * 1.4);
    float staple = 0.62 * fib1 + 0.38 * fib2;
    float microGrain = vnoise(vec2(hit.arc * 95.0 + hit.idSeed * 19.0, hit.angle * 28.0));
    float dyeVar = 0.92 + 0.16 * hit.idSeed;

    vec3 albedo;
    vec3 sssTint;
    float sheenAmt;
    if (hit.matId == 1) {
        albedo   = vec3(0.68, 0.58, 0.43) * dyeVar;
        sssTint  = vec3(0.90, 0.74, 0.50);
        sheenAmt = 0.36;
    } else if (hit.matId == 2) {
        albedo   = vec3(0.54, 0.17, 0.065) * dyeVar;
        sssTint  = vec3(0.95, 0.38, 0.14);
        sheenAmt = 0.44;
    } else {
        albedo   = vec3(0.095, 0.155, 0.245) * dyeVar;
        sssTint  = vec3(0.24, 0.40, 0.62);
        sheenAmt = 0.34;
    }

    // Contact pinch darkening right where leno warps clamp tightly onto weft picks & each other
    float nearPick = exp(-sq(fract(p.z / PITCH_Z + 0.5) - 0.5) * 14.0);
    float nearCross = exp(-sq(fract(p.z / PITCH_Z) - 0.5) * 16.0);
    float nearCol = exp(-sq(fract(p.x / PITCH_X + 0.5) - 0.5) * 14.0);
    float contactAO = 1.0 - 0.18 * nearCol * max(nearPick, nearCross * (hit.matId != 3 ? 1.0 : 0.0)) * (1.0 - sat(n.y));
    ao *= contactAO;

    // Crisp self-occlusion inside the 3-ply cleft + high-contrast spun fibre strands
    float grooveAO = mix(0.42, 1.08, plyCleft);
    float fibreMod = 0.80 + 0.28 * staple + 0.14 * (microGrain - 0.5);
    albedo *= grooveAO * fibreMod;

    if (mode == 1) {
        float lumVal = (hit.matId == 1) ? 0.68 : ((hit.matId == 2) ? 0.34 : 0.14);
        albedo = vec3(lumVal * dyeVar * grooveAO * fibreMod);
        sssTint = vec3(0.55);
    }

    // Perturb normal crisply across spun staple fibrils for unmistakable thread texture
    vec3 tDir = safeNorm(hit.tangent);
    vec3 bDir = safeNorm(cross(n, tDir));
    float fibSlope = sin(hit.arc * 155.0 * twistSign + hit.angle * 24.0 + fibWarp);
    vec3 nMicro = safeNorm(n + bDir * (fibSlope * 0.24 + (microGrain - 0.5) * 0.14)
                             + tDir * ((fib2 - 0.5) * 0.10));

    // Oren-Nayar-like wrapped diffuse for matte spun natural fibre
    float ndlRaw = dot(nMicro, keyDir);
    float wrapDiff = sat((ndlRaw + 0.24) / 1.24);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    // Anisotropic Kajiya-Kay fibre highlight aligned to spun yarn tangent
    vec3 hKey = safeNorm(keyDir + v);
    float th = dot(tDir, hKey);
    float sinTH = sqrt(max(1.0 - th * th, 1e-5));
    float kkSpec = pow(sinTH, 18.0) * max(dot(nMicro, keyDir), 0.0) * sh * (0.35 + 0.65 * staple) * plyCleft;

    // Grazing fuzzy wool/flax staple halo
    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.5);
    float fuzzBreakup = 0.72 + 0.52 * vnoise(vec2(hit.arc * 120.0, hit.angle * 18.0));
    float backScatter = sat(dot(-v, keyDir) * 0.5 + 0.5);

    vec3 amb = (mode == 1)
        ? vec3(0.11 + 0.07 * n.y)
        : mix(vec3(0.050, 0.044, 0.042), vec3(0.125, 0.132, 0.148), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.10 + 0.90 * sh)
                + fillCol * ndf * 0.56
                + rimCol * ndr * 0.40;

    vec3 col = albedo * (amb + direct) * ao;
    col += mix(albedo, vec3(1.0, 0.96, 0.90), 0.38) * keyCol * kkSpec * sheenAmt * ao;

    // Fuzzy grazing fibre halo & backlit translucency
    float fuzzStrength = (mode == 3) ? 0.92 : 0.34;
    vec3 fuzzCol = (mode == 1) ? vec3(0.55) : mix(albedo * 1.45, sssTint, 0.50);
    col += fuzzCol * fuzzRim * fuzzBreakup * (0.24 + 0.76 * sh + (mode == 3 ? 0.68 * backScatter : 0.0)) * fuzzStrength * keyCol * 0.52;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.35), 2.3) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * 0.45;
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
    float sway = 0.035 * sin(TAU * ph);

    vec3 eye, at;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro close-up directly on a central leno twist node where the
        // terracotta douping warp crosses around the cream ground warp and clamps
        // the indigo weft pick in its 3D figure-8 throat
        eye   = vec3(0.28 + sway * 0.4, 0.88, 0.66);
        at    = vec3(0.02, 0.39, 0.08);
        focal = 3.15;
    } else {
        // Hero 3/4 oblique studio view showing open leno mesh windows, twisted warp pairs,
        // brass lease rods, and cast openwork shadows on the dark walnut worktable
        eye   = vec3(0.52 + sway, 1.82, 2.02);
        at    = vec3(0.0, 0.31, -0.02);
        focal = 2.35;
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
        vec3 bg = (uLightMode == 1) ? vec3(0.09) : vec3(0.055, 0.052, 0.058);
        return bg * (0.85 + 0.30 * sat(rd.y + 0.2));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    YarnHit hit = mapHero(p);
    return shadeHero(p, n, rd, hit, uLightMode);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24,  0.18));
    vec3 c1 = renderSample(vec2( 0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);

    vec3 mapped = acesToneMap(lin * 1.05);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
