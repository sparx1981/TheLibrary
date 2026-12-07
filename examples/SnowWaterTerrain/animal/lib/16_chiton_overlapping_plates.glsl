#version 300 es
// Chiton overlapping plates (Polyplacophora — Tonicella-inspired 8-valve dorsal armor)
// Detailed standalone procedural GLSL ES 3.00 study of eight tightly imbricated
// calcareous shell valves (head valve with radial ribs, six tripartite intermediate
// valves with pointed posterior beaks, raised beaded triangular lateral areas,
// commarginal chevron growth terraces, micro-aesthete pits & pale sliding
// articulamentum laminae, plus domed tail valve) encircled 360 deg by a dark banded
// muscular girdle shingled with imbricated oval calcareous scales over coastal basalt.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Material IDs
const float MAT_BENCH   = 0.0;
const float MAT_ROCK    = 1.0; // Wet intertidal coastal basalt cobble
const float MAT_GIRDLE  = 2.0; // Dark banded muscular perinotum with imbricated oval scales
const float MAT_VALVE   = 3.0; // Lined-chiton calcareous tegmentum valves (I-VIII)
const float MAT_LAMINA  = 4.0; // Pale ivory sliding articulamentum shelf

// -----------------------------------------------------------------------------
// Hash & Procedural Noise (David Hoskins)
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    return mix(
        mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
        mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
        f.z
    );
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.03 + vec3(9.3, 17.1, 13.7);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Helpers (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

// -----------------------------------------------------------------------------
// Intertidal Cobble Arch & Chiton Dorsal Spine Kinematics (3.0s seamless loop)
// -----------------------------------------------------------------------------
float chitonPhase() {
    return fract(uTime / 3.0);
}

float rockDomeY(vec2 xz) {
    return 0.26 * exp(-(xz.x * xz.x * 0.62 + xz.y * xz.y * 0.95)) + 0.07;
}

float spineY(float x) {
    float ph = chitonPhase();
    float openAmt = clamp(uOpen, 0.0, 1.0);
    float baseArch = rockDomeY(vec2(x, 0.0));
    float wave = 0.032 * sin(TAU * ph - x * 2.3) * exp(-x * x * 0.45);
    float extraCurl = 0.085 * openAmt * exp(-x * x * 1.15);
    return baseArch + wave + extraCurl;
}

float spineSlope(float x) {
    float e = 0.012;
    return (spineY(x + e) - spineY(x - e)) / (2.0 * e);
}

float chitonHalfWidth(float x) {
    float u = clamp(x / 0.98, -1.0, 1.0);
    float asym = 1.0 - 0.04 * u;
    return 0.58 * asym * sqrt(max(1.0 - u * u, 0.0001));
}

float sdCobble(vec3 p) {
    float b = length(p - vec3(0.0, 0.14, 0.0)) - 1.55;
    if (b > 0.25) return b;

    vec3 q = p - vec3(0.0, 0.06, 0.0);
    float dRock = sdEllipsoid(q, vec3(1.30, 0.34, 1.02));
    float grain = (fbm3(p * 3.8 + vec3(4.1, 1.7, 2.9)) - 0.5) * 0.020
                + (noise3(p * 22.0) - 0.5) * 0.004;
    dRock += grain;
    float dTop = p.y - (rockDomeY(p.xz) - 0.004 + grain * 0.35);
    dRock = smax(dRock, dTop, 0.055);
    dRock = smax(dRock, -p.y + 0.002, 0.032);
    return dRock * 0.85;
}

// -----------------------------------------------------------------------------
// Dark Banded Muscular Girdle (Perinotum) Shingled with Imbricated Oval Scales!
// -----------------------------------------------------------------------------
vec3 sdGirdle(vec3 p) {
    if (abs(p.x) > 1.15 || abs(p.z) > 0.75 || p.y > 0.65 || p.y < 0.0) {
        return vec3(length(max(abs(p - vec3(0.0, 0.28, 0.0)) - vec3(1.05, 0.30, 0.64), 0.0)) + 0.04, MAT_GIRDLE, 0.0);
    }

    float rOval = length(vec2(p.x / 0.96, p.z / 0.57));
    float ph = chitonPhase();
    float openAmt = clamp(uOpen, 0.0, 1.0);
    float rockY = rockDomeY(p.xz);
    float flexLift = (0.032 * sin(TAU * ph - p.x * 2.3) * exp(-p.x * p.x * 0.45)
                   + 0.085 * openAmt * exp(-p.x * p.x * 1.15)) * (1.0 - 0.65 * clamp(rOval * rOval, 0.0, 1.0));
    float rimHeight = mix(0.115, 0.038, smoothstep(0.58, 1.00, rOval));
    float yCenter = rockY + flexLift + rimHeight * 0.48;

    float dPlan = (rOval - 1.00) * 0.56;
    float dVert = abs(p.y - yCenter) - (rimHeight * 0.56);
    float dGirdle = smax(dPlan, dVert, 0.036);
    dGirdle = smax(dGirdle, -(p.y - (rockY - 0.015)), 0.020);

    float rValves = length(vec2(p.x / 0.72, p.z / 0.40));
    float sulcus = exp(-((rValves - 0.96) * (rValves - 0.96)) / (0.075 * 0.075));
    dGirdle += 0.014 * sulcus * smoothstep(yCenter - 0.01, yCenter + 0.05, p.y);

    // Imbricated overlapping oval calcareous girdle scales (angled outward like fish/reptile
    // micro-scales rather than round uniform dots!)
    float scaleRelief = 0.0;
    if (dGirdle < 0.035 && rOval > 0.62) {
        float ang = atan(p.z, p.x);
        float warpG = (fbm3(p * 10.5) - 0.5) * 0.55;
        vec2 gUV = vec2(ang * 24.0 + warpG, rOval * 26.0 + warpG * 0.4);
        gUV.x += 0.5 * floor(gUV.y);
        vec2 gi = floor(gUV);
        vec2 gf = fract(gUV) - 0.5;
        vec2 jit = (vec2(hash13(vec3(gi, 1.3)), hash13(vec3(gi, 7.9))) - 0.5) * 0.22;
        vec2 qScale = gf - jit;
        // Elongated shingle scale sloping outward along +y (increasing rOval)
        float ovalDist = length(vec2(qScale.x * 1.15, qScale.y * 0.85));
        float shingleSlope = clamp(0.55 + qScale.y * 0.95, 0.0, 1.0);
        float bump = smoothstep(0.48, 0.14, ovalDist) * shingleSlope;
        // Micro-striation across each scale
        float scaleRib = 0.12 * cos(qScale.x * 24.0);
        scaleRelief = clamp(bump + bump * scaleRib, 0.0, 1.0);
        dGirdle -= scaleRelief * 0.0052 * smoothstep(0.65, 0.84, rOval) * smoothstep(1.03, 0.92, rOval);
    }

    return vec3(dGirdle * 0.85, MAT_GIRDLE, clamp(smoothstep(0.65, 1.0, rOval) * 0.40 + scaleRelief * 0.60, 0.0, 1.0));
}

// -----------------------------------------------------------------------------
// Eight Tightly Imbricated Overlapping Calcareous Valves (Plates I - VIII)
// True commarginal chevron growth terraces (zero bullseye rings!), beaded radial
// ribs on raised triangular lateral areas, crisp posterior beaks & micro-aesthete pits!
// -----------------------------------------------------------------------------
const int NUM_PLATES = 8;

vec4 sdChitonPlate(vec3 p, int idx) {
    float fi = float(idx);
    float uPos = (fi / 7.0) * 2.0 - 1.0;
    float px = uPos * 0.545;

    float sy = spineY(px);
    float slope = spineSlope(px);
    float hw = chitonHalfWidth(px) * 0.69;

    vec3 center = vec3(px, sy + 0.074, 0.0);
    float bDist = length(p - center) - (hw + 0.24);
    if (bDist > 0.12) {
        return vec4(bDist, MAT_VALVE, 0.0, fi);
    }

    float openAmt = clamp(uOpen, 0.0, 1.0);
    float ph = chitonPhase();
    float imbPitch = 0.22 + 0.055 * openAmt + 0.022 * sin(TAU * ph - fi * 0.52);
    float tiltAng = atan(slope) - imbPitch;

    vec3 dPos = p - center;
    vec2 qxy = rot2(-tiltAng) * dPos.xy;
    vec3 q = vec3(qxy.x, qxy.y, dPos.z);

    float zAbs  = abs(q.z);
    float zNorm = clamp(zAbs / max(hw, 0.05), 0.0, 1.40);

    // Classic chiton peaked roof-arch sloping smoothly laterally into the girdle
    float roofArch = 0.076 * (1.0 - 0.88 * zNorm * zNorm) + 0.014 * exp(-(zNorm * zNorm) / 0.08);
    // Crisp pointed posterior median beak overlapping the next valve!
    float beakExt = (idx < 7) ? (0.054 * exp(-(zNorm * zNorm) / 0.12)) : 0.0;

    float dBest = 1e5;
    float matBest = MAT_VALVE;
    float auxBest = 0.0;

    if (idx == 0) {
        // --- PLATE I: Semicircular Anterior Head Valve (seamless overlap over Plate II!) ---
        // Match Plate II's posterior roofArch profile cleanly along the posterior beak rim
        // so Plate I overlaps Plate II smoothly with zero midline notch!
        vec2 ovalH = vec2((q.x + 0.012) / 0.195, q.z / (hw * 1.10));
        float dPlan = (length(ovalH) - 1.0) * 0.15;
        float postEdge = q.x - (0.082 + beakExt - 0.036 * zNorm * zNorm);
        dPlan = smax(dPlan, postEdge, 0.016);

        float rHead = length(ovalH);
        float aHead = atan(q.z, -(q.x - 0.09));
        // Smooth dome rising smoothly toward the posterior apex/beak matching Plate II's height
        float headDome = mix(0.036, 0.090, smoothstep(1.0, 0.12, rHead))
                       * (1.0 - 0.35 * zNorm * zNorm)
                       + 0.014 * smoothstep(-0.04, 0.09, q.x);
        // Sculpted radial beaded ribs & delicate commarginal growth terraces on head valve
        float radRibs = 0.0028 * cos(aHead * 22.0) * smoothstep(0.20, 0.96, rHead);
        float growth  = 0.0014 * sin(rHead * 24.0) * smoothstep(0.25, 0.95, rHead);
        float dShell  = smax(dPlan, abs(q.y - (headDome - 0.010)) - 0.014, 0.010);
        dShell = smax(dShell, -q.y - 0.055, 0.012) - radRibs + growth;

        dBest = dShell;
        matBest = MAT_VALVE;
        auxBest = clamp(rHead, 0.0, 1.0);
    } else if (idx == 7) {
        // --- PLATE VIII: Posterior Tail Valve with Elevated Mucro & Radial Post-Mucronal Ribs ---
        vec2 ovalT = vec2((q.x - 0.028) / 0.185, q.z / (hw * 1.08));
        float dPlan = (length(ovalT) - 1.0) * 0.15;
        float antEdge = -(q.x + 0.098 - 0.030 * zNorm * zNorm);
        dPlan = smax(dPlan, antEdge, 0.018);

        float rTail = length(ovalT);
        float aTail = atan(q.z, q.x + 0.02);
        float antTuck = -0.022 * smoothstep(0.0, -0.095, q.x);
        float tailDome = mix(0.034, 0.084, smoothstep(1.0, 0.14, rTail)) * (1.0 - 0.30 * zNorm * zNorm) + antTuck;
        float mucro = 0.015 * exp(-dot(vec2(q.x + 0.005, q.z), vec2(q.x + 0.005, q.z)) / (0.040 * 0.040));
        float radTail = 0.0024 * cos(aTail * 20.0) * smoothstep(0.0, 0.10, q.x) * smoothstep(0.22, 0.95, rTail);
        float growth = 0.0012 * sin(rTail * 22.0) * smoothstep(0.28, 0.95, rTail);
        float dShell = smax(dPlan, abs(q.y - (tailDome + mucro - 0.010)) - 0.014, 0.010);
        dShell = smax(dShell, -q.y - 0.055, 0.012) - radTail + growth;

        dBest = dShell;
        matBest = MAT_VALVE;
        auxBest = clamp(rTail, 0.0, 1.0);
    } else {
        // --- PLATES II-VII: Tightly Overlapping Tripartite Intermediate Valves ---
        float sweepX = -0.028 * zNorm * zNorm;
        float xFront = -0.105 + sweepX;
        float xBack  =  0.078 + beakExt + sweepX;
        float xMid   = 0.5 * (xFront + xBack);
        float xHalf  = 0.5 * (xBack - xFront);

        float dx = abs(q.x - xMid) - xHalf;
        float dz = zAbs - hw;
        float dPlan = length(max(vec2(dx, dz), 0.0)) + min(max(dx, dz), 0.0) - 0.022;

        // Characteristic polyplacophoran DIAGONAL RIDGE separating the raised triangular
        // lateral area (posterior-lateral wedge) from the central jugal/pleural field!
        float diagLine = (q.x - 0.018) + 0.145 * zNorm;
        float latAreaMask = smoothstep(-0.016, 0.022, diagLine) * smoothstep(0.15, 0.34, zNorm);
        float diagRidge = 0.0095 * exp(-(diagLine * diagLine) / (0.015 * 0.015)) * smoothstep(0.12, 0.45, zNorm);

        // Raised triangular lateral area sculpted with RADIAL BEADED RIBS!
        float latAng = atan(zAbs, max(0.12 - q.x, 0.02));
        float latRadRibs = 0.0024 * cos(latAng * 26.0) * latAreaMask;
        // Authentic commarginal chevron growth terraces parallel to the outer plate edge
        // (eliminates artificial circular bullseye rings on the dorsal crown!)
        float chevronCoord = (q.x - sweepX) * 28.0 + zNorm * 14.0;
        float growthTerrace = 0.0014 * sin(chevronCoord) * smoothstep(0.18, 0.90, zNorm);
        // Fine longitudinal pleural micro-grooves in the central pleural area
        float pleuralGrooves = 0.0014 * sin(zAbs * 130.0) * (1.0 - latAreaMask) * smoothstep(0.10, 0.38, zNorm);
        float keel = 0.008 * exp(-(zNorm * zNorm) / 0.05);

        float antTuck = -0.022 * smoothstep(0.0, -0.095, q.x);
        float ySurf = roofArch + 0.0075 * latAreaMask + diagRidge + keel + antTuck - 0.010;
        float thick = mix(0.0135, 0.0105, smoothstep(0.3, 1.0, zNorm));
        float dValve = smax(dPlan, abs(q.y - ySurf) - thick, 0.010);
        dValve += growthTerrace + pleuralGrooves - latRadRibs;

        // Subtle microscopic aesthete sensory pores visible in Macro close-up!
        if (dValve < 0.016) {
            float pit = smoothstep(0.84, 0.96, noise3(q * 155.0 + vec3(fi * 3.1, 1.4, 2.7)));
            dValve += pit * 0.0016;
        }

        dBest = dValve;
        matBest = MAT_VALVE;
        auxBest = clamp(0.15 + 0.55 * latAreaMask + 0.30 * smoothstep(0.0, 1.0, zNorm), 0.0, 1.0);

        // --- Pale Sliding Anterior Sutural Laminae (Articulamentum) ---
        if (q.x < -0.068) {
            vec2 lamE = vec2((q.x + 0.118) / 0.040, (zAbs - hw * 0.46) / (hw * 0.35));
            float dLamPlan = (length(lamE) - 1.0) * 0.040;
            float dLam = smax(dLamPlan, abs(q.y - (roofArch - 0.026)) - 0.0075, 0.005);
            if (dLam < dBest) {
                dBest = dLam;
                matBest = MAT_LAMINA;
                auxBest = clamp((-q.x - 0.08) / 0.08, 0.0, 1.0);
            }
        }
    }

    return vec4(dBest * 0.88, matBest, auxBest, fi);
}

// -----------------------------------------------------------------------------
// Complete Hero Specimen SDF
// -----------------------------------------------------------------------------
vec4 mapHeroFull(vec3 p) {
    float dRock = sdCobble(p);
    vec4 best = vec4(dRock, MAT_ROCK, 0.0, 0.0);

    if (abs(p.x) > 1.20 || abs(p.z) > 0.80 || p.y > 0.72 || p.y < 0.02) {
        return best;
    }

    vec3 g = sdGirdle(p);
    if (g.x < best.x) {
        best = vec4(g.x, g.y, g.z, 0.0);
    }

    float uEst = clamp((p.x / 0.545) * 0.5 + 0.5, 0.0, 1.0) * 7.0;
    int iCenter = int(clamp(floor(uEst + 0.5), 0.0, 7.0));

    for (int k = 0; k < 3; k++) {
        int off = (k == 0) ? 0 : ((k == 1) ? -1 : 1);
        int idx = iCenter + off;
        if (idx < 0 || idx >= NUM_PLATES) continue;
        vec4 pl = sdChitonPlate(p, idx);
        if (pl.x < best.x) {
            best = pl;
        }
    }

    return best;
}

float mapHero(vec3 p) {
    return mapHeroFull(p).x;
}

float mapFloor(vec3 p) {
    return p.y;
}

float mapScene(vec3 p) {
    return min(mapFloor(p), mapHero(p));
}

// -----------------------------------------------------------------------------
// Unit-Weight Tetrahedral Normals (Quilez)
// -----------------------------------------------------------------------------
vec3 calcNormalHero(vec3 p) {
    const float h = 0.00050;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * h) +
        k.yyx * mapHero(p + k.yyx * h) +
        k.yxy * mapHero(p + k.yxy * h) +
        k.xxx * mapHero(p + k.xxx * h)
    );
}

