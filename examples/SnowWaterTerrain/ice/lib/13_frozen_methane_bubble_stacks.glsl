#version 300 es
// Frozen methane bubble stacks: crystal-clear black lake ice (IOR 1.31) with
// real Snell surface refraction, vertical multi-tiered stacks of oblate
// buoyancy-flattened methane gas discs frozen during downward ice growth,
// internal thermal cleavage cracks, Beer-Lambert glacial depth absorption,
// and slowly rising benthic bubbles below the freeze front.
// Standard uniforms: uResolution, uTime, uOpen, uLightMode, uCamMode.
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
const float IOR_ICE = 1.31;
const float FAR = 32.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

float safeAtan(float y, float x) {
    return (abs(x) + abs(y) > 1e-6) ? atan(y, x) : 0.0;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// Hash without Sine (adapted from David Hoskins)
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i);
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    const mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    p = m * p;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.04 + vec2(11.3, 27.1);
        a *= 0.5;
    }
    return s;
}

// -----------------------------------------------------------------------------
// Benthic Methane Vent Stack Layout & 3D Oblate Bubble Column SDF
// -----------------------------------------------------------------------------
// Each stack: (x, z, radiusScale, seed) — organically distributed across the lake ice
const int NUM_STACKS = 16;
vec4 getStackSpec(int idx) {
    if (idx == 0)  return vec4(-0.04,  0.04, 1.15, 1.31); // Hero primary stack
    if (idx == 1)  return vec4( 0.44, -0.18, 0.96, 2.73); // Foreground right
    if (idx == 2)  return vec4(-0.50, -0.12, 0.92, 4.19); // Foreground left
    if (idx == 3)  return vec4( 0.28,  0.48, 1.06, 5.87); // Mid-back right
    if (idx == 4)  return vec4(-0.36,  0.54, 1.00, 7.21); // Mid-back left
    if (idx == 5)  return vec4( 0.92,  0.18, 0.90, 8.65); // Right flank
    if (idx == 6)  return vec4(-0.96,  0.22, 0.88, 10.1); // Left flank
    if (idx == 7)  return vec4(-0.08, -0.62, 0.82, 11.7); // Near foreground
    if (idx == 8)  return vec4( 0.72,  0.94, 0.98, 13.4); // Mid-distant right
    if (idx == 9)  return vec4(-0.74,  0.98, 0.94, 14.9); // Mid-distant left
    if (idx == 10) return vec4( 0.04,  1.34, 1.08, 16.3); // Deep center
    if (idx == 11) return vec4( 1.38, -0.26, 0.84, 18.1); // Far right foreground
    if (idx == 12) return vec4(-1.42, -0.20, 0.86, 19.7); // Far left foreground
    if (idx == 13) return vec4( 1.48,  0.76, 0.96, 21.4); // Far right mid
    if (idx == 14) return vec4(-1.52,  0.84, 0.92, 23.2); // Far left mid
    return                vec4(-0.46,  1.88, 1.04, 25.1); // Distant horizon stack
}

// Ellipsoid distance bound (Inigo Quilez formulation)
float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

