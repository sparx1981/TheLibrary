#version 300 es
// Tablet-woven turning band — ten 4-strand S/Z-twisted wool warp cords forming
// diagonal herringbone chevrons and a crisp mirror turning-point reversal, with
// live colored warp threads fanning from the fell line through the four corner
// holes of an upright pack of turning birchwood weaving tablets.
// uOpen (0..1): rotates the tablet pack further and fans the warp shed open.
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

const float CORD_PITCH = 0.092;
const float FELL_Z     = 0.20;
const float CARD_Z     = 0.72;
const float TURN_Z     = -0.34;
const float CARD_HALF  = 0.21;
const float HOLE_OFF   = 0.125;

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

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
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
    float a = 0.52;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = rot2(0.54) * p * 2.02 + vec2(11.3, -8.7);
        a *= 0.48;
    }
    return s;
}

// Rounded box SDF (Inigo Quilez)
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float loopPhase() { return fract(uTime / 3.0); }

// Smooth turning angle of the upright wooden tablets around X axis
float tabletTurnAngle(float ph, float openAmt) {
    return 0.42 * sin(TAU * ph) + 0.52 * openAmt;
}

// Smooth mirror-reversal twist profile along the woven band (z < FELL_Z)
// Reversing tablet rotation at TURN_Z (-0.34) and -1.16 creates bold diamond eyes
float bandTwistPhase(float z) {
    // Periodic triangular wave smoothed at turning vertices for authentic reversal points
    float period = 1.48;
    float u = (z - TURN_Z) / period;
    float tri = abs(fract(u + 0.5) - 0.5) * 2.0; // 0 at TURN_Z, 1 at -1.08
    // Smooth turning-eye corners right at the reversal points (authentic untwist eye)
    float s = sqrt(tri * tri + 0.024) - sqrt(0.024);
    return s * 10.6;
}

// Color ID for hole k (0..3) of tablet idx (0..9)
// 1 = woad indigo, 2 = weld gold, 3 = madder crimson, 4 = natural unbleached cream wool
int strandColorId(int idx, int k) {
    // Outer selvedge tablets (0 and 9): sturdy indigo/gold striped borders
    if (idx == 0 || idx == 9) {
        return (k == 0 || k == 2) ? 1 : 2;
    }
    // Inner 8 tablets: symmetric chevron/diamond pattern shifted by 1 hole per card
    int sym = (idx <= 4) ? (idx - 1) : (8 - idx); // 0, 1, 2, 3, 3, 2, 1, 0
    int slot = (k + sym) & 3;
    if (slot == 0) return 3; // madder crimson
    if (slot == 1) return 3; // madder crimson (bold diagonal crimson chevrons)
    if (slot == 2) return 4; // warm natural cream wool
    return 2;                // weld gold accent rib
}

struct BandHit {
    float d;
    int matId;     // 1..4 = wool colors, 5 = birch tablet wood, 6 = weft selvedge, 7 = shuttle wood
    float arc;
    float angle;
    vec3 tangent;
    float idSeed;
    vec3 localP;   // local coordinates for tablet wood grain
};

// Centerline height of the band (gently lifted from bench up to tablet pack)
float bandCenterY(float z) {
    float lift = smoothstep(-0.30, CARD_Z, z);
    return 0.068 + 0.195 * lift + 0.008 * sin(z * 2.5);
}

