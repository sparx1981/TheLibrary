#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Quadratic smin/smax, tetrahedral SDF normals, clearance-to-travel soft shadows,
// and ellipsoid primitive adapted from Inigo Quilez.
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-20-lotus-receptacle-and-embedded-nutlets
//
// Lotus Receptacle & Embedded Nutlets (Nelumbo nucifera)
// ======================================================
// Inverted-conical spongy Nelumbo nucifera torus with fluted longitudinal vascular ribs,
// tubercle-studded curved aquatic peduncle, 19 concentric alveolar sockets (1 center +
// 6 inner + 12 outer) with raised porous aerenchyma collars, 18 recessed ovoid nutlets
// with pointed apical stylar beaks showing clear annular clearance gaps, and 1 empty
// outer socket revealing deep spongy cavity geometry.
//
// Standard Uniforms (renders a complete hero frame with uResolution alone):
//   uResolution - viewport dimensions in pixels
//   uTime       - elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
//   uOpen       - 0.0 = intact receptacle; 1.0 = longitudinal botanical half-section
//   uLightMode  - 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit SSS
//   uCamMode    - 0 = Hero 3/4 framing, 1 = ~2.5x Macro alveolar sockets & nutlets close-up

precision highp float;
precision highp int;

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float H_REC       = 1.12;
const float R_REC_TOP   = 0.86;
const int   EMPTY_PIT   = 7; // Prominent outer socket left empty & bisected in cutaway

// --- Utility & Procedural Noise (Hoskins Hash without Sine) ---

float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * noise3D(p);
        p = p * 2.05 + vec3(17.3, 31.1, 11.7);
        a *= 0.5;
    }
    return v;
}

float fbm4(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise3D(p);
        p = p * 2.07 + vec3(13.1, 29.7, 19.3);
        a *= 0.5;
    }
    return v;
}

// Cellular Voronoi F1 distance for fine spongy aerenchyma tissue
float cellularF1(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    float md = 4.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 g = vec2(float(x), float(y));
            vec2 o = hash22(i + g);
            vec2 r = g + (0.18 + 0.64 * o) - f;
            md = min(md, dot(r, r));
        }
    }
    return sqrt(md);
}

// Quilez quadratic smooth min / max & primitives
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

// --- Botanical Frame, Peduncle & 19-Socket Receptacle Geometry ---

struct SDFEval {
    float d;
    int   matId;     // 0 = bench, 1 = receptacle/peduncle, 2 = nutlet
    int   pitIdx;    // nearest pit index [0..18] or -1
    float dPit;      // signed distance to nearest alveolar pit cavity
    float dCut;      // signed distance to cutaway section plane
    float dTopSurf;  // signed distance to domed top surface
    float ribMask;   // longitudinal vascular rib crest factor
    float stalkMask; // 1 on peduncle, 0 on receptacle
    vec3  nutLocal;  // nutlet-local coords for striation alignment
};

// Gently curved aquatic peduncle centerline in world space for y in [0, 0.62]
vec2 peduncleCenterXZ(float y, float phase) {
    float t = sat(y / 0.62);
    float sway = sin(TAU * phase) * 0.022 * t * t;
    float cx = 0.06 * (1.0 - t) - 0.030 * sin(t * PI) + sway;
    float cz = -0.22 * (1.0 - t) - 0.12 * t - 0.040 * sin(t * PI);
    return vec2(cx, cz);
}

// Transform world point p into receptacle local coordinates q (y=0 base, y=H_REC top)
// Tilted ~24 deg toward +Z so cratered top plane, rim & fluted cone all read prominently
vec3 toReceptacleLocal(vec3 p, float phase) {
    vec2 baseXZ = peduncleCenterXZ(0.62, phase);
    vec3 pivot = vec3(baseXZ.x, 0.62, baseXZ.y);
    vec3 q = p - pivot;
    float swayTilt = 0.028 * sin(TAU * phase);
    q.xy = rot2(0.07 + 0.018 * cos(TAU * phase)) * q.xy;
    q.zy = rot2(-(0.42 + swayTilt)) * q.zy;
    return q;
}

// 19 concentric alveolar pit centers (1 center + 6 inner + 12 outer) with subtle natural jitter
vec2 getPitCenter(int idx) {
    if (idx == 0) {
        return vec2(0.004, -0.003);
    }
    if (idx <= 6) {
        float k = float(idx - 1);
        float a = k * (TAU / 6.0);
        float jR = 0.278 + 0.009 * sin(k * 2.7 + 0.6);
        float jA = a + 0.028 * cos(k * 3.1);
        return vec2(cos(jA), sin(jA)) * jR;
    }
    float k = float(idx - 7);
    float a = k * (TAU / 12.0);
    float jR = 0.542 + 0.010 * cos(k * 2.3 + 1.1);
    float jA = a + 0.022 * sin(k * 4.1 + 0.4);
    return vec2(cos(jA), sin(jA)) * jR;
}

float getPitRadius(int idx) {
    if (idx == 0) return 0.098;
    float k = float(idx);
    return 0.094 + 0.004 * sin(k * 2.13 + 0.4);
}

float recTopHeight(float r2d) {
    float rn = min(r2d / R_REC_TOP, 1.25);
    float dome = 0.038 * (1.0 - rn * rn);
    // Subtle raised perimeter torus lip framing the cratered top plate
    float rimDr = r2d - 0.835;
    float rimRidge = 0.022 * exp(-(rimDr * rimDr) * 240.0);
    return H_REC + dome + rimRidge;
}

