#version 300 es
// Study 12: Crystalline Zinc Silicate Glaze Fans (Willemite Macro-Crystalline Porcelain)
// Slender wheel-thrown porcelain bud vase standing in an unglazed alumina-washed
// kiln catch saucer with a glassy pooled glaze runoff moat. Radiating acicular
// zinc-silicate (willemite, Zn2SiO4) crystal rosettes and twin-fan sheaves grow
// across the cobalt-teal vitreous glaze matrix, exhibiting impinging growth
// boundaries, concentric kiln-hold thermal rings, 2-depth subsurface crystal
// parallax, and true radial anisotropic chatoyant shimmer perpendicular to the
// crystal needles.
// uOpen (0..1) advances thermal-hold crystal growth radius and halo ring width.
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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
        p = m * p * 2.02 + vec2(13.1, 7.9);
        a *= 0.5;
    }
    return s;
}

// Slow specimen turntable angle so anisotropic crystal shimmer sweeps across fans
float vaseYaw() {
    return TAU * fract((uTime - 1.2) / 3.0);
}

// Graceful high-shouldered crystalline porcelain bottle profile r(y)
float vaseOuterRadius(float y) {
    float t = clamp((y - 0.11) / 1.32, 0.0, 1.0);
    // Slender foot -> swelling high shoulder -> narrow graceful neck -> subtle flared lip
    float r = 0.205;
    // Full belly & high shoulder peaking around t = 0.52
    r += 0.275 * sin(PI * pow(t, 0.82)) * smoothstep(0.0, 0.22, t);
    // High-shoulder fullness boost
    r += 0.068 * exp(-sq((t - 0.58) / 0.22));
    // Slender waist & neck taper
    r -= 0.095 * exp(-sq((t - 0.86) / 0.12));
    // Delicate rolled porcelain lip at top
    r += 0.036 * smoothstep(0.88, 1.0, t);
    // Pedestal glaze-runoff swell right near the foot
    r += 0.018 * exp(-sq((t - 0.04) / 0.06));
    return r;
}

// ---------------------------------------------------------------------------
// Scene SDF
// Returns vec2(dist, matId):
//   1.0 = crystalline glazed porcelain vase
//   2.0 = unglazed refractory kiln catch saucer
//   3.0 = pooled glassy glaze runoff moat inside catch saucer
// ---------------------------------------------------------------------------
vec2 mapScene(vec3 p) {
    vec3 pv = p;
    pv.xz = rot2(vaseYaw()) * pv.xz;

    float r = length(pv.xz);
    float theta = atan(pv.z, pv.x);

    // 1. Porcelain Vase (y in [0.11, 1.43])
    float yClamped = clamp(pv.y, 0.11, 1.43);
    float rOut = vaseOuterRadius(yClamped);

    // Subtle organic fluid glaze thickness beads pooling around lower waist & dripping into catch saucer
    float dripWave = 0.016 * sin(theta * 6.0 + 0.6) + 0.010 * sin(theta * 11.0 - 1.1);
    float dripBead = exp(-sq((pv.y - 0.19 - dripWave) / 0.048)) * 0.018 * (0.55 + 0.45 * sin(theta * 6.0 + 0.6));
    float rSurf = rOut + dripBead;

    // Outer solid profile + top/bottom caps
    float dOuter = r - rSurf;
    float dTop = pv.y - 1.43;
    float dBot = 0.105 - pv.y;
    float dVase = smax(dOuter, smax(dTop, dBot, 0.018), 0.016);

    // Hollow porcelain mouth opening (carves interior from y = 1.43 downward)
    float rIn = max(0.05, rOut - 0.036);
    float dCavity = smax(r - rIn, 0.30 - pv.y, 0.025);
    dVase = smax(dVase, -dCavity, 0.014);

    // 2. Wider Unglazed Kiln Catch Saucer (y in [0.0, 0.135], outer radius ~0.52)
    // Clearly exposes the gleaming glassy cobalt-amber runoff glaze puddle moat!
    float saucY = clamp(p.y, 0.0, 0.135);
    float saucOuterR = 0.465 + 0.068 * smoothstep(0.0, 0.135, saucY);
    float dSaucOuter = smax(r - saucOuterR, smax(p.y - 0.135, -p.y, 0.008), 0.012);
    // Wide shallow moat inside catch saucer
    float dishFloor = 0.050 + 0.14 * sq(r / 0.50);
    float dDishCav = smax(r - (saucOuterR - 0.042), dishFloor - p.y, 0.016);
    float dSaucer = smax(dSaucOuter, -dDishCav, 0.009);

    // 3. Thick Glassy Glaze Runoff Puddle pooled inside the catch saucer moat
    float poolY = 0.108 + 0.006 * sin(theta * 6.0 + 0.6) + 0.012 * exp(-sq((r - 0.23) / 0.065));
    float dPool = smax(r - 0.468, smax(p.y - poolY, 0.045 - p.y, 0.01), 0.010);
    dPool = smax(dPool, -(r - 0.195), 0.014);

    // Combine with smooth vitreous meniscus where vase drips fuse into the glassy catch pool
    float dGlazeVase = smin(dVase, dPool, 0.028);

    if (dSaucer < dGlazeVase) {
        return vec2(dSaucer, 2.0);
    }
    float matId = (p.y < 0.135 && r > 0.230) ? 3.0 : 1.0;
    return vec2(dGlazeVase, matId);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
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
    const float hitEps = 0.00045;
    for (int i = 0; i < 120; i++) {
        if (t > tMax) break;
        vec2 h = mapScene(ro + rd * t);
        if (h.x < hitEps) {
            if (h.x < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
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
        t += clamp(h.x * 0.72, 0.0002, 0.22);
    }
    return vec2(-1.0, 0.0);
}

float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 12.0 * h / t);
        t += max(h * 0.78, 0.014);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.020 * float(i);
        float d = min(mapDist(p + n * h), p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.2 * occ, 0.15, 1.0);
}

