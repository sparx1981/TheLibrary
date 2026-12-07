#version 300 es
// Needle felt barbed entanglement — a triangular brushed-steel felting needle
// with angled edge barbs plunging into a lofted cinnamon merino roving tuft atop
// a heather-cream compacted felt mat, with a front cutaway revealing vertical
// entangled fibre columns dragged down by the barbs.
// uOpen (0..1): withdraws the barbed needle higher to expose the caught wool barbs.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

const vec2 NEEDLE_XZ = vec2(0.0, 0.16);
const float CUT_Z    = 0.255;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

// Hash without sine (David Hoskins)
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

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0,0,0));
    float n100 = hash13(i + vec3(1,0,0));
    float n010 = hash13(i + vec3(0,1,0));
    float n110 = hash13(i + vec3(1,1,0));
    float n001 = hash13(i + vec3(0,0,1));
    float n101 = hash13(i + vec3(1,0,1));
    float n011 = hash13(i + vec3(0,1,1));
    float n111 = hash13(i + vec3(1,1,1));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm3(vec3 p) {
    float s = 0.0, a = 0.52;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise3(p);
        p = p * 2.03 + vec3(11.7, -8.3, 6.1);
        a *= 0.48;
    }
    return s;
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float loopPhase() { return fract(uTime / 3.0); }

// Needle vertical plunge offset (seamless 3.0s reciprocating felting stroke)
float needleLift(float ph, float openAmt) {
    return 0.095 * sin(TAU * ph) + 0.14 * openAmt;
}

// Local coordinates aligned to the slightly tilted triangular felting needle
vec3 toNeedleLocal(vec3 p, float lift) {
    vec3 q = p - vec3(NEEDLE_XZ.x, 0.13 + lift, NEEDLE_XZ.y);
    // Gentle 5-degree craft tilt so all three beveled triangular edges catch light
    q.xy = rot2(0.085) * q.xy;
    // Rotate blade around Y so one sharp barbed edge faces right toward the macro camera!
    q.xz = rot2(0.42) * q.xz;
    return q;
}

// Equilateral triangle 2D SDF (Inigo Quilez)
float sdEqTriangle2D(vec2 p, float r) {
    const float k = 1.7320508;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) * 0.5;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

// Triangular barbed steel felting needle SDF
float evalNeedle(vec3 p, float lift, out float barbFactor) {
    barbFactor = 0.0;
    vec3 q = toNeedleLocal(p, lift);

    // Quick bounding cylinder prune
    float rXZ = length(q.xz);
    if (rXZ > 0.16) return rXZ - 0.08;

    // Height q.y = 0 at sharp tip, 0..0.78 precision equilateral-triangular barbed blade,
    // 0.78..0.98 tapered cylindrical shoulder, 0.98..1.90 polished round tool-steel shank
    float tipTaper = smoothstep(0.0, 0.16, q.y);
    float bladeR = mix(0.0025, 0.036, tipTaper) * (1.0 + 0.07 * smoothstep(0.16, 0.78, q.y));

    float dTri = sdEqTriangle2D(q.xz, bladeR * 0.90) - 0.0028;
    float shankR = mix(0.035, 0.049, smoothstep(0.76, 0.98, q.y));
    float dShank = rXZ - shankR;
    float blendShank = smoothstep(0.76, 0.94, q.y);
    float dBody = mix(dTri, dShank, blendShank);

    float dCapBot = -q.y;
    float dCapTop = q.y - 1.90;
    dBody = max(dBody, max(dCapBot, dCapTop));

    // Carve 4 precision-stamped, fine angled downward-facing micro-barbs along each of the 3 sharp edges!
    if (q.y > 0.11 && q.y < 0.72 && rXZ < 0.08) {
        const vec2 edgeDirs[3] = vec2[3](
            vec2( 0.0,       1.0),
            vec2(-0.866025, -0.5),
            vec2( 0.866025, -0.5)
        );
        for (int e = 0; e < 3; e++) {
            vec2 dir = edgeDirs[e];
            vec2 perp = vec2(-dir.y, dir.x);
            float along = dot(q.xz, dir);
            float side  = abs(dot(q.xz, perp));
            if (along < 0.012 || side > 0.030) continue;

            float yOff = 0.16 + float(e) * 0.036;
            float spacing = 0.125;
            float idx = clamp(floor((q.y - yOff) / spacing + 0.5), 0.0, 3.0);
            float yb = yOff + idx * spacing;

            float dy = q.y - yb;
            float rEdge = bladeR * 1.03;
            // Fine machined precision barb undercut (compact, crisp hook notch)
            float upperCut = -(along - (rEdge - 0.014)) * 0.56 + (dy - 0.004) * 0.83;
            float lowerCut = -(along - (rEdge - 0.011)) * 0.80 - (dy + 0.011) * 0.60;
            float dNotch = max(max(upperCut, lowerCut), side - 0.017);
            if (-dNotch > dBody - 0.003) {
                barbFactor = max(barbFactor, smoothstep(0.006, -0.003, dNotch));
            }
            dBody = smax(dBody, -dNotch, 0.0014);
        }
    }

    return dBody;
}

