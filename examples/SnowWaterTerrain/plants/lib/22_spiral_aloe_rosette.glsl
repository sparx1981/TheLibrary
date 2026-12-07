#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-22-spiral-aloe-rosette
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic tone mapping curve adapted from Krzysztof Narkowicz (CC0 or MIT).
// Smooth min/max, 2D triangle, round cone, tetrahedral SDF normals, and soft shadows adapted from Inigo Quilez (MIT).
// GGX microfacet specular and Schlick Fresnel after Trowbridge-Reitz / Walter et al. / Schlick.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// =============================================================================
// 22 · spiral_aloe_rosette — Pentastichous (5-ranked) logarithmic spiral
//                            phyllotaxis of Aloe polyphylla (Lesotho spiral aloe)
// =============================================================================
// Botanical specimen: 75 plump, V-keeled succulent blades arranged in 5
// unmistakable swirling parastichy arms radiating from a compact chartreuse-jade
// meristem vortex, each blade tapering to a glossy dark-mahogany apical spine
// with pale antrorse cartilaginous marginal teeth and powdery glaucous wax bloom,
// grounded in dark angular Drakensberg alpine basalt scree.
//
// Standard Uniforms:
//   uResolution : viewport dimensions in pixels
//   uTime       : elapsed seconds (3.0 s seamless turgor & inspection loop;
//                 Hero sampled at t = 1.2, Anim sampled at t = 2.2)
//   uOpen       : 0.0 = natural compact rosette; 1.0 = splayed rosette pitch &
//                 widened inter-rank spacing exposing basal sheaths & vortex heart
//   uLightMode  : 0 = Hero alpine sun, 1 = Neutral Grayscale (R==G==B),
//                 2 = Grazing raking sun, 3 = Warm backlit SSS
//   uCamMode    : 0 = Hero oblique-overhead (~48 deg) framing,
//                 1 = ~2.5x Macro into the 5-arm central vortex heart
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const int NUM_ARMS  = 5;
const int NUM_RANKS = 15;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins Hash without Sine)
// -----------------------------------------------------------------------------
float sat(float x) {
    return clamp(x, 0.0, 1.0);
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

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Faceted angular basalt scree & slate chips via random 3-halfplane polygons per cell
vec3 screeStones(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float maxH = 0.0;
    float minD = 8.0;
    float bestId = 0.0;

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 cell = n + g;
            vec2 o = hash22(cell);
            vec2 r = f - (g + 0.14 + 0.72 * o);

            float ang0 = hash12(cell + vec2(2.3, 8.7)) * TAU;
            float ang1 = ang0 + 1.85 + 0.55 * hash12(cell + vec2(9.1, 1.4));
            float ang2 = ang1 + 1.95 + 0.55 * hash12(cell + vec2(5.4, 6.2));
            float polyD = max(
                dot(r, vec2(cos(ang0), sin(ang0))),
                max(dot(r, vec2(cos(ang1), sin(ang1))), dot(r, vec2(cos(ang2), sin(ang2))))
            );
            float d = mix(polyD, length(r), 0.18);

            vec2 tilt = (hash22(cell + vec2(13.7, 5.9)) - 0.5) * 0.36;
            float stoneSize = 0.34 + 0.24 * hash12(cell + vec2(4.2, 9.1));
            float h = max(0.0, stoneSize - d * 1.12 + dot(r, tilt));
            h = smoothstep(0.0, 0.36, h) * (0.28 + 0.35 * h);
            if (h > maxH) {
                maxH = h;
                bestId = hash12(cell);
            }
            minD = min(minD, d);
        }
    }
    return vec3(maxH, minD, bestId);
}

