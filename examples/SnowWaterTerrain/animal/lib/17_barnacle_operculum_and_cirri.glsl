#version 300 es
// Barnacle operculum and cirri (Thoracica — Balanomorph feeding mechanism)
// Detailed standalone procedural GLSL ES 3.00 study of a monumental 6-plate
// Megabalanus-inspired calcareous acorn barnacle spotlighting its 4-plate hinged
// operculum (distinct terraced anterior scuta & sharply beaked posterior terga
// split by an S-curved tergoscutal suture and lined with thin ruffled burgundy
// mantle flaps) parting to cast a sweeping, jointed, feathery fan of biramous
// cirri in a seamless 3.0s plankton-capture beat.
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
const float MAT_BENCH     = 0.0;
const float MAT_ROCK      = 1.0; // Smoothly sculpted dark coastal slate-basalt ledge
const float MAT_WALL      = 2.0; // 6-plate calcareous mural shell (paries + striated radii)
const float MAT_OPERCULUM = 3.0; // 4-plate hinged operculum (scuta & beaked terga)
const float MAT_MANTLE    = 4.0; // Thin ruffled burgundy-ochre tergoscutal mantle flaps
const float MAT_CIRRUS    = 5.0; // Jointed chestnut-amber chitinous cirri shafts
const float MAT_SETAE     = 6.0; // Delicate translucent golden feathery setae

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
        p = m * p * 2.03 + vec3(11.3, 19.7, 7.1);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Primitives & Operators (Quilez)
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

vec2 sdCapsuleT(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return vec2(length(pa - ba * h) - mix(ra, rb, h), h);
}

// -----------------------------------------------------------------------------
// Rhythmic Cirral Feeding Kinematics (3.0s seamless loop)
// Strong authentic capture beat: wide open cast at t = 1.2 vs deep tuck at t = 2.2!
// -----------------------------------------------------------------------------
float feedPhase() {
    return fract(uTime / 3.0);
}

float cirralCast() {
    float ph = feedPhase();
    float openBias = clamp(uOpen, 0.0, 1.0);
    float beat = 0.5 + 0.5 * cos(TAU * (ph - 0.38));
    beat = pow(clamp(beat, 0.0, 1.0), 0.72);
    return clamp(mix(0.10, 1.06, beat) + 0.14 * openBias, 0.08, 1.14);
}

float operculumOpen() {
    float castAmt = cirralCast();
    return clamp(0.16 + 0.84 * castAmt + 0.12 * clamp(uOpen, 0.0, 1.0), 0.14, 1.12);
}

// -----------------------------------------------------------------------------
// 1. Clean Exact-Lipschitz Intertidal Basalt Ledge (ZERO contour rings!)
// -----------------------------------------------------------------------------
float sdLedgeRock(vec3 p) {
    vec3 q = p - vec3(0.0, 0.05, 0.02);
    float d = sdEllipsoid(q, vec3(1.16, 0.25, 0.94));
    if (d > 0.35) return d;

    // Smooth angular basalt cleavage facets (unit-normal planes -> exact Lipschitz = 1!)
    float f1 = dot(q, normalize(vec3( 0.82, 0.44,  0.36))) - 0.88;
    float f2 = dot(q, normalize(vec3(-0.84, 0.40,  0.36))) - 0.88;
    float f3 = dot(q, normalize(vec3( 0.12, 0.46, -0.88))) - 0.74;
    float f4 = dot(q, normalize(vec3(-0.18, 0.44,  0.88))) - 0.78;
    d = smax(d, f1, 0.10);
    d = smax(d, f2, 0.10);
    d = smax(d, f3, 0.10);
    d = smax(d, f4, 0.10);

    // Gentle low-frequency wave-worn crown (smooth & conservative so zero shadow/march ripples!)
    float swell = (fbm3(p * 2.2 + vec3(2.4, 7.1, 1.9)) - 0.5) * 0.012;
    d += swell;
    d = smax(d, p.y - (0.20 + swell * 0.4), 0.065);
    d = smax(d, -p.y + 0.002, 0.025);
    return d * 0.78;
}

// -----------------------------------------------------------------------------
// 2. Monumental 6-Plate Calcareous Parietal Wall (Megabalanus / Balanus)
//    Deeply fluted vertical paries ribs, smooth recessed finely-striated triangular
//    radii/alae wedges, terraced horizontal calcareous growth ledges & eroded rim!
// -----------------------------------------------------------------------------
const vec3  BARN_BASE = vec3(0.0, 0.18, 0.0);
const float BARN_R    = 0.60;
const float BARN_H    = 0.56;