// Evaluate needle-punch dimple indentation on the wool surface & cutaway channel
float punchDimpleField(vec2 xz, float lift) {
    // Active hero punch channel directly around the needle
    float dHero = length(xz - NEEDLE_XZ);
    float activeDepth = (0.095 - 0.14 * lift) * exp(-sq(dHero / 0.125));
    // 3 previous completed needle punch craters visible across the top surface & cutaway
    float d1 = length(xz - vec2(-0.34, 0.18));
    float d2 = length(xz - vec2( 0.30, 0.20));
    float d3 = length(xz - vec2(-0.18, -0.22));
    float prevDimples = 0.042 * exp(-sq(d1 / 0.085))
                      + 0.046 * exp(-sq(d2 / 0.090))
                      + 0.036 * exp(-sq(d3 / 0.095));
    return activeDepth + prevDimples;
}

// 3D tangled wool fibre mix factor: 0 = heather cream base felt, 1 = terracotta/cinnamon roving
// Models the physical mechanism: needle barbs drag surface cinnamon wool vertically downward
// into gnarled root-columns inside the cream base!
float woolDyeMix(vec3 p, float lift) {
    float rovingRad = length((p.xz - vec2(0.0, 0.06)) * vec2(1.0, 1.12));
    float topBoundary = 0.31 + 0.035 * fbm3(p * 4.5) - 0.045 * smoothstep(0.28, 0.68, rovingRad);

    // Dragged vertical fibre columns pulled downward by the barbed needle!
    // Hero active punch column + 2 earlier punch columns sliced right through the front cutaway!
    float warp = (fbm3(p * 11.0) - 0.5) * 0.055;
    float dHero = length(p.xz - NEEDLE_XZ) + warp;
    float dPrev1 = length(p.xz - vec2(-0.34, 0.18)) + warp * 0.9;
    float dPrev2 = length(p.xz - vec2( 0.30, 0.20)) + warp * 0.9;

    // Vertical downward pull depth of cinnamon fibres inside each punch column
    float pullHero  = (0.28 - 0.24 * lift) * exp(-sq(max(dHero, 0.0) / 0.088));
    float pullPrev1 = 0.23 * exp(-sq(max(dPrev1, 0.0) / 0.072));
    float pullPrev2 = 0.24 * exp(-sq(max(dPrev2, 0.0) / 0.076));
    float totalPull = max(pullHero, max(pullPrev1, pullPrev2));

    // Fine vertical streaky fibre tendrils dragged down along each punch column
    float wispH = 0.038 * (vnoise3(p * vec3(28.0, 9.0, 28.0)) - 0.5);
    float wispV = 0.062 * (vnoise3(p * vec3(46.0, 4.5, 46.0)) - 0.5);
    float vertZone = sat(totalPull * 4.5);
    float wisp = mix(wispH, wispV, vertZone);
    float rovingMask = 1.0 - smoothstep(0.46, 0.74, rovingRad + (fbm3(p * 5.0) - 0.5) * 0.14);
    float heightMask = smoothstep(topBoundary - totalPull - 0.016 + wisp, topBoundary - totalPull + 0.016 + wisp, p.y);
    return sat(heightMask * rovingMask);
}

