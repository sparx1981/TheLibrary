#version 300 es
// Study 15: Botryoidal Malachite Shell Cutaway
// 3D mammillary shell of supergene malachite (Cu2CO3(OH)2) botryoids growing over
// an angular fractured limonite-goethite core, opened by a museum wedge cutaway.
// The intact left and upper-rear flanks display bulbous velvety-emerald botryoidal
// domes; the front-right beveled lapidary cutaway exposes thick concentric banded
// shells wrapping each nucleation lobe, polygonal competition cusps where adjacent
// growth fronts impinge, and radiating acicular needles with anisotropic silky
// chatoyancy sweeping smoothly across the polished green rings.
// uOpen (0..1) widens the lapidary cutaway wedge deeper into the botryoidal core.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

// Keep the authored phase at the 1.2-second hero frame across a three-second loop.
float loopAngle(float rate) {
    return 6.28318530718 * fract((uTime - 1.2) / 3.0) + 1.2 * rate;
}

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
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
    float s = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.04 + vec3(13.1, 7.7, 19.3);
        a *= 0.5;
    }
    return s;
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// 20 coalescing botryoidal malachite lobes forming a rich 3D mammillary shell mound
// xyz = nucleation center, w = outer botryoidal dome radius
const int NUM_LOBES = 20;
const vec4 LOBES[NUM_LOBES] = vec4[NUM_LOBES](
    // Lush intact 3D front-left and crown botryoidal domes
    vec4(-0.46, 0.44,  0.40, 0.34),  // 0: prominent front-left velvet dome
    vec4(-0.14, 0.64,  0.34, 0.33),  // 1: upper-front center-left dome straddling cut rim
    vec4(-0.68, 0.28,  0.10, 0.29),  // 2: far-left lower grape
    vec4(-0.56, 0.64, -0.02, 0.31),  // 3: upper-left shoulder dome
    vec4(-0.24, 0.86, -0.08, 0.33),  // 4: tall crown dome
    vec4( 0.14, 0.82, -0.18, 0.32),  // 5: crown-right dome
    // Primary lobes bisected by the front-right museum wedge cutaway (bull's-eyes & cusps)
    vec4( 0.24, 0.50,  0.26, 0.38),  // 6: hero sliced center-right eye
    vec4( 0.56, 0.36,  0.04, 0.33),  // 7: right flank eye
    vec4( 0.46, 0.62, -0.18, 0.30),  // 8: upper-right eye
    vec4( 0.16, 0.30,  0.54, 0.27),  // 9: lower front-right sliced berry
    // Rear & flank supporting domes for rich 3D silhouette from all angles
    vec4(-0.44, 0.46, -0.38, 0.32),  // 10: rear-left dome
    vec4(-0.04, 0.66, -0.44, 0.34),  // 11: rear-center dome
    vec4( 0.38, 0.48, -0.44, 0.30),  // 12: rear-right dome
    vec4( 0.72, 0.24, -0.22, 0.24),  // 13: far-right base berry
    // Nested smaller mammillary pustules in dome valleys
    vec4(-0.28, 0.28,  0.60, 0.21),  // 14: front-left lower berry
    vec4(-0.62, 0.50,  0.28, 0.19),  // 15: left shoulder pustule
    vec4(-0.38, 0.78,  0.18, 0.20),  // 16: upper-left crown pustule
    vec4( 0.02, 0.96,  0.04, 0.19),  // 17: apex berry
    vec4( 0.68, 0.46,  0.20, 0.20),  // 18: outer-right sliced pustule
    vec4(-0.56, 0.24, -0.26, 0.24)   // 19: rear-left base berry
);

// Museum wedge cutaway removing the front-right octant/wedge of the botryoid shell:
// Point is removed where BOTH cutPlaneA > 0 and cutPlaneB > 0.
float cutPlaneA(vec3 p) {
    // Front-facing oblique cut slicing through the right-side lobes
    vec3 nA = normalize(vec3(0.18, 0.10, 0.978));
    float offA = mix(0.10, -0.06, sat(uOpen));
    return dot(p, nA) - offA;
}

float cutPlaneB(vec3 p) {
    // Right-facing oblique cut slicing down alongside the intact left domes
    vec3 nB = normalize(vec3(0.965, 0.14, 0.22));
    float offB = mix(0.06, -0.10, sat(uOpen));
    return dot(p, nB) - offB;
}

float cutawayWedge(vec3 p) {
    // Inside removed wedge when both planes are positive -> smin gives crisp mitered corner
    return smin(cutPlaneA(p), cutPlaneB(p), 0.016);
}