float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.018;
    for (int i = 0; i < 46; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        t += max(h, 0.012);
        if (res < 0.01 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.007 + 0.028 * float(i * i) / 25.0;
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.7 * occ, 0.14, 1.0);
}

// -----------------------------------------------------------------------------
// Tidepool Natural-History Studio Lighting & PBR Shading
// -----------------------------------------------------------------------------
vec3 evalEnv(vec3 rd, int lightMode) {
    float y = clamp(rd.y, -1.0, 1.0);
    vec3 lowCol  = vec3(0.036, 0.044, 0.054);
    vec3 midCol  = vec3(0.082, 0.096, 0.112);
    vec3 highCol = vec3(0.162, 0.182, 0.206);

    if (lightMode == 1) {
        lowCol  = vec3(0.060);
        midCol  = vec3(0.130);
        highCol = vec3(0.222);
    } else if (lightMode == 2) {
        lowCol  = vec3(0.032, 0.038, 0.048);
        midCol  = vec3(0.070, 0.082, 0.098);
        highCol = vec3(0.135, 0.152, 0.176);
    } else if (lightMode == 3) {
        lowCol  = vec3(0.036, 0.046, 0.058);
        midCol  = vec3(0.086, 0.104, 0.126);
        highCol = vec3(0.165, 0.190, 0.218);
    }

    vec3 env = mix(lowCol, midCol, smoothstep(-0.25, 0.20, y));
    env = mix(env, highCol, smoothstep(0.18, 0.85, y));

    vec3 keyDir = (lightMode == 2) ? normalize(vec3(-0.92, 0.20,  0.34))
                : (lightMode == 3) ? normalize(vec3( 0.12, 0.34, -0.93))
                :                    normalize(vec3(-0.56, 0.66,  0.49));
    vec3 fillDir = normalize(vec3(0.76, 0.48, 0.44));
    vec3 rimDir  = normalize(vec3(0.18, 0.40, -0.90));

    vec3 keyTint  = (lightMode == 1) ? vec3(1.0) : vec3(1.05, 0.99, 0.90);
    vec3 fillTint = (lightMode == 1) ? vec3(0.85) : vec3(0.74, 0.88, 1.04);
    vec3 rimTint  = (lightMode == 1) ? vec3(0.95) : vec3(0.94, 0.99, 1.05);

    env += smoothstep(0.84, 0.97, dot(rd, keyDir))  * 0.90 * keyTint;
    env += smoothstep(0.76, 0.95, dot(rd, fillDir)) * 0.36 * fillTint;
    env += smoothstep(0.84, 0.97, dot(rd, rimDir))  * ((lightMode == 3) ? 1.25 : 0.60) * rimTint;
    return env;
}