// Compacted heather-cream felt mat + lofty cinnamon wool roving tuft SDF
float evalFeltBody(vec3 p, float lift) {
    // Quick bounding box
    vec3 rel = p - vec3(0.0, 0.28, -0.24);
    float lb = length(max(abs(rel) - vec3(1.04, 0.36, 0.62), 0.0));
    if (lb > 0.06) return lb + 0.01;

    float dimple = punchDimpleField(p.xz, lift);
    float nMacro = fbm3(p * 3.8);
    float nFibre = fbm3(p * 15.0 + vec3(nMacro * 1.4));

    // 1. Lower compacted wool felt mat (rectangular specimen sliced cleanly at z = CUT_Z)
    float matTop = 0.32 + 0.022 * (nMacro - 0.5) - dimple * 0.65;
    vec3 matCenter = vec3(0.0, matTop * 0.5, -0.25);
    vec3 matHalf   = vec3(0.84, matTop * 0.5, 0.505);
    float dMat = sdRoundBox(p - matCenter, matHalf, 0.036);
    float dCut = (p.z - CUT_Z) - 0.009 * (nFibre - 0.5);
    dMat = smax(dMat, dCut, 0.016);

    // 2. Lofty unspun merino roving pillow resting atop the felt mat (exact ellipsoid bound, Inigo Quilez)
    vec3 rP = p - vec3(0.0, 0.31 - dimple * 0.92, 0.04);
    vec3 rad = vec3(0.60, 0.165, 0.43);
    float k0 = length(rP / rad);
    float k1 = length(rP / (rad * rad));
    float dRov = (k1 > 1e-5) ? (k0 * (k0 - 1.0) / k1) : -0.16;
    dRov -= 0.026 * (nMacro - 0.5) + 0.012 * (nFibre - 0.5);
    dRov = smax(dRov, dCut + 0.004, 0.018);

    float dWool = smin(dMat, dRov, 0.085);

    // Carve a crisp narrow punch bore right around the plunging needle blade
    vec3 qN = toNeedleLocal(p, lift);
    float rN = length(qN.xz);
    float funnelR = 0.046 + 0.052 * smoothstep(0.14, 0.42, p.y);
    float dChannel = -(rN - funnelR * smoothstep(-0.02, 0.16, qN.y));
    dWool = smax(dWool, dChannel, 0.024);

    // Tactile wispy surface felt relief
    dWool -= 0.007 * (nFibre - 0.5);
    return dWool;
}

