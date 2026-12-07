#version 300 es
// Rotten candle ice columns: 3D spring-thaw fractured lake-ice raft disintegrating
// along vertical inter-granular melt boundaries into tightly packed Voronoi
// polygonal ice prisms ("candles"), with wet glossy vertical melt-fluted faces,
// internal vertical air/melt channels, detached tilting & bobbing outer candles,
// and dark rippling spring meltwater.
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
const float FAR = 38.0;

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
        p = m * p * 2.05 + vec2(13.1, 27.7);
        a *= 0.5;
    }
    return s;
}

// Exact 2D regular hexagon SDF (Inigo Quilez formulation) for detached floating candles
float sdHex2D(vec2 p, float r) {
    const vec3 k = vec3(-0.866025404, 0.5, 0.577350269);
    p = abs(p);
    p -= 2.0 * min(dot(k.xy, p), 0.0) * k.xy;
    p -= vec2(clamp(p.x, -k.z * r, k.z * r), r);
    return length(p) * sign(p.y);
}

// Exact 2D Voronoi distance to cell border (Inigo Quilez "Voronoi edges" construction)
// Returns vec3(exactEdgeDist, cellIdHash1, cellIdHash2)
vec3 voronoiExactEdge(vec2 x, out vec2 cellCenterWorld) {
    vec2 n = floor(x);
    vec2 f = x - n;

    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = 0.14 + 0.72 * hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md) {
                md = d;
                mr = r;
                mg = g;
            }
        }
    }

    float edgeD = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = mg + vec2(float(i), float(j));
            vec2 o = 0.14 + 0.72 * hash22(n + g);
            vec2 r = g + o - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                edgeD = min(edgeD, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
            }
        }
    }

    vec2 winCell = n + mg;
    cellCenterWorld = winCell + 0.14 + 0.72 * hash22(winCell);
    return vec3(edgeD, hash21(winCell + vec2(3.7, 9.1)), hash21(winCell + vec2(17.3, 5.2)));
}

// -----------------------------------------------------------------------------
// Spring Meltwater Surface Height & Fractured Candle-Ice Raft SDF
// -----------------------------------------------------------------------------
// Organic spring meltwater ripples: soft radial rings around the candle raft + natural wind wavelets
float waterRippleH(vec2 xz) {
    float phase = fract(uTime / 3.0);
    float tAng = TAU * phase;
    float rRaft = length(xz - vec2(0.0, 0.25));
    float nearFade = exp(-max(rRaft - 0.65, 0.0) * 0.55);
    float wRing = 0.0036 * sin(rRaft * 16.0 - tAng * 2.0) * nearFade;
    // Organic wind wavelets using rotated multi-directional swells (no uniform parallel stripes!)
    vec2 p1 = rot2(0.45) * xz;
    vec2 p2 = rot2(-0.82) * xz;
    float wNat = 0.0020 * (fbm2(p1 * 3.8 + vec2(0.28 * sin(tAng), 0.22 * cos(tAng))) - 0.5)
               + 0.0014 * (fbm2(p2 * 7.2 - vec2(0.18 * cos(tAng), 0.24 * sin(tAng))) - 0.5);
    return wRing + wNat;
}

// Organic eroded spring ice-raft silhouette mask (negative inside raft, positive in open water)
float raftFootprint(vec2 xz) {
    vec2 q = xz - vec2(0.0, 0.34);
    float ang = safeAtan(q.y, q.x);
    float baseR = 0.92 + 0.16 * sin(ang * 2.0 + 0.6) + 0.10 * cos(ang * 3.0 - 1.1) + 0.07 * sin(ang * 5.0 + 0.4);
    // Carve an inviting fractured embayment right at the front-center so tall vertical candle cliffs are exposed!
    float cove = 0.34 * exp(-sq((ang + 1.52) / 0.44));
    return length(q) - (baseR - cove);
}

