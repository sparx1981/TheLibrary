#version 300 es
// Study 18: Tourmaline Watermelon Zoning
// 3D trigonal elbaite tourmaline museum display pairing an intact, tilted
// polished basal watermelon slice with a vertically-striated upright companion
// prism rooted in pale pegmatite albite/cleavelandite matrix. True 3D Snell
// refraction (n = 1.63), multi-bounce internal reflection, and transparent
// Beer-Lambert spectral transmission resolve the rounded-triangular color zoning
// (deep manganese-rich rubellite crimson core, crystal-clear achroite buffer
// ring, deep iron-rich verdelite emerald rind), stepped trigonal phantom growth
// lines, crisp internal healed fracture veils, and a pink-and-emerald caustic
// projected cleanly inside the slice's shadow on the studio bench.
// uOpen (0..1) tilts the slice more upright and opens rear light-table brilliance.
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
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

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
        p = p * 2.03 + vec3(11.3, 7.7, 17.1);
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

// ----------------------------------------------------------------------
// Exact 2D Strictly-Convex Trigonal Tourmaline Cross-Section SDF
// Combines the 3 convex trigonal {10-10} prism faces with 3 subtle {11-20}
// hexagonal corner bevels + fine natural c-axis crystallographic striations.
// 100% strictly convex (classic spherical-triangle tourmaline habit!).
// Returns vec2(signedDist, normalizedZoneRadius 0..1)
// ----------------------------------------------------------------------
vec2 sdTourmalineCrossSection(vec2 q, float rad, float striaAmp) {
    // 3 primary trigonal {10-10} prism normals (flat base at bottom, apex pointing up!)
    const vec2 n0 = vec2( 0.0,       -1.0);
    const vec2 n1 = vec2( 0.8660254,  0.5);
    const vec2 n2 = vec2(-0.8660254,  0.5);
    // 3 secondary {11-20} prism bevel normals clipping the 3 corners slightly
    const vec2 m0 = vec2( 0.0,        1.0);
    const vec2 m1 = vec2(-0.8660254, -0.5);
    const vec2 m2 = vec2( 0.8660254, -0.5);

    float dTri = max(max(dot(q, n0), dot(q, n1)), dot(q, n2));
    float dBev = max(max(dot(q, m0), dot(q, m1)), dot(q, m2)) * 0.72;
    float dPoly = max(dTri, dBev);

    // Blend gently with circle for tourmaline's classic convex spherical-triangle sides
    float rCirc = length(q);
    float shapeR = mix(dPoly / 0.56, rCirc / 0.96, 0.38);

    // Fine natural vertical c-axis prism striations (clean, crisp, alias-free!)
    float ang = atan(q.y, q.x + 1e-7);
    float stria = 0.0;
    if (striaAmp > 0.0) {
        float st1 = sin(ang * 27.0 + 0.5 * sin(ang * 6.0));
        float st2 = sin(ang * 57.0 - 0.8 * cos(ang * 3.0));
        float st3 = vnoise2(vec2(ang * 18.0, 3.7)) - 0.5;
        stria = (0.45 * st1 + 0.28 * st2 + 0.50 * st3) * striaAmp;
    }

    float rNorm = shapeR / max(rad, 1e-4);
    float d = (shapeR - rad - stria) * 0.86;
    return vec2(d, rNorm);
}

// Hero Polished Basal Watermelon Tourmaline Slice local frame
vec3 toHeroLocal(vec3 p) {
    float open = sat(uOpen);
    vec3 c = vec3(0.24, 0.35, 0.24);
    vec3 q = p - c;
    q.xz = rot2(-0.24) * q.xz;
    q.yz = rot2(mix(-0.34, -0.14, open)) * q.yz;
    return q;
}

// Hero Polished Basal Slice SDF (sleek 0.19 thick gem slab, 100% unobstructed!)
vec2 mapHeroSlice(vec3 p) {
    vec3 q = toHeroLocal(p);
    float rad = 0.60;
    float halfT = 0.095;

    vec2 cs = sdTourmalineCrossSection(q.xy, rad, 0.0032);
    float dFace = abs(q.z) - halfT;
    float d = smax(cs.x, dFace, 0.0085);
    d = smax(d, -p.y, 0.006);

    float subMat = (dFace > cs.x - 0.0045) ? 1.0 : 1.5;
    return vec2(d, subMat);
}