// Classic Nelumbo inverted bell-cone profile with distinct 12-scalloped outer rim lip & undercut crease
float recProfileRadius(float y, float ang, out float ribCrest) {
    float t = sat(y / H_REC);
    // Graceful conical taper with subtle concave lower neck & convex upper shoulder
    float bell = 0.36 * t + 0.64 * smoothstep(0.0, 1.0, t);
    float rBase = 0.112 + 0.728 * bell;

    // Subtle undercut shadow crease below the outer rim lip
    float dtCrease = t - 0.845;
    float underCrease = -0.024 * exp(-(dtCrease * dtCrease) * 185.0);

    // Thickened, gently 12-scalloped outer perimeter torus collar
    float dtLip = (t - 0.948) / 0.052;
    float rimLip = 0.056 * exp(-(dtLip * dtLip) * 1.80);
    float outerLobe = (0.018 + 0.018 * smoothstep(0.84, 0.98, t)) * smoothstep(0.42, 0.94, t) * cos(12.0 * ang + 0.12 * sin(t * 4.0));

    // 20 pronounced longitudinal fibrous vascular ribs from stem junction to undercut crease
    float ribPhase = 20.0 * ang + 0.26 * sin(ang * 3.0 + t * 2.2);
    float ribWave = 0.5 + 0.5 * cos(ribPhase);
    float ribSharp = pow(max(ribWave, 1e-6), 1.65);
    float ribEnv = smoothstep(0.03, 0.32, t) * (1.0 - smoothstep(0.84, 0.95, t));
    ribCrest = ribSharp * ribEnv;

    return rBase + underCrease + rimLip + outerLobe + 0.028 * ribCrest;
}

// Single nutlet SDF (ovoid body + pointed apical stylar beak)
float sdNutlet(vec3 nq, float scale) {
    float rx = 0.072 * scale;
    float ry = 0.112 * scale;
    float u = clamp(nq.y / ry, -1.0, 1.0);
    float taper = 1.0 - 0.10 * u;
    vec3 eRad = vec3(rx * taper, ry, rx * taper);
    float dBody = sdEllipsoid(nq, eRad) * 0.84;

    // Pointed apical stylar beak (mucro)
    float bStart = ry * 0.82;
    float bEnd = ry + 0.038 * scale;
    float bh = clamp((nq.y - bStart) / max(bEnd - bStart, 1e-4), 0.0, 1.0);
    float bRad = mix(0.019 * scale, 0.0020, bh);
    vec3 bClosest = vec3(0.0, clamp(nq.y, bStart, bEnd), 0.0);
    float dBeak = (length(nq - bClosest) - bRad) * 0.72;

    return smin(dBody, dBeak, 0.011);
}

// Peduncle (aquatic stalk) with longitudinal ridges and scattered prickly tubercles
float peduncleSDF(vec3 p, float phase, float zCut, float openAmt) {
    if (p.y > 0.82 || p.y < -0.15) {
        float dy = max(p.y - 0.75, -p.y);
        return max(dy, length(p.xz - peduncleCenterXZ(sat(p.y / 0.62) * 0.62, phase)) - 0.20);
    }
    float yClamped = clamp(p.y, 0.0, 0.66);
    vec2 cXZ = peduncleCenterXZ(yClamped, phase);
    vec2 dXZ = p.xz - cXZ;
    float r = length(dXZ);
    float ang = atan(dXZ.y, dXZ.x + 1e-6);

    float t = sat(p.y / 0.62);
    float rStalk = mix(0.074, 0.065, smoothstep(0.0, 0.45, t));
    rStalk = mix(rStalk, 0.115, smoothstep(0.58, 1.0, t));
    // Subtle resting basal collar at y=0
    float baseFlare = 0.030 * exp(-(p.y * p.y) * 260.0);
    rStalk += baseFlare;

    // Longitudinal stalk ribs
    float stalkRibs = 0.0045 * (0.5 + 0.5 * cos(14.0 * ang + 0.5 * t));
    rStalk += stalkRibs * smoothstep(0.04, 0.25, t);

    // Scattered prickly lotus peduncle tubercles
    float tubercle = 0.0;
    if (r < 0.16 && p.y > 0.06 && p.y < 0.56) {
        vec2 tGrid = vec2(ang * (10.0 / TAU) * 2.4, p.y * 15.0);
        vec2 tid = floor(tGrid);
        vec2 tf = fract(tGrid) - 0.5;
        vec2 rnd = hash22(tid + vec2(3.7, 9.1));
        vec2 off = (rnd - 0.5) * 0.46;
        float td = length(tf - off);
        float present = step(0.42, hash12(tid + vec2(17.2, 5.3)));
        tubercle = present * 0.011 * pow(max(1.0 - smoothstep(0.0, 0.30, td), 0.0), 1.6);
    }

    float dRadial = (r - (rStalk + tubercle)) * 0.76;
    float dCaps = max(-p.y, p.y - 0.70);
    float dStalk = smax(dRadial, dCaps, 0.018);

    // Keep supporting stalk intact below the receptacle cutaway base so the halved torus stays anchored
    return dStalk;
}

