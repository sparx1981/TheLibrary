#version 300 es
// Newton rings air wedge: plano-convex crown glass lens clamped against a
// dark-backed optical flat in a three-screw brass micrometer compression ring,
// producing spectral white-light thin-film interference fringes (r_m ~ sqrt(m)).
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

// Apparatus dimensions
const float FLAT_TOP_Y = 0.165;
const float LENS_R = 0.86;
const float LENS_TOP_Y = 0.315;
const float IOR_GLASS = 1.517;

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

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Micrometer gap modulation (3.0s seamless loop).
// Anchored so t=1.2 (phase=0.4) sits right at textbook dark central contact (t0 ~ 0.008 um),
// while t=2.2 (phase=0.733) lifts the air wedge smoothly so rings contract inward.
float getGapUm() {
    float phase = fract(uTime / 3.0);
    float lift = 0.5 - 0.5 * cos(TAU * (phase - 0.40));
    return 0.006 + 0.44 * lift + 0.22 * clamp(uOpen, 0.0, 1.0);
}

vec2 getContactOffset() {
    float phase = fract(uTime / 3.0);
    float a = TAU * (phase - 0.40);
    return vec2(0.032 * sin(a), 0.024 * (1.0 - cos(a)));
}

// -----------------------------------------------------------------------------
// Geometry SDFs
// -----------------------------------------------------------------------------
// Plano-convex upper crown glass lens: flat top face with crisp chamfer, gentle
// convex underside touching the optical flat at center and lifting slightly at rim
float sdUpperLens(vec3 p) {
    float r = length(p.xz);
    float sag = 0.036 * (r * r) / (LENS_R * LENS_R); // macroscopic visible air-wedge sag
    float yBot = FLAT_TOP_Y + 0.002 + sag;
    float yTop = LENS_TOP_Y;
    float dTop = p.y - yTop;
    float dBot = yBot - p.y;
    float dRad = r - LENS_R;
    // Crisp 45-deg optical bevel on top edge
    float dChamf = ((r - (LENS_R - 0.020)) + (p.y - (yTop - 0.020))) * 0.7071;
    return max(max(dTop, dBot), max(dRad, dChamf));
}