// ---------------------------------------------------------------------------
// Radiating Zinc-Silicate (Willemite) Crystal Fan Field
// Periodic cylindrical surface grid with exact Voronoi impingement walls,
// radiating acicular needle fibers, concentric kiln-hold thermal rings,
// and radial needle orientation vector for anisotropic chatoyancy!
// ---------------------------------------------------------------------------
struct CrystalSample {
    float mask;         // 0 = glassy matrix, 1 = willemite crystal fan
    float radialNorm;   // 0 at nucleation core -> 1 at scalloped growth front
    float needles;      // high-frequency acicular radial crystal blade pattern
    float holdRing;     // concentric thermal-hold banding
    float impingeEdge;  // crisp collision seam between neighboring crystal fans
    float seedTone;     // crystal chemistry tint variation (0..1)
    vec2  radDirUV;     // unit radial vector pointing away from crystal seed in UV space
};

CrystalSample evalWillemiteLayer(vec2 uv, float cols, float seedSalt, float growthScale) {
    // uv.x is in [0, cols) periodically wrapped; uv.y is scaled height
    vec2 idBase = floor(uv);
    vec2 fBase = uv - idBase;

    // Pass 1: find nearest & second-nearest crystal nucleation sites (3x3 wrapped)
    float d1 = 1e5;
    float d2 = 1e5;
    vec2 bestVec = vec2(0.0);
    vec2 bestCell = vec2(0.0);
    float bestWeight = 1.0;

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 cid = idBase + g;
            // Wrap x periodically so there is zero theta seam on the vase
            float wx = mod(cid.x + cols * 8.0, cols);
            vec2 key = vec2(wx, cid.y) + vec2(seedSalt, seedSalt * 1.7);
            vec2 rnd = hash22(key);
            float seedActive = hash12(key + vec2(19.3, 41.7));

            // Keep ~76% of cells active so open glassy cobalt-teal matrix pools breathe between fans
            if (seedActive < 0.24) continue;

            vec2 site = g + 0.16 + 0.68 * rnd;
            vec2 v = fBase - site; // vector from crystal nucleus to sample point
            float r = length(v);
            float weight = 0.80 + 0.42 * hash12(key + vec2(5.1, 13.7));
            float dw = r / weight;

            if (dw < d1) {
                d2 = d1;
                d1 = dw;
                bestVec = v;
                bestCell = key;
                bestWeight = weight;
            } else if (dw < d2) {
                d2 = dw;
            }
        }
    }

    CrystalSample cs;
    cs.mask = 0.0;
    cs.radialNorm = 1.0;
    cs.needles = 0.0;
    cs.holdRing = 0.0;
    cs.impingeEdge = 0.0;
    cs.seedTone = 0.5;
    cs.radDirUV = vec2(1.0, 0.0);

    if (d1 > 50.0) return cs;

    float r = length(bestVec);
    float ang = atan(bestVec.y, bestVec.x);
    float orient = hash12(bestCell + vec2(3.7, 9.1)) * TAU;
    float aRel = ang - orient;

    float fanType = hash12(bestCell + vec2(27.4, 2.9));
    float lobes = floor(5.0 + 5.0 * hash12(bestCell + vec2(11.8, 31.2)));

    // Authentic willemite (Zn2SiO4) macro-crystal habit:
    // Smooth overlapping circular spherulites & sweeping broad twin-fan sheaves (NOT starfish!)
    float angularEnv;
    if (fanType > 0.56) {
        // Broad twin opposing butterfly/bow-tie willemite crystal fans (circular-arc rims!)
        float twin = abs(cos(aRel));
        angularEnv = mix(0.32, 1.05, smoothstep(0.12, 0.72, twin));
        // Subtle terraced crystal growth steps along sector edges
        angularEnv *= 0.94 + 0.06 * cos(aRel * 4.0 + orient);
    } else {
        // True circular-arc spherulite rosette with subtle natural polycrystalline facets
        float facetStep = floor((aRel + PI) / TAU * (10.0 + lobes)) * 1.37;
        float facetVar = hash12(bestCell + vec2(facetStep, 5.1));
        angularEnv = 0.90 + 0.10 * facetVar + 0.04 * cos(aRel * 3.0 + orient);
    }

    // Crisp radial acicular needle bundles & polycrystalline wedge sectors
    float sectorId = floor((aRel + PI) / TAU * 32.0);
    float sectorTilt = hash12(bestCell + vec2(sectorId * 1.7, 9.3));
    float needleA = 0.5 + 0.5 * sin(aRel * 54.0 + 0.9 * sin(aRel * 11.0 + orient));
    float needleB = 0.5 + 0.5 * sin(aRel * 124.0 + orient * 2.3);
    float needleC = 0.5 + 0.5 * sin(aRel * 240.0 + r * 7.0);
    float needles = 0.34 * sectorTilt + 0.30 * needleA + 0.22 * needleB + 0.14 * needleC;

    float maxR = (0.50 + 0.13 * sat(uOpen)) * growthScale * bestWeight * angularEnv;
    maxR += (needles - 0.5) * 0.020 * bestWeight;

    // Sharp Voronoi impingement wall where neighboring growing crystal fans collide
    float impingeGap = (d2 - d1) * bestWeight;
    float impingeCut = smoothstep(0.006, 0.032, impingeGap);
    float impingeEdge = smoothstep(0.048, 0.006, impingeGap);

    float rn = r / max(maxR, 1e-4);
    float outerMask = smoothstep(1.015, 0.955, rn);
    float mask = outerMask * impingeCut;

    // Sharp concentric thermal-hold growth rings + bright nucleation seed halo!
    float seedCore = exp(-sq(rn / 0.095));
    float ring1 = exp(-sq((rn - 0.30) / 0.048));
    float ring2 = exp(-sq((rn - 0.63) / 0.056));
    float rimRing = exp(-sq((rn - 0.91) / 0.040));
    float holdRing = sat(0.40 * seedCore + 0.72 * ring1 + 0.98 * ring2 + 1.0 * rimRing);

    cs.mask = mask;
    cs.radialNorm = sat(rn);
    cs.needles = needles;
    cs.holdRing = holdRing;
    cs.impingeEdge = impingeEdge * outerMask;
    cs.seedTone = hash12(bestCell + vec2(43.2, 17.6));
    cs.radDirUV = (r > 1e-5) ? (bestVec / r) : vec2(1.0, 0.0);
    return cs;
}