// Evaluates one vertical column of buoyancy-flattened methane bubble discs
// frozen at discrete cold-snap depths (y = -0.05 down to y = -1.35)
// plus active rising bubbles docking at the freeze front (y < -1.25).
float evalStackSDF(vec3 p, vec4 sp, out float bubbleAge) {
    float sc = sp.z;
    float seed = sp.w;

    // Gentle benthic current drift of the bubble stream with depth
    float depth = max(0.0, -p.y);
    vec2 drift = vec2(
        0.055 * sin(depth * 2.2 + seed * 1.9),
        0.048 * cos(depth * 1.9 + seed * 2.7)
    );
    vec2 qxz = p.xz - sp.xy - drift;

    // Tight cylindrical bounding prune (column never exceeds 0.30 * sc)
    float maxColR = 0.29 * sc;
    float rCyl = length(qxz) - maxColR;
    bubbleAge = sat(depth / 1.35);
    if (rCyl > 0.14 || p.y > 0.06 || p.y < -1.85) {
        return max(rCyl, max(p.y - 0.02, -1.85 - p.y));
    }

    // Stratified cold-snap depth spacing: crisp clear-ice gaps between successive flattened discs!
    float dMin = 10.0;
    float spacing = 0.125 + 0.028 * hash11(seed * 3.7);
    float yStart = -0.045 - 0.030 * hash11(seed * 7.1);
    float idxF = (yStart - p.y) / spacing;
    int iCenter = int(floor(idxF + 0.5));

    // Check current and immediate neighbor frozen strata (-1, 0, +1)
    for (int k = -1; k <= 1; k++) {
        int layer = iCenter + k;
        if (layer < 0 || layer > 11) continue;

        float lf = float(layer);
        float h1 = hash11(lf * 17.3 + seed * 5.1);
        float h2 = hash11(lf * 31.7 + seed * 8.9);
        float h3 = hash11(lf * 47.1 + seed * 2.3);
        float h4 = hash11(lf * 61.9 + seed * 6.7);

        // Occasional skipped stratum creates natural vertical gaps between cold snaps
        if (h4 < 0.16 && layer > 0) continue;

        // Vertical jitter + downward-growing disc radius (small older discs at top -> wide thin pancakes deeper!)
        float layerY = yStart - (lf + (h1 - 0.5) * 0.34) * spacing;
        float depthNorm = sat((-layerY) / 1.38);

        float rx = (0.044 + 0.145 * safePow(depthNorm, 0.78)) * (0.68 + 0.56 * h2) * sc;
        float rz = rx * (0.86 + 0.26 * h3);
        // Authentic thin wafer/pancake methane pocket aspect ratio (clearly separated tiers!)
        float ry = clamp(rx * (0.125 + 0.055 * (1.0 - depthNorm)), 0.0075, 0.021);

        // Horizontal offset jitter per disc (rising bubbles wobble slightly before pinning)
        vec2 offXZ = (vec2(h2, h3) - 0.5) * (0.095 * sc);
        vec3 bp = vec3(qxz - offXZ, p.y - layerY).xzy;

        // Clean surface-tension-rounded circular/oval disc with gentle natural meniscus edge
        float ang = safeAtan(bp.z, bp.x);
        float wobble = 1.0 + 0.042 * sin(ang * 3.0 + seed + lf * 2.1) + 0.022 * cos(ang * 5.0 - lf * 1.7);
        vec3 radii = vec3(rx * wobble, ry, rz * wobble);

        // Buoyancy asymmetry: convex domed top pressed against freeze front, flatter underside
        vec3 bpAsym = bp;
        if (bpAsym.y < 0.0) bpAsym.y *= 1.45;

        float dDisc = sdEllipsoid(bpAsym, radii);

        // Occasional coalesced twin pancake lobe next to main disc
        if (h1 > 0.68) {
            vec2 twinOff = rot2(h3 * TAU) * vec2(rx * 0.72, 0.0);
            vec3 tp = bp - vec3(twinOff.x, (h4 - 0.5) * 0.010, twinOff.y);
            float dTwin = sdEllipsoid(tp, vec3(rx * 0.42, ry * 0.85, rx * 0.40));
            dDisc = smin(dDisc, dTwin, 0.008);
        }

        // Tiny pinhead satellite micro-bubbles pinned near the main disc's rim
        if (h2 > 0.52) {
            vec2 mOff = rot2(h4 * TAU + 1.4) * vec2(rx * 1.24 + 0.016, 0.0);
            vec3 mp = bp - vec3(mOff.x, 0.014 * (h1 - 0.5), mOff.y);
            float dMicro = length(mp * vec3(1.0, 1.8, 1.0)) - (0.0055 + 0.0045 * h3) * sc;
            dDisc = min(dDisc, dMicro);
        }

        if (dDisc < dMin) {
            dMin = dDisc;
            bubbleAge = depthNorm;
        }
    }

    // Active unfrozen methane bubble rising slowly below the ice-water freeze front (seamless 3.0s loop)
    float phase = fract(uTime / 3.0 + hash11(seed * 9.3));
    float riseY = mix(-1.72, -1.26, phase);
    vec2 riseWob = vec2(sin(phase * TAU + seed), cos(phase * TAU + seed * 1.7)) * 0.024;
    vec3 rp = vec3(qxz - riseWob, p.y - riseY).xzy;
    // Bubble flattens smoothly as it approaches and docks against the ice bottom
    float dockFlat = mix(1.0, 2.2, smoothstep(-1.42, -1.26, riseY));
    float dRise = sdEllipsoid(rp, vec3(0.055 * sc, 0.042 * sc / dockFlat, 0.052 * sc));
    if (dRise < dMin) {
        dMin = dRise;
        bubbleAge = 1.0;
    }

    return dMin;
}