// Angular fractured dark limonite-goethite matrix pedestal & inner core beneath the malachite shell
float mapMatrixCore(vec3 p) {
    // Craggy multi-plane fractured base rock
    vec3 q = p - vec3(-0.05, 0.16, -0.06);
    float dPoly = -10.0;
    // 7 angled fracture cleavage planes for crisp natural rock silhouette
    dPoly = max(dPoly, dot(q, normalize(vec3( 0.85, 0.35,  0.38))) - 0.80);
    dPoly = max(dPoly, dot(q, normalize(vec3(-0.88, 0.32,  0.35))) - 0.84);
    dPoly = max(dPoly, dot(q, normalize(vec3( 0.12, 0.38,  0.92))) - 0.78);
    dPoly = max(dPoly, dot(q, normalize(vec3(-0.18, 0.36, -0.91))) - 0.76);
    dPoly = max(dPoly, dot(q, normalize(vec3( 0.58, 0.42, -0.69))) - 0.82);
    dPoly = max(dPoly, dot(q, normalize(vec3(-0.62, 0.40, -0.67))) - 0.80);
    dPoly = max(dPoly, q.y - (0.14 + 0.16 * exp(-dot(q.xz, q.xz) * 2.2)));

    // Sharp rock chip & strata relief
    float strata = (fbm3(p * vec3(4.5, 11.0, 4.5) + vec3(2.1, 0.5, 4.7)) - 0.5) * 0.09;
    float chip = (vnoise3(p * 14.0 + vec3(5.3, 1.7, 8.2)) - 0.5) * 0.032;
    float d = dPoly + strata + chip;

    // Flat specimen saw-ground bottom sitting flush on y = 0
    d = smax(d, -p.y, 0.014);
    // Also cleanly sliced by the same lapidary wedge cutaway (recessed slightly so malachite shell reads clearly)
    float dWedge = cutawayWedge(p) - 0.008;
    return smax(d, dWedge, 0.010);
}

// Coalesced uncut botryoidal cluster SDF with multi-scale mammillary micro-botryoids
float mapBotryoidsRaw(vec3 p) {
    float d = 10.0;
    for (int i = 0; i < NUM_LOBES; i++) {
        vec4 lb = LOBES[i];
        float di = length(p - lb.xyz) - lb.w;
        d = smin(d, di, 0.017);
    }
    // Secondary micro-botryoidal "grape-skin" blister clusters budding across domes
    float blister = pow(sat(vnoise3(p * 14.5 + vec3(2.4, 5.1, 7.8))), 2.2) * 0.015;
    float und = (vnoise3(p * 6.8 + vec3(1.3, 4.2, 2.8)) - 0.5) * 0.012;
    float micro = (vnoise3(p * 42.0) - 0.5) * 0.0022;
    return smax(d - blister + und + micro, 0.015 - p.y, 0.018);
}

