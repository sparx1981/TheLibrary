#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI     = 3.14159265359;
const float TAU    = 6.28318530718;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities (Hoskins hash-without-sine)
// -----------------------------------------------------------------------------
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

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(12.3, 6.7);
        a *= 0.5;
    }
    return v;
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

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
        0.00,  0.80,  0.60,
       -0.80,  0.36, -0.48,
       -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.02 + vec3(7.4, 15.1, 4.3);
        a *= 0.5;
    }
    return v;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Operations (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// -----------------------------------------------------------------------------
// True 3D Volumetric Forged Damascus Lamination Field (1095 + 15N20 Steel)
// Alternating forge-welded billet distorted by raindrop punch dies, ladder waves,
// and organic hot-hammer forging flow before bevel & fuller grinding.
// -----------------------------------------------------------------------------
vec3 toLocal(vec3 p) {
    vec3 q = p;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

vec3 dirToLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(-0.18) * q.xz;
    return q;
}

vec3 dirFromLocal(vec3 d) {
    vec3 q = d;
    q.xz = rot2(0.18) * q.xz;
    return q;
}

// Evaluate 3D forged lamination scalar coordinate L(p)
float evalDamascusField(vec3 p) {
    // 1. Transverse ladder-press die waves along billet length x
    float ladder = 0.036 * sin(p.x * 16.5 + 0.6 * sin(p.z * 7.0))
                 + 0.014 * cos(p.x * 33.0 - p.z * 5.0);

    // 2. Forged "raindrop" punch-die dimples (2D staggered Voronoi dome pulls in xz)
    vec2 rp = p.xz * 4.6 + vec2(1.2, 0.5);
    vec2 ri = floor(rp);
    vec2 rf = rp - ri;
    float rainPull = 0.0;
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = ri + g;
            vec2 rnd = hash22(cell + vec2(5.3, 11.7));
            vec2 diff = g + 0.18 + 0.64 * rnd - rf;
            float r2 = dot(diff, diff);
            float rad = mix(0.45, 0.72, hash12(cell + vec2(19.1, 3.4)));
            float pull = exp(-r2 / max(rad * rad * 0.42, 0.05));
            // Alternating press-from-top and press-from-bottom pools for rich 3D topographic whorls
            float signDir = (hash12(cell + vec2(8.2, 21.5)) > 0.42) ? 1.0 : -0.75;
            rainPull += pull * 0.058 * signDir;
        }
    }

    // 3. Organic hand-forging plastic flow distortion (3D domain-warped fBm)
    vec3 q = p * vec3(2.4, 3.8, 3.2);
    float flow1 = fbm3(q + vec3(2.1, 0.4, 5.3)) - 0.5;
    float flow2 = fbm3(q * 2.1 + vec3(flow1 * 2.2, 1.7, -flow1 * 1.8)) - 0.5;
    float forgeWarp = 0.088 * flow1 + 0.034 * flow2;

    // Combine base horizontal billet stack coordinate p.y with 3D forging deformations
    // Slight twist along billet length for extra calligraphic sweep
    float twist = 0.022 * sin(p.x * 3.1 + p.z * 4.2);
    return p.y + ladder + rainPull + forgeWarp + twist;
}

// Convert continuous lamination field L into crisp 15N20 (1.0) vs 1095 (0.0) phase mask
// Returns vec2(nickelMask, boundarySharpness)
vec2 evalDamascusPhase(vec3 p) {
    float L = evalDamascusField(p);
    // ~84 stacked layers across billet thickness for crisp authentic bladesmith pattern density
    float freq = mix(82.0, 104.0, clamp(uOpen, 0.0, 1.0));
    float s = sin(L * freq * PI);
    // Subtle secondary carbon-diffusion harmonic within alternating billets
    float subBand = 0.22 * sin(L * freq * PI * 2.0 + 0.5);
    float val = s + subBand;
    float nickelMask = smoothstep(-0.10, 0.13, val);
    float stepEdge = exp(-22.0 * val * val);
    return vec2(nickelMask, stepEdge);
}