// Complete interior bubble SDF across all 11 benthic stacks + stray micro-bubble trails
float mapBubbles(vec3 p, out float bubbleAge) {
    float dMin = 10.0;
    bubbleAge = 0.0;
    for (int i = 0; i < NUM_STACKS; i++) {
        float age;
        float d = evalStackSDF(p, getStackSpec(i), age);
        if (d < dMin) {
            dMin = d;
            bubbleAge = age;
        }
    }

    // Sparse pinhead micro-bubbles suspended naturally in the upper clear ice (fine sub-mm scale)
    if (p.y < -0.02 && p.y > -0.68) {
        vec3 cellScale = vec3(5.8, 8.2, 5.8);
        vec3 gp = p * cellScale;
        vec3 cid = floor(gp);
        vec3 cf = gp - cid - 0.5;
        float h = hash31(cid + vec3(3.1, 7.4, 2.9));
        if (h > 0.88) {
            vec3 jitter = (vec3(hash31(cid + 1.1), hash31(cid + 2.3), hash31(cid + 4.7)) - 0.5) * 0.46;
            float rMicro = (0.014 + 0.018 * fract(h * 19.3)) / 5.8;
            float dM = length((cf - jitter) / cellScale * vec3(1.0, 1.65, 1.0)) - rMicro;
            if (dM < dMin) {
                dMin = dM;
                bubbleAge = sat(-p.y / 1.3);
            }
        }
    }
    return dMin;
}

float mapBubblesDist(vec3 p) {
    float dummy;
    return mapBubbles(p, dummy);
}

// Unit-sign tetrahedral normal for bubbles (prompt.md H.2)
vec3 calcBubbleNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapBubblesDist(p + k.xyy * eps) +
        k.yyx * mapBubblesDist(p + k.yyx * eps) +
        k.yxy * mapBubblesDist(p + k.yxy * eps) +
        k.xxx * mapBubblesDist(p + k.xxx * eps)
    );
}

// -----------------------------------------------------------------------------
// Internal Thermal Contraction Cleavage Cracks inside the Clear Ice Slab
// -----------------------------------------------------------------------------
// Helper for exact conservative fracture distance so raymarch never skips across thin cleavage planes
float fractureDistEst(vec3 p) {
    float c1 = (p.x * 0.72 + p.z * 0.69 - 0.14)
             + 0.14 * sin(p.z * 2.1 - 0.4)
             + 0.055 * p.y * 1.4;
    float c2 = (p.x * -0.58 + p.z * 0.81 - 0.22)
             + 0.10 * sin(p.x * 2.8 + 1.1)
             - 0.06 * p.y;
    return min(abs(c1), abs(c2));
}

// Returns razor-sharp TIR silver-cyan internal thermal cleavage crack contribution
float evalFracturePlane(vec3 p, vec3 rd, out vec3 fracNormal) {
    // Primary curved thermal contraction crack slicing cleanly through the black lake ice
    float c1 = (p.x * 0.72 + p.z * 0.69 - 0.14)
             + 0.14 * sin(p.z * 2.1 - 0.4)
             + 0.055 * p.y * 1.4
             + 0.012 * (vnoise3(p * 3.8) - 0.5);
    // Secondary branching stress fracture meeting the primary crack
    float c2 = (p.x * -0.58 + p.z * 0.81 - 0.22)
             + 0.10 * sin(p.x * 2.8 + 1.1)
             - 0.06 * p.y
             + 0.010 * (vnoise3(p * 4.2 + 5.1) - 0.5);

    float d1 = abs(c1);
    float d2 = abs(c2);
    float depthFade1 = smoothstep(-0.96, -0.42, p.y) * smoothstep(0.0, -0.012, p.y);
    float depthFade2 = smoothstep(-0.68, -0.22, p.y) * smoothstep(0.0, -0.015, p.y) * smoothstep(-0.22, 0.30, p.x);

    // Razor-sharp core cleavage edge + subtle wider conchoidal sheen halo
    float core1 = exp(-sq(d1 / 0.0036)) * 1.25 + exp(-sq(d1 / 0.0105)) * 0.28;
    float core2 = exp(-sq(d2 / 0.0032)) * 1.05 + exp(-sq(d2 / 0.0090)) * 0.22;
    float w1 = core1 * depthFade1;
    float w2 = core2 * depthFade2;

    // Crisp conchoidal ice-cleavage micro-facets along the fracture surface
    float conchoidal = 0.52 + 0.48 * vnoise3(p * vec3(7.5, 16.0, 7.5));
    float glintBand  = smoothstep(0.62, 0.94, vnoise3(p * vec3(14.0, 26.0, 14.0)));
    float mask = max(w1, w2) * (conchoidal + 0.55 * glintBand);

    fracNormal = (w1 >= w2)
        ? safeNorm(vec3(0.72, 0.08, 0.69))
        : safeNorm(vec3(-0.58, -0.06, 0.81));

    float oblique = 1.0 - abs(dot(rd, fracNormal));
    return mask * (0.38 + 1.15 * safePow(oblique, 2.0));
}

