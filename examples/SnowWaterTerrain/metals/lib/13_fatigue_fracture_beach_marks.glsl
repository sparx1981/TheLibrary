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
    for (int i = 0; i < 5; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(11.7, 6.3);
        a *= 0.5;
    }
    return v;
}

float ridgedFbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        float n = 1.0 - abs(noise2(p) * 2.0 - 1.0);
        v += a * n * n;
        p = rot * p * 2.07 + vec2(7.3, 14.1);
        a *= 0.5;
    }
    return v;
}

// Micro-crystalline cleavage grain cell IDs (flat-faceted metallic grains, never pointy cones)
vec3 crystalCell(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    float d1 = 8.0;
    vec2 winCell = vec2(0.0);
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = i + g;
            vec2 rnd = hash22(cell + vec2(4.1, 9.7));
            vec2 r = g + 0.14 + 0.72 * rnd - f;
            float d = dot(r, r);
            if (d < d1) {
                d1 = d;
                winCell = cell;
            }
        }
    }
    vec2 orient = hash22(winCell + vec2(19.3, 3.1)) - 0.5;
    float id = hash12(winCell + vec2(7.7, 23.4));
    return vec3(orient, id);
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

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// -----------------------------------------------------------------------------
// Authentic ASM Fractography Model:
// Keyway Stress-Riser Origin -> Stepped Ratchet Marks -> Broad Velvety Concentric
// Clamshell Beach Marks -> Abrupt Granular Fast-Fracture Overload & 45° Shear Lip
// -----------------------------------------------------------------------------
const float SHAFT_R    = 0.46;
const float FLANGE_R   = 0.71;
const float FLANGE_H   = 0.13;
const vec2  ORIGIN_XZ  = vec2(-0.31, 0.27); // crack initiation right at keyway corner

vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(0.18) * q.xz;
    return q;
}

vec3 dirToLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(0.18) * q.xz;
    return q;
}

vec3 dirFromLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

struct FractureData {
    float height;        // signed displacement along fracture plane normal (meters)
    float overloadMask;  // 0 = velvety fatigue beach-mark zone, 1 = rough granular fast-fracture zone
    float arrestDark;    // 0..1 dark fretting-oxide / load-pause beach band shading
    float arrestRidge;   // 0..1 crisp specular beach-mark step edge
    float striation;     // fine cyclic micro-striation signal (crisp in Macro C=1)
    float ratchetMask;   // 0..1 stepped ratchet ledges near keyway origin
    float shearLip;      // 0..1 outer 45-degree shear lip on overload rim
};