// Organic overlapping spherical ball-peen forging hammer impressions on raw brut-de-forge heel
// (eliminates polygonal Voronoi borders; produces realistic overlapping forged anvil dimples)
float evalHammerDimples(vec3 p) {
    vec2 hp = p.xz * 7.2 + vec2(3.1, 1.7);
    vec2 hi = floor(hp);
    vec2 hf = hp - hi;
    float depth = 0.0;
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = hi + g;
            vec2 rnd = hash22(cell + vec2(2.9, 14.3));
            vec2 diff = g + 0.15 + 0.70 * rnd - hf;
            float rad = mix(0.68, 0.96, hash12(cell + vec2(9.1, 4.7)));
            float nr = length(diff) / rad;
            if (nr < 1.0) {
                float bowl = (1.0 - nr * nr);
                // Smooth-max overlapping spherical hammer dents
                float k = 0.18;
                float h = clamp(0.5 + 0.5 * (bowl - depth) / k, 0.0, 1.0);
                depth = mix(depth, bowl, h) + k * h * (1.0 - h);
            }
        }
    }
    return 0.0068 * (0.45 - depth);
}

// Swept curved plunge-line x coordinate separating brut-de-forge heel from ground bevel/flat
float getPlungeX(float z) {
    return -0.36 + 0.11 * smoothstep(-0.34, 0.34, z) - 0.045 * (z * z) / 0.12;
}

// Material IDs: 1 = ground & acid-etched Damascus face, 2 = raw brut-de-forge hammered heel
vec2 mapHeroMat(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Main Forged Damascus Steel Billet Block (length ~1.84, height ~0.27, width ~0.68)
    // Subtle forged taper toward the front tip (+X)
    float tipTaperZ = 0.33 - 0.045 * smoothstep(0.25, 0.92, p.x);
    float tipTaperY = 0.135 - 0.015 * smoothstep(0.35, 0.92, p.x);
    vec3 pBar = p - vec3(0.0, tipTaperY, 0.0);
    float dBar = sdRoundBox(pBar, vec3(0.90, tipTaperY - 0.010, tipTaperZ - 0.010), 0.010);

    // Subtle forged organic beveling on the raw tang butt (-X end)
    float dButtClip = (-p.x - 0.87 + 0.18 * abs(p.z)) * 0.70710678;
    dBar = smax(dBar, dButtClip, 0.025);

    // Subtle angled clip-point billet nose at +X end (exposes crisp cross-grain layers!)
    float dNoseClip = (p.x - 0.85 + 0.28 * (p.z + 0.14)) * 0.70710678;
    dBar = smax(dBar, dNoseClip, 0.018);

    // 2. Wide Oblique Primary Bevel Grind on the front half (x > plungeX, z > -0.04)
    // Slicing diagonally across the 3D forged layers dramatically reveals the raindrop/ladder contours!
    float plungeX = getPlungeX(p.z);
    float groundMask = smoothstep(plungeX - 0.055, plungeX + 0.045, p.x);

    // Bevel plane slopes downward from (z = -0.02, y = 0.262) to (z = +0.34, y = 0.068)
    float bevelY = 0.258 - 0.56 * max(p.z + 0.02, 0.0);
    float dBevelPlane = (p.y - bevelY) * 0.872;
    // Keep metal wherever p is in the raw forged heel (x < plungeX) OR below the bevel plane (dBevelPlane < 0)
    float dBevelRegion = smin(p.x - plungeX, dBevelPlane, 0.036);
    float dBillet = smax(dBar, dBevelRegion, 0.010);

    // 3. Precision Concave Longitudinal Fuller Groove milled along upper spine flat (z = -0.17)
    // Cuts a curved channel down through ~10 forged layers for concentric nested Damascus ellipses!
    float fullerStart = -0.22;
    float fullerEnd   =  0.72;
    float fx = clamp(p.x, fullerStart, fullerEnd);
    float dFullerCyl = length(vec3(p.x - fx, (p.y - 0.305) * 1.35, p.z + 0.165)) - 0.088;
    dBillet = smax(dBillet, -dFullerCyl, 0.008);

    // 4. Physical Surface Micro-Topography:
    //    - On raw forged heel (groundMask < 1): hammered anvil dimples
    //    - On ground & acid-etched zone (groundMask > 0): genuine ferric-chloride etch step height!
    float surfDisp = 0.0;
    if (abs(dBillet) < 0.045 && p.y > 0.006) {
        if (groundMask < 0.99) {
            float hDimple = evalHammerDimples(p);
            surfDisp += hDimple * (1.0 - groundMask) * smoothstep(0.02, 0.09, p.y);
        }
        if (groundMask > 0.01) {
            vec2 dam = evalDamascusPhase(p);
            // Taper SDF etch relief gently near the cut nose & outer perimeter so edges stay crisp without sawtooth
            float edgeFeather = smoothstep(0.88, 0.76, p.x) * smoothstep(0.005, 0.032, p.y);
            float etchDepth = mix(-0.0014, 0.0014, dam.x) * mix(0.42, 1.0, edgeFeather);
            surfDisp -= etchDepth * groundMask * smoothstep(0.005, 0.025, p.y);
        }
    }

    float dHero = dBillet + surfDisp;
    dHero = max(dHero, -p.y); // exact crisp contact with studio bench at y = 0.0

    float matId = (groundMask > 0.5) ? 1.0 : 2.0;
    return vec2(dHero, matId);
}

