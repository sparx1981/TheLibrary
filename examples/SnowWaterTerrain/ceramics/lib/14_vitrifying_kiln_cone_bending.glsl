#version 300 es
// Study 14: Vitrifying Kiln Cone Bending (Pyrometric Orton Witness Cone Pack)
// Classic triad of tapered equilateral-triangular pyrometric witness cones
// (Guide, Firing, Guard) mounted at an 8-degree initial tilt in a rough
// hand-pinched grogged refractory clay plaque on a kiln-washed cordierite
// shelf inside a firing ceramic kiln. Closed-form circular-arc cantilever SDF
// models differential gravity-driven bending under heatwork: the Guide cone
// arches fully into a glossy vitrified 6-o'clock touchdown, the active center
// Firing cone softens and arcs live across uTime/uOpen with a visible matte-to-
// glassy vitrification front and blackbody incandescence, while the Guard cone
// stands nearly upright with only a slight nod at its tip.
// uOpen (0..1) advances kiln heatwork (further bending and vitrification melt).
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

float hash13(vec3 p) {
    vec3 p3 = fract(p * 0.1031);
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

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.02 + vec2(11.7, 23.1);
        a *= 0.5;
    }
    return s;
}

// Rounded box SDF (Inigo Quilez)
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// Exact 2D equilateral triangle SDF (Inigo Quilez)
float sdEqTriangle2D(vec2 p, float r) {
    const float k = 1.732050808;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) * 0.5;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

// Heatwork progression (0..1) driven smoothly by uTime (3.0s seamless cycle) & uOpen
// At Hero t=1.2 -> ~0.34 (iconic mid-arc firing cone); at Anim t=2.2 -> ~0.88 (deep bending arc!)
float heatworkProgress() {
    float cyc = (0.5 - 0.5 * cos(TAU * fract((uTime - 0.7) / 3.0)));
    return clamp(0.12 + 0.72 * cyc + 0.35 * sat(uOpen), 0.0, 1.0);
}

// ---------------------------------------------------------------------------
// Exact Closed-Form Circular-Arc Cantilever Tapered Triangular Pyrometric Cone
// Evaluates local (sNorm, radialDist, innerCompress) and returns exact SDF!
//   origin: base socket in clay plaque
//   bendAng: total gravity bending angle (rad) above straight socket stub
//   returns vec3(dist, sNorm [0..1 along spine], innerBelly [-1..1])
// ---------------------------------------------------------------------------
vec3 sdBentPyrometricCone(vec3 p, vec3 origin, float bendAng) {
    vec3 q = p - origin;
    const float H = 0.94;      // tall slender pyrometric cone height above plaque
    const float s0 = 0.16;     // cooler rigid base stub seated in clay plaque
    const float Larc = H - s0; // bending cantilever span
    const float tilt0 = 0.14;  // standard 8-degree Orton mounting tilt

    // Initial tilted tangent u0 and bending normal n0 (bends toward +X)
    vec2 u0 = vec2(sin(tilt0), cos(tilt0));
    vec2 n0 = vec2(cos(tilt0), -sin(tilt0));

    float s, uPerp;
    float ba = max(bendAng, 0.03);
    float R = Larc / ba;
    vec2 P0 = u0 * s0;
    vec2 C  = P0 + n0 * R; // center of curvature on the +X (droop) side

    // Project q.xy onto base stub vs circular arc
    float sLin = dot(q.xy, u0);
    if (sLin <= s0) {
        s = clamp(sLin, -0.05, s0);
        uPerp = dot(q.xy - u0 * s, n0);
    } else {
        vec2 relC = q.xy - C;
        float aX = dot(relC, -n0);
        float aY = dot(relC,  u0);
        float phi = atan(aY, aX);
        if (phi < 0.0 && aY < 0.0) phi += TAU;
        float phiC = clamp(phi, 0.0, ba);
        s = s0 + R * phiC;
        vec2 arcOutN = -n0 * cos(phiC) + u0 * sin(phiC);
        vec2 arcPt = C + arcOutN * R;
        vec2 diff = q.xy - arcPt;
        uPerp = -dot(diff, arcOutN);
        vec2 arcTan = u0 * cos(phiC) + n0 * sin(phiC);
        float overTip = max(0.0, dot(diff, arcTan));
        if (phi > ba) {
            s = H + overTip;
        }
    }

    float sNorm = clamp(s / H, 0.0, 1.0);

    // Tapered equilateral triangular pyramid radius (broad seated base -> fine tapering tip)
    float meltFactor = smoothstep(0.55, 2.5, bendAng);
    float slumpSwell = 0.010 * meltFactor * sin(PI * sNorm);
    float triR = mix(0.088, 0.009 + 0.005 * meltFactor, pow(sNorm, 0.92)) + slumpSwell;

    // Subtle viscous compression ripples on the inner bent spine of strongly bending cones
    float ripple = 0.0024 * meltFactor * smoothstep(0.18, 0.78, sNorm) * sin(sNorm * 38.0) * smoothstep(-0.008, 0.035, uPerp);

    // Rounded vitrified glass-melt bevel increases along hotter softening upper cone
    float edgeBevel = mix(0.006, 0.013, meltFactor * smoothstep(0.35, 1.0, sNorm));
    vec2 triP = vec2(q.z, -uPerp);
    float dTri = sdEqTriangle2D(triP, triR) - edgeBevel + ripple;

    // Seamless tapered tip cap (smooth smax rounding — ZERO mushroom step!)
    float tipRound = mix(0.010, 0.016, meltFactor);
    float d = smax(dTri, s - H, tipRound);
    d = max(d, -s - 0.04);

    float innerBelly = clamp(uPerp / max(triR, 0.018), -1.0, 1.0);
    return vec3(d, sNorm, innerBelly);
}

