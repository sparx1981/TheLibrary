#version 300 es
// Study 13: Sgraffito Slip Cross Section
// Thick-walled wheel-thrown iron-rich dark red-brown stoneware cylinder-bowl
// specimen coated in a crisp, thick opaque cream-white kaolin engobe (slip)
// layer, hand-carved in true 3D SDF relief with U-gouge and V-stylus botanical
// scrolls, leaves, and hatched border bands that cut straight through the white
// slip into the raw terracotta-umber clay core beneath. A clean front-right
// beveled cross-section cutaway slices right across the carved motif so the
// stratified clay core -> thick white slip coat -> carved trough wall -> clear
// glaze pooling meniscus is readable in both Hero and Macro views.
// uOpen (0..1) deepens the sgraffito carving and widens the beveled cutaway.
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
        p = m * p * 2.03 + vec2(9.1, 17.3);
        a *= 0.5;
    }
    return s;
}

// 2D segment distance (Inigo Quilez)
float sdSegment2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

// Smooth vessel presentation yaw (slow studio turntable motion across uTime)
float vesselYaw() {
    return -0.18 + (0.22 * sin(loopAngle(1.15)));
}

// Thick-walled stoneware jar/cup profile r(y), y in [0.0, 1.08]
float clayOuterRadius(float y) {
    float t = clamp(y / 1.08, 0.0, 1.0);
    // Grounded trimmed foot (t < 0.10), generous swelling stoneware belly, crisp rim
    float r = 0.52 + 0.17 * sin(PI * pow(t, 0.78));
    r += 0.032 * smoothstep(0.08, 0.24, t);
    // Subtle recessed foot ring at very bottom
    float footInset = 0.048 * smoothstep(0.11, 0.03, t);
    return r - footInset;
}

