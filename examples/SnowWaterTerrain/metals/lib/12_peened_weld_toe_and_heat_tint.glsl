#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI     = 3.14159265359;
const float TAU    = 6.28318530718;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities (Hoskins hash-without-sine)
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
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
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(11.3, 7.1);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Operations (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// -----------------------------------------------------------------------------
// T-Joint Geometry Constants
// Horizontal base plate + Vertical upright web plate + TIG Fillet Weld + Peened Toes
// -----------------------------------------------------------------------------
const float BASE_H   = 0.13;   // top surface of horizontal base plate
const float WEB_Z    = -0.18;  // centerline z of vertical web plate
const float WEB_HT   = 0.068;  // half thickness of vertical web (front face at z = -0.112)
const float WEB_FACE = WEB_Z + WEB_HT; // -0.112
const float WELD_X   = 0.66;   // half length of weld bead along x
const float LEG_LEN  = 0.185;  // fillet weld leg length

// Subtle yaw so 3/4 camera looks dynamically down the fillet weld & peened toe
vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(0.14) * q.xz;
    return q;
}

vec3 dirToLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(0.14) * q.xz;
    return q;
}

vec3 dirFromLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(-0.14) * q.xz;
    return q;
}

// Local weld toe wave offset along x (hand-fed TIG puddle edge undulation)
float weldToeWobble(float x) {
    return 0.008 * sin(x * 8.5 + 0.6)
         + 0.004 * sin(x * 23.0 - 1.2)
         + 0.006 * (noise2(vec2(x * 6.0, 2.3)) - 0.5);
}

// Evaluate overlapping hemispherical needle-peening dimples along a weld toe strip
// uv.x = along weld x, uv.y = conformal arc coordinate across the toe centerline
// Returns vec3(signedDisplacement, dimpleMask, rimMask)
vec3 evalPeenTrack(vec2 uv, float trackHalfW, float seedOff) {
    float stripEnv = smoothstep(trackHalfW + 0.020, trackHalfW * 0.42, abs(uv.y));
    if (stripEnv <= 0.001) return vec3(0.0);

    // Primary overlapping hemispherical UIT / needle-peen pin strikes (3x3 Worley)
    float scaleA = 38.0;
    vec2 pA = uv * scaleA + vec2(seedOff, 0.0);
    vec2 iA = floor(pA);
    vec2 fA = pA - iA;

    float minBowl = 1.0;
    float rimSum = 0.0;
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = iA + g;
            vec2 rnd = hash22(cell + vec2(seedOff * 7.3, 13.1));
            vec2 centerWorld = (cell + vec2(0.15 + 0.70 * rnd.x, 0.18 + 0.64 * rnd.y)) / scaleA;
            if (abs(centerWorld.y) > trackHalfW * 0.82) continue;

            vec2 diff = g + vec2(0.15 + 0.70 * rnd.x, 0.18 + 0.64 * rnd.y) - fA;
            float r2 = dot(diff, diff);
            float rad = mix(0.60, 0.90, hash12(cell + vec2(3.7, 9.2)));
            float nr = sqrt(r2) / rad;
            if (nr < 1.0) {
                float bowl = 1.0 - nr * nr;
                minBowl = min(minBowl, 1.0 - bowl);
            }
            float lip = exp(-15.0 * (nr - 0.96) * (nr - 0.96)) * 0.25;
            rimSum = max(rimSum, lip);
        }
    }

    // Secondary finer overlapping needle strikes for realistic hammered work-hardened texture
    float scaleB = 64.0;
    vec2 pB = uv * scaleB + vec2(seedOff + 19.4, 5.2);
    vec2 iB = floor(pB);
    vec2 fB = pB - iB;
    float fineBowl = 0.0;
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = iB + g;
            vec2 rnd = hash22(cell + vec2(41.2, 17.8));
            vec2 diff = g + 0.16 + 0.68 * rnd - fB;
            float nr = length(diff) / 0.76;
            if (nr < 1.0) {
                fineBowl = max(fineBowl, 1.0 - nr * nr);
            }
        }
    }

    float depthA = 1.0 - minBowl;
    float totalDepth = max(depthA, fineBowl * 0.48);

    // Continuous concave UIT groove + individual spherical pin dimples + subtle displaced edge lip
    float grooveProfile = smoothstep(trackHalfW + 0.008, 0.0, abs(uv.y));
    float edgeLip = exp(-pow((abs(uv.y) - trackHalfW * 0.94) / 0.013, 2.0)) * 0.0038;
    float disp = (-0.0072 * grooveProfile - 0.0068 * totalDepth) * stripEnv + edgeLip + rimSum * 0.0028 * stripEnv;
    float dimpleMask = clamp((totalDepth * 0.80 + grooveProfile * 0.55) * stripEnv, 0.0, 1.0);
    float rimMask = clamp((rimSum + edgeLip * 130.0) * stripEnv, 0.0, 1.0);
    return vec3(disp, dimpleMask, rimMask);
}