// Explicit 3D hero wool filaments caught cleanly in the needle's angled barbs & pulled taut into the crater!
float evalHeroStrands(vec3 p, float lift, out int strandColor, out vec3 strandTan) {
    strandColor = 2;
    strandTan = vec3(0.0, 1.0, 0.0);

    vec3 c = vec3(NEEDLE_XZ.x, 0.36, NEEDLE_XZ.y);
    float lb = length(p - c) - 0.56;
    if (lb > 0.05) return lb + 0.01;

    float bestD = 1e5;
    vec3 qN = toNeedleLocal(p, lift);

    // 14 organic, closely hugging wispy wool filaments:
    // 10 caught directly in the lower & mid steel barbs and curving tightly down into the punch funnel
    // (no stiff high guy-wires!), plus 4 curling roving wisps hugging the crater rim!
    for (int i = 0; i < 14; i++) {
        float fi = float(i);
        float seed = hash12(vec2(fi, 31.7));
        float seed2 = hash12(vec2(fi, 73.1));

        vec3 P0, P1, P2;
        if (i < 10) {
            float edgeIdx = mod(fi, 3.0);
            // Keep caught fibres strictly on lower & mid barbs inside/just above the punch crater!
            float tier = (i < 6) ? floor(fi / 3.0) : (0.5 + 0.5 * mod(fi, 2.0));
            float ang = (edgeIdx == 0.0 ? 1.5708 : (edgeIdx == 1.0 ? 3.6652 : 5.7596));
            float yb = 0.16 + edgeIdx * 0.036 + tier * 0.125 + (seed2 - 0.5) * 0.008;
            // Anchor A: seated snugly inside the precision barb undercut notch
            P0 = vec3(cos(ang) * 0.031, yb + 0.001, sin(ang) * 0.031);

            // Anchor B: rooted tightly into the nearby crater wall & roving lip
            float outAng = ang + (seed - 0.5) * 1.45;
            float outRad = 0.085 + 0.115 * seed2;
            vec3 pRovWorld = vec3(
                NEEDLE_XZ.x + cos(outAng) * outRad,
                0.28 + 0.065 * hash12(vec2(fi, 7.1)) + 0.02 * tier,
                min(NEEDLE_XZ.y + sin(outAng) * outRad, CUT_Z - 0.025)
            );
            P2 = toNeedleLocal(pRovWorld, lift);

            // Soft S-bow curling organically around the needle shaft rather than straight wire!
            vec3 perpDir = vec3(-sin(outAng), 0.0, cos(outAng));
            P1 = mix(P0, P2, 0.42)
               + vec3(cos(outAng) * 0.030, -0.012 + 0.028 * seed, sin(outAng) * 0.030)
               + perpDir * ((seed - 0.5) * 0.065);
        } else {
            // 4 delicate stray merino curls draping naturally across the roving crater lip
            float a0 = (fi - 10.0) * 1.55 + 0.45;
            vec3 w0 = vec3(NEEDLE_XZ.x + cos(a0) * 0.10, 0.34 + 0.03 * seed, min(NEEDLE_XZ.y + sin(a0) * 0.10, CUT_Z - 0.025));
            vec3 w2 = vec3(NEEDLE_XZ.x + cos(a0 + 0.85) * 0.28, 0.32 + 0.04 * seed2, min(NEEDLE_XZ.y + sin(a0 + 0.85) * 0.28, CUT_Z - 0.03));
            vec3 w1 = mix(w0, w2, 0.5) + vec3(0.0, 0.032 + 0.018 * seed, 0.0);
            P0 = toNeedleLocal(w0, lift);
            P1 = toNeedleLocal(w1, lift);
            P2 = toNeedleLocal(w2, lift);
        }

        // 4-segment tapered smooth wool filament along quadratic Bezier P0 -> P1 -> P2
        vec3 prev = P0;
        for (int s = 1; s <= 4; s++) {
            float u = float(s) * 0.25;
            float omt = 1.0 - u;
            vec3 curr = omt * omt * P0 + 2.0 * omt * u * P1 + u * u * P2;
            vec3 ba = curr - prev;
            float tSeg = sat(dot(qN - prev, ba) / max(dot(ba, ba), 1e-6));
            float uGlob = (float(s - 1) + tSeg) * 0.25;
            // Taper delicately toward the barb hook tip so strands read as fine wool locks!
            float rStrand = mix(0.0026, 0.0048, uGlob) * (0.85 + 0.30 * seed);
            float ds = length(qN - (prev + ba * tSeg)) - rStrand;
            if (ds < bestD) {
                bestD = ds;
                strandColor = (i % 4 == 3) ? 1 : 2;
                strandTan = safeNorm(ba);
            }
            prev = curr;
        }
    }

    return bestD;
}

struct FeltHit {
    float d;
    int matId;     // 1 = wool felt body, 2 = steel felting needle, 3 = snagged cinnamon strand, 4 = snagged cream strand
    float barbAmt;
    vec3 strandTan;
};

FeltHit mapHero(vec3 p) {
    FeltHit h;
    h.d = FAR;
    h.matId = 0;
    h.barbAmt = 0.0;
    h.strandTan = vec3(0.0, 1.0, 0.0);

    // Quick AABB around felt block + tall steel needle
    vec3 bMin = vec3(-1.02, 0.00, -0.86);
    vec3 bMax = vec3( 1.02, 2.20,  0.42);
    vec3 bd = max(bMin - p, max(p - bMax, vec3(0.0)));
    float boxLB = length(bd);
    if (boxLB > 0.08) {
        h.d = boxLB + 0.01;
        return h;
    }

    float ph = loopPhase();
    float lift = needleLift(ph, sat(uOpen));

    // 1. Triangular barbed steel needle
    float barb = 0.0;
    float dNeedle = evalNeedle(p, lift, barb);
    if (dNeedle < h.d) {
        h.d = dNeedle;
        h.matId = 2;
        h.barbAmt = barb;
    }

    // 2. Compacted felt block + lofty merino roving
    float dFelt = evalFeltBody(p, lift);
    if (dFelt < h.d) {
        h.d = dFelt;
        h.matId = 1;
        h.barbAmt = 0.0;
    }

    // 3. Explicit 3D wool filaments caught in the needle's barbs
    int sCol = 2;
    vec3 sTan = vec3(0.0, 1.0, 0.0);
    float dStrand = evalHeroStrands(p, lift, sCol, sTan);
    if (dStrand < h.d) {
        h.d = dStrand;
        h.matId = (sCol == 1) ? 4 : 3;
        h.strandTan = sTan;
    }

    h.d *= 0.86;
    return h;
}

