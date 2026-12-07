#version 300 es
// Hair ice on decaying wood: 3D damp bark-free decaying broadleaf branch on a
// mossy forest floor extruding parted, curving, silky combed locks of fine
// parallel hair-ice filaments (ice segregation stabilized by Exidiopsis effusa),
// with peeled mossy bark remnants, dark wet wood-ray grain, Kajiya-Kay
// anisotropic silk sheen, and cool misty woodland translucency.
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
const float FAR = 20.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe utilities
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
        p = m * p * 2.06 + vec2(11.7, 23.9);
        a *= 0.5;
    }
    return s;
}

// -----------------------------------------------------------------------------
// Curved Decaying Broadleaf Branch Frame & Mossy Forest Floor
// -----------------------------------------------------------------------------
// Rotate world XZ into branch-aligned frame so the branch lies at an engaging 3/4 diagonal
vec3 toBranchWorld(vec3 p) {
    vec2 rxz = rot2(0.46) * p.xz;
    return vec3(rxz.x, p.y, rxz.y);
}

vec3 branchCenterLocal(float s) {
    float y = 0.19 + 0.038 * sin(s * 1.40 + 0.4) + 0.024 * s;
    float z = 0.11 * sin(s * 1.15 - 0.25);
    return vec3(s, y, z);
}

// Branch cylindrical coords in rotated branch space: s along branch, rad from axis, theta around (0 = +Y)
void branchCoords(vec3 pWorld, out float s, out float rad, out float theta) {
    vec3 pb = toBranchWorld(pWorld);
    s = clamp(pb.x, -1.60, 1.60);
    vec3 c = branchCenterLocal(s);
    vec3 d = pb - c;
    rad = length(d.yz);
    theta = safeAtan(d.z, d.y);
}

float forestFloorH(vec2 xz) {
    float mound = 0.048 * (fbm2(xz * 1.15 + vec2(1.4, -0.9)) - 0.48);
    float moss = 0.022 * smoothstep(0.38, 0.78, fbm2(xz * 3.6 + vec2(-2.1, 3.4)));
    float micro = 0.005 * (fbm2(xz * 11.0) - 0.5);
    return mound + moss + micro;
}

// Peeling bark coverage: hair ice ONLY grows on the exposed bare wet wood where bark has sloughed off!
float barkCoverage(float s, float theta) {
    float edgeNoise = 0.15 * (fbm2(vec2(s * 3.2, theta * 1.9)) - 0.5);
    float leftBark  = 1.0 - smoothstep(-0.62, -0.42, s + edgeNoise);
    float rightBark = smoothstep(0.68, 0.88, s + edgeNoise);
    float underBark = smoothstep(1.36, 1.72, abs(theta) + 0.20 * edgeNoise);
    return sat(max(max(leftBark, rightBark), underBark));
}

float woodBranchSDF(vec3 pWorld, out float isBark) {
    vec3 pb = toBranchWorld(pWorld);
    float s = clamp(pb.x, -1.55, 1.55);
    vec3 c = branchCenterLocal(s);
    vec3 d = pb - c;
    float rad = length(d.yz);
    float theta = safeAtan(d.z, d.y);

    // Conservative positive exterior bounding check (never returns negative outside!)
    float dBox = length(max(vec2(rad - 0.30, abs(pb.x) - 1.50), 0.0));
    if (dBox > 0.12) {
        isBark = 0.0;
        return dBox + 0.04;
    }

    float rBase = 0.152 - 0.018 * s + 0.016 * exp(-sq((s + 0.46) / 0.22));
    // Natural longitudinal wood grain & deep radial sapwood drying check
    float grain = 0.0045 * sin(theta * 16.0 + 1.4 * sin(s * 3.2))
                + 0.0038 * (fbm2(vec2(s * 3.6, theta * 4.8)) - 0.5);
    float crack = exp(-sq((theta - 0.16 - 0.12 * sin(s * 2.1)) / 0.075))
                * smoothstep(-0.55, -0.25, s) * (1.0 - smoothstep(0.55, 0.80, s));
    float rWood = rBase + grain - 0.015 * crack;

    // Peeling dark bark with lifted ragged edge
    float bMask = barkCoverage(s, theta);
    float barkCrag = 0.012 * (fbm2(vec2(s * 5.2, theta * 7.0)) - 0.35);
    float peelLip = exp(-sq((bMask - 0.46) / 0.20)) * 0.009;
    float rSurf = rWood + bMask * (0.014 + barkCrag) + peelLip;

    // Ragged broken branch ends + realistic jagged splintered bark-stub off the back-left
    float dCyl = rad - rSurf;
    float endDist = abs(pb.x) - 1.38 + 0.038 * (vnoise2(vec2(theta * 3.2, pb.x)) - 0.5);
    vec2 qCap = vec2(dCyl, endDist);
    float dBranch = length(max(qCap, 0.0)) + min(max(qCap.x, qCap.y), 0.0);

    // Gnarly crooked dead wooden snag branching obliquely off back-left (rough splintered bark, never a smooth cone!)
    vec3 stubOrg = branchCenterLocal(-0.82) + vec3(0.0, 0.02, 0.07);
    vec3 sp = pb - stubOrg;
    vec3 stubDir = safeNorm(vec3(-0.52, 0.44, 0.73));
    float proj = clamp(dot(sp, stubDir), 0.0, 0.24);
    float gnarl = 0.009 * (fbm2(vec2(proj * 18.0, safeAtan(sp.z, sp.y) * 3.0)) - 0.5);
    float dStub = length(sp - stubDir * proj) - mix(0.056, 0.028, proj / 0.24) + gnarl;

    dBranch = smin(dBranch, dStub, 0.020);
    isBark = bMask;
    return dBranch * 0.82;
}

