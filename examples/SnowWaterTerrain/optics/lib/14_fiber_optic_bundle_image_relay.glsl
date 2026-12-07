#version 300 es
// Fiber optic bundle image relay: curved coherent fused glass-fiber image conduit
// tapering from a backlit resolution target stage on the bench to an elevated
// polished output face, relaying a live moving pattern across hexagonal TIR cores.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 18.0;

// Optical lightbox stage & curved coherent bundle geometry
const float STAGE_TOP_Y = 0.115;
const float ARC_CX = 0.88;
const float ARC_CY = STAGE_TOP_Y;
const float ARC_R = 1.24;
const float ARC_THETA_MAX = 0.96; // ~55 deg bend
const float R_IN = 0.35;          // Input bundle radius resting flush on target
const float R_OUT = 0.45;         // Output bundle radius (1.28x coherent magnifying taper)
const float IOR_FACE = 1.62;      // High-index lead/lanthanum flint core glass

// -----------------------------------------------------------------------------
// Math & SDF Utilities
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Bundle arc coordinates:
// returns vec4(theta, uRad, vZ, localBundleRadius)
vec4 bundleCoords(vec3 p) {
    float dx = ARC_CX - p.x;
    float dy = p.y - ARC_CY;
    float rArc = length(vec2(dx, dy));
    float theta = atan(dy, dx);
    float uRad = rArc - ARC_R;
    float vZ = p.z;
    float tFrac = clamp(theta / ARC_THETA_MAX, 0.0, 1.0);
    float rad = mix(R_IN, R_OUT, tFrac);
    return vec4(theta, uRad, vZ, rad);
}

// Signed distance to the curved tapered coherent fiber-optic conduit
float sdBundle(vec3 p) {
    vec4 bc = bundleCoords(p);
    float theta = bc.x;
    float uRad = bc.y;
    float vZ = bc.z;
    float rad = bc.w;

    // Cross-sectional radial distance inside the tapered tube
    float dRad = length(vec2(uRad, vZ)) - rad;

    // Exact axial end-cap planes at theta = 0 (input foot) and theta = ARC_THETA_MAX (output face)
    float s0 = -(p.y - STAGE_TOP_Y); // theta < 0 below stage
    vec2 pOutC = vec2(ARC_CX - ARC_R * cos(ARC_THETA_MAX), ARC_CY + ARC_R * sin(ARC_THETA_MAX));
    vec2 tOut = vec2(sin(ARC_THETA_MAX), cos(ARC_THETA_MAX));
    float s1 = dot(p.xy - pOutC, tOut); // positive past output plane

    // Crisp 45-deg micro-bevel around the polished output face rim
    float dBevel = ((dRad + 0.014) + (s1 + 0.014)) * 0.7071 - 0.010;
    float dArc = max(max(dRad, max(s0, s1)), dBevel);
    // Conservative Lipschitz factor because of taper and curvature
    return dArc * 0.85;
}