// -----------------------------------------------------------------------------
// Lighting, Alpine Winter Sky & Fresnel Utilities
// -----------------------------------------------------------------------------
void getLights(out vec3 keyDir, out vec3 keyCol, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (uLightMode == 1) {
        keyDir  = safeNorm(vec3( 0.58, 0.52,  0.63));
        keyCol  = vec3(2.35);
        fillCol = vec3(0.45);
        rimDir  = safeNorm(vec3(-0.65, 0.36, -0.66));
        rimCol  = vec3(0.82);
    } else if (uLightMode == 2) {
        // Grazing: crisp low winter sun skimming wind-scoured scratches & top bubble discs
        keyDir  = safeNorm(vec3( 0.88, 0.16,  0.45));
        keyCol  = vec3(3.05, 2.42, 1.85);
        fillCol = vec3(0.24, 0.44, 0.64);
        rimDir  = safeNorm(vec3(-0.76, 0.25, -0.60));
        rimCol  = vec3(0.55, 0.86, 1.15);
    } else if (uLightMode == 3) {
        // Backlit: strong cold alpine sun forward-lighting the translucent black ice & glowing fractures
        keyDir  = safeNorm(vec3(-0.12, 0.34,  0.93));
        keyCol  = vec3(3.10, 2.75, 2.40);
        fillCol = vec3(0.28, 0.52, 0.72);
        rimDir  = safeNorm(vec3( 0.62, 0.42,  0.66));
        rimCol  = vec3(0.70, 1.05, 1.32);
    } else {
        // Hero: high-clarity winter alpine sun refracting deeply into dark emerald-indigo black ice
        keyDir  = safeNorm(vec3( 0.54, 0.48,  0.69));
        keyCol  = vec3(2.85, 2.60, 2.30);
        fillCol = vec3(0.24, 0.46, 0.66);
        rimDir  = safeNorm(vec3(-0.68, 0.38, -0.62));
        rimCol  = vec3(0.56, 0.86, 1.12);
    }
}

vec3 winterSky(vec3 rd, vec3 keyDir, vec3 keyCol) {
    float elev = sat(rd.y);
    vec3 zenCol = (uLightMode == 1) ? vec3(0.18) : vec3(0.08, 0.22, 0.42);
    vec3 horCol = (uLightMode == 1) ? vec3(0.54) : vec3(0.46, 0.60, 0.72);
    vec3 sky = mix(horCol, zenCol, safePow(elev, 0.55));

    float sunDot = sat(dot(rd, keyDir));
    sky += keyCol * (0.16 * safePow(sunDot, 12.0) + 0.85 * safePow(sunDot, 160.0));

    // Distant snow-dusted Rockies ridge reflected subtly in the black lake ice
    float az = safeAtan(rd.x, rd.z);
    float peakH = 0.065 + 0.085 * fbm2(vec2(az * 2.8, 1.7)) + 0.035 * sin(az * 5.0 + 1.2);
    if (rd.y < peakH + 0.02 && rd.y > -0.05) {
        float mMask = 1.0 - smoothstep(peakH - 0.008, peakH + 0.008, rd.y);
        float snowLine = smoothstep(peakH * 0.45, peakH * 0.88, rd.y);
        vec3 rockCol = (uLightMode == 1) ? vec3(0.18) : vec3(0.12, 0.18, 0.26);
        vec3 snowCol = (uLightMode == 1) ? vec3(0.58) : vec3(0.56, 0.66, 0.76);
        sky = mix(sky, mix(rockCol, snowCol, snowLine * 0.75), mMask * 0.78);
    }
    return max(vec3(0.0), sky);
}

// Exact unpolarized dielectric Fresnel reflectance
float fresnelDielectric(float cosI, float eta) {
    float sin2I = max(0.0, 1.0 - cosI * cosI);
    float sin2T = eta * eta * sin2I;
    if (sin2T >= 1.0) return 1.0;
    float cosT = sqrt(max(0.0, 1.0 - sin2T));
    float rs = (eta * cosI - cosT) / max(eta * cosI + cosT, 1e-5);
    float rp = (cosI - eta * cosT) / max(cosI + eta * cosT, 1e-5);
    return clamp(0.5 * (rs * rs + rp * rp), 0.0, 1.0);
}