// -----------------------------------------------------------------------------
// Sweeping Combed Parallel-Filament Hair Ice Locks SDF & Streamline Flow Field
// -----------------------------------------------------------------------------
void evalHairFlow(
    float s,
    float theta,
    float rOut,
    out vec3 flowCoord,
    out vec3 hairTanWorld
) {
    float phase = fract(uTime / 3.0);
    float tipFlex = smoothstep(0.015, 0.24, rOut);
    float breeze = 0.022 * sin(TAU * phase + s * 3.1) * tipFlex;

    // Smooth continuous parting crest (no discontinuous sideSign jump -> zero floating slivers!)
    float partLine = 0.18 * sin(s * 2.4 + 0.6) - 0.06;
    float dPart = theta - partLine;
    float sideSign = clamp(dPart / 0.22, -1.0, 1.0);
    sideSign = sideSign * (1.5 - 0.5 * sideSign * sideSign);

    // Sweeping combed silk curl: filaments emerge perpendicular to wood rays and sweep into curved locks!
    float sweepS = s - rOut * (0.64 * sin(s * 2.5 + 0.4) + 0.42 * sideSign) - breeze;
    float sweepTh = theta - sideSign * (1.05 * rOut + 1.85 * rOut * rOut)
                  + 0.26 * sin(s * 5.8 + rOut * 7.5) * tipFlex;

    flowCoord = vec3(sweepS, sweepTh, rOut);

    // Analytic local 3D filament tangent in branch space, then rotated back to world space
    vec3 eRad = vec3(0.0, cos(theta), sin(theta));
    vec3 eTh  = vec3(0.0, -sin(theta), cos(theta));
    vec3 eAx  = vec3(1.0, 0.0, 0.0);

    float curlAmt = sideSign * (1.10 + 3.2 * rOut);
    float axSweep = 0.62 * sin(s * 2.5 + 0.4) + 0.38 * sideSign;
    vec3 tanLocal = safeNorm(eRad + eTh * curlAmt * smoothstep(0.0, 0.13, rOut) + eAx * axSweep * smoothstep(0.0, 0.16, rOut));

    // Inverse of rot2(0.46) is rot2(-0.46)
    vec2 twXZ = rot2(-0.46) * tanLocal.xz;
    hairTanWorld = safeNorm(vec3(twXZ.x, tanLocal.y, twXZ.y));
}