// -----------------------------------------------------------------------------
// SDF Helpers (adapted from Inigo Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdTriangle2D(vec2 p, vec2 p0, vec2 p1, vec2 p2) {
    vec2 e0 = p1 - p0;
    vec2 e1 = p2 - p1;
    vec2 e2 = p0 - p2;
    vec2 v0 = p - p0;
    vec2 v1 = p - p1;
    vec2 v2 = p - p2;
    vec2 pq0 = v0 - e0 * clamp(dot(v0, e0) / max(dot(e0, e0), 1e-8), 0.0, 1.0);
    vec2 pq1 = v1 - e1 * clamp(dot(v1, e1) / max(dot(e1, e1), 1e-8), 0.0, 1.0);
    vec2 pq2 = v2 - e2 * clamp(dot(v2, e2) / max(dot(e2, e2), 1e-8), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    vec2 d = min(min(
        vec2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
        vec2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
        vec2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

float sdRoundCone(vec3 p, vec3 a, vec3 b, float r1, float r2) {
    vec3  ba = b - a;
    float l2 = dot(ba, ba);
    float rr = r1 - r2;
    float a2 = l2 - rr * rr;
    float il2 = 1.0 / max(l2, 1e-8);
    vec3 pa = p - a;
    float y = dot(pa, ba);
    float z = y - l2;
    vec3 x = pa * l2 - ba * y;
    float x2 = dot(x, x);
    float y2 = y * y * l2;
    float z2 = z * z * l2;
    float k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
    return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}

// -----------------------------------------------------------------------------
// Scene Surface Info & Motion Parameters
// -----------------------------------------------------------------------------
struct HitInfo {
    bool  hit;
    float t;
    bool  isGround;
    int   matId;     // 0=ground, 1=leaf, 2=tooth, 3=apical spine
    float rankU;     // normalized rank [0..1]
    float sCoord;    // normalized along leaf [0..1]
    float uLat;      // normalized lateral coordinate [0..1]
    float edgeMask;  // proximity to leaf lateral margin
    float keelMask;  // proximity to abaxial keel ridge
    float leafHash;  // per-leaf organic variation seed [0..1]
    float toothMask; // blend factor to cartilaginous tooth
    float toothTone; // pale ivory vs warm horn-amber tooth tint [0..1]
    float spineMask; // blend factor to dark apical spine
};

// Sculpted Drakensberg alpine basalt scree & slate gravel bed
float basaltGroundHeight(vec2 xz) {
    float r = length(xz);
    float mound = 0.032 * exp(-r * r * 0.65) - 0.045 * smoothstep(0.75, 3.2, r);

    // Overlapping tilted basalt cobbles & angular gravel layers
    vec3 sLarge = screeStones(xz * 1.9 + vec2(3.1, 7.4));
    vec3 sMed   = screeStones(xz * 4.4 - vec2(4.7, 1.9));
    vec3 sFine  = screeStones(xz * 10.2 + vec2(8.3, 5.2));

    float collarSuppress = smoothstep(0.28, 0.72, r);
    float rocks = collarSuppress * (0.042 * sLarge.x + 0.022 * sMed.x) + 0.008 * sFine.x;
    float grit  = 0.009 * (fbm2(xz * 7.5 + vec2(11.3, 2.7)) - 0.5);

    return mound + rocks + grit - 0.055;
}

float sdBasaltGround(vec3 p) {
    // Conservative Lipschitz factor (0.45) prevents rock-edge overshoot speckles
    return (p.y - basaltGroundHeight(p.xz)) * 0.45;
}

// Computes morphological parameters for rank m in [0..14]
void getRankParams(
    int m, float openAmt, float breath,
    out float r0, out float y0, out float L,
    out float pitch, out float yawOff, out float roll,
    out float wMax, out float keelMax, out float archAmt, out float chiralBend
) {
    float u = float(m) / float(NUM_RANKS - 1);
    float uPow125 = pow(max(u, 1e-6), 1.25);
    float uPow082 = pow(max(u, 1e-6), 0.82);
    float uPow078 = pow(max(u, 1e-6), 0.78);

    // Base attachment expands along logarithmic spiral (slightly tighter outer reach at uOpen=1.0)
    r0 = 0.026 + (0.285 + 0.070 * openAmt) * uPow125;
    y0 = 0.170 - 0.135 * pow(max(u, 1e-6), 0.88) - 0.020 * openAmt * u;

    // Stocky, fleshy deltoid-lanceolate Aloe polyphylla blade proportions
    L = 0.21 + 0.62 * pow(max(u, 1e-6), 0.86);

    // Smooth pitch progression from steep central meristem to spreading outer whorl
    // Inner/mid ranks splay more under uOpen so ranks never collide and outer tips stay framed
    float breathFlex = breath * (0.020 + 0.048 * uPow082);
    float openSplay  = openAmt * mix(0.26, 0.085, uPow078);
    pitch = mix(1.36, 0.35, uPow078) - openSplay - breathFlex;
    pitch = max(pitch, 0.215);

    // Chiral yaw & blade roll aligned WITH the counter-clockwise 5-arm spiral
    yawOff = 0.16 + 0.08 * u + 0.025 * breath * u;
    roll   = -0.17 + 0.04 * u - 0.02 * openAmt;

    // Chunky, succulent blade width & deep V-keel
    wMax    = 0.036 + 0.148 * uPow082;
    keelMax = 0.028 + 0.084 * uPow082;

    // Cupped inward boat-arch & chiral spiral sweep aligned with +tanDir
    archAmt    = mix(0.11, 0.17, u) - 0.04 * openAmt;
    chiralBend = mix(0.06, 0.11, u);
}

// Evaluates exact SDF and local shading attributes for a single leaf (k, m)
float sdLeafSingle(
    vec3 p, int k, int m, float theta,
    float r0, float y0, float L,
    float pitch, float yawOff, float roll,
    float wMax, float keelMax, float archAmt, float chiralBend,
    out float outS, out float outULat, out float outEdge, out float outKeel,
    out float outLeafHash, out float outTooth, out float outToothTone, out float outSpine
) {
    float u = float(m) / float(NUM_RANKS - 1);
    float leafHash = hash12(vec2(float(k) * 3.17 + 1.1, float(m) * 5.43 + 2.7));
    float leafSeed = float(k) * 17.31 + float(m) * 7.83;
    outLeafHash = leafHash;

    float ct = cos(theta);
    float st = sin(theta);
    vec3 basePos = vec3(ct * r0, y0, st * r0);

    vec3 rad = vec3(ct, 0.0, st);
    vec3 tanDir = vec3(-st, 0.0, ct);

    float cy = cos(yawOff);
    float sy = sin(yawOff);
    vec3 horizDir = cy * rad + sy * tanDir;

    float cp = cos(pitch);
    float sp = sin(pitch);
    vec3 fwd = normalize(cp * horizDir + sp * vec3(0.0, 1.0, 0.0));
    // Right-handed frame where side0 aligns with +tanDir (spiral direction) and up0 points adaxially upward
    vec3 side0 = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up0 = cross(side0, fwd);

    float cr = cos(roll);
    float sr = sin(roll);
    vec3 side = cr * side0 + sr * up0;
    vec3 up   = -sr * side0 + cr * up0;

    vec3 q = p - basePos;
    vec3 lp = vec3(dot(q, side), dot(q, up), dot(q, fwd));

    float lz = lp.z;
    float s = clamp(lz / L, 0.0, 1.0);
    outS = s;

    // Upward boat-arch & smooth chiral sweep curving WITH the spiral arm
    float ly = lp.y - L * archAmt * s * s;
    float lx = lp.x - L * chiralBend * s * s;

    // Per-leaf & per-side tooth spacing + phase for organic margin scalloping
    float sideSign = (lx < 0.0) ? -1.0 : 1.0;
    float sideSeed = (lx < 0.0) ? 11.4 : 27.9;
    float toothPitch = mix(0.030, 0.052, u) * (0.88 + 0.24 * leafHash);
    float zPhase = (hash12(vec2(leafSeed, sideSeed)) - 0.5) * 0.65 * toothPitch;
    float zBase = lz + zPhase;
    float toothRegion = smoothstep(0.14, 0.24, s) * (1.0 - smoothstep(0.83, 0.92, s));

    // Broad fleshy succulent blade tapering smoothly to a needle-sharp apical spine
    float baseFlare = mix(0.88, 1.05, smoothstep(0.0, 0.24, s));
    float taper = pow(max(1.0 - smoothstep(0.20, 0.945, s), 0.0), 0.72);
    float tipCore = 0.0020 * (1.0 - 0.68 * smoothstep(0.94, 1.0, s));

    // Gentle organic margin scalloping: fleshy collar around each tooth base, subtle inward bay between
    float collarWave = cos(TAU * (zBase / toothPitch));
    float longWave = sin(s * 11.5 + leafSeed);
    float marginScallop = (0.0022 * collarWave + 0.0020 * longWave) * toothRegion * mix(0.35, 1.0, u);

    float w = max(wMax * baseFlare * taper + tipCore + marginScallop, 0.0012);
    float keel = keelMax * mix(0.84, 1.04, smoothstep(0.0, 0.22, s)) * pow(max(1.0 - smoothstep(0.22, 0.955, s), 0.0), 0.80) + tipCore;

    // Plump succulent edge rounding & channeled adaxial trough
    float rRound = mix(0.0052, 0.0130, u) * (1.0 - 0.82 * smoothstep(0.76, 0.96, s)) + 0.0013;
    float cup = mix(0.006, 0.019, u) * smoothstep(0.05, 0.25, s) * (1.0 - smoothstep(0.74, 0.94, s));

    float uLat = clamp(abs(lx) / max(w, 0.006), 0.0, 1.0);
    outULat = uLat;
    float adaxW = smoothstep(-0.45 * keel, 0.35 * rRound, ly);
    vec2 cp2 = vec2(lx, ly + cup * (1.0 - uLat * uLat) * adaxW);

    // Subtle asymmetric deltoid V-keel triangle
    float keelSkew = 0.08 * w;
    float dTri = sdTriangle2D(cp2, vec2(-w, 0.0), vec2(w, 0.0), vec2(keelSkew, -keel));
    float dCross = dTri - rRound;

    float dLong = max(-lz - 0.015, lz - L);
    float dBlade = length(max(vec2(dCross, dLong), 0.0)) + min(max(dCross, dLong), 0.0);

    // Varied antrorse cartilaginous marginal teeth (evaluated across 2 nearest cells for C0 continuity)
    outTooth = 0.0;
    outToothTone = u * 0.45;
    float dLeaf = dBlade;
    if (dBlade < 0.038 && s > 0.13 && s < 0.925 && abs(ly) < 0.034) {
        float marginX = w + rRound * 0.65;
        float xEdge = abs(lx) - marginX;

        float zIdx0 = floor(zBase / toothPitch + 0.5);
        float zRem0 = zBase - zIdx0 * toothPitch;
        float nOff = (zRem0 < 0.0) ? -1.0 : 1.0;

        float dTeeth = 1e5;
        float bestTone = u * 0.45;
        for (int tc = 0; tc < 2; tc++) {
            float zIdx = zIdx0 + (tc == 0 ? 0.0 : nOff);
            float hPos = hash12(vec2(zIdx + leafSeed * 1.37, sideSeed + float(m)));
            float hSz  = hash12(vec2(zIdx * 2.71 + 4.3, leafSeed + sideSeed));
            float hClr = hash12(vec2(zIdx * 1.93 + 8.1, sideSeed * 0.5 + float(k)));

            // Occasional smaller intermediate denticles (~18% small, ~8% vestigial nubs)
            float sizeMod = (hSz < 0.09) ? 0.38 : ((hSz < 0.27) ? 0.66 : mix(0.86, 1.24, hSz));
            float zJitter = (hPos - 0.5) * 0.24 * toothPitch;
            float zCell = (zBase - zIdx * toothPitch) - zJitter;

            // Stronger hooked spines on mature outer leaves, softer finer teeth on inner juvenile blades
            float tLen = mix(0.0075, 0.0185, pow(max(u, 1e-6), 0.78)) * toothRegion * sizeMod;
            float tRad = mix(0.0038, 0.0070, u) * toothRegion * mix(0.65, 1.08, sizeMod);
            float hook = mix(0.45, 0.68, u);

            float dT = sdRoundCone(
                vec3(xEdge, ly, zCell),
                vec3(-0.0025, 0.0, -0.001),
                vec3(tLen, 0.0018 * (0.5 + u), hook * tLen),
                tRad,
                0.00065
            );
            if (dT < dTeeth) {
                dTeeth = dT;
                bestTone = mix(0.15, 0.85, hClr) * mix(0.35, 1.0, u);
            }
        }
        dLeaf = smin(dBlade, dTeeth, 0.0022);
        outTooth = smoothstep(0.0032, -0.0008, dTeeth - dBlade);
        outToothTone = bestTone;
    }

    // 2-4 subtle dorsal keel spines along the upper abaxial V-keel near apex on outer/mid leaves
    if (u > 0.24 && dBlade < 0.032 && s > 0.54 && s < 0.90 && ly < -0.25 * keel) {
        float keelRegion = smoothstep(0.55, 0.64, s) * (1.0 - smoothstep(0.82, 0.89, s)) * smoothstep(0.24, 0.45, u);
        float kPitch = mix(0.052, 0.078, leafHash);
        float kzBase = lz - (0.56 + 0.08 * leafHash) * L;
        float kIdx0 = floor(kzBase / kPitch + 0.5);
        float kzRem = kzBase - kIdx0 * kPitch;
        float kOff = (kzRem < 0.0) ? -1.0 : 1.0;

        float dKeelSpines = 1e5;
        for (int kc = 0; kc < 2; kc++) {
            float kIdx = kIdx0 + (kc == 0 ? 0.0 : kOff);
            float hK = hash12(vec2(kIdx * 4.13 + 1.9, leafSeed));
            if (hK > 0.16) {
                float kzCell = kzBase - kIdx * kPitch - (hK - 0.5) * 0.18 * kPitch;
                float kLen = mix(0.008, 0.014, u) * keelRegion * mix(0.75, 1.15, hK);
                float kRad = mix(0.0036, 0.0054, u) * keelRegion;
                float yKeelEdge = -(ly + keel + rRound * 0.68);
                float dKS = sdRoundCone(
                    vec3(lx - keelSkew, yKeelEdge, kzCell),
                    vec3(0.0, -0.0022, -0.001),
                    vec3(0.0, kLen, 0.52 * kLen),
                    kRad,
                    0.0007
                );
                dKeelSpines = min(dKeelSpines, dKS);
            }
        }
        if (dKeelSpines < 1e4) {
            dLeaf = smin(dLeaf, dKeelSpines, 0.0020);
            float kMask = smoothstep(0.0030, -0.0008, dKeelSpines - dBlade);
            if (kMask > outTooth) {
                outTooth = kMask;
                outToothTone = mix(0.55, 0.95, u);
            }
        }
    }

    // Varied cartilaginous rim: thicker collar around tooth bases, thinner/blended between teeth
    float toothCollar = pow(max(0.5 + 0.5 * collarWave, 0.0), 1.6) * toothRegion;
    float edgeStart = mix(0.925, 0.855, toothCollar) + 0.015 * sin(s * 17.0 + leafSeed);
    outEdge  = smoothstep(edgeStart, 0.988, uLat) * (1.0 - smoothstep(0.90, 0.97, s));
    outKeel  = (1.0 - smoothstep(0.0, 0.34, abs(lx - keelSkew) / max(w, 0.01))) * smoothstep(0.04, -0.32 * keel, ly);

    // Subtle per-leaf variation in apical dark-mahogany spine extent
    float spineStart = 0.910 + 0.024 * (leafHash - 0.5);
    outSpine = smoothstep(spineStart, spineStart + 0.046, s);

    return dLeaf;
}

// Evaluates full scene SDF (basalt scree + central meristem core + 5-arm rosette)
float mapScene(vec3 p, float openAmt, float breath, float baseSwirl, out HitInfo info) {
    info.hit = false;
    info.t = 0.0;
    info.isGround = false;
    info.matId = 0;
    info.rankU = 0.0;
    info.sCoord = 0.0;
    info.uLat = 0.0;
    info.edgeMask = 0.0;
    info.keelMask = 0.0;
    info.leafHash = 0.0;
    info.toothMask = 0.0;
    info.toothTone = 0.0;
    info.spineMask = 0.0;

    float dGround = sdBasaltGround(p);
    float dMin = dGround;

    // Tight outer bounding cylinder skip for the 5-arm rosette
    float rXZ = length(p.xz);
    float dRosetteBound = max(rXZ - (1.28 + 0.14 * openAmt), max(p.y - 0.85, -0.08 - p.y));
    if (dRosetteBound >= dMin) {
        info.isGround = true;
        return dMin;
    }

    // Compact fleshy central stem / meristem heart preventing empty center gaps when splayed
    float dCore = sdRoundCone(p, vec3(0.0, -0.02, 0.0), vec3(0.0, 0.175, 0.0), 0.125, 0.042);
    bool hitPlant = false;
    float bestS = 0.0, bestULat = 0.0, bestEdge = 0.0, bestKeel = 0.0;
    float bestTooth = 0.0, bestTone = 0.0, bestSpine = 0.0;
    float bestU = 0.0, bestHash = 0.0;

    if (dCore < dMin) {
        dMin = dCore;
        hitPlant = true;
        bestU = 0.0;
        bestS = 0.05;
    }

    const float armTwist = 0.215;

    for (int m = 0; m < NUM_RANKS; m++) {
        float r0, y0, L, pitch, yawOff, roll, wMax, keelMax, archAmt, chiralBend;
        getRankParams(m, openAmt, breath, r0, y0, L, pitch, yawOff, roll, wMax, keelMax, archAmt, chiralBend);

        float cp = cos(pitch);
        float sp = sin(pitch);
        float rTip = r0 + L * cp;
        float yTip = y0 + L * sp + L * archAmt;

        float pad = wMax + 0.065;
        float rMinRing = max(0.0, min(r0, rTip) - pad);
        float rMaxRing = max(r0, rTip) + pad;
        float yMinRing = min(y0, yTip) - keelMax - pad;
        float yMaxRing = max(y0, yTip) + pad;

        float dr = max(rMinRing - rXZ, rXZ - rMaxRing);
        float dy = max(yMinRing - p.y, p.y - yMaxRing);
        float dRing = length(max(vec2(dr, dy), 0.0));
        if (dRing >= dMin) continue;

        float rMid = r0 + 0.48 * L * cp;
        float yMid = y0 + 0.48 * L * sp + 0.25 * L * archAmt;
        float armBoundR = 0.55 * L + wMax + 0.075;

        for (int k = 0; k < NUM_ARMS; k++) {
            float theta = float(k) * (TAU / float(NUM_ARMS)) + float(m) * armTwist + baseSwirl;
            float thMid = theta + yawOff * 0.45 + chiralBend * 0.35;
            vec3 cMid = vec3(cos(thMid) * rMid, yMid, sin(thMid) * rMid);
            float dArmSphere = length(p - cMid) - armBoundR;
            if (dArmSphere >= dMin) continue;

            float sLoc, uLatLoc, edgeLoc, keelLoc, hashLoc, toothLoc, toneLoc, spineLoc;
            float dLeaf = sdLeafSingle(
                p, k, m, theta,
                r0, y0, L, pitch, yawOff, roll, wMax, keelMax, archAmt, chiralBend,
                sLoc, uLatLoc, edgeLoc, keelLoc, hashLoc, toothLoc, toneLoc, spineLoc
            );

            if (dLeaf < dMin) {
                dMin = dLeaf;
                hitPlant = true;
                bestU = float(m) / float(NUM_RANKS - 1);
                bestHash = hashLoc;
                bestS = sLoc;
                bestULat = uLatLoc;
                bestEdge = edgeLoc;
                bestKeel = keelLoc;
                bestTooth = toothLoc;
                bestTone = toneLoc;
                bestSpine = spineLoc;
            }
        }
    }

    if (hitPlant) {
        info.isGround = false;
        info.rankU = bestU;
        info.leafHash = bestHash;
        info.sCoord = bestS;
        info.uLat = bestULat;
        info.edgeMask = bestEdge;
        info.keelMask = bestKeel;
        info.toothMask = bestTooth;
        info.toothTone = bestTone;
        info.spineMask = bestSpine;
        if (bestSpine > 0.55) {
            info.matId = 3;
        } else if (bestTooth > 0.5) {
            info.matId = 2;
        } else {
            info.matId = 1;
        }
    } else {
        info.isGround = true;
        info.matId = 0;
    }

    return dMin;
}

float mapDist(vec3 p, float openAmt, float breath, float baseSwirl) {
    HitInfo dummy;
    return mapScene(p, openAmt, breath, baseSwirl, dummy);
}

// -----------------------------------------------------------------------------
// Raymarching, Tetrahedral Normals & Clearance-to-Travel Soft Shadows
// -----------------------------------------------------------------------------
HitInfo raymarchScene(vec3 ro, vec3 rd, float openAmt, float breath, float baseSwirl) {
    HitInfo info;
    info.hit = false;
    info.t = 0.0;
    info.isGround = false;
    info.matId = 0;

    float t = 0.05;
    const float tMax = 14.0;
    const float hitEps = 0.00075;
    float prevT = t;

    for (int i = 0; i < 140; i++) {
        vec3 p = ro + rd * t;
        float d = mapDist(p, openAmt, breath, baseSwirl);

        if (d < 0.0) {
            float lo = prevT;
            float hi = t;
            for (int b = 0; b < 5; b++) {
                float mid = 0.5 * (lo + hi);
                float dm = mapDist(ro + rd * mid, openAmt, breath, baseSwirl);
                if (dm < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            mapScene(ro + rd * t, openAmt, breath, baseSwirl, info);
            info.hit = true;
            info.t = t;
            return info;
        }

        if (d < hitEps) {
            mapScene(p, openAmt, breath, baseSwirl, info);
            info.hit = true;
            info.t = t;
            return info;
        }

        if (t > tMax) break;

        prevT = t;
        float stepSize = max(d * 0.44, 0.00032);
        t += stepSize;
    }
    return info;
}

// Unit-sign tetrahedral SDF normals (Inigo Quilez)
vec3 calcNormal(vec3 p, float openAmt, float breath, float baseSwirl) {
    const float h = 0.00085;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * h, openAmt, breath, baseSwirl) +
        k.yyx * mapDist(p + k.yyx * h, openAmt, breath, baseSwirl) +
        k.yxy * mapDist(p + k.yxy * h, openAmt, breath, baseSwirl) +
        k.xxx * mapDist(p + k.xxx * h, openAmt, breath, baseSwirl)
    );
}

// Clearance-to-travel soft shadow (res = min(res, k*h/t)), no ph banding
float calcSoftShadow(vec3 p, vec3 N, vec3 L, float k, float openAmt, float breath, float baseSwirl) {
    vec3 ro = p + N * 0.014;
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + L * t, openAmt, breath, baseSwirl);
        if (h < 0.0006) return 0.0;
        res = min(res, k * h / t);
        t += max(h * 0.65, 0.015);
        if (t > 3.6) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 N, float openAmt, float breath, float baseSwirl) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.018 + 0.065 * float(i);
        float d = mapDist(p + N * h, openAmt, breath, baseSwirl);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 1.75 * occ, 0.14, 1.0);
}