// Full specimen SDF: vec2(dist, matId)
// matId:
//   1.0 = natural velvety botryoidal malachite outer domes
//   2.0 = polished lapidary cutaway cross-section (concentric bands & radial silk)
//   3.0 = fractured dark limonite/goethite host rock core & base
vec2 mapScene(vec3 p) {
    float bound = length(p - vec3(-0.02, 0.48, 0.0)) - 1.48;
    if (bound > 0.95) return vec2(bound, 1.0);

    float dRaw = mapBotryoidsRaw(p);
    float dWedge = cutawayWedge(p);

    // Beveled lapidary wedge cutaway on the malachite shell
    float dMalachite = smax(dRaw, dWedge, 0.011);

    // Inner host matrix core & base
    float dMat = mapMatrixCore(p);

    // Malachite shell coats over the dark matrix core: where matrix pokes up into the bottom/core,
    // keep matrix solid and let the malachite shell sit cleanly atop it.
    float dFinal = dMalachite;
    float matId = 1.0;

    if (dMat < dFinal) {
        dFinal = dMat;
        matId = 3.0;
    } else {
        // Classify polished wedge cut faces vs uncut natural velvety domes
        if (dWedge > dRaw - 0.0065) {
            matId = 2.0;
        } else {
            matId = 1.0;
        }
    }

    return vec2(dFinal, matId);
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.0005, 0.00028 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Conservative raymarching with 5-step binary bisection on sign crossing
vec2 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        float hitEps = max(0.00042, 0.00022 * t);
        if (h.x < hitEps) {
            if (h.x < 0.0 && i > 0) {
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
        t += clamp(h.x * 0.70, 0.00016, 0.24);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

// Clean soft shadow (no ph zebra banding, smooth high-step convergence)
float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 56; i++) {
        float h = mapDist(p + l * t);
        if (h < 0.001) return 0.04;
        res = min(res, clamp(7.5 * h / t, 0.04, 1.0));
        t += clamp(h * 0.65, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.018 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.26 / float(i));
    }
    return clamp(ao, 0.10, 1.0);
}

// Smooth studio light/inspection motion so anisotropic silky chatoyancy glides visibly across rings
float inspectAngle() {
    return 0.65 * sin(loopAngle(1.25));
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = inspectAngle();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-1.8 + 1.1 * sw, 3.1, 2.4) - p * 0.15);
        keyCol  = vec3(1.32);
        fillDir = normalize(vec3(2.9, 1.6, 1.0));
        fillCol = vec3(0.32);
        rimDir  = normalize(vec3(-0.6, 2.2, -3.0));
        rimCol  = vec3(0.48);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.6, 0.88, 1.25 + 0.7 * sw));
        keyCol  = vec3(1.80, 1.68, 1.48);
        fillDir = normalize(vec3(2.6, 1.1, 1.3));
        fillCol = vec3(0.15, 0.19, 0.21);
        rimDir  = normalize(vec3(1.1, 1.0, -2.9));
        rimCol  = vec3(0.38, 0.46, 0.50);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(-0.8 + 0.7 * sw, 1.45, -3.5));
        keyCol  = vec3(1.98, 1.88, 1.68);
        fillDir = normalize(vec3(-1.3, 1.8, 2.6));
        fillCol = vec3(0.22, 0.26, 0.26);
        rimDir  = normalize(vec3(2.3, 1.4, -2.4));
        rimCol  = vec3(1.15, 1.38, 1.36);
    } else {
        keyDir  = normalize(vec3(-1.6 + 1.35 * sw, 3.05, 2.45 - 0.55 * sw) - p * 0.15);
        keyCol  = vec3(1.42, 1.36, 1.24);
        fillDir = normalize(vec3(2.9, 1.65, 0.95));
        fillCol = vec3(0.25, 0.34, 0.36);
        rimDir  = normalize(vec3(-0.9, 2.1, -3.0));
        rimCol  = vec3(0.62, 0.72, 0.74);
    }
}

vec3 studioSky(vec3 d, vec3 p, float rough) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float sw = inspectAngle();

    vec3 lowCol  = mix(vec3(0.018, 0.024, 0.024), vec3(0.028), neutral);
    vec3 highCol = mix(vec3(0.14, 0.17, 0.175), vec3(0.18), neutral);
    vec3 c = mix(lowCol, highCol, smoothstep(-0.22, 0.85, d.y));

    vec3 a = normalize(d + vec3(0.05 * p.x, 0.02 * p.y, 0.05 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.032 + rough * 0.82;
    float above = smoothstep(0.02, 0.20, a.y);

    float keyPanel = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.45 - 0.42 * sw) - 0.42, abs(uv.y + 0.26) - 0.56));
    float rimStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.18) - 0.15, abs(uv.y - 0.18) - 1.32));
    float negFlag  = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.22) - 0.24, abs(uv.y + 0.10) - 1.15));

    float az = atan(a.z, a.x + 1e-7);
    float sideWin = exp(-sq((az + 0.82 - 0.32 * sw) / (0.09 + rough * 0.42))) *
                    smoothstep(-0.42, -0.04, a.y) * (1.0 - smoothstep(0.45, 0.80, a.y));

    vec3 keyCol = mix(vec3(2.35, 2.25, 2.10), vec3(2.00), neutral);
    vec3 rimCol = mix(vec3(1.28, 1.52, 1.58), vec3(1.48), neutral);
    vec3 winCol = mix(vec3(1.15, 1.28, 1.26), vec3(1.20), neutral);

    if (uLightMode == 2) {
        keyPanel *= 0.22;
        sideWin *= 2.5;
    } else if (uLightMode == 3) {
        keyPanel *= 0.16;
        rimStrip *= 2.3;
        c *= 0.45;
    }

    c += winCol * sideWin * 0.65;
    float flagAtten = 1.0 - 0.82 * negFlag * above;
    return c * flagAtten + above * (keyCol * keyPanel + rimCol * rimStrip);
}

// GGX microfacet specular (Trowbridge-Reitz / Walter-Smith)
float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.032);
    float r2 = r * r;
    float a2 = max(0.0015, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(8.0, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.12) * (ndv + 0.12), 1e-4));
}