// Evaluates the Voronoi-packed vertical rotten candle-ice raft
float candleRaftSDF(vec3 p, out float candleSeed, out float seamProx) {
    candleSeed = 0.5;
    seamProx = 0.0;

    // Conservative exterior bounding prune around the raft (smoothly continuous with missing-cell distance!)
    if (p.y > 0.66 || p.y < -0.25) {
        return max(p.y - 0.58, -0.25 - p.y) + 0.04;
    }
    float fp = raftFootprint(p.xz);
    if (fp > 0.22) return fp;

    const float CELL_SCALE = 8.4; // Slender, authentic vertical polygonal ice "candles" packed in a dense bundle!
    vec2 pScaled = p.xz * CELL_SCALE;
    vec2 cellCenter;
    vec3 vor = voronoiExactEdge(pScaled, cellCenter);
    float edgeDist = vor.x / CELL_SCALE; // exact world-space distance inside this polygonal candle from its boundary
    float h1 = vor.y;
    float h2 = vor.z;
    candleSeed = h1;

    // Evaluate raft membership at the candle's OWN center so every candle is a clean intact vertical polygon
    vec2 cWorld = cellCenter / CELL_SCALE;
    float cFoot = raftFootprint(cWorld);

    // Some peripheral candles have completely melted away / calved off into the meltwater!
    float edgeFade = smoothstep(-0.22, 0.04, cFoot);
    bool missing = (cFoot > 0.02) || (edgeFade > 0.42 && h2 < 0.34 + 0.26 * sat(uOpen));

    if (missing) {
        // Safe conservative distance to the nearest occupied Voronoi neighbor (strictly <= gapHalfW so zero overshoot,
        // and strictly >= fp when outside raft so zero phantom softShadow ring!)
        return max(fp, edgeDist + 0.0045);
    }

    // Per-candle stepped height: tall slender vertical candles (0.28..0.56) with broken stepped tops
    float phase = fract(uTime / 3.0);
    float looseEdge = smoothstep(-0.34, 0.02, cFoot);
    float edgeBob = 0.008 * sin(TAU * phase + h1 * TAU) * looseEdge;
    float colH = mix(0.50, 0.26, looseEdge) + (h1 - 0.5) * 0.22 + edgeBob;

    // Inter-column vertical solar melt seam width (clean Lipschitz-exact polygonal prism walls -> ZERO silhouette fuzz!)
    float smoothEdge = smoothstep(-0.34, 0.02, fp);
    float gapHalfW = mix(0.0088, 0.0158, smoothEdge) + 0.0075 * sat(uOpen);
    float meltWaist = 0.0024 * exp(-sq((p.y - 0.04) / 0.08));

    // Distance to vertical polygonal prism wall (smooth, clean, zero high-freq SDF jitter!)
    float dSide = (gapHalfW + meltWaist) - edgeDist;

    // Slight slanted wet solar-melted crystal top on each individual candle
    vec2 topTilt = (vec2(h1, h2) - 0.5) * 0.26;
    float topH = colH + dot(p.xz - cWorld, topTilt);
    float dTop = p.y - topH;

    // Crisp wet polygonal crystal bevel
    float bevel = 0.0042;
    vec2 d2 = vec2(dSide + bevel, dTop + bevel);
    float dCandle = length(max(d2, 0.0)) + min(max(d2.x, d2.y), 0.0) - bevel;

    // Exact Voronoi neighbor-cell clamp: prevents stepping across a shorter cell's air into a taller neighbor column!
    dCandle = min(dCandle, edgeDist + 0.0055);

    seamProx = 1.0 - smoothstep(0.0, 0.020, edgeDist - gapHalfW);
    return dCandle * 0.78;
}

// Single detached/tilting/floating polygonal ice candle rod
float detachedCandleSDF(vec3 p, vec3 pos, vec3 rotAng, float rad, float halfLen, float seed, out float cSeed) {
    vec3 q = p - pos;
    // STRICTLY SAFE bounding sphere prune: only returns when dB > 0.06 (NEVER hits bounding sphere!)
    float rB = halfLen + rad + 0.04;
    float dB = length(q) - rB;
    cSeed = seed;
    if (dB > 0.06) return dB;

    q.xz = rot2(rotAng.y) * q.xz;
    q.yz = rot2(rotAng.x) * q.yz;
    q.xy = rot2(rotAng.z) * q.xy;

    // Slender irregular polygonal prism (matching Voronoi raft candles, crisp clean edges!)
    float dHex = sdHex2D(q.xz * vec2(1.0, 0.86 + 0.26 * hash11(seed * 7.1)), rad);
    float dY   = abs(q.y) - halfLen;

    float bevel = 0.0042;
    vec2 w = vec2(dHex + bevel, dY + bevel);
    return (length(max(w, 0.0)) + min(max(w.x, w.y), 0.0) - bevel) * 0.86;
}