vec3 sdBarnacleWall(vec3 p) {
    vec3 q = p - BARN_BASE;
    float b = length(q - vec3(0.0, BARN_H * 0.48, 0.0)) - 0.86;
    if (b > 0.42) return vec3(b * 0.78, MAT_WALL, 0.0);

    vec3 qs = vec3(q.x * 1.06, q.y, q.z * 0.94);
    float r = length(qs.xz);
    float ang = atan(qs.z, qs.x);
    float yNorm = clamp(q.y / BARN_H, -0.2, 1.2);

    // 6 overlapping parietal plates with crisp triangular recessed radii wedges!
    float plateAng = ang + 0.06 * sin(ang * 2.0 + 0.8);
    float platePhase = fract(plateAng / (TAU / 6.0) + 0.5);
    float distToSeam = min(platePhase, 1.0 - platePhase);
    float radiusW = mix(0.045, 0.165, smoothstep(0.05, 0.94, yNorm));
    float inRadius = smoothstep(radiusW, radiusW * 0.45, distToSeam);
    float sutureLine = smoothstep(0.026, 0.0, distToSeam);

    // Bold fluted paries ribs + secondary fine calcareous ribbing (suppressed on smooth radii)
    float ribWave   = 0.5 + 0.5 * cos(plateAng * 24.0 + sin(plateAng * 6.0) * 0.8);
    float coarseRib = 0.5 + 0.5 * cos(plateAng * 12.0 + 0.4);
    float fineRib   = 0.5 + 0.5 * cos(plateAng * 54.0);
    float pariesFlute = (ribWave * 0.55 + coarseRib * 0.35 + fineRib * 0.10 - 0.5) * (1.0 - 0.84 * inRadius);

    // Stepped horizontal calcareous growth terraces + fine horizontal striae on radii wedges
    float growthStep  = 0.5 + 0.5 * sin(yNorm * 34.0 + sin(ang * 6.0) * 1.4);
    float radiusStria = sin(yNorm * 88.0) * 0.0028 * inRadius;

    float baseFlare = exp(-max(yNorm, 0.0) * 4.5) * 0.105;
    float rOuter = mix(BARN_R, BARN_R * 0.58, smoothstep(-0.05, 1.0, yNorm))
                 + sin(clamp(yNorm, 0.0, 1.0) * PI) * 0.028
                 + baseFlare
                 + pariesFlute * 0.036 * mix(1.0, 0.56, clamp(yNorm, 0.0, 1.0))
                 - inRadius * 0.017
                 - sutureLine * 0.020
                 + (growthStep - 0.5) * 0.0075 + radiusStria;

    float diamondMod = 0.085 * cos(2.0 * ang) - 0.030 * cos(4.0 * ang);
    float rInner = mix(BARN_R * 0.34, BARN_R * 0.48, smoothstep(0.20, 1.0, yNorm)) * (1.0 + diamondMod);
    float rimH = BARN_H * (1.0 - 0.075 * sin(ang) + 0.035 * cos(2.0 * ang) - 0.040 * sutureLine);

    float dOuter = r - rOuter;
    float dTop   = q.y - rimH;
    float dBot   = -q.y - 0.08;
    float dWall  = smax(dOuter, dTop, 0.020);
    dWall = max(dWall, dBot);

    float dCavity = smax(rInner - r, BARN_H * 0.25 - q.y, 0.024);
    float dShell = smax(dWall, dCavity, 0.015);
    dShell += (noise3(q * 38.0) - 0.5) * 0.0038;

    float aux = clamp(inRadius * 0.56 + sutureLine * 0.38 + growthStep * 0.12, 0.0, 1.0);
    return vec3(dShell * 0.78, MAT_WALL, aux);
}