// Material IDs:
// 0 = Dark matte optical bench
// 1 = Plano-convex crown glass lens (refractive + Newton's rings air-wedge interface)
// 2 = Black-anodized machined aluminum (compression jig base & upper retaining bezel)
// 3 = Brushed precision brass (ring rim, pillars, knurled micrometer thumbscrews)
// 4 = Brushed stainless steel (threaded shafts, washers)
// 5 = Dark-backed optical flat reference glass (visible at perimeter beneath the lens)
vec2 mapHero(vec3 p) {
    vec2 res = vec2(FAR, -1.0);
    float r = length(p.xz);

    // 1. Plano-convex upper lens (sits cleanly visible between base flat and upper collar)
    res = opU(res, vec2(sdUpperLens(p), 1.0));

    // 2. Dark-backed optical flat reference plate underneath (y in [0.06, FLAT_TOP_Y])
    float dFlat = sdCylinderY(p - vec3(0.0, 0.1125, 0.0), 0.94, 0.0525, 0.006);
    res = opU(res, vec2(dFlat, 5.0));

    // 3. Heavy machined anodized base housing (y in [0.0, 0.140], stepped outer flange)
    {
        float dBaseOuter = sdCylinderY(p - vec3(0.0, 0.068, 0.0), 1.13, 0.068, 0.012);
        dBaseOuter = max(dBaseOuter, -max(-(r - 0.945), p.y - 0.058));
        float dFootRing = sdCylinderY(p - vec3(0.0, 0.012, 0.0), 1.16, 0.012, 0.005);
        res = opU(res, vec2(min(dBaseOuter, dFootRing), 2.0));
    }

    // 4. Precision brushed brass graduated base rim (y in [0.115, 0.165], below glass air-wedge!)
    {
        float dBrassRing = sdCylinderY(p - vec3(0.0, 0.140, 0.0), 1.07, 0.024, 0.006);
        dBrassRing = max(dBrassRing, -(r - 0.942));
        res = opU(res, vec2(dBrassRing, 3.0));
    }

    // 5. Slim open-sided upper anodized compression collar (y in [0.298, 0.348]), leaving a
    //    clean open inspection gap (y in [0.165, 0.298]) so the stacked glass lens & air wedge show!
    {
        float dTopRing = sdCylinderY(p - vec3(0.0, 0.324, 0.0), 1.015, 0.024, 0.007);
        float dInnerSlope = -((r - 0.805) - (p.y - 0.320) * 0.45) * 0.90;
        dTopRing = max(dTopRing, dInnerSlope);
        res = opU(res, vec2(dTopRing, 2.0));

        // Subtle brass accent trim ring on upper retaining bezel
        float dTrim = sdCylinderY(p - vec3(0.0, 0.346, 0.0), 0.895, 0.007, 0.003);
        dTrim = max(dTrim, -(r - 0.855));
        res = opU(res, vec2(dTrim, 3.0));
    }

    // 6. Three 120-degree micrometer clamping posts & knurled brass thumbscrews
    float phase = fract(uTime / 3.0);
    float screwSpin = 0.65 * sin(TAU * (phase - 0.40));
    for (int i = 0; i < 3; i++) {
        float ang = -0.35 + float(i) * (TAU / 3.0);
        vec2 dir = vec2(cos(ang), sin(ang));
        vec3 sp = p - vec3(dir.x * 1.04, 0.0, dir.y * 1.04);

        // Properly aligned anodized lug ear (rot2(ang) brings dir -> +X!)
        vec3 lp = p;
        lp.xz = rot2(ang) * lp.xz;
        float dLugTop = sdBox(lp - vec3(1.02, 0.324, 0.0), vec3(0.115, 0.022, 0.092), 0.009);
        float dLugBot = sdBox(lp - vec3(1.03, 0.072, 0.0), vec3(0.140, 0.068, 0.110), 0.011);
        res = opU(res, vec2(min(dLugTop, dLugBot), 2.0));

        // Stainless steel vertical threaded post spanning the open inspection gap
        float dShaft = sdCylinderY(sp - vec3(0.0, 0.245, 0.0), 0.032, 0.145, 0.003);
        dShaft += 0.0020 * sin(sp.y * 320.0);
        res = opU(res, vec2(dShaft, 4.0));

        // Brass compression spacer sleeve & stainless washer
        float dWash = sdCylinderY(sp - vec3(0.0, 0.354, 0.0), 0.066, 0.009, 0.003);
        res = opU(res, vec2(dWash, 4.0));

        // Knurled brass micrometer thumbscrew head
        vec3 kp = sp - vec3(0.0, 0.415, 0.0);
        float kAng = atan(kp.z, kp.x) + screwSpin;
        float knurl = 0.0042 * sin(kAng * 32.0) * smoothstep(0.050, 0.036, abs(kp.y));
        float dKnob = sdCylinderY(kp, 0.086 + knurl, 0.050, 0.009);
        float dDimple = length(kp - vec3(0.0, 0.066, 0.0)) - 0.050;
        dKnob = max(dKnob, -dDimple * 0.35);
        res = opU(res, vec2(dKnob, 3.0));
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
    const float e = 0.0007;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
// Physical Spectral Thin-Film Interference (Newton's Scale Air Wedge)
// -----------------------------------------------------------------------------
// Smooth analytic spectral-to-sRGB lobe weights for wavelength lam in [0.40, 0.68] um
vec3 wavelengthToRGB(float lam) {
    float r = exp(-sq((lam - 0.605) / 0.052)) + 0.24 * exp(-sq((lam - 0.440) / 0.028));
    float g = exp(-sq((lam - 0.535) / 0.050));
    float b = exp(-sq((lam - 0.455) / 0.040));
    return vec3(r, g, b);
}

// Evaluates white-light (or sodium-D narrowband when uOpen > 0) Newton's rings
// reflectance at air-wedge point pXZ viewed at internal angle cosThetaAir.
vec3 evalNewtonRings(vec2 pXZ, float cosThetaAir, int mode) {
    vec2 cOff = getContactOffset();
    vec2 q = pXZ - cOff;
    float r2 = dot(q, q);

    // Physical air-wedge thickness t(r) in micrometers:
    // t(r) = t0 + r^2 / (2 * R_curv) + subtle asymmetric pressure wedge
    float t0 = getGapUm();
    // Chosen so ~8-9 crisp concentric orders compress radially as r_m ~ sqrt(m) across r in [0, 0.80]
    float tCurv = 3.65 * r2;
    float tTilt = 0.022 * q.x - 0.015 * q.y;
    float thicknessUm = max(0.0, t0 + tCurv + tTilt);

    // Optical path difference in micrometers (air n = 1.0003)
    float opd = 2.0 * 1.0003 * thicknessUm * clamp(cosThetaAir, 0.45, 1.0);

    // Integrate 15 spectral samples across visible light (0.41 .. 0.67 um)
    vec3 sumCol = vec3(0.0);
    vec3 sumNorm = vec3(0.0);
    const int N_SPEC = 15;
    for (int i = 0; i < N_SPEC; i++) {
        float u = (float(i) + 0.5) / float(N_SPEC);
        float lam = mix(0.410, 0.670, u);
        vec3 w = wavelengthToRGB(lam);
        float phase = PI * opd / lam;
        float s = sin(phase);
        // High-contrast dark-field visibility over black obsidian optical flat:
        // destructive troughs stay genuinely dark and glassy, constructive crests glow jewel-like!
        float coh = exp(-sq(opd / 8.2));
        float refl = mix(0.20, s * s, 0.94 * coh + 0.06);
        sumCol += w * refl;
        sumNorm += w;
    }
    vec3 whiteLightRings = sumCol / max(sumNorm, vec3(1e-4));

    // When uOpen > 0, blend smoothly toward high-contrast monochromatic Sodium-D (589 nm) fringes
    float openMix = clamp(uOpen, 0.0, 1.0);
    if (openMix > 0.001) {
        float sNa = sin(PI * opd / 0.5893);
        vec3 sodiumCol = vec3(1.0, 0.72, 0.14) * (0.02 + 0.98 * sNa * sNa);
        whiteLightRings = mix(whiteLightRings, sodiumCol, openMix);
    }

    if (mode == 1) {
        // Strict neutral grayscale: crisp dark-field monochrome interference fringes
        float sMono = sin(PI * opd / 0.550);
        float coh = exp(-sq(opd / 7.2));
        float mVal = mix(0.22, sMono * sMono, 0.90 * coh + 0.10);
        return vec3(pow(max(mVal, 0.0), 1.25) * 0.78);
    }

    // Jewel-like thin-film contrast over deep glossy black optical flat
    float lum = dot(whiteLightRings, vec3(0.2126, 0.7152, 0.0722));
    vec3 vivid = mix(vec3(lum), whiteLightRings, 1.62);
    vivid = pow(max(vivid, vec3(0.0)), vec3(1.62));
    return max(vivid, vec3(0.0));
}

// -----------------------------------------------------------------------------
// Studio Lighting & Overhead Interferometry Illuminator
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        // Grazing: low raking light catching brass knurling, degree ticks, and glass bevel
        keyDir = normalize(vec3(-0.78, 0.28, 0.55));
        keyCol = vec3(2.9, 2.65, 2.35);
        rimDir = normalize(vec3(0.75, 0.36, -0.55));
        rimCol = vec3(0.75, 0.95, 1.25);
        envGain = 0.68;
    } else if (mode == 3) {
        // Backlit: bright overhead/rear diffuser panel maximizing interference contrast & rim glow
        keyDir = normalize(vec3(0.15, 0.62, -0.77));
        keyCol = vec3(3.0, 2.95, 2.88);
        rimDir = normalize(vec3(-0.55, 0.45, 0.70));
        rimCol = vec3(0.55, 0.70, 0.88);
        envGain = 0.90;
    } else if (mode == 1) {
        keyDir = normalize(vec3(-0.35, 0.82, 0.45));
        keyCol = vec3(2.25);
        rimDir = normalize(vec3(0.62, 0.52, -0.58));
        rimCol = vec3(1.1);
        envGain = 0.95;
    } else {
        // Hero: balanced overhead softbox + warm-cool side studio accents
        keyDir = normalize(vec3(-0.36, 0.84, 0.40));
        keyCol = vec3(2.35, 2.28, 2.18);
        rimDir = normalize(vec3(0.66, 0.48, -0.58));
        rimCol = vec3(0.95, 1.15, 1.38);
        envGain = 0.92;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    vec3 base = mix(vec3(0.052, 0.062, 0.076), vec3(0.16, 0.19, 0.24), smoothstep(-0.15, 0.75, d.y));
    float blur = 0.06 + rough * 0.62;
    vec2 uv = d.xz / max(0.18, d.y);
    float above = smoothstep(0.06, 0.28, d.y);

    // Broad overhead white-light diffuser panel (the actual light source illuminating Newton's rings)
    float softbox = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.18) - 0.95, abs(uv.y + 0.15) - 0.72));
    float accentStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.35) - 0.22, abs(uv.y - 0.20) - 1.25));

    // At the environment pole the surface normal has no azimuth.
    float az = dot(d.xz, d.xz) > 1e-12 ? atan(d.z, d.x) : 0.0;
    float win1 = exp(-sq((az - 2.15) / (0.16 + rough * 0.45))) * smoothstep(-0.05, 0.18, d.y) * smoothstep(0.72, 0.32, d.y);
    float win2 = exp(-sq((az + 0.85) / (0.18 + rough * 0.52))) * smoothstep(-0.05, 0.18, d.y) * smoothstep(0.68, 0.28, d.y);

    vec3 env = base;
    env += above * (vec3(1.55, 1.50, 1.44) * softbox + vec3(1.10, 1.35, 1.68) * accentStrip);
    env += vec3(1.42, 1.36, 1.25) * win1 + vec3(0.92, 1.12, 1.36) * win2;

    if (mode == 2) {
        env *= 0.62;
        env += vec3(1.85, 1.65, 1.40) * exp(-sq((az - 2.45) / (0.12 + rough * 0.35))) * smoothstep(-0.05, 0.20, d.y) * smoothstep(0.55, 0.18, d.y);
    } else if (mode == 3) {
        env += vec3(2.15, 2.12, 2.08) * exp(-sq((az + 1.55) / (0.28 + rough * 0.42))) * smoothstep(-0.05, 0.35, d.y);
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
    for (int i = 0; i < 140; i++) {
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
        t += clamp(h.x * 0.78, 0.00022, 0.32);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 34; i++) {
        vec2 h = mapHero(p + ldir * t);
        if (h.y == 1.0) {
            res = min(res, 0.76 + 0.24 * clamp(h.x * 4.5 / t, 0.0, 1.0));
            t += clamp(abs(h.x) * 0.75, 0.022, 0.20);
        } else {
            res = min(res, clamp(6.0 * h.x / t, 0.0, 1.0));
            if (res < 0.02) break;
            t += max(h.x * 0.85, 0.015);
        }
        if (t > 3.2) break;
    }
    return clamp(res, 0.05, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.022 * float(i * i);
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
    vec3 ibl = ((1.0 - metal) * (1.0 - Fv) * baseCol * envD * 0.52 + Fv * envS * mix(0.85, 0.35, rough)) * envGain * ao;

    return max(vec3(0.0), direct + ibl);
}

// -----------------------------------------------------------------------------
// Material Shading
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

    if (matId < 0.5) {
        // Matte dark laboratory slate bench with subtle fine weave/stone micro-texture
        vec2 gp = p.xz;
        float rad = exp(-0.16 * dot(gp, gp));
        float g1 = hash21(floor(gp * 240.0));
        float g2 = hash21(floor(gp * 65.0));
        baseCol = vec3(0.036, 0.044, 0.054) * (0.76 + 0.48 * rad + 0.04 * g1 + 0.03 * g2);
        metal = 0.05;
        rough = 0.72;
    } else if (matId < 2.5) {
        // Black-anodized machined aluminum jig frame & upper retaining bezel
        float r = length(p.xz);
        float lathe = 0.94 + 0.07 * sin(r * 260.0);
        baseCol = vec3(0.062, 0.068, 0.078) * lathe;
        metal = 0.76;
        rough = 0.27;
        // Fine engraved radial degree ticks on the upper bevel ring (r in [0.91, 1.01], top face)
        if (p.y > 0.345 && r > 0.915 && r < 1.015) {
            float ang = atan(p.z, p.x);
            float tMinor = abs(fract(ang * 36.0 / TAU + 0.5) - 0.5) / 36.0 * TAU * r;
            float tMajor = abs(fract(ang * 12.0 / TAU + 0.5) - 0.5) / 12.0 * TAU * r;
            float onMinor = (1.0 - smoothstep(0.0020, 0.0045, tMinor)) * step(0.925, r) * step(r, 0.968);
            float onMajor = (1.0 - smoothstep(0.0025, 0.0052, tMajor)) * step(0.922, r) * step(r, 0.995);
            float tick = max(onMinor * 0.7, onMajor);
            baseCol = mix(baseCol, vec3(0.72, 0.74, 0.76), tick * 0.72);
            metal = mix(metal, 0.15, tick);
            rough = mix(rough, 0.55, tick);
        }
    } else if (matId < 3.5) {
        // Warm brushed precision brass (knurled thumbscrews, graduated bezel)
        float r = length(p.xz);
        float lathe = 0.93 + 0.08 * sin(r * 310.0 + p.y * 140.0);
        baseCol = vec3(0.78, 0.58, 0.24) * lathe;
        metal = 0.91;
        rough = 0.21;
    } else if (matId < 4.5) {
        // Brushed stainless steel (threaded shafts, washers)
        baseCol = vec3(0.66, 0.69, 0.73);
        metal = 0.92;
        rough = 0.19;
    } else {
        // Dark-backed black-glass optical flat plate
        baseCol = vec3(0.022, 0.026, 0.032);
        metal = 0.06;
        rough = 0.07;
    }

    if (mode == 1) {
        baseCol = vec3(dot(baseCol, vec3(0.2126, 0.7152, 0.0722)));
    }

    vec3 col = shadePBR(p, n, v, baseCol, metal, rough, ao, keyDir, keyCol, rimDir, rimCol, envGain, mode);
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Plano-Convex Glass Lens + Air-Wedge Newton's Rings Optical Shader
// -----------------------------------------------------------------------------
vec3 shadeNewtonLens(vec3 p, vec3 n, vec3 rd, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);

    vec3 v = -rd;
    float cosI = clamp(dot(v, n), 0.001, 1.0);
    float f0 = sq((IOR_GLASS - 1.0) / (IOR_GLASS + 1.0));
    float fresnelTop = f0 + (1.0 - f0) * pow(1.0 - cosI, 5.0);

    // Refract camera ray into the plano-convex crown glass slab
    vec3 vIn = refract(rd, n, 1.0 / IOR_GLASS);

    // Trace analytically to the convex underside / air-wedge interface at y = FLAT_TOP_Y + sag(r)
    float tInt = (FLAT_TOP_Y + 0.006 - p.y) / min(vIn.y, -0.05);
    vec3 pInt = p + vIn * clamp(tInt, 0.0, 0.65);
    float rInt = length(pInt.xz);

    // Compute exact air-wedge refraction angle cosThetaAir inside the microscopic air gap
    // In glass, ray direction is vIn; hitting gentle convex bottom (nearly horizontal normal (0,1,0))
    float sinThetaGlass = length(vIn.xz);
    float sinThetaAir = clamp(IOR_GLASS * sinThetaGlass, 0.0, 0.94);
    float cosThetaAir = sqrt(max(1.0 - sinThetaAir * sinThetaAir, 0.08));

    // Top surface Fresnel reflection: unmistakable mirror-flat polished crown glass softbox streak
    // with sharp architectural window edge (proving the rings sit INSIDE thick glass!)
    vec3 Rtop = reflect(rd, n);
    vec3 topRefl = studioEnv(Rtop, 0.018, mode) * envGain * 0.92;
    vec3 H1 = normalize(v + keyDir);
    vec3 H2 = normalize(v + rimDir);
    topRefl += keyCol * pow(max(dot(n, H1), 0.0), 320.0) * 1.45 + rimCol * pow(max(dot(n, H2), 0.0), 160.0) * 0.65;
    // Crisp curved-edge overhead diffuser reflection pane + soft secondary inner-surface parallax ghost
    float isTopFlat = smoothstep(0.92, 0.99, n.y);
    float paneMain = smoothstep(0.24, 0.15, abs(p.x * 0.58 + p.z * 0.81 - 0.36)) * smoothstep(0.68, 0.52, abs(p.x * 0.81 - p.z * 0.58 + 0.05));
    float paneGhost = smoothstep(0.26, 0.16, abs(pInt.x * 0.58 + pInt.z * 0.81 - 0.41)) * smoothstep(0.68, 0.52, abs(pInt.x * 0.81 - pInt.z * 0.58 + 0.05));
    vec3 paneCol = (mode == 1) ? vec3(0.75) : vec3(0.74, 0.80, 0.88);
    topRefl += paneCol * (paneMain * 0.62 + paneGhost * 0.16) * isTopFlat;

    // Evaluate the thin-film Newton's rings reflected radiance at the glass/air/flat interface!
    vec3 ringCol = evalNewtonRings(pInt.xz, cosThetaAir, mode);

    float inAperture = 1.0 - smoothstep(LENS_R - 0.03, LENS_R + 0.01, rInt);
    float sideWall = 1.0 - smoothstep(0.75, 0.96, abs(n.y));

    // Rich dark-backed interferometry contrast (jewel-like rings inside deep glossy glass!)
    vec3 illum = (mode == 1) ? vec3(0.86) : ((mode == 2) ? vec3(0.72, 0.68, 0.64) : ((mode == 3) ? vec3(1.04, 1.02, 0.98) : vec3(0.94, 0.92, 0.89)));
    float bezelShadow = smoothstep(0.85, 0.70, rInt);
    float shadowMask = 0.76 + 0.24 * calcShadow(p + vec3(0.0, 0.01, 0.0), keyDir);

    // Deep glossy obsidian optical-flat substrate underneath
    vec3 flatBase = (mode == 1) ? vec3(0.016) : vec3(0.009, 0.013, 0.019);
    vec3 interfaceCol = flatBase + ringCol * illum * (0.22 + 0.78 * bezelShadow) * shadowMask * inAperture;

    // Subtle green-teal N-BK7 crown glass edge internal caustic glow near chamfered bevel rim!
    float rimCaustic = smoothstep(0.66, 0.81, rInt) * smoothstep(0.84, 0.78, rInt);
    interfaceCol += ((mode == 1) ? vec3(0.14) : vec3(0.06, 0.28, 0.24)) * rimCaustic * 0.65;

    // Subtle crown-glass absorption tint (greenish-teal BK7 edge hue)
    vec3 crownTint = (mode == 1) ? vec3(0.22) : vec3(0.48, 0.12, 0.18);
    float pathLen = length(pInt - p);
    vec3 transCol = interfaceCol * exp(-crownTint * pathLen * 1.5);

    // Side cylindrical rim of the thick crown-glass lens visible through the open inspection gap!
    if (sideWall > 0.05) {
        vec3 sideRef = studioEnv(reflect(vIn, n), 0.05, mode) * ((mode == 1) ? vec3(0.65) : vec3(0.32, 0.84, 0.74));
        // Crisp luminous perimeter air-wedge seam where lens underside meets the black optical flat
        float airWedgeLine = smoothstep(0.018, 0.002, abs(p.y - (FLAT_TOP_Y + 0.032)));
        sideRef += ((mode == 1) ? vec3(0.32) : vec3(0.28, 0.62, 0.56)) * airWedgeLine;
        transCol = mix(transCol, sideRef, sideWall * 0.86);
    }

    // Higher glass Fresnel reflectance so the polished planar lens face gleams unmistakably over the rings!
    float reflMix = clamp(fresnelTop * 1.05 + 0.09 + paneMain * 0.10 * isTopFlat + sideWall * 0.28, 0.09, 0.90);
    vec3 col = mix(transCol, topRefl, reflMix);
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
        // Macro close-up: low oblique view across the open crown-glass air-wedge edge, brass screw,
        // glossy top glass softbox reflection, and dark central Newton contact spot + compressing rings!
        ro = vec3(0.58, 0.92, 1.44);
        ta = vec3(0.08, 0.25, 0.12);
        focal = 2.65;
    } else {
        // Hero 3/4 view: clearly displays the open side inspection gap showing stacked crown-glass lens
        // on black optical flat, aligned three-screw brass micrometer jig, and jewel-like Newton's rings!
        ro = vec3(0.24, 2.02, 2.66);
        ta = vec3(0.0, 0.22, 0.02);
        focal = 2.58;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.040, 0.048, 0.060), vec3(0.085, 0.102, 0.125), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeNewtonLens(p, n, rd, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, uLightMode);
        }
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.045 * max(hit.x - 2.6, 0.0) * max(hit.x - 2.6, 0.0));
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

    vec3 mapped = acesFilm(linear * 1.12);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