// Oren-Nayar rough diffuse
float orenNayar(vec3 n, vec3 v, vec3 l, float rough) {
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.001);
    float s2 = rough * rough;
    float A = 1.0 - 0.5 * (s2 / (s2 + 0.33));
    float B = 0.45 * (s2 / (s2 + 0.09));
    vec3 vp = normalize(v - n * ndv + vec3(1e-5));
    vec3 lp = normalize(l - n * ndl + vec3(1e-5));
    float cosPhi = max(0.0, dot(vp, lp));
    float sinA = sqrt(max(0.0, 1.0 - ndl * ndl));
    float sinB = sqrt(max(0.0, 1.0 - ndv * ndv));
    float alpha = max(sinA, sinB);
    float tanBeta = min(sinA / max(ndl, 0.05), sinB / max(ndv, 0.05));
    return ndl * (A + B * cosPhi * alpha * tanBeta);
}

// Authentic botryoidal malachite growth-front field:
// Weighted Voronoi accretion across all 20 nucleation centers with organic diffusion warp
void evalMalachiteGrowth(vec3 p, out float gBest, out float suture, out vec3 winCtr, out float winId) {
    // Multi-scale organic warp so bands flow naturally like real Katanga malachite
    vec3 warp1 = vec3(
        fbm3(p * 3.8 + vec3(3.1, 7.4, 1.9)) - 0.5,
        fbm3(p * 3.8 + vec3(11.7, 2.3, 8.6)) - 0.5,
        fbm3(p * 3.8 + vec3(6.4, 14.2, 5.1)) - 0.5
    ) * 0.048;
    vec3 warp2 = vec3(
        vnoise3(p * 13.0 + vec3(1.2, 5.8, 9.4)) - 0.5,
        vnoise3(p * 13.0 + vec3(8.5, 2.1, 3.7)) - 0.5,
        vnoise3(p * 13.0 + vec3(4.9, 11.3, 6.2)) - 0.5
    ) * 0.011;
    vec3 pw = p + warp1 + warp2;

    float d1 = 10.0;
    float d2 = 10.0;
    winCtr = LOBES[0].xyz;
    winId = 0.0;

    for (int i = 0; i < NUM_LOBES; i++) {
        vec4 lb = LOBES[i];
        float gi = length(pw - lb.xyz) - lb.w;
        if (gi < d1) {
            d2 = d1;
            d1 = gi;
            winCtr = lb.xyz;
            winId = float(i);
        } else if (gi < d2) {
            d2 = gi;
        }
    }

    // Crisp scalloped shell accretion contour (small fillet preserves sharp fortification cusps)
    gBest = smin(d1, d2, 0.0085);
    suture = 1.0 - smoothstep(0.001, 0.022, d2 - d1);
}

// Deep, jewel-like Congolese malachite banding palette (razor-crisp Liesegang rings + radiating needles)
vec3 malachiteBandColor(float g, float radialFiber, float fineNeedle, float suture, float winId, out float bandSilky) {
    float phase = -g * 39.0 + 0.25 * sin(winId * 2.7);

    // Crisp rhythmic chemical-precipitation pulses (sharp step-edges between velvet-black & bright bands!)
    float wSlow = 0.5 + 0.5 * sin(phase * 0.85 + 1.05 * sin(phase * 0.42));
    float wMed  = 0.5 + 0.5 * sin(phase * 2.25 + 1.30 * cos(phase * 0.68));
    float wFine = 0.5 + 0.5 * sin(phase * 7.20 + 0.85 * sin(phase * 2.1));
    float wMicro = 0.5 + 0.5 * sin(phase * 16.5 + 0.5 * sin(phase * 5.0));

    // Authentic Katanga malachite mineral stops (linear RGB, deep emerald-black to luminous mint-turquoise)
    vec3 colObsidianGreen = vec3(0.002, 0.014, 0.007);
    vec3 colDeepForest    = vec3(0.007, 0.072, 0.032);
    vec3 colEmerald       = vec3(0.019, 0.195, 0.082);
    vec3 colJadeTurq      = vec3(0.042, 0.315, 0.162);
    vec3 colMintRibbon    = vec3(0.205, 0.520, 0.300);

    // Crisp geological step boundaries (sharper smoothsteps -> vivid banded stratification!)
    float darkZone   = smoothstep(0.28, 0.46, wSlow);
    float vividZone  = smoothstep(0.46, 0.68, wMed) * (0.28 + 0.72 * darkZone);
    float mintRibbon = smoothstep(0.82, 0.91, wMed) * smoothstep(0.32, 0.65, wSlow);

    vec3 col = mix(colObsidianGreen, colDeepForest, smoothstep(0.14, 0.34, wSlow));
    col = mix(col, colEmerald, darkZone * 0.88);
    col = mix(col, colJadeTurq, vividZone * 0.82);
    col = mix(col, colMintRibbon, mintRibbon * 0.90);

    // Razor-sharp Liesegang concentric dark-velvet growth hairlines & micro-laminae
    float darkHair = smoothstep(0.80, 0.94, 1.0 - wFine);
    float fineStep = smoothstep(0.76, 0.95, 1.0 - wMicro);
    col *= (1.0 - 0.68 * darkHair) * (1.0 - 0.24 * fineStep);

    // Crisp pale-mint inner accretion collar right beneath the dark velvety botryoidal skin
    float innerCollar = exp(-sq((g + 0.022) / 0.0095));
    col = mix(col, colMintRibbon * 0.92, 0.64 * innerCollar);
    float outerCrust = smoothstep(-0.011, 0.001, g);
    col = mix(col, colObsidianGreen * 1.25, 0.84 * outerCrust);

    // Crisp radiating acicular crystal needle sprays crossing perpendicular to the concentric bands!
    float needleMod = (0.76 + 0.44 * radialFiber) * (0.88 + 0.24 * fineNeedle);
    col *= needleMod;

    // Polygonal impingement cusp suture darkening with crisp crystalline contact seam
    col = mix(col, colObsidianGreen * 1.05, 0.66 * suture);

    bandSilky = sat(0.28 + 0.52 * vividZone + 0.36 * mintRibbon) * (0.72 + 0.46 * fineNeedle);
    return col;
}