// -----------------------------------------------------------------------------
// 3. Sculpted 4-Plate Hinged Operculum (Distinct Terraced Scuta & Beaked Terga!)
//    & Thin Finely-Ruffled Velvety Burgundy Tergoscutal Mantle Flaps!
// -----------------------------------------------------------------------------
vec3 sdOperculumAndMantle(vec3 p) {
    vec3 q = p - BARN_BASE;
    float bound = length(q - vec3(0.0, 0.56, 0.0)) - 0.42;
    if (bound > 0.08) {
        return vec3(bound, MAT_OPERCULUM, 0.0);
    }

    float op = operculumOpen();
    float openAngle = 0.20 + 0.48 * op;

    vec3 qo = vec3(abs(q.x), q.y, q.z);
    vec3 hinge = vec3(0.245, BARN_H * 0.84, 0.0);
    vec3 qh = qo - hinge;
    qh.xy = rot2(openAngle) * qh.xy;
    vec3 qv = qh + hinge;

    float slitGap = 0.015;
    float valveLenZ = 0.278;
    float zNorm = abs(qv.z) / valveLenZ;
    float maxW = 0.242 * max(1.0 - 0.82 * zNorm, 0.08);

    // Distinct S-curved tergoscutal articulation suture cleanly dividing anterior SCUTUM
    // (z > suture) from sharply beaked posterior TERGUM (z < suture)!
    float sutureLine = qv.z + 0.032 + 0.055 * (qv.x / 0.242) - 0.018 * sin(qv.x * 16.0);
    float isTergum = smoothstep(0.012, -0.012, sutureLine);
    float transSuture = exp(-(sutureLine * sutureLine) / (0.011 * 0.011));

    // Distinct anatomical relief: arched ridged scutum + elevated hooked posterior tergal beak!
    float archY = hinge.y + 0.056 * (1.0 - clamp(qv.x / 0.242, 0.0, 1.0)) * (1.0 - 0.36 * zNorm * zNorm);
    float tergalBeak = 0.056 * isTergum * smoothstep(-0.02, -0.24, qv.z) * (1.0 - clamp(qv.x / 0.17, 0.0, 1.0));

    // Prominent stepped concentric calcareous growth terraces (different orientation on scutum vs tergum!)
    float scutalPhase = length(vec2(qv.x * 2.2, (qv.z - 0.16) * 1.4)) * 42.0;
    float tergalPhase = length(vec2(qv.x * 2.4, (qv.z + 0.18) * 1.5)) * 48.0;
    float gWave = mix(sin(scutalPhase), sin(tergalPhase), isTergum);
    // Crisp sawtooth-like overlapping growth laminae on opercular plates
    float growthTerrace = (gWave + 0.35 * sin(2.0 * mix(scutalPhase, tergalPhase, isTergum))) * 0.0056;

    float dx = max(slitGap - qv.x, qv.x - maxW);
    float dz = abs(qv.z) - valveLenZ;
    float dy = abs(qv.y - (archY + tergalBeak - 0.022 * transSuture + growthTerrace)) - 0.024;

    float dValve = smax(max(dx, dz), dy, 0.010);
    float rOrifice = length(vec2(q.x * 1.06, q.z * 0.94));
    dValve = max(dValve, rOrifice - 0.345);

    float dBest = dValve;
    float matBest = MAT_OPERCULUM;
    // Aux encodes suture darkening + growth-groove contrast + subtle scutum/tergum tint!
    float auxBest = clamp(transSuture * 0.85 + (0.5 - 0.5 * gWave) * 0.42, 0.0, 1.0);

    // Thin, finely ruffled dark plum-burgundy membranous tergoscutal mantle flaps
    // (replaces thick smooth sausage shapes with delicate ruffled organic tissue!)
    float lipLen = valveLenZ * 0.86;
    float zLipNorm = clamp(qv.z / lipLen, -1.0, 1.0);
    float ruffleX = 0.006 * sin(qv.z * 58.0 + op * 3.0) + 0.003 * sin(qv.z * 115.0);
    float ruffleY = 0.005 * cos(qv.z * 48.0);
    vec3 qm = qv - vec3(slitGap + 0.008 + ruffleX, archY + 0.020 + ruffleY, 0.0);
    // Thin vertical ribbon membrane hugging the parted opercular margin!
    float dLip = sdEllipsoid(qm, vec3(0.011, 0.024, lipLen));
    dLip = max(dLip, rOrifice - 0.325);

    if (dLip < dBest) {
        dBest = dLip;
        matBest = MAT_MANTLE;
        auxBest = clamp(smoothstep(-0.006, 0.024, qm.y) * 0.70 + (0.5 + 0.5 * sin(qv.z * 58.0)) * 0.30, 0.0, 1.0);
    }

    return vec3(dBest * 0.80, matBest, auxBest);
}

