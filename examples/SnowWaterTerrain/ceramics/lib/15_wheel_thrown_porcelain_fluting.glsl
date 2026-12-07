#version 300 es
// Study 15: Wheel Thrown Porcelain Fluting (Qingbai Translucent Porcelain)
// Gracefully proportioned wheel-thrown white porcelain vase resting on a dark
// slate potter's wheelhead bat with concentric throwing rings. Twenty sweeping,
// subtly helical concave flutes are carved directly into the leather-hard thrown
// porcelain wall with spoon-arched top and bottom terminations, intersecting
// delicate horizontal helical wheel-throwing ribs. A translucent icy Qingbai
// celadon-porcelain glaze breaks thin and warm-ivory over every razor-crisp
// flute ridge while pooling thicker into luminous glacial-aqua valleys, paired
// with physical wall-thickness subsurface translucency that glows strongest
// through the thinned fluted troughs and delicate flared lip.
// uOpen (0..1) deepens the carved fluting channels and increases helical twist.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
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
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.02 + vec2(11.3, 19.7);
        a *= 0.5;
    }
    return s;
}

// Smooth potter's wheelhead turntable spin across uTime
float wheelSpin() {
    return TAU * fract((uTime - 1.2) / 3.0);
}

// Base wheel-thrown porcelain vessel outer profile r(y), y in [0.06, 1.38]
// Classic Song-dynasty Qingbai tulip-lotus silhouette with delicate everted lip
float vesselProfileR(float y) {
    float t = clamp((y - 0.06) / 1.32, 0.0, 1.0);
    float r = 0.245;
    // Full swelling lotus belly -> crisp tapered shoulder -> graceful everted porcelain lip!
    r += 0.275 * sin(PI * pow(t, 0.74)) * smoothstep(0.0, 0.18, t);
    r -= 0.062 * exp(-sq((t - 0.83) / 0.10));
    r += 0.118 * pow(smoothstep(0.75, 1.0, t), 1.35);
    // Crisp recessed turned porcelain foot-ring step right at base
    r -= 0.026 * smoothstep(0.095, 0.055, t) * smoothstep(0.01, 0.04, t);
    return r;
}

// ---------------------------------------------------------------------------
// Carved Concave Porcelain Fluting Profile
// Returns vec3(fluteCutDepth, ridgeSharpness, fluteMask)
//   fluteCutDepth:  radial carve depth into the thrown porcelain wall (>= 0)
//   ridgeSharpness: 1.0 right on the knife-edge arris, 0.0 in concave valley
//   fluteMask:      vertical & spoon-arched envelope of the carved flutes
// ---------------------------------------------------------------------------
vec3 evalPorcelainFluting(float theta, float y) {
    const float N_FLUTES = 20.0;
    float twist = 0.28 + 0.34 * sat(uOpen);

    // Sweeping gently helical angle coordinate (100% seamless around TAU!)
    float phi = theta + twist * (y - 0.65);
    // Periodic local flute coordinate u in [-1, 1] across each flute channel
    float phase = fract(phi * N_FLUTES / TAU) * 2.0 - 1.0;

    // True circular-arc concave U-channel profile:
    //   at phase = 0 (valley center): scoop = 1.0 (deepest cut)
    //   at |phase| = 1 (knife-edge ridge): scoop = 0.0 (sharp arris!)
    float u2 = clamp(phase * phase, 0.0, 1.0);
    // Crisp arch-concave scallop curve with subtly beveled knife-edge ridge
    float scoop = max(0.0, sqrt(max(1.0 - u2 * 0.96, 0.0)) - 0.20) / 0.80;
    scoop = pow(max(scoop, 1e-5), 1.15);

    // Spoon-arched rounded flute terminations at top (shoulder y ~ 1.13) and bottom (above foot y ~ 0.17)
    // Because the fluting tool has a semicircular U-tip, the channel ends in crisp scalloped arches!
    float topArch = 1.135 - 0.042 * u2;
    float botArch = 0.195 + 0.035 * u2;
    float vEnv = smoothstep(botArch - 0.024, botArch + 0.026, y)
               * smoothstep(topArch + 0.022, topArch - 0.026, y);

    // Subtle handcrafted variation in tool depth per flute
    float fluteId = floor(mod(phi * N_FLUTES / TAU + N_FLUTES * 8.0, N_FLUTES));
    float handVar = 0.93 + 0.14 * hash12(vec2(fluteId, 7.3));

    float maxCut = (0.044 + 0.014 * sat(uOpen)) * handVar;
    float cutDepth = maxCut * scoop * vEnv;

    // Ridge crest sharpness (1 at sharp arris between flutes, 0 inside concave trough)
    float ridge = smoothstep(0.66, 0.985, abs(phase)) * vEnv;

    return vec3(cutDepth, ridge, scoop * vEnv);
}