// Material IDs:
// 0 = Optical table bench
// 1 = Curved coherent fiber-optic bundle (side wall + polished output face)
// 2 = Black-anodized machined aluminum (lightbox housing, clamp collar, stage frame)
// 3 = Brushed brass (retaining rings, locking knob, stage fasteners)
// 4 = Brushed stainless steel (support post)
// 5 = Backlit high-contrast resolution target glass plate on stage
vec2 mapHero(vec3 p) {
    vec2 res = vec2(FAR, -1.0);

    // 1. Curved coherent fiber-optic image conduit
    res = opU(res, vec2(sdBundle(p), 1.0));

    // 2. Illuminated optical target lightbox stage on the bench (centered near input foot X=-0.36)
    {
        vec3 sp = p - vec3(-0.32, 0.056, 0.0);
        float dStage = sdBox(sp, vec3(0.96, 0.056, 0.68), 0.014);
        // Recessed window for backlit target glass
        float dRecess = sdBox(p - vec3(-0.36, STAGE_TOP_Y + 0.008, 0.0), vec3(0.76, 0.016, 0.56), 0.008);
        dStage = max(dStage, -dRecess);
        res = opU(res, vec2(dStage, 2.0));

        // Backlit target glass top surface at y = STAGE_TOP_Y
        float dTarget = sdBox(p - vec3(-0.36, STAGE_TOP_Y - 0.008, 0.0), vec3(0.76, 0.008, 0.56), 0.004);
        res = opU(res, vec2(dTarget, 5.0));

        // Four brass corner alignment screws on lightbox bezel
        vec3 fp = vec3(abs(p.x + 0.32) - 0.88, p.y - 0.114, abs(p.z) - 0.60);
        float dFast = sdCylinderY(fp, 0.022, 0.006, 0.002);
        res = opU(res, vec2(dFast, 3.0));
    }

    // 3. Mid-span machined anodized support collar & optical post (clamping conduit at theta ~ 0.44)
    {
        float thMid = 0.44;
        vec2 cMid = vec2(ARC_CX - ARC_R * cos(thMid), ARC_CY + ARC_R * sin(thMid));
        vec2 tMid = vec2(sin(thMid), cos(thMid));
        vec2 nMid = vec2(-cos(thMid), sin(thMid));
        vec3 rel = p - vec3(cMid.x, cMid.y, 0.0);
        // Local collar coordinates: xL along bundle tangent, yL along bend normal, zL = p.z
        float xL = dot(rel.xy, tMid);
        float yL = dot(rel.xy, nMid);
        float zL = rel.z;
        float rMid = mix(R_IN, R_OUT, thMid / ARC_THETA_MAX);

        // Collar ring around bundle (uOpen retracts/opens upper half of clamp collar)
        float rho = length(vec2(yL, zL));
        float dCollar = max(abs(xL) - 0.095, rho - (rMid + 0.068));
        dCollar = max(dCollar, -(rho - (rMid + 0.004)));
        // Rounding
        dCollar = length(max(vec2(abs(xL) - 0.085, max(rho - (rMid + 0.058), -(rho - (rMid + 0.010)))), 0.0)) - 0.010;
        if (uOpen > 0.01) {
            // Split open top-front cap of clamp collar
            float cutD = (yL + zL * 0.4) - mix(0.60, -0.05, clamp(uOpen, 0.0, 1.0));
            dCollar = max(dCollar, cutD);
        }
        res = opU(res, vec2(dCollar, 2.0));

        // Brass retaining trim bands flanking the collar
        float dBand = max(abs(abs(xL) - 0.088) - 0.010, max(rho - (rMid + 0.072), -(rho - (rMid + 0.006))));
        if (uOpen > 0.01) {
            float cutD = (yL + zL * 0.4) - mix(0.60, -0.05, clamp(uOpen, 0.0, 1.0));
            dBand = max(dBand, cutD);
        }
        res = opU(res, vec2(dBand, 3.0));

        // Vertical stainless support post bolted cleanly OUTSIDE the right edge of the lightbox stage
        float postX = 0.78;
        // Sleek cantilevered anodized support arm spanning from the bench post to the mid-span clamp collar
        float armY = cMid.y - 0.10;
        float dArm = sdBox(p - vec3(0.5 * (cMid.x + postX) + 0.08, armY, 0.0), vec3(0.5 * (postX - cMid.x) - 0.02, 0.042, 0.068), 0.010);
        float dPost = sdCylinderY(p - vec3(postX, armY * 0.5, 0.0), 0.052, armY * 0.5, 0.005);
        float dFoot = sdCylinderY(p - vec3(postX, 0.036, 0.0), 0.175, 0.036, 0.010);
        res = opU(res, vec2(min(dArm, dFoot), 2.0));
        res = opU(res, vec2(dPost, 4.0));

        // Brass lock thumbscrew on support post collar
        float dThumb = sdCylinderY(vec3(p.x - postX, p.z - 0.115, p.y - (armY - 0.02)), 0.038, 0.028, 0.006);
        res = opU(res, vec2(dThumb, 3.0));
    }

    // 4. Thin precision brass bezel sleeve right around the base input foot
    {
        vec3 bp = p - vec3(ARC_CX - ARC_R, STAGE_TOP_Y + 0.032, 0.0);
        float rFoot = length(bp.xz);
        float dFootBezel = max(abs(bp.y) - 0.030, max(rFoot - (R_IN + 0.035), -(rFoot - (R_IN + 0.004))));
        res = opU(res, vec2(dFootBezel, 3.0));
    }

    return res;
}

vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    if (p.y < hero.x) return vec2(p.y, 0.0);
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
// Live Illuminated Resolution Target Pattern (Evaluated at Input Plane XZ)
// -----------------------------------------------------------------------------
// Center of bundle input foot is at inputC = (ARC_CX - ARC_R, 0.0) = (-0.36, 0.0).
// Target extends over X in [-1.12, 0.40], Z in [-0.56, 0.56] so both the exposed
// surrounding chart AND the relayed core pattern inside R_IN = 0.35 are visible!
vec3 evalTargetPattern(vec2 xz, int mode) {
    vec2 inputC = vec2(ARC_CX - ARC_R, 0.0);
    vec2 q = xz - inputC;

    // Seamless 3.0s motion: target reticle rotates + subtle linear vernier sweep
    float phase = fract(uTime / 3.0);
    float ang = TAU * phase; // full 360 deg rotation every 3.0s!
    // At t=1.2 (phase=0.4): ang = 144 deg; at t=2.2 (phase=0.733): ang = 264 deg -> vivid unmistakable rotation!
    vec2 qRot = rot2(ang) * q;

    // Deep backlit laboratory navy-charcoal glass background for high pattern contrast
    vec3 col = vec3(0.026, 0.042, 0.064);

    // Fine calibrated coordinate grid across the whole lightbox stage
    vec2 gCell = abs(fract(q / 0.12 + 0.5) - 0.5) * 0.12;
    float gridLine = 1.0 - smoothstep(0.0022, 0.0050, min(gCell.x, gCell.y));
    col = mix(col, vec3(0.12, 0.19, 0.28), gridLine * 0.65);

    // Outer reference rings visible around the bundle input foot on the bench
    float r = length(q);
    float outerRing1 = 1.0 - smoothstep(0.006, 0.012, abs(r - 0.44));
    float outerRing2 = 1.0 - smoothstep(0.004, 0.009, abs(r - 0.53));
    col = mix(col, vec3(0.55, 0.72, 0.85), max(outerRing1, outerRing2 * 0.65));

    // Radial spokes extending from center past the input foot (so you see the spokes continue!)
    float spokeAng = atan(qRot.y, qRot.x);
    float spokeDist = abs(fract(spokeAng * 6.0 / TAU + 0.5) - 0.5) / 6.0 * TAU * max(r, 0.04);
    float spokeMask = (1.0 - smoothstep(0.005, 0.010, spokeDist)) * smoothstep(0.10, 0.14, r) * smoothstep(0.56, 0.52, r);
    col = mix(col, vec3(0.32, 0.52, 0.66), spokeMask * 0.55);

    // BOLD HIGH-CONTRAST CENTRAL GRAPHICS (relayed through the fiber bundle!)
    // 1. Bright crisp warm-white bullseye ring at r = 0.235
    float ringMain = 1.0 - smoothstep(0.018, 0.026, abs(r - 0.235));
    col = mix(col, vec3(0.92, 0.96, 1.00), ringMain);

    // 2. Bold vermilion-amber directional arrow/chevron pointing along +qRot.x
    //    Extends out to r = 0.54 so its arrowhead clearly pokes OUT on the bench too!
    float shaft = (1.0 - smoothstep(0.022, 0.030, abs(qRot.y))) * step(-0.24, qRot.x) * step(qRot.x, 0.52);
    float head = step(0.16, qRot.x) * (1.0 - smoothstep(-0.004, 0.006, abs(qRot.y) - (0.54 - qRot.x) * 0.48));
    float arrowMask = max(shaft, head);
    col = mix(col, vec3(1.18, 0.34, 0.05), arrowMask);

    // 3. Bright luminous cyan-teal 3-bar USAF resolution group (extends slightly past input rim too)
    vec2 barP = qRot - vec2(-0.10, 0.13);
    float inBarBox = step(abs(barP.x), 0.11) * step(abs(barP.y), 0.085);
    float bars = step(0.0, sin(barP.y * 105.0)) * inBarBox;
    col = mix(col, vec3(0.08, 0.96, 0.88), bars * 0.95);
    // Matching outer cyan registration arc visible on bench at r = 0.48
    float cyanOuter = (1.0 - smoothstep(0.014, 0.022, abs(r - 0.48))) * smoothstep(0.15, 0.35, qRot.y / max(r, 0.01)) * step(qRot.x, 0.05);
    col = mix(col, vec3(0.08, 0.92, 0.86), cyanOuter);

    // 4. Warm golden-amber calibration block in lower quadrant + matching outer amber tab on bench
    vec2 dotP = qRot - vec2(-0.11, -0.13);
    float dotMask = 1.0 - smoothstep(0.058, 0.068, length(dotP));
    col = mix(col, vec3(1.08, 0.78, 0.12), dotMask);
    float amberOuter = (1.0 - smoothstep(0.014, 0.022, abs(r - 0.48))) * smoothstep(0.15, 0.35, -qRot.y / max(r, 0.01)) * step(qRot.x, 0.05);
    col = mix(col, vec3(1.05, 0.76, 0.12), amberOuter);

    // 5. Crisp central glowing fiducial bullseye dot
    float cDot = 1.0 - smoothstep(0.032, 0.042, r);
    col = mix(col, vec3(1.05, 0.98, 0.90), cDot);

    // Soft outer border vignette on lightbox plate
    vec2 edgeD = abs(xz - vec2(-0.36, 0.0)) / vec2(0.76, 0.56);
    float vig = 1.0 - smoothstep(0.84, 1.0, max(edgeD.x, edgeD.y));
    col *= (0.45 + 0.55 * vig);

    if (mode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g * 0.55);
    }
    return col;
}