float ggxSpec(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float ndh = sat(dot(N, H));
    float ndl = sat(dot(N, L));
    float ndv = max(dot(N, V), 1e-4);
    float a = max(rough * rough, 0.003);
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);
    float k = (rough + 1.0);
    k = (k * k) * 0.125;
    float G = (ndv / (ndv * (1.0 - k) + k)) * (ndl / (ndl * (1.0 - k) + k));
    return (D * G) / max(4.0 * ndv * ndl + 1e-4, 1e-4) * ndl;
}

// Beer-Lambert absorption of clear glacial black lake ice (crisp snow-white shallow -> emerald-sapphire deep!)
vec3 iceAbsorption(float pathLen) {
    vec3 sigma = (uLightMode == 1) ? vec3(0.84) : vec3(1.36, 0.44, 0.32);
    return exp(-sigma * max(pathLen, 0.0));
}

// Upward shadow cast by upper frozen methane discs onto lower discs in the same stack!
float bubbleStackShadow(vec3 p, vec3 L) {
    float res = 1.0;
    float t = 0.022;
    for (int i = 0; i < 16; i++) {
        vec3 sp = p + L * t;
        if (sp.y > -0.01) break;
        float h = mapBubblesDist(sp);
        if (h < 0.001) return 0.24;
        res = min(res, 7.5 * h / t);
        t += max(h * 0.78, 0.018);
        if (t > 0.75) break;
    }
    return clamp(res, 0.24, 1.0);
}