float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-sign tetrahedral normal (Prompt Rule H.2)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.00055;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Hero-only soft shadow (Prompt Rule H.4)
float softShadowHero(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.002 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.010 + 0.042 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.15 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
// Studio Environment & GGX Microfacet PBR
// High-contrast overhead linear softbox makes 15N20 nickel ridges gleam vividly!
// -----------------------------------------------------------------------------
vec3 sampleStudioEnv(vec3 dir, float rough, int lightMode) {
    vec3 d = normalize(dir);
    float y = d.y;

    vec3 botCol = vec3(0.036, 0.040, 0.046);
    vec3 midCol = vec3(0.110, 0.120, 0.138);
    vec3 topCol = vec3(0.26, 0.28, 0.33);

    vec3 env = mix(botCol, midCol, smoothstep(-0.22, 0.16, y));
    env = mix(env, topCol, smoothstep(0.12, 0.85, y));

    float sharp = mix(54.0, 3.4, rough);
    float phase = getPhase();
    float lSweep = sin(TAU * phase) * 0.24;

    vec3 s1 = normalize(vec3(-0.34 + lSweep, 0.78, 0.52));
    vec3 s2 = normalize(vec3( 0.80, 0.44, 0.40 - lSweep * 0.5));
    vec3 s3 = normalize(vec3(-0.14, 0.56, -0.82));

    float b1 = pow(max(dot(d, s1), 0.0), sharp);
    float b2 = pow(max(dot(d, s2), 0.0), sharp * 0.72);
    float b3 = pow(max(dot(d, s3), 0.0), sharp * 0.85);

    // Wide overhead studio softbox strip (signature look of bladesmith Damascus photography)
    float strip = smoothstep(0.86, 0.985, 1.0 - abs(d.y - 0.66)) * smoothstep(0.10, 0.48, 1.0 - abs(d.z - 0.22));

    if (lightMode == 2) {
        vec3 sg = normalize(vec3(0.92, 0.20, 0.34));
        env += vec3(2.45, 2.26, 2.02) * pow(max(dot(d, sg), 0.0), sharp * 0.9);
        env += vec3(0.45, 0.52, 0.62) * b1 * 0.45;
    } else if (lightMode == 3) {
        env += vec3(2.85, 2.95, 3.10) * b3;
        env += vec3(0.55, 0.58, 0.64) * b2 * 0.5;
    } else {
        env += vec3(2.15, 2.06, 1.96) * b1;
        env += vec3(0.86, 0.96, 1.12) * b2;
        env += vec3(1.18, 1.22, 1.32) * b3;
        env += vec3(0.74, 0.78, 0.84) * strip * (1.0 - rough * 0.72);
    }

    if (lightMode == 1) {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

float D_GGX(float NdotH, float alpha) {
    float a2 = alpha * alpha;
    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / max(PI * d * d, 1e-5);
}

float G_SmithGGX(float NdotV, float NdotL, float roughness) {
    float r = roughness + 1.0;
    float k = (r * r) * 0.125;
    float gv = NdotV / max(NdotV * (1.0 - k) + k, 1e-5);
    float gl = NdotL / max(NdotL * (1.0 - k) + k, 1e-5);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    float f = pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
    return F0 + (1.0 - F0) * f;
}

vec3 evalDirectLight(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 diffCol, vec3 F0, float roughness, float metallic) {
    float NdotL = max(dot(N, L), 0.0);
    if (NdotL <= 0.0) return vec3(0.0);
    float NdotV = max(dot(N, V), 0.001);
    vec3 H = normalize(V + L);
    float NdotH = max(dot(N, H), 0.0);
    float HdotV = max(dot(H, V), 0.0);

    float alpha = max(roughness * roughness, 0.012);
    float D = D_GGX(NdotH, alpha);
    float G = G_SmithGGX(NdotV, NdotL, roughness);
    vec3 F = F_Schlick(HdotV, F0);

    vec3 spec = (D * G * F) / max(4.0 * NdotV * NdotL, 1e-4);
    vec3 kD = (1.0 - F) * (1.0 - metallic);
    return (kD * diffCol * INV_PI + spec) * lightCol * NdotL;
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
// Main Render
// -----------------------------------------------------------------------------
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);
    float phase = getPhase();
    float drift = sin(TAU * phase) * 0.065;

    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // ~2.5x macro close-up on the acid-etched raindrop/ladder bevel, plunge transition & fuller
        ro = vec3(0.28 + drift * 0.45, 0.72, 0.86 - drift * 0.25);
        ta = vec3(0.10, 0.18, 0.04);
        fov = 2.68;
    } else {
        // Centered 3/4 establishing view showing raw forged heel, plunge line, bevel & fuller
        ro = vec3(1.16 + drift, 1.38, 2.28 - drift * 0.35);
        ta = vec3(0.0, 0.13, 0.0);
        fov = 1.92;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    // Raymarching with binary bisection on overshoot for crisp etched Damascus ridges
    float t = 0.0;
    float tPrev = 0.0;
    bool hit = false;
    const float hitEps = 0.00045;
    for (int i = 0; i < 160; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < 0.0) {
            float lo = tPrev, hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if (mapScene(ro + rd * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            hit = true;
            break;
        }
        if (d < hitEps) {
            hit = true;
            break;
        }
        tPrev = t;
        t += clamp(d * 0.62, 0.0002, 0.22);
        if (t > 18.0) break;
    }

    vec3 bgCol = sampleStudioEnv(rd, 0.76, uLightMode) * 0.48;
    float vig = 1.0 - 0.24 * dot(uv, uv);
    vec3 col = bgCol * clamp(vig, 0.58, 1.0);

    if (hit) {
        vec3 p = ro + rd * t;
        vec2 hm = mapHeroMat(p);
        float dHero = hm.x;
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;

        float lSweep = sin(TAU * phase) * 0.22;
        vec3 keyDir, fillDir, rimDir;
        vec3 keyCol, fillCol, rimCol;
        if (uLightMode == 1) {
            keyDir  = normalize(vec3(-0.34 + lSweep, 0.78, 0.52));
            fillDir = normalize(vec3( 0.80, 0.44, 0.40));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.50);
            fillCol = vec3(1.05);
            rimCol  = vec3(1.15);
        } else if (uLightMode == 2) {
            keyDir  = normalize(vec3( 0.90, 0.20, 0.36));
            fillDir = normalize(vec3(-0.55, 0.72, 0.42));
            rimDir  = normalize(vec3(-0.18, 0.48, -0.85));
            keyCol  = vec3(3.15, 2.94, 2.66);
            fillCol = vec3(0.68, 0.76, 0.86);
            rimCol  = vec3(1.12, 1.16, 1.24);
        } else if (uLightMode == 3) {
            keyDir  = normalize(vec3(-0.16, 0.48, -0.86));
            fillDir = normalize(vec3( 0.74, 0.54, 0.40));
            rimDir  = normalize(vec3(-0.78, 0.42, 0.46));
            keyCol  = vec3(3.18, 3.24, 3.36);
            fillCol = vec3(0.84, 0.82, 0.80);
            rimCol  = vec3(0.96, 1.02, 1.12);
        } else {
            keyDir  = normalize(vec3(-0.34 + lSweep, 0.78, 0.52));
            fillDir = normalize(vec3( 0.80, 0.44, 0.40));
            rimDir  = normalize(vec3(-0.16, 0.56, -0.81));
            keyCol  = vec3(2.58, 2.50, 2.40);
            fillCol = vec3(0.92, 1.00, 1.14);
            rimCol  = vec3(1.22, 1.28, 1.38);
        }

        vec3 shOrig = p + N * 0.014;
        float shKey = softShadowHero(shOrig, keyDir, 5.0, 9.0);
        float shFill = softShadowHero(shOrig, fillDir, 5.0, 6.5);
        float ao = calcAO(p, N);

        if (isBench) {
            float g1 = fbm2(p.xz * 4.0 + vec2(4.2, 2.7));
            float g2 = noise2(p.xz * 36.0);
            vec3 benchCol = vec3(0.052, 0.055, 0.061) * mix(0.82, 1.18, g1) * mix(0.92, 1.08, g2);
            float rough = clamp(0.43 + (g1 - 0.5) * 0.12, 0.30, 0.56);
            vec3 F0 = vec3(0.04);

            vec3 lit = evalDirectLight(N, V, keyDir, keyCol * shKey, benchCol, F0, rough, 0.0)
                     + evalDirectLight(N, V, fillDir, fillCol * shFill, benchCol, F0, rough, 0.0)
                     + evalDirectLight(N, V, rimDir, rimCol * (0.35 + 0.65 * shKey), benchCol, F0, rough, 0.0);

            vec3 R = reflect(-V, N);
            vec3 envSpec = sampleStudioEnv(R, rough, uLightMode);
            vec3 envDiff = sampleStudioEnv(N, 0.92, uLightMode);
            vec3 F = F_Schlick(max(dot(N, V), 0.0), F0);
            float prox = smoothstep(0.0, 0.55, dHero);
            lit += benchCol * envDiff * ao * 0.70 + envSpec * F * ao * mix(0.20, 0.54, prox);

            float fog = 1.0 - exp(-0.020 * t * t);
            col = mix(lit, bgCol, clamp(fog, 0.0, 1.0));
        } else {
            vec3 pLoc = toLocal(p);
            float plungeX = getPlungeX(pLoc.z);
            float groundMask = smoothstep(plungeX - 0.032, plungeX + 0.028, pLoc.x);

            // Evaluate 3D Damascus lamination phase & analytical 3D etch-step gradient
            vec2 dam = evalDamascusPhase(pLoc);
            float nickel = dam.x;
            float edgeStep = dam.y;

            const float eps = 0.0012;
            float dC = nickel;
            float dX = evalDamascusPhase(pLoc + vec3(eps, 0.0, 0.0)).x;
            float dY = evalDamascusPhase(pLoc + vec3(0.0, eps, 0.0)).x;
            float dZ = evalDamascusPhase(pLoc + vec3(0.0, 0.0, eps)).x;
            vec3 damGrad = vec3(dX - dC, dY - dC, dZ - dC) / eps;

            // Fine longitudinal hand-sanded satin finish on raised 15N20 ridges + ferric-chloride micro-pitting in 1095 valleys
            float satin = (noise2(vec2(pLoc.x * 20.0, pLoc.z * 340.0 + pLoc.y * 190.0)) - 0.5) * 0.065;
            float etchMicro = (noise3(pLoc * 240.0) - 0.5) * 0.24 * (1.0 - nickel);
            float etchMicroZ = (noise3(pLoc * 240.0 + vec3(4.3, 1.7, 8.9)) - 0.5) * 0.24 * (1.0 - nickel);

            // Deep coffee / ferric-chloride acid-etched Damascus contrast:
            // Raised gleaming satin-silver 15N20 nickel steel vs velvety obsidian-charcoal 1095 carbon valleys
            vec3 f0_15N20 = vec3(0.90, 0.92, 0.95);
            vec3 f0_1095  = vec3(0.046, 0.050, 0.062);
            float etchVar = fbm3(pLoc * 20.0);
            f0_1095 *= mix(0.75, 1.25, etchVar);

            vec3 damF0 = mix(f0_1095, f0_15N20, nickel);
            damF0 *= (1.0 - 0.08 * edgeStep);

            float damRough = mix(0.68 + 0.08 * etchVar, 0.14 + 0.04 * satin, nickel);
            vec3 damDiff = mix(vec3(0.014, 0.016, 0.021), vec3(0.11, 0.115, 0.125), nickel);
            float damMetal = mix(0.28, 0.98, nickel);

            // Crisp micro-step normal focused right at the etched transition shoulder
            vec3 gradWorld = dirFromLocal(damGrad);
            vec3 tangGrad = gradWorld - N * dot(gradWorld, N);
            vec3 damN = normalize(N - tangGrad * (0.0018 * (0.35 + 0.65 * edgeStep)) + dirFromLocal(vec3(etchMicroZ, etchMicro, satin)));

            // Raw forged "brut de forge" heel material: deep blue-black heat-treated magnetite forge scale
            // with warm dark-bronze scale flecks and grazed metallic high ridges between hammer blows
            float scaleNoise = fbm3(pLoc * 26.0 + vec3(4.1, 1.2, 7.8));
            float scaleFine  = noise3(pLoc * 95.0);
            float hDimple = evalHammerDimples(pLoc);
            float ridgeGraze = smoothstep(0.0005, 0.0032, hDimple);
            vec3 magnetiteF0 = mix(vec3(0.075, 0.082, 0.102), vec3(0.13, 0.10, 0.085), smoothstep(0.55, 0.82, scaleNoise));
            vec3 scaleF0 = mix(magnetiteF0, vec3(0.36, 0.38, 0.42), ridgeGraze * 0.65) * mix(0.84, 1.16, scaleFine);
            float scaleRough = clamp(0.66 - 0.24 * ridgeGraze + 0.10 * (scaleNoise - 0.5), 0.30, 0.78);
            vec3 scaleDiff = vec3(0.026, 0.028, 0.034) * mix(0.80, 1.20, scaleNoise);
            float scaleMetal = mix(0.32, 0.82, ridgeGraze);
            vec3 scaleBump = vec3(
                noise3(pLoc * 82.0 + vec3(0.3, 0.0, 0.0)) - 0.5,
                noise3(pLoc * 82.0 + vec3(0.0, 0.3, 0.0)) - 0.5,
                noise3(pLoc * 82.0 + vec3(0.0, 0.0, 0.3)) - 0.5
            );
            vec3 scaleN = normalize(N + scaleBump * 0.20);

            // Blend smoothly across the ground plunge line
            vec3 F0       = mix(scaleF0, damF0, groundMask);
            float rough   = mix(scaleRough, damRough, groundMask);
            vec3 diffCol  = mix(scaleDiff, damDiff, groundMask);
            float metallic = mix(scaleMetal, damMetal, groundMask);
            vec3 mN       = normalize(mix(scaleN, damN, groundMask));

            vec3 lit = evalDirectLight(mN, V, keyDir, keyCol * shKey, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, fillDir, fillCol * shFill, diffCol, F0, rough, metallic)
                     + evalDirectLight(mN, V, rimDir, rimCol, diffCol, F0, rough, metallic);

            vec3 R = reflect(-V, mN);
            float NdotV = max(dot(mN, V), 0.0);
            vec3 F_env = F_Schlick(NdotV, F0);

            vec3 envSharp = sampleStudioEnv(R, rough, uLightMode);
            vec3 envBroad = sampleStudioEnv(R, min(0.88, rough * 1.95 + 0.14), uLightMode);
            vec3 envSpec = mix(envSharp, envBroad, 0.30);

            float bBounce = smoothstep(0.15, -0.45, R.y);
            vec3 benchRef = vec3(0.046, 0.048, 0.054);
            if (uLightMode == 1) benchRef = vec3(0.048);
            envSpec = mix(envSpec, benchRef, bBounce * 0.50);

            float specAO = clamp(pow(ao, 0.84), 0.14, 1.0);
            lit += envSpec * F_env * specAO * 1.18;

            vec3 envDiff = sampleStudioEnv(mN, 0.94, uLightMode);
            lit += diffCol * envDiff * ao * 0.54;
            col = lit;
        }
    }

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }

    col *= 0.94;
    col = acesToneMap(col) * 0.89;
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));

    fragColor = vec4(col, 1.0);
}
