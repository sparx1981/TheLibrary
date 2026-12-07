#version 300 es
precision highp float;
precision highp int;

// =============================================================================
// Granular Study 14 — Magnetic Iron Filing Chains
// =============================================================================
// Bipolar laboratory magnet demonstration on a warm alabaster ceramic deck.
// Ferromagnetic iron filings self-assemble head-to-tail along the 3D magnetic
// dipole flux lines between North and South pole shoes: jagged, discrete
// metallic granular chains erupt as bristling pole crowns, span the inter-pole
// gap in open 3D dipole arches, and align in crisp concentric field streaks
// across the surrounding observation plate.
// =============================================================================

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const float PLATE_Y = 0.0;
const float POLE_X = 0.60;   // half-separation between North (-X) and South (+X) pole centers
const float POLE_TOP_Y = 0.14;

// -----------------------------------------------------------------------------
// Deterministic Hashes (David Hoskins, "Hash without Sine") & Noise
// -----------------------------------------------------------------------------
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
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

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = rot * p * 2.02 + vec2(15.3, 27.9);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

// -----------------------------------------------------------------------------
// Analytical 3D Bipolar Magnetic Dipole Field B(p)
// -----------------------------------------------------------------------------
vec3 evalDipoleB(vec3 p) {
    vec3 pN = vec3(-POLE_X, 0.02, 0.0);
    vec3 pS = vec3( POLE_X, 0.02, 0.0);
    vec3 dN = p - pN;
    vec3 dS = p - pS;
    float rN2 = dot(dN, dN) + 0.018;
    float rS2 = dot(dS, dS) + 0.018;
    return dN / (rN2 * sqrt(rN2)) - dS / (rS2 * sqrt(rS2));
}

// -----------------------------------------------------------------------------
// Jagged Granular Chain Micro-Profile Along Filament Arc Length
// -----------------------------------------------------------------------------
// Turns a smooth flux tube into discrete head-to-tail clumped metallic iron filings
float filingBeadMod(float s, float seed) {
    float g1 = 0.5 + 0.5 * sin(s * 68.0 + seed * 19.0);
    float g2 = 0.5 + 0.5 * sin(s * 124.0 - seed * 31.0);
    float jag = pow(g1, 1.6) * 0.65 + g2 * 0.35;
    return jag;
}

// -----------------------------------------------------------------------------
// 3D Arching Dipole Filing Bridges + Spiky Pole Bristle Crowns
// -----------------------------------------------------------------------------
struct ChainHit {
    float d;
    float chainId;
    float arcU;
    float isLoose;
};

