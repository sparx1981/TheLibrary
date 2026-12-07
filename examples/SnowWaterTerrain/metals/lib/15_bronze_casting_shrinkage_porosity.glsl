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
        p = rot * p * 2.04 + vec2(11.3, 6.9);
        a *= 0.5;
    }
    return v;
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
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
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.02 + vec3(8.7, 14.3, 5.1);
        a *= 0.5;
    }
    return v;
}

float ridged3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        float n = 1.0 - abs(noise3(p) * 2.0 - 1.0);
        v += a * n * n;
        p = m * p * 2.08 + vec3(5.3, 11.7, 3.1);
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

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// -----------------------------------------------------------------------------
// Sectioned Sand-Cast Tin-Bronze Valve Boss / Flange with Thermal Hot-Spot
// Shrinkage Pipe Cavity, Protruding Dendrite Sponge & Interdendritic Pores
// -----------------------------------------------------------------------------
const float FLANGE_R = 0.76;
const float FLANGE_H = 0.24;
const float BOSS_R   = 0.44;
const float BOSS_TOP = 0.86;
const float CUT_Z    = 0.04; // milled metallographic cutaway plane

// Angled slightly so 3/4 view shows both sand-cast cylindrical body & bright milled cutaway face
vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(0.12) * q.xz;
    return q;
}

vec3 dirToLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(0.12) * q.xz;
    return q;
}

vec3 dirFromLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(-0.12) * q.xz;
    return q;
}

// Organic thermal hot-spot field (no artificial hard oval boundary!)
float hotSpotField(vec3 p) {
    float tWarp = (fbm3(p * 4.5 + vec3(1.7, 3.2, 5.1)) - 0.5) * 0.34;

    // Central riser-junction core extending up centerline of riser neck
    vec3 qCore = (p - vec3(-0.01, 0.46, -0.04)) / vec3(0.30, 0.36, 0.26);
    float dCore = length(qCore);

    // Secondary hot-spot wings extending into the heavy flange-boss fillet
    vec3 qWingL = (p - vec3(-0.28, 0.22, -0.02)) / vec3(0.32, 0.16, 0.20);
    vec3 qWingR = (p - vec3( 0.26, 0.21, -0.02)) / vec3(0.32, 0.16, 0.20);
    float dWings = min(length(qWingL), length(qWingR)) * 1.06;

    return smin(dCore, dWings, 0.24) + tWarp;
}