FractureData evalFracture(vec2 xz) {
    FractureData fd;

    vec2 rel = xz - ORIGIN_XZ;
    vec2 growthDir = normalize(vec2(0.76, -0.65));
    vec2 perpDir   = vec2(-growthDir.y, growthDir.x);

    float u = dot(rel, growthDir);
    float v = dot(rel, perpDir);

    // Organic elliptical/clamshell crack-front coordinate (flattening smoothly across the shaft)
    float warp = 0.024 * (fbm2(xz * 4.2 + vec2(3.1, 7.4)) - 0.5);
    float aspect = mix(0.92, 0.58, smoothstep(0.0, 0.72, max(u, 0.0)));
    float rCrack = length(vec2(max(u, 0.0) + 0.025, v * aspect)) + warp;
    float ang = atan(v, max(u, 0.001));

    // Critical crack-front boundary where remaining ~35% ligament fails abruptly in overload
    float openShift = mix(0.0, -0.06, clamp(uOpen, 0.0, 1.0));
    float rCrit = 0.615 + openShift + 0.022 * sin(ang * 3.8 + 0.7) + 0.024 * (fbm2(xz * 6.5 + 1.9) - 0.5);
    float overMask = smoothstep(rCrit - 0.015, rCrit + 0.020, rCrack);
    fd.overloadMask = overMask;

    // 1. Broad, Sweeping, Irregularly-Spaced Clamshell Beach Marks (~9-10 major load-pause bands)
    // Non-linear Paris-law radial stretch (tighter near origin, wider bands as crack accelerates)
    float s = pow(max(rCrack, 0.001), 0.72) * 8.2;
    // Irregular multi-harmonic service-load arrest sequence (distinct alternating broad/narrow clamshell bands!)
    float bandA = sin(s * PI);
    float bandB = sin(s * 2.15 * PI + 0.9);
    float bandC = cos(s * 0.52 * PI - 0.4);
    float combinedBand = 0.52 * bandA + 0.30 * bandB + 0.18 * bandC;

    // Smooth terraced elevation + crisp arrest-pause ridges (velvety, NEVER corrugated!)
    float arrestRidge = pow(max(0.5 + 0.5 * bandA, 0.0), 4.5) * (0.65 + 0.35 * smoothstep(-0.3, 0.7, bandC))
                      + pow(max(0.5 + 0.5 * bandB, 0.0), 6.0) * 0.45;
    // Darkened fretting-oxide bands sitting inside quiet growth troughs & right behind arrest steps
    float arrestDark = smoothstep(-0.15, 0.68, combinedBand) * 0.68 + arrestRidge * 0.38;

    float beachH = (0.0036 * combinedBand + 0.0028 * arrestRidge) * (1.0 - overMask);

    // Subtle fine cyclic micro-striations inside each broad beach band (readable in Macro C=1)
    float microStr = sin(s * 14.5 * PI + 1.2 * fbm2(xz * 18.0));
    float fineH = 0.00055 * microStr * (1.0 - overMask);
    fd.striation = microStr * (1.0 - overMask);

    // 2. Crisp Stepped Ratchet Marks fanning FORWARD from the keyway stress-riser corners ONLY!
    // (Never radiating backward behind the keyway walls)
    float forwardCone = smoothstep(-0.015, 0.045, u) * smoothstep(1.25, 0.65, abs(ang));
    float originEnv = smoothstep(0.32, 0.03, rCrack) * smoothstep(-0.005, 0.035, rCrack) * forwardCone;
    float rCoord = ang * 4.2 + 0.22 * sin(rCrack * 10.0) + 0.15;
    float rFrac = fract(rCoord);
    float ratchetTerrace = (smoothstep(0.12, 0.26, rFrac) - 0.5);
    float ratchetCliff = exp(-30.0 * (rFrac - 0.19) * (rFrac - 0.19));
    float ratchetH = 0.0082 * ratchetTerrace * originEnv;
    fd.ratchetMask = clamp(ratchetCliff * originEnv * 1.45, 0.0, 1.0);

    // Delicate radial river steps propagating across the velvety fatigue zone
    float river = (fbm2(vec2(ang * 14.0, rCrack * 3.5)) - 0.5) * 0.0026 * (1.0 - overMask);

    // 3. Fast-Fracture Overload Zone: Fibrous/Granular Torn Metal (NO spiky Voronoi cones!)
    vec2 qOver = xz * 10.5 + vec2(2.3, 5.1);
    float macroTear = (fbm2(qOver) - 0.5) * 0.034;
    float fibrousRidge = (ridgedFbm2(qOver * 2.4 + vec2(macroTear * 14.0)) - 0.45) * 0.016;
    float granularMicro = (fbm2(xz * 48.0 + vec2(7.1, 3.3)) - 0.5) * 0.0075;
    // Abrupt recessed/stepped ductile tear boundary cliff at rCrit
    float cliffStep = 0.018 * overMask;
    float overloadH = (cliffStep + macroTear + fibrousRidge + granularMicro) * overMask;

    // 4. 45-degree Slanted Ductile Shear Lip along final outer shaft rim of overload crescent
    float rShaft = length(xz);
    float lipMask = smoothstep(SHAFT_R - 0.064, SHAFT_R - 0.005, rShaft) * overMask;
    float shearLipH = 0.032 * lipMask * lipMask;
    fd.shearLip = lipMask;

    // Gentle natural macro dish curvature across fracture plane
    float macroDish = -0.014 * (rCrack - 0.34) * (rCrack - 0.34);

    fd.height = macroDish + beachH + fineH + ratchetH + river + overloadH + shearLipH;
    fd.arrestDark = clamp(arrestDark * (1.0 - overMask), 0.0, 1.0);
    fd.arrestRidge = clamp(arrestRidge * (1.0 - overMask), 0.0, 1.0);
    return fd;
}