vec3 shadeSpecimen(vec3 p, vec3 n, vec3 rd, float t, float matId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.014, keyDir, 3.2);
    float ao = calcAO(p, n);

    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir) * 0.5 + 0.5, 0.0);
    float ndr = max(dot(n, rimDir), 0.0);
    float ndv = max(dot(n, v), 0.01);

    // ------------------------------------------------------------------
    // Material 2.0: Polished Lapidary Wedge Cutaway Face
    // ------------------------------------------------------------------
    if (abs(matId - 2.0) < 0.5) {
        float gBest, suture, winId;
        vec3 winCtr;
        evalMalachiteGrowth(p, gBest, suture, winCtr, winId);

        // Local radial acicular fibre tangent radiating from winning nucleation center
        vec3 radVec = p - winCtr;
        float radLen = max(length(radVec), 1e-4);
        vec3 radDir = radVec / radLen;
        vec3 tanRaw = radDir - n * dot(radDir, n);
        float tanLen = length(tanRaw);
        vec3 fibreT = (tanLen > 1e-3) ? (tanRaw / tanLen) : normalize(cross(n, vec3(0.0, 1.0, 0.01)));
        vec3 fibreB = cross(n, fibreT);

        // Build local cut-plane basis for razor-crisp anti-aliased radial acicular needle sprays!
        vec3 uAx = normalize(cross(n, vec3(0.0, 1.0, 0.05)));
        vec3 vAx = cross(n, uAx);
        vec2 rel2 = vec2(dot(radVec, uAx), dot(radVec, vAx));
        float theta = atan(rel2.y, rel2.x + 1e-7);
        float fw = min(length(fwidth(rel2)) / max(radLen, 0.025) * 56.0, 3.0);
        float fiberRes = 1.0 - smoothstep(0.65, 2.4, fw);
        float fineRes  = 1.0 - smoothstep(0.30, 1.35, fw);

        // Multi-scale radiating crystal sprays (bundles + hair-fine acicular needles)
        float radialFiber = mix(0.5,
            0.52 * vnoise3(vec3(cos(theta) * 34.0, sin(theta) * 34.0, radLen * 14.0 + winId * 5.0)) +
            0.48 * (0.5 + 0.5 * sin(theta * 54.0 + winId * 4.1 + 1.4 * vnoise3(p * 22.0))),
            fiberRes);
        float fineNeedle = mix(0.5,
            0.55 * (0.5 + 0.5 * sin(theta * 145.0 + winId * 7.3 + 0.8 * sin(theta * 23.0))) +
            0.45 * vnoise3(vec3(cos(theta) * 90.0, sin(theta) * 90.0, radLen * 28.0)),
            fineRes);

        float bandSilky;
        vec3 albedo = malachiteBandColor(gBest, radialFiber, fineNeedle, suture, winId, bandSilky);

        // Crisp lapidary polish micro-normal (subtle differential polish hardness across bands + radial sprays)
        float bandGroove = cos(-gBest * 39.0) * 0.008;
        float microBump = (fineNeedle - 0.5) * 0.018 + suture * 0.032;
        vec3 nPol = normalize(n + fibreT * (bandGroove + (radialFiber - 0.5) * 0.024) + fibreB * microBump);

        // Anisotropic Kajiya-Kay silky fibrous chatoyancy (T·H ≈ 0 creates bright sweeping radial flash!)
        vec3 hKey  = normalize(keyDir + v);
        vec3 hFill = normalize(fillDir + v);
        float thKey = dot(fibreT, hKey);
        float sinTHKey = sqrt(max(0.0, 1.0 - thKey * thKey));
        float silkyBroad = pow(max(sinTHKey, 1e-4), 10.0) * ndl * sh;
        float silkySharp = pow(max(sinTHKey, 1e-4), 36.0) * ndl * sh * (0.65 + 0.70 * fineNeedle);

        float thFill = dot(fibreT, hFill);
        float sinTHFill = sqrt(max(0.0, 1.0 - thFill * thFill));
        float silkyFill = pow(max(sinTHFill, 1e-4), 9.0) * ndf;

        vec3 silkyTint = mix(vec3(0.08, 0.42, 0.21), vec3(0.32, 0.76, 0.44), bandSilky);

        if (uLightMode == 1) {
            float luma = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(sat(0.05 + luma * 1.72));
            silkyTint = vec3(0.32 + 0.36 * bandSilky);
        }

        vec3 hemi = (uLightMode == 1)
            ? mix(vec3(0.045), vec3(0.16), 0.5 + 0.5 * n.y)
            : mix(vec3(0.018, 0.040, 0.028), vec3(0.085, 0.145, 0.115), 0.5 + 0.5 * n.y);
        if (uLightMode == 3) hemi *= 0.52;

        vec3 diff = albedo * (keyCol * ndl * sh * 1.10 + fillCol * ndf * 0.50 + rimCol * ndr * 0.34 + hemi);
        vec3 chatoyancy = silkyTint * bandSilky * (
            keyCol * (silkyBroad * 0.65 + silkySharp * 0.70) +
            fillCol * silkyFill * 0.32
        );

        // High-gloss lapidary Fresnel clearcoat (malachite n ≈ 1.80 -> F0 ≈ 0.082)
        float cosI = sat(dot(nPol, v));
        float F = 0.082 + 0.918 * pow(max(1.0 - cosI, 1e-5), 5.0);
        float roughCoat = 0.032 + 0.032 * suture;
        vec3 refl = reflect(rd, nPol);
        vec3 env = studioSky(refl, p, roughCoat) * (0.48 + 0.52 * sh);

        float specKey  = ggxSpec(nPol, v, keyDir, roughCoat) * sh;
        float specFill = ggxSpec(nPol, v, fillDir, 0.13);
        float specRim  = ggxSpec(nPol, v, rimDir, 0.065);
        vec3 specDirect = keyCol * specKey * 1.10 + fillCol * specFill * 0.34 + rimCol * specRim * (uLightMode == 3 ? 1.55 : 0.52);

        vec3 col = ao * (diff + chatoyancy) * (1.0 - 0.36 * F) + F * (env * 1.05 + specDirect);
        return max(col, vec3(0.0));
    }

    // ------------------------------------------------------------------
    // Material 1.0: Natural Velvety Botryoidal Malachite Exterior Domes
    // ------------------------------------------------------------------
    if (abs(matId - 1.0) < 0.5) {
        // Compute recessed crevice valleys between adjacent botryoids
        float d1 = 10.0, d2 = 10.0;
        for (int i = 0; i < NUM_LOBES; i++) {
            float di = length(p - LOBES[i].xyz) - LOBES[i].w;
            if (di < d1) { d2 = d1; d1 = di; }
            else if (di < d2) { d2 = di; }
        }
        float valley = 1.0 - smoothstep(0.004, 0.075, d2 - d1);

        // Ultra-fine micro-drusy radiating velvet needle texture (silky-velvet, never waxy)
        float druse1 = vnoise3(p * 210.0);
        float druse2 = vnoise3(p * 390.0 + vec3(4.1, 8.7, 2.3));
        float sparkle = pow(sat(druse1 * 0.55 + druse2 * 0.45), 7.5);

        vec3 nVelv = normalize(n + vec3(
            vnoise3(p * 240.0 + vec3(1.0, 0.0, 0.0)) - 0.5,
            vnoise3(p * 240.0 + vec3(0.0, 1.0, 0.0)) - 0.5,
            vnoise3(p * 240.0 + vec3(0.0, 0.0, 1.0)) - 0.5
        ) * 0.048);

        // Classic malachite velvet optics: rich dark pine-emerald facing straight down needle tips,
        // blooming into luminous silky emerald-jade velvet sheen along curved dome grazing horizons!
        float grazing = pow(max(1.0 - ndv, 1e-4), 1.85);
        float velvetSheen = pow(max(1.0 - ndv, 1e-4), 2.7);
        float skinVar = fbm3(p * 6.2);

        vec3 coreVelvet  = mix(vec3(0.004, 0.036, 0.017), vec3(0.012, 0.088, 0.040), skinVar);
        vec3 sheenVelvet = mix(vec3(0.038, 0.285, 0.132), vec3(0.125, 0.465, 0.235), skinVar);
        vec3 albedo = mix(coreVelvet, sheenVelvet, 0.52 * grazing);

        // Deep valleys between domes darken dramatically with dark mineral crust
        albedo = mix(albedo, vec3(0.003, 0.018, 0.010), valley * 0.78);

        vec3 sheenCol = vec3(0.11, 0.52, 0.26);
        if (uLightMode == 1) {
            float l = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
            albedo = vec3(0.10 + l * 1.55);
            sheenCol = vec3(0.58);
        }

        float diffKey = orenNayar(nVelv, v, keyDir, 0.72) * sh;
        vec3 hemi = (uLightMode == 1)
            ? mix(vec3(0.045), vec3(0.15), 0.5 + 0.5 * n.y)
            : mix(vec3(0.014, 0.036, 0.024), vec3(0.075, 0.145, 0.105), 0.5 + 0.5 * n.y);
        if (uLightMode == 3) hemi *= 0.45;

        float ndlWrap = sat((dot(nVelv, keyDir) + 0.28) / 1.28);
        vec3 velvetRim = sheenCol * velvetSheen * (
            keyCol * ndlWrap * (0.42 + 0.58 * sh) * 0.92 +
            rimCol * (0.45 + 0.55 * ndr) * (uLightMode == 3 ? 2.10 : 0.85) +
            fillCol * ndf * 0.34
        );

        float specBroad   = ggxSpec(nVelv, v, keyDir, 0.42) * sh;
        float specSparkle = ggxSpec(nVelv, v, keyDir, 0.12) * sh * sparkle * 0.95;
        vec3 specTint = (uLightMode == 1) ? vec3(0.55) : vec3(0.18, 0.62, 0.34);

        vec3 col = ao * (
            albedo * (keyCol * diffKey * 1.22 + fillCol * ndf * 0.52 + rimCol * ndr * 0.34 + hemi) +
            velvetRim
        ) + specTint * keyCol * (specBroad * 0.18 + specSparkle * 0.35);
        return max(col, vec3(0.0));
    }

    // ------------------------------------------------------------------
    // Material 3.0: Brecciated Dark Limonite / Goethite Host Matrix Core
    // Crisp saw-cut ironstone clasts, fine quartz/hematite speckles & copper veinlets!
    // ------------------------------------------------------------------
    bool onMatrixCut = (cutawayWedge(p) > -0.022);
    float mVar = fbm3(p * 11.5 + vec3(2.3, 5.1, 1.7));
    float mClast = fbm3(p * 26.0 + vec3(7.1, 2.4, 9.5));
    float mFine = vnoise3(p * 92.0);
    float mMicro = vnoise3(p * 190.0);
    // Crisp mineral feeder fractures & secondary malachite/chrysocolla veinlets rising into shell!
    float veinField = abs(fbm3(p * 13.0 + vec3(4.1, 1.8, 6.2)) - 0.5);
    float mCrack = 1.0 - smoothstep(0.008, 0.048, veinField);
    float cuVein = (1.0 - smoothstep(0.006, 0.032, abs(fbm3(p * 15.0 + vec3(9.2, 3.4, 2.1)) - 0.48)))
                 * smoothstep(0.08, 0.28, p.y);
    float chrysPatch = smoothstep(0.14, 0.30, p.y) * smoothstep(0.48, 0.78, fbm3(p * 14.0 + vec3(9.2, 1.4, 3.8)));
    float hemGlint = pow(sat(mMicro * 0.6 + mFine * 0.4), 7.0);

    vec3 nRock = normalize(n + vec3(
        vnoise3(p * 78.0 + vec3(3.0, 0.0, 0.0)) - 0.5,
        vnoise3(p * 78.0 + vec3(0.0, 3.0, 0.0)) - 0.5,
        vnoise3(p * 78.0 + vec3(0.0, 0.0, 3.0)) - 0.5
    ) * (onMatrixCut ? 0.11 : 0.30));

    // Angular dark-ochre / chocolate-goethite breccia clasts
    vec3 clastDark = vec3(0.036, 0.026, 0.020);
    vec3 clastRust = vec3(0.145, 0.082, 0.044);
    vec3 clastOchre = vec3(0.195, 0.125, 0.064);
    vec3 rockCol = mix(clastDark, clastRust, smoothstep(0.28, 0.68, mVar));
    rockCol = mix(rockCol, clastOchre, smoothstep(0.55, 0.85, mClast) * 0.55);
    rockCol *= (0.76 + 0.38 * mFine) * (0.90 + 0.20 * mMicro) * (1.0 - 0.52 * mCrack);
    // Crisp turquoise chrysocolla & bright emerald malachite feeder veinlets!
    rockCol = mix(rockCol, vec3(0.030, 0.210, 0.195), 0.58 * chrysPatch);
    rockCol = mix(rockCol, vec3(0.025, 0.240, 0.105), 0.72 * cuVein);

    if (uLightMode == 1) {
        float l = dot(rockCol, vec3(0.2126, 0.7152, 0.0722));
        rockCol = vec3(0.09 + l * 1.40);
    }

    float diffR = orenNayar(nRock, v, keyDir, onMatrixCut ? 0.58 : 0.88) * sh;
    vec3 hemiR = (uLightMode == 1) ? vec3(0.065) : vec3(0.048, 0.046, 0.044);
    float specR = ggxSpec(nRock, v, keyDir, onMatrixCut ? 0.26 : 0.62) * sh * (onMatrixCut ? 0.24 : 0.10);
    float specHem = ggxSpec(nRock, v, keyDir, 0.10) * sh * hemGlint * 0.55;
    vec3 colR = ao * rockCol * (keyCol * diffR + fillCol * ndf * 0.46 + rimCol * ndr * 0.30 + hemiR)
              + keyCol * (specR + specHem);
    return max(colR, vec3(0.0));
}