SDFEval specimenSDF(vec3 p, float openAmt, float phase) {
    SDFEval res;
    res.matId = 1;
    res.pitIdx = -1;
    res.dPit = 10.0;
    res.dCut = -10.0;
    res.dTopSurf = 10.0;
    res.ribMask = 0.0;
    res.stalkMask = 0.0;
    res.nutLocal = vec3(0.0);

    // Tight world-space bounding sphere skip for fast empty-space traversal
    vec3 boundCenter = vec3(0.0, 1.00, 0.12);
    float dBound = length(p - boundCenter) - 1.44;
    if (dBound > 0.48) {
        res.d = dBound;
        return res;
    }

    float zCut = (openAmt > 0.001) ? mix(1.25, 0.0, smoothstep(0.0, 1.0, openAmt)) : 1.25;

    float dStalk = peduncleSDF(p, phase, zCut, openAmt);
    vec3 q = toReceptacleLocal(p, phase);

    float r2d = length(q.xz);
    float ang = atan(q.z, q.x + 1e-6);
    float ribCrest = 0.0;
    float rProf = recProfileRadius(q.y, ang, ribCrest);
    res.ribMask = ribCrest;

    float dSide = (r2d - rProf) * 0.74;
    float yTop = recTopHeight(r2d);

    float dPitMin = 10.0;
    float dNutMin = 10.0;
    int nearPit = -1;
    float collarLift = 0.0;
    vec3 nearNutLocal = vec3(0.0);

    bool inSocketZone = (q.y > 0.50 && q.y < 1.38 && r2d < 0.88);
    if (inSocketZone) {
        for (int i = 0; i < 19; i++) {
            vec2 c = getPitCenter(i);
            vec2 d2 = q.xz - c;
            float dist2D = length(d2);
            float rp = getPitRadius(i);

            if (dist2D < 0.24) {
                float ySurf = recTopHeight(length(c));
                // Raised porous spongy collar rim around socket mouth
                float ringD = dist2D - (rp + 0.020);
                collarLift += 0.024 * exp(-(ringD * ringD) * 1450.0);

                // Radiating pit axis converging inward toward stem base
                float pitDepth = 0.41;
                float yBot = ySurf - pitDepth;
                float s = sat((q.y - yBot) / pitDepth);
                vec2 cShifted = c * mix(0.80, 1.0, s);

                // Teardrop / ampulla cavity SDF (swells below mouth, hemispherical floor)
                float swell = 0.016 * sin(s * PI) * (1.0 - 0.25 * s);
                float cavRad = rp * (0.85 + 0.15 * s) + swell;
                vec3 pAxis = vec3(cShifted.x, clamp(q.y, yBot + 0.08, ySurf + 0.20), cShifted.y);
                float dPit = (length(q - pAxis) - cavRad) * 0.78;

                if (dPit < dPitMin) {
                    dPitMin = dPit;
                    nearPit = i;
                }

                // Seated ovoid nutlet in 18 of 19 sockets (EMPTY_PIT left open to show cavity depth)
                if (i != EMPTY_PIT && q.y > yBot + 0.02) {
                    float fi = float(i);
                    float scale = 0.95 + 0.07 * sin(fi * 1.73 + 0.5);
                    float rattle = 0.5 + 0.5 * sin(TAU * phase * 2.0 + fi * 1.37);
                    float lift = 0.016 * rattle;
                    float ry = 0.112 * scale;
                    // Upper ~35-40% of domed nutlet crown & pointed beak clearly visible inside crisp dark annular gap
                    float yNutCenter = ySurf + 0.018 - ry + lift;
                    vec2 cNut = c * mix(0.80, 1.0, sat((yNutCenter - yBot) / pitDepth));
                    vec3 nq = q - vec3(cNut.x, yNutCenter, cNut.y);

                    // Subtle natural radial tilt + organic rattle rock
                    float tiltA = 0.07 * sin(fi * 2.41) + 0.04 * sin(TAU * phase + fi);
                    float tiltB = 0.06 * cos(fi * 3.17) + 0.03 * cos(TAU * phase + fi * 1.3);
                    nq.xy = rot2(tiltA) * nq.xy;
                    nq.zy = rot2(tiltB) * nq.zy;
                    float dNut = sdNutlet(nq, scale);

                    // In cutaway mode, remove nutlets strictly belonging to the sliced-off front half
                    if (openAmt > 0.001 && c.y > zCut + 0.035) {
                        dNut = smax(dNut, q.z - (zCut + 0.05), 0.004);
                    }
                    if (dNut < dNutMin) {
                        dNutMin = dNut;
                        nearNutLocal = nq / scale;
                    }
                }
            } else {
                dPitMin = min(dPitMin, dist2D - 0.120);
            }
        }
    }

    float collarFade = smoothstep(H_REC - 0.14, H_REC - 0.01, q.y);
    float yTopCollar = yTop + collarLift * collarFade;
    float dTop = q.y - yTopCollar;
    float dBot = -0.025 - q.y;

    float dRec = smax(dSide, dTop, 0.034);
    dRec = smax(dRec, dBot, 0.030);

    // Subtract 19 teardrop alveolar cavities smoothly to form spongy socket lips
    if (inSocketZone) {
        dRec = smax(dRec, -dPitMin, 0.016);
    }

    // Longitudinal botanical half-section cutaway (uOpen -> 1.0)
    float dCut = q.z - zCut;
    if (openAmt > 0.001) {
        dRec = smax(dRec, dCut, 0.008);
    }

    // Smoothly join curved peduncle to receptacle base
    float dBody = smin(dRec, dStalk, 0.062);

    res.dPit = dPitMin;
    res.pitIdx = nearPit;
    res.dCut = dCut;
    res.dTopSurf = dTop;
    res.stalkMask = smoothstep(0.18, -0.02, q.y);
    res.nutLocal = nearNutLocal;

    if (dNutMin < dBody) {
        res.d = dNutMin;
        res.matId = 2;
    } else {
        res.d = dBody;
        res.matId = 1;
    }
    return res;
}