// Sculpted 3D combed hair-ice locks with deeply carved parallel skein valleys & silky micro-flutes
float hairIceSDF(vec3 pWorld, out float strandVal, out float extrudeFrac, out vec3 hairTan) {
    vec3 pb = toBranchWorld(pWorld);
    float s = clamp(pb.x, -1.55, 1.55);
    vec3 c = branchCenterLocal(s);
    vec3 d = pb - c;
    float rad = length(d.yz);
    float theta = safeAtan(d.z, d.y);

    // Strictly POSITIVE conservative exterior bounding volume (eliminates boundary shell artifacts!)
    float dRadB = max(0.0, rad - 0.48);
    float dAxB  = max(0.0, max(-0.76 - pb.x, pb.x - 0.88));
    float dBound = length(vec2(dRadB, dAxB));
    if (dBound > 0.03) {
        strandVal = 0.5;
        extrudeFrac = 0.0;
        hairTan = vec3(0.0, 1.0, 0.0);
        return dBound + 0.015;
    }

    float rWoodBase = 0.150 - 0.018 * s;
    float rOut = max(0.0, rad - rWoodBase);

    vec3 fc;
    evalHairFlow(s, theta, rOut, fc, hairTan);

    float bareMask = 1.0 - barkCoverage(fc.x, fc.y);

    // Sculpted, distinct parted silk-ice tufts with dramatic dark wet wood peeks between them!
    float tuftA = exp(-sq((fc.x + 0.22) / 0.24));      // Hero lush curling front-left lock cluster
    float tuftB = exp(-sq((fc.x - 0.32) / 0.24));      // Right sweeping beard cluster
    float tuftC = exp(-sq((fc.x - 0.05) / 0.12)) * 0.55; // Thin wispy central bridge
    // Distinct parting along the upper wood ridge so you see the wet wood pores feeding the locks!
    float partLine = 0.18 * sin(fc.x * 2.4 + 0.6) - 0.06;
    float partGap = smoothstep(0.08, 0.34, abs(fc.y - partLine));
    float upperZone = 1.0 - smoothstep(1.18, 1.56, abs(fc.y));

    // Coherent organic parallel hair-lock & filament coordinates along streamline (fc.x, fc.y):
    // Strictly aligned along the hair streamlines (stretched 35:1 along fc.y) — ZERO waffle cross-hatching!
    float warp = 0.14 * (fbm2(vec2(fc.x * 2.8, fc.y * 1.1)) - 0.5);
    float sCoord = fc.x + warp;

    // Sculpted, non-periodic organic combed locks + fine parallel silky hair bundles
    float macroLock  = fbm2(vec2(sCoord * 6.8,  fc.y * 0.65));
    float medSkein   = vnoise2(vec2(sCoord * 24.0, fc.y * 1.15));
    float fineHair   = vnoise2(vec2(sCoord * 88.0, fc.y * 2.2));
    float microHair  = vnoise2(vec2(sCoord * 210.0, fc.y * 3.8));

    strandVal = sat(0.20 * medSkein + 0.45 * fineHair + 0.35 * microHair);

    float openBoost = 1.0 + 0.20 * sat(uOpen);
    float rawAmp = max(max(tuftA, tuftB), tuftC) * bareMask * upperZone * (0.20 + 0.80 * partGap);

    // Monotonic radial lock envelope: combed valleys are carved smoothly into maxLen so locks
    // stay 100% rooted to the wet wood pores with ZERO detached floating fragments!
    float lockRidge = 0.42 + 0.58 * smoothstep(0.18, 0.84, macroLock);
    float skeinRidge = 0.78 + 0.22 * medSkein;
    float hairRidge = 0.93 + 0.07 * fineHair;
    float maxLen = 0.245 * rawAmp * lockRidge * skeinRidge * hairRidge * openBoost;

    float dOuter = rOut - maxLen;
    if (maxLen < 0.008) {
        extrudeFrac = 0.0;
        return max(dOuter, 0.022 + (0.008 - maxLen)) * 0.55;
    }

    extrudeFrac = sat(rOut / max(maxLen, 1e-4));

    // Gentle fluted grooves along the extruded lock flanks (kept strictly < half thickness -> never pinches off!)
    float skeinGroove = (1.0 - medSkein) * 0.0085 * smoothstep(0.08, 0.65, extrudeFrac) * (1.0 - 0.35 * extrudeFrac);
    float hairGroove  = (1.0 - fineHair) * 0.0032 * smoothstep(0.04, 0.45, extrudeFrac);

    float dHair = dOuter + skeinGroove + hairGroove;
    dHair = max(dHair, -rOut - 0.010);

    // Conservative Lipschitz factor for finely fluted silky hair-ice strands
    return dHair * 0.38;
}

// -----------------------------------------------------------------------------
// Scene SDF (matId: 0=mossy forest floor, 1=decaying wood/bark, 2=hair ice)
// -----------------------------------------------------------------------------
vec2 mapScene(vec3 p, out float auxA, out float auxB, out vec3 hairTan) {
    float dFloor = (p.y - forestFloorH(p.xz)) * 0.86;
    float dMin = dFloor;
    float matId = 0.0;
    auxA = 0.0;
    auxB = 0.0;
    hairTan = vec3(0.0, 1.0, 0.0);

    float isBark;
    float dWood = woodBranchSDF(p, isBark);
    if (dWood < dMin) {
        dMin = dWood;
        matId = 1.0;
        auxA = isBark;
    }

    float sVal, eFrac;
    vec3 hTan;
    float dHair = hairIceSDF(p, sVal, eFrac, hTan);
    if (dHair < dMin) {
        dMin = dHair;
        matId = 2.0;
        auxA = sVal;
        auxB = eFrac;
        hairTan = hTan;
    }
    return vec2(dMin, matId);
}

float mapDist(vec3 p) {
    float a, b;
    vec3 t;
    return mapScene(p, a, b, t).x;
}