// ---------------------------------------------------------------------------
// Scene SDF
// Returns vec4(dist, matId, sNorm, coneIdx)
//   matId 1.0 = pyrometric cones (coneIdx 0=Guide, 1=Firing, 2=Guard)
//   matId 2.0 = rough hand-pinched grogged refractory clay cone plaque
//   matId 3.0 = kiln-washed cordierite kiln shelf slab
// ---------------------------------------------------------------------------
vec4 mapScene(vec3 p) {
    float hw = heatworkProgress();

    // Non-overlapping staggered triad from LEFT to RIGHT (all bending toward +X!):
    //  Left  (Guard  coneIdx=2): stiffest -> upright 8-deg tilt with gentle thermal tip nod
    //  Mid   (Firing coneIdx=1): active hero cone -> bends dynamically from 3 o'clock to 5 o'clock!
    //  Right (Guide  coneIdx=0): softest -> full vitrified glassy 6-o'clock touchdown kissing the clay plaque!
    float bendGuard  = 0.14 + 0.28 * hw;
    float bendFiring = 0.88 + 1.48 * hw;
    float bendGuide  = 2.86 + 0.22 * hw;

    vec3 cGuard  = sdBentPyrometricCone(p, vec3(-0.46, 0.165,  0.14), bendGuard);
    vec3 cFiring = sdBentPyrometricCone(p, vec3(-0.14, 0.165,  0.02), bendFiring);
    vec3 cGuide  = sdBentPyrometricCone(p, vec3( 0.20, 0.165, -0.14), bendGuide);

    vec4 bestCone = vec4(cGuide.x, 1.0, cGuide.y, 0.0);
    if (cFiring.x < bestCone.x) bestCone = vec4(cFiring.x, 1.0, cFiring.y, 1.0);
    if (cGuard.x  < bestCone.x) bestCone = vec4(cGuard.x,  1.0, cGuard.y,  2.0);

    // 2. Rough hand-pinched grogged refractory clay cone plaque (y in [0.068, 0.22])
    // True 3D hand-patted modulation (fades cleanly across side walls — ZERO vertical extruded stripes!)
    vec3 qp = p - vec3(0.06, 0.135, 0.0);
    float topMask = smoothstep(0.11, 0.175, p.y);
    float sidePat = 0.007 * sin(qp.y * 42.0 + qp.x * 4.5) * (1.0 - topMask);
    float topPinch = (0.012 * sin(qp.x * 6.8 + qp.z * 5.0) + 0.008 * fbm2(qp.xz * 6.5)) * topMask;
    float thumbDimple1 = 0.015 * exp(-dot(qp.xz - vec2(0.42,  0.22), qp.xz - vec2(0.42,  0.22)) / 0.028) * topMask;
    float thumbDimple2 = 0.014 * exp(-dot(qp.xz - vec2(-0.24, -0.22), qp.xz - vec2(-0.24, -0.22)) / 0.030) * topMask;
    // Raised clay pinch-collars pressed around the 3 cone sockets
    float collar = (0.030 * exp(-dot(p.xz - vec2(-0.46,  0.14), p.xz - vec2(-0.46,  0.14)) / 0.030)
                  + 0.030 * exp(-dot(p.xz - vec2(-0.14,  0.02), p.xz - vec2(-0.14,  0.02)) / 0.030)
                  + 0.030 * exp(-dot(p.xz - vec2( 0.20, -0.14), p.xz - vec2( 0.20, -0.14)) / 0.030)) * topMask;
    float dPlaque = sdRoundBox(qp, vec3(0.76, 0.048, 0.38), 0.036) + topPinch + sidePat - collar + thumbDimple1 + thumbDimple2;
    dPlaque = smax(dPlaque, 0.068 - p.y, 0.012);

    // Sintered socket fillet where cones meet plaque (plus molten touchdown weld under Guide tip!)
    float dPack = smin(bestCone.x, dPlaque, 0.020);
    vec4 res = (bestCone.x < dPlaque + 0.004)
        ? vec4(dPack, 1.0, bestCone.z, bestCone.w)
        : vec4(dPack, 2.0, 0.0, -1.0);

    // 3. Dark toasted cordierite kiln shelf slab (y in [0.0, 0.070])
    vec3 qs = p - vec3(0.06, 0.035, 0.0);
    float shelfNoise = 0.0028 * fbm2(qs.xz * 12.0) * smoothstep(0.04, 0.065, p.y);
    float dShelf = sdRoundBox(qs, vec3(1.26, 0.030, 0.86), 0.010) + shelfNoise;

    if (dShelf < res.x) {
        return vec4(dShelf, 3.0, 0.0, -1.0);
    }
    return res;
}