// Evaluates exact 3D arching magnetic filing chains spanning between North (-POLE_X) and South (+POLE_X)
// plus dense radial spiky tufts erupting around both pole shoes!
ChainHit evalFilingChains(vec3 p) {
    ChainHit res;
    res.d = 1e5;
    res.chainId = 0.0;
    res.arcU = 0.0;
    res.isLoose = 0.0;

    // Conservative spatial bounding box around dipole filing volume
    if (p.y < -0.02 || p.y > 0.96 || abs(p.x) > 1.75 || abs(p.z) > 1.25) {
        return res;
    }

    float phase = fract(uTime / 3.0);
    float openVal = clamp(uOpen, 0.0, 1.0);
    // Gentle periodic AC magnetic excitation sway (seamless 3.0s loop)
    float pulse = 1.0 + 0.095 * sin(TAU * phase) + 0.16 * openVal;
    float swayZ = 0.045 * sin(TAU * phase + 0.8);

    // -------------------------------------------------------------------------
    // A. Open 3D Dipole Arch Bridges Spanning the Gap Between North & South Poles
    // -------------------------------------------------------------------------
    // Parameterize in cylindrical coordinates around the dipole X-axis:
    // radial distance rho from (x, y0, 0), azimuth phi around X-axis
    {
        float y0 = 0.07;
        vec2 yz = vec2(p.y - y0, p.z);
        float rho = length(yz);
        float phi = atan(yz.y, yz.x); // 0 = straight up (+Y), +-PI/2 = horizontal (+-Z)

        // Only in upper half-space above plate (|phi| < 1.38) and between the two poles
        if (abs(p.x) < POLE_X + 0.22 && abs(phi) < 1.44 && rho > 0.06 && rho < 0.88) {
            // Normalized span coordinate u in [-1, 1] along dipole axis
            float u = clamp(p.x / POLE_X, -1.0, 1.0);
            // Analytical dipole arch profile: h(u) = (1 - u^2)^0.78 (realistic steep pole launch + graceful crown)
            float archEnv = pow(max(1.0 - u * u * 0.94, 1e-4), 0.72);
            // Evaluate 3 concentric arch height shells x angular sectors (check nearest 3 angular sectors)
            float nSec = 11.0;
            float secW = 2.65 / nSec;
            float baseIdx = floor((phi + 1.325) / secW);

            for (int sh = 0; sh < 3; sh++) {
                float fsh = float(sh);
                float baseH = (0.24 + fsh * 0.175) * pulse;

                for (int dSec = -1; dSec <= 1; dSec++) {
                    float sIdx = baseIdx + float(dSec);
                    if (sIdx < 0.0 || sIdx >= nSec) continue;
                    float seed = sIdx * 13.7 + fsh * 41.3;
                    vec3 rnd = hash33(vec3(sIdx, fsh, 7.1));

                    // Each discrete filing chain has its own azimuth, arch height, and slight organic wobble
                    float targetPhi = -1.325 + (sIdx + 0.22 + 0.56 * rnd.x) * secW;
                    targetPhi += swayZ * (0.4 + 0.6 * fsh) * sin(seed + u * 2.5);
                    float targetH = baseH * (0.86 + 0.28 * rnd.y);

                    // Radial position of this arch chain at current x
                    float chainRho = targetH * archEnv;
                    // Slight sag/clumping irregularity along the magnetic chain
                    chainRho += 0.018 * sin(u * 9.0 + seed) * archEnv;
                    // Some upper arches terminate early as cantilevered spiky horns reaching across the gap!
                    float isPartial = step(0.68, rnd.z) * step(1.5, fsh);
                    float gapBreak = smoothstep(0.18, 0.04, abs(u) - 0.14 * rnd.x) * isPartial;

                    vec2 chainYZ = vec2(cos(targetPhi), sin(targetPhi)) * chainRho;
                    vec2 diffYZ = yz - chainYZ;

                    // Account for arch slope so tube cross-section is perpendicular (exact Euclidean scaling)
                    float dRhoDx = -targetH * 0.72 * 1.88 * u / (POLE_X * max(pow(max(1.0 - u * u * 0.94, 1e-4), 0.28), 0.15));
                    float slopeScale = 1.0 / sqrt(1.0 + dRhoDx * dRhoDx * 0.65);
                    float distToCenter = length(diffYZ) * slopeScale;

                    // Chain radius tapers gently toward mid-arch crown, jagged/beaded with individual filings!
                    float sArc = p.x * 1.25 + chainRho * 0.6;
                    float jag = filingBeadMod(sArc, seed);
                    float rTube = (0.011 + 0.010 * (1.0 - archEnv * 0.55) + 0.0085 * jag) * (1.0 - 0.22 * fsh);
                    // Pinch off partial horns smoothly
                    rTube *= (1.0 - gapBreak * 0.95);

                    // Keep chains anchored cleanly to poles
                    float endCap = max(abs(p.x) - (POLE_X + 0.06), 0.0);
                    float dChain = max(distToCenter - rTube, endCap);
                    if (isPartial > 0.5) {
                        dChain = max(dChain, 0.14 * rnd.x - abs(p.x));
                    }

                    if (dChain < res.d) {
                        res.d = dChain;
                        res.chainId = seed;
                        res.arcU = sArc;
                        res.isLoose = 0.0;
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // B. Bristling Spiky Radial Iron-Filing Crowns Around Both Poles (North & South)
    // -------------------------------------------------------------------------
    {
        float sideSign = (p.x < 0.0) ? -1.0 : 1.0;
        vec3 poleC = vec3(sideSign * POLE_X, POLE_TOP_Y - 0.02, 0.0);
        vec3 q = p - poleC;
        float rPole = length(q);

        if (rPole < 0.62 && p.y > PLATE_Y - 0.01) {
            // Align spikes with the true local dipole field direction B(p)!
            vec3 B = normalize(evalDipoleB(p) + vec3(1e-5)) * sideSign;
            // Express q in spherical angles around the pole center, bent gently along dipole tangent
            vec3 dir = normalize(q + vec3(1e-5));
            // Bend query vector slightly opposite to B lean so straight angular rays curve along dipole lines!
            vec3 bentDir = normalize(mix(dir, B, 0.32 * smoothstep(0.10, 0.52, rPole)));

            float theta = acos(clamp(bentDir.y, -1.0, 1.0)); // 0 = vertical crown, PI/2 = horizontal flange
            float phi = atan(bentDir.z, bentDir.x);

            // Evaluate discrete spiky tufts in spherical (theta, phi) grid (3x3 angular neighbors)
            float nTheta = 7.0;
            float nPhi = 18.0;
            float dT = (PI * 0.54) / nTheta;
            float dP = TAU / nPhi;

            float iT0 = floor(theta / dT);
            float iP0 = floor((phi + PI) / dP);

            for (int it = -1; it <= 1; it++) {
                float iT = iT0 + float(it);
                if (iT < 0.0 || iT >= nTheta) continue;
                for (int ip = -1; ip <= 1; ip++) {
                    float iP = mod(iP0 + float(ip), nPhi);
                    float seed = iT * 23.1 + iP * 7.3 + (sideSign > 0.0 ? 500.0 : 0.0);
                    vec3 rnd = hash33(vec3(iT, iP, sideSign + 2.0));

                    float tCell = (iT + 0.18 + 0.64 * rnd.x) * dT;
                    float pCell = -PI + (iP + 0.18 + 0.64 * rnd.y) * dP;
                    // Subtle animated bristling sway synced with dipole excitation
                    tCell += 0.045 * sin(TAU * phase + seed * 0.7) * smoothstep(0.05, 0.45, tCell);
                    pCell += 0.055 * cos(TAU * phase + seed * 1.1);

                    vec3 spikeDir = vec3(sin(tCell) * cos(pCell), cos(tCell), sin(tCell) * sin(pCell));

                    // Spike length: longest near the crown and fanning outward along the outer dipole lines
                    float maxLen = (0.28 + 0.22 * rnd.z) * pulse;
                    // Extra dense inner base collar around pole edge
                    maxLen *= mix(0.88, 1.18, smoothstep(0.15, 0.85, tCell));

                    float proj = clamp(dot(q, spikeDir), 0.08, maxLen);
                    vec3 closest = spikeDir * proj;
                    float distPerp = length(q - closest);

                    // Jagged beaded iron-filing cluster tapering to a sharp granular bristle tip!
                    float uTip = clamp((proj - 0.08) / max(maxLen - 0.08, 0.05), 0.0, 1.0);
                    float jag = filingBeadMod(proj * 1.35, seed);
                    float rSpike = (0.024 * (1.0 - 0.82 * uTip) + 0.0065 * jag * (1.0 - 0.55 * uTip));

                    float dSp = distPerp - rSpike;
                    if (dSp < res.d) {
                        res.d = dSp;
                        res.chainId = seed;
                        res.arcU = proj * 2.0;
                        res.isLoose = 0.0;
                    }
                }
            }

            // Granular packed base heap of clumped filings piled tightly on top of each pole shoe
            // (trimmed slightly tighter so the chamfered machined pole blocks & N/S collars read clearly!)
            float heapR = 0.195 + 0.032 * fbm2(vec2(phi * 3.0, rPole * 9.0));
            float heapJag = 0.011 * (fbm2(q.xz * 42.0 + sideSign * 7.0) - 0.5);
            float dBaseHeap = length(vec3(q.x, q.y * 1.42 + 0.02, q.z)) - heapR + heapJag;
            if (dBaseHeap < res.d) {
                res.d = dBaseHeap;
                res.chainId = 999.0 + sideSign;
                res.arcU = rPole * 5.0;
                res.isLoose = 0.0;
            }
        }
    }

    // -------------------------------------------------------------------------
    // C. Outer Crisp Needle-Like Iron-Filing Chains Aligned on the Ceramic Deck
    // -------------------------------------------------------------------------
    // Two staggered fine-density grids of razor-crisp metallic iron-shaving needle clusters
    // aligned strictly tangent to horizontal dipole lines (no chunky rounded worms!)
    if (p.y < 0.038 && p.y > -0.01) {
        float dToPoles = min(length(p.xz - vec2(-POLE_X, 0.0)), length(p.xz - vec2(POLE_X, 0.0)));
        float outerR = length(p.xz);
        if (dToPoles > 0.25 && outerR < 1.78) {
            for (int lay = 0; lay < 2; lay++) {
                float freq = (lay == 0) ? 14.5 : 22.0;
                vec2 shift = (lay == 0) ? vec2(0.0) : vec2(0.37, 0.61);
                vec2 sp = p.xz * freq + shift;
                vec2 ip = floor(sp);

                for (int dz = -1; dz <= 1; dz++) {
                    for (int dx = -1; dx <= 1; dx++) {
                        vec2 cid = ip + vec2(float(dx), float(dz));
                        vec3 rnd = hash33(vec3(cid, 31.7 + float(lay) * 43.1));
                        vec2 cXZ = (cid - shift + 0.14 + 0.72 * rnd.xy) / freq;
                        float cDist = length(cXZ);
                        // Keep outer filings clear of the exposed pole shoes and center ruler bar
                        float cPoleD = min(length(cXZ - vec2(-POLE_X, 0.0)), length(cXZ - vec2(POLE_X, 0.0)));
                        if (cPoleD < 0.27) continue;
                        if (abs(cXZ.x) < POLE_X - 0.15 && abs(cXZ.y - 0.29) < 0.045) continue;
                        if (rnd.z > smoothstep(1.80, 0.50, cDist) * (lay == 0 ? 0.90 : 0.72)) continue;

                        vec3 Bc = evalDipoleB(vec3(cXZ.x, 0.03, cXZ.y));
                        vec2 tDir = normalize(Bc.xz + vec2(1e-5));
                        float twitch = 0.075 * sin(TAU * phase + rnd.x * TAU);
                        tDir = rot2(twitch) * tDir;

                        float halfLen = ((lay == 0 ? 0.030 : 0.018) + 0.022 * rnd.x) * smoothstep(1.82, 0.55, cDist);
                        // Slim, crisp tapered needle radius (2x finer than before!)
                        float along = dot(p.xz - cXZ, tDir);
                        float uTip = clamp(abs(along) / max(halfLen, 0.005), 0.0, 1.0);
                        float rad = (lay == 0 ? 0.0044 : 0.0030) * (1.0 - 0.45 * uTip) + 0.0022 * rnd.y;

                        vec3 a = vec3(cXZ.x - tDir.x * halfLen, rad * 0.78, cXZ.y - tDir.y * halfLen);
                        vec3 b = vec3(cXZ.x + tDir.x * halfLen, rad * 0.78, cXZ.y + tDir.y * halfLen);
                        float dNeedle = sdCapsule(p, a, b, rad);
                        // Fine granular bead modulation along each needle chain
                        dNeedle -= 0.0014 * sin(along * 190.0 + rnd.z * 20.0);

                        if (dNeedle < res.d) {
                            res.d = dNeedle;
                            res.chainId = cid.x * 17.3 + cid.y * 31.9 + float(lay) * 113.0;
                            res.arcU = along * 25.0;
                            res.isLoose = 1.0;
                        }
                    }
                }
            }
        }
    }

    return res;
}

// -----------------------------------------------------------------------------
// Scene SDF
// -----------------------------------------------------------------------------
// Materials:
// 0 = warm alabaster ceramic lab deck
// 1 = brushed satin steel magnet pole shoes
// 2 = oxide-red North magnet collar
// 3 = cobalt-steel South magnet collar
// 4 = ferromagnetic iron filing chains & loose aligned shavings

struct MapRes {
    float d;
    int mat;
    float chainId;
    float arcU;
    float isLoose;
};

MapRes mapHero(vec3 p) {
    MapRes best;
    best.d = 1e5;
    best.mat = 1;
    best.chainId = 0.0;
    best.arcU = 0.0;
    best.isLoose = 0.0;

    // 1. Twin Exposed Bipolar Magnet Pole Shoes Emerging Clearly Through the Ceramic Plate
    {
        vec3 pL = p - vec3(-POLE_X, 0.06, 0.0);
        vec3 pR = p - vec3( POLE_X, 0.06, 0.0);

        // Chamfered brushed-steel pole shoes (slightly broader & prouder so pole blocks read clearly!)
        float dShoeL = sdBox(pL - vec3(0.0, 0.042, 0.0), vec3(0.165, 0.048, 0.195)) - 0.012;
        float dShoeR = sdBox(pR - vec3(0.0, 0.042, 0.0), vec3(0.165, 0.048, 0.195)) - 0.012;
        float dShoes = min(dShoeL, dShoeR);
        best.d = dShoes;
        best.mat = 1;

        // Visible anodized N (oxide crimson) & S (cobalt steel) polarity collars framing each pole shoe
        float dCollarL = sdBox(pL - vec3(0.0, -0.018, 0.0), vec3(0.215, 0.042, 0.245)) - 0.008;
        float dCollarR = sdBox(pR - vec3(0.0, -0.018, 0.0), vec3(0.215, 0.042, 0.245)) - 0.008;
        if (dCollarL < best.d) {
            best.d = dCollarL;
            best.mat = 2;
        }
        if (dCollarR < best.d) {
            best.d = dCollarR;
            best.mat = 3;
        }

        // Precision brushed-steel calibration ruler bar embedded cleanly between the two poles
        float dBar = sdBox(p - vec3(0.0, 0.005, 0.29), vec3(POLE_X - 0.19, 0.006, 0.026)) - 0.002;
        if (dBar < best.d) {
            best.d = dBar;
            best.mat = 1;
        }
    }

    // 2. Ferromagnetic Iron Filing Chains, Pole Crowns & Aligned Surface Streaks
    ChainHit ch = evalFilingChains(p);
    if (ch.d < best.d) {
        best.d = ch.d;
        best.mat = 4;
        best.chainId = ch.chainId;
        best.arcU = ch.arcU;
        best.isLoose = ch.isLoose;
    }

    return best;
}

float mapHeroDist(vec3 p) {
    return mapHero(p).d;
}

float mapScene(vec3 p) {
    return min(mapHeroDist(p), p.y - PLATE_Y);
}

vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * eps) +
        k.yyx * mapScene(p + k.yyx * eps) +
        k.yxy * mapScene(p + k.yxy * eps) +
        k.xxx * mapScene(p + k.xxx * eps)
    );
}

float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.014;
    for (int i = 0; i < 56; i++) {
        float h = mapHeroDist(ro + rd * t);
        if (h < 0.0005) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.52, 0.006, 0.09);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.042 * float(i);
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.35 * occ, 0.08, 1.0);
}