float mapHeroOnly(vec3 p) {
    float isBark, sVal, eFrac;
    vec3 hTan;
    return min(woodBranchSDF(p, isBark), hairIceSDF(p, sVal, eFrac, hTan));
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
// Atmospheric Misty Woodland Lighting & Bokeh Forest Backdrop
// -----------------------------------------------------------------------------
void getLights(out vec3 keyDir, out vec3 keyCol, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float phase = fract(uTime / 3.0);
    float dapple = 0.04 * sin(TAU * phase);
    if (uLightMode == 1) {
        keyDir  = safeNorm(vec3( 0.62, 0.44, -0.65));
        keyCol  = vec3(1.55);
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(-0.54, 0.40,  0.74));
        rimCol  = vec3(0.75);
    } else if (uLightMode == 2) {
        // Grazing: sharp low forest side light sculpting every combed hair-ice strand & wood ridge
        keyDir  = safeNorm(vec3( 0.93, 0.14, -0.34));
        keyCol  = vec3(2.25, 2.05, 1.85);
        fillCol = vec3(0.18, 0.27, 0.34);
        rimDir  = safeNorm(vec3(-0.76, 0.24,  0.60));
        rimCol  = vec3(0.55, 0.72, 0.90);
    } else if (uLightMode == 3) {
        // Backlit: bright misty winter clearing behind branch turning hair ice into glowing spun silk
        keyDir  = safeNorm(vec3(-0.16 + dapple, 0.30,  0.94));
        keyCol  = vec3(2.35, 2.30, 2.25);
        fillCol = vec3(0.20, 0.30, 0.38);
        rimDir  = safeNorm(vec3( 0.56, 0.38,  0.73));
        rimCol  = vec3(0.82, 0.98, 1.15);
    } else {
        // Hero: cool crisp dawn forest key light from front-right + luminous foggy rim backlight
        keyDir  = safeNorm(vec3( 0.60 + dapple, 0.38, -0.70));
        keyCol  = vec3(1.75, 1.80, 1.92);
        fillCol = vec3(0.19, 0.30, 0.38);
        rimDir  = safeNorm(vec3(-0.48, 0.42,  0.77));
        rimCol  = vec3(0.95, 1.12, 1.32);
    }
}

vec3 woodlandBackdrop(vec3 rd, vec3 keyDir, vec3 keyCol) {
    float elev = sat(rd.y * 1.5 + 0.12);
    vec3 mistLow = (uLightMode == 1) ? vec3(0.14) : vec3(0.085, 0.125, 0.135);
    vec3 mistHi  = (uLightMode == 1) ? vec3(0.42) : vec3(0.32, 0.42, 0.50);
    vec3 bg = mix(mistLow, mistHi, smoothstep(0.0, 0.74, elev));

    // Soft defocused winter tree trunks in the foggy woodland behind
    float az = safeAtan(rd.x, rd.z);
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float tx = -1.25 + fi * 0.48 + 0.12 * sin(fi * 3.7);
        float tw = 0.048 + 0.025 * hash11(fi * 7.3);
        float trunk = exp(-sq((az - tx) / max(tw, 0.02))) * (1.0 - smoothstep(0.32, 0.78, rd.y));
        vec3 tCol = (uLightMode == 1) ? vec3(0.09) : vec3(0.055, 0.068, 0.062);
        bg = mix(bg, tCol, trunk * 0.55);
    }

    float sunDot = sat(dot(rd, keyDir));
    bg += keyCol * (0.10 * safePow(sunDot, 4.0));
    return max(vec3(0.0), bg);
}

float ggxSpec(vec3 N, vec3 V, vec3 L, float rough) {
    vec3 H = safeNorm(V + L);
    float ndh = sat(dot(N, H));
    float ndl = sat(dot(N, L));
    float ndv = max(dot(N, V), 1e-4);
    float a = max(rough * rough, 0.004);
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * denom * denom, 1e-5);
    float k = (rough + 1.0);
    k = (k * k) * 0.125;
    float G = (ndv / (ndv * (1.0 - k) + k)) * (ndl / (ndl * (1.0 - k) + k));
    return (D * G) / max(4.0 * ndv * ndl + 1e-4, 1e-4) * ndl;
}

// Kajiya-Kay anisotropic hair-strand specular sheen (running across parallel silk ice fibers!)
float kajiyaKaySpec(vec3 T, vec3 V, vec3 L, float power) {
    vec3 H = safeNorm(V + L);
    float tdoth = clamp(dot(T, H), -1.0, 1.0);
    float sinTH = sqrt(max(0.0, 1.0 - tdoth * tdoth));
    return safePow(sinTH, power);
}

float softShadow(vec3 ro, vec3 rd, float tMax) {
    float res = 1.0;
    float t = 0.020;
    for (int i = 0; i < 28; i++) {
        float h = mapHeroOnly(ro + rd * t);
        if (h < 0.0008) return 0.14;
        res = min(res, 9.0 * h / t);
        t += max(h * 0.72, 0.014);
        if (t > tMax) break;
    }
    return clamp(res, 0.14, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float hr = 0.015 * float(i) * float(i);
        float d = mapDist(p + n * hr);
        occ += max(0.0, hr - d) * sca;
        sca *= 0.60;
    }
    return clamp(1.0 - 2.9 * occ, 0.18, 1.0);
}