// -----------------------------------------------------------------------------
// Interior Refracted Raymarch: Methane Bubble Stacks + Thermal Cracks + Abyss
// -----------------------------------------------------------------------------
vec3 traceIceInterior(vec3 pEntry, vec3 rdRefr, vec3 keyDir, vec3 keyCol, vec3 fillCol, vec3 rimCol) {
    // Refracted sunlight direction inside the lake ice (Snell's law)
    vec3 sunInIce = safeNorm(refract(-keyDir, vec3(0.0, 1.0, 0.0), 1.0 / IOR_ICE));
    vec3 lightDir = -sunInIce;

    float t = 0.008;
    float tPrev = 0.008;
    float tMax = 3.8;
    vec3 fractureAccum = vec3(0.0);
    float hitAge = 0.0;
    bool hitBubble = false;

    for (int i = 0; i < 156; i++) {
        vec3 p = pEntry + rdRefr * t;
        if (p.y < -1.85 || t > tMax) break;

        float age;
        float d = mapBubbles(p, age);
        float eps = 0.0007 + 0.00035 * t;

        if (d < eps) {
            // 4-step bisection refinement for razor-sharp oblate bubble contours
            if (d < 0.0) {
                float lo = tPrev;
                float hi = t;
                for (int b = 0; b < 4; b++) {
                    float mid = 0.5 * (lo + hi);
                    if (mapBubblesDist(pEntry + rdRefr * mid) < 0.0) hi = mid;
                    else lo = mid;
                }
                t = hi;
            }
            mapBubbles(pEntry + rdRefr * t, hitAge);
            hitBubble = true;
            break;
        }

        float stepLen = clamp(d * 0.58, 0.0012, 0.052);
        // Adaptive local stepping near internal thermal cleavage cracks (zero contour slicing!)
        if (p.y > -0.98) {
            float df = fractureDistEst(p);
            if (df < 0.042) {
                stepLen = min(stepLen, max(df * 0.30, 0.0024));
            }
            vec3 pMid = p + rdRefr * (0.5 * stepLen);
            vec3 fn;
            float fMask = evalFracturePlane(pMid, rdRefr, fn);
            if (fMask > 0.003) {
                float fSpec = safePow(sat(abs(dot(reflect(rdRefr, fn), lightDir))), 18.0);
                vec3 crackTint = (uLightMode == 1) ? vec3(0.88) : vec3(0.76, 0.96, 1.06);
                float backBoost = (uLightMode == 3) ? 1.50 : 1.0;
                fractureAccum += iceAbsorption(t) * crackTint * fMask * (0.30 + 0.85 * fSpec) * backBoost * stepLen * 15.0;
            }
        }

        tPrev = t;
        t += stepLen;
    }

    vec3 outCol = vec3(0.0);

    if (hitBubble) {
        vec3 hp = pEntry + rdRefr * t;
        vec3 N = calcBubbleNormal(hp, 0.0012);
        vec3 V = -rdRefr;

        // Authentic frozen methane gas-cavity microstructure:
        // 1. Fine radial freeze-front ice crystal striations + micro-frosted ceiling texture
        float bAng = safeAtan(N.z, N.x);
        float radialSpokes = 0.5 + 0.5 * sin(bAng * 18.0 + vnoise3(hp * 22.0) * 5.0);
        float frostFine = vnoise3(hp * 72.0) * 0.55 + vnoise3(hp * 155.0) * 0.45;
        float ceilingTex = sat(0.55 * frostFine + 0.45 * radialSpokes);

        // Micro-frosted crystal normal perturbation on the domed gas-ice interface
        float epsB = 0.0018;
        float fn0 = vnoise3(hp * 85.0);
        float fnx = vnoise3(hp * 85.0 + vec3(epsB * 85.0, 0.0, 0.0));
        float fnz = vnoise3(hp * 85.0 + vec3(0.0, 0.0, epsB * 85.0));
        vec3 nBubble = safeNorm(N + vec3(fnx - fn0, 0.0, fnz - fn0) * 0.24);

        // Inter-tier self-shadowing from upper methane discs stacked directly above this disc
        float shStack = bubbleStackShadow(hp + N * 0.012, lightDir);

        // Exact ice-to-gas interface (n1 = 1.31 -> n2 = 1.00):
        // Grazing angles along the flattened disc equator undergo TOTAL INTERNAL REFLECTION (bright silver-white rim!)
        // while the steeper center transmits subtly into the darker pressurized gas cavity beneath!
        float cosI = sat(dot(nBubble, V));
        float fTIR = fresnelDielectric(cosI, IOR_ICE);
        float equatorRim = smoothstep(0.75, 0.15, abs(N.y)); // brightest right around the flattened disc rim!
        float centerDome = smoothstep(0.35, 0.92, N.y);

        // Crisp chalky-white frost ceiling rim + delicate pale translucent cavity center
        vec3 rimWhite   = (uLightMode == 1) ? vec3(0.96) : vec3(0.96, 0.99, 1.00);
        vec3 domeFrost  = (uLightMode == 1) ? vec3(0.82) : vec3(0.84, 0.93, 0.98);
        vec3 cavityCore = (uLightMode == 1) ? vec3(0.52) : vec3(0.46, 0.72, 0.84);
        vec3 bAlbedo = mix(cavityCore, domeFrost, 0.35 + 0.65 * ceilingTex);
        bAlbedo = mix(bAlbedo, rimWhite, sat(equatorRim * 0.68 + (1.0 - centerDome) * 0.25));

        float ndl = sat(dot(nBubble, lightDir));
        float wrap = sat((dot(nBubble, lightDir) + 0.38) / 1.38);
        float spec = ggxSpec(nBubble, V, lightDir, 0.13);

        // Subtle dark gas-pocket internal shadow right beneath the bright frosted ceiling rim
        float rimContrast = mix(0.72, 1.08, sat(equatorRim * 0.75 + 0.35 * ceilingTex));
        float backGlow = (uLightMode == 3) ? (0.52 * safePow(sat(dot(V, -lightDir)), 2.2) + 0.26) : 0.08;

        vec3 skyInIce = (uLightMode == 1) ? vec3(0.44) : vec3(0.28, 0.56, 0.74);
        vec3 bubbleLit = bAlbedo * rimContrast * (
            keyCol * (0.46 * ndl + 0.32 * wrap) * (0.30 + 0.70 * shStack) * 0.78 +
            skyInIce * (0.38 + 0.62 * sat(nBubble.y)) * (0.50 + 0.50 * shStack)
        );
        // Razor-crisp silver-white TIR meniscus halo around every flattened methane pancake!
        vec3 tirTint = (uLightMode == 1) ? vec3(0.96) : vec3(0.92, 0.98, 1.04);
        bubbleLit += tirTint * fTIR * (0.42 + 0.48 * equatorRim) * (0.40 + 0.60 * shStack) * (0.58 + 0.42 * sat(keyDir.y + 0.4));
        bubbleLit += keyCol * spec * 0.78 * shStack;
        bubbleLit += bAlbedo * keyCol * backGlow * 0.55;

        // Apply Beer-Lambert absorption along BOTH camera ray & downward sunlight path
        float depthDown = max(0.0, -hp.y);
        float sunPath = depthDown / max(lightDir.y, 0.25);
        float clarity = mix(1.0, 0.76, sat(uOpen));
        vec3 atten = iceAbsorption((t + sunPath * 0.44) * clarity);

        vec3 deepScatter = (uLightMode == 1) ? vec3(0.015) : vec3(0.004, 0.020, 0.032);
        float scatterAmt = 1.0 - exp(-t * 0.34);
        outCol = bubbleLit * atten + deepScatter * scatterAmt * (0.60 + 0.40 * keyCol.g);
    } else {
        // Ray missed all bubbles and plunges into the dark abyssal lake water beneath the clear ice
        float phase = fract(uTime / 3.0);
        // Subtle animated refracted caustic shafts descending into deep teal-indigo winter lake water
        vec2 cUV = (pEntry.xz + rdRefr.xz * 1.4) * 2.0;
        float caust = fbm2(cUV + vec2(0.18 * sin(TAU * phase), 0.14 * cos(TAU * phase)));
        caust = safePow(sat(caust * 1.30 - 0.28), 3.2);

        vec3 abyssCol = (uLightMode == 1) ? vec3(0.012) : vec3(0.003, 0.014, 0.026);
        vec3 shaftTint = (uLightMode == 1) ? vec3(0.055) : vec3(0.014, 0.062, 0.088);
        float backBoost = (uLightMode == 3) ? 1.85 : 1.0;
        outCol = abyssCol + shaftTint * caust * backBoost * (0.5 + 0.5 * sat(keyDir.y * 1.6));
    }

    // Add internal thermal fracture silver-cyan glints
    outCol += fractureAccum;
    return max(vec3(0.0), outCol);
}