// Evaluate one 4-strand warp cord (woven section z <= FELL_Z, fanning shed FELL_Z < z < CARD_Z,
// and rear warp threads z > CARD_Z)
BandHit evalWarpCord(vec3 p, int idx, float ph, float openAmt) {
    BandHit best;
    best.d = 1e5;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(0.0, 0.0, 1.0);
    best.idSeed = 0.0;
    best.localP = vec3(0.0);

    float colX = (float(idx) - 4.5) * CORD_PITCH;
    float lx = p.x - colX;
    if (abs(lx) > 0.14) {
        best.d = abs(lx) - 0.07;
        return best;
    }

    // S/Z threading alternation across adjacent cards (mirrored at center for true chevron symmetry!)
    float sSign = (idx <= 4) ? ((mod(float(idx), 2.0) < 0.5) ? 1.0 : -1.0)
                             : ((mod(float(idx), 2.0) < 0.5) ? -1.0 : 1.0);

    float zc = clamp(p.z, -2.35, 1.65);
    float cy = bandCenterY(zc);
    float turnAng = tabletTurnAngle(ph, openAmt);

    // Smooth fan factor: 0 inside woven band (z <= FELL_Z), 1 at tablet plane (z = CARD_Z)
    float shedT = smoothstep(FELL_Z, CARD_Z, zc);
    // Behind tablets (z > CARD_Z), strands converge slowly toward rear loom anchor
    float rearT = smoothstep(CARD_Z, 1.55, zc);

    // Base twist angle at zc
    float baseTwist;
    if (zc <= FELL_Z) {
        baseTwist = sSign * bandTwistPhase(zc) + float(idx) * 0.35;
    } else {
        float fellTwist = sSign * bandTwistPhase(FELL_Z) + float(idx) * 0.35;
        // Blend smoothly into the active tablet's rotation angle at CARD_Z
        float cardAng = turnAng * sSign + 0.25 * PI;
        // Pick nearest equivalent angle so threads never kink at the fell line
        float delta = cardAng - fellTwist;
        delta -= TAU * floor((delta + PI) / TAU);
        baseTwist = fellTwist + delta * shedT;
        // Rear warp continues gently twisting in opposite sense behind the cards
        baseTwist -= sSign * rearT * 1.4;
    }

    // Helix radius around cord centerline:
    // Compact cord in woven band (0.0255), fanning cleanly out to the 4 corner holes at CARD_Z!
    float holeRad = HOLE_OFF * 1.41421356; // diagonal distance to corner hole (0.1768)
    // Stagger hole radial fan cleanly into the tablet plane (Y-Z plane of each upright card!)
    // Wait: each upright card lies in the Y-Z plane (normal along X)!
    // Its 4 holes are at (localY, localZ) = (+-HOLE_OFF, +-HOLE_OFF) rotated by turnAng!
    // That means inside the woven band, the 4 strands spiral in (X, Y); as they approach the
    // upright card, they flatten into X ~ colX and fan into the 4 corner holes in (Y, Z)!
    float bandRadX = mix(0.0245, 0.005, shedT);
    float bandRadY = mix(0.0285, holeRad * 0.92, shedT) * (1.0 - 0.42 * rearT);
    float strandR  = mix(0.0215, 0.0135, shedT);

    // Slight woven weft-beat compression ripple in woven section
    float beatWave = (zc <= FELL_Z) ? (0.003 * cos((zc - FELL_Z) * 62.0)) : 0.0;

    for (int k = 0; k < 4; k++) {
        float holeAng = baseTwist + float(k) * (0.5 * PI);
        float cH = cos(holeAng);
        float sH = sin(holeAng);

        // Strand center at z = zc:
        // In woven band: tight circular 4-strand helix in X-Y
        // At card (z = CARD_Z): passes cleanly through the exact rotated corner hole!
        float sx = bandRadX * cH;
        float sy = bandRadY * sH + beatWave;

        // When passing through the upright card's hole, shift slightly along Z to match the rotated hole Z offset
        // Evaluate strand segment directly using rotated corner hole anchor for z >= FELL_Z!
        float dist;
        float phi;
        float arcLen;
        vec3 T;
        float seed = hash12(vec2(float(idx) * 4.0 + float(k), 17.3));

        if (zc <= FELL_Z + 0.01) {
            vec2 relXY = vec2(lx - sx, (p.y - cy) - sy);
            // Adjust for helix pitch slope (exact normal-plane factor)
            float dTwistDz = sSign * 7.2 * (1.0 - shedT);
            vec3 tanV = safeNorm(vec3(-bandRadX * sH * dTwistDz, bandRadY * cH * dTwistDz + 0.12 * shedT, 1.0));
            // Project offset perpendicular to local helix tangent
            vec3 rel3 = vec3(relXY.x, relXY.y, p.z - zc);
            vec3 perp = rel3 - tanV * dot(rel3, tanV);
            dist = length(perp);
            vec3 side = safeNorm(cross(vec3(0.0, 1.0, 0.0), tanV));
            vec3 up   = cross(tanV, side);
            phi = atan(dot(perp, up), dot(perp, side));
            arcLen = zc * 1.18 + seed * 3.1;
            T = tanV;
        } else {
            // Exact straight-to-curved yarn segment from fell line -> exact corner hole -> rear anchor!
            float fellAng = sSign * bandTwistPhase(FELL_Z) + float(idx) * 0.35 + float(k) * 0.5 * PI;
            vec3 pFell = vec3(colX + 0.0245 * cos(fellAng), bandCenterY(FELL_Z) + 0.0285 * sin(fellAng), FELL_Z);

            // Exact corner hole position on the upright rotating square tablet (in Y-Z plane!)
            float cardY = bandCenterY(CARD_Z);
            float cardAng = turnAng * sSign + 0.25 * PI + float(k) * 0.5 * PI;
            vec2 hYZ = vec2(cos(cardAng), sin(cardAng)) * holeRad;
            // Thread enters cleanly on one side of the card (colX + sideOff), passes straight
            // through the drilled corner hole, and exits cleanly on the other side (colX - sideOff)
            // so it NEVER grazes or clips through the flat wood face between holes!
            float sideOff = 0.022 * sSign;
            vec3 pHoleIn  = vec3(colX + sideOff, cardY + hYZ.y, CARD_Z + hYZ.x);
            vec3 pHoleOut = vec3(colX - sideOff, cardY + hYZ.y, CARD_Z + hYZ.x);

            // Rear warp convergence anchor behind the tablets
            vec3 pRear = vec3(colX - sideOff * 0.55 + 0.012 * cos(cardAng), cardY + 0.055 * sin(cardAng) - 0.04, 1.68);

            // Closest of 3 connected live segments: [pFell -> pHoleIn], [pHoleIn -> pHoleOut], [pHoleOut -> pRear]
            vec3 ba1 = pHoleIn - pFell;
            float t1 = sat(dot(p - pFell, ba1) / max(dot(ba1, ba1), 1e-5));
            vec3 q1 = pFell + ba1 * t1;
            float d1 = length(p - q1);

            vec3 baH = pHoleOut - pHoleIn;
            float tH = sat(dot(p - pHoleIn, baH) / max(dot(baH, baH), 1e-5));
            vec3 qH = pHoleIn + baH * tH;
            float dH = length(p - qH);

            vec3 ba2 = pRear - pHoleOut;
            float t2 = sat(dot(p - pHoleOut, ba2) / max(dot(ba2, ba2), 1e-5));
            vec3 q2 = pHoleOut + ba2 * t2;
            float d2 = length(p - q2);

            vec3 rel3, tanV;
            if (d1 <= dH && d1 <= d2) {
                dist = d1;
                rel3 = p - q1;
                tanV = safeNorm(ba1);
                arcLen = FELL_Z * 1.18 + t1 * length(ba1) + seed * 3.1;
                strandR = mix(0.0205, 0.0128, t1);
            } else if (dH <= d2) {
                dist = dH;
                rel3 = p - qH;
                tanV = safeNorm(baH);
                arcLen = FELL_Z * 1.18 + length(ba1) + tH * length(baH) + seed * 3.1;
                strandR = 0.0126;
            } else {
                dist = d2;
                rel3 = p - q2;
                tanV = safeNorm(ba2);
                arcLen = FELL_Z * 1.18 + length(ba1) + length(baH) + t2 * length(ba2) + seed * 3.1;
                strandR = 0.0128;
            }
            vec3 refV = abs(tanV.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
            vec3 side = safeNorm(cross(refV, tanV));
            vec3 up   = cross(tanV, side);
            phi = atan(dot(rel3, up), dot(rel3, side));
            T = tanV;
        }

        // 2-ply spun wool helical twist carved into each individual warp strand
        float plyLobe = abs(sin(0.5 * (arcLen * 76.0 + 2.0 * phi)));
        float plyDisp = 0.16 * strandR * (pow(max(plyLobe, 1e-4), 0.62) - 0.65);
        float dStrand = dist - (strandR + plyDisp);

        if (dStrand < best.d) {
            best.d = dStrand;
            best.matId = strandColorId(idx, k);
            best.arc = arcLen;
            best.angle = phi;
            best.tangent = T;
            best.idSeed = seed;
        }
    }

    return best;
}

// Recessed weft selvedge turn loops peeking cleanly at the left and right edges of the woven band
float evalWeftSelvedge(vec3 p) {
    float zEnd = FELL_Z - 0.040;
    if (p.z > zEnd + 0.05 || p.z < -2.35) return max(p.z - zEnd, -2.35 - p.z) + 0.01;
    float edgeX = 4.5 * CORD_PITCH + 0.044;
    float dx = abs(p.x) - edgeX;
    if (abs(dx) > 0.08) return abs(dx) - 0.03;

    float zClamped = clamp(p.z, -2.32, zEnd);
    float cy = bandCenterY(zClamped);
    float dy = p.y - cy;
    float weftPitch = 0.082;
    float fz = (zClamped - zEnd) / weftPitch;
    float iz = min(0.0, floor(fz + 0.5));
    float lz = p.z - (zEnd + iz * weftPitch);

    // Clean U-shaped weft turn bight seated cleanly behind the fell line (zero fell-line stipple!)
    float loopD = length(vec2(max(dx, 0.0), length(vec2(dy, lz * 0.72)) - 0.017)) - 0.0125;
    float capZ = max(p.z - (zEnd + 0.015), -2.33 - p.z);
    return max(loopD, capZ);
}

// Upright pack of 10 chamfered square birchwood weaving tablets with 4 drilled corner holes!
BandHit evalTablets(vec3 p, float ph, float openAmt) {
    BandHit h;
    h.d = 1e5;
    h.matId = 5;
    h.arc = 0.0;
    h.angle = 0.0;
    h.tangent = vec3(0.0, 1.0, 0.0);
    h.idSeed = 0.0;
    h.localP = vec3(0.0);

    float cardY = bandCenterY(CARD_Z);
    vec3 relPack = p - vec3(0.0, cardY, CARD_Z);
    // Quick bounding box around tablet pack
    vec3 packExt = vec3(0.54, 0.34, 0.34);
    float packLB = length(max(abs(relPack) - packExt, 0.0));
    if (packLB > 0.05) {
        h.d = packLB + 0.01;
        return h;
    }

    float fx = p.x / CORD_PITCH + 4.5;
    int baseI = int(clamp(floor(fx + 0.5), 0.0, 9.0));
    int stepI = (fx >= float(baseI)) ? 1 : -1;
    float turnAng = tabletTurnAngle(ph, openAmt);

    for (int m = 0; m < 2; m++) {
        int idx = baseI + m * stepI;
        if (idx < 0 || idx > 9) continue;

        float colX = (float(idx) - 4.5) * CORD_PITCH;
        float sSign = (idx <= 4) ? ((mod(float(idx), 2.0) < 0.5) ? 1.0 : -1.0)
                                 : ((mod(float(idx), 2.0) < 0.5) ? -1.0 : 1.0);

        // Local tablet space: card lies in Y-Z plane with thickness along X.
        // Inverse-rotate (z, y) by -turnAng*sSign so holes match cardAng = +turnAng*sSign + 0.25*PI!
        vec3 lp = vec3(p.x - colX, p.y - cardY, p.z - CARD_Z);
        vec2 ryz = rot2(-turnAng * sSign) * vec2(lp.z, lp.y);
        vec3 cp = vec3(lp.x, ryz.y, ryz.x);

        // Rounded square wooden tablet (thickness 0.020, half-width 0.21, rounded corners)
        float dCard = sdRoundBox(cp, vec3(0.0075, CARD_HALF - 0.024, CARD_HALF - 0.024), 0.024);
        dCard = max(dCard, abs(cp.x) - 0.0105);

        // Subtract the 4 drilled circular corner holes at (+-HOLE_OFF, +-HOLE_OFF)
        vec2 qHole = abs(cp.yz) - vec2(HOLE_OFF);
        float dHole = length(qHole) - 0.029;
        float holeCut = -(dHole - 0.003 * smoothstep(0.005, 0.0105, abs(cp.x)));
        dCard = max(dCard, holeCut);

        if (dCard < h.d) {
            h.d = dCard;
            h.matId = 5;
            h.idSeed = hash12(vec2(float(idx), 91.3));
            h.localP = cp;
        }
    }
    return h;
}

BandHit mapHero(vec3 p) {
    BandHit best;
    best.d = FAR;
    best.matId = 0;
    best.arc = 0.0;
    best.angle = 0.0;
    best.tangent = vec3(0.0, 0.0, 1.0);
    best.idSeed = 0.0;
    best.localP = vec3(0.0);

    // Conservative AABB around entire band + tablets + rear warps
    vec3 bMin = vec3(-0.62, 0.00, -2.42);
    vec3 bMax = vec3( 0.62, 0.62,  1.72);
    vec3 bd = max(bMin - p, max(p - bMax, vec3(0.0)));
    float boxLB = length(bd);
    if (boxLB > 0.08) {
        best.d = boxLB + 0.01;
        return best;
    }

    float ph = loopPhase();
    float openAmt = sat(uOpen);

    // 1. Upright wooden 4-hole weaving tablets
    BandHit hTab = evalTablets(p, ph, openAmt);
    if (hTab.d < best.d) best = hTab;

    // 2. Ten 4-strand S/Z twisted warp cords + live shed strands
    float fx = p.x / CORD_PITCH + 4.5;
    int baseI = int(clamp(floor(fx + 0.5), 0.0, 9.0));
    int stepI = (fx >= float(baseI)) ? 1 : -1;
    for (int m = 0; m < 2; m++) {
        int idx = baseI + m * stepI;
        if (idx < 0 || idx > 9) continue;
        BandHit hc = evalWarpCord(p, idx, ph, openAmt);
        if (hc.d < best.d) best = hc;
    }

    // 3. Recessed cream weft selvedge turns along band edges
    float dWeft = evalWeftSelvedge(p);
    if (dWeft < best.d) {
        best.d = dWeft;
        best.matId = 6;
        best.arc = p.z * 2.0;
        best.angle = atan(p.y - bandCenterY(p.z), p.x);
        best.tangent = vec3(0.0, 0.0, 1.0);
        best.idSeed = 0.4;
    }

    best.d *= 0.80;
    return best;
}

float mapDist(vec3 p) {
    return mapHero(p).d;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0009;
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
    for (int i = 0; i < 120; i++) {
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
        t += max(d * 0.78, 0.00028);
    }
    return -1.0;
}

float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.018;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > 0.95 || t > 3.2) break;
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
        float h = 0.009 + 0.024 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 3.8 * occ);
}