// -----------------------------------------------------------------------------
// Material Shaders: Mossy Forest Floor, Wet Decaying Wood, Silky Hair Ice
// -----------------------------------------------------------------------------
vec3 shadeForestFloor(vec3 p, vec3 N, vec3 rd, vec3 keyDir, vec3 keyCol, vec3 fillCol, float sh, float ao) {
    vec3 V = -rd;
    // Tactile woodland floor: rich dark wet humus, velvety moss cushions & organic crinkled leaf-litter patches
    float mossNoise = fbm2(p.xz * 2.6 + vec2(-1.3, 2.7));
    float mossDetail = fbm2(p.xz * 26.0 + vec2(3.1, -4.2));
    float mossMask = smoothstep(0.42, 0.74, mossNoise);

    // Organic crinkled fallen leaf litter (domain-warped irregular russet patches, zero geometric ovals!)
    vec2 lw = p.xz + 0.14 * vec2(fbm2(p.xz * 5.0), fbm2(p.xz * 5.0 + 7.1));
    float litterRaw = fbm2(lw * 5.2 + vec2(4.2, -3.1)) * 0.65 + vnoise2(lw * 16.0) * 0.35;
    float leafMask = smoothstep(0.56, 0.78, litterRaw) * (1.0 - mossMask * 0.75);
    float leafVein = vnoise2(lw * 34.0);

    vec3 humusCol = (uLightMode == 1) ? vec3(0.068) : vec3(0.052, 0.036, 0.024);
    vec3 leafCol  = (uLightMode == 1) ? vec3(0.145) : mix(vec3(0.148, 0.082, 0.042), vec3(0.105, 0.062, 0.034), leafVein);
    vec3 mossCol  = (uLightMode == 1) ? vec3(0.13)  : mix(vec3(0.044, 0.102, 0.038), vec3(0.086, 0.165, 0.062), mossDetail);

    vec3 albedo = mix(humusCol, mossCol, mossMask * 0.80);
    albedo = mix(albedo, leafCol * (0.88 + 0.24 * leafVein), leafMask * 0.82);

    // Delicate hoar-frost rime dusting on raised moss tips & leaf rims
    float frostTip = smoothstep(0.62, 0.88, fbm2(p.xz * 22.0)) * (mossMask * 0.7 + leafMask * 0.5);
    albedo = mix(albedo, (uLightMode == 1) ? vec3(0.42) : vec3(0.42, 0.48, 0.52), frostTip * 0.32);

    float eps = 0.006;
    float m0 = fbm2(p.xz * 18.0);
    float mx = fbm2((p.xz + vec2(eps, 0.0)) * 18.0);
    float mz = fbm2((p.xz + vec2(0.0, eps)) * 18.0);
    vec3 nG = safeNorm(N - vec3(mx - m0, 0.0, mz - m0) * (0.0036 / eps));

    float ndl = sat(dot(nG, keyDir));
    float spec = ggxSpec(nG, V, keyDir, mix(0.32, mix(0.66, 0.24, leafMask), mossMask));

    vec3 col = albedo * (keyCol * ndl * sh * 0.70 + fillCol * (0.42 + 0.58 * nG.y) * ao * 0.92);
    col += keyCol * spec * (0.18 + 0.22 * leafMask) * sh;
    return max(vec3(0.0), col);
}