// 6 loosened, leaning & gently bobbing outer slender ice candles in the foreground meltwater embayment!
float detachedCandlesSDF(vec3 p, out float cSeed) {
    float dMin = 10.0;
    cSeed = 0.5;
    float phase = fract(uTime / 3.0);
    float tAng = TAU * phase;
    float openSpread = 0.08 * sat(uOpen);

    float s, d;
    // 1. Hero leaning slender candle tilting dynamically right out of the front-left embayment!
    float bob1 = 0.012 * sin(tAng + 0.5);
    float rock1 = 0.055 * cos(tAng + 0.5);
    d = detachedCandleSDF(p, vec3(-0.20 - openSpread, 0.16 + bob1, -0.32 - openSpread),
                          vec3(0.40 + rock1, 0.35, 0.24), 0.036, 0.23, 2.1, s);
    if (d < dMin) { dMin = d; cSeed = s; }

    // 2. Floating horizontal half-submerged candle gently rocking in the foreground meltwater!
    float bob2 = 0.010 * sin(tAng + 2.1);
    float rock2 = 0.065 * sin(tAng + 1.4);
    d = detachedCandleSDF(p, vec3(0.12 + openSpread, 0.014 + bob2, -0.58 - openSpread * 0.8),
                          vec3(1.48 + rock2 * 0.4, 0.58, 0.06 + rock2), 0.034, 0.21, 3.7, s);
    if (d < dMin) { dMin = d; cSeed = s; }

    // 3. Steeply tilting front-right slender candle slipping off the fractured cliff edge!
    float bob3 = 0.011 * sin(tAng + 3.8);
    float rock3 = 0.050 * cos(tAng + 3.8);
    d = detachedCandleSDF(p, vec3(0.28 + openSpread, 0.17 + bob3, -0.28 - openSpread * 0.5),
                          vec3(0.32 + rock3, -0.45, -0.36), 0.038, 0.24, 5.3, s);
    if (d < dMin) { dMin = d; cSeed = s; }

    // 4. Drifting floating candle in front-left meltwater
    float bob4 = 0.009 * sin(tAng + 5.0);
    d = detachedCandleSDF(p, vec3(-0.54 - openSpread, 0.012 + bob4, -0.50),
                          vec3(1.50, -0.38, 0.08 + 0.05 * sin(tAng)), 0.032, 0.19, 6.9, s);
    if (d < dMin) { dMin = d; cSeed = s; }

    // 5. Tilted right-flank candle resting half-submerged
    float bob5 = 0.010 * sin(tAng + 1.2);
    d = detachedCandleSDF(p, vec3(0.62 + openSpread, 0.045 + bob5, -0.42),
                          vec3(1.22, 0.85, -0.24 + 0.05 * cos(tAng)), 0.034, 0.20, 8.4, s);
    if (d < dMin) { dMin = d; cSeed = s; }

    // 6. Smaller broken leaning candle right in front of the embayment
    float bob6 = 0.011 * sin(tAng + 4.4);
    d = detachedCandleSDF(p, vec3(-0.02, 0.11 + bob6, -0.35 - openSpread * 0.6),
                          vec3(0.22 + 0.04 * sin(tAng), 0.18, -0.16), 0.030, 0.16, 9.8, s);
    if (d < dMin) { dMin = d; cSeed = s; }

    return dMin;
}

// Unified scene SDF (matId: 0=spring meltwater, 1=rotten ice candles)
vec2 mapScene(vec3 p, out float cSeed, out float seamProx) {
    float dWater = (p.y - waterRippleH(p.xz)) * 0.80;
    float dMin = dWater;
    float matId = 0.0;
    cSeed = 0.0;
    seamProx = 0.0;

    float rSeed, rSeam;
    float dRaft = candleRaftSDF(p, rSeed, rSeam);
    if (dRaft < dMin) {
        dMin = dRaft;
        matId = 1.0;
        cSeed = rSeed;
        seamProx = rSeam;
    }

    float dSeed;
    float dDet = detachedCandlesSDF(p, dSeed);
    if (dDet < dMin) {
        dMin = dDet;
        matId = 1.0;
        cSeed = dSeed;
        seamProx = 0.25;
    }
    return vec2(dMin, matId);
}