float mapDist(vec3 p) {
    return mapScene(p).x;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.00075;
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

vec4 traceScene(vec3 ro, vec3 rd, float tMax) {
    float t = 0.04;
    float tPrev = t;
    const float hitEps = 0.00045;
    for (int i = 0; i < 128; i++) {
        if (t > tMax) break;
        vec4 h = mapScene(ro + rd * t);
        if (h.x < hitEps) {
            if (h.x < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec4(t, h.y, h.z, h.w);
        }
        tPrev = t;
        t += clamp(h.x * 0.65, 0.0002, 0.18);
    }
    return vec4(-1.0, 0.0, 0.0, -1.0);
}

float calcShadow(vec3 ro, vec3 rd) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0004) return 0.0;
        res = min(res, 11.0 * h / t);
        t += max(h * 0.72, 0.013);
        if (t > 6.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.020 * float(i);
        float d = min(mapDist(p + n * h), p.y + n.y * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.25 * occ, 0.14, 1.0);
}

// ---------------------------------------------------------------------------
// Kiln Environment, Blackbody Thermal Glow & GGX Specular
// ---------------------------------------------------------------------------
vec3 getKeyDir(int lightMode, vec3 p) {
    if (lightMode == 2) {
        return safeNorm(vec3(3.4, 0.85, 0.65) - p * 0.12);
    } else if (lightMode == 3) {
        return safeNorm(vec3(-1.8, 1.55, -3.2) - p * 0.12);
    } else if (lightMode == 1) {
        return safeNorm(vec3(-2.0, 2.5, 2.2) - p * 0.12);
    }
    // Warm-neutral spyhole key light + kiln element glow from back-left
    return safeNorm(vec3(-1.8, 2.4, 2.4) - p * 0.12);
}

// Physical blackbody color ramp (cherry red -> orange-amber -> incandescent gold)
vec3 blackbodyGlow(float temp01) {
    float t = sat(temp01);
    vec3 c1 = vec3(0.42, 0.035, 0.005); // dull cherry red (~780 C)
    vec3 c2 = vec3(1.15, 0.28,  0.025); // bright kiln orange (~1020 C)
    vec3 c3 = vec3(1.85, 0.88,  0.26);  // Cone 6 incandescent amber-gold (~1200 C)
    return mix(mix(c1, c2, smoothstep(0.0, 0.55, t)), c3, smoothstep(0.50, 1.0, t));
}

vec3 kilnEnv(vec3 rd, float rough, int lightMode) {
    float h = sat(rd.y * 0.5 + 0.5);
    if (lightMode == 1) {
        vec3 base = mix(vec3(0.09), vec3(0.22), h);
        vec3 l1 = normalize(vec3(-0.5, 0.6, 0.6));
        float s1 = pow(max(dot(rd, l1), 0.0), mix(56.0, 5.0, rough));
        return base + vec3(1.10) * s1;
    }

    // Warm dark refractory kiln interior with glowing heating-element band in background
    vec3 base = mix(vec3(0.065, 0.036, 0.028), vec3(0.14, 0.09, 0.075), h);
    // Recessed kiln element wall glow along horizon/back
    float backBand = exp(-sq((rd.y - 0.14) / 0.24)) * smoothstep(-0.2, 0.85, -rd.z);
    float brickCourse = 0.82 + 0.18 * sin(rd.y * 28.0);
    base += vec3(0.42, 0.13, 0.035) * backBand * brickCourse * (0.65 + 0.35 * heatworkProgress());

    // Spyhole studio key reflection + warm back kiln element highlight
    vec3 l1 = normalize(vec3(-0.50, 0.58, 0.64));
    float s1 = pow(max(dot(rd, l1), 0.0), mix(72.0, 5.0, rough));
    vec3 l2 = normalize(vec3(0.68, 0.42, 0.58));
    float s2 = pow(max(dot(rd, l2), 0.0), mix(42.0, 4.0, rough));
    vec3 l3 = normalize(vec3(-0.25, 0.35, -0.90));
    float s3 = pow(max(dot(rd, l3), 0.0), mix(24.0, 3.0, rough));

    if (lightMode == 3) {
        base += vec3(0.32, 0.30, 0.32) * s1 + vec3(0.28, 0.26, 0.30) * s2 + vec3(2.10, 0.92, 0.24) * s3;
    } else {
        base += vec3(1.18, 1.08, 0.96) * s1 + vec3(0.44, 0.46, 0.52) * s2 + vec3(0.95, 0.38, 0.10) * s3;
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

// Lower kiln chamber hearth below cordierite shelf (subtle dark firebrick chamber, no distracting sharp grid!)
vec3 shadeKilnFloor(vec3 p, vec3 keyDir, vec3 rd, int lightMode) {
    float r = length(p.xz);
    float tex = fbm2(p.xz * 2.2) * 0.5 + fbm2(p.xz * 6.8) * 0.5;

    vec3 col = (lightMode == 1)
        ? vec3(0.14 + 0.04 * tex)
        : mix(vec3(0.085, 0.055, 0.044), vec3(0.145, 0.095, 0.072), tex);

    vec3 N = vec3(0.0, 1.0, 0.0);
    float sh = calcShadow(p + N * 0.006, keyDir);
    float ao = calcAO(p, N);
    float ndl = max(dot(N, keyDir), 0.0);

    vec3 keyCol = (lightMode == 1) ? vec3(0.95) : vec3(0.95, 0.84, 0.72);
    vec3 amb = (lightMode == 1) ? vec3(0.12) : vec3(0.10, 0.052, 0.036);

    vec3 lit = col * (amb * ao + keyCol * ndl * mix(0.24, 1.0, sh));
    if (lightMode != 1) {
        // Subtle warm radiant kiln-element reflection across hearth floor
        float backGlow = smoothstep(-0.5, 4.5, -p.z) * smoothstep(7.0, 1.0, r) * (0.14 + 0.14 * heatworkProgress());
        lit += vec3(0.68, 0.20, 0.035) * backGlow;
    }

    float fog = smoothstep(2.0, 10.5, r);
    vec3 bg = (lightMode == 1) ? vec3(0.13) : vec3(0.075, 0.042, 0.032);
    vec3 outCol = mix(lit, bg, fog);
    if (lightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
    return outCol;
}

// ---------------------------------------------------------------------------
// Specimen Shading: Cones + Grogged Clay Plaque + Cordierite Kiln Shelf
// ---------------------------------------------------------------------------
vec3 shadeSpecimen(vec3 p, vec3 n, vec3 rd, float matId, float sNorm, float coneIdx) {
    vec3 keyDir = getKeyDir(uLightMode, p);
    vec3 fillDir = safeNorm(vec3(2.3, 1.65, 1.2) - p * 0.12);
    vec3 kilnGlowDir = safeNorm(vec3(-0.6, 0.9, -2.6) - p * 0.12);
    vec3 V = -rd;
    float hw = heatworkProgress();

    vec3 keyCol, fillCol, kilnCol;
    if (uLightMode == 1) {
        keyCol = vec3(1.12);
        fillCol = vec3(0.30);
        kilnCol = vec3(0.28);
    } else if (uLightMode == 2) {
        keyCol = vec3(1.95, 1.72, 1.44);
        fillCol = vec3(0.24, 0.26, 0.32);
        kilnCol = vec3(1.05, 0.36, 0.08);
    } else if (uLightMode == 3) {
        fillDir = safeNorm(vec3(1.4, 1.4, 2.6) - p * 0.12);
        keyCol = vec3(2.25, 1.35, 0.58);
        fillCol = vec3(0.32, 0.32, 0.38);
        kilnCol = vec3(1.35, 0.45, 0.10);
    } else {
        keyCol = vec3(1.24, 1.15, 1.04);
        fillCol = vec3(0.28, 0.30, 0.36);
        kilnCol = vec3(0.92, 0.32, 0.08);
    }

    float sh = calcShadow(p + n * 0.005, keyDir);
    float ao = calcAO(p, n);

    vec3 albedo;
    vec3 nMicro = n;
    float rough = 0.78;
    float coatWeight = 0.0;
    float coatRough = 0.08;
    vec3 emissive = vec3(0.0);

    if (matId < 1.5) {
        // Material 1: Pyrometric Witness Cones (Guide=0, Firing=1, Guard=2)
        // Sharp vitrification melt front: matte sintered clay below -> taut, glassy,
        // micro-blistered caramel-amber vitreous melt above the softening bend line!
        float vitrLine = (coneIdx < 0.5) ? 0.22 : ((coneIdx < 1.5) ? (0.44 - 0.14 * hw) : 0.78);
        float vitrBase = smoothstep(vitrLine - 0.10, vitrLine + 0.16, sNorm);
        if (coneIdx > 1.5) vitrBase *= (0.42 + 0.42 * hw);

        // Authentic Orton cone body colors & fine micro-blister vitreous skin
        float fineClay = fbm2(vec2(p.x * 28.0 + p.z * 20.0, p.y * 34.0));
        float pinBlister = smoothstep(0.74, 0.94, vnoise2(vec2(p.x * 68.0 + p.z * 52.0, p.y * 74.0)));
        // Signature embossed Orton cone-number gauge bars stamped near lower third of each cone
        float stampBand = smoothstep(0.020, 0.005, abs(sNorm - 0.24)) * smoothstep(0.35, 0.75, sin(p.x * 88.0 + p.z * 88.0));
        float stampRing = smoothstep(0.012, 0.003, abs(sNorm - 0.30));

        vec3 rawBody = (coneIdx < 0.5) ? vec3(0.50, 0.28, 0.18) :
                       (coneIdx < 1.5) ? vec3(0.64, 0.42, 0.30) :
                                         vec3(0.74, 0.65, 0.53);
        // Deep glossy molten caramel-iron glass skin where vitrified!
        vec3 vitrBody = (coneIdx < 0.5) ? vec3(0.24, 0.105, 0.055) :
                        (coneIdx < 1.5) ? vec3(0.38, 0.19, 0.095) :
                                          vec3(0.54, 0.38, 0.24);

        albedo = mix(rawBody, vitrBody, vitrBase) * (0.88 + 0.22 * fineClay);
        albedo *= 1.0 - 0.22 * sat(stampBand + stampRing * 0.6);

        // Micro-normal: granular sintered bisque below vitrification line vs glassy pin-blisters & tension ripples above!
        float gX = vnoise2(p.xy * 62.0 + vec2(3.1)) - 0.5;
        float gY = vnoise2(p.yz * 62.0 + vec2(7.7)) - 0.5;
        vec3 micro = vec3(gX, gY, gX - gY);
        float stretchRipple = sin(sNorm * 48.0) * 0.032 * vitrBase;
        nMicro = safeNorm(n + micro * mix(0.11, 0.022, vitrBase) + vec3(0.0, pinBlister * 0.065 * vitrBase + stretchRipple, 0.0));

        rough = mix(0.84, 0.10, vitrBase);
        coatWeight = mix(0.03, 0.98, vitrBase);
        coatRough = mix(0.26, 0.036, vitrBase);

        // Blackbody thermal incandescence (vivid molten orange-amber glow along bending necks & tips, muted in Grayscale!)
        if (uLightMode != 1) {
            float hotTip = smoothstep(0.14, 0.88, sNorm);
            float coneTemp = mix(0.26, 0.94, hotTip) * mix(0.60, 1.0, vitrBase);
            float rimHeat = pow(max(1.0 - max(dot(nMicro, V), 0.0), 1e-5), 2.1);
            float emitGain = (uLightMode == 3) ? 0.62 : 0.42;
            emissive = blackbodyGlow(coneTemp * (0.82 + 0.18 * hw)) * emitGain * (0.42 + 0.58 * hotTip + 0.38 * rimHeat);
        } else {
            albedo = vec3(mix(0.56, 0.30, vitrBase)) * (0.88 + 0.16 * fineClay - 0.18 * sat(stampBand + stampRing * 0.6));
            coatWeight = mix(0.04, 0.78, vitrBase);
        }
    } else if (matId < 2.5) {
        // Material 2: Hand-pinched coarse grogged refractory clay cone plaque (richer toasted contrast!)
        float n1 = fbm2(p.xz * 12.0 + p.y * 14.0);
        float grog = vnoise2(p.xz * 58.0 + vec2(p.y * 46.0));
        float darkGrog = smoothstep(0.78, 0.93, vnoise2(p.xz * 50.0 + vec2(11.3, 5.7) + p.y * 34.0));
        float brightGrog = smoothstep(0.76, 0.92, grog);

        albedo = mix(vec3(0.36, 0.28, 0.22), vec3(0.25, 0.19, 0.14), n1);
        albedo = mix(albedo, vec3(0.56, 0.48, 0.38), brightGrog * 0.48);
        albedo = mix(albedo, vec3(0.11, 0.08, 0.06), darkGrog * 0.72);

        // Kiln-blush orange flashing near the hot cone sockets & Guide touchdown zone
        float hotZone = smoothstep(0.65, 0.08, length(p.xz - vec2(0.05, 0.0)));
        albedo = mix(albedo, vec3(0.46, 0.22, 0.11), hotZone * 0.36);

        float gx = vnoise2(p.xz * 48.0 + vec2(p.y * 36.0, 0.0)) - 0.5;
        float gy = vnoise2(p.xy * 48.0 + vec2(0.0, p.z * 36.0)) - 0.5;
        float gz = vnoise2(p.yz * 48.0 + vec2(19.1, p.x * 36.0)) - 0.5;
        nMicro = safeNorm(n + vec3(gx, gy * 0.6, gz) * 0.13);
        rough = 0.89;
        coatWeight = 0.0;

        if (uLightMode != 1) {
            float heatSoak = (0.35 + 0.65 * hotZone) * (0.28 + 0.35 * (1.0 - ao));
            emissive = blackbodyGlow(0.34 + 0.22 * hw) * 0.18 * heatSoak;
        } else {
            albedo = vec3(0.32 + 0.14 * brightGrog - 0.12 * darkGrog);
        }
    } else {
        // Material 3: Kiln-toasted dark cordierite shelf with patchy brushed alumina kiln-wash & glaze drip scars!
        float wash = fbm2(p.xz * 4.8);
        float brush = fbm2(vec2(p.x * 20.0, p.z * 4.2));
        float speck = smoothstep(0.80, 0.94, vnoise2(p.xz * 46.0 + vec2(3.7, 17.2)));
        float slagScar = smoothstep(0.84, 0.94, fbm2(p.xz * 8.5 + vec2(4.2, 9.1)));
        float edgeWear = smoothstep(0.054, 0.068, p.y);

        vec3 cordierite = mix(vec3(0.14, 0.11, 0.095), vec3(0.10, 0.08, 0.068), wash);
        vec3 kilnWash = mix(vec3(0.28, 0.24, 0.20), vec3(0.20, 0.17, 0.14), brush * 0.72);
        kilnWash = mix(kilnWash, vec3(0.09, 0.065, 0.05), speck * 0.78);
        // Glossy scorched dark-iron glaze scar flecks from previous firings
        kilnWash = mix(kilnWash, vec3(0.12, 0.09, 0.07), slagScar * 0.75);
        albedo = mix(cordierite, kilnWash, edgeWear * smoothstep(0.18, 0.56, wash + 0.22));

        float gx = vnoise2(p.xz * 52.0) - 0.5;
        float gz = vnoise2(p.xz * 52.0 + vec2(9.2, 4.1)) - 0.5;
        nMicro = safeNorm(n + vec3(gx, 0.0, gz) * 0.10);
        rough = mix(0.88, 0.35, slagScar * edgeWear);
        coatWeight = slagScar * edgeWear * 0.35;
        coatRough = 0.14;

        if (uLightMode != 1) {
            float backEdgeHeat = smoothstep(0.15, 0.90, -p.z) * smoothstep(1.5, 0.3, abs(p.x));
            emissive = blackbodyGlow(0.38 + 0.22 * hw) * (0.14 * smoothstep(0.65, 1.45, length(p.xz)) + 0.22 * backEdgeHeat);
        } else {
            albedo = vec3(mix(0.18, 0.30, edgeWear) - 0.08 * speck);
            coatWeight = 0.0;
        }
    }

    float NoL = max(dot(nMicro, keyDir), 0.0);
    float NoF = max(dot(nMicro, fillDir), 0.0);
    float NoK = max(dot(nMicro, kilnGlowDir), 0.0);
    float NoV = max(dot(nMicro, V), 0.0);

    vec3 amb = (uLightMode == 1)
        ? vec3(0.11 + 0.08 * max(nMicro.y, 0.0))
        : mix(vec3(0.11, 0.062, 0.042), vec3(0.16, 0.14, 0.13), 0.5 + 0.5 * nMicro.y);

    vec3 diff = albedo * (amb + keyCol * NoL * sh + fillCol * NoF * 0.48 + kilnCol * NoK * 0.55);

    // Base dielectric specular
    float f0 = mix(0.025, 0.048, coatWeight);
    float fres = f0 + (1.0 - f0) * pow(max(1.0 - NoV, 1e-5), 5.0);
    vec3 envBase = kilnEnv(reflect(rd, nMicro), rough, uLightMode);
    float spKey = ggxSpec(nMicro, V, keyDir, rough) * sh;
    float spKiln = ggxSpec(nMicro, V, kilnGlowDir, rough);
    vec3 spec = fres * mix(0.22, 0.65, coatWeight) * (envBase * (0.35 + 0.65 * sh) + keyCol * spKey * 0.70 + kilnCol * spKiln * 0.45);

    // Glassy molten vitrification clearcoat on softened bending cones!
    if (coatWeight > 0.01) {
        float coatFres = 0.050 + 0.950 * pow(max(1.0 - NoV, 1e-5), 5.0);
        vec3 envCoat = kilnEnv(reflect(rd, nMicro), coatRough, uLightMode);
        float spCoatKey = ggxSpec(nMicro, V, keyDir, coatRough) * sh;
        float spCoatFill = ggxSpec(nMicro, V, fillDir, coatRough);
        float spCoatKiln = ggxSpec(nMicro, V, kilnGlowDir, coatRough);
        spec += coatWeight * coatFres * (envCoat * (0.40 + 0.60 * sh) * 0.92 +
                                         keyCol * spCoatKey * 1.15 +
                                         fillCol * spCoatFill * 0.42 +
                                         kilnCol * spCoatKiln * 0.72);
    }

    vec3 col = max(vec3(0.0), ao * diff + mix(ao, 1.0, 0.45 * coatWeight) * spec + emissive);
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
    float sway = 0.06 * sin(TAU * fract(uTime / 3.0));
    vec3 eye, at;
    float focal;

    if (uCamMode == 1) {
        // ~2.5x Macro close-up directly onto the active bending firing cone's
        // vitrifying glassy neck and the deeply drooped guide cone beside it
        eye = vec3(0.26 + sway * 0.4, 0.76, 1.54);
        at  = vec3(0.16, 0.52, -0.04);
        focal = 3.05;
    } else {
        // Hero 3/4 kiln-spyhole framing showing all 3 non-overlapping staggered cones
        // (left upright Guard, center arcing Firing, right drooped Guide) on plaque & kiln shelf
        eye = vec3(0.22 + sway, 1.08, 2.68);
        at  = vec3(0.06, 0.48, 0.0);
        focal = 2.55;
    }

    vec3 fwd = safeNorm(at - eye);
    vec3 right = safeNorm(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(right, fwd);
    float minRes = max(1.0, min(uResolution.y, uResolution.x * 0.75));
    vec2 uv = (2.0 * (gl_FragCoord.xy + offset) - uResolution) / minRes;
    vec3 rd = safeNorm(focal * fwd + uv.x * right + uv.y * up);

    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    vec4 hit = traceScene(eye, rd, groundT);
    vec3 keyDir = getKeyDir(uLightMode, vec3(0.0, 0.45, 0.0));

    if (hit.x < 0.0) {
        if (groundT >= FAR) {
            vec3 sky = kilnEnv(rd, 0.55, uLightMode) * 0.52;
            vec3 bg = (uLightMode == 1) ? vec3(0.13) : vec3(0.075, 0.042, 0.032);
            vec3 outCol = mix(bg, sky, smoothstep(-0.04, 0.36, rd.y));
            if (uLightMode == 1) outCol = vec3(dot(outCol, vec3(0.299, 0.587, 0.114)));
            return outCol;
        }
        return shadeKilnFloor(eye + rd * groundT, keyDir, rd, uLightMode);
    }

    vec3 p = eye + rd * hit.x;
    vec3 n = calcNormal(p);
    return shadeSpecimen(p, n, rd, hit.y, hit.z, hit.w);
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