vec3 shadeDecayingWood(vec3 p, vec3 N, vec3 rd, float isBark, vec3 keyDir, vec3 keyCol, vec3 fillCol, vec3 rimDir, vec3 rimCol, float sh, float ao) {
    vec3 V = -rd;
    float s, rad, theta;
    branchCoords(p, s, rad, theta);

    // Fine longitudinal broadleaf wood fibers & tiny dark medullary ray pores feeding the hair ice!
    float grain1 = fbm2(vec2(s * 7.5, theta * 26.0));
    float grain2 = vnoise2(vec2(s * 32.0, theta * 74.0));
    float splinter = smoothstep(0.72, 0.94, vnoise2(vec2(s * 14.0, theta * 62.0)));
    // Tiny aligned radial medullary ray pores right on the bare damp wood surface
    float rayPores = smoothstep(0.68, 0.90, vnoise2(vec2(s * 54.0, theta * 88.0)));

    // Wet waterlogged mahogany-umber heartwood with crisp dark fiber streaks
    vec3 bareDark  = (uLightMode == 1) ? vec3(0.058) : vec3(0.054, 0.028, 0.017);
    vec3 bareLight = (uLightMode == 1) ? vec3(0.165) : vec3(0.175, 0.104, 0.060);
    vec3 bareWood  = mix(bareDark, bareLight, 0.26 + 0.46 * grain1 + 0.28 * grain2);
    bareWood *= (1.0 + 0.20 * splinter);

    // Subtle delicate pale frosty emerging hair-ice root fuzz & Exidiopsis effusa hyphae right on bare damp wood!
    float rootFuzz = smoothstep(0.64, 0.90, fbm2(vec2(s * 22.0, theta * 38.0) + 4.3)) * (1.0 - isBark) * smoothstep(-0.6, 0.6, cos(theta));
    bareWood = mix(bareWood, (uLightMode == 1) ? vec3(0.56) : vec3(0.54, 0.60, 0.64), rootFuzz * 0.42);

    // Craggy fissured dark bark with velvety olive-moss patches
    float barkCrack = smoothstep(0.62, 0.88, vnoise2(vec2(s * 11.0, theta * 18.0)));
    float barkMoss  = smoothstep(0.52, 0.78, fbm2(vec2(s * 6.5, theta * 5.5) - 2.1));
    vec3 barkCol = (uLightMode == 1) ? vec3(0.085) : vec3(0.072, 0.056, 0.044);
    barkCol *= (1.0 - 0.35 * barkCrack);
    vec3 lichenCol = (uLightMode == 1) ? vec3(0.19) : vec3(0.085, 0.165, 0.072);
    barkCol = mix(barkCol, lichenCol, barkMoss * 0.64);

    vec3 albedo = mix(bareWood, barkCol, isBark);
    albedo *= (1.0 - 0.34 * rayPores * (1.0 - isBark));

    // Crisp wood-fiber & bark-fissure micro-normal
    float eps = 0.003;
    float g0 = vnoise2(vec2(s * 32.0, theta * 68.0));
    float gs = vnoise2(vec2((s + eps) * 32.0, theta * 68.0));
    float gt = vnoise2(vec2(s * 32.0, (theta + eps * 4.0) * 68.0));
    vec3 eThLocal = vec3(0.0, -sin(theta), cos(theta));
    vec2 eThWXZ = rot2(-0.46) * eThLocal.xz;
    vec3 eThW = safeNorm(vec3(eThWXZ.x, eThLocal.y, eThWXZ.y));
    vec2 eAxWXZ = rot2(-0.46) * vec2(1.0, 0.0);
    vec3 eAxW = vec3(eAxWXZ.x, 0.0, eAxWXZ.y);
    vec3 nWood = safeNorm(N + eAxW * ((gs - g0) * 0.22) + eThW * ((gt - g0) * 0.38));

    float wetRough = mix(0.22, 0.56, isBark);
    float ndl = sat(dot(nWood, keyDir));
    float ndr = sat(dot(nWood, rimDir));
    float fres = 0.03 + 0.97 * safePow(1.0 - sat(dot(nWood, V)), 4.2);

    vec3 col = albedo * (keyCol * ndl * sh * 0.85 + fillCol * (0.40 + 0.60 * nWood.y) * ao * 0.95);
    col += albedo * rimCol * ndr * 0.28 * ao;
    col += keyCol * ggxSpec(nWood, V, keyDir, wetRough) * mix(0.68, 0.20, isBark) * sh;
    col += rimCol * ggxSpec(nWood, V, rimDir, 0.28) * 0.34;
    col += woodlandBackdrop(reflect(rd, nWood), keyDir, keyCol) * fres * mix(0.28, 0.10, isBark) * ao;

    return max(vec3(0.0), col);
}