float fracturePlaneY(vec2 xz) {
    return 0.62 - 0.33 * xz.y + 0.06 * xz.x;
}

// Material IDs: 1 = bolted mounting flange, 2 = machined shaft exterior, 3 = fatigue fracture face
vec2 mapHeroMat(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Machined Circular Mounting Flange at Base (y = 0.0 .. FLANGE_H)
    vec3 pFlange = p - vec3(0.0, FLANGE_H * 0.5, 0.0);
    float dFlange = sdCylinder(pFlange, FLANGE_R - 0.016, FLANGE_H * 0.5 - 0.016) - 0.016;
    vec2 qBolt = abs(p.xz);
    vec2 boltCenter = vec2(0.410, 0.410);
    float dHoleR = length(qBolt - boltCenter);
    float dBoltCyl = dHoleR - 0.058;
    float dBoltSink = (dHoleR - (0.080 - (FLANGE_H - p.y))) * 0.70710678;
    float dBolts = max(min(dBoltCyl, dBoltSink), -p.y - 0.02);
    dFlange = smax(dFlange, -dBolts, 0.004);
    dFlange = max(dFlange, -p.y);

    // 2. Stepped Shaft Collar & Main Cylindrical Alloy-Steel Drive Shaft
    vec3 pCollar = p - vec3(0.0, 0.165, 0.0);
    float dCollar = sdCylinder(pCollar, SHAFT_R + 0.052, 0.062) - 0.012;

    vec3 pShaft = p - vec3(0.0, 0.54, 0.0);
    float dShaft = sdCylinder(pShaft, SHAFT_R, 0.54);

    float dBody = smin(dFlange, dCollar, 0.016);
    dBody = smin(dBody, dShaft, 0.024);

    // 3. Machined Axial Keyway Slot (bounded strictly above collar at y >= 0.25)
    vec2 keyDir = normalize(ORIGIN_XZ);
    vec2 keyPerp = vec2(-keyDir.y, keyDir.x);
    vec3 pKey = vec3(
        dot(p.xz, keyDir) - (SHAFT_R - 0.044),
        p.y - 0.62,
        dot(p.xz, keyPerp)
    );
    float dKeyway = sdBox(pKey, vec3(0.082, 0.35, 0.062)) - 0.005;
    dBody = smax(dBody, -dKeyway, 0.005);

    // 4. Angled Fatigue Fracture Surface slicing across the top of the shaft
    float baseY = fracturePlaneY(p.xz);
    float fractDisp = 0.0;
    if (abs(p.y - baseY) < 0.11 && length(p.xz) < SHAFT_R + 0.07) {
        FractureData fd = evalFracture(p.xz);
        fractDisp = fd.height;
    }
    float dFract = (p.y - (baseY + fractDisp)) * 0.946;

    float dHero = smax(dBody, dFract, 0.0032);
    dHero = max(dHero, -p.y);

    float matId = 2.0;
    if (dFract > dBody - 0.003 && p.y > 0.25) {
        matId = 3.0;
    } else if (p.y < FLANGE_H + 0.022 && length(p.xz) > SHAFT_R + 0.03) {
        matId = 1.0;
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
    for (int i = 0; i < 5; i++) {
        float h = 0.010 + 0.042 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.2 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
// Studio Environment & GGX Microfacet PBR
// -----------------------------------------------------------------------------
vec3 sampleStudioEnv(vec3 dir, float rough, int lightMode) {
    vec3 d = normalize(dir);
    float y = d.y;

    vec3 botCol = vec3(0.036, 0.040, 0.046);
    vec3 midCol = vec3(0.110, 0.120, 0.138);
    vec3 topCol = vec3(0.25, 0.27, 0.31);

    vec3 env = mix(botCol, midCol, smoothstep(-0.22, 0.16, y));
    env = mix(env, topCol, smoothstep(0.12, 0.85, y));

    float sharp = mix(48.0, 3.2, rough);
    float phase = getPhase();
    float lSweep = sin(TAU * phase) * 0.24;

    vec3 s1 = normalize(vec3(-0.46 + lSweep, 0.72, 0.52));
    vec3 s2 = normalize(vec3( 0.80, 0.42, 0.42 - lSweep * 0.5));
    vec3 s3 = normalize(vec3(-0.14, 0.56, -0.82));

    float b1 = pow(max(dot(d, s1), 0.0), sharp);
    float b2 = pow(max(dot(d, s2), 0.0), sharp * 0.72);
    float b3 = pow(max(dot(d, s3), 0.0), sharp * 0.85);

    if (lightMode == 2) {
        vec3 sg = normalize(vec3(0.92, 0.22, 0.32));
        env += vec3(2.45, 2.26, 2.02) * pow(max(dot(d, sg), 0.0), sharp * 0.9);
        env += vec3(0.45, 0.52, 0.62) * b1 * 0.45;
    } else if (lightMode == 3) {
        env += vec3(2.85, 2.95, 3.10) * b3;
        env += vec3(0.55, 0.58, 0.64) * b2 * 0.5;
    } else {
        env += vec3(2.12, 2.02, 1.92) * b1;
        env += vec3(0.84, 0.94, 1.10) * b2;
        env += vec3(1.16, 1.20, 1.30) * b3;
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
        // ~2.5x macro close-up spanning sweeping velvety beach marks & abrupt granular overload zone
        ro = vec3(0.20 + drift * 0.45, 1.24, 0.90 - drift * 0.25);
        ta = vec3(0.04, 0.59, -0.02);
        fov = 2.65;
    } else {
        // Clean 3/4 establishing view framing the entire bolted flange, keyway notch & fracture face
        ro = vec3(0.88 + drift, 1.76, 2.34 - drift * 0.35);
        ta = vec3(0.0, 0.36, 0.02);
        fov = 1.94;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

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
        t += clamp(d * 0.58, 0.0002, 0.22);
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
            keyDir  = normalize(vec3(-0.62 + lSweep, 0.52, 0.58));
            fillDir = normalize(vec3( 0.78, 0.46, 0.42));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.55);
            fillCol = vec3(1.05);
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
            keyDir  = normalize(vec3(-0.62 + lSweep, 0.50, 0.58));
            fillDir = normalize(vec3( 0.78, 0.46, 0.42));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.60, 2.50, 2.38);
            fillCol = vec3(0.92, 1.00, 1.14);
            rimCol  = vec3(1.22, 1.28, 1.38);
        }

        vec3 shOrig = p + N * 0.014;
        float shKey = softShadowHero(shOrig, keyDir, 5.0, 9.0);
        float shFill = softShadowHero(shOrig, fillDir, 5.0, 6.5);
        float ao = calcAO(p, N);

        if (isBench) {
            float g1 = fbm2(p.xz * 4.0 + vec2(1.9, 4.7));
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
            vec3 F0 = vec3(0.68, 0.70, 0.74);
            vec3 diffCol = vec3(0.09, 0.095, 0.105);
            float rough = 0.32;
            float metallic = 0.94;
            vec3 mN = N;

            if (matId < 2.5) {
                // 1 & 2: Oil-darkened / fine-turned 4340 alloy-steel drive shaft & mounting flange
                float rXZ = length(pLoc.xz);
                float turnCoord = (matId < 1.5) ? rXZ : pLoc.y;
                // Multi-frequency fine lathe micro-grain (eliminates coarse horizontal moire rings)
                float latheFine = (noise2(vec2(turnCoord * 165.0, atan(pLoc.z, pLoc.x) * 3.5)) - 0.5);
                float oilPatina = fbm2(vec2(atan(pLoc.z, pLoc.x) * 3.0, pLoc.y * 5.0));

                vec3 darkSteel = mix(vec3(0.28, 0.30, 0.34), vec3(0.42, 0.44, 0.48), smoothstep(0.32, 0.80, oilPatina));
                if (matId < 1.5) {
                    darkSteel = mix(darkSteel, vec3(0.54, 0.56, 0.60), 0.45);
                }
                F0 = darkSteel * (1.0 + 0.07 * latheFine);
                diffCol = vec3(0.060, 0.064, 0.070);
                rough = clamp(0.34 + 0.14 * oilPatina + 0.04 * latheFine, 0.22, 0.56);
                metallic = 0.91;

                vec3 turnAxis = (matId < 1.5) ? normalize(vec3(pLoc.x, 0.0, pLoc.z) + vec3(1e-5)) : vec3(0.0, 1.0, 0.0);
                mN = normalize(N + dirFromLocal(turnAxis) * latheFine * 0.038);
            } else {
                // 3: Exposed Fatigue Fracture Face
                FractureData fd = evalFracture(pLoc.xz);

                const float eps = 0.0012;
                float hC = fd.height;
                float hX = evalFracture(pLoc.xz + vec2(eps, 0.0)).height;
                float hZ = evalFracture(pLoc.xz + vec2(0.0, eps)).height;
                vec2 grad = vec2(hX - hC, hZ - hC) / eps;

                // Micro-crystalline flat cleavage facets inside overload zone (sparkling steel grain!)
                vec3 crys = crystalCell(pLoc.xz * 72.0);
                vec3 microVelvet = vec3(
                    noise2(pLoc.xz * 220.0 + vec2(1.3, 4.7)) - 0.5,
                    0.0,
                    noise2(pLoc.xz * 220.0 + vec2(9.1, 2.8)) - 0.5
                );
                vec3 crystalFacetTilt = vec3(crys.x, 0.0, crys.y) * 0.54 * fd.overloadMask * (1.0 - fd.shearLip * 0.7);
                vec3 locPerturb = vec3(-grad.x * 0.28, 0.0, -grad.y * 0.28)
                                + microVelvet * mix(0.055, 0.28, fd.overloadMask)
                                + crystalFacetTilt;
                mN = normalize(N + dirFromLocal(locPerturb));

                // Velvety burnished silver-steel propagation zone with distinct warm-bronze/slate fretting arrest bands
                vec3 burnishedSilver = vec3(0.80, 0.82, 0.85);
                vec3 frettingOxide   = vec3(0.38, 0.31, 0.25);
                vec3 beachF0 = mix(burnishedSilver, frettingOxide, fd.arrestDark * 0.78);
                // Crisp specular edge highlight right along major beach-mark arrest ridges & ratchet ledges
                beachF0 = mix(beachF0, vec3(0.90, 0.91, 0.94), clamp(fd.arrestRidge * 0.34 + fd.ratchetMask * 0.36, 0.0, 0.55));
                beachF0 *= (1.0 + 0.055 * fd.striation);

                // Matte granular crystalline fast-fracture overload zone (darker matte silver-gray + micro-sparkle)
                float facetGlint = mix(0.74, 1.26, pow(crys.z, 2.2));
                vec3 overloadF0 = vec3(0.54, 0.56, 0.59) * facetGlint;
                overloadF0 = mix(overloadF0, vec3(0.78, 0.80, 0.83), fd.shearLip * 0.65);

                F0 = mix(beachF0, overloadF0, fd.overloadMask);

                // Signature roughness contrast: silky velvety beach zone (0.25..0.44) vs matte granular tear (0.56..0.72)
                float beachRough = mix(0.25, 0.44, fd.arrestDark);
                float overRough  = mix(0.56, 0.72, 1.0 - crys.z * 0.6) * mix(1.0, 0.64, fd.shearLip);
                rough = mix(beachRough, overRough, fd.overloadMask);

                diffCol = mix(vec3(0.095, 0.088, 0.082), vec3(0.145, 0.150, 0.160), fd.overloadMask);
                metallic = mix(0.94, 0.82, fd.overloadMask);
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

            float bBounce = smoothstep(0.15, -0.45, R.y);
            vec3 benchRef = vec3(0.046, 0.048, 0.054);
            if (uLightMode == 1) benchRef = vec3(0.048);
            envSpec = mix(envSpec, benchRef, bBounce * 0.50);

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