// -----------------------------------------------------------------------------
// 4. Gracefully Sweeping, Jointed, Feathery Biramous Cirri Plumes!
//    Silky trigonometric arc with crisp chestnut-mahogany podomere joints & fine setae!
// -----------------------------------------------------------------------------
vec3 cirrusCurve(float u, float spread, float tierLen, float tierX0, float tierZ0, float curl, float fanWave) {
    vec2 dirXZ = vec2(sin(spread), cos(spread));
    float totalAng = mix(1.66, 2.65, clamp(curl, 0.0, 1.2));
    float th = u * totalAng;
    float Rarc = 0.305 * tierLen;
    float spiral = 1.0 - 0.24 * u * u;
    float rOut = Rarc * (1.0 - cos(th)) * (1.0 + 0.32 * u) * spiral;
    float yArc = Rarc * 1.18 * sin(th) + 0.11 * tierLen * u * (1.0 - 0.45 * curl * u);
    float wave = fanWave * u * u;
    return vec3(
        tierX0 + dirXZ.x * rOut,
        BARN_H * 0.66 + yArc,
        tierZ0 + dirXZ.y * rOut + wave
    );
}

vec3 sdCirralFan(vec3 p) {
    vec3 q = p - BARN_BASE;
    float fanBound = length(q - vec3(0.0, BARN_H + 0.22, 0.14)) - 0.72;
    if (fanBound > 0.08) {
        return vec3(fanBound, MAT_CIRRUS, 0.0);
    }

    float castAmt = cirralCast();
    float ph = feedPhase();
    float fanWave = sin(TAU * (ph - 0.25)) * 0.048;

    vec3 qa = vec3(abs(q.x), q.y, q.z);
    float sideSign = (q.x >= 0.0) ? 1.0 : -1.0;

    float dBest = 1e5;
    float matBest = MAT_CIRRUS;
    float auxBest = 0.0;

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float spread  = mix(0.14, 0.88, fi / 4.0) * (0.72 + 0.28 * castAmt);
        float tierLen = mix(1.08, 0.68, fi / 4.0) * (0.36 + 0.66 * castAmt);
        float tierZ0  = mix(-0.085, 0.045, fi / 4.0);
        float tierX0  = mix(0.022, 0.056, fi / 4.0);
        float curl    = mix(1.15, 0.18, clamp(castAmt, 0.0, 1.0)) + 0.05 * sin(TAU * ph + fi * 0.45 * sideSign);

        vec3 c0 = cirrusCurve(0.000, spread, tierLen, tierX0, tierZ0, curl, fanWave);
        vec3 c1 = cirrusCurve(0.167, spread, tierLen, tierX0, tierZ0, curl, fanWave);
        vec3 c2 = cirrusCurve(0.333, spread, tierLen, tierX0, tierZ0, curl, fanWave);
        vec3 c3 = cirrusCurve(0.500, spread, tierLen, tierX0, tierZ0, curl, fanWave);
        vec3 c4 = cirrusCurve(0.667, spread, tierLen, tierX0, tierZ0, curl, fanWave);
        vec3 c5 = cirrusCurve(0.833, spread, tierLen, tierX0, tierZ0, curl, fanWave);
        vec3 c6 = cirrusCurve(1.000, spread, tierLen, tierX0, tierZ0, curl, fanWave);

        vec3 cMid = 0.5 * (c1 + c5);
        if (length(qa - cMid) > 0.38 * tierLen + 0.12) continue;

        vec2 s0 = sdCapsuleT(qa, c0, c1, 0.0148, 0.0124);
        vec2 s1 = sdCapsuleT(qa, c1, c2, 0.0124, 0.0102);
        vec2 s2 = sdCapsuleT(qa, c2, c3, 0.0102, 0.0082);
        vec2 s3 = sdCapsuleT(qa, c3, c4, 0.0082, 0.0062);
        vec2 s4 = sdCapsuleT(qa, c4, c5, 0.0062, 0.0042);
        vec2 s5 = sdCapsuleT(qa, c5, c6, 0.0042, 0.0020);

        float kJ = 0.0042;
        float dShaft = smin(smin(smin(s0.x, s1.x, kJ), smin(s2.x, s3.x, kJ), kJ), smin(s4.x, s5.x, kJ), kJ);

        float tHit = s0.y * 0.167;
        vec3 spinePt = mix(c0, c1, s0.y);
        vec3 spineTan = normalize(c1 - c0);
        float dRaw = s0.x;
        if (s1.x < dRaw) { dRaw = s1.x; tHit = 0.167 + s1.y * 0.167; spinePt = mix(c1, c2, s1.y); spineTan = normalize(c2 - c1); }
        if (s2.x < dRaw) { dRaw = s2.x; tHit = 0.333 + s2.y * 0.167; spinePt = mix(c2, c3, s2.y); spineTan = normalize(c3 - c2); }
        if (s3.x < dRaw) { dRaw = s3.x; tHit = 0.500 + s3.y * 0.167; spinePt = mix(c3, c4, s3.y); spineTan = normalize(c4 - c3); }
        if (s4.x < dRaw) { dRaw = s4.x; tHit = 0.667 + s4.y * 0.167; spinePt = mix(c4, c5, s4.y); spineTan = normalize(c5 - c4); }
        if (s5.x < dRaw) { dRaw = s5.x; tHit = 0.833 + s5.y * 0.167; spinePt = mix(c5, c6, s5.y); spineTan = normalize(c6 - c5); }

        // Crisp articulated chitinous podomere joint annuli (16 segments per cirrus)
        float segRing = pow(0.5 + 0.5 * cos(tHit * 16.0 * TAU), 5.0);
        dShaft -= 0.0018 * segRing * (1.0 - 0.55 * tHit);

        if (dShaft < dBest) {
            dBest = dShaft;
            matBest = MAT_CIRRUS;
            // Pack joint ring cleanly into aux so dark-mahogany joint bands read sharply!
            auxBest = clamp(segRing * 0.70 + tHit * 0.30, 0.0, 1.0);
        }

        // Ultra-delicate forward-swept translucent golden setae plume along concave inner edge
        if (tHit > 0.14 && tHit < 0.96 && dRaw < 0.072) {
            vec2 dirXZ = vec2(sin(spread), cos(spread));
            vec3 sideVec = normalize(vec3(dirXZ.y, 0.0, -dirXZ.x));
            vec3 concaveDir = normalize(cross(spineTan, sideVec));
            if (dot(concaveDir, vec3(dirXZ.x * 0.4, -0.7, dirXZ.y * 0.6)) < 0.0) {
                concaveDir = -concaveDir;
            }

            vec3 rel = qa - spinePt;
            float inProj  = dot(rel, concaveDir);
            float latProj = abs(dot(rel, sideVec));
            float setaLen = 0.056 * tierLen * sin(clamp((tHit - 0.12) / 0.86, 0.0, 1.0) * PI);

            if (inProj > -0.002 && inProj < setaLen + 0.010 && latProj < setaLen * 0.72) {
                float uSeta = clamp(inProj / max(setaLen, 0.01), 0.0, 1.0);
                float vDist = abs(latProj - inProj * 0.36);
                // Smooth silky forward-angled comb aligned with podomere joints
                float combWave = abs(sin((tHit * 28.0 - inProj * 11.0) * PI));
                float combGap = combWave * (0.0062 * tierLen);
                float setaR = mix(0.0021, 0.0010, uSeta);

                float dSeta = length(vec2(vDist, combGap)) - setaR;
                dSeta = smax(dSeta, max(-inProj, inProj - setaLen), 0.003);

                if (dSeta < dBest) {
                    dBest = dSeta;
                    matBest = MAT_SETAE;
                    auxBest = uSeta;
                }
            }
        }
    }

    return vec3(dBest * 0.60, matBest, auxBest);
}