// ---------------------------------------------------------------------------
// Sgraffito Botanical & Geometric Carving Distance Field (2D wrapped cylindrical)
// Returns vec3(carveDepth01, burrRidge01, toolGroovePhase)
//   carveDepth01: 0 = intact white slip surface, 1 = deep gouged trough into clay
//   burrRidge01:  raised displaced clay/slip shoulder along each tool cut edge
// ---------------------------------------------------------------------------
vec3 evalSgraffitoPattern(float theta, float y) {
    // Tile 6 crisp botanical acanthus-frond panels cleanly around circumference (zero seam!)
    const float PANELS = 6.0;
    float uRaw = (theta / TAU + 0.5) * PANELS;
    float uCell = fract(uRaw) - 0.5; // [-0.5, 0.5] per panel
    float panelId = floor(uRaw);

    // Map into physical arc-like local coordinates (panel width ~0.68, height y in [0.16..0.98])
    vec2 uv = vec2(uCell * 0.68, y - 0.57);

    // 1. Upper & Lower Architectural Double-Line Border Bands + Diagonal Hatching
    float dTopBandA = abs(y - 0.965);
    float dTopBandB = abs(y - 0.895);
    float dBotBandA = abs(y - 0.235);
    float dBotBandB = abs(y - 0.170);

    // Scalloped / diagonal sgraffito chatter strokes inside top & bottom border bands
    float hatchPhaseTop = fract(uRaw * 6.0 + (y - 0.93) * 10.0) - 0.5;
    float inTopBand = smoothstep(0.036, 0.022, abs(y - 0.930));
    float dTopHatch = abs(hatchPhaseTop) * 0.055 + (1.0 - inTopBand) * 0.5;

    float hatchPhaseBot = fract(uRaw * 5.0 - (y - 0.202) * 8.0) - 0.5;
    float inBotBand = smoothstep(0.034, 0.020, abs(y - 0.202));
    float dBotHatch = abs(hatchPhaseBot) * 0.065 + (1.0 - inBotBand) * 0.5;

    // 2. Central Carved Botanical Stem (graceful S-curve rising through panel)
    float stemX = 0.052 * sin(uv.y * 8.5 + 0.4);
    float inStemY = smoothstep(0.32, 0.27, abs(uv.y));
    float dStem = abs(uv.x - stemX) + (1.0 - inStemY) * 0.4;

    // 3. Three Paired Sweeping Carved Leaves (left & right off main stem)
    float dLeaves = 1.0;
    float dVeins = 1.0;
    for (int i = 0; i < 3; i++) {
        float fi = float(i) - 1.0; // -1, 0, +1
        float yBase = fi * 0.185 - 0.02;
        float side = (mod(float(i), 2.0) < 0.5) ? 1.0 : -1.0;
        // Pair both left & right leaves at staggered heights
        for (int s = 0; s < 2; s++) {
            float dir = (s == 0) ? side : -side;
            float yOff = yBase + ((s == 0) ? 0.0 : 0.065);
            vec2 root = vec2(0.052 * sin(yOff * 8.5 + 0.4), yOff);
            vec2 tip  = root + vec2(dir * (0.21 - 0.025 * abs(fi)), 0.095 + 0.015 * fi);

            // Curved leaf spine segment
            vec2 mid = 0.5 * (root + tip) + vec2(dir * 0.02, 0.042);
            float dSeg1 = sdSegment2D(uv, root, mid);
            float dSeg2 = sdSegment2D(uv, mid, tip);
            float dAxis = min(dSeg1, dSeg2);

            // Leaf almond body carved as broad U-gouge scoop (wider in middle, pointed at tip/root)
            vec2 rel = uv - root;
            vec2 span = tip - root;
            float tAlong = clamp(dot(rel, span) / max(dot(span, span), 1e-5), 0.0, 1.0);
            float widthEnv = 0.048 * sin(PI * pow(tAlong, 0.72));
            // Carve the leaf outline & hollow gouge, leaving a crisp white slip central midrib!
            float leafOutline = abs(dAxis - widthEnv * 0.72);
            float leafBody = dAxis - widthEnv;
            // Broad scooped leaf lobes with intact raised white midrib spine
            float leafCarve = max(leafBody, 0.0085 - dAxis);
            dLeaves = min(dLeaves, min(leafCarve, leafOutline + 0.004));
            dVeins = min(dVeins, dAxis);
        }
    }

    // 4. Vertical Panel-Divider Carved Flutes / Arch Columns
    float dCol = abs(abs(uv.x) - 0.338) + smoothstep(0.28, 0.32, abs(uv.y)) * 0.4;

    // 5. Small Carved Diamond/Berry Medallions at panel crest
    vec2 pCrest = uv - vec2(0.0, 0.255);
    float dCrest = abs(length(pCrest * vec2(1.1, 1.3)) - 0.032);

    // Combine carving strokes (lines = V-stylus width ~0.011, leaves = broad U-gouge)
    float lineW = 0.0115;
    float dLines = min(min(dTopBandA, dTopBandB), min(dBotBandA, dBotBandB));
    dLines = min(dLines, min(dStem * 0.92, min(dCol, dCrest)));
    dLines = min(dLines, min(dTopHatch, dBotHatch));

    // Hand-carved organic jitter + subtle leather-hard micro-chipped slip edge flakes!
    float handJitter = (fbm2(vec2(theta * 14.0, y * 22.0)) - 0.5) * 0.0044;
    float edgeChip = (vnoise2(vec2(theta * 78.0, y * 92.0)) - 0.5) * 0.0032;
    float sdLine  = dLines - lineW + handJitter + edgeChip * 0.7;
    float sdLeaf  = dLeaves + handJitter * 1.1 + edgeChip;

    float sdCarve = min(sdLine, sdLeaf);

    // Restrict carving to the slip-coated zone (y in [0.145 .. 1.02])
    float slipZone = smoothstep(0.12, 0.16, y) * smoothstep(1.055, 1.01, y);

    // U-gouge & V-stylus depth profile (0 = untouched slip, 1 = full carve depth)
    float carveDepth = smoothstep(0.0055, -0.0115, sdCarve) * slipZone;

    // Signature sgraffito leather-hard slip burr/chatter lip pushed up right outside groove edge!
    float burr = exp(-sq((sdCarve - 0.0082) / 0.0058)) * slipZone;
    float chatter = 0.58 + 0.42 * sin(theta * 115.0 + y * 145.0 + panelId * 2.1);
    burr *= chatter;

    // Crisp loop-tool lengthwise drag striations inside carved dark-clay leaf troughs
    float toolPhase = sin(dVeins * 310.0 + sdCarve * 220.0 + fbm2(vec2(theta * 28.0, y * 32.0)) * 5.5);

    return vec3(carveDepth, burr, toolPhase);
}