// Companion Upright Terminated Watermelon Tourmaline Prism local frame (cleanly behind-left!)
vec3 toPrismLocal(vec3 p) {
    vec3 c = vec3(-0.74, 0.58, -0.26);
    vec3 q = p - c;
    q.xz = rot2(0.55) * q.xz;
    q.xy = rot2(0.16) * q.xy;
    q.yz = rot2(-0.08) * q.yz;
    return q;
}

vec2 mapCompanionPrism(vec3 p) {
    vec3 q = toPrismLocal(p);
    float rad = 0.24;
    float halfH = 0.52;

    vec2 cs = sdTourmalineCrossSection(q.xz, rad, 0.0024);
    float stepTop = 0.018 * smoothstep(-0.04, 0.05, q.x - 0.35 * q.z);
    float dEnds = max(q.y - (halfH - stepTop), -q.y - halfH);
    float rTri = length(q.xz);
    float dCrown = (q.y - (halfH - 0.068)) * 0.80 + (rTri - rad * 0.72) * 0.60;
    float d = smax(cs.x, max(dEnds, dCrown), 0.0075);
    d = smax(d, -p.y, 0.006);

    float subMat = (dEnds > cs.x - 0.0045 || dCrown > cs.x - 0.0045) ? 2.0 : 2.5;
    return vec2(d, subMat);
}

// Pale Pegmatite Albite / Cleavelandite Host Matrix Base cradling the companion crystal (clean of hero slice!)
float mapMatrix(vec3 p) {
    vec3 q = p - vec3(-0.72, 0.14, -0.24);
    float dPoly = -10.0;
    dPoly = max(dPoly, dot(q, normalize(vec3( 0.86, 0.36,  0.36))) - 0.44);
    dPoly = max(dPoly, dot(q, normalize(vec3(-0.88, 0.36,  0.30))) - 0.48);
    dPoly = max(dPoly, dot(q, normalize(vec3( 0.10, 0.40,  0.91))) - 0.44);
    dPoly = max(dPoly, dot(q, normalize(vec3(-0.14, 0.36, -0.92))) - 0.46);
    dPoly = max(dPoly, dot(q, normalize(vec3( 0.54, 0.45, -0.71))) - 0.46);
    dPoly = max(dPoly, q.y - (0.15 + 0.06 * sin(q.x * 5.0 - q.z * 4.0)));

    float blades = (fbm3(p * vec3(7.5, 14.0, 7.5) + vec3(1.9, 4.2, 7.1)) - 0.5) * 0.062;
    float d = dPoly + blades;
    return smax(d, -p.y, 0.012);
}