float D_GGX(float NoH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = (NoH * NoH) * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_SchlickGGX(float NoV, float NoL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    return (NoV / (NoV * (1.0 - k) + k)) * (NoL / (NoL * (1.0 - k) + k));
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float f = clamp(1.0 - cosTheta, 0.0, 1.0);
    float f2 = f * f;
    return F0 + (1.0 - F0) * (f2 * f2 * f);
}

vec3 shadeLight(
    vec3 N, vec3 V, vec3 L, vec3 lightCol,
    vec3 albedo, float rough, vec3 F0,
    float sssAmt, vec3 sssTint,
    float clearcoat, float ccRough
) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float D = D_GGX(NoH, rough);
    float G = G_SchlickGGX(NoV, NoL, rough);
    vec3  F = F_Schlick(VoH, F0);
    vec3 spec = (D * G * F) / max(4.0 * NoV * NoL, 1e-4);
    vec3 diff = (1.0 - F) * albedo / PI;
    vec3 outCol = (diff + spec) * NoL * lightCol;

    if (clearcoat > 0.001) {
        float Dc = D_GGX(NoH, ccRough);
        float Gc = G_SchlickGGX(NoV, NoL, ccRough);
        float fc = clamp(1.0 - VoH, 0.0, 1.0);
        float Fc = 0.04 + 0.96 * (fc * fc * fc * fc * fc);
        outCol += vec3((Dc * Gc * Fc) / max(4.0 * NoV * NoL, 1e-4)) * clearcoat * NoL * lightCol;
    }

    if (sssAmt > 0.001) {
        float wrap = clamp((dot(N, L) + 0.50) / 1.50, 0.0, 1.0);
        float back = clamp(dot(V, -L) * 0.5 + 0.5, 0.0, 1.0);
        back = back * back * sqrt(back);
        outCol += sssTint * sssAmt * (wrap * 0.40 + back * 0.80) * lightCol;
    }
    return outCol;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Single Pixel Sample
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 uv) {
    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro focused on intermediate valves III-V: imbricated beaks, beaded
        // triangular lateral areas, micro-aesthete pits & dark shingled girdle!
        ro = vec3(-0.26, 0.94, 0.88);
        ta = vec3(-0.02, 0.34, 0.14);
        focal = 2.18;
    } else {
        ro = vec3(-0.46, 1.50, 2.08);
        ta = vec3( 0.00, 0.26, 0.02);
        focal = 1.92;
    }

    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    vec3 rd = normalize(cu * uv.x + cv * uv.y + cw * focal);

    float t = 0.0;
    float tPrev = 0.0;
    float tMax = 12.0;
    bool hit = false;

    for (int i = 0; i < 155; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        float hitEps = 0.00044 * (1.0 + t * 0.24);
        if (d < hitEps) {
            if (d < 0.0 && i > 0) {
                float a = tPrev;
                float b = t;
                for (int j = 0; j < 4; j++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
            }
            hit = true;
            break;
        }
        tPrev = t;
        t += clamp(d * 0.60, 0.00020, 0.26);
        if (t > tMax) break;
    }

    vec3 col = evalEnv(rd, uLightMode) * 0.82;

    if (hit) {
        vec3 p = ro + rd * t;
        vec4 hInfo = mapHeroFull(p);
        float dHero = hInfo.x;
        float dFloor = mapFloor(p);
        bool isFloor = (dFloor <= dHero + 0.0012);

        vec3 N = isFloor ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;
        float matId   = isFloor ? MAT_BENCH : hInfo.y;
        float aux     = isFloor ? 0.0 : hInfo.z;
        float plateId = isFloor ? 0.0 : hInfo.w;

        vec3 albedo = vec3(0.45);
        float rough = 0.50;
        vec3 F0 = vec3(0.04);
        float clearcoat = 0.0;
        float ccRough = 0.18;
        float sssAmt = 0.0;
        vec3 sssTint = vec3(0.0);

        if (matId == MAT_BENCH) {
            float grain = fbm3(p * 10.0);
            float rad = smoothstep(4.2, 0.4, length(p.xz));
            albedo = mix(vec3(0.048, 0.054, 0.064), vec3(0.102, 0.112, 0.126), rad) * (0.94 + 0.12 * grain);
            rough = 0.80 + 0.08 * grain;
            F0 = vec3(0.026);
        } else if (matId == MAT_ROCK) {
            // Finely textured dark wet coastal basalt with subtle coralline pink mineral crusts
            float f1 = fbm3(p * 4.5 + vec3(3.1, 1.2, 6.4));
            float f2 = noise3(p * 38.0);
            float f3 = noise3(p * 95.0);
            vec3 basaltDark = vec3(0.028, 0.034, 0.042);
            vec3 basaltMid  = vec3(0.068, 0.076, 0.086);
            vec3 coralline  = vec3(0.24, 0.11, 0.13);
            albedo = mix(basaltDark, basaltMid, f1);
            float corMask = smoothstep(0.68, 0.86, fbm3(p * 8.0 + vec3(8.2, 0.3, 2.4))) * smoothstep(0.04, 0.18, p.y);
            albedo = mix(albedo, coralline, corMask * 0.42);
            albedo *= (0.86 + 0.24 * f2) * (0.93 + 0.14 * f3);
            rough = mix(0.66, 0.86, f1);
            F0 = vec3(0.032);
            clearcoat = 0.10;
            ccRough = 0.24;
        } else if (matId == MAT_GIRDLE) {
            // Rich dark banded olive-espresso & deep ochre muscular girdle with imbricated oval scales!
            float ang = atan(p.z, p.x);
            float band = 0.5 + 0.5 * cos(ang * 12.0 + fbm3(p * 7.0) * 1.5);
            float gran = noise3(p * 64.0);
            vec3 espresso = vec3(0.035, 0.026, 0.022);
            vec3 mossDark = vec3(0.075, 0.082, 0.045);
            vec3 burntAmb = vec3(0.175, 0.105, 0.055);
            albedo = mix(espresso, mix(mossDark, burntAmb, 0.46), smoothstep(0.20, 0.82, band));
            // Individual shingled scale crests catch warm ochre-bronze highlights
            albedo = mix(albedo, vec3(0.24, 0.18, 0.11), aux * 0.45);
            albedo *= (0.84 + 0.28 * gran);
            rough = mix(0.72, 0.46, aux);
            F0 = vec3(0.034);
            clearcoat = 0.12;
            ccRough = 0.24;
            sssAmt = 0.08;
            sssTint = vec3(0.28, 0.16, 0.08);
        } else if (matId == MAT_VALVE) {
            // Museum-grade Lined Chiton (Tonicella lineata): rich crimson-terracotta, deep
            // mahogany-burgundy fine zigzag stripes, warm parchment ivory & crisp Pacific-teal chevrons!
            float pSeed = plateId * 1.73;
            float zAbs = abs(p.z);
            float warp = (fbm3(p * 12.0 + vec3(pSeed, 2.1, 4.7)) - 0.5) * 0.09;
            float zig = sin((p.x * 30.0 - zAbs * 36.0) + sin(zAbs * 48.0 + pSeed) * 1.6 + warp * 14.0 + pSeed * 2.0);
            float creamBand = smoothstep(0.58, 0.90, zig);
            float darkLine  = smoothstep(-0.85, -0.28, zig) * (1.0 - smoothstep(-0.28, 0.15, zig));

            float plateTone = 0.5 + 0.5 * sin(plateId * 2.1 + 0.8);
            vec3 crimsonTerr = mix(vec3(0.36, 0.085, 0.060), vec3(0.48, 0.155, 0.085), plateTone);
            vec3 parchment   = vec3(0.68, 0.55, 0.39);
            vec3 mahogany    = vec3(0.085, 0.022, 0.024);
            vec3 pacificTeal = vec3(0.095, 0.30, 0.30);

            albedo = mix(crimsonTerr, parchment, creamBand * 0.68);
            albedo = mix(albedo, mahogany, darkLine * 0.85);
            // Crisp Tonicella teal chevron bands on raised triangular lateral areas!
            float tealStripe = smoothstep(0.50, 0.84, aux) * smoothstep(0.48, 0.84, sin(zAbs * 62.0 + p.x * 38.0 + pSeed));
            albedo = mix(albedo, pacificTeal, tealStripe * 0.58);
            // Fine shell micro-grain & subtle aesthete pore darkening
            float microGrain = noise3(p * 82.0);
            albedo *= (0.86 + 0.22 * microGrain);

            rough = 0.40 + 0.08 * microGrain;
            F0 = vec3(0.044);
            clearcoat = 0.20;
            ccRough = 0.22;
            sssAmt = 0.09;
            sssTint = vec3(0.68, 0.22, 0.13);
        } else {
            // MAT_LAMINA: Pearly ivory sliding articulamentum shelf
            float grain = noise3(p * 54.0);
            albedo = mix(vec3(0.60, 0.56, 0.48), vec3(0.76, 0.72, 0.64), aux) * (0.92 + 0.14 * grain);
            rough = 0.52;
            F0 = vec3(0.040);
            clearcoat = 0.12;
            ccRough = 0.22;
            sssAmt = 0.16;
            sssTint = vec3(0.82, 0.74, 0.60);
        }

        if (uLightMode == 1) {
            float gLum = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(gLum);
            sssTint = vec3(gLum * 0.85);
            sssAmt *= 0.25;
        }

        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.56, 0.66,  0.49));
            fillDir = normalize(vec3( 0.76, 0.48,  0.44));
            rimDir  = normalize(vec3( 0.18, 0.40, -0.90));
            keyCol  = vec3(2.85);
            fillCol = vec3(0.72);
            rimCol  = vec3(1.10);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.20,  0.34));
            fillDir = normalize(vec3( 0.78, 0.32,  0.54));
            rimDir  = normalize(vec3( 0.18, 0.30, -0.93));
            keyCol  = vec3(3.40, 3.00, 2.48);
            fillCol = vec3(0.44, 0.56, 0.70);
            rimCol  = vec3(1.02, 1.12, 1.24);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3( 0.12, 0.34, -0.93));
            fillDir = normalize(vec3(-0.52, 0.56,  0.64));
            rimDir  = normalize(vec3(-0.42, 0.34, -0.84));
            keyCol  = vec3(3.55, 3.35, 3.02);
            fillCol = vec3(0.56, 0.72, 0.90);
            rimCol  = vec3(1.62, 1.52, 1.34);
        } else {
            keyDir  = normalize(vec3(-0.56, 0.66,  0.49));
            fillDir = normalize(vec3( 0.76, 0.48,  0.44));
            rimDir  = normalize(vec3( 0.18, 0.40, -0.90));
            keyCol  = vec3(3.05, 2.88, 2.58);
            fillCol = vec3(0.58, 0.74, 0.92);
            rimCol  = vec3(1.22, 1.34, 1.48);
        }

        float sh = calcSoftShadow(p + N * 0.010, keyDir, 3.0, 12.0);
        float ao = calcAO(p, N);

        vec3 lit = vec3(0.0);
        lit += shadeLight(N, V, keyDir,  keyCol * mix(0.14, 1.0, sh), albedo, rough, F0, sssAmt, sssTint, clearcoat, ccRough);
        lit += shadeLight(N, V, fillDir, fillCol * ao, albedo, rough, F0, sssAmt * 0.4, sssTint, clearcoat * 0.5, ccRough);
        lit += shadeLight(N, V, rimDir,  rimCol * (0.45 + 0.55 * ao), albedo, rough, F0, sssAmt * 0.80, sssTint, clearcoat, ccRough);

        vec3 R = reflect(-V, N);
        vec3 envDiff = evalEnv(N, uLightMode);
        vec3 envSpec = evalEnv(R, uLightMode);
        vec3 Fv = F_Schlick(max(dot(N, V), 0.0), F0);
        lit += (1.0 - Fv) * albedo * envDiff * 0.38 * ao;
        lit += Fv * envSpec * (1.0 - rough * 0.78) * 0.42 * ao;

        float fog = 1.0 - exp(-0.022 * t * t);
        col = mix(lit, evalEnv(rd, uLightMode) * 0.82, clamp(fog, 0.0, 0.86));
    }
    return col;
}

void main() {
    float minRes = min(uResolution.x, uResolution.y);
    vec2 baseUv = (gl_FragCoord.xy - 0.5 * uResolution) / minRes;
    float px = 1.0 / minRes;

    vec3 col = 0.5 * (
        renderSample(baseUv + vec2(-0.28, -0.18) * px) +
        renderSample(baseUv + vec2( 0.28,  0.18) * px)
    );

    col *= 1.04;
    col = acesToneMap(col);
    float vig = 1.0 - 0.14 * dot(baseUv, baseUv);
    col *= clamp(vig, 0.78, 1.0);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