// 3D Internal Shrinkage Pipe Cavity + Exposed Bronze Dendrite Sponge + Discrete Interdendritic Pores
float mapShrinkageVoid(vec3 p) {
    vec3 pRel = p - vec3(0.0, 0.42, -0.03);
    float bound = length(pRel * vec3(0.88, 0.92, 1.25)) - 0.68;
    if (bound > 0.12) return bound;

    float openBoost = mix(0.0, 0.035, clamp(uOpen, 0.0, 1.0));

    // 1. Irregular Central Macro Shrinkage Pipe (deep hollow funnel along thermal centerline)
    vec3 qMain = p - vec3(-0.01, 0.44, -0.04);
    float rProf = mix(0.215, 0.095, smoothstep(0.28, 0.72, p.y)) + openBoost;
    rProf *= smoothstep(0.15, 0.30, p.y) * smoothstep(0.79, 0.64, p.y);
    float rMain = length(vec3(qMain.x * 1.02, (qMain.y - 0.02) * 0.60, (qMain.z + 0.02) * 0.88));

    float tearWarp = (fbm3(p * 8.2 + vec3(2.1, 4.7, 1.3)) - 0.5) * 0.135
                   + (fbm3(p * 19.5 + vec3(7.3, 1.9, 6.2)) - 0.5) * 0.052;
    float dPipe = rMain - rProf + tearWarp;

    // Secondary jagged hot-spot shrinkage pockets in the thick flange-boss shoulders
    vec3 qSubL = p - vec3(-0.24, 0.22, -0.01);
    float dSubL = length(qSubL * vec3(1.0, 1.4, 1.1)) - (0.092 + openBoost * 0.5) + tearWarp * 0.75;
    vec3 qSubR = p - vec3(0.23, 0.21, -0.01);
    float dSubR = length(qSubR * vec3(1.05, 1.45, 1.1)) - (0.078 + openBoost * 0.4) + tearWarp * 0.75;
    float dMacro = smin(dPipe, min(dSubL, dSubR), 0.038);

    // 2. Protruding Internal Bronze Dendrite Fingers & Sponge Bridges inside the cavity!
    if (dMacro < 0.085) {
        vec3 dp = p * 36.0 + vec3(1.2, 2.5, 0.7);
        float dArm = abs(sin(dp.x) * cos(dp.y) + sin(dp.y) * cos(dp.z) + sin(dp.z) * cos(dp.x));
        float rDend = ridged3(p * 26.0 + vec3(4.1, 1.8, 7.2));
        float pineTree = pow(clamp(dArm * 0.55 + rDend * 0.72, 0.0, 1.25), 1.9);
        float wallZone = smoothstep(-0.105, 0.020, dMacro);
        dMacro += 0.046 * pineTree * wallZone;
    }

    // 3. Spongy Halo of Jagged Interdendritic Micro-Shrinkage Pores & Branched Tear Cavities
    float hs = hotSpotField(p);
    float dPores = 1e5;
    if (hs < 1.15) {
        vec3 w = vec3(
            fbm3(p * 12.0 + vec3(1.3, 4.1, 2.7)) - 0.5,
            fbm3(p * 12.0 + vec3(6.2, 1.8, 5.4)) - 0.5,
            fbm3(p * 12.0 + vec3(3.7, 7.2, 1.1)) - 0.5
        );
        float rMed  = ridged3(p * 14.5 + w * 1.45);
        float cMed  = fbm3(p * 18.0 + w * 0.9 + vec3(4.2, 1.1, 6.7));
        float pocketMed = rMed * 0.65 + cMed * 0.55;

        float rFine = ridged3(p * 33.0 + w * 1.6 + vec3(9.1, 2.4, 5.3));
        float cFine = noise3(p * 46.0 + w * 1.2);
        float pocketFine = rFine * 0.70 + cFine * 0.45;

        float halo = smoothstep(1.12, 0.24, hs);
        float chillKeepout = smoothstep(FLANGE_R - 0.06, FLANGE_R - 0.15, length(p.xz))
                           * smoothstep(0.04, 0.11, p.y)
                           * smoothstep(BOSS_TOP - 0.05, BOSS_TOP - 0.14, p.y);
        float effHalo = halo * chillKeepout;

        // Generous spongy interdendritic pore network fading organically into sound chilled bronze
        float thrMed  = mix(1.06, 0.64 - openBoost * 1.5, effHalo);
        float thrFine = mix(1.04, 0.69 - openBoost * 1.2, effHalo);

        float dP1 = (thrMed  - pocketMed)  * 0.088;
        float dP2 = (thrFine - pocketFine) * 0.050;
        dPores = min(dP1, dP2);
    }

    return min(dMacro, dPores);
}