vec2 mapScene(vec3 p) {
    float bound = length(p - vec3(-0.18, 0.50, 0.0)) - 1.68;
    if (bound > 0.95) return vec2(bound, 1.0);

    vec2 hHero  = mapHeroSlice(p);
    vec2 hPrism = mapCompanionPrism(p);
    float dMat  = mapMatrix(p);

    vec2 best = hHero;
    if (hPrism.x < best.x) best = hPrism;
    if (dMat < best.x) best = vec2(dMat, 3.0);
    return best;
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p, float t) {
    float e = max(0.00048, 0.00026 * t);
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

vec2 trace(vec3 ro, vec3 rd, float maxT) {
    float t = 0.02;
    float tPrev = t;
    for (int i = 0; i < 168; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        float hitEps = max(0.00036, 0.00020 * t);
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
        t += clamp(h.x * 0.72, 0.00016, 0.24);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float softShadow(vec3 p, vec3 l, float maxT) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 52; i++) {
        float h = mapDist(p + l * t);
        if (h < 0.001) return 0.06;
        res = min(res, clamp(8.0 * h / t, 0.06, 1.0));
        t += clamp(h * 0.68, 0.012, 0.14);
        if (t > maxT) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.018 * float(i * i);
        float d = mapDist(p + n * h);
        ao -= max(0.0, h - d) / max(h, 1e-4) * (0.24 / float(i));
    }
    return clamp(ao, 0.14, 1.0);
}

float inspectSweep() {
    return 0.60 * sin(loopAngle(1.18));
}

void getLightRig(vec3 p, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    float sw = inspectSweep();
    if (uLightMode == 1) {
        keyDir  = normalize(vec3(-2.0 + 1.0 * sw, 3.1, 2.3) - p * 0.12);
        keyCol  = vec3(1.32);
        fillDir = normalize(vec3(2.8, 1.7, 0.9));
        fillCol = vec3(0.32);
        rimDir  = normalize(vec3(-0.3, 1.8, -3.2));
        rimCol  = vec3(0.55);
    } else if (uLightMode == 2) {
        keyDir  = normalize(vec3(-3.7, 0.85, 1.15 + 0.7 * sw));
        keyCol  = vec3(1.78, 1.66, 1.50);
        fillDir = normalize(vec3(2.5, 1.2, 1.2));
        fillCol = vec3(0.18, 0.21, 0.24);
        rimDir  = normalize(vec3(1.1, 1.1, -2.9));
        rimCol  = vec3(0.48, 0.54, 0.60);
    } else if (uLightMode == 3) {
        keyDir  = normalize(vec3(0.25 + 0.65 * sw, 1.15, -3.6));
        keyCol  = vec3(2.25, 2.15, 2.00);
        fillDir = normalize(vec3(-1.4, 1.9, 2.6));
        fillCol = vec3(0.18, 0.21, 0.25);
        rimDir  = normalize(vec3(1.8, 1.3, -2.5));
        rimCol  = vec3(1.45, 1.50, 1.56);
    } else {
        keyDir  = normalize(vec3(-1.6 + 1.30 * sw, 2.95, 2.25 - 0.55 * sw) - p * 0.12);
        keyCol  = vec3(1.40, 1.36, 1.28);
        fillDir = normalize(vec3(2.9, 1.7, 0.8));
        fillCol = vec3(0.26, 0.30, 0.36);
        rimDir  = normalize(vec3(0.35 - 0.45 * sw, 1.60, -3.2));
        rimCol  = vec3(1.22, 1.25, 1.30);
    }
}

vec3 studioSky(vec3 d, vec3 p, float rough) {
    float neutral = (uLightMode == 1) ? 1.0 : 0.0;
    float sw = inspectSweep();

    vec3 lowCol  = mix(vec3(0.022, 0.025, 0.030), vec3(0.030), neutral);
    vec3 highCol = mix(vec3(0.20, 0.22, 0.25), vec3(0.22), neutral);
    vec3 c = mix(lowCol, highCol, smoothstep(-0.22, 0.85, d.y));

    vec3 a = normalize(d + vec3(0.04 * p.x, 0.02 * p.y, 0.04 * p.z));
    vec2 uv = a.xz / max(0.16, a.y);
    float blur = 0.024 + rough * 0.78;
    float above = smoothstep(0.02, 0.18, a.y);

    // Crisp high-contrast studio softboxes + negative-fill flags for jewel-like vitreous reflections!
    float keyPanel = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.42 - 0.42 * sw) - 0.42, abs(uv.y + 0.22) - 0.56));
    float rimStrip = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.10) - 0.14, abs(uv.y - 0.20) - 1.35));
    float negFlag  = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 0.20) - 0.24, abs(uv.y + 0.12) - 1.08));

    // Balanced rear studio light-table diffuser (rich saturated gem jewel in Hero, glowing stained glass in Backlit!)
    vec3 backDir = normalize(vec3(0.20 + 0.20 * sw, 0.22, -1.0));
    float backBox = pow(max(dot(a, backDir), 0.0), (uLightMode == 3) ? 3.0 : 5.5);
    float backGain = (uLightMode == 3) ? 4.2 : (1.15 + 0.55 * sat(uOpen));

    vec3 keyCol = mix(vec3(2.60, 2.52, 2.40), vec3(2.15), neutral);
    vec3 rimCol = mix(vec3(1.55, 1.68, 1.85), vec3(1.58), neutral);
    vec3 bCol   = mix(vec3(1.18, 1.15, 1.10), vec3(1.05), neutral);

    if (uLightMode == 2) { keyPanel *= 0.24; backGain *= 0.65; }
    else if (uLightMode == 3) { keyPanel *= 0.16; rimStrip *= 2.1; }

    float flagAtten = 1.0 - 0.84 * negFlag * above;
    return c * flagAtten + above * (keyCol * keyPanel + rimCol * rimStrip) + bCol * backBox * backGain;
}