// -----------------------------------------------------------------------------
// PBR Lighting, Epicuticular Wax Bloom, Beer-Lambert SSS & Alpine Atmosphere
// -----------------------------------------------------------------------------
float D_GGX(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / max(PI * denom * denom, 1e-6);
}

float G_SmithGGX(float ndv, float ndl, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    float gv = ndv / max(ndv * (1.0 - k) + k, 1e-5);
    float gl = ndl / max(ndl * (1.0 - k) + k, 1e-5);
    return gv * gl;
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
    float x = sat(1.0 - cosTheta);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 alpineSkyEnv(vec3 rd, int lightMode) {
    if (lightMode == 1) {
        float h = sat(rd.y * 0.5 + 0.5);
        return mix(vec3(0.18), vec3(0.32), h);
    }
    float y = sat(rd.y * 0.85 + 0.15);
    vec3 horizon = vec3(0.45, 0.44, 0.41);
    vec3 zenith  = vec3(0.18, 0.26, 0.37);
    if (lightMode == 2) {
        horizon = vec3(0.48, 0.37, 0.29);
        zenith  = vec3(0.15, 0.21, 0.33);
    } else if (lightMode == 3) {
        horizon = vec3(0.42, 0.35, 0.28);
        zenith  = vec3(0.13, 0.18, 0.28);
    }
    vec3 sky = mix(horizon, zenith, pow(max(y, 1e-6), 0.72));
    float mist = exp(-abs(rd.y) * 9.5) * 0.10;
    return sky + vec3(0.42, 0.39, 0.35) * mist;
}

vec3 shadeScene(
    vec3 p, vec3 N, vec3 V, HitInfo info,
    float openAmt, float breath, float baseSwirl
) {
    bool isGray = (uLightMode == 1);

    vec3 Lkey = normalize(vec3(-0.62, 0.72, 0.48));
    vec3 sunCol = vec3(3.15, 2.95, 2.65);
    vec3 skyFillCol = vec3(0.36, 0.46, 0.60);
    vec3 groundBounceCol = vec3(0.24, 0.21, 0.18);

    if (uLightMode == 1) {
        Lkey = normalize(vec3(-0.55, 0.75, 0.50));
        sunCol = vec3(2.85);
        skyFillCol = vec3(0.46);
        groundBounceCol = vec3(0.24);
    } else if (uLightMode == 2) {
        Lkey = normalize(vec3(-0.88, 0.24, 0.41));
        sunCol = vec3(3.55, 2.75, 2.05);
        skyFillCol = vec3(0.30, 0.40, 0.56);
        groundBounceCol = vec3(0.22, 0.19, 0.16);
    } else if (uLightMode == 3) {
        Lkey = normalize(vec3(0.24, 0.30, -0.92));
        sunCol = vec3(3.70, 2.85, 1.95);
        skyFillCol = vec3(0.34, 0.42, 0.54);
        groundBounceCol = vec3(0.25, 0.21, 0.17);
    }

    vec3 Lfill = normalize(vec3(0.55, 0.65, -0.45));
    float ao = calcAO(p, N, openAmt, breath, baseSwirl);
    float sh = calcSoftShadow(p, N, Lkey, 12.0, openAmt, breath, baseSwirl);

    vec3 albedo;
    float rough;
    vec3 F0 = vec3(0.032);
    float waxWeight = 0.0;
    float sssWeight = 0.0;
    vec3 sssTint = vec3(0.40, 0.76, 0.24);

    if (info.isGround) {
        // Dark warm-charcoal Drakensberg basalt scree & slate chips with volcanic grit
        vec3 sLarge = screeStones(p.xz * 1.9 + vec2(3.1, 7.4));
        vec3 sMed   = screeStones(p.xz * 4.4 - vec2(4.7, 1.9));
        float grain = fbm2(p.xz * 14.5);
        float micro = noise2(p.xz * 42.0);

        vec3 gritSoil   = vec3(0.068, 0.064, 0.060);
        vec3 basaltDark = vec3(0.082, 0.084, 0.090);
        vec3 basaltWarm = vec3(0.145, 0.136, 0.126);
        vec3 slateBlue  = vec3(0.105, 0.115, 0.128);

        float stoneMask = smoothstep(0.02, 0.14, max(sLarge.x, sMed.x * 0.85));
        vec3 stoneCol = mix(basaltDark, basaltWarm, sLarge.z * 0.65 + sMed.z * 0.35);
        stoneCol = mix(stoneCol, slateBlue, smoothstep(0.45, 0.88, sMed.z) * 0.45);
        stoneCol *= (0.78 + 0.44 * grain) * (0.90 + 0.20 * micro);

        albedo = mix(gritSoil * (0.75 + 0.50 * grain), stoneCol, stoneMask);
        rough = mix(0.92, 0.66, stoneMask * (0.4 + 0.6 * sLarge.z));
        F0 = vec3(0.038);
    } else {
        // Botanical Aloe polyphylla succulent surface
        float u = info.rankU;
        float s = info.sCoord;
        float lh = info.leafHash;

        float waxNoise = fbm2(p.xz * 15.0 + vec2(lh * 19.7, s * 6.5));
        float fineEpidermis = noise3(p * 48.0);
        // Subtle longitudinal succulent vascular striae along each blade
        float striae = 0.5 + 0.5 * sin(info.uLat * 22.0 + fbm2(vec2(s * 7.0, lh * 13.0)) * 3.2);
        float waxRub = smoothstep(0.24, 0.80, waxNoise + 0.14 * (lh - 0.5))
                     * (1.0 - 0.55 * info.keelMask) * (1.0 - info.spineMask);

        // Richer emerald/glaucous-sage gradient with subtle per-leaf organic hue variation
        vec3 meristemChartreuse = vec3(0.28, 0.48, 0.11);
        vec3 glaucousEmerald    = vec3(0.095, 0.26, 0.145) * mix(0.92, 1.08, lh);
        vec3 glaucousSageBlue   = vec3(0.125, 0.29, 0.245) * mix(0.94, 1.08, 1.0 - lh);
        vec3 basalSheath        = vec3(0.52, 0.60, 0.32);

        vec3 bladeBase = mix(meristemChartreuse, glaucousEmerald, smoothstep(0.06, 0.44, u));
        bladeBase = mix(bladeBase, glaucousSageBlue, smoothstep(0.24, 0.82, s) * smoothstep(0.18, 0.72, u));
        bladeBase *= mix(0.95, 1.05, striae);

        // Pale fleshy basal sheath revealed when uOpen splays the rosette
        float sheathZone = (1.0 - smoothstep(0.03, 0.22, s)) * (0.45 + 0.55 * openAmt);
        bladeBase = mix(bladeBase, basalSheath, sheathZone * 0.78);

        // Powdery epicuticular wax bloom mottling + subtle russet-bronze tip blush
        bladeBase = mix(bladeBase, vec3(0.22, 0.38, 0.35), waxRub * 0.44);
        float tipBlush = smoothstep(0.81 + 0.03 * (lh - 0.5), 0.94, s) * (1.0 - info.spineMask);
        bladeBase = mix(bladeBase, vec3(0.24, 0.14, 0.08), tipBlush * 0.62);

        // Varied cartilaginous rim & ivory-to-horn-amber marginal/keel teeth
        vec3 marginCartilage = mix(vec3(0.54, 0.58, 0.42), vec3(0.66, 0.64, 0.46), info.toothTone);
        vec3 toothIvory      = mix(vec3(0.80, 0.77, 0.60), vec3(0.64, 0.48, 0.26), info.toothTone);
        bladeBase = mix(bladeBase, marginCartilage, info.edgeMask * 0.62);
        bladeBase = mix(bladeBase, toothIvory, info.toothMask);

        // Glossy dark mahogany-obsidian apical spine
        vec3 spineDark = vec3(0.048, 0.022, 0.014);
        albedo = mix(bladeBase, spineDark, info.spineMask);

        rough = mix(0.45, 0.57, waxRub) - 0.08 * info.keelMask + 0.04 * fineEpidermis + 0.02 * (striae - 0.5);
        rough = mix(rough, 0.32, info.toothMask);
        rough = mix(rough, 0.19, info.spineMask);
        rough = clamp(rough, 0.16, 0.72);

        F0 = mix(vec3(0.032), vec3(0.050), info.spineMask);
        waxWeight = (1.0 - info.spineMask) * (1.0 - 0.75 * info.toothMask) * (0.45 + 0.55 * waxRub);
        sssWeight = (1.0 - info.spineMask) * mix(0.30, 0.95, max(info.edgeMask, 1.0 - smoothstep(0.0, 0.38, u)));
        sssTint   = mix(vec3(0.32, 0.76, 0.22), vec3(0.62, 0.86, 0.28), 1.0 - u);
    }

    if (isGray) {
        albedo = info.isGround ? vec3(0.42) : vec3(0.52);
        rough = info.isGround ? 0.78 : 0.48;
        waxWeight = 0.0;
        sssWeight = 0.0;
        F0 = vec3(0.035);
    }

    float ndv = max(dot(N, V), 1e-4);
    float ndl = max(dot(N, Lkey), 0.0);
    vec3 H = normalize(Lkey + V);
    float ndh = max(dot(N, H), 0.0);
    float vdh = max(dot(V, H), 0.0);

    vec3 F = fresnelSchlick(vdh, F0);
    float D = D_GGX(ndh, rough);
    float G = G_SmithGGX(ndv, ndl, rough);
    vec3 spec = (D * G * F) / max(4.0 * ndv * ndl, 1e-4);
    vec3 kD = (vec3(1.0) - F);

    vec3 col = (kD * albedo / PI + spec) * sunCol * ndl * sh;

    // Secondary cool sky fill
    float ndlFill = max(dot(N, Lfill), 0.0);
    vec3 Hfill = normalize(Lfill + V);
    vec3 Ffill = fresnelSchlick(max(dot(V, Hfill), 0.0), F0);
    float Dfill = D_GGX(max(dot(N, Hfill), 0.0), max(rough, 0.35));
    col += (albedo / PI + 0.35 * Dfill * Ffill) * skyFillCol * 0.55 * ndlFill * ao;

    // Hemisphere ambient
    float hemi = 0.5 + 0.5 * N.y;
    vec3 ambLight = mix(groundBounceCol, skyFillCol * 0.72, hemi);
    col += albedo * ambLight * ao;

    // Powdery epicuticular wax Fresnel sheen
    if (!isGray && waxWeight > 0.001) {
        float fres = pow(max(1.0 - ndv, 0.0), 2.8);
        float wrapSun = sat(dot(N, Lkey) * 0.45 + 0.55);
        vec3 waxCol = mix(vec3(0.32, 0.50, 0.47), vec3(0.54, 0.66, 0.63), wrapSun);
        col += waxCol * fres * waxWeight * (0.28 + 0.24 * ao) * (0.35 + 0.65 * sh);
    }

    // Beer-Lambert succulent subsurface scattering
    if (!isGray && sssWeight > 0.001) {
        float backScatter = pow(max(dot(V, -Lkey), 0.0), 3.0);
        float wrapLight   = sat(dot(-N, Lkey) * 0.5 + 0.5);
        float pathLen     = mix(1.45, 0.28, info.edgeMask) * mix(0.65, 1.15, info.rankU);
        vec3  sigma       = vec3(2.4, 0.65, 2.8);
        vec3  trans       = exp(-sigma * pathLen);
        float sssIntensity = (0.35 * wrapLight + 1.55 * backScatter) * sssWeight;
        if (uLightMode == 3) sssIntensity *= 2.05;
        col += sssTint * trans * sunCol * sssIntensity * (0.25 + 0.75 * ao);
    }

    vec3 R = reflect(-V, N);
    vec3 envRefl = alpineSkyEnv(R, uLightMode);
    vec3 Fenv = fresnelSchlick(ndv, F0);
    col += envRefl * Fenv * (1.0 - rough * 0.72) * ao * 0.40;

    if (!info.isGround && !isGray) {
        float underBounce = sat(-N.y * 0.6 + 0.4) * smoothstep(0.45, 0.04, p.y);
        col += albedo * groundBounceCol * underBounce * 0.45 * ao;
    }

    return col;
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
// Main Entrypoint
// -----------------------------------------------------------------------------
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;

    float openAmt = sat(uOpen);
    float phase = fract(uTime / 3.0 - 0.2);
    float breath = cos(TAU * phase);
    float baseSwirl = 0.035 * sin(TAU * phase);
    float camSway = 0.11 * sin(TAU * (phase - 0.2));

    // Hero framing (~49 deg oblique-overhead): captures full 5-arm rosette with basalt scree margin
    vec3 target = vec3(0.0, 0.16, 0.0);
    float camDist = 3.55;
    float camElev = 0.86; // radians (~49.3 deg)
    float baseAz  = 0.36 + camSway;
    float focal   = 2.02;

    if (uCamMode == 1) {
        // ~2.5x Macro centered squarely into the swirling 5-arm vortex heart
        target  = vec3(0.0, 0.21, 0.0);
        camDist = 1.42;
        camElev = 0.98; // ~56 deg into central vortex
        baseAz  = 0.38 + 0.5 * camSway;
        focal   = 2.15;
    }

    float ch = cos(camElev);
    float sh = sin(camElev);
    vec3 ro = target + vec3(
        sin(baseAz) * ch * camDist,
        sh * camDist,
        cos(baseAz) * ch * camDist
    );

    vec3 ww = normalize(target - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    vec3 col = alpineSkyEnv(rd, uLightMode);

    HitInfo hit = raymarchScene(ro, rd, openAmt, breath, baseSwirl);
    if (hit.hit) {
        vec3 p = ro + rd * hit.t;
        vec3 N = calcNormal(p, openAmt, breath, baseSwirl);
        col = shadeScene(p, N, -rd, hit, openAmt, breath, baseSwirl);

        float fog = 1.0 - exp(-max(hit.t - 4.0, 0.0) * 0.14);
        col = mix(col, alpineSkyEnv(rd, uLightMode), sat(fog));
    }

    float vig = 1.0 - 0.10 * dot(uv, uv);
    col *= vig;

    col = acesToneMap(col * 1.04);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float luma = dot(col, vec3(0.299, 0.587, 0.114));
        col = vec3(luma);
    }

    fragColor = vec4(col, 1.0);
}