float mapSDF(vec3 p, float openAmt, float phase) {
    return specimenSDF(p, openAmt, phase).d;
}

// --- Conservative Raymarching with Overshoot Bisection ---

struct HitInfo {
    bool  hit;
    float t;
    bool  isBench;
};

HitInfo marchScene(vec3 ro, vec3 rd, float openAmt, float phase) {
    HitInfo res;
    res.hit = false;
    res.t = 24.0;
    res.isBench = false;

    float tBench = 24.0;
    if (rd.y < -0.0005 && ro.y > 0.0) {
        float tb = -ro.y / rd.y;
        if (tb > 0.0 && tb < 22.0) {
            tBench = tb;
        }
    }

    // Specimen bounding sphere intersection
    vec3 boundCenter = vec3(0.0, 1.00, 0.12);
    float boundR = 1.48;
    vec3 oc = ro - boundCenter;
    float b = dot(oc, rd);
    float c = dot(oc, oc) - boundR * boundR;
    float disc = b * b - c;

    float tSpec = 24.0;
    if (disc >= 0.0) {
        float s = sqrt(disc);
        float tNear = max(0.02, -b - s);
        float tFar = min(tBench + 0.05, -b + s);

        if (tFar > tNear) {
            float t = tNear;
            float tPrev = tNear;
            const float hitEps = 0.00075;
            const float minStep = 0.00032; // < 0.5 * hitThreshold

            for (int i = 0; i < 200; i++) {
                vec3 p = ro + rd * t;
                float d = mapSDF(p, openAmt, phase);

                if (d < 0.0) {
                    // 5-step binary bisection on overshoot
                    float lo = tPrev;
                    float hi = t;
                    for (int j = 0; j < 5; j++) {
                        float mid = 0.5 * (lo + hi);
                        if (mapSDF(ro + rd * mid, openAmt, phase) < 0.0) {
                            hi = mid;
                        } else {
                            lo = mid;
                        }
                    }
                    tSpec = 0.5 * (lo + hi);
                    break;
                }
                if (d < hitEps) {
                    tSpec = t;
                    break;
                }

                tPrev = t;
                float stepK = (d < 0.08) ? 0.46 : 0.74;
                t += max(d * stepK, minStep);
                if (t > tFar) break;
            }
        }
    }

    if (tSpec < tBench && tSpec < 22.0) {
        res.hit = true;
        res.t = tSpec;
        res.isBench = false;
    } else if (tBench < 22.0) {
        res.hit = true;
        res.t = tBench;
        res.isBench = true;
    }
    return res;
}

// --- Unit-Sign Tetrahedral SDF Normals (Quilez) ---

vec3 calcNormal(vec3 p, float openAmt, float phase) {
    const float e = 0.00075;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapSDF(p + k.xyy * e, openAmt, phase) +
        k.yyx * mapSDF(p + k.yyx * e, openAmt, phase) +
        k.yxy * mapSDF(p + k.yxy * e, openAmt, phase) +
        k.xxx * mapSDF(p + k.xxx * e, openAmt, phase)
    );
}

// --- Clearance-to-Travel Soft Shadows & Ambient Occlusion (Quilez) ---

float calcSoftShadow(vec3 ro, vec3 rd, float openAmt, float phase, float tMin, float tMax, float k) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 64; i++) {
        vec3 p = ro + rd * t;
        float h = mapSDF(p, openAmt, phase);
        if (h < 0.0006) return 0.0;
        res = min(res, k * h / t);
        t += clamp(h * 0.56, 0.015, 0.24);
        if (t > tMax) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 N, float openAmt, float phase) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.020 + 0.055 * float(i);
        float d = min(p.y + N.y * h, mapSDF(p + N * h, openAmt, phase));
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 1.95 * occ);
}

// --- Studio Atmosphere & GGX PBR ---

vec3 studioEnv(vec3 rd) {
    float y = sat(rd.y * 0.5 + 0.5);
    // Warm museum limestone-travertine atmospheric backdrop
    vec3 lowCol = vec3(0.24, 0.21, 0.175);
    vec3 midCol = vec3(0.45, 0.41, 0.35);
    vec3 topCol = vec3(0.65, 0.615, 0.55);

    if (uLightMode == 1) {
        lowCol = vec3(0.23);
        midCol = vec3(0.42);
        topCol = vec3(0.64);
    } else if (uLightMode == 2) {
        lowCol = vec3(0.15, 0.135, 0.12);
        midCol = vec3(0.27, 0.255, 0.235);
        topCol = vec3(0.43, 0.415, 0.395);
    } else if (uLightMode == 3) {
        lowCol = vec3(0.20, 0.17, 0.135);
        midCol = vec3(0.37, 0.325, 0.265);
        topCol = vec3(0.57, 0.51, 0.42);
    }

    vec3 env = mix(lowCol, midCol, smoothstep(0.0, 0.48, y));
    env = mix(env, topCol, smoothstep(0.48, 1.0, y));

    vec3 softBox = normalize(vec3(-0.35, 0.82, 0.45));
    float sb = pow(max(dot(rd, softBox), 0.0), 12.0);
    vec3 sbCol = (uLightMode == 1) ? vec3(0.32) : vec3(0.38, 0.33, 0.26);
    env += sbCol * sb;

    if (uLightMode == 3) {
        vec3 backDir = normalize(vec3(0.18, 0.38, -0.90));
        float glow = pow(max(dot(rd, backDir), 0.0), 6.0);
        env += vec3(0.85, 0.60, 0.30) * glow;
    }
    return env;
}