float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.01);
    float ndh = max(dot(n, h), 0.0);
    float r = max(rough, 0.025);
    float r2 = r * r;
    float a2 = max(0.001, r2 * r2);
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(10.0, (a2 / max(denom, 1e-5)) * ndl / max(4.0 * (ndl + 0.10) * (ndv + 0.10), 1e-4));
}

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

// ----------------------------------------------------------------------
// Gem-Clear Natural Watermelon Tourmaline Crystallographic Color-Zoning
// Authentic Brazilian Minas Gerais elbaite mineral absorption spectra:
//   Core: deep wine-cranberry rubellite crimson (Mn3+) with crisp trigonal phantoms
//   Collar: razor-clear pale achroite buffer ring
//   Inner Rind: thin golden-chartreuse transition into deep bottle-emerald verdelite (Fe2+)
//   Inclusions: sharp 3D healed fracture cleavage veils (trichites) catching internal TIR glints!
// ----------------------------------------------------------------------
void evalWatermelonZone(vec2 xy, float zAxis, float rad,
                        out vec3 sigmaAbs, out vec3 microScatter, out float veilGlint, out float crackDark) {
    vec2 cs = sdTourmalineCrossSection(xy, rad, 0.0);
    float rZone = cs.y + 0.005 * sin(zAxis * 20.0 + cs.y * 10.0) + (vnoise3(vec3(xy * 5.5, zAxis * 3.5)) - 0.5) * 0.008;

    // Razor-crisp crystallographic watermelon zone boundaries following convex trigonal faces!
    float toWhite    = smoothstep(0.605, 0.635, rZone);
    float toOlive    = smoothstep(0.680, 0.705, rZone);
    float toEmerald  = smoothstep(0.735, 0.775, rZone);
    float outerSkin  = smoothstep(0.88, 0.99, rZone);

    // Crisp geometric trigonal phantom growth contours inside pink core & emerald rind
    float phantomPink  = exp(-sq((rZone - 0.30) / 0.0065))
                       + 0.85 * exp(-sq((rZone - 0.46) / 0.0055))
                       + 0.75 * exp(-sq((rZone - 0.56) / 0.0050));
    float phantomGreen = exp(-sq((rZone - 0.84) / 0.0065))
                       + 0.65 * exp(-sq((rZone - 0.91) / 0.0055));

    // Rich, jewel-deep natural Beer-Lambert absorption spectra
    vec3 sigmaPink    = vec3(1.55, 15.20, 9.80) * (0.95 + 0.45 * smoothstep(0.56, 0.05, rZone) + 0.95 * phantomPink);
    vec3 sigmaWhite   = vec3(0.85, 0.95, 1.15);
    vec3 sigmaOlive   = vec3(7.20, 2.30, 12.50); // delicate golden-olive elbaite transition ring!
    vec3 sigmaEmerald = vec3(17.50, 2.90, 11.80) * (1.0 + 0.95 * outerSkin + 0.90 * phantomGreen);

    sigmaAbs = mix(sigmaPink, sigmaWhite, toWhite);
    sigmaAbs = mix(sigmaAbs, sigmaOlive, toOlive);
    sigmaAbs = mix(sigmaAbs, sigmaEmerald, toEmerald);

    // Subtle crystalline micro-scatter (deep jewel clarity, crisp phantom steps)
    vec3 scPink    = vec3(0.24, 0.014, 0.046) * (0.88 + 0.55 * phantomPink);
    vec3 scWhite   = vec3(0.23, 0.22, 0.20);
    vec3 scOlive   = vec3(0.08, 0.17, 0.035);
    vec3 scEmerald = vec3(0.008, 0.140, 0.046) * (1.0 - 0.35 * outerSkin + 0.35 * phantomGreen);
    microScatter = mix(scPink, scWhite, toWhite);
    microScatter = mix(microScatter, scOlive, toOlive);
    microScatter = mix(microScatter, scEmerald, toEmerald);

    // Razor-sharp 3D healed fracture cleavage veils & crisp tourmaline trichite fissures!
    float p1 = abs(xy.x * 0.74 + xy.y * 0.44 - zAxis * 1.65 - 0.04 + 0.026 * vnoise3(vec3(xy * 13.0, zAxis * 14.0)));
    float p2 = abs(xy.x * -0.50 + xy.y * 0.78 + zAxis * 1.40 + 0.11 + 0.022 * vnoise3(vec3(xy * 15.0, zAxis * 11.0)));
    float p3 = abs(xy.x * 0.22 - xy.y * 0.92 - zAxis * 1.15 - 0.10 + 0.020 * vnoise3(vec3(xy * 18.0, zAxis * 15.0)));
    float fTex1 = smoothstep(0.36, 0.74, fbm3(vec3(xy * 22.0, zAxis * 18.0) + vec3(2.3, 5.1, 1.7)));
    float fTex2 = smoothstep(0.40, 0.76, fbm3(vec3(xy * 28.0, zAxis * 22.0) + vec3(9.4, 1.2, 6.8)));
    float fSpark = pow(sat(vnoise3(vec3(xy * 52.0, zAxis * 40.0))), 3.0);

    float veil1 = exp(-p1 * 185.0) * fTex1 * smoothstep(0.92, 0.40, rZone);
    float veil2 = exp(-p2 * 210.0) * fTex2 * smoothstep(0.86, 0.28, rZone);
    float veil3 = exp(-p3 * 240.0) * smoothstep(0.46, 0.80, fTex1) * smoothstep(0.72, 0.22, rZone);
    veilGlint = sat((veil1 * 1.15 + veil2 * 0.90 + veil3 * 0.85) * (0.65 + 0.95 * fSpark));
    // Crisp dark edge refraction along major internal cleavage plane
    crackDark = sat(exp(-abs(p1 - 0.005) * 260.0) * fTex1 * smoothstep(0.82, 0.35, rZone) * 0.75);

    if (uLightMode == 1) {
        float sigG = mix(mix(3.6, 0.85, toWhite), 7.4 * (1.0 + 0.55 * outerSkin), toOlive);
        sigmaAbs = vec3(sigG);
        float scG = mix(mix(0.12, 0.25, toWhite), 0.055 * (1.0 - 0.3 * outerSkin), toOlive);
        microScatter = vec3(scG);
    }
}