// High-contrast silky parallel-filament Hair Ice shading (zero whiteout!)
vec3 shadeHairIce(vec3 p, vec3 N, vec3 rd, float strandVal, float extrudeFrac, vec3 hairTan, vec3 keyDir, vec3 keyCol, vec3 fillCol, vec3 rimDir, vec3 rimCol, float sh, float ao) {
    vec3 V = -rd;
    vec3 bitan = safeNorm(cross(hairTan, N));
    float phase = fract(uTime / 3.0);

    float s, rad, theta;
    branchCoords(p, s, rad, theta);
    float rOut = max(0.0, rad - (0.150 - 0.018 * s));
    vec3 fc, dummyT;
    evalHairFlow(s, theta, rOut, fc, dummyT);

    // Gossamer ultra-fine parallel silky hair-ice filament spectrum (strictly parallel along swept streamline!)
    float warp = 0.14 * (fbm2(vec2(fc.x * 2.8, fc.y * 1.1)) - 0.5);
    float sc = fc.x + warp;
    float fMed   = vnoise2(vec2(sc * 34.0,  fc.y * 1.4));
    float fFine  = vnoise2(vec2(sc * 135.0, fc.y * 2.8));
    float fMicro = vnoise2(vec2(sc * 330.0, fc.y * 5.0));
    float fGoss  = vnoise2(vec2(sc * 680.0, fc.y * 8.5));

    // Sharp transverse normal derivative across thousands of ultra-fine parallel ice threads!
    float dEps = 0.0007;
    float fFineR  = vnoise2(vec2((sc + dEps) * 135.0, fc.y * 2.8));
    float fMicroR = vnoise2(vec2((sc + dEps * 0.5) * 330.0, fc.y * 5.0));
    float fGossR  = vnoise2(vec2((sc + dEps * 0.3) * 680.0, fc.y * 8.5));
    float gStrand = (fFineR - fFine) * 5.5 + (fMicroR - fMicro) * 4.2 + (fGossR - fGoss) * 2.8;
    vec3 nSilk = safeNorm(N + bitan * clamp(gStrand, -0.68, 0.68));

    // High-contrast gossamer thread ridges vs deep cool glacial shadowed grooves between fine parallel hairs!
    float filamentCrevice = sat(0.14 * fMed + 0.32 * fFine + 0.32 * fMicro + 0.22 * fGoss);
    float sharpThread = smoothstep(0.42, 0.84, fMicro * 0.55 + fGoss * 0.45);
    float threadContrast = mix(0.36, 1.12, smoothstep(0.12, 0.86, filamentCrevice));

    // Cool icy-slate inter-filament shadows vs luminous pure spun-silk white gossamer hair crests!
    vec3 valleyCol = (uLightMode == 1) ? vec3(0.32) : vec3(0.32, 0.44, 0.56);
    vec3 crestCol  = (uLightMode == 1) ? vec3(0.92) : vec3(0.92, 0.96, 1.00);
    vec3 albedo = mix(valleyCol, crestCol, sat(smoothstep(0.16, 0.84, filamentCrevice) * 0.78 + sharpThread * 0.34));

    // Subtle dark wood-pore tint right at the emergence root (extrudeFrac < 0.16)
    vec3 rootCol = (uLightMode == 1) ? vec3(0.26) : vec3(0.28, 0.30, 0.34);
    albedo = mix(rootCol, albedo, smoothstep(0.0, 0.24, extrudeFrac) * 0.78 + 0.22);

    // Crisp directional lighting + cool sky ambient (calibrated so macro NEVER washes out!)
    float ndl = sat(dot(nSilk, keyDir));
    float wrapKey = sat((dot(nSilk, keyDir) + 0.22) / 1.22);
    float wrapRim = sat((dot(nSilk, rimDir) + 0.28) / 1.28);

    // Kajiya-Kay anisotropic silk-ribbon highlights running perpendicular to the combed ice strands!
    vec3 T1 = safeNorm(hairTan + nSilk * 0.08);
    vec3 T2 = safeNorm(hairTan - nSilk * 0.12);
    float kkKey1 = kajiyaKaySpec(T1, V, keyDir, 44.0) * smoothstep(0.25, 0.92, filamentCrevice);
    float kkKey2 = kajiyaKaySpec(T2, V, keyDir, 14.0) * threadContrast;
    float kkRim  = kajiyaKaySpec(T1, V, rimDir, 28.0) * smoothstep(0.20, 0.90, filamentCrevice);

    // Translucent spun-silk backlit rim scattering
    float tipAiry = smoothstep(0.18, 0.95, extrudeFrac);
    float fresSilk = safePow(1.0 - sat(dot(N, V)), 2.8);
    float backKey = safePow(sat(dot(V, safeNorm(-keyDir + N * 0.30))), 2.8);
    float backRim = safePow(sat(dot(V, safeNorm(-rimDir + N * 0.28))), 2.5);
    float backBoost = (uLightMode == 3) ? 1.80 : ((uLightMode == 2) ? 1.20 : 1.0);

    vec3 sssTint = (uLightMode == 1) ? vec3(0.70) : vec3(0.70, 0.86, 0.98);

    // Subtle animated silk-strand sparkle as dappled dawn light shifts
    float glintShift = 0.035 * sin(TAU * phase + fc.x * 9.0);
    float silkGlint = kajiyaKaySpec(safeNorm(hairTan + vec3(glintShift, 0.0, 0.0)), V, keyDir, 110.0)
                    * smoothstep(0.66, 0.96, filamentCrevice);

    vec3 col = vec3(0.0);
    col += albedo * keyCol * (0.45 * ndl + 0.35 * wrapKey) * (0.32 + 0.68 * sh) * ao * 0.56;
    col += albedo * fillCol * (0.38 + 0.62 * N.y) * (0.35 + 0.65 * ao) * 0.92;
    col += albedo * rimCol * wrapRim * 0.32 * (0.40 + 0.60 * ao);
    // Anisotropic silk ribbon sheen across combed filaments
    col += keyCol * (0.42 * kkKey1 + 0.16 * kkKey2) * (0.38 + 0.62 * sh) * ao;
    col += rimCol * kkRim * 0.36 * (0.45 + 0.55 * tipAiry);
    col += keyCol * silkGlint * 0.55 * (0.4 + 0.6 * sh);
    // Luminous translucent backlit silk edge halo
    col += sssTint * (keyCol * backKey * 0.42 + rimCol * backRim * 0.34 + fillCol * 0.16)
         * (0.30 + 0.70 * tipAiry) * (0.35 + 0.65 * fresSilk) * threadContrast * backBoost;

    return max(vec3(0.0), col);
}