// Material IDs: 1 = outer sand-cast bronze skin, 2 = gleaming milled cross-section face,
// 3 = oxidized internal shrinkage cavity & protruding bronze dendrites
vec2 mapHeroMat(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Thick Circular Cast Bronze Flange Base (y = 0.0 .. FLANGE_H)
    float rFlange = FLANGE_R - 0.024 * (p.y / FLANGE_H);
    vec3 pFlange = p - vec3(0.0, FLANGE_H * 0.5, 0.0);
    float dFlange = sdCylinder(pFlange, rFlange - 0.018, FLANGE_H * 0.5 - 0.018) - 0.018;

    // 2. Heavy Upright Cylindrical Valve Boss / Riser Neck (y = 0.14 .. BOSS_TOP)
    float hBoss = clamp((p.y - FLANGE_H) / (BOSS_TOP - FLANGE_H), 0.0, 1.0);
    float rBoss = BOSS_R * (1.02 - 0.06 * hBoss);
    vec3 pBoss = p - vec3(0.0, 0.5 * (0.14 + BOSS_TOP), 0.0);
    float dBoss = sdCylinder(pBoss, rBoss - 0.022, 0.5 * (BOSS_TOP - 0.14) - 0.022) - 0.022;

    vec3 pCollar = p - vec3(0.0, BOSS_TOP - 0.062, 0.0);
    float dCollar = sdCylinder(pCollar, BOSS_R * 0.99, 0.052) - 0.016;
    dBoss = smin(dBoss, dCollar, 0.025);

    // Heavy foundry fillet joining flange & upright boss (thermal hot-spot junction)
    float dCasting = smin(dFlange, dBoss, 0.092);

    // Two cast mounting bolt holes on outer flange ears
    vec2 hBolt = vec2(abs(p.x) - 0.56, p.z + 0.24);
    float dBolt = length(hBolt) - 0.072;
    dCasting = smax(dCasting, -dBolt, 0.008);

    // Sand-cast foundry skin stipple + mold parting line ridge on outer walls
    if (abs(dCasting) < 0.045) {
        float sand = (fbm3(p * 30.0) - 0.5) * 0.0044 + (noise3(p * 88.0) - 0.5) * 0.0018;
        float partingLine = exp(-pow((p.y - FLANGE_H * 0.52) / 0.012, 2.0)) * 0.0036;
        dCasting += sand - partingLine;
    }

    // 3. Precision Flat Milled Metallographic Cross-Section Plane slicing open the casting at z = CUT_Z
    float dCutPlane = p.z - CUT_Z;
    float dSectioned = smax(dCasting, dCutPlane, 0.005);

    // 4. Subtract Internal 3D Shrinkage Cavity + Exposed Dendrites + Discrete Interdendritic Pores
    float dVoid = mapShrinkageVoid(p);
    float dHero = smax(dSectioned, -dVoid, 0.0025);
    dHero = max(dHero, -p.y);

    float matId = 1.0;
    if (-dVoid > dSectioned - 0.003) {
        matId = 3.0; // raw oxidized internal shrinkage cavity & dendrites
    } else if (dCutPlane > dCasting - 0.004 && p.z > CUT_Z - 0.012) {
        matId = 2.0; // gleaming face-milled golden bronze cross-section!
    }

    return vec2(dHero, matId);
}

float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-sign tetrahedral normal (Prompt Rule H.2)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.00055;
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
    for (int i = 0; i < 6; i++) {
        float h = 0.008 + 0.032 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.35 * occ, 0.09, 1.0);
}