// Studio bench surface (y = 0)
vec3 shadeBench(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float grain = hash12(floor(p.xz * 260.0)) - 0.5;
    float slate = fbm3(vec3(p.xz * 2.2, 1.7));
    vec3 baseCol = (uLightMode == 1)
        ? vec3(0.21 + 0.03 * slate) * (1.0 + 0.015 * grain)
        : mix(vec3(0.130, 0.138, 0.144), vec3(0.180, 0.188, 0.192), slate) * (1.0 + 0.015 * grain);

    float contact = smoothstep(0.58, 1.15, length(p.xz - vec2(-0.05, -0.05)));
    float raySh = softShadow(p + vec3(0.0, 0.010, 0.0), keyDir, 3.2);
    float sh = min(0.20 + 0.80 * contact, 0.24 + 0.76 * raySh);

    float r2 = dot(p.xz - vec2(-0.06, 0.06), p.xz - vec2(-0.06, 0.06));
    float pool = 0.45 + 0.62 * exp(-0.19 * r2);

    vec3 n = vec3(0.0, 1.0, 0.0);
    float spec = ggxSpec(n, -rd, keyDir, 0.54) * sh * 0.11;
    vec3 env = studioSky(reflect(rd, n), p, 0.62) * 0.036 * sh;

    vec3 col = baseCol * (0.28 + 0.72 * sh) * pool * (uLightMode == 3 ? 0.58 : 1.0) + keyCol * spec + env;
    float fog = smoothstep(5.0, 15.0, length(p.xz));
    vec3 bg = (uLightMode == 1) ? vec3(0.10) : vec3(0.064, 0.074, 0.078);
    return mix(col, bg, fog);
}