// Studio bench shading with physically distance-defocused & attenuated watermelon caustic!
vec3 shadeBenchSimple(vec3 p, vec3 rd) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float grain = hash12(floor(p.xz * 260.0)) - 0.5;
    float slate = fbm3(vec3(p.xz * 2.2, 1.7));
    vec3 baseCol = (uLightMode == 1)
        ? vec3(0.20 + 0.03 * slate) * (1.0 + 0.015 * grain)
        : mix(vec3(0.130, 0.136, 0.146), vec3(0.180, 0.188, 0.200), slate) * (1.0 + 0.015 * grain);

    float r2 = dot(p.xz - vec2(0.0, 0.04), p.xz - vec2(0.0, 0.04));
    float pool = 0.46 + 0.62 * exp(-0.18 * r2);

    float raySh = softShadow(p + vec3(0.0, 0.010, 0.0), keyDir, 3.6);
    float contact = smoothstep(0.42, 1.02, length(p.xz - vec2(0.06, 0.08)));
    float sh = min(0.26 + 0.74 * contact, 0.22 + 0.78 * raySh);

    // Distance-defocused & attenuated transmitted watermelon caustic inside the slice's shadow!
    vec3 caustic = vec3(0.0);
    if (uLightMode != 1) {
        vec3 q0 = toHeroLocal(p);
        vec3 q1 = toHeroLocal(p + keyDir);
        vec3 dq = q1 - q0;
        if (abs(dq.z) > 1e-4) {
            float tHit = -q0.z / dq.z;
            if (tHit > 0.02 && tHit < 2.8) {
                vec2 hitXY = q0.xy + dq.xy * tHit;
                vec2 csP = sdTourmalineCrossSection(hitXY, 0.60, 0.0);
                float inShadow = smoothstep(0.92, 0.20, raySh);
                // Physically soft defocus + inverse-distance attenuation as light travels further from gem!
                float blur = 0.06 + 0.22 * tHit;
                float distFade = exp(-tHit * 0.95);
                if (csP.y < 1.15 + blur && inShadow > 0.01) {
                    float pinkC  = smoothstep(0.64 + blur, 0.30 - blur * 0.4, csP.y);
                    float whiteC = exp(-sq((csP.y - 0.65) / (0.07 + blur * 0.5))) * 0.35;
                    float greenC = smoothstep(0.64 - blur * 0.4, 0.78 + blur * 0.2, csP.y)
                                 * smoothstep(1.04 + blur, 0.84 - blur * 0.3, csP.y);
                    vec3 causTint = pinkC * vec3(1.10, 0.10, 0.28) + whiteC * vec3(0.70) + greenC * vec3(0.06, 0.68, 0.22);
                    float causGain = (uLightMode == 3) ? 0.56 : 0.34;
                    caustic = causTint * keyCol * inShadow * distFade * causGain;
                }
            }
        }
    }

    vec3 n = vec3(0.0, 1.0, 0.0);
    float spec = ggxSpec(n, -rd, keyDir, 0.52) * sh * 0.12;
    vec3 env = studioSky(reflect(rd, n), p, 0.62) * 0.036 * sh;

    vec3 col = baseCol * (0.28 + 0.72 * sh) * pool * (uLightMode == 3 ? 0.60 : 1.0)
             + caustic + keyCol * spec + env;

    float fog = smoothstep(5.0, 15.0, length(p.xz));
    vec3 bg = (uLightMode == 1) ? vec3(0.10) : vec3(0.064, 0.070, 0.082);
    return mix(col, bg, fog);
}