// Conformal across-toe coordinate for lower and upper peened weld toes
float getLowerToeArc(vec3 p, float lowerToeZ) {
    // Wraps smoothly from horizontal base plate (+z) onto angled fillet skirt (+y)
    return (p.z - lowerToeZ) - max(p.y - BASE_H, 0.0) * 0.85;
}

float getUpperToeArc(vec3 p, float upperToeY) {
    // Wraps smoothly from vertical web (+y) onto angled fillet skirt (+z)
    return (p.y - upperToeY) - max(p.z - WEB_FACE, 0.0) * 0.85;
}

// TIG "stack of dimes" crescent ripple height along the fillet weld crown
// Includes organic hand-fed puddle spacing jitter + concentric stop crater at +WELD_X
float evalWeldRipples(vec3 p) {
    float dy = p.y - BASE_H;
    float dz = p.z - WEB_FACE;
    float s = (dz - dy) / max(LEG_LEN, 0.01);

    // Organic hand-fed TIG torch travel jitter (breaks uniform accordion look!)
    float xWarp = p.x + 0.011 * sin(p.x * 6.8 + 0.4) + 0.008 * (noise2(vec2(p.x * 5.2, 1.9)) - 0.5);
    float puddleCurve = 0.038 * s * s;
    float rippleCoord = (xWarp - puddleCurve) * 21.5;
    float idx = floor(rippleCoord);
    float fracR = rippleCoord - idx;
    float dabRand = hash12(vec2(idx, 7.31));

    // Asymmetric solidification freeze ridge: crisp trailing crest, smooth fused puddle face
    float crest = smoothstep(0.0, 0.32, fracR) * (1.0 - smoothstep(0.32, 1.0, fracR));
    float subRipple = 0.5 + 0.5 * sin(rippleCoord * TAU * 2.0 + 1.1);
    float jitter = mix(0.68, 1.24, dabRand) * (0.85 + 0.30 * noise2(vec2(idx * 0.73, s * 3.5)));

    // Subtle raised weld centerline spine + end taper
    float spine = exp(-5.0 * s * s) * 0.0052;
    float amp = 0.0078 * jitter;
    float endTaper = smoothstep(WELD_X + 0.01, WELD_X - 0.075, abs(p.x));

    // Authentic recessed TIG stop crater with concentric freeze rings near x = +WELD_X - 0.045
    float rCrater = length(vec2((p.x - (WELD_X - 0.055)) * 1.1, s * 0.14));
    float craterDip = -0.014 * smoothstep(0.068, 0.010, rCrater)
                    + 0.0022 * sin(rCrater * 145.0) * smoothstep(0.072, 0.018, rCrater);

    return (crest * amp + subRipple * 0.0016 + spine) * (1.0 - smoothstep(0.66, 0.98, abs(s))) * endTaper + craterDip;
}