// -----------------------------------------------------------------------------
// Complete Hero Specimen SDF
// -----------------------------------------------------------------------------
vec3 mapHeroFull(vec3 p) {
    float dRock = sdLedgeRock(p);
    vec3 wall = sdBarnacleWall(p);
    float dRockWall = smin(dRock, wall.x, 0.016);
    vec3 best = (wall.x < dRock + 0.002)
        ? vec3(dRockWall, wall.y, wall.z)
        : vec3(dRockWall, MAT_ROCK, clamp(1.0 - abs(dRock - wall.x) * 14.0, 0.0, 1.0));

    vec3 op = sdOperculumAndMantle(p);
    if (op.x < best.x) best = op;

    vec3 cir = sdCirralFan(p);
    if (cir.x < best.x) best = cir;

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
    const float h = 0.00046;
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
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        t += clamp(h, 0.015, 0.10);
        if (res < 0.01 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.008 + 0.032 * float(i * i) / 25.0;
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.14, 1.0);
}

// -----------------------------------------------------------------------------
// Oceanic Tidepool Studio Lighting & PBR Shading
// -----------------------------------------------------------------------------
vec3 evalEnv(vec3 rd, int lightMode) {
    float y = clamp(rd.y, -1.0, 1.0);
    vec3 lowCol  = vec3(0.024, 0.042, 0.060);
    vec3 midCol  = vec3(0.056, 0.094, 0.128);
    vec3 highCol = vec3(0.118, 0.178, 0.226);

    if (lightMode == 1) {
        lowCol  = vec3(0.054);
        midCol  = vec3(0.122);
        highCol = vec3(0.214);
    } else if (lightMode == 2) {
        lowCol  = vec3(0.022, 0.036, 0.052);
        midCol  = vec3(0.050, 0.080, 0.108);
        highCol = vec3(0.102, 0.146, 0.184);
    } else if (lightMode == 3) {
        lowCol  = vec3(0.028, 0.050, 0.072);
        midCol  = vec3(0.072, 0.122, 0.160);
        highCol = vec3(0.155, 0.220, 0.268);
    }

    vec3 env = mix(lowCol, midCol, smoothstep(-0.25, 0.22, y));
    env = mix(env, highCol, smoothstep(0.20, 0.85, y));

    vec3 keyDir = (lightMode == 2) ? normalize(vec3(-0.92, 0.20,  0.34))
                : (lightMode == 3) ? normalize(vec3( 0.08, 0.34, -0.94))
                :                    normalize(vec3(-0.56, 0.66,  0.49));
    vec3 fillDir = normalize(vec3(0.76, 0.48, 0.44));
    vec3 rimDir  = normalize(vec3(0.16, 0.42, -0.89));

    vec3 keyTint  = (lightMode == 1) ? vec3(1.0) : vec3(1.05, 0.99, 0.89);
    vec3 fillTint = (lightMode == 1) ? vec3(0.84) : vec3(0.68, 0.90, 1.08);
    vec3 rimTint  = (lightMode == 1) ? vec3(0.95) : vec3(0.96, 1.02, 1.08);

    env += smoothstep(0.84, 0.97, dot(rd, keyDir))  * 0.90 * keyTint;
    env += smoothstep(0.76, 0.95, dot(rd, fillDir)) * 0.36 * fillTint;
    env += smoothstep(0.84, 0.97, dot(rd, rimDir))  * ((lightMode == 3) ? 1.35 : 0.68) * rimTint;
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
        float wrap = clamp((dot(N, L) + 0.56) / 1.56, 0.0, 1.0);
        float back = clamp(dot(V, -L) * 0.5 + 0.5, 0.0, 1.0);
        back = back * back * sqrt(back);
        outCol += sssTint * sssAmt * (wrap * 0.44 + back * 0.94) * lightCol;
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
        // ~2.5x Macro looking right into the 4-plate hinged operculum (terraced scuta,
        // beaked terga, S-curved tergoscutal suture, ruffled burgundy mantle) & cirri!
        ro = vec3(-0.36, 1.44, 0.92);
        ta = vec3( 0.00, 0.72, 0.04);
        focal = 2.18;
    } else {
        ro = vec3(-0.46, 1.76, 2.08);
        ta = vec3( 0.00, 0.56, 0.06);
        focal = 1.85;
    }

    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    vec3 rd = normalize(cu * uv.x + cv * uv.y + cw * focal);

    float t = 0.0;
    float tPrev = 0.0;
    float tMax = 12.0;
    bool hit = false;

    for (int i = 0; i < 175; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        float hitEps = 0.00036 * (1.0 + t * 0.22);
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
        t += clamp(d * 0.56, 0.00018, 0.20);
        if (t > tMax) break;
    }

    vec3 col = evalEnv(rd, uLightMode) * 0.80;

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 hInfo = mapHeroFull(p);
        float dHero = hInfo.x;
        float dFloor = mapFloor(p);
        bool isFloor = (dFloor <= dHero + 0.0012);

        vec3 N = isFloor ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;
        float matId = isFloor ? MAT_BENCH : hInfo.y;
        float aux   = isFloor ? 0.0 : hInfo.z;

        // Subtle shading-only mineral micro-bump on the dark intertidal basalt rock
        // (gives crisp realistic stone texture with ZERO raymarch contour stepping!)
        if (matId == MAT_ROCK) {
            float e = 0.006;
            float b0 = fbm3(p * 14.0);
            vec3 gB = vec3(
                fbm3((p + vec3(e, 0.0, 0.0)) * 14.0) - b0,
                fbm3((p + vec3(0.0, e, 0.0)) * 14.0) - b0,
                fbm3((p + vec3(0.0, 0.0, e)) * 14.0) - b0
            ) / e;
            N = normalize(N - gB * 0.032);
        }

        vec3 albedo = vec3(0.45);
        float rough = 0.55;
        vec3 F0 = vec3(0.04);
        float clearcoat = 0.0;
        float ccRough = 0.18;
        float sssAmt = 0.0;
        vec3 sssTint = vec3(0.0);

        if (matId == MAT_BENCH) {
            float grain = fbm3(p * 10.0);
            float rad = smoothstep(4.2, 0.4, length(p.xz));
            albedo = mix(vec3(0.036, 0.050, 0.064), vec3(0.078, 0.102, 0.124), rad) * (0.94 + 0.12 * grain);
            rough = 0.80 + 0.08 * grain;
            F0 = vec3(0.026);
        } else if (matId == MAT_ROCK) {
            float f1 = fbm3(p * 5.0 + vec3(3.7, 1.4, 5.2));
            float f2 = noise3(p * 42.0);
            float f3 = noise3(p * 96.0);
            vec3 rockDark = vec3(0.028, 0.035, 0.044);
            vec3 rockMid  = vec3(0.066, 0.076, 0.088);
            vec3 oliveBio = vec3(0.048, 0.074, 0.044);
            albedo = mix(rockDark, rockMid, f1);
            albedo = mix(albedo, oliveBio, aux * 0.48);
            albedo *= (0.86 + 0.24 * f2) * (0.92 + 0.16 * f3);
            rough = mix(0.68, 0.88, f1);
            F0 = vec3(0.032);
        } else if (matId == MAT_WALL) {
            // Rich Megabalanus striped dusty-rose, plum-violet & weathered bone-ivory mural plates!
            vec3 q = p - BARN_BASE;
            float ang = atan(q.z, q.x);
            float yNorm = clamp(q.y / BARN_H, 0.0, 1.0);
            float gran = fbm3(p * 30.0);
            float stripe = 0.5 + 0.5 * cos(ang * 24.0 + sin(ang * 6.0) * 1.3);
            vec3 chalkIvory  = vec3(0.58, 0.52, 0.48);
            vec3 dustyRose   = vec3(0.36, 0.15, 0.19);
            vec3 plumViolet  = vec3(0.22, 0.10, 0.17);
            vec3 pariesCol   = mix(chalkIvory, mix(dustyRose, plumViolet, 0.35 + 0.35 * yNorm), stripe * 0.72);
            vec3 radiusCol   = vec3(0.48, 0.42, 0.44);
            albedo = mix(pariesCol, radiusCol, clamp(aux * 0.72, 0.0, 0.85));
            albedo = mix(vec3(0.20, 0.19, 0.15), albedo, smoothstep(0.0, 0.25, yNorm));
            albedo *= (0.84 + 0.26 * gran);
            rough = mix(0.72, 0.52, aux);
            F0 = vec3(0.036);
            clearcoat = 0.08;
            ccRough = 0.26;
            sssAmt = 0.08;
            sssTint = vec3(0.68, 0.46, 0.46);
        } else if (matId == MAT_OPERCULUM) {
            // Sculpted terraced scuta & terga: warm antique ivory-ochre with deep sepia growth grooves!
            float gran = noise3(p * 58.0);
            vec3 valveLight  = vec3(0.62, 0.54, 0.40);
            vec3 valveGroove = vec3(0.18, 0.12, 0.085);
            albedo = mix(valveLight, valveGroove, clamp(aux * 0.85, 0.0, 0.88)) * (0.88 + 0.20 * gran);
            rough = mix(0.46, 0.76, aux);
            F0 = vec3(0.042);
            clearcoat = 0.14;
            ccRough = 0.22;
            sssAmt = 0.12;
            sssTint = vec3(0.72, 0.56, 0.38);
        } else if (matId == MAT_MANTLE) {
            // Thin ruffled dark wine-plum tergoscutal mantle flaps with warm burnt-amber rim!
            vec3 deepWine = vec3(0.14, 0.028, 0.054);
            vec3 burntRim = vec3(0.46, 0.18, 0.085);
            albedo = mix(deepWine, burntRim, smoothstep(0.35, 0.92, aux));
            rough = 0.44;
            F0 = vec3(0.040);
            clearcoat = 0.24;
            ccRough = 0.18;
            sssAmt = 0.32;
            sssTint = vec3(0.66, 0.15, 0.18);
        } else if (matId == MAT_CIRRUS) {
            // Jointed biramous chitinous cirri: translucent chestnut-amber with dark mahogany joint rings!
            float band = smoothstep(0.54, 0.90, aux);
            vec3 amberShaft = vec3(0.50, 0.24, 0.065);
            vec3 darkJoint  = vec3(0.11, 0.04, 0.020);
            vec3 tipGold    = vec3(0.78, 0.48, 0.15);
            albedo = mix(amberShaft, tipGold, clamp(aux * 0.75, 0.0, 1.0));
            albedo = mix(albedo, darkJoint, band * 0.74);
            rough = 0.26;
            F0 = vec3(0.052);
            clearcoat = 0.38;
            ccRough = 0.12;
            sssAmt = 0.58;
            sssTint = vec3(0.94, 0.56, 0.16);
        } else {
            // MAT_SETAE: Delicate translucent honey-gold plankton-capture bristles
            albedo = mix(vec3(0.64, 0.38, 0.12), vec3(0.90, 0.68, 0.30), aux);
            rough = 0.28;
            F0 = vec3(0.048);
            clearcoat = 0.28;
            ccRough = 0.14;
            sssAmt = 0.80;
            sssTint = vec3(1.00, 0.74, 0.28);
        }

        if (uLightMode == 1) {
            float gLum = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(gLum);
            sssTint = vec3(gLum * 0.85);
            sssAmt *= 0.26;
        }

        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.56, 0.66,  0.49));
            fillDir = normalize(vec3( 0.76, 0.48,  0.44));
            rimDir  = normalize(vec3( 0.16, 0.42, -0.89));
            keyCol  = vec3(2.80);
            fillCol = vec3(0.72);
            rimCol  = vec3(1.12);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.20,  0.34));
            fillDir = normalize(vec3( 0.78, 0.34,  0.52));
            rimDir  = normalize(vec3( 0.16, 0.30, -0.94));
            keyCol  = vec3(3.35, 2.98, 2.48);
            fillCol = vec3(0.44, 0.60, 0.76);
            rimCol  = vec3(1.08, 1.15, 1.25);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3( 0.08, 0.34, -0.94));
            fillDir = normalize(vec3(-0.52, 0.56,  0.64));
            rimDir  = normalize(vec3(-0.38, 0.36, -0.85));
            keyCol  = vec3(3.85, 3.55, 2.98);
            fillCol = vec3(0.52, 0.72, 0.92);
            rimCol  = vec3(1.90, 1.64, 1.22);
        } else {
            keyDir  = normalize(vec3(-0.56, 0.66,  0.49));
            fillDir = normalize(vec3( 0.76, 0.48,  0.44));
            rimDir  = normalize(vec3( 0.16, 0.42, -0.89));
            keyCol  = vec3(3.05, 2.88, 2.58);
            fillCol = vec3(0.56, 0.80, 1.00);
            rimCol  = vec3(1.36, 1.30, 1.20);
        }

        float sh = calcSoftShadow(p + N * 0.010, keyDir, 3.2, 12.0);
        float ao = calcAO(p, N);

        vec3 lit = vec3(0.0);
        lit += shadeLight(N, V, keyDir,  keyCol * mix(0.14, 1.0, sh), albedo, rough, F0, sssAmt, sssTint, clearcoat, ccRough);
        lit += shadeLight(N, V, fillDir, fillCol * ao, albedo, rough, F0, sssAmt * 0.45, sssTint, clearcoat * 0.5, ccRough);
        lit += shadeLight(N, V, rimDir,  rimCol * (0.45 + 0.55 * ao), albedo, rough, F0, sssAmt * 1.10, sssTint, clearcoat, ccRough);

        vec3 R = reflect(-V, N);
        vec3 envDiff = evalEnv(N, uLightMode);
        vec3 envSpec = evalEnv(R, uLightMode);
        vec3 Fv = F_Schlick(max(dot(N, V), 0.0), F0);
        lit += (1.0 - Fv) * albedo * envDiff * 0.38 * ao;
        lit += Fv * envSpec * (1.0 - rough * 0.78) * 0.44 * ao;

        float fog = 1.0 - exp(-0.022 * t * t);
        col = mix(lit, evalEnv(rd, uLightMode) * 0.80, clamp(fog, 0.0, 0.86));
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