void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        keyDir  = safeNorm(vec3(0.55, 0.78, 0.45));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(-0.70, 0.45, 0.38));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(-0.20, 0.36, -0.90));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        keyDir  = safeNorm(vec3(0.92, 0.24, -0.26));
        keyCol  = vec3(1.96, 1.62, 1.22);
        fillDir = safeNorm(vec3(-0.62, 0.55, 0.42));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(-0.28, 0.32, -0.88));
        rimCol  = vec3(0.38, 0.44, 0.52);
    } else if (mode == 3) {
        keyDir  = safeNorm(vec3(-0.62, 0.38, -0.70));
        keyCol  = vec3(1.88, 1.56, 1.20);
        fillDir = safeNorm(vec3(0.60, 0.62, 0.50));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(-0.35, 0.24, -0.90));
        rimCol  = vec3(0.84, 0.66, 0.45);
    } else {
        keyDir  = safeNorm(vec3(0.54, 0.78, 0.44));
        keyCol  = vec3(1.32, 1.24, 1.12);
        fillDir = safeNorm(vec3(-0.72, 0.46, 0.35));
        fillCol = vec3(0.26, 0.32, 0.40);
        rimDir  = safeNorm(vec3(-0.22, 0.35, -0.90));
        rimCol  = vec3(0.46, 0.40, 0.34);
    }
}