float mapDist(vec3 p) {
    float a, b;
    return mapScene(p, a, b).x;
}

float mapCandlesOnly(vec3 p) {
    float a, b, c;
    return min(candleRaftSDF(p, a, b), detachedCandlesSDF(p, c));
}

// Unit-sign tetrahedral normal (prompt.md H.2)
vec3 calcNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * eps) +
        k.yyx * mapDist(p + k.yyx * eps) +
        k.yxy * mapDist(p + k.yxy * eps) +
        k.xxx * mapDist(p + k.xxx * eps)
    );
}

// -----------------------------------------------------------------------------
// Crisp Spring-Thaw Lake Lighting & Horizon Sky
// -----------------------------------------------------------------------------
void getLights(out vec3 keyDir, out vec3 keyCol, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (uLightMode == 1) {
        keyDir  = safeNorm(vec3( 0.60, 0.42,  0.68));
        keyCol  = vec3(2.25);
        fillCol = vec3(0.42);
        rimDir  = safeNorm(vec3(-0.62, 0.34, -0.71));
        rimCol  = vec3(0.86);
    } else if (uLightMode == 2) {
        // Grazing: low raking spring sun catching every wet vertical candle facet & meltwater ripple!
        keyDir  = safeNorm(vec3( 0.91, 0.14,  0.39));
        keyCol  = vec3(3.05, 2.50, 1.98);
        fillCol = vec3(0.22, 0.38, 0.56);
        rimDir  = safeNorm(vec3(-0.78, 0.22, -0.58));
        rimCol  = vec3(0.62, 0.90, 1.22);
    } else if (uLightMode == 3) {
        // Backlit: strong low spring sun behind candle raft turning vertical prisms into glowing glacial glass!
        keyDir  = safeNorm(vec3(-0.14, 0.24,  0.96));
        keyCol  = vec3(3.25, 2.80, 2.30);
        fillCol = vec3(0.24, 0.44, 0.64);
        rimDir  = safeNorm(vec3( 0.64, 0.32,  0.70));
        rimCol  = vec3(0.84, 1.12, 1.40);
    } else {
        // Hero: crisp bright spring-thaw sun raking from back-right so wet prisms transmit icy turquoise light!
        keyDir  = safeNorm(vec3( 0.56, 0.28,  0.78));
        keyCol  = vec3(2.85, 2.52, 2.15);
        fillCol = vec3(0.24, 0.42, 0.62);
        rimDir  = safeNorm(vec3(-0.70, 0.32, -0.64));
        rimCol  = vec3(0.60, 0.88, 1.18);
    }
}