float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

float traceHero(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    float tPrev = t;
    const float hitEps = 0.00065;
    for (int i = 0; i < 185; i++) {
        if (t > tMax) break;
        vec3 p = ro + rd * t;
        float d = mapDist(p);
        if (d < hitEps) {
            if (d < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                return 0.5 * (a + b);
            }
            return t;
        }
        tPrev = t;
        t += max(d * 0.82, 0.00028);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.018;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 1.8 || t > 3.2) break;
        float h = mapDist(p);
        if (h < 0.00045) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.010, 0.12);
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.010 + 0.026 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 3.6 * occ);
}

void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir  = safeNorm(vec3(-0.55, 0.72, 0.62));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(0.75, 0.45, 0.35));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(0.18, 0.42, -0.88));
        rimCol  = vec3(0.32);
    } else if (mode == 2) {
        keyDir  = safeNorm(vec3(-0.92, 0.22, 0.32));
        keyCol  = vec3(1.98, 1.66, 1.26);
        fillDir = safeNorm(vec3(0.68, 0.50, 0.42));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(0.32, 0.36, -0.86));
        rimCol  = vec3(0.40, 0.46, 0.56);
    } else if (mode == 3) {
        keyDir  = safeNorm(vec3(0.18, 0.44, -0.88));
        keyCol  = vec3(1.90, 1.58, 1.24);
        fillDir = safeNorm(vec3(-0.55, 0.58, 0.58));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(-0.30, 0.28, -0.90));
        rimCol  = vec3(0.86, 0.68, 0.48);
    } else {
        keyDir  = safeNorm(vec3(-0.54, 0.74, 0.58));
        keyCol  = vec3(1.30, 1.23, 1.14);
        fillDir = safeNorm(vec3(0.74, 0.48, 0.34));
        fillCol = vec3(0.26, 0.32, 0.40);
        rimDir  = safeNorm(vec3(0.22, 0.42, -0.88));
        rimCol  = vec3(0.50, 0.45, 0.40);
    }
}