// ---------------------------------------------------------------------------
// Lighting & Anisotropic GGX / Ward Crystal Reflection
// ---------------------------------------------------------------------------
vec3 getKeyDir(int lightMode, vec3 p) {
    if (lightMode == 2) {
        return safeNorm(vec3(3.6, 1.05, 0.35) - p * 0.12);
    } else if (lightMode == 3) {
        return safeNorm(vec3(-0.9, 1.9, -3.5) - p * 0.12);
    } else if (lightMode == 1) {
        return safeNorm(vec3(-2.0, 2.55, 2.3) - p * 0.12);
    }
    return safeNorm(vec3(-2.05, 2.45, 2.35) - p * 0.12);
}

vec3 studioEnv(vec3 rd, float rough, int lightMode) {
    float h = sat(rd.y * 0.5 + 0.5);
    vec3 base = (lightMode == 1)
        ? mix(vec3(0.08), vec3(0.22), h)
        : mix(vec3(0.055, 0.068, 0.085), vec3(0.18, 0.21, 0.25), h);

    // Tall razor-crisp vertical studio softbox strips positioned to sweep vividly across BOTH Hero & Macro shoulders!
    float stripL = smoothstep(0.89, 0.985, dot(normalize(vec3(rd.x, rd.y * 0.24, rd.z)), normalize(vec3(-0.42, 0.24, 0.87))))
                 * smoothstep(-0.10, 0.18, rd.y) * smoothstep(0.94, 0.60, rd.y);
    float stripR = smoothstep(0.91, 0.990, dot(normalize(vec3(rd.x, rd.y * 0.28, rd.z)), normalize(vec3(0.66, 0.18, 0.73))))
                 * smoothstep(-0.10, 0.20, rd.y) * smoothstep(0.90, 0.56, rd.y);
    vec3 l1 = normalize(vec3(-0.46, 0.44, 0.77));
    float s1 = pow(max(dot(rd, l1), 0.0), mix(145.0, 6.0, rough));
    vec3 l2 = normalize(vec3(0.66, 0.36, 0.66));
    float s2 = pow(max(dot(rd, l2), 0.0), mix(92.0, 5.0, rough));
    vec3 l3 = normalize(vec3(-0.10, 0.68, -0.72));
    float s3 = pow(max(dot(rd, l3), 0.0), mix(42.0, 4.0, rough));

    float sharpBoost = smoothstep(0.24, 0.03, rough);
    if (lightMode == 1) {
        base += vec3(1.45) * (s1 + stripL * 1.95 * sharpBoost) + vec3(0.75) * (s2 + stripR * 1.25 * sharpBoost) + vec3(0.35) * s3;
    } else if (lightMode == 3) {
        base += vec3(0.34, 0.40, 0.50) * (s1 + stripL * 0.75 * sharpBoost) + vec3(0.36, 0.44, 0.56) * (s2 + stripR * 0.65 * sharpBoost) + vec3(2.05, 1.80, 1.48) * s3;
    } else {
        base += vec3(1.58, 1.52, 1.44) * (s1 + stripL * 2.25 * sharpBoost) + vec3(0.72, 0.84, 1.02) * (s2 + stripR * 1.45 * sharpBoost) + vec3(0.44, 0.50, 0.60) * s3;
    }
    return base;
}