float ggxD(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / (PI * denom * denom + 1e-5);
}

float schlickG(float ndv, float ndl, float rough) {
    float k = rough + 1.0;
    k = (k * k) * 0.125;
    float gv = ndv / (ndv * (1.0 - k) + k);
    float gl = ndl / (ndl * (1.0 - k) + k);
    return gv * gl;
}

vec3 evalLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, float f0, float shadow) {
    vec3 H = normalize(L + V);
    float ndl = max(dot(N, L), 0.0);
    float ndv = max(dot(N, V), 0.001);
    float ndh = max(dot(N, H), 0.0);
    float vdh = max(dot(V, H), 0.0);

    float D = ggxD(ndh, rough);
    float G = schlickG(ndv, ndl, rough);
    float F = f0 + (1.0 - f0) * pow(max(1.0 - vdh, 0.0), 5.0);

    vec3 spec = vec3(D * G * F / (4.0 * ndv * ndl + 0.001));
    vec3 diff = (1.0 - F) * albedo / PI;
    return (diff + spec) * lightCol * ndl * shadow;
}

// Narkowicz ACES Filmic Tone Mapping Curve
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// --- Material & Botanical Surface Shading ---

vec3 shadeScene(vec3 p, vec3 N, vec3 V, bool isBench, float openAmt, float phase) {
    vec3 albedo = vec3(0.5);
    float rough = 0.72;
    float f0 = 0.032;
    float sssStrength = 0.0;
    float wallThick = 0.08;
    float velvetStrength = 0.0;

    if (isBench) {
        // Dark tranquil slate / honed travertine museum tabletop
        float grain = fbm3(vec3(p.xz * 4.5, 1.4));
        float fineG = noise3D(vec3(p.xz * 26.0, 4.7));
        float radial = exp(-dot(p.xz, p.xz) * 0.085);

        vec3 slateDark = vec3(0.052, 0.055, 0.060);
        vec3 travMid   = vec3(0.105, 0.100, 0.092);
        albedo = mix(slateDark, travMid, radial * 0.78);
        albedo *= (0.88 + 0.18 * grain + 0.06 * fineG);
        rough = mix(0.76, 0.62, radial * 0.35 + grain * 0.25);
        f0 = 0.028;

        if (uLightMode == 1) {
            float g = dot(albedo, vec3(0.299, 0.587, 0.114));
            albedo = vec3(g);
        }
    } else {
        SDFEval ev = specimenSDF(p, openAmt, phase);
        vec3 q = toReceptacleLocal(p, phase);
        float r2d = length(q.xz);
        float ang = atan(q.z, q.x + 1e-6);

        if (ev.matId == 2) {
            // --- Hard Ovoid Nutlets with Pointed Apical Stylar Beaks ---
            float pitIdF = float(max(ev.pitIdx, 0));
            vec3 nLocal = ev.nutLocal;

            float coatVar = hash12(vec2(pitIdF, 7.3));
            float fineCoat = fbm3(nLocal * 30.0 + vec3(pitIdF * 3.1));
            float striation = 0.5 + 0.5 * cos(atan(nLocal.z, nLocal.x + 1e-6) * 28.0 + fineCoat * 2.2);

            vec3 espressoOlive   = vec3(0.062, 0.044, 0.024);
            vec3 roastedChestnut = vec3(0.185, 0.088, 0.032);
            vec3 oliveMahogany   = vec3(0.125, 0.082, 0.034);

            albedo = mix(espressoOlive, roastedChestnut, smoothstep(0.20, 0.85, coatVar * 0.65 + fineCoat * 0.35));
            albedo = mix(albedo, oliveMahogany, 0.30 * (1.0 - smoothstep(-0.07, 0.06, nLocal.y)));
            albedo *= (0.88 + 0.10 * striation + 0.14 * fineCoat);

            // Subtle pale buff stylar collar near beak base & dark burnished mucro tip
            float beakZone = smoothstep(0.082, 0.104, nLocal.y) * (1.0 - smoothstep(0.110, 0.130, nLocal.y));
            albedo = mix(albedo, vec3(0.36, 0.27, 0.15), beakZone * 0.34);
            float beakTip = smoothstep(0.118, 0.142, nLocal.y);
            albedo = mix(albedo, vec3(0.055, 0.036, 0.022), beakTip * 0.75);

            // Micro-normal polish striation
            vec3 upRef = (abs(N.y) < 0.9) ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
            vec3 tDir = normalize(cross(N, upRef));
            N = normalize(N + tDir * (striation - 0.5) * 0.042);

            rough = mix(0.18, 0.27, fineCoat);
            f0 = 0.060;
            sssStrength = 0.03;
        } else {
            // --- Spongy Nelumbo Receptacle & Tubercle-Studded Peduncle ---
            float hRec = sat(q.y / H_REC);
            float fibers = fbm4(vec3(cos(ang) * 14.0, sin(ang) * 14.0, q.y * 4.5));
            float fineFibers = fbm3(vec3(cos(ang) * 44.0, sin(ang) * 44.0, q.y * 8.5));
            float fineTex = fbm3(q * 32.0 + vec3(2.3, 5.1, 1.7));
            float weather = fbm3(q * 4.2 + vec3(7.1, 1.3, 4.9));

            // Fine multi-scale spongy cellular aerenchyma micro-pores (top septa & cutaway face)
            float poreTopA = cellularF1(q.xz * 72.0 + vec2(fineTex * 0.6));
            float poreTopB = noise3D(q * 92.0);
            float topPore = smoothstep(0.14, 0.48, poreTopA) * 0.62 + poreTopB * 0.38;

            // Anisotropic vertical air canals & honeycomb pores on longitudinal cutaway face
            float poreCutA = cellularF1(vec2(q.x * 58.0, q.y * 22.0) + vec2(fineTex * 0.4, 0.0));
            float cutPore = smoothstep(0.12, 0.46, poreCutA) * 0.72 + poreTopB * 0.28;

            // 3D spongy micro-pores inside pit walls (zero vertical stretching)
            float pitWallPore = smoothstep(0.28, 0.74, fbm3(q * 54.0));

            // Clean anatomical zone masks (topMask strictly inside cratered top disk & rim ridge)
            float topZone = smoothstep(H_REC - 0.055, H_REC - 0.005, q.y) * smoothstep(-0.02, 0.12, N.y * 0.72 + 0.28 * (q.y - H_REC + 0.05));
            float topMask = topZone * (1.0 - ev.stalkMask);
            float pitMask = (1.0 - smoothstep(0.0, 0.030, ev.dPit)) * (1.0 - ev.stalkMask);
            float cutMask = (openAmt > 0.001) ? (1.0 - smoothstep(0.0, 0.014, abs(ev.dCut))) : 0.0;
            float stalkMask = ev.stalkMask;
            // Distinct weathered dark-olive/russet perimeter rim-edge band & undercut shadow crease
            float rimLipMask = smoothstep(0.83, 0.93, hRec) * smoothstep(0.68, 0.84, r2d) * (1.0 - topMask * 0.65);
            float underCreaseMask = exp(-((hRec - 0.845) * (hRec - 0.845)) * 185.0) * (1.0 - topMask);

            // 1. Fluted exterior conical wall: rich olive-green / sage-umber with deep valley contrast
            vec3 valleyUmber = vec3(0.085, 0.095, 0.048);
            vec3 sageOlive   = vec3(0.220, 0.258, 0.118);
            vec3 ochreTan    = vec3(0.395, 0.312, 0.155);
            vec3 extCol = mix(valleyUmber, sageOlive, smoothstep(0.10, 0.85, ev.ribMask * 0.68 + weather * 0.32));
            extCol = mix(extCol, ochreTan, smoothstep(0.42, 0.94, hRec * 0.56 + ev.ribMask * 0.34 + fibers * 0.20));
            extCol *= (0.72 + 0.26 * ev.ribMask + 0.18 * fibers + 0.14 * fineFibers + 0.06 * fineTex);
            // Weathered dark-olive / russet rim-edge band and undercut shadow crease
            vec3 rimPatina = mix(vec3(0.24, 0.19, 0.095), vec3(0.36, 0.25, 0.12), weather);
            extCol = mix(extCol, rimPatina, rimLipMask * 0.72);
            extCol *= (1.0 - 0.34 * underCreaseMask);

            // 2. Peduncle: deeper aquatic olive-sage stalk with dark umber tubercles
            vec3 stalkCol = mix(vec3(0.12, 0.155, 0.072), vec3(0.26, 0.265, 0.125), smoothstep(0.2, 0.8, weather * 0.5 + fibers * 0.5));
            float tubSpot = smoothstep(0.68, 0.88, noise3D(p * 26.0));
            stalkCol = mix(stalkCol, vec3(0.085, 0.068, 0.038), tubSpot * 0.48);

            // 3. Gently domed spongy top septa & raised collars: warm toasted cork-tan / ochre-brown
            vec3 septaDark  = vec3(0.245, 0.185, 0.092);
            vec3 septaLight = vec3(0.445, 0.345, 0.185);
            vec3 topCol = mix(septaDark, septaLight, smoothstep(0.18, 0.84, topPore * 0.45 + weather * 0.55));
            float collarRing = smoothstep(0.044, 0.010, abs(ev.dPit - 0.016));
            topCol = mix(topCol, vec3(0.54, 0.42, 0.23), collarRing * 0.48);
            // Distinct darker russet-cork outer perimeter rim ridge framing the top disk
            float rimTopEdge = smoothstep(0.74, 0.88, r2d);
            topCol = mix(topCol, vec3(0.34, 0.24, 0.125), rimTopEdge * 0.55);
            topCol *= (0.76 + 0.28 * topPore);

            // 4. Deep dark espresso-umber alveolar pit throats with fine 3D porous lining
            vec3 throatDeep = vec3(0.055, 0.036, 0.022);
            vec3 throatWall = vec3(0.165, 0.115, 0.062);
            vec3 pitCol = mix(throatDeep, throatWall, smoothstep(0.0, 0.72, pitWallPore * 0.55 + sat((q.y - 0.74) * 2.5) * 0.45));
            pitCol *= (0.78 + 0.28 * pitWallPore);

            // 5. Cutaway cross-section face: warm toasted cork aerenchyma honeycomb + vertical air canals
            float canalWave = 0.5 + 0.5 * sin(q.x * 46.0 + fibers * 4.5);
            float dummyRib;
            float rindMask = smoothstep(-0.025, 0.010, abs(ev.dPit) - 0.014) * (1.0 - smoothstep(0.82, 0.91, r2d / max(recProfileRadius(q.y, ang, dummyRib), 0.1)));
            vec3 aerenCream = vec3(0.50, 0.39, 0.21);
            vec3 aerenPore  = vec3(0.20, 0.14, 0.075);
            vec3 cutCol = mix(aerenPore, aerenCream, smoothstep(0.18, 0.72, cutPore * 0.68 + canalWave * 0.32));
            cutCol = mix(extCol * 0.85, cutCol, rindMask);

            // Compose anatomical zones cleanly
            albedo = mix(extCol, stalkCol, stalkMask);
            albedo = mix(albedo, topCol, topMask * (1.0 - pitMask * 0.55));
            albedo = mix(albedo, pitCol, pitMask * (1.0 - cutMask));
            albedo = mix(albedo, cutCol, cutMask * (1.0 - stalkMask * 0.45));

            // Tactile cellular aerenchyma & longitudinal vascular micro-normal bump
            vec3 upRef = (abs(N.y) < 0.9) ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
            vec3 tAxis = normalize(cross(N, upRef));
            vec3 bAxis = cross(N, tAxis);
            float poreSlope = (topPore - 0.5) * topMask * 0.90 + (pitWallPore - 0.5) * pitMask * 0.65 + (cutPore - 0.5) * cutMask * 1.15;
            float fibSlope = ((fibers - 0.5) * 0.65 + (fineFibers - 0.5) * 0.85) * (1.0 - topMask);
            N = normalize(N + (tAxis * (poreSlope + fibSlope) + bAxis * (fineTex - 0.5) * 0.6) * 0.22);

            rough = mix(0.78, 0.90, topMask + cutMask * 0.5);
            rough = mix(rough, 0.75, stalkMask);
            f0 = 0.024;

            sssStrength = mix(0.24, 0.64, topMask + collarRing * 0.45) * (1.0 - pitMask * 0.6);
            wallThick = mix(0.12, 0.020, collarRing * 0.75 + topMask * 0.25);
            velvetStrength = mix(0.10, 0.22, topMask + cutMask * 0.5);
        }

        if (uLightMode == 1) {
            albedo = vec3(0.52);
            rough = 0.58;
            sssStrength = 0.0;
            velvetStrength = 0.0;
        }
    }

    // --- Studio Lighting Rig per uLightMode ---
    vec3 keyDir, fillDir, rimDir;
    vec3 keyCol, fillCol, rimCol;
    float envGain = 1.0;

    if (uLightMode == 1) {
        keyDir = normalize(vec3(-0.55, 0.72, 0.55));
        fillDir = normalize(vec3(0.75, 0.42, 0.45));
        rimDir = normalize(vec3(0.35, 0.58, -0.74));
        keyCol = vec3(2.35);
        fillCol = vec3(0.76);
        rimCol = vec3(0.95);
        envGain = 0.84;
    } else if (uLightMode == 2) {
        // Dramatic low-angle raking key light carving longitudinal ribs, collars & nutlet beaks
        keyDir = normalize(vec3(-0.92, 0.22, 0.32));
        fillDir = normalize(vec3(0.78, 0.36, 0.48));
        rimDir = normalize(vec3(0.50, 0.46, -0.73));
        keyCol = vec3(3.15, 2.75, 2.15);
        fillCol = vec3(0.46, 0.50, 0.58);
        rimCol = vec3(1.15, 1.00, 0.80);
        envGain = 0.74;
    } else if (uLightMode == 3) {
        // Strong warm backlight skimming across the receptacle top, cellular rims & nutlet crowns
        keyDir = normalize(vec3(0.18, 0.42, -0.89));
        fillDir = normalize(vec3(-0.58, 0.52, 0.62));
        rimDir = normalize(vec3(-0.74, 0.46, -0.49));
        keyCol = vec3(3.65, 2.85, 1.85);
        fillCol = vec3(0.80, 0.84, 0.94);
        rimCol = vec3(1.75, 1.38, 0.90);
        envGain = 0.82;
    } else {
        // Hero: soft golden-amber directional studio light
        keyDir = normalize(vec3(-0.46, 0.74, 0.49));
        fillDir = normalize(vec3(0.74, 0.42, 0.52));
        rimDir = normalize(vec3(0.42, 0.58, -0.70));
        keyCol = vec3(2.70, 2.42, 1.98);
        fillCol = vec3(0.70, 0.74, 0.82);
        rimCol = vec3(1.22, 1.08, 0.88);
        envGain = 0.86;
    }

    float shK = isBench ? 11.0 : 6.0;
    float shKey = calcSoftShadow(p + N * 0.014, keyDir, openAmt, phase, 0.025, 7.5, shK);
    if (!isBench) shKey = mix(0.18, 1.0, shKey);
    float shRim = calcSoftShadow(p + N * 0.014, rimDir, openAmt, phase, 0.025, 6.5, 8.0);
    float ao = calcAO(p, N, openAmt, phase);

    vec3 Lo = vec3(0.0);
    Lo += evalLight(N, V, keyDir, keyCol, albedo, rough, f0, shKey);
    Lo += evalLight(N, V, fillDir, fillCol, albedo, rough, f0, 0.65 + 0.35 * ao);
    Lo += evalLight(N, V, rimDir, rimCol, albedo, rough, f0, shRim);

    vec3 R = reflect(-V, N);
    vec3 envDiff = studioEnv(N) * 0.62 + studioEnv(normalize(N + vec3(0.0, 0.7, 0.0))) * 0.38;
    vec3 envSpec = studioEnv(R);
    float fres = f0 + (1.0 - f0) * pow(max(1.0 - max(dot(N, V), 0.0), 0.0), 5.0);

    float specAtten = (1.0 - rough) * (1.0 - rough);
    Lo += albedo * envDiff * ao * envGain * 0.82;
    Lo += envSpec * fres * specAtten * mix(ao, 1.0, 0.35) * envGain * 0.48;

    // Warm tabletop bounce onto underside of inverted receptacle & peduncle (luminous shadows)
    if (!isBench) {
        float downMask = sat(-N.y * 0.5 + 0.5);
        float benchProx = exp(-p.y * 1.05);
        vec3 bounceTint = (uLightMode == 1) ? vec3(0.28) : vec3(0.36, 0.30, 0.22);
        Lo += albedo * bounceTint * downMask * (0.42 + 0.58 * benchProx) * mix(ao, 1.0, 0.30);
        // Gentle floor to ensure deep pit throats never crush to pure black
        Lo += albedo * ((uLightMode == 1) ? vec3(0.04) : vec3(0.035, 0.028, 0.020));
    }

    // Subtle Beer-Lambert botanical SSS on spongy receptacle rims & collars
    if (!isBench && sssStrength > 0.001) {
        float trans = exp(-wallThick * 24.0);
        float backView = pow(sat(dot(V, -keyDir + N * 0.32)), 2.2);
        float wrap = sat((dot(N, keyDir) + 0.45) / 1.45);
        float rimTrans = pow(sat(dot(V, -rimDir + N * 0.25)), 2.0);
        vec3 sssTint = vec3(1.00, 0.68, 0.26);
        float modeBoost = (uLightMode == 3) ? 2.65 : 0.62;
        Lo += albedo * sssTint * keyCol * (backView * 0.75 + wrap * 0.18) * trans * sssStrength * modeBoost * 0.56;
        Lo += albedo * sssTint * rimCol * rimTrans * trans * sssStrength * 0.24;
    }

    // Dry velvety sheen on spongy septa & cutaway pith
    if (!isBench && velvetStrength > 0.001) {
        float grazing = pow(max(1.0 - max(dot(N, V), 0.0), 0.0), 2.6);
        vec3 velvetCol = vec3(0.45, 0.38, 0.24);
        Lo += velvetCol * grazing * velvetStrength * ao * 0.34;
    }

    if (isBench) {
        float benchFade = smoothstep(4.0, 12.5, length(p.xz));
        Lo = mix(Lo, studioEnv(-V), benchFade);
    }

    return Lo;
}