// Multi-orientation 3D matted non-woven wool fibre field!
// Returns (fibreDensity 0..1, local tangent gradient perturbation)
void evalMattedFibres(vec3 p, float vertFlow, out float fibreVal, out vec3 gradPerturb) {
    // 4 distinct tangled 3D strand orientations (3 horizontal/oblique + 1 vertical dragged flow!)
    vec3 w = vec3(
        vnoise3(p * 14.0) - 0.5,
        vnoise3(p * 14.0 + 7.3) - 0.5,
        vnoise3(p * 14.0 + 19.1) - 0.5
    ) * 0.14;
    vec3 pw = p + w;

    // Strand family 1: mostly along X
    float s1 = 1.0 - abs(vnoise3(pw * vec3(12.0, 68.0, 68.0)) * 2.0 - 1.0);
    // Strand family 2: rotated 55 deg in XZ
    vec3 p2 = vec3(rot2(0.96) * pw.xz, pw.y).xzy;
    float s2 = 1.0 - abs(vnoise3(p2 * vec3(14.0, 72.0, 72.0) + 13.0) * 2.0 - 1.0);
    // Strand family 3: rotated -48 deg + tilted in Y
    vec3 p3 = vec3(rot2(-0.84) * pw.xz, pw.y).xzy;
    p3.xy = rot2(0.45) * p3.xy;
    float s3 = 1.0 - abs(vnoise3(p3 * vec3(16.0, 78.0, 78.0) + 27.0) * 2.0 - 1.0);
    // Strand family 4: VERTICAL entangled strands dragged down by the barbed needle!
    float s4 = 1.0 - abs(vnoise3(pw * vec3(74.0, 11.0, 74.0) + 41.0) * 2.0 - 1.0);

    float horiz = max(max(s1, s2), s3);
    // High-frequency crisp prickly merino hair micro-filaments for tactile non-woven realism!
    float fineHair1 = pow(max(1.0 - abs(vnoise3(pw * vec3(28.0, 145.0, 145.0)) * 2.0 - 1.0), 1e-4), 1.6);
    float fineHair2 = pow(max(1.0 - abs(vnoise3(p2 * vec3(32.0, 155.0, 155.0) + 17.0) * 2.0 - 1.0), 1e-4), 1.6);
    float fineHair = max(fineHair1, fineHair2);
    float vertHair = pow(max(1.0 - abs(vnoise3(pw * vec3(145.0, 18.0, 145.0) + 29.0) * 2.0 - 1.0), 1e-4), 1.4);

    float tangled = mix(horiz * 0.62 + fineHair * 0.38, max(s4, horiz * 0.58) * 0.62 + vertHair * 0.38, vertFlow);
    fibreVal = sat(tangled);

    // Crisp micro-normal perturbation from crisscrossing hair directions
    gradPerturb = vec3(
        (s1 - s2) * 0.40 + (fineHair1 - fineHair2) * 0.32 + (s4 - 0.5) * 0.44 * vertFlow,
        (s3 - 0.5) * 0.32 * (1.0 - 0.5 * vertFlow),
        (s2 - s3) * 0.40 + (vertHair - 0.5) * 0.36 * vertFlow
    );
}

// Dark charcoal high-density perforated felting foam pad at y = 0
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    // High-density porous charcoal foam cellular micro-texture
    float cell1 = vnoise2(p.xz * 48.0);
    float cell2 = vnoise2(p.xz * 125.0);
    float pore  = smoothstep(0.62, 0.90, cell2);
    vec3 foam = mix(vec3(0.048, 0.050, 0.056), vec3(0.090, 0.094, 0.102), cell1 * 0.65 + (1.0 - pore) * 0.35);
    foam *= (1.0 - 0.28 * pore);
    if (mode == 1) {
        foam = vec3(mix(0.06, 0.11, cell1 * 0.65 + (1.0 - pore) * 0.35) * (1.0 - 0.26 * pore));
    }

    float sh = calcShadow(p + vec3(0.0, 0.006, 0.0), keyDir, 15.0);
    float under = exp(-sq(max(abs(p.x) - 0.86, 0.0) * 6.0) - sq(max(abs(p.z + 0.25) - 0.52, 0.0) * 6.0));
    float padAO = 1.0 - 0.45 * under;

    vec3 n = safeNorm(vec3((cell2 - 0.5) * 0.10, 1.0, (cell1 - 0.5) * 0.10));
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.14) : vec3(0.11, 0.115, 0.125);
    vec3 col = foam * (amb * padAO + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.52);

    float distFade = smoothstep(1.9, 5.8, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.088) : vec3(0.056, 0.059, 0.066);
    return mix(col, horizon, distFade);
}