// -----------------------------------------------------------------------------
// PBR & Lighting
// -----------------------------------------------------------------------------
float fresnelSchlick(float cosTheta, float f0) {
    return f0 + (1.0 - f0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

float ggxD(float NdotH, float rough) {
    float a = max(rough * rough, 0.002);
    float a2 = a * a;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-6);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 evalStudioEnv(vec3 dir, int mode) {
    float y = clamp(dir.y * 0.5 + 0.5, 0.0, 1.0);
    vec3 bot, mid, top;
    if (mode == 1) {
        bot = vec3(0.24);
        mid = vec3(0.46);
        top = vec3(0.68);
    } else if (mode == 2) {
        bot = vec3(0.18, 0.19, 0.21);
        mid = vec3(0.32, 0.34, 0.38);
        top = vec3(0.56, 0.58, 0.62);
    } else if (mode == 3) {
        bot = vec3(0.20, 0.21, 0.23);
        mid = vec3(0.48, 0.50, 0.54);
        top = vec3(0.84, 0.80, 0.74);
    } else {
        // Bright clean laboratory light-box cyclorama so dark iron chains silhouette dramatically!
        bot = vec3(0.24, 0.24, 0.25);
        mid = vec3(0.48, 0.49, 0.51);
        top = vec3(0.72, 0.74, 0.78);
    }
    vec3 env = mix(bot, mid, smoothstep(0.24, 0.54, y));
    env = mix(env, top, smoothstep(0.52, 0.90, y));
    float sb = smoothstep(0.66, 0.95, dot(dir, normalize(vec3(0.22, 0.88, 0.36))));
    env += (mode == 1 ? vec3(0.35) : vec3(0.42, 0.41, 0.39)) * sb;
    return env;
}

void getLights(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir = normalize(vec3(0.48, 0.74, 0.54));
        keyCol = vec3(2.25);
        fillDir = normalize(vec3(-0.68, 0.44, 0.52));
        fillCol = vec3(0.88);
        rimDir = normalize(vec3(-0.20, 0.56, -0.80));
        rimCol = vec3(0.95);
    } else if (mode == 2) {
        // Grazing raking cross-light making every spiky iron filing filament cast long shadows on alabaster plate
        keyDir = normalize(vec3(0.92, 0.22, 0.28));
        keyCol = vec3(2.90, 2.55, 2.15);
        fillDir = normalize(vec3(-0.72, 0.38, 0.56));
        fillCol = vec3(0.56, 0.64, 0.78);
        rimDir = normalize(vec3(-0.35, 0.62, -0.70));
        rimCol = vec3(1.18, 1.24, 1.36);
    } else if (mode == 3) {
        // Backlit rim light illuminating metallic iron-filing hairs against luminous cyclorama
        keyDir = normalize(vec3(-0.20, 0.44, -0.88));
        keyCol = vec3(3.10, 2.88, 2.55);
        fillDir = normalize(vec3(0.42, 0.46, 0.78));
        fillCol = vec3(0.86, 0.90, 0.96);
        rimDir = normalize(vec3(0.60, 0.54, -0.58));
        rimCol = vec3(1.42, 1.38, 1.32);
    } else {
        keyDir = normalize(vec3(0.46, 0.74, 0.54));
        keyCol = vec3(2.40, 2.30, 2.16);
        fillDir = normalize(vec3(-0.68, 0.46, 0.54));
        fillCol = vec3(0.76, 0.84, 0.96);
        rimDir = normalize(vec3(-0.22, 0.58, -0.78));
        rimCol = vec3(1.22, 1.26, 1.36);
    }
}

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // 2.5x Macro right on the North-pole crown & open arching iron-filing dipole bridges!
        ro = vec3(-0.24, 0.58, 1.24);
        ta = vec3(-0.20, 0.24, 0.02);
        fov = 1.65;
    } else {
        // Hero 3/4 elevated view showcasing twin poles, bristling crowns, open arched dipole bridges,
        // and concentric aligned iron-filing streaks radiating across the light ceramic deck
        ro = vec3(0.42, 1.26, 2.78);
        ta = vec3(0.0, 0.22, 0.0);
        fov = 1.48;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLights(uLightMode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 col = evalStudioEnv(rd, uLightMode) * 0.86;

    float t = 0.0;
    float tMax = 14.0;
    float hitEps = (uCamMode == 1) ? 0.00045 : 0.00075;
    bool hit = false;
    float tPrev = 0.0;

    for (int i = 0; i < 155; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < hitEps) {
            if (d < 0.0 && i > 0) {
                float a = tPrev;
                float b = t;
                for (int j = 0; j < 5; j++) {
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
        // Conservative stepping inside spiky chain volume so thin filaments never skip
        float stepScale = (p.y < 1.0 && abs(p.x) < 1.8 && abs(p.z) < 1.3) ? 0.44 : 0.85;
        t += clamp(d * stepScale, hitEps * 0.40, 0.30);
        if (t > tMax) break;
    }

    if (hit) {
        vec3 p = ro + rd * t;
        vec3 V = -rd;
        float dHero = mapHeroDist(p);
        bool isPlate = (p.y - PLATE_Y) <= (dHero + 0.0012);

        float nEps = (uCamMode == 1) ? 0.0005 : 0.0010;
        vec3 N = isPlate ? vec3(0.0, 1.0, 0.0) : calcNormal(p, nEps);
        float ao = calcAO(p, N);
        float shKey = calcSoftShadow(p + N * 0.010, keyDir, 4.5, 16.0);
        float pixFoot = max(length(fwidth(p)), 0.0005);

        if (isPlate) {
            // Warm alabaster matte ceramic demonstration deck with faint dipole-aligned iron-dust sheen
            float r = length(p.xz);
            float cerTex = fbm2(p.xz * 6.5) * 0.55 + fbm2(p.xz * 26.0) * 0.45;
            vec3 plateCol = mix(vec3(0.62, 0.60, 0.57), vec3(0.71, 0.69, 0.65), cerTex);

            // Subtle fine iron-powder dipole pattern dusting across the ceramic surface
            vec3 B = evalDipoleB(vec3(p.x, 0.03, p.z));
            float bMag = length(B.xz);
            vec2 bDir = B.xz / max(bMag, 1e-4);
            // Streamfunction psi = cos(theta_N) - cos(theta_S) gives exact analytical dipole field lines!
            vec2 dN = p.xz - vec2(-POLE_X, 0.0);
            vec2 dS = p.xz - vec2( POLE_X, 0.0);
            float psi = dN.x / max(length(dN), 0.05) - dS.x / max(length(dS), 0.05);
            float lineNoise = fbm2(vec2(psi * 26.0, atan(p.z, p.x) * 8.0));
            float dustStreaks = smoothstep(0.42, 0.85, sin(psi * 54.0 + lineNoise * 3.0) * 0.5 + 0.5);
            float dustMask = smoothstep(1.85, 0.35, r) * dustStreaks * smoothstep(0.28, 0.78, fbm2(p.xz * 14.0));
            plateCol = mix(plateCol, vec3(0.24, 0.25, 0.27), dustMask * 0.38);

            // Faint engraved coordinate ticks along X and Z axes
            float gridTick = smoothstep(0.004, 0.001, abs(p.z)) * smoothstep(0.006, 0.001, abs(fract(p.x * 5.0 + 0.5) - 0.5) / 5.0) * step(abs(p.x), 1.55);
            plateCol = mix(plateCol, vec3(0.40, 0.39, 0.37), gridTick * 0.35);

            if (uLightMode == 1) {
                plateCol = vec3(dot(plateCol, vec3(0.2126, 0.7152, 0.0722)));
            }

            float diffK = max(dot(N, keyDir), 0.0) * shKey;
            float diffF = max(dot(N, fillDir), 0.0);
            float diffR = max(dot(N, rimDir), 0.0);
            vec3 Hk = normalize(keyDir + V);
            float specK = ggxD(max(dot(N, Hk), 0.0), 0.52) * fresnelSchlick(max(dot(Hk, V), 0.0), 0.035) * 0.18 * shKey;
            vec3 envD = evalStudioEnv(N, uLightMode) * 0.44 * ao;

            col = plateCol * (keyCol * diffK / PI + fillCol * diffF / PI * 0.52 + rimCol * diffR / PI * 0.34 + envD) + keyCol * specK;

            float fade = smoothstep(2.9, 8.8, r);
            vec3 bg = evalStudioEnv(vec3(rd.x, max(rd.y, 0.04), rd.z), uLightMode) * 0.86;
            col = mix(col, bg, fade);
        } else {
            MapRes m = mapHero(p);

            if (m.mat == 4) {
                // -------------------------------------------------------------
                // Dry Metallic Iron-Filing Chains (Discrete Voronoi Angular Iron Shavings!)
                // -------------------------------------------------------------
                // 3D Voronoi crystalline shaving cells (irregular organic metallic flakes, zero square voxels!)
                vec3 vp = p * 145.0;
                vec3 vip = floor(vp);
                vec3 vfp = vp - vip;
                float vd1 = 10.0;
                float vd2 = 10.0;
                vec3 bestCell = vip;
                vec3 bestRel = vec3(0.0, 1.0, 0.0);
                for (int kz = -1; kz <= 1; kz++) {
                    for (int ky = -1; ky <= 1; ky++) {
                        for (int kx = -1; kx <= 1; kx++) {
                            vec3 nb = vec3(float(kx), float(ky), float(kz));
                            vec3 cid = vip + nb;
                            vec3 crnd = hash33(cid);
                            vec3 rel = vfp - (nb + 0.12 + 0.76 * crnd);
                            float dd = dot(rel, rel);
                            if (dd < vd1) {
                                vd2 = vd1;
                                vd1 = dd;
                                bestCell = cid;
                                bestRel = rel;
                            } else if (dd < vd2) {
                                vd2 = dd;
                            }
                        }
                    }
                }
                vec3 hFlake = hash33(bestCell + vec3(m.chainId * 0.13));
                float flakeEdge = smoothstep(0.0, 0.26, sqrt(vd2) - sqrt(vd1));
                float detailFade = 1.0 - smoothstep(0.004, 0.022, pixFoot);

                // Jagged angular iron-shaving facet normal per Voronoi metallic shard
                vec3 randFacet = normalize(hFlake * 2.0 - 1.0);
                vec3 shardDir = normalize(bestRel + vec3(1e-5));
                vec3 gN = normalize(N + (randFacet * 0.34 + shardDir * 0.24) * detailFade);

                // Deep gunmetal-graphite iron filing metallic albedo (richer contrast against bright ceramic deck!)
                vec3 ironDark = vec3(0.048, 0.054, 0.066);
                vec3 ironBright = vec3(0.18, 0.20, 0.24);
                vec3 baseCol = mix(ironDark, ironBright, hFlake.x * 0.72 + 0.28 * hash11(m.chainId));
                if (hFlake.y > 0.88) baseCol = mix(baseCol, vec3(0.20, 0.14, 0.10), 0.35);
                float shardAO = mix(1.0, mix(0.42, 1.05, flakeEdge), detailFade);

                if (uLightMode == 1) {
                    baseCol = vec3(mix(0.075, 0.22, hFlake.x));
                }

                float metallic = 0.86;
                float rough = mix(0.24, 0.46, hFlake.z);
                vec3 F0 = mix(vec3(0.04), baseCol * 1.48, metallic);

                vec3 Hk = normalize(keyDir + V);
                vec3 Hf = normalize(fillDir + V);
                vec3 Hr = normalize(rimDir + V);
                float NdotK = max(dot(gN, keyDir), 0.0);
                float NdotF = max(dot(gN, fillDir), 0.0);
                float NdotR = max(dot(gN, rimDir), 0.0);

                vec3 Fk = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(Hk, V), 0.0), 0.0, 1.0), 5.0);
                vec3 specK = ggxD(max(dot(gN, Hk), 0.0), rough) * Fk * 0.58 * NdotK * shKey;
                vec3 specR = ggxD(max(dot(gN, Hr), 0.0), rough + 0.06) * F0 * 0.45 * NdotR;

                // Crisp angular steel-shaving cleavage glints (signature dry iron-filing sparkle!)
                vec3 glintN = normalize(N + randFacet * 0.80);
                float aaRatio = clamp(pixFoot * 145.0, 0.0, 2.2);
                float glintRough = sqrt(0.065 * 0.065 + aaRatio * aaRatio * 0.025);
                float aaGain = 1.0 / (1.0 + aaRatio * 0.9);
                float glintK = ggxD(max(dot(glintN, Hk), 0.0), glintRough) * 0.036 * step(0.48, hFlake.z) * aaGain * shKey;
                float glintR = ggxD(max(dot(glintN, Hr), 0.0), glintRough) * 0.028 * step(0.48, hFlake.z) * aaGain;
                vec3 glintCol = (uLightMode == 1) ? vec3(0.95) : vec3(0.86, 0.91, 0.98);

                float totalAO = ao * shardAO;
                vec3 diffCol = baseCol * (1.0 - metallic * 0.65);
                vec3 envD = evalStudioEnv(gN, uLightMode) * 0.36 * totalAO;
                vec3 Fenv = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(gN, V), 0.0), 0.0, 1.0), 5.0);
                vec3 envS = evalStudioEnv(reflect(-V, gN), uLightMode) * Fenv * (1.0 - rough * 0.55) * 0.85 * totalAO;

                col = diffCol * totalAO * (
                    keyCol * NdotK * shKey / PI +
                    fillCol * NdotF / PI * 0.58 +
                    rimCol * NdotR / PI * 0.46 +
                    envD
                );
                col += keyCol * specK + rimCol * specR + envS + glintCol * (keyCol * min(glintK, 1.1) + rimCol * min(glintR, 0.9));

                if (uLightMode == 3) {
                    float rimF = pow(1.0 - max(dot(N, V), 0.0), 2.5);
                    col += vec3(0.75, 0.82, 0.92) * rimF * 0.45 * totalAO;
                }
            } else {
                // Magnet Pole Shoes (Brushed Steel) & North/South Polarity Collars
                vec3 baseCol;
                float metallic;
                float rough;
                if (m.mat == 1) {
                    float brush = vnoise2(vec2(p.x * 85.0, p.z * 14.0));
                    baseCol = mix(vec3(0.56, 0.58, 0.61), vec3(0.68, 0.70, 0.74), brush);
                    metallic = 0.90;
                    rough = 0.24;
                    if (uLightMode == 1) baseCol = vec3(0.62);
                } else if (m.mat == 2) {
                    // Oxide crimson North collar
                    baseCol = vec3(0.58, 0.16, 0.14);
                    metallic = 0.22;
                    rough = 0.36;
                    if (uLightMode == 1) baseCol = vec3(0.32);
                } else {
                    // Deep cobalt-steel South collar
                    baseCol = vec3(0.16, 0.28, 0.48);
                    metallic = 0.22;
                    rough = 0.36;
                    if (uLightMode == 1) baseCol = vec3(0.28);
                }

                vec3 F0 = mix(vec3(0.04), baseCol, metallic);
                vec3 Hk = normalize(keyDir + V);
                float NdotK = max(dot(N, keyDir), 0.0);
                float NdotF = max(dot(N, fillDir), 0.0);
                float NdotR = max(dot(N, rimDir), 0.0);
                vec3 Fk = F0 + (1.0 - F0) * pow(clamp(1.0 - max(dot(Hk, V), 0.0), 0.0, 1.0), 5.0);
                vec3 specK = ggxD(max(dot(N, Hk), 0.0), rough) * Fk * 0.40 * NdotK * shKey;
                vec3 envS = evalStudioEnv(reflect(-V, N), uLightMode) * F0 * (1.0 - rough * 0.6) * 0.72 * ao;

                col = baseCol * (1.0 - metallic) * (
                    keyCol * NdotK * shKey / PI +
                    fillCol * NdotF / PI * 0.55 +
                    rimCol * NdotR / PI * 0.40 +
                    evalStudioEnv(N, uLightMode) * 0.42 * ao
                ) + keyCol * specK + envS;
            }
        }
    }

    col *= 1.00;
    col = acesToneMap(col);

    vec2 q = gl_FragCoord.xy / uResolution.xy;
    float vig = 0.90 + 0.10 * pow(max(16.0 * q.x * q.y * (1.0 - q.x) * (1.0 - q.y), 1e-6), 0.16);
    col *= vig;

    col = pow(max(col, 0.0), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    fragColor = vec4(col, 1.0);
}