float ggxIso(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float NoH = max(dot(N, H), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoL = max(dot(N, L), 1e-4);
    float a = max(rough * rough, 0.002);
    float a2 = a * a;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);
    float k = sq(rough + 1.0) * 0.125;
    float Gv = NoV / (NoV * (1.0 - k) + k);
    float Gl = NoL / (NoL * (1.0 - k) + k);
    return (D * Gv * Gl) / max(4.0 * NoV * NoL, 1e-4);
}

// Anisotropic GGX specular aligned to radial willemite needles (ax along needle, ay across needle)
float ggxAniso(vec3 N, vec3 T, vec3 B, vec3 V, vec3 L, float ax, float ay) {
    vec3 H = safeNorm(V + L);
    float NoH = max(dot(N, H), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoL = max(dot(N, L), 1e-4);
    float ToH = dot(T, H);
    float BoH = dot(B, H);
    float d = sq(ToH / ax) + sq(BoH / ay) + sq(NoH);
    float D = 1.0 / max(PI * ax * ay * d * d, 1e-5);
    float G = min(1.0, min(2.0 * NoH * NoV / max(dot(V, H), 1e-4), 2.0 * NoH * NoL / max(dot(V, H), 1e-4)));
    return (D * G) / max(4.0 * NoV * NoL, 1e-4);
}

// Studio Bench
vec3 shadeBench(vec3 p, vec3 keyDir, vec3 rd, int lightMode) {
    float r = length(p.xz);
    float tex = fbm2(p.xz * 2.5) * 0.06;
    vec3 col = (lightMode == 1)
        ? vec3(0.20 + tex * 0.4)
        : vec3(0.145, 0.155, 0.175) + tex * vec3(0.06, 0.06, 0.07);

    vec3 N = vec3(0.0, 1.0, 0.0);
    float sh = calcShadow(p + N * 0.005, keyDir);
    float ao = calcAO(p, N);
    float ndl = max(dot(N, keyDir), 0.0);

    vec3 keyCol = (lightMode == 1) ? vec3(1.05) :
                  (lightMode == 2) ? vec3(1.55, 1.42, 1.24) :
                  (lightMode == 3) ? vec3(1.45, 1.32, 1.15) :
                                     vec3(1.16, 1.14, 1.10);
    vec3 amb = (lightMode == 1) ? vec3(0.15) : vec3(0.11, 0.12, 0.14);

    vec3 lit = col * (amb * ao + keyCol * ndl * mix(0.22, 1.0, sh));
    float fres = 0.025 + 0.16 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-5), 4.0);
    lit += fres * studioEnv(reflect(rd, N), 0.52, lightMode) * (0.28 + 0.72 * sh) * ao;

    float fog = smoothstep(2.4, 13.0, r);
    vec3 bg = (lightMode == 1) ? vec3(0.16) : vec3(0.11, 0.125, 0.148);
    vec3 outCol = mix(lit, bg, fog);
    if (lightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
    return outCol;
}