vec3 shadeHero(vec3 p, vec3 n, vec3 rd, FeltHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.009, keyDir, 14.0);
    float ao = calcAO(p, n);

    // 1. Precision hardened chrome/tool-steel triangular barbed felting needle!
    if (hit.matId == 2) {
        float ph = loopPhase();
        float lift = needleLift(ph, sat(uOpen));
        vec3 q = toNeedleLocal(p, lift);

        // Fine longitudinal precision-ground tool-steel marks along the shaft
        float brush = vnoise2(vec2(atan(q.z, q.x) * 32.0, q.y * 6.0));
        float fineScratch = vnoise2(vec2(atan(q.z, q.x) * 72.0, q.y * 38.0));
        vec3 steel = mix(vec3(0.46, 0.50, 0.56), vec3(0.82, 0.86, 0.92), 0.62 * brush + 0.38 * fineScratch);
        // Dark machined interior of the angled barb undercuts for razor-sharp barb readability
        steel *= (1.0 - 0.46 * hit.barbAmt);
        if (mode == 1) {
            steel = vec3(mix(0.36, 0.70, 0.62 * brush + 0.38 * fineScratch) * (1.0 - 0.46 * hit.barbAmt));
        }

        vec3 nSteel = safeNorm(n + vec3((brush - 0.5) * 0.05, 0.0, (fineScratch - 0.5) * 0.05));
        float ndl = max(dot(nSteel, keyDir), 0.0);
        float ndf = max(dot(nSteel, fillDir), 0.0);
        float ndr = max(dot(nSteel, rimDir), 0.0);

        vec3 hKey  = safeNorm(keyDir + v);
        vec3 hFill = safeNorm(fillDir + v);
        vec3 hRim  = safeNorm(rimDir + v);
        float spK = pow(max(dot(nSteel, hKey), 0.0), 86.0) * sh;
        float spF = pow(max(dot(nSteel, hFill), 0.0), 32.0);
        float spR = pow(max(dot(nSteel, hRim), 0.0), 42.0);

        // High-contrast studio cyclorama softbox bands reflecting off the 3 flat triangular steel faces!
        vec3 refl = reflect(rd, nSteel);
        float darkStudio = smoothstep(-0.35, 0.25, refl.y);
        float softbox1 = smoothstep(0.58, 0.92, dot(refl, safeNorm(vec3(-0.62, 0.48, 0.62))));
        float softbox2 = smoothstep(0.62, 0.94, dot(refl, safeNorm(vec3( 0.72, 0.38, 0.45))));
        float softbox3 = smoothstep(0.68, 0.95, dot(refl, safeNorm(vec3( 0.12, 0.88, -0.35))));
        float envLum = 0.08 + 0.14 * darkStudio + 1.05 * softbox1 + 0.62 * softbox2 + 0.75 * softbox3;
        vec3 envCol = (mode == 1) ? vec3(sat(envLum * 0.82))
                                  : mix(vec3(0.06, 0.07, 0.09), vec3(0.98, 0.96, 0.93), sat(envLum * 0.85));

        float fres = 0.68 + 0.32 * pow(max(1.0 - max(dot(nSteel, v), 0.0), 1e-5), 3.0);
        vec3 col = steel * (0.06 + 0.18 * ndl * sh + 0.09 * ndf) * ao
                 + steel * envCol * fres * 0.78 * (0.28 + 0.72 * ao)
                 + mix(steel, vec3(1.0), 0.35) * (2.25 * spK * keyCol + 0.65 * spF * fillCol + 0.95 * spR * rimCol);
        return col;
    }

    // 2. Non-woven matted wool felt body (matId == 1) & explicit snagged wool filaments (3, 4)
    float ph = loopPhase();
    float lift = needleLift(ph, sat(uOpen));

    float dyeMix;
    if (hit.matId == 3) {
        dyeMix = 1.0;
    } else if (hit.matId == 4) {
        dyeMix = 0.0;
    } else {
        dyeMix = woolDyeMix(p, lift);
    }

    // Determine vertical entanglement zone (near hero needle or prior punch columns!)
    float dHero = length(p.xz - NEEDLE_XZ);
    float dPrev1 = length(p.xz - vec2(-0.34, 0.18));
    float dPrev2 = length(p.xz - vec2( 0.30, 0.20));
    float vertFlow = sat(
        exp(-sq(dHero / 0.10)) +
        0.85 * exp(-sq(dPrev1 / 0.085)) +
        0.85 * exp(-sq(dPrev2 / 0.085))
    );

    float fibVal;
    vec3 fibGrad;
    evalMattedFibres(p, vertFlow, fibVal, fibGrad);

    // Heather flecks inside natural oatmeal wool + rich burnt-cinnamon merino roving
    float heather = vnoise3(p * 36.0);
    float kempFleck = smoothstep(0.76, 0.94, vnoise3(p * 68.0 + 13.7));
    float cloudVar = fbm3(p * 6.5);
    vec3 creamWool = mix(vec3(0.54, 0.48, 0.40), vec3(0.74, 0.68, 0.58), 0.55 * fibVal + 0.45 * cloudVar);
    creamWool *= mix(0.80, 1.06, smoothstep(0.22, 0.78, heather));
    creamWool = mix(creamWool, vec3(0.28, 0.23, 0.18), 0.42 * kempFleck);

    vec3 cinnaWool = mix(vec3(0.38, 0.11, 0.045), vec3(0.68, 0.24, 0.085), 0.62 * fibVal + 0.38 * cloudVar);

    vec3 albedo = mix(creamWool, cinnaWool, dyeMix);
    vec3 sssTint = mix(vec3(0.90, 0.80, 0.62), vec3(0.96, 0.42, 0.16), dyeMix);

    // High-contrast crisp tangled fibre shadows across cutaway & roving
    float microAO = mix(0.52, 1.16, pow(max(fibVal, 1e-4), 0.85));
    albedo *= microAO;

    if (mode == 1) {
        float lv = mix(0.66, 0.26, dyeMix) * mix(0.82, 1.05, heather) * (1.0 - 0.35 * kempFleck) * microAO;
        albedo = vec3(lv);
        sssTint = vec3(0.55);
    }

    vec3 nMicro = safeNorm(n + fibGrad * (hit.matId == 1 ? 0.95 : 0.28));

    // Soft wrapped wool diffuse (matte natural keratin fibres scatter light softly)
    float wrapDiff = sat((dot(nMicro, keyDir) + 0.32) / 1.32);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    // Subtle wool sheen along snagged strands or tangled surface hairs
    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.3);
    float fuzzNoise = 0.68 + 0.62 * vnoise3(p * 55.0);

    vec3 amb = (mode == 1)
        ? vec3(0.13 + 0.08 * n.y)
        : mix(vec3(0.062, 0.056, 0.052), vec3(0.145, 0.150, 0.162), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.12 + 0.88 * sh)
                + fillCol * ndf * 0.58
                + rimCol * ndr * 0.42;

    vec3 col = albedo * (amb + direct) * ao;

    // Prominent fuzzy wool velvet/staple halo (especially luminous on lofted roving & snagged strands!)
    float loftBoost = mix(1.0, 1.45, dyeMix) * (hit.matId >= 3 ? 1.55 : 1.0);
    float fuzzStr = (mode == 3) ? 1.05 : 0.42;
    vec3 fuzzCol = (mode == 1) ? vec3(0.62) : mix(albedo * 1.45, sssTint, 0.52);
    col += fuzzCol * fuzzRim * fuzzNoise * loftBoost * (0.24 + 0.76 * sh) * fuzzStr * keyCol * 0.52;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.38), 2.2) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * 0.48 * loftBoost;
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