// ----------------------------------------------------------------------
// True 3D Glass-Clear Refractive Tourmaline Raymarch (n = 1.63)
// ----------------------------------------------------------------------
vec3 shadeTourmalineGem(vec3 pEntry, vec3 nEntry, vec3 rd, float matId) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(pEntry, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    bool isHero    = (matId < 1.8);
    bool isPolFace = (abs(matId - 1.0) < 0.25 || abs(matId - 2.0) < 0.25);

    vec3 nSurf = nEntry;
    float surfRough = isPolFace ? 0.028 : 0.115;
    if (!isPolFace) {
        vec3 qLoc = isHero ? toHeroLocal(pEntry) : toPrismLocal(pEntry);
        float cAxis = isHero ? qLoc.z : qLoc.y;
        vec2 crossP = isHero ? qLoc.xy : qLoc.xz;
        float striaMic = (vnoise2(vec2(atan(crossP.y, crossP.x + 1e-7) * 58.0, cAxis * 2.5)) - 0.5) * 0.042;
        nSurf = normalize(nEntry + cross(nEntry, vec3(0.0, 1.0, 0.01)) * striaMic);
    }

    // Vitreous dielectric Fresnel (Tourmaline n = 1.63 -> F0 = 0.057)
    float cosI = sat(dot(nSurf, v));
    float F = 0.057 + 0.943 * pow(max(1.0 - cosI, 1e-5), 5.0);

    vec3 refl = reflect(rd, nSurf);
    float sh = softShadow(pEntry + nEntry * 0.014, keyDir, 3.0);
    vec3 envRefl = studioSky(refl, pEntry, surfRough) * (0.60 + 0.40 * sh);
    float specKey  = ggxSpec(nSurf, v, keyDir, surfRough) * sh;
    float specFill = ggxSpec(nSurf, v, fillDir, surfRough + 0.07);
    float specRim  = ggxSpec(nSurf, v, rimDir, surfRough + 0.03);
    vec3 directSpec = keyCol * specKey * 1.15 + fillCol * specFill * 0.30 + rimCol * specRim * (uLightMode == 3 ? 1.65 : 0.65);
    vec3 exteriorRefl = envRefl * 0.96 + directSpec;

    // Snell's Law Refraction into Tourmaline (1 / 1.63)
    vec3 inRd = refract(rd, nSurf, 1.0 / 1.63);
    if (dot(inRd, inRd) < 0.01) inRd = rd;
    inRd = normalize(inRd);

    // Glass-clear Beer-Lambert integration through crystal thickness
    vec3 transmittance = vec3(1.0);
    vec3 internalLight = vec3(0.0);
    float clarBoost = mix(1.0, 0.82, sat(uOpen));

    vec3 pCur = pEntry + inRd * 0.008;
    float dt = isHero ? 0.016 : 0.022;
    bool exited = false;
    vec3 pExit = pCur;

    for (int i = 0; i < 28; i++) {
        vec2 sdCheck = isHero ? mapHeroSlice(pCur) : mapCompanionPrism(pCur);
        if (sdCheck.x > 0.002 && i > 0) {
            exited = true;
            pExit = pCur;
            break;
        }

        vec3 qLoc = isHero ? toHeroLocal(pCur) : toPrismLocal(pCur);
        vec2 crossXY = isHero ? qLoc.xy : qLoc.xz;
        float cCoord = isHero ? qLoc.z  : qLoc.y;
        float cRad   = isHero ? 0.60    : 0.24;

        vec3 sigmaAbs, microScatter;
        float veilGlint, crackDark;
        evalWatermelonZone(crossXY, cCoord, cRad, sigmaAbs, microScatter, veilGlint, crackDark);

        // Strong tourmaline pleochroism: viewing across c-axis increases emerald/crimson saturation
        vec3 cAxisWorld = isHero ? normalize(vec3(-0.22, 0.33, 0.92)) : normalize(vec3(-0.16, 0.98, 0.08));
        float pleo = 1.0 + 0.65 * (1.0 - abs(dot(inRd, cAxisWorld)));

        vec3 stepExt = (sigmaAbs * pleo * clarBoost + vec3(veilGlint * 1.8 + crackDark * 5.2)) * dt;
        vec3 stepAtten = exp(-stepExt);

        // Very subtle crystal micro-scatter + gleaming internal healed trichite mirrors!
        float backAlign = pow(max(sat(dot(inRd, -rimDir)), 1e-4), 1.6);
        float glowBoost = (uLightMode == 3) ? 1.85 : ((uLightMode == 2) ? 0.85 : 1.15);
        vec3 localIrrad = keyCol * 0.58 + rimCol * (0.45 + 0.95 * backAlign) * glowBoost + fillCol * 0.35;

        vec3 veilCol = (uLightMode == 1) ? vec3(0.95) : vec3(1.00, 0.93, 0.96);
        internalLight += transmittance * (
            (vec3(1.0) - stepAtten) * microScatter * localIrrad * 0.55 +
            veilCol * veilGlint * localIrrad * 4.40 * dt
        );
        transmittance *= stepAtten;

        if (max(transmittance.r, max(transmittance.g, transmittance.b)) < 0.015) break;
        pCur += inRd * dt;
    }

    // Rear-face exit refraction + internal Fresnel reflection (creates jewel brilliance!)
    vec3 beyond = vec3(0.0);
    if (max(transmittance.r, max(transmittance.g, transmittance.b)) >= 0.015) {
        if (!exited) pExit = pCur;
        vec3 nBack = -calcNormal(pExit, 1.0);
        float cosB = sat(dot(-inRd, nBack));
        float Fback = 0.057 + 0.943 * pow(max(1.0 - cosB, 1e-5), 5.0);
        vec3 tirRefl = studioSky(reflect(inRd, nBack), pExit, 0.04) * 1.45;

        vec3 outRd = refract(inRd, nBack, 1.63);
        if (dot(outRd, outRd) < 0.01) {
            // Total Internal Reflection off rear polished/striated crystal walls -> fiery jewel edges!
            beyond = tirRefl * 1.25;
        } else {
            outRd = normalize(outRd);
            // Bright studio light-table illumination shining cleanly through the crystal!
            vec3 skyBehind = studioSky(outRd, pExit, 0.04) * 1.85;
            float gT = (outRd.y < -0.001) ? min(FAR, -pExit.y / outRd.y) : FAR;
            vec3 bgSample = skyBehind;
            if (gT < FAR && gT > 0.01) {
                vec3 benchBehind = shadeBenchSimple(pExit + outRd * gT, outRd) * 2.10;
                // Blend bright bounce & studio light-table behind the translucent slice
                bgSample = mix(benchBehind, skyBehind, 0.45);
            }
            beyond = mix(bgSample, tirRefl, Fback * 0.85);
        }
    }

    vec3 transmitted = internalLight + transmittance * beyond;
    vec3 col = mix(transmitted, exteriorRefl, F) + directSpec * 0.30;
    return max(col, vec3(0.0));
}