// Returns vec3(dist, baseMatId, peenBlend)
// baseMatId: 1 = base plate, 2 = vertical web, 3 = TIG weld bead
vec3 mapHeroInfo(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Horizontal Stainless Steel Base Flange Plate (y = 0.0 .. BASE_H)
    vec3 pBase = p - vec3(0.0, BASE_H * 0.5, 0.14);
    float dBase = sdRoundBox(pBase, vec3(0.78, BASE_H * 0.5 - 0.011, 0.58), 0.011);
    vec2 h1 = vec2(abs(p.x) - 0.56, p.z - 0.50);
    float dHole = length(h1) - 0.062;
    float dCountersink = (length(h1) - (0.088 - (BASE_H - p.y))) * 0.70710678;
    float dBoltHole = max(min(dHole, dCountersink), -p.y - 0.02);
    dBase = smax(dBase, -dBoltHole, 0.004);
    dBase = max(dBase, -p.y);

    // 2. Upright Vertical Web Plate (standing along z = WEB_Z, y = 0.0 .. 0.80)
    vec3 pWeb = p - vec3(0.0, 0.40, WEB_Z);
    float dWeb = sdRoundBox(pWeb, vec3(0.70, 0.40 - 0.011, WEB_HT - 0.009), 0.009);
    float webCorner = (abs(p.x) + p.y - 1.32) * 0.70710678;
    dWeb = smax(dWeb, webCorner, 0.015);
    dWeb = max(dWeb, -p.y);

    // 3. TIG Fillet Weld Bead along the inside corner (with realistic tapered start/stop tails!)
    float dy = p.y - BASE_H;
    float dz = p.z - WEB_FACE;
    float wob = weldToeWobble(p.x);
    // Smooth tapered fillet weld start/stop run-in and crater tail (no blunt sausage end!)
    float endShape = smoothstep(WELD_X + 0.025, WELD_X - 0.11, abs(p.x));
    float leg = LEG_LEN * mix(0.58, 1.0, endShape) + wob * endShape;

    float dDiag = (dy + dz - leg) * 0.70710678;
    float crossS = (dz - dy) / max(leg, 0.01);
    float crownBulge = 0.024 * max(1.0 - crossS * crossS, 0.0) * mix(0.35, 1.0, endShape);
    float dWeldX = abs(p.x) - (WELD_X - 0.028);
    float dWeldRaw = max(dDiag - crownBulge, max(-dy - 0.02, -dz - 0.02));
    dWeldRaw = length(max(vec2(dWeldRaw, dWeldX), 0.0)) + min(max(dWeldRaw, dWeldX), 0.0) - 0.020;

    if (dWeldRaw < 0.055 && dy > -0.01 && dz > -0.01) {
        dWeldRaw -= evalWeldRipples(p);
    }

    // 4. Conformal Peened Weld Toe Grooves (Lower toe + Upper toe)
    float lowerToeZ = WEB_FACE + leg + 0.004;
    float upperToeY = BASE_H + leg + 0.004;
    float trackHW = mix(0.040, 0.052, clamp(uOpen, 0.0, 1.0));

    float dPeenDisp = 0.0;
    float peenBlend = 0.0;
    float xInWeld = smoothstep(WELD_X + 0.02, WELD_X - 0.05, abs(p.x));

    if (xInWeld > 0.001) {
        // Lower toe conformal neighborhood
        float distLowerCenter = length(vec2(p.z - lowerToeZ, p.y - BASE_H));
        if (distLowerCenter < trackHW + 0.048) {
            float arcL = getLowerToeArc(p, lowerToeZ);
            vec3 ptL = evalPeenTrack(vec2(p.x, arcL), trackHW, 1.7);
            float envL = smoothstep(trackHW + 0.046, trackHW * 0.5, distLowerCenter);
            dPeenDisp += ptL.x * xInWeld * envL;
            peenBlend = max(peenBlend, ptL.y * xInWeld * envL);
        }
        // Upper toe conformal neighborhood
        float distUpperCenter = length(vec2(p.y - upperToeY, p.z - WEB_FACE));
        if (distUpperCenter < trackHW + 0.048) {
            float arcU = getUpperToeArc(p, upperToeY);
            vec3 ptU = evalPeenTrack(vec2(p.x, arcU), trackHW, 9.3);
            float envU = smoothstep(trackHW + 0.046, trackHW * 0.5, distUpperCenter);
            dPeenDisp += ptU.x * xInWeld * envU;
            peenBlend = max(peenBlend, ptU.y * xInWeld * envU);
        }
    }

    float dPlates = smin(dBase, dWeb, 0.014);
    float dJoint  = smin(dPlates, dWeldRaw, 0.015);
    float dHero   = dJoint - dPeenDisp;

    float baseMat = (dBase <= dWeb) ? 1.0 : 2.0;
    if (dWeldRaw < dPlates + 0.006 && dy > -0.004 && dz > -0.004 && abs(p.x) < WELD_X + 0.02) {
        baseMat = 3.0;
    }

    return vec3(dHero, baseMat, clamp(peenBlend, 0.0, 1.0));
}