// ---------------------------------------------------------------------------
// Beveled Front-Right Cross-Section Cutaway
// Slices cleanly all the way down through the base floor & foot-ring so the
// thick stoneware bottom slab, trimmed foot cavity, vertical wall, AND white
// kaolin slip coat read as ONE continuous architectural ceramic cross-section!
// ---------------------------------------------------------------------------
float cutawaySigned(vec3 pv) {
    float centerAng = 0.62;
    float halfSpread = 0.50 + 0.16 * sat(uOpen);
    vec2 nL = vec2( cos(centerAng - halfSpread), -sin(centerAng - halfSpread));
    vec2 nR = vec2(-cos(centerAng + halfSpread),  sin(centerAng + halfSpread));
    float pL = dot(pv.xz, nL);
    float pR = dot(pv.xz, nR);
    // Negative inside the removed wedge (slices cleanly through wall & base floor!)
    return max(-pL, -pR);
}

// ---------------------------------------------------------------------------
// Scene SDF
// Returns vec2(dist, matInfo):
//   matInfo encodes whether we hit vessel (1.0)
// ---------------------------------------------------------------------------
float mapVessel(vec3 p) {
    vec3 pv = p;
    pv.xz = rot2(vesselYaw()) * pv.xz;

    float r = length(pv.xz);
    float theta = atan(pv.z, pv.x);
    float yClamped = clamp(pv.y, 0.0, 1.08);

    // Core dark stoneware wall outer & inner radii
    float rClay = clayOuterRadius(yClamped);
    // Thick white kaolin slip coat thickness (~0.022 world units — clearly visible in cross-section!)
    float slipZone = smoothstep(0.11, 0.155, pv.y) * smoothstep(1.09, 1.05, pv.y);
    float slipThick = 0.023 * slipZone;

    // Evaluate true 3D sgraffito carving relief ONLY when near the outer wall (conservative optimization)
    float carveDepth = 0.0;
    float burr = 0.0;
    if (abs(r - (rClay + slipThick)) < 0.09 && pv.y > 0.08 && pv.y < 1.12) {
        vec3 sg = evalSgraffitoPattern(theta, pv.y);
        carveDepth = sg.x;
        burr = sg.y;
    }

    // Actual carved depth slices ALL THE WAY through the 0.023 slip layer and ~0.011 into dark stoneware!
    float totalCarve = (0.032 + 0.008 * sat(uOpen)) * carveDepth;
    float rOuter = rClay + slipThick + 0.0038 * burr - totalCarve;

    // Thick stoneware ceramic wall (~0.085)
    float rInner = rClay - 0.085;

    // Subtle wheel-throwing ribs on interior wall
    float innerRib = 0.0028 * sin(pv.y * 56.0 + theta * 1.0);
    float dOuter = r - rOuter;
    // Vessel shell + solid bottom floor (y < 0.125) + recessed trimmed foot-ring cavity underneath!
    float dCavity = smax(r - (rInner + innerRib), 0.125 - pv.y, 0.025);
    float dShell = smax(dOuter, -dCavity, 0.012);

    // Trimmed recessed underside foot-ring hollow (visible right in the cutaway base cross-section!)
    float dFootHollow = smax(r - 0.34, pv.y - 0.042, 0.010);
    dShell = smax(dShell, -dFootHollow, 0.008);

    // Top rim & grounded foot cap
    float dTop = pv.y - 1.08;
    float dBot = -pv.y;
    float dBody = smax(dShell, smax(dTop, dBot, 0.010), 0.010);

    // Apply clean front-right beveled cutaway slice exposing clay-to-slip cross-section!
    float dCut = cutawaySigned(pv);
    float dFinal = smax(dBody, -dCut, 0.0045);

    return dFinal;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
    return safeNorm(
        k.xyy * mapVessel(p + k.xyy * e) +
        k.yyx * mapVessel(p + k.yyx * e) +
        k.yxy * mapVessel(p + k.yxy * e) +
        k.xxx * mapVessel(p + k.xxx * e)
    );
}