// Shade Pale Pegmatite Albite / Cleavelandite Matrix Base (matId == 3.0)
vec3 shadeMatrix(vec3 p, vec3 n, vec3 rd) {
    vec3 v = -rd;
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLightRig(p, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    float sh = softShadow(p + n * 0.014, keyDir, 3.2);
    float ao = calcAO(p, n);

    // Bladed cleavelandite feldspar plates + sparkling lilac-purple lepidolite mica flecks!
    float f1 = fbm3(p * 11.5 + vec3(2.1, 4.7, 1.3));
    float bladeStri = 0.5 + 0.5 * sin(p.x * 46.0 + p.z * 32.0 + 3.0 * f1);
    float f2 = vnoise3(p * 64.0);
    float lepi = smoothstep(0.60, 0.84, fbm3(p * 18.0 + vec3(8.3, 1.9, 5.4)));
    float micaSpark = pow(sat(vnoise3(p * 135.0 + vec3(3.1, 7.2, 4.8))), 6.0) * (0.35 + 0.65 * lepi);

    vec3 nRock = normalize(n + vec3(
        vnoise3(p * 54.0 + vec3(1.0, 0.0, 0.0)) - 0.5,
        vnoise3(p * 54.0 + vec3(0.0, 1.0, 0.0)) - 0.5,
        vnoise3(p * 54.0 + vec3(0.0, 0.0, 1.0)) - 0.5
    ) * 0.24 + vec3(bladeStri - 0.5, 0.0, 0.5 - bladeStri) * 0.08);

    vec3 albedo = mix(vec3(0.40, 0.39, 0.37), vec3(0.65, 0.63, 0.59), f1 * 0.72 + 0.28 * bladeStri);
    albedo = mix(albedo, vec3(0.42, 0.20, 0.38), 0.44 * lepi);
    albedo *= (0.86 + 0.24 * f2);

    if (uLightMode == 1) {
        float l = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
        albedo = vec3(sat(0.14 + l * 1.05));
    }

    float diff = orenNayar(nRock, v, keyDir, 0.76) * sh;
    float ndf = max(dot(nRock, fillDir) * 0.5 + 0.5, 0.0);
    float ndr = max(dot(nRock, rimDir), 0.0);
    vec3 hemi = (uLightMode == 1) ? vec3(0.075) : vec3(0.075, 0.078, 0.084);
    if (uLightMode == 3) hemi *= 0.46;

    float spec = ggxSpec(nRock, v, keyDir, 0.34) * sh * 0.22 + ggxSpec(nRock, v, keyDir, 0.09) * sh * micaSpark * 0.85;
    vec3 micaTint = (uLightMode == 1) ? vec3(0.80) : mix(vec3(0.95), vec3(0.92, 0.70, 0.96), lepi);
    vec3 col = ao * albedo * (keyCol * diff + fillCol * ndf * 0.48 + rimCol * ndr * 0.34 + hemi) + keyCol * micaTint * spec;
    return max(col, vec3(0.0));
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
        // ~2.5x gemological macro framing the deep rubellite crimson core, crystal-clear achroite collar,
        // deep emerald verdelite rind, stepped trigonal phantoms, crisp internal feathers & striated edge!
        eye   = vec3(0.46 + 0.08 * camSway, 0.72, 1.54);
        at    = vec3(0.28, 0.38, 0.22);
        focal = 3.55;
    } else {
        // Hero 3/4 museum view showcasing the grounded glowing watermelon slice & striated companion prism
        eye   = vec3(0.56 + 0.30 * camSway, 1.24, 2.48 - 0.12 * camSway);
        at    = vec3(-0.08, 0.40, 0.02);
        focal = 2.45;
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
            return (uLightMode == 1) ? vec3(0.10) : vec3(0.064, 0.070, 0.082);
        }
        return shadeBenchSimple(eye + rd * groundT, rd);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p, hit.x);
    if (abs(hit.y - 3.0) < 0.25) {
        return shadeMatrix(p, n, rd);
    }
    return shadeTourmalineGem(p, n, rd, hit.y);
}

void main() {
    // 2x rotated-grid supersampling
    vec3 c0 = render(vec2(-0.24, 0.18));
    vec3 c1 = render(vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));
    float expScale = (uCamMode == 1) ? 0.94 : ((uLightMode == 3) ? 0.86 : 0.96);
    vec3 mapped = acesToneMap(linear * expScale);
    if (uLightMode == 1) {
        float g = dot(mapped, vec3(0.2126, 0.7152, 0.0722));
        mapped = vec3(g);
    }
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    fragColor = vec4(sat(srgb), 1.0);
}