// Dark smoked oak historic weaver's workbench
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec2 wp = p.xz * vec2(7.5, 1.4);
    float warp = fbm2(p.xz * 2.0) * 1.4;
    float grain = 0.5 + 0.5 * sin(wp.x + warp * 4.6);
    float fine = fbm2(p.xz * vec2(48.0, 10.0));
    float pore = smoothstep(0.64, 0.92, vnoise(p.xz * vec2(120.0, 22.0)));
    vec3 wood = mix(vec3(0.036, 0.028, 0.022), vec3(0.078, 0.060, 0.045), 0.52 * grain + 0.48 * fine);
    wood *= (1.0 - 0.22 * pore);
    if (mode == 1) {
        wood = vec3(mix(0.06, 0.11, 0.52 * grain + 0.48 * fine) * (1.0 - 0.20 * pore));
    }

    float sh = calcShadow(p + vec3(0.0, 0.006, 0.0), keyDir, 15.0);
    float underBand = exp(-sq(max(abs(p.x) - 0.48, 0.0) * 6.0) - sq(max(abs(p.z + 0.20) - 1.35, 0.0) * 3.5));
    float benchAO = 1.0 - 0.44 * underBand;

    vec3 n = safeNorm(vec3((grain - 0.5) * 0.03, 1.0, (fine - 0.5) * 0.03));
    vec3 v = -rd;
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.13) : vec3(0.10, 0.105, 0.115);
    vec3 col = wood * (amb * benchAO + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.52);

    vec3 hKey = safeNorm(keyDir + v);
    col += keyCol * pow(max(dot(n, hKey), 0.0), 28.0) * 0.06 * sh;

    float distFade = smoothstep(2.0, 6.2, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.085) : vec3(0.048, 0.046, 0.052);
    return mix(col, horizon, distFade);
}