float traceVessel(vec3 ro, vec3 rd, float tMax) {
    float t = 0.04;
    float tPrev = t;
    const float hitEps = 0.0004;
    for (int i = 0; i < 130; i++) {
        if (t > tMax) break;
        float d = mapVessel(ro + rd * t);
        if (d < hitEps) {
            if (d < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapVessel(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
            }
            return t;
        }
        tPrev = t;
        // Conservative step factor for crisp carved sgraffito walls
        t += clamp(d * 0.52, 0.00018, 0.16);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 44; i++) {
        float h = mapVessel(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 11.5 * h / t);
        t += max(h * 0.65, 0.012);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.018 * float(i);
        float d = min(mapVessel(p + n * h), p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.35 * occ, 0.14, 1.0);
}

// ---------------------------------------------------------------------------
// Studio Lighting & GGX Specular
// ---------------------------------------------------------------------------
vec3 getKeyDir(int lightMode, vec3 p) {
    if (lightMode == 2) {
        // Grazing raking light skimming across the carved slip relief & cutaway lip
        return safeNorm(vec3(3.5, 0.92, 0.55) - p * 0.12);
    } else if (lightMode == 3) {
        return safeNorm(vec3(-1.2, 1.9, -3.4) - p * 0.12);
    } else if (lightMode == 1) {
        return safeNorm(vec3(-2.1, 2.5, 2.2) - p * 0.12);
    }
    return safeNorm(vec3(-2.15, 2.45, 2.15) - p * 0.12);
}

vec3 studioEnv(vec3 rd, float rough, int lightMode) {
    float h = sat(rd.y * 0.5 + 0.5);
    vec3 base = (lightMode == 1)
        ? mix(vec3(0.09), vec3(0.23), h)
        : mix(vec3(0.068, 0.072, 0.080), vec3(0.20, 0.21, 0.24), h);

    // Crisp studio softbox strips for transparent clearcoat pooling contrast
    float stripL = smoothstep(0.90, 0.990, dot(normalize(vec3(rd.x, rd.y * 0.30, rd.z)), normalize(vec3(-0.56, 0.28, 0.78))))
                 * smoothstep(-0.08, 0.22, rd.y) * smoothstep(0.94, 0.62, rd.y);
    vec3 l1 = normalize(vec3(-0.54, 0.58, 0.61));
    float s1 = pow(max(dot(rd, l1), 0.0), mix(98.0, 5.0, rough));
    vec3 l2 = normalize(vec3(0.72, 0.38, 0.58));
    float s2 = pow(max(dot(rd, l2), 0.0), mix(56.0, 4.0, rough));
    vec3 l3 = normalize(vec3(-0.15, 0.62, -0.77));
    float s3 = pow(max(dot(rd, l3), 0.0), mix(34.0, 4.0, rough));

    float sharp = smoothstep(0.24, 0.04, rough);
    if (lightMode == 1) {
        base += vec3(1.24) * (s1 + stripL * 1.25 * sharp) + vec3(0.52) * s2 + vec3(0.32) * s3;
    } else if (lightMode == 3) {
        base += vec3(0.35, 0.38, 0.44) * s1 + vec3(0.30, 0.34, 0.40) * s2 + vec3(1.80, 1.60, 1.32) * s3;
    } else {
        base += vec3(1.36, 1.30, 1.20) * (s1 + stripL * 1.45 * sharp) + vec3(0.50, 0.58, 0.68) * s2 + vec3(0.38, 0.42, 0.48) * s3;
    }
    return base;
}

float ggxSpec(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float NoH = max(dot(N, H), 0.0);
    float NoV = max(dot(N, V), 1e-4);
    float NoL = max(dot(N, L), 1e-4);
    float a = max(rough * rough, 0.0025);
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
    float dust = fbm2(p.xz * 2.4) * 0.07;
    vec3 col = (lightMode == 1)
        ? vec3(0.19 + dust * 0.35)
        : vec3(0.145, 0.148, 0.158) + dust * vec3(0.06, 0.055, 0.05);

    vec3 N = vec3(0.0, 1.0, 0.0);
    float sh = calcShadow(p + N * 0.005, keyDir);
    float ao = calcAO(p, N);
    float ndl = max(dot(N, keyDir), 0.0);

    vec3 keyCol = (lightMode == 1) ? vec3(1.05) :
                  (lightMode == 2) ? vec3(1.60, 1.44, 1.24) :
                  (lightMode == 3) ? vec3(1.48, 1.34, 1.14) :
                                     vec3(1.18, 1.13, 1.06);
    vec3 amb = (lightMode == 1) ? vec3(0.15) : vec3(0.11, 0.12, 0.14);

    vec3 lit = col * (amb * ao + keyCol * ndl * mix(0.22, 1.0, sh));
    float fres = 0.02 + 0.13 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-5), 4.0);
    lit += fres * studioEnv(reflect(rd, N), 0.56, lightMode) * (0.25 + 0.75 * sh) * ao;

    float fog = smoothstep(2.5, 13.0, r);
    vec3 bg = (lightMode == 1) ? vec3(0.15) : vec3(0.105, 0.112, 0.126);
    vec3 outCol = mix(lit, bg, fog);
    if (lightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
    return outCol;
}

// ---------------------------------------------------------------------------
// Stratified Sgraffito Shading:
//   - Dark red-brown iron stoneware body (r <= rClay)
//   - Thick cream-white kaolin engobe / slip shell (r > rClay)
//   - Cutaway cross-section face (raw matte exposed ceramic stratigraphy!)
//   - Carved sgraffito troughs (exposing dark clay + white slip wall + clear glaze pool)
// ---------------------------------------------------------------------------
vec3 shadeSgraffito(vec3 p, vec3 n, vec3 rd) {
    vec3 pv = p;
    pv.xz = rot2(vesselYaw()) * pv.xz;

    float r = length(pv.xz);
    float theta = atan(pv.z, pv.x);
    float yClamped = clamp(pv.y, 0.0, 1.08);
    float rClay = clayOuterRadius(yClamped);

    // Check if we are on the beveled cross-section cutaway face
    float dCut = cutawaySigned(pv);
    float onCutFace = smoothstep(-0.016, -0.002, dCut);
    float onFoot = smoothstep(0.14, 0.10, pv.y);

    // Exact stratigraphic radial layer classification!
    // Every pixel with r > rClay is physically inside the white kaolin slip coat;
    // every pixel with r <= rClay is physically inside the dark iron-stoneware clay core!
    // This makes BOTH the carved groove sidewalls AND the front-right cross-section cutaway
    // display a 100% physically consistent white-slip-over-dark-clay boundary!
    float slipZone = smoothstep(0.115, 0.150, pv.y) * smoothstep(1.085, 1.055, pv.y);
    float slipLayerMask = smoothstep(rClay - 0.0022, rClay + 0.0022, r) * slipZone;

    // Also evaluate sgraffito carving field for burr, trough glaze pooling & tool striations
    vec3 sg = evalSgraffitoPattern(theta, pv.y);
    float carveDepth = sg.x;
    float burr = sg.y;
    float toolPhase = sg.z;

    // Dark iron-rich red-brown stoneware clay body texture (planar XZ blend near bowl floor avoids polar atan starburst!)
    float floorMask = smoothstep(0.24, 0.14, pv.y) * smoothstep(0.45, 0.10, r);
    vec2 clayUV = mix(vec2(theta * 12.0 + pv.y * 4.0, pv.y * 18.0), pv.xz * 14.0, floorMask);
    float clayNoise = fbm2(clayUV);
    float grogGrain = vnoise2(mix(vec2(theta * 58.0, pv.y * 72.0), pv.xz * 52.0, floorMask));
    float ironFleck = smoothstep(0.84, 0.96, vnoise2(mix(vec2(theta * 42.0 + 3.1, pv.y * 48.0), pv.xz * 38.0 + vec2(3.1), floorMask)));
    float cutGrain  = fbm2(vec2(r * 65.0, pv.y * 65.0));

    vec3 darkStoneware = mix(vec3(0.32, 0.145, 0.092), vec3(0.21, 0.095, 0.062), clayNoise);
    darkStoneware = mix(darkStoneware, vec3(0.48, 0.29, 0.19), smoothstep(0.74, 0.92, grogGrain) * 0.40);
    darkStoneware = mix(darkStoneware, vec3(0.08, 0.05, 0.04), ironFleck * 0.65);

    // Cream-white kaolin slip / engobe (richer creamy brushwork & subtle iron-oxide toast at clay interface)
    float slipBrush = fbm2(vec2(theta * 5.0, pv.y * 54.0)); // fine horizontal brush streaks from slip dipping
    float fineKaolin = vnoise2(vec2(theta * 48.0, pv.y * 58.0));
    vec3 whiteSlip = mix(vec3(0.82, 0.77, 0.69), vec3(0.73, 0.67, 0.58), slipBrush * 0.72);
    whiteSlip *= 0.96 + 0.08 * fineKaolin;
    // Warm toasted iron-oxide halo right at the clay-to-slip interface!
    float interfaceBand = exp(-sq((r - rClay) / 0.006)) * slipZone;
    whiteSlip = mix(whiteSlip, vec3(0.58, 0.36, 0.22), interfaceBand * 0.55);

    // Base ceramic material from exact 3D stratigraphy
    vec3 baseCol = mix(darkStoneware, whiteSlip, slipLayerMask);
    // Tactile lengthwise tool-drag highlight/shadow contrast inside carved dark clay troughs!
    baseCol *= 1.0 + 0.14 * toolPhase * carveDepth * (1.0 - slipLayerMask) * (1.0 - onCutFace);

    // Interior vessel wall coated in a smooth warm satin honey-brown liner glaze (concentric floor rings!)
    float rInner = rClay - 0.085;
    float onInterior = max(smoothstep(rInner + 0.020, rInner + 0.003, r), smoothstep(0.155, 0.128, pv.y) * step(r, rInner + 0.03))
                     * (1.0 - onCutFace) * smoothstep(0.10, 0.135, pv.y);
    float floorSpin = 0.5 + 0.5 * sin(r * 115.0 + fbm2(pv.xz * 6.0) * 1.5);
    vec3 linerCol = mix(vec3(0.24, 0.145, 0.092), vec3(0.35, 0.22, 0.125), mix(fbm2(vec2(theta * 6.0, pv.y * 14.0)), floorSpin * 0.7 + 0.15, floorMask));
    baseCol = mix(baseCol, linerCol, onInterior);

    // Clear transparent overglaze covers exterior & carved troughs, but NOT the raw cutaway cross-section or foot!
    float glazedMask = (1.0 - onCutFace) * (1.0 - onFoot);
    // Clear glaze pools thicker in the bottom of carved sgraffito troughs (deepening & glossing the terracotta!)
    float troughPool = carveDepth * (1.0 - slipLayerMask) * glazedMask;
    baseCol = mix(baseCol, baseCol * vec3(0.78, 0.84, 0.78) + vec3(0.02, 0.028, 0.02), troughPool * 0.52);

    // Crisp micro-normal details:
    //  - Stronger lengthwise loop-tool striations inside carved channels
    //  - Tactile slip brushwork & raised chatter burrs on white engobe
    //  - Gritty stoneware grog texture on raw cutaway cross-section & foot
    vec3 tTheta = safeNorm(vec3(-sin(theta), 0.0, cos(theta)));
    tTheta.xz = rot2(-vesselYaw()) * tTheta.xz;
    vec3 tUp = safeNorm(cross(n, tTheta));
    tTheta = safeNorm(cross(tUp, n));

    float microU = (toolPhase * 0.12 * carveDepth * (1.0 - onCutFace))
                 + ((grogGrain - 0.5) * 0.15 * max(onCutFace, onFoot))
                 + ((grogGrain - 0.5) * 0.055 * (1.0 - slipLayerMask));
    float microV = ((slipBrush - 0.5) * 0.068 * slipLayerMask * (1.0 - onCutFace))
                 + ((cutGrain - 0.5) * 0.14 * onCutFace);
    vec3 nMicro = safeNorm(n + tTheta * microU + tUp * microV);

    // Roughness & Clearcoat contrast (glassy pooled glaze in troughs & slip vs chalky-matte raw cut cross-section!)
    float rawRough = mix(0.88, 0.78, slipLayerMask);
    float glazedRough = mix(0.11, 0.06, troughPool) + 0.06 * burr;
    float rough = mix(rawRough, glazedRough, glazedMask);
    float coatWeight = glazedMask * mix(0.88, 0.98, troughPool);
    float coatRough = mix(0.055, 0.032, troughPool) + 0.035 * burr;

    vec3 keyDir = getKeyDir(uLightMode, p);
    vec3 fillDir = safeNorm(vec3(2.5, 1.75, 1.0) - p * 0.12);
    vec3 rimDir = safeNorm(vec3(-0.8, 1.6, -2.9) - p * 0.12);
    vec3 V = -rd;

    vec3 keyCol, fillCol, rimCol;
    if (uLightMode == 1) {
        keyCol = vec3(1.12);
        fillCol = vec3(0.30);
        rimCol = vec3(0.34);
        baseCol = vec3(mix(0.24, 0.68, slipLayerMask)) * (0.90 + 0.14 * clayNoise);
        baseCol = mix(baseCol, vec3(0.28), onInterior);
        coatWeight = glazedMask * 0.62;
    } else if (uLightMode == 2) {
        keyCol = vec3(2.05, 1.85, 1.58);
        fillCol = vec3(0.24, 0.30, 0.40);
        rimCol = vec3(0.38, 0.44, 0.54);
    } else if (uLightMode == 3) {
        fillDir = safeNorm(vec3(1.6, 1.5, 2.5) - p * 0.12);
        keyCol = vec3(2.10, 1.88, 1.60);
        fillCol = vec3(0.32, 0.38, 0.48);
        rimCol = vec3(0.24, 0.28, 0.36);
    } else {
        keyCol = vec3(1.30, 1.24, 1.15);
        fillCol = vec3(0.28, 0.34, 0.44);
        rimCol = vec3(0.38, 0.42, 0.48);
    }

    float sh = calcShadow(p + n * 0.005, keyDir);
    float ao = calcAO(p, n);

    float NoL = max(dot(nMicro, keyDir), 0.0);
    float NoF = max(dot(nMicro, fillDir), 0.0);
    float NoR = max(dot(nMicro, rimDir), 0.0);
    float NoV = max(dot(nMicro, V), 0.0);

    vec3 amb = (uLightMode == 1)
        ? vec3(0.11 + 0.08 * max(nMicro.y, 0.0))
        : mix(vec3(0.06, 0.056, 0.06), vec3(0.16, 0.165, 0.18), 0.5 + 0.5 * nMicro.y);

    vec3 diff = baseCol * (amb + keyCol * NoL * sh + fillCol * NoF * 0.52 + rimCol * NoR * 0.30);

    // Base dielectric specular
    float f0 = mix(0.025, 0.044, glazedMask);
    float fres = f0 + (1.0 - f0) * pow(max(1.0 - NoV, 1e-5), 5.0);
    vec3 envBase = studioEnv(reflect(rd, nMicro), rough, uLightMode);
    float spKey = ggxSpec(nMicro, V, keyDir, rough) * sh;
    float spFill = ggxSpec(nMicro, V, fillDir, rough);
    vec3 spec = fres * mix(0.20, 0.65, glazedMask) * (envBase * (0.32 + 0.68 * sh) + keyCol * spKey * 0.72 + fillCol * spFill * 0.36);

    // Transparent overglaze clearcoat (pools crispest in carved sgraffito valleys!)
    if (coatWeight > 0.01) {
        float coatFres = 0.046 + 0.954 * pow(max(1.0 - NoV, 1e-5), 5.0);
        vec3 envCoat = studioEnv(reflect(rd, nMicro), coatRough, uLightMode);
        float spCoatKey = ggxSpec(nMicro, V, keyDir, coatRough) * sh;
        float spCoatFill = ggxSpec(nMicro, V, fillDir, coatRough);
        spec += coatWeight * coatFres * (envCoat * (0.38 + 0.62 * sh) * 0.86 + keyCol * spCoatKey * 1.10 + fillCol * spCoatFill * 0.45);
    }

    vec3 col = max(vec3(0.0), ao * diff + mix(ao, 1.0, 0.45 * glazedMask) * spec);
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
        // ~2.5x Macro close-up centered directly on the beveled cutaway wall meeting
        // the carved botanical sgraffito leaves: exposes thick white kaolin slip
        // sitting cleanly on dark red-brown stoneware clay + carved trough walls!
        eye = vec3(0.34, 0.80, 1.52);
        at  = vec3(0.03, 0.57, 0.50);
        focal = 3.10;
    } else {
        // Hero 3/4 ceramic specimen view framing both the carved botanical sgraffito
        // exterior and the front-right beveled cross-section cutaway
        eye = vec3(0.62, 1.32, 2.52);
        at  = vec3(0.02, 0.50, 0.02);
        focal = 2.58;
    }

    vec3 fwd = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    float t = traceVessel(eye, rd, groundT);
    vec3 keyDir = getKeyDir(uLightMode, vec3(0.0, 0.55, 0.0));

    if (t < 0.0) {
        if (groundT >= FAR) {
            vec3 sky = studioEnv(rd, 0.62, uLightMode) * 0.34;
            vec3 bg = (uLightMode == 1) ? vec3(0.15) : vec3(0.105, 0.112, 0.126);
            vec3 outCol = mix(bg, sky, smoothstep(-0.02, 0.42, rd.y));
            if (uLightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
            return outCol;
        }
        return shadeBench(eye + rd * groundT, keyDir, rd, uLightMode);
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    return shadeSgraffito(p, n, rd);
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