// ---------------------------------------------------------------------------
// Scene SDF
// Returns vec2(dist, matId):
//   1.0 = fluted wheel-thrown porcelain vessel
//   2.0 = dark wet-slate potter's wheelhead bat
// ---------------------------------------------------------------------------
vec2 mapScene(vec3 p) {
    vec3 pv = p;
    pv.xz = rot2(wheelSpin()) * pv.xz;

    float r = length(pv.xz);
    float theta = atan(pv.z, pv.x);

    // 1. Fluted Wheel-Thrown Porcelain Vessel (y in [0.06, 1.38])
    float yClamped = clamp(pv.y, 0.06, 1.38);
    float rBase = vesselProfileR(yClamped);

    // Delicate helical potter's wheel throwing rings (continuous spiral ascending the wall!)
    // Physically: the curved bamboo fluting tool shaves throwing rings cleanly away inside
    // each concave flute channel while leaving them crisp on the un-fluted neck, lip, and ridges!
    vec3 fl = evalPorcelainFluting(theta, pv.y);
    float spiralRing = sin(pv.y * 104.0 - theta * 2.0 + 0.35 * sin(pv.y * 18.0));
    float ringAmp = mix(0.0028, 0.0018, smoothstep(0.18, 0.30, pv.y) * smoothstep(1.18, 1.06, pv.y));
    ringAmp *= (1.0 - 0.86 * fl.z);

    // Outer radius: thrown profile + throwing rings (preserved on neck & ridges) - smooth carved concave flutes!
    float rOuter = rBase + ringAmp * spiralRing - fl.x;

    // Fine thin porcelain wall (thinner at the graceful everted lip, preserving >= 0.022 floor in flute valleys)
    float tH = clamp((pv.y - 0.06) / 1.32, 0.0, 1.0);
    float wallBase = mix(0.096, 0.038, smoothstep(0.05, 0.94, tH));
    float innerRib = 0.0028 * sin(pv.y * 86.0 - theta * 2.0);
    float rInner = min(rBase - wallBase, rOuter - 0.022) + innerRib;

    float dOuter = r - rOuter;
    // Hollow interior cavity (negative inside r < rInner && pv.y > 0.145)
    float dFloor = 0.145 - pv.y;
    float dCavity = smax(r - rInner, dFloor, 0.028);
    float dShell = smax(dOuter, -dCavity, 0.009);

    // Crisp delicate porcelain lip & trimmed foot-ring base
    float dTop = pv.y - 1.38;
    float dBot = 0.058 - pv.y;
    float dVase = smax(dShell, smax(dTop, dBot, 0.008), 0.007);

    // 2. Brushed Dark-Slate / Anodized Potter's Wheelhead Bat (y in [0.0, 0.058], radius 0.68)
    // Authentic restrained centering rings (3 engraved guide circles rather than heavy vinyl grooves!)
    float batGroove = 0.0022 * exp(-sq((r - 0.36) / 0.0065))
                    + 0.0022 * exp(-sq((r - 0.48) / 0.0065))
                    + 0.0022 * exp(-sq((r - 0.59) / 0.0065));
    float dBat = smax(r - 0.68, smax((p.y + batGroove) - 0.058, -p.y, 0.006), 0.008);

    if (dBat < dVase) return vec2(dBat, 2.0);
    return vec2(dVase, 1.0);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0007;
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

vec2 traceScene(vec3 ro, vec3 rd, float tMax) {
    float t = 0.04;
    float tPrev = t;
    const float hitEps = 0.0004;
    for (int i = 0; i < 145; i++) {
        if (t > tMax) break;
        vec2 h = mapScene(ro + rd * t);
        if (h.x < hitEps) {
            if (h.x < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 6; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        // Tight conservative step factor eliminates steep-flute-wall normal stepping!
        t += clamp(h.x * 0.44, 0.00016, 0.14);
    }
    return vec2(-1.0, 0.0);
}

float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 11.5 * h / t);
        t += max(h * 0.68, 0.012);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.018 * float(i);
        float d = min(mapDist(p + n * h), p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.35 * occ, 0.16, 1.0);
}

// ---------------------------------------------------------------------------
// Studio Lighting & GGX Specular
// ---------------------------------------------------------------------------
vec3 getKeyDir(int lightMode, vec3 p) {
    if (lightMode == 2) {
        // Grazing raking side light skimming across all 20 carved porcelain flutes!
        return safeNorm(vec3(3.6, 0.95, 0.30) - p * 0.12);
    } else if (lightMode == 3) {
        // Strong backlit studio lamp revealing porcelain translucency through thinned flute valleys!
        return safeNorm(vec3(-0.4, 1.35, -3.4) - p * 0.12);
    } else if (lightMode == 1) {
        return safeNorm(vec3(-2.1, 2.5, 2.2) - p * 0.12);
    }
    return safeNorm(vec3(-2.25, 2.35, 2.05) - p * 0.12);
}

vec3 studioEnv(vec3 rd, float rough, int lightMode) {
    float h = sat(rd.y * 0.5 + 0.5);
    vec3 base = (lightMode == 1)
        ? mix(vec3(0.08), vec3(0.22), h)
        : mix(vec3(0.055, 0.066, 0.078), vec3(0.17, 0.195, 0.225), h);

    // Crisp vertical studio gallery softbox strips (ideal for reading fluted porcelain curvature!)
    float stripL = smoothstep(0.92, 0.992, dot(normalize(vec3(rd.x, rd.y * 0.28, rd.z)), normalize(vec3(-0.62, 0.16, 0.76))))
                 * smoothstep(-0.15, 0.25, rd.y) * smoothstep(0.92, 0.62, rd.y);
    float stripR = smoothstep(0.93, 0.994, dot(normalize(vec3(rd.x, rd.y * 0.30, rd.z)), normalize(vec3(0.74, 0.14, 0.65))))
                 * smoothstep(-0.12, 0.22, rd.y) * smoothstep(0.88, 0.58, rd.y);

    vec3 l1 = normalize(vec3(-0.56, 0.44, 0.70));
    float s1 = pow(max(dot(rd, l1), 0.0), mix(115.0, 6.0, rough));
    vec3 l2 = normalize(vec3(0.70, 0.38, 0.60));
    float s2 = pow(max(dot(rd, l2), 0.0), mix(72.0, 5.0, rough));
    vec3 l3 = normalize(vec3(-0.08, 0.58, -0.81));
    float s3 = pow(max(dot(rd, l3), 0.0), mix(38.0, 4.0, rough));

    float sharp = smoothstep(0.26, 0.04, rough);
    if (lightMode == 1) {
        base += vec3(1.25) * (s1 + stripL * 1.25 * sharp) + vec3(0.62) * (s2 + stripR * 0.85 * sharp) + vec3(0.34) * s3;
    } else if (lightMode == 3) {
        base += vec3(0.32, 0.36, 0.42) * (s1 + stripL * 0.5 * sharp) + vec3(0.30, 0.35, 0.42) * (s2 + stripR * 0.45 * sharp) + vec3(1.95, 1.78, 1.48) * s3;
    } else {
        base += vec3(1.36, 1.32, 1.26) * (s1 + stripL * 1.35 * sharp) + vec3(0.56, 0.66, 0.78) * (s2 + stripR * 0.90 * sharp) + vec3(0.40, 0.46, 0.54) * s3;
    }
    return base;
}

float ggxSpec(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float NoH = max(dot(N, H), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoL = max(dot(N, L), 1e-4);
    float a = max(rough * rough, 0.0022);
    float a2 = a * a;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);
    float k = sq(rough + 1.0) * 0.125;
    float Gv = NoV / (NoV * (1.0 - k) + k);
    float Gl = NoL / (NoL * (1.0 - k) + k);
    return (D * Gv * Gl) / max(4.0 * NoV * NoL, 1e-4);
}

vec3 shadeBench(vec3 p, vec3 keyDir, vec3 rd, int lightMode) {
    float r = length(p.xz);
    float tex = fbm2(p.xz * 2.2) * 0.055;
    vec3 col = (lightMode == 1)
        ? vec3(0.17 + tex * 0.35)
        : vec3(0.115, 0.126, 0.144) + tex * vec3(0.05, 0.055, 0.06);

    vec3 N = vec3(0.0, 1.0, 0.0);
    float sh = calcShadow(p + N * 0.005, keyDir);
    float ao = calcAO(p, N);
    float ndl = max(dot(N, keyDir), 0.0);

    vec3 keyCol = (lightMode == 1) ? vec3(1.05) :
                  (lightMode == 2) ? vec3(1.55, 1.44, 1.28) :
                  (lightMode == 3) ? vec3(1.45, 1.35, 1.18) :
                                     vec3(1.16, 1.14, 1.10);
    vec3 amb = (lightMode == 1) ? vec3(0.14) : vec3(0.095, 0.105, 0.125);

    vec3 lit = col * (amb * ao + keyCol * ndl * mix(0.22, 1.0, sh));
    float fres = 0.022 + 0.14 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-5), 4.0);
    lit += fres * studioEnv(reflect(rd, N), 0.52, lightMode) * (0.25 + 0.75 * sh) * ao;

    float fog = smoothstep(2.4, 13.0, r);
    vec3 bg = (lightMode == 1) ? vec3(0.14) : vec3(0.090, 0.102, 0.122);
    vec3 outCol = mix(lit, bg, fog);
    if (lightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
    return outCol;
}