// Krzysztof Narkowicz ACES filmic curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return sat((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)));
}

vec3 render(vec2 offset) {
    vec3 eye, at;
    float focal;
    float camSway = 0.18 * sin(loopAngle(1.15));
    if (uCamMode == 1) {
        // ~2.5x macro right across the beveled wedge rim: intact velvet domes on left,
        // concentric bull's-eye bands, cusp sutures & silky radial fibres on right!
        eye   = vec3(0.56 + 0.08 * camSway, 1.06, 1.44);
        at    = vec3(-0.08, 0.56, 0.16);
        focal = 3.25;
    } else {
        // Hero 3/4 view showcasing BOTH lush bulbous 3D botryoids (left/top) AND wedge cutaway (front-right)
        eye   = vec3(0.86 + 0.34 * camSway, 1.54, 2.38 - 0.12 * camSway);
        at    = vec3(-0.04, 0.44, -0.02);
        focal = 2.42;
    }

    vec3 fwd = normalize(at - eye);
    vec3 right = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);

    float scale = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / scale;
    vec3 rd = normalize(focal * fwd + uv.x * right + uv.y * up);

    float groundT = (rd.y < -0.001) ? min(FAR, -eye.y / rd.y) : FAR;
    vec2 hit = trace(eye, rd, groundT);

    if (hit.y < 0.0) {
        if (groundT >= FAR) {
            return (uLightMode == 1) ? vec3(0.10) : vec3(0.064, 0.074, 0.078);
        }
        return shadeBench(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    return shadeSpecimen(p, n, rd, hit.x, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 1.02 : ((uLightMode == 2 || uLightMode == 3) ? 1.08 : 1.00);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
