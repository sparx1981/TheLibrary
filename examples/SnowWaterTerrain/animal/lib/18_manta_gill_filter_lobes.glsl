#version 300 es
// Manta gill filter lobes (Mobulid ricochet cross-flow filtration apparatus)
// Detailed standalone procedural GLSL ES 3.00 study of paired curved cartilaginous
// branchial gill arches with articulated lobe socket collars, dense Venetian-blind
// arrays of melanistic charcoal-and-pearl wing-profiled filter lobes (thickened
// leading keel ribs, concave hydrodynamic vortex channels, stepped transverse vane
// micro-ribs, and scalloped terminal filtering papillae), deeply recessed dark
// crimson-wine respiratory holobranch filaments, and ricocheting golden copepod motes.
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
const float MAT_CHAMBER  = 0.0; // Deep abyssal oceanic buccal chamber
const float MAT_ARCH     = 1.0; // Articulated cartilaginous branchial gill arch bar
const float MAT_LOBE     = 2.0; // Melanistic smoked-charcoal & translucent pearl filter lobe vane
const float MAT_RIB      = 3.0; // Obsidian-charcoal melanistic leading-edge keel rib
const float MAT_FILAMENT = 4.0; // Deep recessed wine-crimson respiratory holobranch filaments
const float MAT_PLANKTON = 5.0; // Golden-amber ricocheting micro-plankton motes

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
    for (int i = 0; i < 3; i++) {
        v += a * noise3(p);
        p = p * 2.04 + vec3(7.3, 15.1, 11.9);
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

vec2 sdCapsuleT(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return vec2(length(pa - ba * h) - mix(ra, rb, h), h);
}

// -----------------------------------------------------------------------------
// Branchial Arch Geometry & Respiratory Pumping Kinematics (3.0s seamless loop)
// -----------------------------------------------------------------------------
const float LOBE_PITCH = 0.102;

float gillPhase() {
    return fract(uTime / 3.0);
}

float archCurveZ(float x, float archSide) {
    float ph = gillPhase();
    float openAmt = clamp(uOpen, 0.0, 1.0);
    float breath = 0.022 * sin(TAU * ph);
    float halfGap = 0.36 + 0.095 * openAmt + breath;
    return archSide * halfGap + 0.10 * cos(x * 1.15);
}

float archCurveY(float x) {
    float ph = gillPhase();
    return 0.22 + 0.050 * cos(x * 1.08) + 0.015 * sin(TAU * ph - x * 1.5);
}

// -----------------------------------------------------------------------------
// Single Wing-Profiled Mobulid Filter Lobe SDF
// Dense Venetian-blind hydrofoil vanes with melanistic leading keel, concave
// vortex scoop channel, fine parallel vane ribs & scalloped marginal papillae!
// -----------------------------------------------------------------------------
vec3 sdFilterLobe(vec3 p, float idx, float archSide) {
    float ph = gillPhase();
    float x0 = idx * LOBE_PITCH;
    float z0 = archCurveZ(x0, archSide);
    float y0 = archCurveY(x0);
    vec3 root = vec3(x0, y0, z0);

    vec3 bCenter = root + vec3(0.03, 0.13, -archSide * 0.15);
    float bDist = length(p - bCenter) - 0.28;
    if (bDist > 0.08) {
        return vec3(bDist, MAT_LOBE, 0.0);
    }

    vec3 q = p - root;
    q.z *= -archSide;

    // Oblique Venetian-blind hydrofoil pitch (~38 deg) + traveling hydraulic flutter wave!
    float flutter = 0.085 * sin(TAU * ph - idx * 0.45 + archSide * 0.5);
    float pitchAng = 0.64 + flutter;
    q.xy = rot2(-pitchAng) * q.xy;
    q.yz = rot2(0.36) * q.yz;

    float spanLen = 0.325;
    float u = clamp(q.z / spanLen, 0.0, 1.0);

    float chordEnv = sin(pow(clamp(u, 0.001, 0.999), 0.66) * PI);
    float chordW = 0.014 + 0.058 * chordEnv;
    float sweepX = -0.026 * u * u + 0.016 * sin(u * PI);
    float cx = q.x - sweepX;
    float cNorm = clamp(cx / max(chordW, 0.01), -1.3, 1.3);

    // Deep concave hydrodynamic vortex scoop channel + fine stepped transverse ribs!
    float camberY = 0.028 * (1.0 - cNorm * cNorm) - 0.014 * cNorm + 0.022 * sin(u * PI * 0.85);
    float thick = mix(0.0092, 0.0036, smoothstep(0.0, 0.95, u)) * (0.58 + 0.55 * max(0.0, 1.0 - cNorm * cNorm));
    float vaneRibs = 0.0020 * sin(u * 54.0 - cNorm * 8.0) * smoothstep(0.08, 0.92, u)
                   + 0.0008 * sin(u * 115.0) * smoothstep(0.15, 0.92, u);

    // Crisp scalloped terminal filtering papillae / marginal denticles fringing the curved outer lip!
    float dentAng = atan(cx, max(q.z - 0.04, 0.01));
    float papillae = 0.0092 * pow(0.5 + 0.5 * cos(dentAng * 34.0 + u * 24.0), 3.0)
                   * smoothstep(0.32, 0.96, u);

    float dChord = abs(cx) - (chordW + papillae);
    float dSpan  = max(-q.z, q.z - (spanLen + papillae * 0.85));
    vec2 leafUV  = vec2(cx / max(chordW + papillae, 0.01), (q.z - spanLen * 0.50) / (spanLen * 0.52 + papillae * 0.5));
    float dLeafPlan = (length(leafUV) - 1.0) * 0.068;
    float dPlan = smax(dLeafPlan, max(dChord * 0.75, dSpan), 0.009);

    float dVane = smax(dPlan, abs(q.y - (camberY + vaneRibs)) - thick, 0.0048);

    // Thickened dark melanistic leading-edge structural keel rib
    vec3 r0 = vec3(-0.008,  0.005, 0.000);
    vec3 r1 = vec3(-0.036,  0.020, spanLen * 0.42);
    vec3 r2 = vec3(-0.038,  0.026, spanLen * 0.80);
    vec3 r3 = vec3(-0.012,  0.016, spanLen * 0.98);
    vec2 k0 = sdCapsuleT(q, r0, r1, 0.0102, 0.0085);
    vec2 k1 = sdCapsuleT(q, r1, r2, 0.0085, 0.0066);
    vec2 k2 = sdCapsuleT(q, r2, r3, 0.0066, 0.0036);
    float dRib = smin(smin(k0.x, k1.x, 0.005), k2.x, 0.005);

    float dLobe = smin(dVane, dRib, 0.0055);
    float matId = (dRib < dVane + 0.003) ? MAT_RIB : MAT_LOBE;
    // Aux encodes melanistic dark interior/rim vs thin translucent fringed trailing edge!
    float rimEdge = smoothstep(0.76, 1.0, length(leafUV));
    float edgeTrans = clamp(u * 0.50 + smoothstep(-0.62, 0.88, cNorm) * 0.52 - rimEdge * 0.30, 0.0, 1.0);
    float aux = (matId == MAT_RIB) ? u : edgeTrans;

    return vec3(dLobe * 0.82, matId, aux);
}

// -----------------------------------------------------------------------------
// Articulated Cartilaginous Branchial Arches & Deeply Recessed Crimson Filaments
// -----------------------------------------------------------------------------
vec3 sdArchesAndFilaments(vec3 p) {
    float dBest = 1e5;
    float matBest = MAT_ARCH;
    float auxBest = 0.0;

    for (int ai = 0; ai < 2; ai++) {
        float archSide = (ai == 0) ? -1.0 : 1.0;
        float az = archCurveZ(p.x, archSide);
        float ay = archCurveY(p.x);

        vec3 q = vec3(p.x, p.y - ay, p.z - az);
        // Sleek sculpted cartilaginous branchial arch strut with dorsal vascular groove
        // and rhythmic socket collars where each filter lobe base articulates!
        vec2 eArch = vec2(q.z / 0.044, (q.y + 0.012) / 0.036);
        float dArch = (length(eArch) - 1.0) * 0.036;
        float socketCollar = 0.0044 * pow(0.5 + 0.5 * cos(p.x * (TAU / LOBE_PITCH)), 2.0) * smoothstep(-0.02, 0.025, q.y);
        float dorsalSulcus = 0.0042 * exp(-((q.z * archSide - 0.008) * (q.z * archSide - 0.008)) / (0.014 * 0.014)) * smoothstep(0.0, 0.03, q.y);
        dArch = dArch - socketCollar + dorsalSulcus;
        dArch = smax(dArch, abs(p.x) - 1.65, 0.05);

        if (dArch < dBest) {
            dBest = dArch;
            matBest = MAT_ARCH;
            auxBest = clamp((q.y + 0.045) / 0.085 - dorsalSulcus * 35.0, 0.0, 1.0);
        }

        // Deeply recessed, delicate dark wine-crimson respiratory holobranch filaments
        // tucked discreetly UNDERNEATH the outer edge of each arch (anatomically subordinate!)
        vec3 qf = vec3(p.x, p.y - (ay - 0.048), (p.z - az) * archSide - 0.034);
        if (abs(qf.y) < 0.048 && abs(qf.z) < 0.070) {
            float dFilBase = sdEllipsoid(vec3(0.0, qf.y, qf.z), vec3(1.0, 0.019, 0.042));
            // Fine dense vascular respiratory lamellae
            float lamella = 0.0032 * sin(p.x * 225.0 + qf.z * 32.0);
            float dFil = max(dFilBase + lamella, abs(p.x) - 1.60);
            if (dFil < dBest) {
                dBest = dFil;
                matBest = MAT_FILAMENT;
                auxBest = 0.5 + 0.5 * sin(p.x * 225.0 + qf.z * 32.0);
            }
        }
    }

    return vec3(dBest * 0.86, matBest, auxBest);
}

// -----------------------------------------------------------------------------
// Ricocheting Golden Copepod / Micro-Plankton Stream (Cross-Flow Mechanism!)
// Strictly cleared ABOVE the filter lobe tips so every mote reads whole & crisp!
// -----------------------------------------------------------------------------
vec3 sdRicochetPlankton(vec3 p) {
    if (p.y < 0.32 || p.y > 0.68 || abs(p.z) > 0.28 || abs(p.x) > 1.45) {
        return vec3(1e5, MAT_PLANKTON, 0.0);
    }

    float ph = gillPhase();
    float dBest = 1e5;
    float auxBest = 0.0;

    for (int i = 0; i < 12; i++) {
        float fi = float(i);
        float uFlow = fract(ph + fi / 12.0 + 0.025 * sin(fi * 4.1));
        float px = mix(-1.26, 1.26, uFlow);

        // Keep strictly centered inside the open cross-flow canyon above the vortex slots!
        float pz = 0.14 * sin(fi * 2.45 + 0.5) + 0.03 * cos(px * 2.4 + fi);
        float hopPhase = fract(px / LOBE_PITCH + 0.30);
        float ricochetHop = 0.026 * abs(sin(hopPhase * PI));
        // Cleanly elevated above highest lobe crests so zero clipping with lobe vanes!
        float py = archCurveY(px) + 0.215 + 0.028 * sin(fi * 2.1) + ricochetHop;

        vec3 dp = p - vec3(px, py, pz);
        if (dot(dp, dp) > 0.008) continue;

        float endFade = smoothstep(0.0, 0.08, uFlow) * smoothstep(1.0, 0.92, uFlow);
        if (endFade < 0.05) continue;

        float rScale = mix(0.0095, 0.0130, fract(fi * 0.618));
        // Tapered organic copepod body + tiny tail urosome
        float dBody = sdEllipsoid(dp, vec3(rScale * 1.45, rScale * 0.68, rScale * 0.78) * endFade);
        vec2 tailCap = sdCapsuleT(dp, vec3(-rScale * 1.1, 0.0, 0.0) * endFade, vec3(-rScale * 2.3, -rScale * 0.15, 0.0) * endFade, rScale * 0.32 * endFade, rScale * 0.10 * endFade);
        float dP = smin(dBody, tailCap.x, rScale * 0.35 * endFade);
        if (dP < dBest) {
            dBest = dP;
            auxBest = clamp(ricochetHop / 0.026, 0.0, 1.0);
        }
    }

    return vec3(dBest, MAT_PLANKTON, auxBest);
}

// -----------------------------------------------------------------------------
// Complete Manta Gill Filter Apparatus Hero SDF
// -----------------------------------------------------------------------------
vec3 mapHeroFull(vec3 p) {
    if (abs(p.x) > 1.80 || abs(p.z) > 0.80 || p.y > 0.72 || p.y < 0.02) {
        vec3 q = max(abs(p - vec3(0.0, 0.30, 0.0)) - vec3(1.68, 0.34, 0.66), 0.0);
        return vec3(length(q) + 0.04, MAT_ARCH, 0.0);
    }

    vec3 best = sdArchesAndFilaments(p);

    float fEst = floor(p.x / LOBE_PITCH + 0.5);
    for (int ai = 0; ai < 2; ai++) {
        float archSide = (ai == 0) ? -1.0 : 1.0;
        float zArch = archCurveZ(p.x, archSide);
        if (archSide < 0.0 && p.z > zArch + 0.42) continue;
        if (archSide > 0.0 && p.z < zArch - 0.42) continue;

        for (int k = 0; k < 5; k++) {
            float off = (k == 0) ? 0.0 : ((k == 1) ? -1.0 : ((k == 2) ? 1.0 : ((k == 3) ? -2.0 : 2.0)));
            float idx = fEst + off;
            if (idx < -15.0 || idx > 15.0) continue;
            vec3 sl = sdFilterLobe(p, idx, archSide);
            if (sl.x < best.x) best = sl;
        }
    }

    vec3 plk = sdRicochetPlankton(p);
    if (plk.x < best.x) best = plk;

    return best;
}

float mapHero(vec3 p) {
    return mapHeroFull(p).x;
}

float mapFloor(vec3 p) {
    float h = -0.02 + 0.016 * cos(p.z * 2.4) + 0.007 * sin(p.x * 3.0 + p.z * 2.0);
    return (p.y - h) * 0.90;
}

float mapScene(vec3 p) {
    return min(mapFloor(p), mapHero(p));
}

// -----------------------------------------------------------------------------
// Unit-Weight Tetrahedral Normals (Quilez)
// -----------------------------------------------------------------------------
vec3 calcNormalHero(vec3 p) {
    const float h = 0.00040;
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
    float t = 0.016;
    for (int i = 0; i < 46; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        t += max(h, 0.009);
        if (res < 0.01 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.006 + 0.024 * float(i * i) / 25.0;
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.7 * occ, 0.14, 1.0);
}

// -----------------------------------------------------------------------------
// Deep Pelagic Marine-Anatomy Studio Lighting & PBR Shading
// -----------------------------------------------------------------------------
vec3 evalEnv(vec3 rd, int lightMode) {
    float y = clamp(rd.y, -1.0, 1.0);
    vec3 lowCol  = vec3(0.015, 0.032, 0.052);
    vec3 midCol  = vec3(0.036, 0.074, 0.108);
    vec3 highCol = vec3(0.084, 0.148, 0.198);

    if (lightMode == 1) {
        lowCol  = vec3(0.050);
        midCol  = vec3(0.112);
        highCol = vec3(0.200);
    } else if (lightMode == 2) {
        lowCol  = vec3(0.014, 0.028, 0.044);
        midCol  = vec3(0.032, 0.062, 0.090);
        highCol = vec3(0.072, 0.122, 0.164);
    } else if (lightMode == 3) {
        lowCol  = vec3(0.022, 0.046, 0.068);
        midCol  = vec3(0.058, 0.108, 0.148);
        highCol = vec3(0.128, 0.198, 0.248);
    }

    vec3 env = mix(lowCol, midCol, smoothstep(-0.25, 0.22, y));
    env = mix(env, highCol, smoothstep(0.20, 0.85, y));

    vec3 keyDir = (lightMode == 2) ? normalize(vec3(-0.92, 0.20,  0.34))
                : (lightMode == 3) ? normalize(vec3( 0.06, 0.34,  0.94))
                :                    normalize(vec3(-0.48, 0.70, -0.52));
    vec3 fillDir = normalize(vec3(0.75, 0.45, 0.48));
    vec3 rimDir  = normalize(vec3(0.18, 0.38, 0.91));

    vec3 keyTint  = (lightMode == 1) ? vec3(1.0) : vec3(0.96, 1.02, 1.06);
    vec3 fillTint = (lightMode == 1) ? vec3(0.84) : vec3(0.64, 0.86, 1.08);
    vec3 rimTint  = (lightMode == 1) ? vec3(0.96) : vec3(0.90, 1.02, 1.08);

    env += smoothstep(0.84, 0.97, dot(rd, keyDir))  * 0.86 * keyTint;
    env += smoothstep(0.76, 0.95, dot(rd, fillDir)) * 0.34 * fillTint;
    env += smoothstep(0.84, 0.97, dot(rd, rimDir))  * ((lightMode == 3) ? 1.38 : 0.70) * rimTint;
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
        outCol += sssTint * sssAmt * (wrap * 0.42 + back * 0.92) * lightCol;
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
        // ~2.5x Macro looking obliquely down the dense Venetian-blind hydrofoil channel
        // of dark melanistic filter lobes, concave vortex scoops, scalloped papillae & motes!
        ro = vec3(-0.62, 0.72, -0.44);
        ta = vec3( 0.06, 0.34,  0.04);
        focal = 2.28;
    } else {
        ro = vec3(-0.48, 1.24, -1.52);
        ta = vec3( 0.02, 0.28,  0.02);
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
        t += clamp(d * 0.54, 0.00018, 0.14);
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
        float matId = isFloor ? MAT_CHAMBER : hInfo.y;
        float aux   = isFloor ? 0.0 : hInfo.z;

        vec3 albedo = vec3(0.35);
        float rough = 0.45;
        vec3 F0 = vec3(0.042);
        float clearcoat = 0.0;
        float ccRough = 0.16;
        float sssAmt = 0.0;
        vec3 sssTint = vec3(0.0);

        if (matId == MAT_CHAMBER) {
            float ph = gillPhase();
            float grain = fbm3(p * 6.5);
            float caustic = 0.5 + 0.5 * sin(p.x * 7.5 + sin(p.z * 5.2 + TAU * ph) * 1.4)
                          * cos(p.z * 6.8 - TAU * ph);
            float rad = smoothstep(3.6, 0.3, length(p.xz));
            vec3 baseCh = mix(vec3(0.018, 0.036, 0.054), vec3(0.044, 0.084, 0.114), rad);
            albedo = baseCh * (0.90 + 0.18 * grain) + vec3(0.014, 0.032, 0.042) * pow(caustic, 3.0) * rad;
            rough = 0.74;
            F0 = vec3(0.030);
        } else if (matId == MAT_ARCH) {
            // Articulated smoked-slate & warm translucent bone-grey cartilaginous arch bar
            float gran = fbm3(p * 26.0);
            vec3 cartLow  = vec3(0.09, 0.10, 0.13);
            vec3 cartHigh = vec3(0.28, 0.27, 0.29);
            albedo = mix(cartLow, cartHigh, clamp(aux, 0.0, 1.0)) * (0.86 + 0.24 * gran);
            rough = 0.44;
            F0 = vec3(0.040);
            clearcoat = 0.20;
            ccRough = 0.18;
            sssAmt = 0.14;
            sssTint = vec3(0.48, 0.45, 0.50);
        } else if (matId == MAT_LOBE) {
            // Authentic Mobula birostris dark velvety melanistic charcoal-slate filter lobe
            // graduating into translucent smoky-parchment pearl along the scalloped trailing edge!
            float stria  = noise3(p * 64.0);
            float mottle = fbm3(p * 18.0 + vec3(1.7, 3.2, 5.4));
            vec3 baseDark  = vec3(0.042, 0.046, 0.064);
            vec3 midSmoked = vec3(0.16, 0.16, 0.20);
            vec3 edgePearl = vec3(0.46, 0.43, 0.40);
            albedo = mix(baseDark, midSmoked, smoothstep(0.06, 0.54, aux));
            albedo = mix(albedo, edgePearl, smoothstep(0.50, 0.96, aux));
            albedo *= (0.84 + 0.28 * mottle) * (0.90 + 0.18 * stria);
            rough = 0.36;
            F0 = vec3(0.044);
            clearcoat = 0.28;
            ccRough = 0.16;
            sssAmt = mix(0.08, 0.42, aux);
            sssTint = vec3(0.66, 0.62, 0.60);
        } else if (matId == MAT_RIB) {
            // Deep obsidian-charcoal melanistic leading-edge keel rib!
            float gran = noise3(p * 48.0);
            vec3 melanDark = vec3(0.025, 0.030, 0.044);
            vec3 melanTip  = vec3(0.12, 0.12, 0.16);
            albedo = mix(melanDark, melanTip, smoothstep(0.28, 0.95, aux)) * (0.88 + 0.22 * gran);
            rough = 0.30;
            F0 = vec3(0.048);
            clearcoat = 0.40;
            ccRough = 0.13;
            sssAmt = 0.06;
            sssTint = vec3(0.28, 0.24, 0.34);
        } else if (matId == MAT_FILAMENT) {
            // Deep recessed oxygenated wine-crimson vascular respiratory lamellae (subordinate!)
            vec3 crimDark = vec3(0.075, 0.012, 0.022);
            vec3 crimTip  = vec3(0.210, 0.030, 0.046);
            albedo = mix(crimDark, crimTip, aux);
            rough = 0.46;
            F0 = vec3(0.038);
            clearcoat = 0.18;
            ccRough = 0.20;
            sssAmt = 0.22;
            sssTint = vec3(0.48, 0.08, 0.10);
        } else {
            // MAT_PLANKTON: Glowing translucent golden-amber copepod motes skimming above slots!
            albedo = mix(vec3(0.76, 0.46, 0.12), vec3(0.98, 0.78, 0.32), aux);
            rough = 0.20;
            F0 = vec3(0.052);
            clearcoat = 0.44;
            ccRough = 0.10;
            sssAmt = 0.88;
            sssTint = vec3(1.00, 0.78, 0.30);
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
            keyDir  = normalize(vec3(-0.48, 0.70, -0.52));
            fillDir = normalize(vec3( 0.75, 0.45,  0.48));
            rimDir  = normalize(vec3( 0.18, 0.38,  0.91));
            keyCol  = vec3(2.80);
            fillCol = vec3(0.70);
            rimCol  = vec3(1.12);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3(-0.92, 0.20,  0.34));
            fillDir = normalize(vec3( 0.76, 0.32, -0.56));
            rimDir  = normalize(vec3( 0.16, 0.30,  0.94));
            keyCol  = vec3(3.30, 3.12, 2.82);
            fillCol = vec3(0.42, 0.60, 0.78);
            rimCol  = vec3(1.08, 1.22, 1.32);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3( 0.06, 0.34,  0.94));
            fillDir = normalize(vec3(-0.54, 0.56, -0.62));
            rimDir  = normalize(vec3( 0.32, 0.40,  0.86));
            keyCol  = vec3(3.70, 3.80, 3.76);
            fillCol = vec3(0.48, 0.70, 0.90);
            rimCol  = vec3(1.82, 1.90, 1.86);
        } else {
            keyDir  = normalize(vec3(-0.48, 0.70, -0.52));
            fillDir = normalize(vec3( 0.75, 0.45,  0.48));
            rimDir  = normalize(vec3( 0.18, 0.38,  0.91));
            keyCol  = vec3(2.90, 3.00, 2.96);
            fillCol = vec3(0.54, 0.78, 1.00);
            rimCol  = vec3(1.40, 1.50, 1.58);
        }

        float sh = calcSoftShadow(p + N * 0.008, keyDir, 2.8, 13.0);
        float ao = calcAO(p, N);

        vec3 lit = vec3(0.0);
        lit += shadeLight(N, V, keyDir,  keyCol * mix(0.16, 1.0, sh), albedo, rough, F0, sssAmt, sssTint, clearcoat, ccRough);
        lit += shadeLight(N, V, fillDir, fillCol * ao, albedo, rough, F0, sssAmt * 0.45, sssTint, clearcoat * 0.5, ccRough);
        lit += shadeLight(N, V, rimDir,  rimCol * (0.45 + 0.55 * ao), albedo, rough, F0, sssAmt * 1.15, sssTint, clearcoat, ccRough);

        vec3 R = reflect(-V, N);
        vec3 envDiff = evalEnv(N, uLightMode);
        vec3 envSpec = evalEnv(R, uLightMode);
        vec3 Fv = F_Schlick(max(dot(N, V), 0.0), F0);
        lit += (1.0 - Fv) * albedo * envDiff * 0.38 * ao;
        lit += Fv * envSpec * (1.0 - rough * 0.74) * 0.46 * ao;

        float fog = 1.0 - exp(-0.025 * t * t);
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