float mapHero(vec3 p) {
    return mapHeroInfo(p).x;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-sign tetrahedral normal (Prompt Rule H.2)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.0006;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Hero-only soft shadow (Prompt Rule H.4)
float softShadowHero(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.002 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.044 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.15 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
// Physical Thin-Film Chromium/Iron Oxide Interference (HAZ Heat Tint)
// Straw -> Amber -> Vivid Magenta-Violet -> Deep Cobalt Blue -> Peacock Cyan -> Raw Stainless
// -----------------------------------------------------------------------------
vec3 evalHeatTintF0(float distFromToe, float xCoord, float NdotV, vec3 baseSteelF0, out float oxideStrength) {
    float thermalMod = 0.024 * (fbm2(vec2(xCoord * 4.5, distFromToe * 3.8 + 1.4)) - 0.5)
                     + 0.009 * sin(xCoord * 23.0);
    float dEff = max(distFromToe + thermalMod, 0.0);

    float endFade = smoothstep(WELD_X + 0.16, WELD_X - 0.05, abs(xCoord));
    float hazEnv = exp(-pow(dEff / 0.28, 1.85)) * endFade;
    oxideStrength = clamp(hazEnv, 0.0, 1.0);

    // Thin-film Airy interference phase shift for view-dependent iridescence
    float nOx = 2.25;
    float sinT2 = max(1.0 - NdotV * NdotV, 0.0) / (nOx * nOx);
    float cosT = sqrt(max(1.0 - sinT2, 0.06));
    float dOxNm = mix(35.0, 272.0, exp(-dEff * 3.9));
    float opd = 2.0 * nOx * dOxNm * cosT;
    const vec3 lambda = vec3(645.0, 532.0, 458.0);
    vec3 interf = 0.5 + 0.5 * cos(TAU * opd / lambda + vec3(PI));

    // Rich calibrated stainless-steel temper color progression
    float bandT = clamp(dEff / 0.34, 0.0, 1.0);
    vec3 cStraw  = vec3(0.84, 0.58, 0.22);
    vec3 cAmber  = vec3(0.74, 0.34, 0.18);
    vec3 cViolet = vec3(0.54, 0.19, 0.58);
    vec3 cCobalt = vec3(0.14, 0.36, 0.80);
    vec3 cCyan   = vec3(0.32, 0.58, 0.68);

    vec3 temperTint = mix(cStraw, cAmber,  smoothstep(0.04, 0.22, bandT));
    temperTint = mix(temperTint, cViolet,  smoothstep(0.20, 0.44, bandT));
    temperTint = mix(temperTint, cCobalt,  smoothstep(0.42, 0.68, bandT));
    temperTint = mix(temperTint, cCyan,    smoothstep(0.66, 0.86, bandT));
    temperTint = mix(temperTint, baseSteelF0, smoothstep(0.82, 1.00, bandT));

    vec3 irid = mix(temperTint, temperTint * (0.64 + 0.68 * interf), 0.42);
    return mix(baseSteelF0, irid, hazEnv * 0.96);
}

// -----------------------------------------------------------------------------
// Studio Environment & GGX Microfacet PBR
// -----------------------------------------------------------------------------
vec3 sampleStudioEnv(vec3 dir, float rough, int lightMode) {
    vec3 d = normalize(dir);
    float y = d.y;

    vec3 botCol = vec3(0.038, 0.042, 0.050);
    vec3 midCol = vec3(0.112, 0.122, 0.142);
    vec3 topCol = vec3(0.26, 0.28, 0.32);

    vec3 env = mix(botCol, midCol, smoothstep(-0.22, 0.16, y));
    env = mix(env, topCol, smoothstep(0.12, 0.84, y));

    float sharp = mix(52.0, 3.5, rough);
    float phase = getPhase();
    float lSweep = sin(TAU * phase) * 0.20;

    vec3 s1 = normalize(vec3(-0.38 + lSweep, 0.78, 0.49));
    vec3 s2 = normalize(vec3( 0.78, 0.44, 0.43 - lSweep * 0.5));
    vec3 s3 = normalize(vec3(-0.14, 0.58, -0.80));

    float b1 = pow(max(dot(d, s1), 0.0), sharp);
    float b2 = pow(max(dot(d, s2), 0.0), sharp * 0.72);
    float b3 = pow(max(dot(d, s3), 0.0), sharp * 0.85);

    float strip = smoothstep(0.88, 0.985, 1.0 - abs(d.y - 0.68)) * smoothstep(0.12, 0.45, 1.0 - abs(d.z - 0.15));

    if (lightMode == 2) {
        vec3 sg = normalize(vec3(0.92, 0.20, 0.34));
        env += vec3(2.40, 2.22, 1.98) * pow(max(dot(d, sg), 0.0), sharp * 0.9);
        env += vec3(0.45, 0.52, 0.62) * b1 * 0.45;
    } else if (lightMode == 3) {
        env += vec3(2.80, 2.90, 3.05) * b3;
        env += vec3(0.55, 0.58, 0.64) * b2 * 0.5;
    } else {
        env += vec3(2.05, 1.96, 1.86) * b1;
        env += vec3(0.84, 0.94, 1.10) * b2;
        env += vec3(1.16, 1.20, 1.30) * b3;
        env += vec3(0.58, 0.62, 0.66) * strip * (1.0 - rough * 0.75);
    }

    if (lightMode == 1) {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

float D_GGX(float NdotH, float alpha) {
    float a2 = alpha * alpha;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_SmithGGX(float NdotV, float NdotL, float roughness) {
    float r = roughness + 1.0;
    float k = (r * r) * 0.125;
    float gv = NdotV / max(NdotV * (1.0 - k) + k, 1e-5);
    float gl = NdotL / max(NdotL * (1.0 - k) + k, 1e-5);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float f = pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
    return F0 + (1.0 - F0) * f;
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 diffCol, vec3 F0, float roughness, float metallic) {
    float NdotL = max(dot(N, L), 0.0);
    if (NdotL <= 0.0) return vec3(0.0);
    float NdotV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NdotH = max(dot(N, H), 0.0);
    float HdotV = max(dot(H, V), 0.0);

    float alpha = max(roughness * roughness, 0.012);
    float D = D_GGX(NdotH, alpha);
    float G = G_SmithGGX(NdotV, NdotL, roughness);
    vec3 F = F_Schlick(HdotV, F0);

    vec3 spec = (D * G * F) / max(4.0 * NdotV * NdotL, 1e-4);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    return (kD * diffCol * INV_PI + spec) * lightCol * NdotL;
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
// Main Render
// -----------------------------------------------------------------------------
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);
    float phase = getPhase();
    float drift = sin(TAU * phase) * 0.065;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // ~2.5x macro close-up looking obliquely along the lower peened weld toe, TIG ripples & HAZ
        ro = vec3(0.68 + drift * 0.4, 0.58, 0.92 - drift * 0.25);
        ta = vec3(-0.04, 0.17, 0.08);
        fov = 2.75;
    } else {
        // Dramatic 3/4 establishing view with generous studio bench margin on all four corners
        ro = vec3(1.52 + drift, 1.54, 2.38 - drift * 0.35);
        ta = vec3(-0.02, 0.24, 0.04);
        fov = 1.88;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    // Raymarching with binary bisection on overshoot
    float t = 0.0;
    float tPrev = 0.0;
    bool hit = false;
    const float hitEps = 0.00045;
    for (int i = 0; i < 160; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < 0.0) {
            float lo = tPrev, hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if (mapScene(ro + rd * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            hit = true;
            break;
        }
        if (d < hitEps) {
            hit = true;
            break;
        }
        tPrev = t;
        t += clamp(d * 0.62, 0.0002, 0.24);
        if (t > 18.0) break;
    }

    vec3 bgCol = sampleStudioEnv(rd, 0.74, uLightMode) * 0.48;
    float vig = 1.0 - 0.24 * dot(uv, uv);
    vec3 col = bgCol * clamp(vig, 0.58, 1.0);

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 hInfo = mapHeroInfo(p);
        float dHero = hInfo.x;
        float baseMat = hInfo.y;
        float peenBlend = hInfo.z;
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;

        float lSweep = sin(TAU * phase) * 0.18;
        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.32 + lSweep, 0.80, 0.50));
            fillDir = normalize(vec3( 0.80, 0.44, 0.40));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.45);
            fillCol = vec3(1.05);
            rimCol  = vec3(1.15);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3( 0.90, 0.20, 0.38));
            fillDir = normalize(vec3(-0.55, 0.72, 0.42));
            rimDir  = normalize(vec3(-0.18, 0.48, -0.85));
            keyCol  = vec3(3.10, 2.90, 2.62);
            fillCol = vec3(0.68, 0.76, 0.86);
            rimCol  = vec3(1.12, 1.16, 1.24);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.16, 0.48, -0.86));
            fillDir = normalize(vec3( 0.74, 0.54, 0.40));
            rimDir  = normalize(vec3(-0.78, 0.42, 0.46));
            keyCol  = vec3(3.15, 3.22, 3.34);
            fillCol = vec3(0.84, 0.82, 0.80);
            rimCol  = vec3(0.96, 1.02, 1.12);
        } else {
            keyDir  = normalize(vec3(-0.32 + lSweep, 0.80, 0.50));
            fillDir = normalize(vec3( 0.80, 0.44, 0.40));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.48, 2.40, 2.32);
            fillCol = vec3(0.92, 1.00, 1.14);
            rimCol  = vec3(1.20, 1.26, 1.36);
        }

        vec3 shOrig = p + N * 0.014;
        float shKey = softShadowHero(shOrig, keyDir, 5.0, 9.0);
        float shFill = softShadowHero(shOrig, fillDir, 5.0, 6.5);
        float ao = calcAO(p, N);

        if (isBench) {
            float g1 = fbm2(p.xz * 4.0 + vec2(3.2, 6.1));
            float g2 = noise2(p.xz * 36.0);
            vec3 benchCol = vec3(0.052, 0.055, 0.061) * mix(0.82, 1.18, g1) * mix(0.92, 1.08, g2);
            float rough = clamp(0.43 + (g1 - 0.5) * 0.12, 0.30, 0.56);
            vec3 F0 = vec3(0.04);

            vec3 lit = evalDirectLight(N, V, keyDir, keyCol * shKey, benchCol, F0, rough, 0.0)
                     + evalDirectLight(N, V, fillDir, fillCol * shFill, benchCol, F0, rough, 0.0)
                     + evalDirectLight(N, V, rimDir, rimCol * (0.35 + 0.65 * shKey), benchCol, F0, rough, 0.0);

            vec3 R = reflect(-V, N);
            vec3 envSpec = sampleStudioEnv(R, rough, uLightMode);
            vec3 envDiff = sampleStudioEnv(N, 0.92, uLightMode);
            vec3 F = F_Schlick(max(dot(N, V), 0.0), F0);
            float prox = smoothstep(0.0, 0.55, dHero);
            lit += benchCol * envDiff * ao * 0.70 + envSpec * F * ao * mix(0.20, 0.54, prox);

            float fog = 1.0 - exp(-0.020 * t * t);
            col = mix(lit, bgCol, clamp(fog, 0.0, 1.0));
        } else {
            vec3 pLoc = toLocal(p);
            vec3 nLoc = normalize(dirToLocal(N));
            float NdotV_macro = max(dot(N, V), 0.02);

            float endShape = smoothstep(WELD_X + 0.025, WELD_X - 0.11, abs(pLoc.x));
            float leg = LEG_LEN * mix(0.58, 1.0, endShape) + weldToeWobble(pLoc.x) * endShape;
            float lowerToeZ = WEB_FACE + leg + 0.004;
            float upperToeY = BASE_H + leg + 0.004;

            vec3 steelF0 = vec3(0.72, 0.74, 0.78);
            vec3 F0 = steelF0;
            vec3 diffCol = vec3(0.085, 0.090, 0.100);
            float rough = 0.27;
            float metallic = 0.95;
            vec3 mN = N;

            if (baseMat < 2.5) {
                // 1 & 2: Brushed stainless steel plates with vivid HAZ thin-film oxide interference
                float brushCoord = (baseMat < 1.5) ? pLoc.z : pLoc.y;
                float brush = noise2(vec2(pLoc.x * 16.0, brushCoord * 240.0)) - 0.5;
                float brushFine = noise2(vec2(pLoc.x * 42.0, brushCoord * 520.0)) - 0.5;
                vec3 brushAxis = (baseMat < 1.5) ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
                mN = normalize(N + dirFromLocal(brushAxis) * (brush * 0.065 + brushFine * 0.035));

                float distToe = (baseMat < 1.5)
                    ? max(pLoc.z - lowerToeZ - 0.018, 0.0)
                    : max(pLoc.y - upperToeY - 0.018, 0.0);

                float weldedSide = (baseMat < 1.5)
                    ? smoothstep(0.45, 0.85, nLoc.y) * smoothstep(WEB_FACE - 0.02, WEB_FACE + 0.06, pLoc.z)
                    : smoothstep(0.45, 0.85, nLoc.z) * smoothstep(BASE_H - 0.02, BASE_H + 0.06, pLoc.y);

                float oxStr = 0.0;
                vec3 hazF0 = evalHeatTintF0(distToe, pLoc.x, NdotV_macro, steelF0, oxStr);
                F0 = mix(steelF0, hazF0, weldedSide);

                // Subtle smoky welding fume halo at the outer HAZ margin
                float soot = exp(-pow((distToe - 0.20) / 0.11, 2.0)) * fbm2(vec2(pLoc.x * 8.0, brushCoord * 12.0)) * weldedSide;
                F0 *= (1.0 - 0.16 * soot);
                rough = clamp(0.25 + 0.06 * brush + 0.08 * oxStr * weldedSide + 0.12 * soot, 0.16, 0.52);
                diffCol = mix(vec3(0.08, 0.085, 0.095), hazF0 * 0.18, oxStr * weldedSide);
                metallic = mix(0.95, 0.84, oxStr * 0.35 * weldedSide);

                // Tiny weld-spatter micro-beads scattered near the toe
                vec2 spCell = floor(vec2(pLoc.x, brushCoord) * 28.0);
                vec2 spF = fract(vec2(pLoc.x, brushCoord) * 28.0);
                vec2 spRnd = hash22(spCell + vec2(5.1, 8.7));
                float spDist = length(spF - (0.2 + 0.6 * spRnd));
                float spMask = smoothstep(0.11, 0.04, spDist)
                             * step(0.86, hash12(spCell + vec2(17.3, 2.1)))
                             * smoothstep(0.26, 0.04, distToe) * weldedSide;
                if (spMask > 0.01) {
                    F0 = mix(F0, vec3(0.38, 0.32, 0.28), spMask);
                    rough = mix(rough, 0.46, spMask);
                }
            } else {
                // 3: TIG Fillet Weld Crown (organic stacked ripples, solidification chevrons & silicate islands)
                float dy = pLoc.y - BASE_H;
                float dz = pLoc.z - WEB_FACE;
                float s = (dz - dy) / max(leg, 0.01);

                float xWarp = pLoc.x + 0.011 * sin(pLoc.x * 6.8 + 0.4) + 0.008 * (noise2(vec2(pLoc.x * 5.2, 1.9)) - 0.5);
                float ripplePhase = (xWarp - 0.038 * s * s) * 21.5;
                float grain = fbm2(vec2(ripplePhase * 1.4, s * 16.0));
                // Fine epitaxial dendritic solidification chevrons growing inward toward weld centerline!
                float chevron = sin((pLoc.x * 160.0 - abs(s) * 44.0) + 1.8 * grain) * 0.5 + 0.5;
                float micro = noise2(vec2(pLoc.x * 110.0, s * 70.0)) - 0.5;
                mN = normalize(N + dirFromLocal(vec3(micro * 0.10 + (chevron - 0.5) * 0.06, -micro * 0.07, micro * 0.07)));

                float oxStr = 0.0;
                vec3 crownTint = evalHeatTintF0(0.022 + 0.058 * abs(s) + 0.032 * grain, pLoc.x, NdotV_macro, vec3(0.76, 0.72, 0.66), oxStr);
                F0 = mix(vec3(0.76, 0.71, 0.64), crownTint, 0.58);
                // Slightly warmer golden-straw temper right in the recessed TIG stop crater
                float rCrater = length(vec2((pLoc.x - (WELD_X - 0.055)) * 1.1, s * 0.14));
                F0 = mix(F0, vec3(0.62, 0.42, 0.24), smoothstep(0.065, 0.015, rCrater) * 0.48);

                // Tiny glassy dark silica slag droplets tucked inside ripple valleys
                float valley = 1.0 - smoothstep(0.15, 0.55, abs(fract(ripplePhase) - 0.32));
                float slag = smoothstep(0.70, 0.82, fbm2(vec2(pLoc.x * 22.0 + 3.2, s * 16.0))) * (0.4 + 0.6 * valley);
                F0 = mix(F0, vec3(0.14, 0.12, 0.10), slag * 0.78);
                rough = clamp(0.21 + 0.15 * grain - 0.09 * slag + 0.03 * chevron, 0.12, 0.44);
                metallic = mix(0.95, 0.22, slag);
                diffCol = mix(vec3(0.11, 0.09, 0.07), vec3(0.035, 0.030, 0.025), slag);
            }

            // Smoothly blend Cold-Worked Burnished Peened Weld Toe properties (zero hard color seam!)
            if (peenBlend > 0.01) {
                float trackHW = mix(0.040, 0.052, clamp(uOpen, 0.0, 1.0));
                float dL = length(vec2(pLoc.z - lowerToeZ, pLoc.y - BASE_H));
                float dU = length(vec2(pLoc.y - upperToeY, pLoc.z - WEB_FACE));
                bool isLower = (dL <= dU);
                vec2 pUV = isLower ? vec2(pLoc.x, getLowerToeArc(pLoc, lowerToeZ))
                                   : vec2(pLoc.x, getUpperToeArc(pLoc, upperToeY));
                float seed = isLower ? 1.7 : 9.3;

                const float eps = 0.0012;
                vec3 pC = evalPeenTrack(pUV, trackHW, seed);
                float pX = evalPeenTrack(pUV + vec2(eps, 0.0), trackHW, seed).x;
                float pY = evalPeenTrack(pUV + vec2(0.0, eps), trackHW, seed).x;
                vec2 grad = vec2(pX - pC.x, pY - pC.x) / eps;

                vec3 tAcross = isLower ? normalize(vec3(0.0, -0.52, 0.85))
                                       : normalize(vec3(0.0, 0.85, -0.52));
                vec3 locBump = vec3(-grad.x * 0.36, 0.0, 0.0) - tAcross * (grad.y * 0.36);
                vec3 peenN = normalize(N + dirFromLocal(locBump));

                float b = smoothstep(0.05, 0.65, peenBlend);
                mN = normalize(mix(mN, peenN, b));

                vec3 burnishedF0 = vec3(0.86, 0.88, 0.91);
                vec3 rimOxideF0  = vec3(0.76, 0.56, 0.30);
                vec3 peenF0 = mix(burnishedF0, rimOxideF0, clamp(pC.z * 0.55, 0.0, 0.45));
                F0 = mix(F0, peenF0, b);
                rough = mix(rough, mix(0.14, 0.28, pC.z * 0.65), b);
                diffCol = mix(diffCol, vec3(0.13, 0.135, 0.145), b);
                metallic = mix(metallic, 0.97, b);
            }

            vec3 lit = evalDirectLight(mN, V, keyDir, keyCol * shKey, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, fillDir, fillCol * shFill, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, rimDir, rimCol, diffCol, F0, rough, metallic);

            vec3 R = reflect(-V, mN);
            float NdotV = max(dot(mN, V), 0.0);
            vec3 F_env = F_Schlick(NdotV, F0);

            vec3 envSharp = sampleStudioEnv(R, rough, uLightMode);
            vec3 envBroad = sampleStudioEnv(R, min(0.88, rough * 2.0 + 0.14), uLightMode);
            vec3 envSpec = mix(envSharp, envBroad, 0.30);

            float bBounce = smoothstep(0.15, -0.45, R.y);
            vec3 benchRef = vec3(0.046, 0.048, 0.054);
            if (uLightMode == 1) benchRef = vec3(0.048);
            envSpec = mix(envSpec, benchRef, bBounce * 0.52);

            float specAO = clamp(pow(ao, 0.84), 0.14, 1.0);
            lit += envSpec * F_env * specAO * 1.15;

            vec3 envDiff = sampleStudioEnv(mN, 0.94, uLightMode);
            lit += diffCol * envDiff * ao * 0.54;
            col = lit;
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    col *= 0.94;
    col = acesToneMap(col) * 0.89;
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));

    fragColor = vec4(col, 1.0);
}