// ---------------------------------------------------------------------------
// Specimen Shading
// ---------------------------------------------------------------------------
vec3 shadeSpecimen(vec3 p, vec3 n, vec3 rd, float matId) {
    vec3 keyDir = getKeyDir(uLightMode, p);
    vec3 fillDir = safeNorm(vec3(2.5, 1.65, 1.2) - p * 0.12);
    vec3 rimDir = safeNorm(vec3(-0.7, 1.8, -2.9) - p * 0.12);
    vec3 V = -rd;

    vec3 keyCol, fillCol, rimCol;
    if (uLightMode == 1) {
        keyCol = vec3(1.12);
        fillCol = vec3(0.32);
        rimCol = vec3(0.36);
    } else if (uLightMode == 2) {
        keyCol = vec3(2.05, 1.88, 1.62);
        fillCol = vec3(0.24, 0.30, 0.42);
        rimCol = vec3(0.42, 0.50, 0.65);
    } else if (uLightMode == 3) {
        fillDir = safeNorm(vec3(1.5, 1.4, 2.6) - p * 0.12);
        keyCol = vec3(2.15, 1.95, 1.68);
        fillCol = vec3(0.34, 0.40, 0.52);
        rimCol = vec3(0.24, 0.30, 0.38);
    } else {
        keyCol = vec3(1.32, 1.28, 1.22);
        fillCol = vec3(0.32, 0.38, 0.48);
        rimCol = vec3(0.42, 0.48, 0.58);
    }

    float sh = calcShadow(p + n * 0.0045, keyDir);
    float ao = calcAO(p, n);

    // Material 2: Unglazed refractory kiln catch saucer (alumina-washed stoneware)
    if (matId > 1.5 && matId < 2.5) {
        float g1 = fbm2(p.xz * 18.0 + p.y * 9.0);
        float g2 = vnoise2(p.xz * 65.0 + vec2(p.y * 32.0));
        float speck = smoothstep(0.84, 0.96, vnoise2(p.xz * 42.0 + vec2(7.3)));
        vec3 rawCol = mix(vec3(0.66, 0.61, 0.54), vec3(0.52, 0.45, 0.38), g1);
        rawCol = mix(rawCol, vec3(0.25, 0.20, 0.16), speck * 0.65);
        // Kiln-wash white alumina brush dusting along upper rim of catch saucer
        float wash = smoothstep(0.08, 0.145, p.y) * smoothstep(0.35, 0.72, g1);
        rawCol = mix(rawCol, vec3(0.78, 0.76, 0.72), wash * 0.45);
        if (uLightMode == 1) rawCol = vec3(0.46 + 0.10 * g1 - 0.12 * speck);

        vec3 nSauc = safeNorm(n + 0.05 * vec3(g2 - 0.5, 0.0, g1 - 0.5));
        float NoL = max(dot(nSauc, keyDir), 0.0);
        float NoF = max(dot(nSauc, fillDir), 0.0);
        vec3 amb = (uLightMode == 1) ? vec3(0.14) : vec3(0.10, 0.11, 0.13);
        vec3 col = ao * rawCol * (amb + keyCol * NoL * sh + fillCol * NoF * 0.52);
        if (uLightMode == 1) col = vec3(dot(col, vec3(0.299, 0.587, 0.114)));
        return col;
    }

    // Transform into rotating vase space for seamless surface coordinates
    vec3 pv = p;
    pv.xz = rot2(vaseYaw()) * pv.xz;
    float theta = atan(pv.z, pv.x);
    float rCyl = length(pv.xz);

    // Local tangent basis on the vase surface in world space
    vec3 tThetaLocal = safeNorm(vec3(-sin(theta), 0.0, cos(theta)));
    vec3 tTheta = tThetaLocal;
    tTheta.xz = rot2(-vaseYaw()) * tTheta.xz;
    vec3 tMerid = safeNorm(cross(n, tTheta));
    tTheta = safeNorm(cross(tMerid, n));

    // Periodic UV coordinates for crystal nucleation grid (cols = 6 around circumference)
    const float COLS = 6.0;
    vec2 surfUV = vec2((theta / TAU + 0.5) * COLS, pv.y * 3.05);

    // Refracted parallax offset for deeper suspended willemite crystal layer
    vec3 refrDir = refract(rd, n, 1.0 / 1.54);
    vec2 parallaxShift = vec2(dot(refrDir, tTheta), dot(refrDir, tMerid)) * 0.14;

    // Evaluate hero surface crystals + mid/deep suspended background crystals + tiny seed bursts
    CrystalSample cTop  = evalWillemiteLayer(surfUV, COLS, 2.0, 1.12);
    CrystalSample cDeep = evalWillemiteLayer(surfUV + parallaxShift + vec2(0.52, 0.41), COLS, 19.0, 0.96);
    CrystalSample cTiny = evalWillemiteLayer(surfUV * 2.0 + vec2(0.27, 0.63), COLS * 2.0, 37.0, 0.72);

    // Suppress crystals inside dark inner hollow lip
    float insideLip = smoothstep(vaseOuterRadius(clamp(pv.y, 0.11, 1.43)) - 0.015,
                                 vaseOuterRadius(clamp(pv.y, 0.11, 1.43)) - 0.042, rCyl) * smoothstep(1.30, 1.41, pv.y);
    float poolArea = (matId > 2.5) ? 1.0 : 0.0;
    float topMask  = cTop.mask * (1.0 - insideLip * 0.85) * mix(1.0, 0.55, poolArea);
    float deepMask = cDeep.mask * (1.0 - topMask * 0.88) * (1.0 - insideLip);
    float tinyMask = cTiny.mask * (1.0 - max(topMask, deepMask) * 0.90) * (1.0 - insideLip) * 0.75;

    // -----------------------------------------------------------------------
    // Deep Jewel-Like Cobalt-Sapphire & Bronze-Amber Amorphous Glaze Matrix
    // -----------------------------------------------------------------------
    float rimThin = smoothstep(1.18, 1.43, pv.y);
    float flowStreak = fbm2(vec2(surfUV.x * 2.8, surfUV.y * 0.65));
    float glazeDepth = mix(1.35, 0.24, rimThin) + 0.45 * flowStreak + 0.55 * poolArea;

    // Warm ivory porcelain under deep cobalt-indigo-teal vitreous glass (Beer-Lambert!)
    vec3 porcelainBase = vec3(0.84, 0.78, 0.66);
    vec3 sigma = vec3(3.10, 1.48, 0.68); // deep jewel-like Prussian cobalt-teal glass
    vec3 trans = exp(-sigma * glazeDepth * 1.45);
    vec3 glassMatrix = porcelainBase * trans + vec3(0.012, 0.042, 0.105) * (1.0 - trans);
    // Warm golden-amber iron/titanium glaze streaks & thin rim break (classic zinc-silicate firing!)
    float amberVeil = smoothstep(0.32, 0.78, flowStreak) * (0.28 + 0.65 * rimThin);
    glassMatrix = mix(glassMatrix, vec3(0.48, 0.30, 0.11), amberVeil * 0.75);

    // -----------------------------------------------------------------------
    // Radiating Willemite Crystal Coloration (Silver-Ice, Sapphire & Champagne Gold)
    // -----------------------------------------------------------------------
    vec3 coreIce   = vec3(0.92, 0.94, 0.96); // bright platinum-white nucleation seed
    vec3 sapphBlade = mix(vec3(0.18, 0.46, 0.72), vec3(0.46, 0.70, 0.84), cTop.seedTone);
    vec3 goldRing  = vec3(0.86, 0.68, 0.34); // crisp champagne-gold thermal-hold ring
    vec3 rimFrost  = vec3(0.72, 0.86, 0.96); // frosty aquamarine-silver outer crystal rim

    vec3 cTopCol = mix(coreIce, sapphBlade, smoothstep(0.06, 0.42, cTop.radialNorm));
    // Strong alternating thermal-hold ring bands!
    cTopCol = mix(cTopCol, goldRing, cTop.holdRing * (0.58 + 0.32 * cTop.seedTone));
    cTopCol = mix(cTopCol, rimFrost, smoothstep(0.84, 0.98, cTop.radialNorm) * 0.72);
    // Crisp high-contrast radial needle blades
    cTopCol *= 0.62 + 0.72 * cTop.needles;
    // Deep midnight-cobalt boundary trench where two fans impinge
    cTopCol = mix(cTopCol, vec3(0.02, 0.06, 0.16), cTop.impingeEdge * 0.78);

    // Deeper suspended fans tinted cool indigo-teal through overlying glass
    vec3 cDeepCol = mix(vec3(0.10, 0.28, 0.48), vec3(0.42, 0.46, 0.32), cDeep.holdRing * 0.58);
    cDeepCol *= 0.65 + 0.55 * cDeep.needles;

    // Tiny bright silver-aqua baby crystal bursts suspended in matrix
    vec3 cTinyCol = mix(vec3(0.62, 0.78, 0.88), vec3(0.84, 0.72, 0.46), cTiny.holdRing * 0.6) * (0.65 + 0.6 * cTiny.needles);

    vec3 bodyCol = mix(glassMatrix, cDeepCol, deepMask * 0.68);
    bodyCol = mix(bodyCol, cTinyCol, tinyMask * 0.72);
    bodyCol = mix(bodyCol, cTopCol, topMask);
    bodyCol *= mix(1.0, 0.28, insideLip);

    // -----------------------------------------------------------------------
    // Radial Crystal Needle Tangent Frame & Anisotropic Chatoyant Shimmer
    // -----------------------------------------------------------------------
    vec3 radT = safeNorm(cTop.radDirUV.x * tTheta + cTop.radDirUV.y * tMerid);
    vec3 radB = safeNorm(cross(n, radT));

    // Crisp micro-normal tilt along polycrystalline radial needle facets
    float bladeRipple = (cTop.needles - 0.5) * 0.22 * topMask;
    float ringSlope = (cTop.holdRing - 0.5) * 0.12 * topMask;
    vec3 nMicro = safeNorm(n + radB * bladeRipple + radT * ringSlope);

    if (uLightMode == 1) {
        float grayBody = mix(0.16, 0.64, topMask) * (0.76 + 0.44 * cTop.needles * topMask)
                       + 0.14 * deepMask + 0.10 * tinyMask;
        grayBody = mix(grayBody, 0.44, rimThin * 0.5);
        bodyCol = vec3(grayBody * mix(1.0, 0.28, insideLip));
    }

    float NoL = max(dot(nMicro, keyDir), 0.0);
    float NoF = max(dot(nMicro, fillDir), 0.0);
    float NoR = max(dot(nMicro, rimDir), 0.0);
    float NoV = max(dot(nMicro, V), 0.0);

    vec3 amb = (uLightMode == 1)
        ? vec3(0.10 + 0.08 * max(nMicro.y, 0.0))
        : mix(vec3(0.035, 0.052, 0.078), vec3(0.13, 0.15, 0.18), 0.5 + 0.5 * nMicro.y);

    vec3 diffuse = bodyCol * (amb + keyCol * NoL * sh + fillCol * NoF * 0.52 + rimCol * NoR * 0.36);

    // Vivid radial bow-tie chatoyancy inside willemite crystal fans!
    float anisoKey  = ggxAniso(nMicro, radT, radB, V, keyDir,  0.075, 0.44) * sh;
    float anisoFill = ggxAniso(nMicro, radT, radB, V, fillDir, 0.095, 0.46);
    float anisoRim  = ggxAniso(nMicro, radT, radB, V, rimDir,  0.095, 0.46);

    vec3 shimmerTint = (uLightMode == 1)
        ? vec3(0.90)
        : mix(vec3(0.68, 0.88, 1.00), vec3(1.00, 0.86, 0.52), cTop.holdRing * 0.72 + cTop.seedTone * 0.22);

    vec3 crystalSheen = topMask * shimmerTint * (0.38 + 0.62 * cTop.needles) *
                        (keyCol * anisoKey * 0.88 + fillCol * anisoFill * 0.55 + rimCol * anisoRim * 0.45);

    // Subtle translucent grazing rim glow through deep glassy glaze & amber porcelain lip
    vec3 rimGlow = vec3(0.0);
    if (uLightMode != 1) {
        float rimF = pow(max(1.0 - NoV, 1e-5), 2.8);
        vec3 glowCol = mix(vec3(0.14, 0.48, 0.78), vec3(0.92, 0.64, 0.28), rimThin);
        float glowBoost = (uLightMode == 3) ? 0.62 : 0.18;
        rimGlow = glowCol * rimF * glowBoost * keyCol * (0.35 + 0.65 * sat(dot(n, keyDir) + 0.45));
    }

    // Ultra-glossy wet vitreous glass clearcoat over the entire bottle & runoff pool!
    // Higher dielectric Fresnel (IOR ~ 1.56 high-zinc glass) & mirror-crisp softbox reflections!
    float coatRough = mix(0.022, 0.044, topMask * 0.38);
    float coatFres = 0.068 + 0.932 * pow(max(1.0 - NoV, 1e-5), 4.6);
    vec3 envCoat = studioEnv(reflect(rd, n), coatRough, uLightMode);
    float spCoatKey = ggxIso(n, V, keyDir, coatRough) * sh;
    float spCoatFill = ggxIso(n, V, fillDir, coatRough);
    float spCoatRim = ggxIso(n, V, rimDir, coatRough);

    vec3 coatSpec = coatFres * (envCoat * (0.55 + 0.45 * sh) * 1.32 +
                                keyCol * spCoatKey * 1.45 +
                                fillCol * spCoatFill * 0.68 +
                                rimCol * spCoatRim * 0.50);

    vec3 col = max(vec3(0.0), ao * (diffuse + rimGlow) + mix(ao, 1.0, 0.55) * (crystalSheen + coatSpec));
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
        // ~2.5x Macro close-up directly onto impinging willemite crystal fans
        // on the curved porcelain bottle shoulder
        eye = vec3(0.24, 0.92, 1.38);
        at  = vec3(0.02, 0.80, 0.42);
        focal = 3.15;
    } else {
        // Hero 3/4 ceramic gallery view showing full crystalline bottle silhouette,
        // overlapping willemite rosettes, and glassy runoff pool in kiln catch saucer
        eye = vec3(0.35, 1.24, 2.78);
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
    vec3 keyDir = getKeyDir(uLightMode, vec3(0.0, 0.65, 0.0));

    if (hit.x < 0.0) {
        if (groundT >= FAR) {
            vec3 sky = studioEnv(rd, 0.60, uLightMode) * 0.34;
            vec3 bg = (uLightMode == 1) ? vec3(0.16) : vec3(0.11, 0.125, 0.148);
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