// -----------------------------------------------------------------------------
// Top Black-Ice Surface Shading (Wind-Polished Gloss, Micro-Scratches, Snow Dust)
// -----------------------------------------------------------------------------
vec3 shadeIceSurface(vec3 p, vec3 rd, float distT, vec3 keyDir, vec3 keyCol, vec3 fillCol, vec3 rimCol) {
    vec3 V = -rd;

    // Subtle wind-scoured micro-undulation & fine directional skate/wind-grain scratches
    float eps = 0.012;
    float h0 = fbm2(p.xz * 2.4 + vec2(1.1, -2.2));
    float hx = fbm2((p.xz + vec2(eps, 0.0)) * 2.4 + vec2(1.1, -2.2));
    float hz = fbm2((p.xz + vec2(0.0, eps)) * 2.4 + vec2(1.1, -2.2));

    // Fine directional wind-etched hairline grooves on the polished black lake ice
    vec2 scUV = rot2(0.58) * p.xz;
    float scratch = smoothstep(0.92, 0.99, vnoise2(vec2(scUV.x * 3.5, scUV.y * 46.0)));
    float scratch2 = smoothstep(0.93, 0.99, vnoise2(vec2(scUV.x * 42.0, scUV.y * 4.2) + 8.3));
    float microScratch = sat(scratch * 0.65 + scratch2 * 0.50) * (1.0 - smoothstep(2.8, 7.5, distT));

    float bumpAmp = 0.00055 * (1.0 - smoothstep(3.5, 11.0, distT));
    vec3 N = safeNorm(vec3(-(hx - h0) * (bumpAmp / eps), 1.0, -(hz - h0) * (bumpAmp / eps)));

    // Crisp wind-sculpted powdery sastrugi frost wisps on the distant perimeter (swept away when uOpen -> 1.0)
    vec2 sastrugiUV = rot2(0.28) * p.xz;
    float driftRaw = fbm2(sastrugiUV * vec2(1.05, 3.2) + vec2(3.7, -1.2))
                   + 0.24 * (vnoise2(sastrugiUV * vec2(5.5, 14.0)) - 0.5);
    float centerClear = smoothstep(0.45, 1.45, length(p.xz - vec2(0.0, 0.10)));
    float snowMask = smoothstep(0.58, 0.74, driftRaw) * centerClear * (1.0 - 0.85 * sat(uOpen));

    // 1. Snell refraction into the clear black ice slab (methane bubble stacks + fractures)
    vec3 refrDir = refract(rd, N, 1.0 / IOR_ICE);
    if (dot(refrDir, refrDir) < 1e-6) refrDir = rd;
    refrDir = safeNorm(refrDir);

    vec3 interiorCol = traceIceInterior(p, refrDir, keyDir, keyCol, fillCol, rimCol);

    // 2. Crisp Fresnel reflection of winter alpine sky on the mirror-like black ice top
    float cosI = sat(dot(N, V));
    float F = fresnelDielectric(cosI, 1.0 / IOR_ICE);
    vec3 reflDir = reflect(rd, N);
    vec3 envRefl = winterSky(reflDir, keyDir, keyCol);

    // Subtle surface specular + grazing highlight on wind-etched micro-scratches
    float rough = mix(0.038, 0.18, microScratch);
    float spec = ggxSpec(N, V, keyDir, rough);
    vec3 surfCol = mix(interiorCol, envRefl * 0.68, clamp(F * 0.68, 0.018, 0.74));
    surfCol += keyCol * spec * (0.42 + 0.52 * microScratch);

    // Subtle bright frosty scratch gleam especially legible in Grazing mode
    float scratchVis = microScratch * ((uLightMode == 2) ? 0.34 : 0.14);
    surfCol += ((uLightMode == 1) ? vec3(0.42) : vec3(0.45, 0.56, 0.64)) * scratchVis;

    // 3. Blend wispy dry windblown surface snow-dust patches
    if (snowMask > 0.002) {
        float grain = vnoise2(p.xz * 38.0);
        vec3 snowAlbedo = (uLightMode == 1) ? vec3(0.84) : vec3(0.84, 0.90, 0.96);
        float ndl = sat(dot(N, keyDir));
        vec3 snowLit = snowAlbedo * (keyCol * (0.38 + 0.62 * ndl) * 0.62 + fillCol * 0.85) * (0.92 + 0.14 * grain);
        surfCol = mix(surfCol, snowLit, snowMask * 0.72);
    }

    // Distant cold alpine horizon aerial haze
    float fog = 1.0 - exp(-sq(max(distT - 2.4, 0.0) * 0.088));
    vec3 fogCol = winterSky(safeNorm(vec3(rd.x, max(rd.y, 0.015), rd.z)), keyDir, keyCol);
    return mix(max(vec3(0.0), surfCol), fogCol, clamp(fog, 0.0, 0.94));
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping, Camera & Main
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    vec3 y = x / (1.0 + 0.038 * x);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp(((y * (a * y + b)) / max(y * (c * y + d) + e, vec3(1e-5))) * 0.96, 0.0, 0.992);
}