vec3 springLakeSky(vec3 rd, vec3 keyDir, vec3 keyCol) {
    float elev = sat(rd.y);
    // Crisp spring sky gradient (no hard grey band at horizon!)
    vec3 zenCol = (uLightMode == 1) ? vec3(0.14) : vec3(0.065, 0.195, 0.38);
    vec3 midCol = (uLightMode == 1) ? vec3(0.32) : vec3(0.20, 0.37, 0.58);
    vec3 horCol = (uLightMode == 1) ? vec3(0.54) : vec3(0.52, 0.64, 0.74);

    vec3 sky = mix(horCol, midCol, smoothstep(0.0, 0.24, elev));
    sky = mix(sky, zenCol, smoothstep(0.20, 0.82, elev));

    float sunDot = sat(dot(rd, keyDir));
    sky += keyCol * (0.20 * safePow(sunDot, 10.0) + 1.05 * safePow(sunDot, 150.0));

    // Soft spring cirrus wisps
    if (rd.y > 0.02) {
        vec2 cUV = rd.xz / (rd.y + 0.18);
        float c = fbm2(cUV * 0.55 + vec2(1.4, -0.8));
        float cloud = smoothstep(0.48, 0.82, c) * smoothstep(0.02, 0.18, rd.y) * (1.0 - smoothstep(0.45, 0.85, rd.y));
        vec3 cCol = (uLightMode == 1) ? vec3(0.62) : vec3(0.76, 0.82, 0.88);
        sky = mix(sky, cCol, cloud * 0.34);
    }
    return max(vec3(0.0), sky);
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

float softShadow(vec3 ro, vec3 rd, float tMax) {
    float res = 1.0;
    float t = 0.020;
    for (int i = 0; i < 28; i++) {
        float h = mapCandlesOnly(ro + rd * t);
        if (h < 0.0008) return 0.16;
        res = min(res, 10.0 * h / t);
        t += max(h * 0.72, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.16, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float hr = 0.016 * float(i) * float(i);
        float d = mapDist(p + n * hr);
        occ += max(0.0, hr - d) * sca;
        sca *= 0.60;
    }
    return clamp(1.0 - 2.9 * occ, 0.18, 1.0);
}

// Fast 24-step raymarched reflection of the vertical ice candles in the dark rippling spring meltwater!
float traceCandleReflection(vec3 ro, vec3 rd, out vec3 reflHitCol, vec3 keyDir, vec3 keyCol) {
    reflHitCol = vec3(0.0);
    float t = 0.025;
    for (int i = 0; i < 24; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 0.62 || t > 2.4) break;
        float d = mapCandlesOnly(p);
        if (d < 0.006) {
            float hGrad = sat(p.y / 0.48);
            vec3 iceRefl = (uLightMode == 1)
                ? mix(vec3(0.24), vec3(0.62), hGrad)
                : mix(vec3(0.14, 0.36, 0.48), vec3(0.52, 0.78, 0.88), hGrad);
            float lit = 0.55 + 0.45 * sat(dot(safeNorm(vec3(p.x, 0.4, p.z)), keyDir));
            reflHitCol = iceRefl * lit * (0.65 + 0.35 * keyCol.g * 0.4);
            return 1.0 - smoothstep(1.2, 2.4, t);
        }
        t += max(d * 0.80, 0.016);
    }
    return 0.0;
}

// -----------------------------------------------------------------------------
// Material Shaders: Dark Spring Meltwater & Translucent Wet Rotten Ice Candles
// -----------------------------------------------------------------------------
vec3 shadeMeltwater(vec3 p, vec3 N, vec3 rd, float distT, vec3 keyDir, vec3 keyCol, vec3 fillCol, float sh, float ao) {
    vec3 V = -rd;
    // Analytic ripple normal perturbation for crisp spring meltwater reflections
    float eps = 0.008;
    float h0 = waterRippleH(p.xz);
    float hx = waterRippleH(p.xz + vec2(eps, 0.0));
    float hz = waterRippleH(p.xz + vec2(0.0, eps));
    vec3 nW = safeNorm(vec3(-(hx - h0) / eps, 1.0, -(hz - h0) / eps));

    float cosI = sat(dot(nW, V));
    float F = 0.022 + 0.978 * safePow(1.0 - cosI, 4.8);

    vec3 reflDir = reflect(rd, nW);
    vec3 envRefl = springLakeSky(reflDir, keyDir, keyCol);

    // Real rippling mirror reflection of the vertical rotten candle-ice raft in the spring meltwater!
    float fp = raftFootprint(p.xz);
    float nearRaft = 1.0 - smoothstep(-0.08, 0.85, fp);
    if (fp < 1.35 && reflDir.y > -0.02) {
        vec3 candleRefl;
        float hitRefl = traceCandleReflection(p + vec3(0.0, 0.014, 0.0), reflDir, candleRefl, keyDir, keyCol);
        envRefl = mix(envRefl, candleRefl, hitRefl * 0.84);
    }

    // Deep dark cold spring lake water visible through the surface (+ submerged rotten ice glow under raft!)
    float subIce = 1.0 - smoothstep(-0.10, 0.25, fp);
    vec3 deepWater = (uLightMode == 1) ? vec3(0.038) : vec3(0.012, 0.036, 0.056);
    vec3 subGlow   = (uLightMode == 1) ? vec3(0.14)  : vec3(0.052, 0.165, 0.225);
    vec3 waterBody = mix(deepWater, subGlow, subIce * 0.65) * (0.45 + 0.55 * sh) * ao;

    // Fine melting brash-ice slush crystals drifting right beside the disintegrating candle raft
    float brash = smoothstep(0.64, 0.84, fbm2(p.xz * 9.5 + vec2(1.4, -2.3))) * nearRaft * (1.0 - smoothstep(0.35, 0.85, fp));
    vec3 slushCol = (uLightMode == 1) ? vec3(0.48) : vec3(0.42, 0.56, 0.66);
    waterBody = mix(waterBody, slushCol, brash * 0.34);

    float spec = ggxSpec(nW, V, keyDir, 0.032);
    vec3 col = mix(waterBody, envRefl, clamp(F * 0.92, 0.03, 0.90));
    col += keyCol * spec * 1.25 * sh;

    float fog = 1.0 - exp(-sq(max(distT - 2.2, 0.0) * 0.068));
    vec3 fogCol = springLakeSky(safeNorm(vec3(rd.x, max(rd.y, 0.012), rd.z)), keyDir, keyCol);
    return mix(max(vec3(0.0), col), fogCol, clamp(fog, 0.0, 0.94));
}

vec3 shadeCandleIce(vec3 p, vec3 N, vec3 rd, float cSeed, float seamProx, vec3 keyDir, vec3 keyCol, vec3 fillCol, vec3 rimDir, vec3 rimCol, float sh, float ao) {
    vec3 V = -rd;

    // High-contrast rotten candle-ice internal vertical honeycomb melt-pipes & slender air-needle streaks!
    float pipeLarge = vnoise3(vec3(p.xz * 48.0 + cSeed * 9.0, p.y * 4.5));
    float pipeFine  = vnoise3(vec3(p.xz * 108.0 - cSeed * 5.0, p.y * 8.5));
    // Crisp bright vertical trapped air needles along the columnar c-axis
    float airNeedles = smoothstep(0.64, 0.88, pipeLarge * 0.55 + pipeFine * 0.45);
    // Faint horizontal internal cleavage micro-cracks catching light inside individual candles
    float horizCrack = smoothstep(0.82, 0.96, vnoise3(vec3(p.xz * 14.0 + cSeed * 4.0, p.y * 42.0)));
    float honeycomb = sat(0.48 * pipeLarge + 0.52 * airNeedles);

    // Crisp wet vertical melt-runoff fluting & granular sun-rotted top micro-normal (artifact-free shading normal!)
    float isTopFace = smoothstep(0.52, 0.88, N.y);
    float eps = 0.0025;
    float v0 = vnoise3(vec3(p.xz * 44.0, p.y * 9.0)) + 0.4 * vnoise3(vec3(p.xz * 95.0, p.y * 28.0));
    float vx = vnoise3(vec3((p.xz + vec2(eps, 0.0)) * 44.0, p.y * 9.0)) + 0.4 * vnoise3(vec3((p.xz + vec2(eps, 0.0)) * 95.0, p.y * 28.0));
    float vy = vnoise3(vec3(p.xz * 44.0, (p.y + eps) * 9.0)) + 0.4 * vnoise3(vec3(p.xz * 95.0, (p.y + eps) * 28.0));
    float vz = vnoise3(vec3((p.xz + vec2(0.0, eps)) * 44.0, p.y * 9.0)) + 0.4 * vnoise3(vec3((p.xz + vec2(0.0, eps)) * 95.0, p.y * 28.0));
    vec3 gradMelt = vec3(vx - v0, (vy - v0) * 0.35, vz - v0);
    vec3 nWet = safeNorm(N + gradMelt * mix(0.24, 0.42, isTopFace));

    // Capillary meltwater waterline darkening climbing ~5 cm up the base of every vertical candle!
    float wetBase = 1.0 - smoothstep(0.0, 0.085, p.y);

    // Authentic rotten spring candle-ice palette:
    // Smoky dark-translucent wet teal-slate glass body, crisp white-cyan internal air pipes & micro-cracks,
    // and granular porous sun-rotted frosted top caps!
    vec3 wetGlass  = (uLightMode == 1) ? vec3(0.20) : vec3(0.10, 0.26, 0.36);
    vec3 milkyPipe = (uLightMode == 1) ? vec3(0.76) : vec3(0.68, 0.86, 0.95);
    vec3 rottedTop = (uLightMode == 1) ? vec3(0.80) : vec3(0.78, 0.88, 0.95);

    vec3 bodyCol = mix(wetGlass, milkyPipe, smoothstep(0.22, 0.86, honeycomb) * 0.68 + airNeedles * 0.24);
    bodyCol += ((uLightMode == 1) ? vec3(0.30) : vec3(0.26, 0.38, 0.44)) * horizCrack * (1.0 - isTopFace) * 0.55;
    float topPore = vnoise2(p.xz * 68.0);
    bodyCol = mix(bodyCol, rottedTop * (0.86 + 0.22 * topPore), isTopFace * (0.52 + 0.34 * pipeLarge));
    // Distinct per-candle crystal c-axis optical tone variation
    bodyCol *= (0.82 + 0.34 * hash11(cSeed * 13.7));
    // Deepen wet waterline meniscus & narrow dark water-filled inter-column seams
    bodyCol *= mix(1.0, 0.48, wetBase * 0.80);
    bodyCol *= mix(1.0, 0.62, seamProx * (1.0 - isTopFace) * 0.68);

    // Exact glossy wet-ice Fresnel (IOR = 1.31)
    float cosI = sat(dot(nWet, V));
    float F = 0.025 + 0.975 * safePow(1.0 - cosI, 4.2);

    vec3 reflDir = reflect(rd, nWet);
    vec3 envRefl = springLakeSky(reflDir, keyDir, keyCol);

    // Translucent stained-glass glacial cyan subsurface transmission through wet vertical prisms!
    vec3 backH = safeNorm(-keyDir + nWet * 0.34);
    float sssForward = safePow(sat(dot(V, backH)), 2.8);
    float sssBroad   = sat(dot(-V, keyDir) * 0.5 + 0.5) * 0.38;
    float edgeThin   = 0.42 + 0.58 * (1.0 - abs(dot(N, V)));
    float backBoost  = (uLightMode == 3) ? 2.20 : ((uLightMode == 2) ? 1.35 : 1.0);

    vec3 sssTint = (uLightMode == 1)
        ? vec3(0.60)
        : mix(vec3(0.10, 0.56, 0.78), vec3(0.72, 0.95, 1.00), airNeedles * 0.65);

    // Shimmering upward water-caustic reflections dancing along the lower wet vertical candle faces!
    float phase = fract(uTime / 3.0);
    float caustic = smoothstep(0.44, 0.86, vnoise2(p.xz * 14.0 + vec2(sin(TAU * phase), cos(TAU * phase)) * 0.55));
    float causticMask = (1.0 - smoothstep(0.0, 0.22, p.y)) * (1.0 - isTopFace);

    float ndl = sat(dot(nWet, keyDir));
    float ndr = sat(dot(nWet, rimDir));
    // Mirror-slick liquid water film clearcoat on vertical side faces vs rougher sun-rotted granular tops!
    float rough = mix(0.052, 0.28, isTopFace * 0.78 + airNeedles * 0.14);
    float specKey = ggxSpec(nWet, V, keyDir, rough);
    float specRim = ggxSpec(nWet, V, rimDir, 0.11);

    vec3 col = vec3(0.0);
    col += bodyCol * keyCol * (0.48 * ndl + 0.14) * (0.32 + 0.68 * sh) * (0.40 + 0.60 * ao) * 0.62;
    col += bodyCol * fillCol * (0.38 + 0.62 * nWet.y) * (0.34 + 0.66 * ao) * 0.94;
    col += bodyCol * rimCol * ndr * 0.34 * ao;
    col += sssTint * keyCol * (sssForward * 0.78 + sssBroad * 0.24) * edgeThin * (0.38 + 0.62 * ao) * backBoost * 0.74;
    col += envRefl * F * mix(0.95, 0.45, isTopFace) * (0.44 + 0.56 * ao);
    col += keyCol * specKey * 1.30 * (0.38 + 0.62 * sh);
    col += rimCol * specRim * 0.52;
    col += ((uLightMode == 1) ? vec3(0.24) : vec3(0.22, 0.46, 0.54)) * caustic * causticMask * 0.42;

    return max(vec3(0.0), col);
}

// -----------------------------------------------------------------------------
// Raymarching with Analytical Distant Lake Water Extension
// -----------------------------------------------------------------------------
float traceScene(vec3 ro, vec3 rd, out float hitMat, out float cSeed, out float seamProx) {
    float t = 0.015;
    float tPrev = 0.015;
    hitMat = -1.0;
    cSeed = 0.0;
    seamProx = 0.0;

    for (int i = 0; i < 180; i++) {
        vec3 p = ro + rd * t;
        float cs, sp;
        vec2 res = mapScene(p, cs, sp);
        float d = res.x;
        float eps = 0.00055 + 0.00030 * t;

        if (d < eps) {
            if (d < 0.0) {
                float lo = tPrev;
                float hi = t;
                for (int b = 0; b < 5; b++) {
                    float mid = 0.5 * (lo + hi);
                    if (mapDist(ro + rd * mid) < 0.0) hi = mid;
                    else lo = mid;
                }
                t = hi;
            }
            vec2 fRes = mapScene(ro + rd * t, cSeed, seamProx);
            hitMat = fRes.y;
            return t;
        }

        tPrev = t;
        float stepLen = clamp(d * 0.52, 0.00024, 0.20);
        t += stepLen;
        if (t > 5.5) break;
        if (rd.y > 0.015 && p.y > 0.72) break;
    }

    // Analytical distant spring lake surface all the way to the boreal horizon
    if (rd.y < -0.0004) {
        float tW = -ro.y / rd.y;
        if (tW > 0.01 && tW < FAR) {
            hitMat = 0.0;
            cSeed = 0.0;
            seamProx = 0.0;
            return tW;
        }
    }
    return -1.0;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping, Camera & Main
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    vec3 y = x / (1.0 + 0.04 * x);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp(((y * (a * y + b)) / max(y * (c * y + d) + e, vec3(1e-5))) * 0.96, 0.0, 0.992);
}

void getCamera(out vec3 ro, out vec3 ta, out float focal) {
    float phase = fract(uTime / 3.0);
    float sway = 0.036 * sin(TAU * phase);
    if (uCamMode == 1) {
        // ~2.5x Macro close-up right at the fractured candle-ice embayment:
        // frames slender vertical Voronoi ice prisms, dark wet inter-column seams & leaning detached candles!
        ro = vec3(-0.04 + sway * 0.30, 0.48, -0.96);
        ta = vec3(0.02, 0.20, -0.06);
        focal = 2.65;
    } else {
        // Hero low-oblique spring lake view across rippling meltwater into the vertical rotten candle raft
        ro = vec3(0.14 + sway, 0.72, -1.72);
        ta = vec3(0.00, 0.20, 0.08);
        focal = 2.15;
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

    vec3 skyCol = springLakeSky(rd, keyDir, keyCol);

    float hitMat, cSeed, seamProx;
    float t = traceScene(ro, rd, hitMat, cSeed, seamProx);

    vec3 col;
    if (t > 0.0) {
        vec3 p = ro + rd * t;
        float pxSize = t / (focal * 0.5 * minRes);
        vec3 N = (t > 5.4) ? vec3(0.0, 1.0, 0.0) : calcNormal(p, clamp(pxSize * 0.60, 0.00042, 0.0020));

        float sh = (t > 5.4) ? 1.0 : softShadow(p + N * 0.012, keyDir, 3.2);
        float ao = (t > 5.4) ? 1.0 : calcAO(p, N);

        if (hitMat > 0.5) {
            col = shadeCandleIce(p, N, rd, cSeed, seamProx, keyDir, keyCol, fillCol, rimDir, rimCol, sh, ao);
            float fog = 1.0 - exp(-sq(max(t - 2.2, 0.0) * 0.068));
            vec3 fogCol = springLakeSky(safeNorm(vec3(rd.x, max(rd.y, 0.012), rd.z)), keyDir, keyCol);
            col = mix(col, fogCol, clamp(fog, 0.0, 0.90));
        } else {
            col = shadeMeltwater(p, N, rd, t, keyDir, keyCol, fillCol, sh, ao);
        }
    } else {
        col = skyCol;
    }

    // Subtle atmospheric floor bounce so deep inter-candle seams stay rich (lumMin >= 4)
    col += (uLightMode == 1) ? vec3(0.010) : vec3(0.006, 0.011, 0.016);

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

    vec3 mapped = acesFilm(linear * 0.95);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        srgb = vec3(srgb.g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