// --- Main Rendering ---

void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution.xy) / uResolution.y;
    float openAmt = sat(uOpen);
    float phase = fract(uTime / 3.0 - 0.2);

    // Seamless 3.0s sculptural inspection rotation (t=1.2 lands at exact hero azimuth)
    float sway = sin(TAU * (phase - 0.2)) * 0.22;

    vec3 target = vec3(0.0, 1.05, 0.14);
    float camDist = 4.45;
    float camElev = 2.66;
    float focal   = 2.10;
    float baseAz  = 0.32 + sway;

    if (uCamMode == 1) {
        // ~2.5x Macro oblique close-up across 4-6 neighboring sockets & empty cavity throat
        target  = vec3(0.20, 1.54, 0.42);
        camDist = 1.48;
        camElev = 2.42;
        focal   = 2.25;
        baseAz  = 0.36 + sway * 0.30;
    }

    vec3 ro = vec3(
        target.x + sin(baseAz) * camDist,
        camElev,
        target.z + cos(baseAz) * camDist
    );

    vec3 ww = normalize(target - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    vec3 col = studioEnv(rd);

    HitInfo hit = marchScene(ro, rd, openAmt, phase);
    if (hit.hit) {
        vec3 p = ro + rd * hit.t;
        vec3 N = hit.isBench ? vec3(0.0, 1.0, 0.0) : calcNormal(p, openAmt, phase);
        col = shadeScene(p, N, -rd, hit.isBench, openAmt, phase);
    }

    // Subtle museum vignette
    float vig = 1.0 - 0.12 * dot(uv, uv);
    col *= vig;

    // Narkowicz ACES filmic tone mapping & sRGB gamma encoding
    col = acesToneMap(col * 1.06);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    // Strict R == G == B grayscale enforcement in uLightMode == 1
    if (uLightMode == 1) {
        float luma = dot(col, vec3(0.299, 0.587, 0.114));
        col = vec3(luma);
    }

    fragColor = vec4(col, 1.0);
}