// -----------------------------------------------------------------------------
// Drifting Cold Woodland Mist Overlay (Clamped to Solid Depth)
// -----------------------------------------------------------------------------
vec3 addForestMist(vec3 baseCol, vec3 ro, vec3 rd, float tSolid, vec3 keyDir, vec3 keyCol, vec3 fillCol) {
    float tMax = min(tSolid, 8.5);
    if (tMax < 1.3) return baseCol;

    float phase = fract(uTime / 3.0);
    vec3 drift = vec3(0.42 * sin(TAU * phase), 0.04 * cos(TAU * phase), 0.22 * cos(TAU * phase));

    vec3 accum = vec3(0.0);
    float trans = 1.0;
    float t = 1.25;
    const int STEPS = 12;
    float dt = (tMax - t) / float(STEPS);
    vec3 mistCol = (uLightMode == 1) ? vec3(0.36) : (fillCol * 0.85 + keyCol * 0.12);

    for (int i = 0; i < STEPS; i++) {
        vec3 sp = ro + rd * (t + 0.5 * dt);
        float distFade = smoothstep(1.35, 3.2, t) * (1.0 - smoothstep(6.0, 8.5, t));
        float hFade = exp(-sq((sp.y - 0.32) / 0.50));
        float n = vnoise3(sp * vec3(1.1, 2.2, 1.1) - drift);
        float dens = smoothstep(0.40, 0.86, n) * distFade * hFade * 0.08;
        if (dens > 1e-4) {
            float stepAbs = exp(-dens * dt);
            accum += trans * mistCol * (1.0 - stepAbs);
            trans *= stepAbs;
        }
        t += dt;
    }
    return baseCol * trans + accum;
}

// -----------------------------------------------------------------------------
// Raymarching & Bisection Refinement
// -----------------------------------------------------------------------------
float traceScene(vec3 ro, vec3 rd, out float hitMat, out float auxA, out float auxB, out vec3 hairTan) {
    float t = 0.015;
    float tPrev = 0.015;
    hitMat = -1.0;
    auxA = 0.0;
    auxB = 0.0;
    hairTan = vec3(0.0, 1.0, 0.0);

    for (int i = 0; i < 160; i++) {
        vec3 p = ro + rd * t;
        float a, b;
        vec3 hT;
        vec2 res = mapScene(p, a, b, hT);
        float d = res.x;
        float eps = 0.00055 + 0.00030 * t;

        if (d < eps) {
            if (d < 0.0) {
                float lo = tPrev;
                float hi = t;
                for (int bStep = 0; bStep < 5; bStep++) {
                    float mid = 0.5 * (lo + hi);
                    if (mapDist(ro + rd * mid) < 0.0) hi = mid;
                    else lo = mid;
                }
                t = hi;
            }
            vec2 fRes = mapScene(ro + rd * t, auxA, auxB, hairTan);
            hitMat = fRes.y;
            return t;
        }

        tPrev = t;
        float stepLen = clamp(d * 0.52, 0.00025, 0.24);
        t += stepLen;
        if (t > FAR) break;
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
    float sway = 0.035 * sin(TAU * phase);
    if (uCamMode == 1) {
        // ~2.5x Macro close-up framing the bare wet mahogany wood, peeling mossy bark edge,
        // and thousands of gossamer silky parallel hair-ice filaments emerging from the wood pores!
        ro = vec3(-0.36 + sway * 0.30, 0.54, -0.84);
        ta = vec3(-0.22, 0.21, 0.04);
        focal = 2.42;
    } else {
        // Hero 3/4 diagonal woodland perspective along the mossy decaying branch & silky hair-ice locks
        ro = vec3(0.32 + sway, 0.78, -1.64);
        ta = vec3(-0.04, 0.22, 0.02);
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

    vec3 bgCol = woodlandBackdrop(rd, keyDir, keyCol);

    float hitMat, auxA, auxB;
    vec3 hairTan;
    float t = traceScene(ro, rd, hitMat, auxA, auxB, hairTan);

    vec3 col;
    float tSolid = FAR;
    if (t > 0.0) {
        tSolid = t;
        vec3 p = ro + rd * t;
        float pxSize = t / (focal * 0.5 * minRes);
        vec3 N = calcNormal(p, clamp(pxSize * 0.62, 0.0004, 0.0020));

        float sh = softShadow(p + N * 0.014, keyDir, 3.2);
        float ao = calcAO(p, N);

        if (hitMat > 1.5) {
            col = shadeHairIce(p, N, rd, auxA, auxB, hairTan, keyDir, keyCol, fillCol, rimDir, rimCol, sh, ao);
        } else if (hitMat > 0.5) {
            col = shadeDecayingWood(p, N, rd, auxA, keyDir, keyCol, fillCol, rimDir, rimCol, sh, ao);
        } else {
            col = shadeForestFloor(p, N, rd, keyDir, keyCol, fillCol, sh, ao);
        }

        float fog = 1.0 - exp(-sq(max(t - 1.6, 0.0) * 0.145));
        col = mix(col, bgCol, clamp(fog, 0.0, 0.94));
    } else {
        col = bgCol;
    }

    col = addForestMist(col, ro, rd, tSolid, keyDir, keyCol, fillCol);

    // Subtle atmospheric shadow floor (lumMin >= 4)
    col += (uLightMode == 1) ? vec3(0.010) : vec3(0.007, 0.009, 0.010);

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

    vec3 mapped = acesFilm(linear * 0.94);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        srgb = vec3(srgb.g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