// ---------------------------------------------------------------------------
// Specimen Shading: Qingbai Glazed Fluted Porcelain + Slate Wheelhead Bat
// ---------------------------------------------------------------------------
vec3 shadeSpecimen(vec3 p, vec3 n, vec3 rd, float matId) {
    vec3 keyDir = getKeyDir(uLightMode, p);
    vec3 fillDir = safeNorm(vec3(2.5, 1.70, 1.1) - p * 0.12);
    vec3 rimDir = safeNorm(vec3(-0.6, 1.75, -2.9) - p * 0.12);
    vec3 V = -rd;

    vec3 keyCol, fillCol, rimCol;
    if (uLightMode == 1) {
        keyCol = vec3(1.12);
        fillCol = vec3(0.30);
        rimCol = vec3(0.35);
    } else if (uLightMode == 2) {
        keyCol = vec3(1.98, 1.85, 1.66);
        fillCol = vec3(0.24, 0.30, 0.42);
        rimCol = vec3(0.40, 0.48, 0.60);
    } else if (uLightMode == 3) {
        fillDir = safeNorm(vec3(1.5, 1.4, 2.6) - p * 0.12);
        keyCol = vec3(2.15, 1.95, 1.66);
        fillCol = vec3(0.30, 0.34, 0.42);
        rimCol = vec3(0.24, 0.28, 0.36);
    } else {
        keyCol = vec3(1.28, 1.25, 1.20);
        fillCol = vec3(0.30, 0.36, 0.46);
        rimCol = vec3(0.40, 0.46, 0.56);
    }

    float sh = calcShadow(p + n * 0.0045, keyDir);
    float ao = calcAO(p, n);

    // Material 2: Brushed dark-slate potter's wheelhead bat with subtle centering circles & slip traces
    if (matId > 1.5) {
        float rBat = length(p.xz);
        float brushGrain = fbm2(vec2(rBat * 24.0, atan(p.z, p.x) * 4.0));
        float guideRing = exp(-sq((rBat - 0.36) / 0.006)) + exp(-sq((rBat - 0.48) / 0.006)) + exp(-sq((rBat - 0.59) / 0.006));
        float slipRing = smoothstep(0.44, 0.25, rBat) * smoothstep(0.32, 0.76, fbm2(p.xz * 7.5 + vec2(3.1)));
        vec3 slateCol = (uLightMode == 1)
            ? vec3(0.16 + 0.04 * brushGrain - 0.04 * guideRing + 0.08 * slipRing)
            : mix(vec3(0.095, 0.106, 0.122), vec3(0.145, 0.158, 0.178), brushGrain) * (1.0 - 0.28 * guideRing);
        if (uLightMode != 1) {
            // Subtle pale porcelain throwing-slip swirl traces near the vessel foot
            slateCol = mix(slateCol, vec3(0.38, 0.40, 0.41), slipRing * 0.32);
        }
        float NoL = max(dot(n, keyDir), 0.0);
        float NoF = max(dot(n, fillDir), 0.0);
        float NoV = max(dot(n, V), 0.0);
        vec3 amb = (uLightMode == 1) ? vec3(0.12) : vec3(0.08, 0.09, 0.11);
        vec3 diff = slateCol * (amb + keyCol * NoL * sh + fillCol * NoF * 0.45);
        float fres = 0.03 + 0.26 * pow(max(1.0 - NoV, 1e-5), 4.0);
        float batRough = mix(0.38, 0.64, slipRing);
        vec3 spec = fres * (studioEnv(reflect(rd, n), batRough, uLightMode) * (0.35 + 0.65 * sh) + keyCol * ggxSpec(n, V, keyDir, batRough) * sh * 0.55);
        vec3 col = max(vec3(0.0), ao * diff + mix(ao, 1.0, 0.35) * spec);
        if (uLightMode == 1) col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
        return col;
    }

    // Material 1: Wheel-thrown fluted porcelain vessel
    vec3 pv = p;
    pv.xz = rot2(wheelSpin()) * pv.xz;
    float r = length(pv.xz);
    float theta = atan(pv.z, pv.x);
    float yClamped = clamp(pv.y, 0.06, 1.38);
    float rBase = vesselProfileR(yClamped);

    vec3 fl = evalPorcelainFluting(theta, pv.y);
    float fluteCut = fl.x;
    float ridgeMask = fl.y;
    float valleyPool = fl.z; // 1.0 inside concave carved flute trough, 0.0 on ridges/neck

    // Unglazed trimmed porcelain foot-ring (raw fine white porcelain below y = 0.135)
    float glazeLineWave = 0.008 * sin(theta * 5.0 + 0.8) + 0.005 * sin(theta * 11.0);
    float unglazedFoot = smoothstep(0.142 + glazeLineWave, 0.125 + glazeLineWave, pv.y);
    float glazeMask = 1.0 - unglazedFoot;

    // Glaze-stop bead right above the wiped foot line
    float footGlazePool = exp(-sq((pv.y - (0.150 + glazeLineWave)) / 0.018)) * glazeMask;

    // Fine helical wheel-throwing striations visible across porcelain wall & lip
    float throwLine = sin(pv.y * 108.0 - theta * 2.0 + 0.4 * sin(pv.y * 18.0)) * 0.5 + 0.5;
    // Fine bamboo/wire fluting tool drag streaks running vertically along concave flute troughs
    float fluteStreak = fbm2(vec2(theta * 36.0, pv.y * 8.5));

    // Rim thinness & interior classification
    float rimThin = smoothstep(1.26, 1.38, pv.y);
    float insideMask = smoothstep(rBase - 0.020, rBase - 0.048, r) * smoothstep(1.37, 1.18, pv.y);

    // -----------------------------------------------------------------------
    // Qingbai (Shadow-Blue) Porcelain Glaze:
    //   - Breaks thin & warm-ivory over every razor-crisp flute ridge & rim lip!
    //   - Pools thicker into luminous glacial icy-aqua blue-green inside every
    //     concave carved flute trough and along the lower glaze-stop bead!
    // -----------------------------------------------------------------------
    float glazeThickness = 0.24
                         + (0.72 + 0.28 * sat(uOpen)) * valleyPool * (1.0 - insideMask)
                         + 0.42 * footGlazePool
                         + 0.14 * throwLine * (1.0 - valleyPool)
                         - 0.20 * ridgeMask
                         - 0.18 * rimThin;
    glazeThickness = clamp(glazeThickness, 0.03, 1.35) * glazeMask;

    // Warm creamy Jingdezhen white porcelain clay body
    vec3 porcelainBody = mix(vec3(0.88, 0.85, 0.79), vec3(0.83, 0.79, 0.72), fbm2(vec2(theta * 9.0, pv.y * 14.0)) * 0.5);
    // Faint warm kiln-toasted iron halo right along the unglazed raw foot-ring edge
    float toastEdge = exp(-sq((pv.y - (0.126 + glazeLineWave)) / 0.016));
    vec3 rawFootCol = mix(porcelainBody * 0.94, vec3(0.76, 0.62, 0.48), toastEdge * 0.48);

    // Beer-Lambert Qingbai glacial-aqua absorption through pooled vitreous glaze
    // Extra deep celadon-jade pool right inside the concave spoon-arched shoulder pockets!
    float topPocketPool = exp(-sq((pv.y - 1.11) / 0.045)) * valleyPool * (1.0 - insideMask);
    float poolTotal = glazeThickness + 0.42 * topPocketPool;
    vec3 sigmaQingbai = vec3(1.36, 0.38, 0.20); // absorbs red -> luminous Song Qingbai glacial-aqua in flute troughs!
    vec3 trans = exp(-sigmaQingbai * poolTotal * 1.28);
    vec3 glazedCol = porcelainBody * trans + vec3(0.28, 0.62, 0.67) * (1.0 - trans) * 0.88;
    // Crisp warm-ivory porcelain glaze-break right on every knife-edge flute ridge & everted rim lip!
    glazedCol = mix(glazedCol, vec3(0.95, 0.90, 0.81), max(ridgeMask * 0.82, rimThin * 0.72) * glazeMask);
    glazedCol *= 0.95 + 0.08 * fluteStreak;

    vec3 albedo = mix(rawFootCol, glazedCol, glazeMask);
    albedo *= mix(1.0, 0.56, insideMask * smoothstep(1.34, 0.85, pv.y));

    // Micro-normal perturbation: smooth shaved concave flute troughs vs crisp throwing rings on neck & ridges!
    vec3 tTheta = safeNorm(vec3(-sin(theta), 0.0, cos(theta)));
    tTheta.xz = rot2(-wheelSpin()) * tTheta.xz;
    vec3 tUp = safeNorm(cross(n, tTheta));
    tTheta = safeNorm(cross(tUp, n));

    float microV = (throwLine - 0.5) * 0.048 * (1.0 - 0.85 * valleyPool) + (fluteStreak - 0.5) * 0.024 * valleyPool;
    float microU = (vnoise2(vec2(theta * 52.0, pv.y * 52.0)) - 0.5) * mix(0.075, 0.012, glazeMask);
    vec3 nMicro = safeNorm(n + tUp * microV + tTheta * microU);

    if (uLightMode == 1) {
        // Strict neutral grayscale showing crisp ridge-vs-valley contrast and throwing rings
        float gVal = mix(0.62, 0.36, valleyPool * 0.72 * glazeMask) + 0.14 * ridgeMask;
        gVal = mix(0.56, gVal, glazeMask);
        gVal *= mix(1.0, 0.58, insideMask * smoothstep(1.34, 0.85, pv.y));
        albedo = vec3(gVal);
    }

    float NoL = max(dot(nMicro, keyDir), 0.0);
    float NoF = max(dot(nMicro, fillDir), 0.0);
    float NoR = max(dot(nMicro, rimDir), 0.0);
    float NoV = max(dot(nMicro, V), 0.0);

    vec3 amb = (uLightMode == 1)
        ? vec3(0.11 + 0.09 * max(nMicro.y, 0.0))
        : mix(vec3(0.065, 0.078, 0.092), vec3(0.18, 0.20, 0.22), 0.5 + 0.5 * nMicro.y);

    // Subtle porcelain subsurface wrap-diffuse
    float wrapL = sat((dot(nMicro, keyDir) + 0.22) / 1.22);
    vec3 diffuse = albedo * (amb + keyCol * mix(NoL, wrapL, 0.35) * sh + fillCol * NoF * 0.56 + rimCol * NoR * 0.34);

    // -----------------------------------------------------------------------
    // Physical Thin-Wall Porcelain Subsurface Translucency!
    // Carved concave flute troughs are physically thinner than the uncut ridges,
    // so warm creamy-peach/ivory light transmits right through the thin flute
    // valleys and gossamer flared rim — breathtaking in Backlit L=3 & Hero!
    // -----------------------------------------------------------------------
    vec3 sss = vec3(0.0);
    if (uLightMode != 1) {
        // Local normalized thinness: highest in carved flute valleys & upper flared lip, lowest at thick foot
        float wallThin = sat(0.22 + 0.58 * valleyPool + 0.55 * rimThin - 0.32 * ridgeMask) * smoothstep(0.12, 0.26, pv.y);
        vec3 backVec = safeNorm(keyDir + n * 0.38);
        float backScatter = pow(max(dot(V, -backVec), 0.0), 2.8);
        float rimGraze = pow(max(1.0 - NoV, 1e-5), 2.4);
        vec3 sssTint = mix(vec3(0.88, 0.82, 0.68), vec3(0.98, 0.78, 0.56), smoothstep(0.35, 0.95, wallThin));
        if (uLightMode == 3) {
            // Backlit mode: dramatic translucent fluted porcelain lantern glow!
            sss = sssTint * wallThin * (0.72 * backScatter + 0.38 * rimGraze) * keyCol;
        } else {
            sss = sssTint * wallThin * (0.14 * wrapL * (0.3 + 0.7 * sh) + 0.16 * rimGraze * (0.4 + 0.6 * sh)) * keyCol;
        }
    }

    // Vitreous Qingbai glaze clearcoat vs satin-matte unglazed raw porcelain foot
    float baseRough = mix(0.76, 0.14, glazeMask);
    float coatWeight = mix(0.0, 0.94, glazeMask);
    float coatRough = mix(0.042, 0.068, ridgeMask); // glassy smooth in pooled troughs, micro-satin on thin ridge break

    float f0 = mix(0.028, 0.048, glazeMask);
    float fres = f0 + (1.0 - f0) * pow(max(1.0 - NoV, 1e-5), 5.0);
    vec3 envBase = studioEnv(reflect(rd, nMicro), baseRough, uLightMode);
    float spKey = ggxSpec(nMicro, V, keyDir, baseRough) * sh;
    float spFill = ggxSpec(nMicro, V, fillDir, baseRough);
    vec3 spec = fres * mix(0.22, 0.55, glazeMask) * (envBase * (0.35 + 0.65 * sh) + keyCol * spKey * 0.65 + fillCol * spFill * 0.35);

    if (coatWeight > 0.01) {
        float coatFres = 0.050 + 0.950 * pow(max(1.0 - NoV, 1e-5), 5.0);
        vec3 envCoat = studioEnv(reflect(rd, nMicro), coatRough, uLightMode);
        float spCoatKey = ggxSpec(nMicro, V, keyDir, coatRough) * sh;
        float spCoatFill = ggxSpec(nMicro, V, fillDir, coatRough);
        float spCoatRim = ggxSpec(nMicro, V, rimDir, coatRough);
        spec += coatWeight * coatFres * (envCoat * (0.44 + 0.56 * sh) * 0.98 +
                                         keyCol * spCoatKey * 1.18 +
                                         fillCol * spCoatFill * 0.52 +
                                         rimCol * spCoatRim * 0.42);
    }

    vec3 col = max(vec3(0.0), ao * (diffuse + sss) + mix(ao, 1.0, 0.48 * glazeMask) * spec);
    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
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

vec3 renderSample(vec2 offset) {
    vec3 eye, at;
    float focal;

    if (uCamMode == 1) {
        // ~2.5x Macro close-up skimming across 5 adjacent carved porcelain flutes
        // near the shoulder spoon-arch terminations and helical throwing rings
        eye = vec3(0.32, 1.04, 1.38);
        at  = vec3(0.02, 0.88, 0.44);
        focal = 3.15;
    } else {
        // Hero 3/4 gallery framing showing full fluted Qingbai porcelain silhouette,
        // crisp ivory arris ridges, icy aqua glaze-pooled valleys, flared lip & wheelhead bat
        eye = vec3(0.38, 1.24, 2.74);
        at  = vec3(0.0, 0.68, 0.0);
        focal = 2.55;
    }

    vec3 fwd = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = traceScene(eye, rd, groundT);
    vec3 keyDir = getKeyDir(uLightMode, vec3(0.0, 0.68, 0.0));

    if (hit.x < 0.0) {
        if (groundT >= FAR) {
            vec3 sky = studioEnv(rd, 0.60, uLightMode) * 0.34;
            vec3 bg = (uLightMode == 1) ? vec3(0.14) : vec3(0.090, 0.102, 0.122);
            vec3 outCol = mix(bg, sky, smoothstep(-0.02, 0.42, rd.y));
            if (uLightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
            return outCol;
        }
        return shadeBench(eye + rd * groundT, keyDir, rd, uLightMode);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p);
    return shadeSpecimen(p, n, rd, hit.y);
}

void main() {
    vec3 c0 = renderSample(vec2(-0.24, 0.18));
    vec3 c1 = renderSample(vec2(0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);
    vec3 mapped = acesToneMap(lin * 0.96);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