void getCamera(out vec3 ro, out vec3 ta, out float focal) {
    float phase = fract(uTime / 3.0);
    float sway = 0.042 * sin(TAU * phase);
    if (uCamMode == 1) {
        // ~2.5x Macro close-up peering steeply down into the primary frozen methane bubble stack & crack
        ro = vec3(0.24 + sway * 0.35, 0.86, -0.58);
        ta = vec3(-0.02, -0.26, 0.06);
        focal = 2.45;
    } else {
        // Hero oblique downward lake-ice perspective revealing multiple deep vertical bubble columns
        ro = vec3(0.14 + sway, 1.38, -1.62);
        ta = vec3(0.00, -0.22, 0.24);
        focal = 1.98;
    }
}

vec3 renderSample(vec2 offset) {
    vec3 ro, ta;
    float focal;
    getCamera(ro, ta, focal);

    vec3 fwd = safeNorm(ta - ro);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    vec3 keyDir, keyCol, fillCol, rimDir, rimCol;
    getLights(keyDir, keyCol, fillCol, rimDir, rimCol);

    vec3 col;
    if (rd.y < -0.0005) {
        float tIce = -ro.y / rd.y;
        if (tIce > 0.01 && tIce < FAR) {
            vec3 p = ro + rd * tIce;
            col = shadeIceSurface(p, rd, tIce, keyDir, keyCol, fillCol, rimCol);
        } else {
            col = winterSky(rd, keyDir, keyCol);
        }
    } else {
        col = winterSky(rd, keyDir, keyCol);
    }

    // Subtle deep-water ambient floor so black ice stays rich & atmospheric (lumMin >= 4)
    col += (uLightMode == 1) ? vec3(0.005) : vec3(0.003, 0.006, 0.009);

    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }
    return max(vec3(0.0), col);
}

void main() {
    vec3 c0 = renderSample(vec2(-0.22,  0.18));
    vec3 c1 = renderSample(vec2( 0.22, -0.18));
    vec3 linear = 0.5 * (c0 + c1);

    vec3 mapped = acesFilm(linear * 0.96);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        srgb = vec3(srgb.g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