vec3 renderSample(vec2 subOff) {
    float ph = loopPhase();
    float sway = 0.028 * sin(TAU * ph);

    vec3 eye, at;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro close-up directly on the triangular steel needle's angled edge
        // barbs snagging cinnamon wool strands and pulling them into the felt crater
        eye   = vec3(0.28 + sway * 0.35, 0.54, 0.92);
        at    = vec3(0.00, 0.37, 0.16);
        focal = 3.25;
    } else {
        // Hero 3/4 macro studio view showing the triangular barbed needle plunging into
        // the cinnamon roving tuft atop the cream felt slab, with the front cutaway
        // exposing vertical dragged fibre columns inside the compacted mat
        eye   = vec3(0.72 + sway, 0.88, 1.72);
        at    = vec3(0.00, 0.32, 0.04);
        focal = 2.45;
    }

    vec3 fwd   = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up    = cross(right, fwd);

    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + subOff) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    float t = traceHero(eye, rd, groundT);

    if (t < 0.0) {
        if (groundT < FAR) {
            return shadeBench(eye + rd * groundT, rd, uLightMode);
        }
        vec3 bg = (uLightMode == 1) ? vec3(0.088) : vec3(0.056, 0.059, 0.066);
        return bg * (0.94 + 0.12 * sat(rd.y + 0.1));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    FeltHit hit = mapHero(p);
    return shadeHero(p, n, rd, hit, uLightMode);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24,  0.18));
    vec3 c1 = renderSample(vec2( 0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);

    vec3 mapped = acesToneMap(lin * 1.04);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