// -----------------------------------------------------------------------------
// Studio Environment & GGX Microfacet PBR
// Includes a crisp front-upper studio softbox so the vertical milled golden-bronze
// cutaway face gleams richly against the dark shadowed shrinkage cavity!
// -----------------------------------------------------------------------------
vec3 sampleStudioEnv(vec3 dir, float rough, int lightMode) {
    vec3 d = normalize(dir);
    float y = d.y;

    vec3 botCol = vec3(0.038, 0.042, 0.048);
    vec3 midCol = vec3(0.118, 0.128, 0.146);
    vec3 topCol = vec3(0.28, 0.30, 0.34);

    vec3 env = mix(botCol, midCol, smoothstep(-0.22, 0.16, y));
    env = mix(env, topCol, smoothstep(0.12, 0.85, y));

    float sharp = mix(46.0, 3.2, rough);
    float phase = getPhase();
    float lSweep = sin(TAU * phase) * 0.24;

    // Front-elevated linear softbox directly catching the gleaming vertical milled golden-bronze face!
    vec3 s1 = normalize(vec3(-0.22 + lSweep, 0.36, 0.90));
    vec3 s2 = normalize(vec3( 0.72, 0.44, 0.53 - lSweep * 0.4));
    vec3 s3 = normalize(vec3(-0.14, 0.56, -0.82));

    float b1 = pow(max(dot(d, s1), 0.0), sharp * 0.52);
    float b2 = pow(max(dot(d, s2), 0.0), sharp * 0.68);
    float b3 = pow(max(dot(d, s3), 0.0), sharp * 0.85);
    // Broad vertical studio reflector panel facing the milled cross-section for liquid golden bronze sheen
    float frontPanel = smoothstep(0.35, 0.88, d.z) * smoothstep(-0.15, 0.65, d.y);

    if (lightMode == 2) {
        vec3 sg = normalize(vec3(0.92, 0.22, 0.34));
        env += vec3(2.45, 2.26, 2.02) * pow(max(dot(d, sg), 0.0), sharp * 0.9);
        env += vec3(0.50, 0.56, 0.65) * b1 * 0.50;
    } else if (lightMode == 3) {
        env += vec3(2.85, 2.95, 3.10) * b3;
        env += vec3(0.65, 0.68, 0.74) * b1 * 0.45;
    } else {
        env += vec3(2.35, 2.22, 2.06) * b1;
        env += vec3(1.00, 1.08, 1.18) * b2;
        env += vec3(1.18, 1.22, 1.32) * b3;
        env += vec3(0.46, 0.45, 0.44) * frontPanel;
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
        // ~2.5x macro close-up peering straight into the jagged central shrinkage cavity & spongy bronze pores
        ro = vec3(0.32 + drift * 0.45, 0.56, 1.04 - drift * 0.25);
        ta = vec3(-0.02, 0.37, -0.02);
        fov = 2.65;
    } else {
        // True 3/4 establishing view showing outer sand-cast bronze cylinder, milled face & deep shrinkage cavity
        ro = vec3(1.24 + drift, 1.24, 2.24 - drift * 0.35);
        ta = vec3(0.0, 0.38, -0.04);
        fov = 1.92;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    float t = 0.0;
    float tPrev = 0.0;
    bool hit = false;
    const float hitEps = 0.00045;
    for (int i = 0; i < 180; i++) {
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
        t += clamp(d * 0.52, 0.0002, 0.20);
        if (t > 18.0) break;
    }

    vec3 bgCol = sampleStudioEnv(rd, 0.76, uLightMode) * 0.48;
    float vig = 1.0 - 0.24 * dot(uv, uv);
    vec3 col = bgCol * clamp(vig, 0.58, 1.0);

    if (hit) {
        vec3 p = ro + rd * t;
        vec2 hm = mapHeroMat(p);
        float dHero = hm.x;
        float matId = hm.y;
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;

        float lSweep = sin(TAU * phase) * 0.24;
        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.28 + lSweep, 0.54, 0.79));
            fillDir = normalize(vec3( 0.76, 0.48, 0.44));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.55);
            fillCol = vec3(1.10);
            rimCol  = vec3(1.15);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3( 0.90, 0.22, 0.36));
            fillDir = normalize(vec3(-0.55, 0.72, 0.42));
            rimDir  = normalize(vec3(-0.18, 0.48, -0.85));
            keyCol  = vec3(3.15, 2.94, 2.66);
            fillCol = vec3(0.68, 0.76, 0.86);
            rimCol  = vec3(1.12, 1.16, 1.24);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.16, 0.48, -0.86));
            fillDir = normalize(vec3( 0.74, 0.54, 0.40));
            rimDir  = normalize(vec3(-0.78, 0.42, 0.46));
            keyCol  = vec3(3.18, 3.24, 3.36);
            fillCol = vec3(0.84, 0.82, 0.80);
            rimCol  = vec3(0.96, 1.02, 1.12);
        } else {
            // Front-3/4 elevated key illuminates the gleaming milled golden bronze face & cavity interior!
            keyDir  = normalize(vec3(-0.26 + lSweep, 0.54, 0.80));
            fillDir = normalize(vec3( 0.76, 0.48, 0.44));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.65, 2.54, 2.40);
            fillCol = vec3(0.96, 1.04, 1.16);
            rimCol  = vec3(1.22, 1.28, 1.38);
        }

        vec3 shOrig = p + N * 0.014;
        float shKey = softShadowHero(shOrig, keyDir, 5.0, 9.0);
        float shFill = softShadowHero(shOrig, fillDir, 5.0, 6.5);
        float ao = calcAO(p, N);

        if (isBench) {
            float g1 = fbm2(p.xz * 4.0 + vec2(3.1, 6.4));
            float g2 = noise2(p.xz * 36.0);
            vec3 benchCol = vec3(0.050, 0.053, 0.060) * mix(0.82, 1.18, g1) * mix(0.92, 1.08, g2);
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
            vec3 F0 = vec3(0.94, 0.68, 0.35);
            vec3 diffCol = vec3(0.14, 0.09, 0.04);
            float rough = 0.26;
            float metallic = 0.94;
            vec3 mN = N;

            if (matId < 1.5) {
                // 1. As-Cast Outer Tin-Bronze Foundry Skin (deep oxidized antique umber-bronze + sand stipple)
                float sand = fbm3(pLoc * 26.0);
                float fineSand = noise3(pLoc * 110.0);
                float patina = fbm3(pLoc * 8.5 + vec3(2.3, 5.1, 1.7));

                vec3 rawCastBronze = vec3(0.46, 0.28, 0.14);
                vec3 darkFoundry   = vec3(0.18, 0.12, 0.072);
                vec3 verdigrisHint = vec3(0.16, 0.26, 0.20);

                F0 = mix(rawCastBronze, darkFoundry, smoothstep(0.28, 0.76, patina));
                float crevice = clamp((1.0 - ao) * 1.4, 0.0, 1.0);
                F0 = mix(F0, verdigrisHint, crevice * smoothstep(0.52, 0.84, patina) * 0.34);

                diffCol = mix(vec3(0.075, 0.048, 0.022), vec3(0.038, 0.028, 0.018), patina);
                rough = clamp(0.48 + 0.18 * sand + 0.08 * fineSand, 0.34, 0.76);
                metallic = mix(0.80, 0.52, patina * 0.58);

                vec3 sandBump = vec3(
                    noise3(pLoc * 75.0 + vec3(0.2, 0.0, 0.0)) - 0.5,
                    noise3(pLoc * 75.0 + vec3(0.0, 0.2, 0.0)) - 0.5,
                    noise3(pLoc * 75.0 + vec3(0.0, 0.0, 0.2)) - 0.5
                );
                mN = normalize(N + sandBump * 0.21);
            } else if (matId < 2.5) {
                // 2. Precision Face-Milled Golden Tin-Bronze Cross-Section Face
                // Delicate micro-brushed circular fly-cutter arcs (crisp satin metal, zero coarse banding!)
                vec2 millCenter = vec2(0.56, 0.76);
                float rMill = length(pLoc.xy - millCenter);
                float angMill = atan(pLoc.y - millCenter.y, pLoc.x - millCenter.x);
                float millMicro = (noise2(vec2(rMill * 185.0, angMill * 4.0)) - 0.5);
                float millFine  = (noise2(vec2(rMill * 420.0, angMill * 9.0)) - 0.5);

                float grainMottle = fbm2(pLoc.xy * 18.0 + vec2(4.2, 1.9));
                // Gleaming bright warm phosphor/tin-bronze freshly machined interior!
                vec3 brightBronze = vec3(0.98, 0.75, 0.38);
                vec3 tinRichPhase = vec3(0.88, 0.68, 0.42);
                F0 = mix(brightBronze, tinRichPhase, grainMottle * 0.38) * (1.0 + 0.05 * millMicro);

                // Subtle localized bronze tarnish halo right next to shrinkage pores
                float hs = hotSpotField(pLoc);
                float haloTarnish = smoothstep(0.88, 0.25, hs) * 0.16;
                F0 = mix(F0, vec3(0.72, 0.46, 0.22), haloTarnish);

                diffCol = vec3(0.20, 0.13, 0.050);
                rough = clamp(0.16 + 0.045 * abs(millMicro) + 0.035 * grainMottle + 0.04 * haloTarnish, 0.13, 0.28);
                metallic = 0.97;

                vec2 radDir = normalize(pLoc.xy - millCenter + vec2(1e-5));
                vec3 tangLoc = vec3(radDir.x, radDir.y, 0.0);
                mN = normalize(N + dirFromLocal(tangLoc) * (millMicro * 0.022 + millFine * 0.014));
            } else {
                // 3. Raw Internal Shrinkage Cavity Walls, Protruding Dendrites & Interdendritic Pores
                float depthIn = clamp((CUT_Z - pLoc.z) / 0.18, 0.0, 1.0);
                float crys = fbm3(pLoc * 58.0 + vec3(3.1, 6.2, 1.9));
                float dendTipGlint = smoothstep(0.42, 0.76, crys);

                // Deep oxidized Cu2O russet-brown crevices contrasting with glinting golden dendrite tips!
                vec3 deepTarnish   = vec3(0.22, 0.095, 0.048);
                vec3 midCavity     = vec3(0.56, 0.30, 0.13);
                vec3 dendTipBronze = vec3(0.96, 0.68, 0.32);

                F0 = mix(midCavity, deepTarnish, depthIn * 0.76);
                F0 = mix(F0, dendTipBronze, dendTipGlint * 0.78);

                diffCol = mix(vec3(0.095, 0.044, 0.018), vec3(0.048, 0.022, 0.011), depthIn);
                rough = clamp(0.54 - 0.28 * dendTipGlint + 0.12 * depthIn, 0.22, 0.74);
                metallic = mix(0.70, 0.95, dendTipGlint);

                vec3 dendBump = vec3(
                    noise3(pLoc * 125.0 + vec3(0.25, 0.0, 0.0)) - 0.5,
                    noise3(pLoc * 125.0 + vec3(0.0, 0.25, 0.0)) - 0.5,
                    noise3(pLoc * 125.0 + vec3(0.0, 0.0, 0.25)) - 0.5
                );
                mN = normalize(N + dendBump * 0.30);
            }

            vec3 lit = evalDirectLight(mN, V, keyDir, keyCol * shKey, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, fillDir, fillCol * shFill, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, rimDir, rimCol, diffCol, F0, rough, metallic);

            vec3 R = reflect(-V, mN);
            float NdotV = max(dot(mN, V), 0.0);
            vec3 F_env = F_Schlick(NdotV, F0);

            vec3 envSharp = sampleStudioEnv(R, rough, uLightMode);
            vec3 envBroad = sampleStudioEnv(R, min(0.88, rough * 1.95 + 0.14), uLightMode);
            vec3 envSpec = mix(envSharp, envBroad, 0.30);

            if (matId > 2.5) {
                vec3 warmInternal = vec3(0.22, 0.10, 0.040);
                if (uLightMode == 1) warmInternal = vec3(0.12);
                envSpec = mix(envSpec, warmInternal, clamp((1.0 - ao) * 0.85, 0.0, 0.75));
            } else {
                float bBounce = smoothstep(0.15, -0.45, R.y);
                vec3 benchRef = vec3(0.046, 0.048, 0.054);
                if (uLightMode == 1) benchRef = vec3(0.048);
                envSpec = mix(envSpec, benchRef, bBounce * 0.50);
            }

            float specAO = clamp(pow(ao, 0.88), 0.12, 1.0);
            lit += envSpec * F_env * specAO * 1.18;

            vec3 envDiff = sampleStudioEnv(mN, 0.94, uLightMode);
            lit += diffCol * envDiff * ao * 0.56;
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