// -----------------------------------------------------------------------------
// Hexagonal Fused Optical Fiber Core Lattice (Exact Closest Hex Center)
// -----------------------------------------------------------------------------
// Input: normalized bundle cross-section coord f in unit disk (|f| <= 1)
// Output: vec4(cellCenter.xy, distToCenterInCellUnits, cellHash)
vec4 hexFiberLattice(vec2 f, float pitch) {
    vec2 p = f / pitch;
    const vec2 s = vec2(1.0, 1.7320508);
    vec2 h = 0.5 * s;

    vec2 a = mod(p, s) - h;
    vec2 b = mod(p - h, s) - h;
    vec2 gv = (dot(a, a) < dot(b, b)) ? a : b;
    vec2 id = p - gv; // exact hex center in lattice units
    vec2 centerF = id * pitch;
    float d = length(gv); // distance from core center in units of pitch (max ~0.577)
    float cid = hash21(floor(id * 2.0 + 0.5));
    return vec4(centerF, d, cid);
}

// -----------------------------------------------------------------------------
// Studio Lighting & Environment
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        keyDir = normalize(vec3(0.25, 0.30, 0.92));
        keyCol = vec3(2.8, 2.55, 2.25);
        rimDir = normalize(vec3(-0.78, 0.42, -0.46));
        rimCol = vec3(0.75, 0.96, 1.25);
        envGain = 0.65;
    } else if (mode == 3) {
        keyDir = normalize(vec3(-0.62, 0.48, -0.62));
        keyCol = vec3(3.0, 2.95, 2.85);
        rimDir = normalize(vec3(0.65, 0.52, 0.55));
        rimCol = vec3(0.55, 0.72, 0.90);
        envGain = 0.88;
    } else if (mode == 1) {
        keyDir = normalize(vec3(0.35, 0.78, 0.52));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(-0.65, 0.48, -0.58));
        rimCol = vec3(1.1);
        envGain = 0.94;
    } else {
        keyDir = normalize(vec3(0.32, 0.78, 0.54));
        keyCol = vec3(2.30, 2.25, 2.18);
        rimDir = normalize(vec3(-0.68, 0.48, -0.55));
        rimCol = vec3(0.95, 1.15, 1.40);
        envGain = 0.90;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    vec3 base = mix(vec3(0.048, 0.058, 0.072), vec3(0.16, 0.19, 0.24), smoothstep(-0.15, 0.75, d.y));
    float blur = 0.06 + rough * 0.62;
    vec2 uv = d.xz / max(0.18, d.y);
    float above = smoothstep(0.05, 0.25, d.y);

    float softbox = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.25) - 0.85, abs(uv.y + 0.15) - 0.60));
    float strip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 1.15) - 0.22, abs(uv.y - 0.10) - 1.30));

    // At the environment pole the surface normal has no azimuth.
    float az = dot(d.xz, d.xz) > 1e-12 ? atan(d.z, d.x) : 0.0;
    float win1 = exp(-sq((az - 0.85) / (0.16 + rough * 0.45))) * smoothstep(-0.05, 0.18, d.y) * smoothstep(0.75, 0.30, d.y);
    float win2 = exp(-sq((az + 2.15) / (0.18 + rough * 0.52))) * smoothstep(-0.05, 0.18, d.y) * smoothstep(0.70, 0.28, d.y);

    vec3 env = base;
    env += above * (vec3(1.50, 1.46, 1.40) * softbox + vec3(1.10, 1.35, 1.65) * strip);
    env += vec3(1.42, 1.48, 1.56) * win1 + vec3(0.95, 1.12, 1.34) * win2;

    if (mode == 2) {
        env *= 0.62;
        env += vec3(1.85, 1.65, 1.40) * exp(-sq((az - 1.25) / (0.12 + rough * 0.35))) * smoothstep(-0.05, 0.20, d.y) * smoothstep(0.55, 0.18, d.y);
    } else if (mode == 3) {
        env += vec3(2.15, 2.10, 2.02) * exp(-sq((az + 2.35) / (0.28 + rough * 0.45))) * smoothstep(-0.05, 0.32, d.y);
    } else if (mode == 1) {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

// -----------------------------------------------------------------------------
// Raymarching, Shadows, AO & PBR
// -----------------------------------------------------------------------------
vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 150; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00055) {
            if (h.x < 0.0 && i > 0) {
                float a = tPrev, b = t;
                for (int k = 0; k < 4; k++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m).x < 0.0) b = m; else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.76, 0.00022, 0.30);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 36; i++) {
        vec2 h = mapHero(p + ldir * t);
        res = min(res, clamp(5.5 * h.x / t, 0.0, 1.0));
        if (res < 0.02) break;
        t += max(h.x * 0.85, 0.015);
        if (t > 3.5) break;
    }
    return clamp(res, 0.05, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.024 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.24, 1.0);
}