vec3 shadeHero(vec3 p, vec3 n, vec3 rd, BandHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.009, keyDir, 14.0);
    float ao = calcAO(p, n);

    // Museum-crafted quarter-sawn honeyed birchwood weaving tablets with incised border & corner index marks
    if (hit.matId == 5) {
        vec2 lyz = hit.localP.yz;
        vec2 lp = lyz * vec2(26.0, 7.2) + vec2(hit.idSeed * 11.0, 0.0);
        float wNoise = fbm2(lp * 0.55);
        float rings = 0.5 + 0.5 * sin(lp.x * 1.75 + wNoise * 5.4);
        float fineStreak = vnoise(lyz * vec2(110.0, 16.0) + hit.idSeed * 7.0);
        float pores = smoothstep(0.66, 0.94, vnoise(lyz * vec2(190.0, 42.0) + hit.idSeed * 13.0));
        // Quarter-sawn subtle medullary ray flecks across grain
        float rays = smoothstep(0.68, 0.90, vnoise(lyz * vec2(18.0, 120.0) + hit.idSeed * 5.0));

        // Thread-rub burnished bevel around the 4 drilled corner holes + darkened chamfered rim
        vec2 qHole = abs(lyz) - vec2(HOLE_OFF);
        float rHole = length(qHole);
        float nearHole = 1.0 - smoothstep(0.028, 0.056, rHole);
        float holeRimRing = exp(-sq((rHole - 0.036) / 0.0045));
        float maxEdge = max(abs(lyz.x), abs(lyz.y));
        float nearEdge = smoothstep(CARD_HALF - 0.034, CARD_HALF, maxEdge);

        // Historical incised square framing groove & tiny corner weaver's orientation dot (corner A)
        float faceMask = smoothstep(0.006, 0.010, abs(hit.localP.x));
        float frameGroove = exp(-sq((maxEdge - 0.174) / 0.0032)) * smoothstep(0.044, 0.058, rHole) * faceMask;
        // Subtle corner A orientation ring-dot & opposite corner C double-dot for card tracking
        float dotA = (1.0 - smoothstep(0.008, 0.013, length(lyz - vec2(0.072, 0.072)))) * faceMask;
        float dotC = (1.0 - smoothstep(0.007, 0.011, length(lyz - vec2(-0.072, -0.072)))) * faceMask;
        float inlay = sat(frameGroove * 0.65 + (dotA + dotC) * 0.85);

        vec3 birch = mix(vec3(0.30, 0.175, 0.080), vec3(0.64, 0.44, 0.215), 0.48 * rings + 0.30 * wNoise + 0.22 * fineStreak);
        birch += vec3(0.07, 0.05, 0.025) * rays;
        birch *= (1.0 - 0.26 * pores - 0.34 * nearHole - 0.20 * nearEdge);
        // Burnished dark walnut inlay in incised framing groove & corner dots
        birch = mix(birch, vec3(0.11, 0.065, 0.032), inlay);
        if (mode == 1) {
            float bw = mix(0.24, 0.50, 0.48 * rings + 0.30 * wNoise + 0.22 * fineStreak)
                     * (1.0 - 0.24 * pores - 0.34 * nearHole - 0.20 * nearEdge);
            birch = vec3(mix(bw, 0.10, inlay));
        }

        vec3 nWood = safeNorm(n + vec3(0.0, (rings - 0.5) * 0.08 - frameGroove * 0.14 * sign(lyz.x),
                                            (wNoise - 0.5) * 0.07 - frameGroove * 0.14 * sign(lyz.y)));
        float ndl = max(dot(nWood, keyDir), 0.0);
        float ndf = max(dot(nWood, fillDir), 0.0);
        float ndr = max(dot(nWood, rimDir), 0.0);

        vec3 amb = (mode == 1) ? vec3(0.13) : vec3(0.085, 0.080, 0.080);
        vec3 col = birch * (amb + keyCol * ndl * (0.14 + 0.86 * sh) + fillCol * ndf * 0.58 + rimCol * ndr * 0.36) * ao;

        vec3 hKey = safeNorm(keyDir + v);
        // Subtle extra satin polish right along the thread-worn hole rim!
        float specPow = mix(36.0, 56.0, holeRimRing);
        float spec = pow(max(dot(nWood, hKey), 0.0), specPow) * (0.28 + 0.24 * holeRimRing) * (1.0 - 0.6 * inlay) * sh;
        float fres = 0.03 + 0.16 * pow(max(1.0 - max(dot(nWood, v), 0.0), 1e-5), 4.0);
        col += keyCol * spec + mix(birch, vec3(0.95, 0.90, 0.82), 0.38) * fres * 0.24 * ao;
        return col;
    }

    // Wool warp strands (1=indigo, 2=weld gold, 3=madder crimson, 4=cream, 6=weft selvedge)
    float plyLobe = abs(sin(0.5 * (hit.arc * 76.0 + 2.0 * hit.angle)));
    float plyCleft = smoothstep(0.03, 0.55, plyLobe);

    float fibWarp = 1.6 * vnoise(vec2(hit.arc * 24.0, hit.angle * 5.0));
    float fib1 = 0.5 + 0.5 * cos(hit.arc * 185.0 + hit.angle * 20.0 + fibWarp);
    float fib2 = 0.5 + 0.5 * cos(hit.arc * 360.0 + hit.angle * 38.0 - fibWarp * 1.2);
    float staple = 0.62 * fib1 + 0.38 * fib2;
    float grain = vnoise(vec2(hit.arc * 100.0 + hit.idSeed * 19.0, hit.angle * 24.0));
    float dyeVar = 0.92 + 0.16 * hit.idSeed;

    vec3 albedo, sssTint;
    if (hit.matId == 1) {
        // Deep woad indigo border
        albedo  = vec3(0.055, 0.105, 0.225) * dyeVar;
        sssTint = vec3(0.16, 0.30, 0.54);
    } else if (hit.matId == 2) {
        // Rich weld golden ochre
        albedo  = vec3(0.66, 0.42, 0.095) * dyeVar;
        sssTint = vec3(0.95, 0.66, 0.18);
    } else if (hit.matId == 3) {
        // Deep historical madder crimson
        albedo  = vec3(0.44, 0.068, 0.062) * dyeVar;
        sssTint = vec3(0.88, 0.20, 0.14);
    } else {
        // Unbleached cream wool (4) & weft selvedge (6)
        albedo  = vec3(0.72, 0.64, 0.50) * dyeVar;
        sssTint = vec3(0.92, 0.80, 0.58);
    }

    float grooveAO = mix(0.45, 1.07, plyCleft);
    float fibMod = 0.80 + 0.28 * staple + 0.14 * (grain - 0.5);
    albedo *= grooveAO * fibMod;

    if (mode == 1) {
        float lv = (hit.matId == 1) ? 0.15 : ((hit.matId == 3) ? 0.28 : ((hit.matId == 2) ? 0.48 : 0.72));
        albedo = vec3(lv * dyeVar * grooveAO * fibMod);
        sssTint = vec3(0.55);
    }

    vec3 tDir = safeNorm(hit.tangent);
    vec3 bDir = safeNorm(cross(n, tDir));
    float fibSlope = sin(hit.arc * 185.0 + hit.angle * 20.0 + fibWarp);
    vec3 nMicro = safeNorm(n + bDir * (fibSlope * 0.22 + (grain - 0.5) * 0.14));

    float wrapDiff = sat((dot(nMicro, keyDir) + 0.24) / 1.24);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    vec3 hKey = safeNorm(keyDir + v);
    float th = dot(tDir, hKey);
    float sinTH = sqrt(max(1.0 - th * th, 1e-5));
    float kkSpec = pow(sinTH, 18.0) * max(dot(nMicro, keyDir), 0.0) * sh * (0.35 + 0.65 * staple) * plyCleft;

    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.5);
    float fuzzBreakup = 0.72 + 0.50 * vnoise(vec2(hit.arc * 125.0, hit.angle * 18.0));

    vec3 amb = (mode == 1)
        ? vec3(0.11 + 0.07 * n.y)
        : mix(vec3(0.052, 0.046, 0.044), vec3(0.125, 0.132, 0.148), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.10 + 0.90 * sh)
                + fillCol * ndf * 0.58
                + rimCol * ndr * 0.40;

    vec3 col = albedo * (amb + direct) * ao;
    col += mix(albedo, vec3(1.0, 0.96, 0.90), 0.36) * keyCol * kkSpec * 0.38 * ao;

    float fuzzStrength = (mode == 3) ? 0.94 : 0.34;
    vec3 fuzzCol = (mode == 1) ? vec3(0.55) : mix(albedo * 1.45, sssTint, 0.50);
    col += fuzzCol * fuzzRim * fuzzBreakup * (0.24 + 0.76 * sh) * fuzzStrength * keyCol * 0.50;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.35), 2.3) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * 0.44;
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
    float sway = 0.03 * sin(TAU * ph);

    vec3 eye, at;
    float focal;
    if (uCamMode == 1) {
        // ~2.5x Macro close-up on the turning-point diamond reversal and fell line where
        // 4-strand S/Z twisted cords fan into the 4-hole birchwood weaving tablets
        eye   = vec3(0.76 + sway * 0.35, 0.62, 0.24);
        at    = vec3(0.02, 0.15, -0.06);
        focal = 2.95;
    } else {
        // Hero 3/4 studio view along the chevron tablet-woven band leading directly into
        // the upright rotating pack of square 4-hole birchwood tablets and open warp shed
        eye   = vec3(1.18 + sway, 0.88, 1.16);
        at    = vec3(-0.02, 0.18, 0.02);
        focal = 2.48;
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
        vec3 bg = (uLightMode == 1) ? vec3(0.085) : vec3(0.048, 0.046, 0.052);
        return bg * (0.94 + 0.12 * sat(rd.y + 0.1));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    BandHit hit = mapHero(p);
    return shadeHero(p, n, rd, hit, uLightMode);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24,  0.18));
    vec3 c1 = renderSample(vec2( 0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);

    vec3 mapped = acesToneMap(lin * 1.06);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