float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

vec3 F_Schlick(float cosT, vec3 F0) {
    float x = clamp(1.0 - cosT, 0.0, 1.0);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 shadePBR(vec3 p, vec3 n, vec3 v, vec3 baseCol, float metal, float rough, float ao, vec3 keyDir, vec3 keyCol, vec3 rimDir, vec3 rimCol, float envGain, int mode) {
    float a = max(rough * rough, 0.02);
    vec3 F0 = mix(vec3(0.04), baseCol, metal);
    float NoV = max(dot(n, v), 0.001);
    float sh = calcShadow(p + n * 0.014, keyDir);

    vec3 H1 = normalize(v + keyDir);
    float NoL1 = max(dot(n, keyDir), 0.0);
    float NoH1 = max(dot(n, H1), 0.0);
    float VoH1 = max(dot(v, H1), 0.0);
    vec3 F1 = F_Schlick(VoH1, F0);
    float spec1 = D_GGX(NoH1, a) / (4.0 * (NoL1 + 0.14) * (NoV + 0.14));
    vec3 diff1 = (1.0 - F1) * (1.0 - metal) * baseCol / PI;
    vec3 direct = (diff1 + F1 * min(spec1, 4.0)) * keyCol * NoL1 * sh;

    vec3 H2 = normalize(v + rimDir);
    float NoL2 = max(dot(n, rimDir), 0.0);
    float NoH2 = max(dot(n, H2), 0.0);
    float VoH2 = max(dot(v, H2), 0.0);
    vec3 F2 = F_Schlick(VoH2, F0);
    float spec2 = D_GGX(NoH2, a) / (4.0 * (NoL2 + 0.14) * (NoV + 0.14));
    vec3 diff2 = (1.0 - F2) * (1.0 - metal) * baseCol / PI;
    direct += (diff2 + F2 * min(spec2, 4.0)) * rimCol * NoL2;

    vec3 R = reflect(-v, n);
    vec3 envS = studioEnv(R, rough, mode);
    vec3 envD = studioEnv(n, 0.85, mode);
    vec3 Fv = F_Schlick(NoV, F0);
    vec3 ibl = ((1.0 - metal) * (1.0 - Fv) * baseCol * envD * 0.50 + Fv * envS * mix(0.85, 0.35, rough)) * envGain * ao;

    return max(vec3(0.0), direct + ibl);
}

// -----------------------------------------------------------------------------
// Coherent Fused Fiber-Optic Bundle Shading (Output Face + Striated Glass Side)
// -----------------------------------------------------------------------------
vec3 shadeFiberBundle(vec3 p, vec3 n, vec3 rd, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;

    vec4 bc = bundleCoords(p);
    float theta = bc.x;
    float rad = bc.w;
    vec2 fCoord = vec2(bc.y, bc.z) / max(rad, 1e-4); // normalized unit-disk fiber coordinate!

    // Detect polished output endface vs chamfered rim vs curved cylindrical fiber wall
    vec3 outNormal = vec3(sin(ARC_THETA_MAX), cos(ARC_THETA_MAX), 0.0);
    float faceAlign = dot(n, outNormal);
    float isOutputFace = smoothstep(0.92, 0.992, faceAlign) * smoothstep(ARC_THETA_MAX - 0.08, ARC_THETA_MAX - 0.015, theta);

    float cosI = clamp(dot(v, n), 0.001, 1.0);
    float f0 = sq((IOR_FACE - 1.0) / (IOR_FACE + 1.0));
    float fresnel = f0 + (1.0 - f0) * pow(1.0 - cosI, 5.0);

    // Specular glass reflections (sweeping across polished output face & glossy curved body)
    vec3 R = reflect(rd, n);
    vec3 envR = studioEnv(R, mix(0.09, 0.025, isOutputFace), mode) * envGain;
    vec3 H1 = normalize(v + keyDir);
    vec3 H2 = normalize(v + rimDir);
    float specHi = pow(max(dot(n, H1), 0.0), mix(110.0, 240.0, isOutputFace)) * 1.15;
    float specRim = pow(max(dot(n, H2), 0.0), 80.0) * 0.55;
    vec3 reflCol = envR + keyCol * specHi + rimCol * specRim;

    // --- Case A: Polished Output Face (Hexagonal TIR Core Image Relay!) ---
    vec3 faceCol = vec3(0.0);
    if (isOutputFace > 0.01) {
        // Hexagonal pitch = 0.064 -> ~31 distinct circular cores across diameter!
        // Crystal-clear in Hero and razor-sharp individual core/cladding/EMA in Macro!
        float pitch = 0.064;
        vec4 hx = hexFiberLattice(fCoord, pitch);
        vec2 cellCenterF = hx.xy;
        float rCell = hx.z; // 0 at core center, 0.5 at tangent between neighbors
        float cid = hx.w;

        // Map this exact fiber's center coordinate back to the bench input plane (theta = 0)!
        // Notice: EVERY pixel inside the same fiber core samples the EXACT SAME input coordinate ->
        // true coherent point-to-point spatial quantization with ZERO parallax!
        vec2 inputXZ = vec2(ARC_CX - (ARC_R + cellCenterF.x * R_IN), cellCenterF.y * R_IN);
        vec3 relayed = evalTargetPattern(inputXZ, mode);

        // Individual fiber structure:
        //   rCell < 0.385 : high-index glass core carrying TIR guided light
        //   0.385..0.445  : thin low-index glass cladding ring
        //   > 0.445       : jet-black EMA (Extra-Mural Absorber) interstitial webbing
        float coreMask = 1.0 - smoothstep(0.360, 0.395, rCell);
        float cladRing = smoothstep(0.375, 0.400, rCell) * (1.0 - smoothstep(0.435, 0.460, rCell));

        // Authentic TIR radial mode profile inside each circular glass core (bright core + delicate TIR cladding ring!)
        float rNorm = clamp(rCell / 0.385, 0.0, 1.0);
        float modeProf = 0.84 + 0.28 * (1.0 - rNorm * rNorm) + 0.14 * exp(-sq((rNorm - 0.86) / 0.10));
        // Subtle fiber-to-fiber transmission efficiency variation (~6%) + 0.5% authentic dark dead fibers
        float txEff = (0.94 + 0.12 * fract(cid * 17.3)) * step(0.006, cid);

        // Numerical Aperture (NA ~ 0.66) directional acceptance rolloff for real optical fibers
        float naGain = 0.45 + 0.55 * smoothstep(0.18, 0.85, cosI);

        // Outer glass ferrule margin cleanly frames the circular fiber array
        float inBundleDisk = 1.0 - smoothstep(0.955, 0.995, length(cellCenterF));

        vec3 emaBase = (mode == 1) ? vec3(0.022) : vec3(0.012, 0.016, 0.022);
        vec3 cladCol = (mode == 1) ? vec3(0.095) : vec3(0.065, 0.095, 0.118);
        float relayGain = (mode == 1) ? 0.68 : 1.44;

        vec3 coreLight = relayed * modeProf * txEff * naGain * relayGain * inBundleDisk;
        faceCol = emaBase + cladCol * cladRing + coreLight * coreMask;

        // Crisp oblique laboratory softbox sheen across the optically-flat polished glass output face
        float glassPane = smoothstep(0.32, 0.14, abs(fCoord.x * 0.62 + fCoord.y * 0.78 - 0.38));
        faceCol += ((mode == 1) ? vec3(0.16) : vec3(0.14, 0.18, 0.22)) * glassPane * (0.45 + 0.55 * cladRing);
    }

    // --- Case B: Curved Cylindrical Glass Side Wall (Silky High-Gloss Fused Glass Micro-Fibers!) ---
    vec3 sideCol = vec3(0.0);
    if (isOutputFace < 0.99) {
        float ao = calcAO(p, n);
        // Ultra-fine silky fused glass fiber micro-strands (240 + 480 harmonic, NOT coarse corrugated stripes!)
        float phi = atan(bc.z, bc.y);
        float s1 = 0.5 + 0.5 * cos(phi * 220.0);
        float s2 = 0.5 + 0.5 * cos(phi * 440.0 + 1.3);
        float silkyFiber = 0.78 + 0.14 * s1 + 0.08 * s2;
        float fiberEdge = smoothstep(0.05, 0.25, fract(phi * 110.0 / TAU)) * smoothstep(0.95, 0.75, fract(phi * 110.0 / TAU));

        // Sample the outer-rim fiber's guided color so subtle internal light leakage matches the live target!
        vec2 rimF = normalize(vec2(bc.y, bc.z) + vec2(1e-5)) * 0.92;
        vec2 rimInXZ = vec2(ARC_CX - (ARC_R + rimF.x * R_IN), rimF.y * R_IN);
        vec3 rimGuided = evalTargetPattern(rimInXZ, mode);

        // Deep glossy obsidian-crown fused optical glass body with silky anisotropic longitudinal sheen!
        vec3 glassBody = (mode == 1) ? vec3(0.048) : vec3(0.026, 0.044, 0.058);
        vec3 tangent = normalize(vec3(sin(theta), cos(theta), 0.0));
        float aniso1 = pow(max(1.0 - abs(dot(H1, tangent)), 0.0), 32.0) * max(dot(n, keyDir), 0.0);
        float aniso2 = pow(max(1.0 - abs(dot(H2, tangent)), 0.0), 22.0) * max(dot(n, rimDir), 0.0);
        vec3 strandSheen = ((mode == 1) ? vec3(0.42) : vec3(0.38, 0.56, 0.66)) * silkyFiber * (0.14 + 0.95 * aniso1 + 0.45 * aniso2);

        // Subtle guided light glowing internally along the outermost curved glass fibers (strongest near input & bend)
        float leakGain = (mode == 1) ? 0.05 : 0.34;
        vec3 internalLeak = rimGuided * (0.45 + 0.55 * fiberEdge) * leakGain * (0.50 + 0.50 * exp(-theta * 1.2));

        // Razor-crisp polished crown-glass 45-deg bevel ring catching cyan-silver internal edge caustic
        float bevelBand = smoothstep(0.42, 0.86, faceAlign) * (1.0 - isOutputFace);
        vec3 bevelCol = ((mode == 1) ? vec3(0.45) : vec3(0.32, 0.68, 0.74)) * bevelBand * 0.95;

        sideCol = (glassBody * silkyFiber + strandSheen + internalLeak + bevelCol) * ao;
    }

    vec3 bodyCol = mix(sideCol, faceCol, isOutputFace);
    // Keep curved glass side glossy & translucent while keeping polished output face crisp so hex cores pop!
    float reflMix = mix(clamp(fresnel * 1.05 + 0.12, 0.14, 0.86), clamp(fresnel * 0.72 + 0.05, 0.06, 0.58), isOutputFace);
    vec3 col = mix(bodyCol, reflCol, reflMix);

    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Opaque Bench, Lightbox & Hardware Shading
// -----------------------------------------------------------------------------
vec3 shadeOpaque(vec3 p, vec3 n, vec3 rd, float matId, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;
    float ao = calcAO(p, n);

    vec3 baseCol = vec3(0.12);
    float metal = 0.0;
    float rough = 0.45;
    vec3 emissive = vec3(0.0);

    if (matId < 0.5) {
        // Matte dark anodized optical table
        vec2 gp = p.xz;
        vec2 cell = fract(gp / 0.38 + 0.5) - 0.5;
        float rHole = length(cell) * 0.38;
        float holeMask = 1.0 - smoothstep(0.016, 0.022, rHole);
        float rad = exp(-0.15 * dot(gp, gp));
        baseCol = vec3(0.032, 0.040, 0.050) * (0.76 + 0.52 * rad);
        baseCol = mix(baseCol, vec3(0.015, 0.019, 0.024), holeMask * 0.85);
        metal = 0.06;
        rough = 0.70;
    } else if (matId < 2.5) {
        // Black-anodized machined aluminum (lightbox frame, clamp collar, post base)
        float brushed = 0.94 + 0.07 * sin(p.x * 180.0 + p.z * 90.0);
        baseCol = vec3(0.060, 0.068, 0.078) * brushed;
        metal = 0.76;
        rough = 0.27;
    } else if (matId < 3.5) {
        // Warm brushed precision brass (bezel collars, locking thumbscrew, corner fasteners)
        baseCol = vec3(0.78, 0.58, 0.24);
        metal = 0.91;
        rough = 0.21;
    } else if (matId < 4.5) {
        // Brushed stainless steel post
        baseCol = vec3(0.66, 0.69, 0.73);
        metal = 0.92;
        rough = 0.19;
    } else {
        // Backlit high-contrast optical resolution target plate on lightbox stage
        vec3 pat = evalTargetPattern(p.xz, mode);
        baseCol = vec3(0.04, 0.05, 0.06);
        metal = 0.04;
        rough = 0.14;
        float emGain = (mode == 1) ? 0.55 : 1.12;
        emissive = pat * emGain;
    }

    if (mode == 1) {
        baseCol = vec3(dot(baseCol, vec3(0.2126, 0.7152, 0.0722)));
    }

    vec3 col = shadePBR(p, n, v, baseCol, metal, rough, ao, keyDir, keyCol, rimDir, rimCol, envGain, mode) + emissive;
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Narkowicz 2015)
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Camera & Main
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(1.0, min(uResolution.y, uResolution.x * 0.75));

    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // Macro close-up: tight view right onto the polished output face & bevel, resolving
        // individual circular TIR cores, cladding rings, black EMA webbing, and side fiber strands
        vec2 pOutC = vec2(ARC_CX - ARC_R * cos(ARC_THETA_MAX), ARC_CY + ARC_R * sin(ARC_THETA_MAX));
        ro = vec3(pOutC.x + 1.05, pOutC.y + 0.58, 0.72);
        ta = vec3(pOutC.x - 0.04, pOutC.y - 0.02, -0.02);
        focal = 2.65;
    } else {
        // Hero 3/4 view: shows backlit moving target stage on bench (left-bottom), curved coherent
        // fiber bundle clamped on post, AND the elevated output face clearly facing the viewer!
        ro = vec3(1.62, 1.98, 2.38);
        ta = vec3(-0.08, 0.62, -0.02);
        focal = 2.48;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.040, 0.050, 0.064), vec3(0.086, 0.106, 0.130), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeFiberBundle(p, n, rd, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, uLightMode);
        }
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.042 * max(hit.x - 2.6, 0.0) * max(hit.x - 2.6, 0.0));
            col = mix(col, bg, clamp(fog, 0.0, 0.96));
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    vec3 mapped = acesFilm(linear * 1.10);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
