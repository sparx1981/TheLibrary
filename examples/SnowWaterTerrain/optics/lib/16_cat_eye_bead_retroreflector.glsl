#version 300 es
// Cat eye bead retroreflector: hexagonal array of high-index (n ~ 1.93) glass
// microspheres partially embedded in a silvered mirror-binder plaque on a
// tilted optical goniometer, analytically double-refracted and back-reflected.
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

// Tilted goniometer plaque geometry
const float PLAQUE_TILT = 0.56;       // ~32 deg tilt back from vertical (steep oblique angle!)
const vec3 PLAQUE_CENTER = vec3(0.0, 0.65, 0.0);
const vec2 SWATCH_HALF = vec2(0.88, 0.56);
const float BEAD_PITCH = 0.094;       // Hex lattice pitch in local plaque units (~16 beads across)
const float BEAD_R = 0.0445;          // Microsphere radius (~94% packing factor)
const float BEAD_CENTER_H = 0.008;    // Bead center slightly proud of silver mirror binder plane (y=0)
const float MIRROR_STRIP_X = -0.58;   // Left x < -0.58 is a plain flat aluminum mirror control strip!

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

float sdCylinderX(vec3 p, float r, float halfLen, float bev) {
    vec2 d = vec2(length(p.yz) - r + bev, abs(p.x) - halfLen + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Transform world point/vector into tilted plaque local coordinates:
//   local.x = horizontal across plaque
//   local.y = outward normal from plaque face (0 = binder surface, + = proud glass domes)
//   local.z = down-slope along plaque
// Plaque normal in world space points upward and toward +Z camera:
//   N_plaque = (0, sin(TILT), cos(TILT)) -> wait: if we rotate around X by (PI/2 - TILT):
//   Let's make local +Y = (0, sin(0.62), cos(0.62)) = (0, 0.581, 0.814) (tilted 35.5 deg up from horizontal!)
//   and local +Z = (0, -cos(0.62), sin(0.62)) (down along slope)
const float PL_ANG = 0.72; // ~41 deg elevation of plaque normal -> angled cleanly toward camera!
const float C_PL = 0.7518057; // cos(0.72)
const float S_PL = 0.6593847; // sin(0.72)

vec3 worldToPlaque(vec3 p) {
    vec3 q = p - PLAQUE_CENTER;
    // Rotate in YZ so world (0, S_PL, C_PL) maps to local +Y
    return vec3(q.x, q.y * S_PL + q.z * C_PL, -q.y * C_PL + q.z * S_PL);
}

vec3 dirWorldToPlaque(vec3 d) {
    return vec3(d.x, d.y * S_PL + d.z * C_PL, -d.y * C_PL + d.z * S_PL);
}

vec3 dirPlaqueToWorld(vec3 d) {
    return vec3(d.x, d.y * S_PL - d.z * C_PL, d.y * C_PL + d.z * S_PL);
}

// Seamless 3.0s scanning coaxial probe spotlight center in local plaque (x, z)
vec2 getBeamSpotLocal() {
    float phase = fract(uTime / 3.0);
    // At t=1.2 (phase=0.4): sin(0.8*PI)=+0.588 -> x ~ +0.16 (straddles bare silver beads & amber stripe!)
    // At t=2.2 (phase=0.733): sin(1.467*PI)=-0.994 -> x ~ -0.56 (right across plain dark mirror strip & left beads!)
    float bx = -0.11 + 0.45 * sin(TAU * phase);
    float bz = 0.05 * cos(TAU * phase);
    return vec2(bx, bz);
}

// -----------------------------------------------------------------------------
// Goniometer Fixture & Plaque Bounding SDF
// -----------------------------------------------------------------------------
// Material IDs:
// 0 = Matte slate optical bench
// 1 = Retroreflective bead-array optical swatch face (exact analytical ray-sphere tracer!)
// 2 = Black-anodized machined aluminum goniometer base, yoke, and plaque frame
// 3 = Brushed precision brass (goniometer micrometer knob, degree ring, fasteners)
// 4 = Brushed stainless steel (pivot axle, support pins)
vec2 mapHero(vec3 p) {
    vec2 res = vec2(FAR, -1.0);
    vec3 lp = worldToPlaque(p);

    // 1. Active optical swatch bounding slab (local y in [-0.01, BEAD_CENTER_H + BEAD_R + 0.008])
    //    Rays hitting matId 1 enter exact analytical 3D hexagonal microsphere raytracing!
    float slabTop = BEAD_CENTER_H + BEAD_R + 0.006;
    float dSwatch = sdBox(lp - vec3(0.0, 0.5 * slabTop - 0.005, 0.0), vec3(SWATCH_HALF.x, 0.5 * slabTop + 0.005, SWATCH_HALF.y), 0.003);
    res = opU(res, vec2(dSwatch, 1.0));

    // 2. Machined anodized aluminum test plaque frame holding the retroreflector swatch
    {
        float dFrame = sdBox(lp - vec3(0.0, -0.024, 0.0), vec3(SWATCH_HALF.x + 0.095, 0.056, SWATCH_HALF.y + 0.095), 0.014);
        // Cut clean recessed window for the active swatch
        float dCut = sdBox(lp - vec3(0.0, 0.036, 0.0), vec3(SWATCH_HALF.x + 0.002, 0.045, SWATCH_HALF.y + 0.002), 0.004);
        dFrame = max(dFrame, -dCut);
        res = opU(res, vec2(dFrame, 2.0));

        // Four brushed brass corner clamping screws on plaque bezel
        vec3 fp = vec3(abs(lp.x) - (SWATCH_HALF.x + 0.050), lp.y - 0.034, abs(lp.z) - (SWATCH_HALF.y + 0.050));
        float dFast = sdCylinderY(fp, 0.020, 0.007, 0.002);
        res = opU(res, vec2(dFast, 3.0));
    }

    // 3. Precision Optical Goniometer Rotary Base & Twin Tilt Yoke Arms
    {
        // Circular anodized rotary stage base on bench (y in [0, 0.10])
        float dBase = sdCylinderY(p - vec3(0.0, 0.048, -0.10), 0.72, 0.048, 0.011);
        float dBaseStep = sdCylinderY(p - vec3(0.0, 0.104, -0.10), 0.52, 0.018, 0.005);
        res = opU(res, vec2(min(dBase, dBaseStep), 2.0));

        // Brushed brass graduated rotary vernier ring around goniometer base
        float dGradRing = sdCylinderY(p - vec3(0.0, 0.088, -0.10), 0.67, 0.014, 0.004);
        dGradRing = max(dGradRing, -(length(p.xz - vec2(0.0, -0.10)) - 0.525));
        res = opU(res, vec2(dGradRing, 3.0));

        // Twin rear anodized yoke cradles supporting the tilted plaque pivot axle
        vec3 yp = vec3(abs(p.x) - 0.60, p.y - 0.37, p.z + 0.16);
        float dYoke = sdBox(yp, vec3(0.068, 0.29, 0.105), 0.014);
        // Horizontal base bridge connecting yoke arms
        float dBridge = sdBox(p - vec3(0.0, 0.145, -0.16), vec3(0.66, 0.042, 0.12), 0.012);
        res = opU(res, vec2(min(dYoke, dBridge), 2.0));

        // Stainless steel goniometer tilt axle passing behind plaque & emerging cleanly on right side
        float dAxle = sdCylinderX(p - vec3(0.12, 0.60, -0.10), 0.040, 0.90, 0.005);
        res = opU(res, vec2(dAxle, 4.0));

        // Knurled brass tilt-angle micrometer lock knob clearly visible on right side of goniometer
        vec3 kp = p - vec3(1.06, 0.60, -0.10);
        float kAng = atan(kp.z, kp.y);
        float knurl = 0.0045 * sin(kAng * 32.0) * smoothstep(0.068, 0.050, abs(kp.x));
        float dKnob = sdCylinderX(kp, 0.104 + knurl, 0.072, 0.009);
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
    const float e = 0.00075;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

// -----------------------------------------------------------------------------
// Studio Lighting & Environment
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        keyDir = normalize(vec3(-0.82, 0.30, 0.48));
        keyCol = vec3(2.8, 2.55, 2.25);
        rimDir = normalize(vec3(0.75, 0.38, -0.54));
        rimCol = vec3(0.75, 0.96, 1.25);
        envGain = 0.64;
    } else if (mode == 3) {
        keyDir = normalize(vec3(0.12, 0.48, -0.87));
        keyCol = vec3(3.1, 3.0, 2.88);
        rimDir = normalize(vec3(-0.55, 0.45, 0.70));
        rimCol = vec3(0.55, 0.72, 0.90);
        envGain = 0.88;
    } else if (mode == 1) {
        keyDir = normalize(vec3(-0.42, 0.76, 0.49));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(0.68, 0.46, -0.56));
        rimCol = vec3(1.1);
        envGain = 0.92;
    } else {
        keyDir = normalize(vec3(-0.42, 0.78, 0.46));
        keyCol = vec3(2.30, 2.25, 2.18);
        rimDir = normalize(vec3(0.70, 0.44, -0.56));
        rimCol = vec3(0.95, 1.15, 1.40);
        envGain = 0.86;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    // Moody optical-lab dark room with narrow crisp studio rim strips so the tilted plain mirror
    // stays genuinely DARK (reflecting beam off-axis) while cat's-eye beads blaze!
    vec3 base = mix(vec3(0.025, 0.032, 0.042), vec3(0.075, 0.092, 0.115), smoothstep(-0.15, 0.75, d.y));
    float blur = 0.05 + rough * 0.55;
    vec2 uv = d.xz / max(0.20, d.y);
    float above = smoothstep(0.08, 0.30, d.y);

    // Narrow overhead studio strip light (offset off-axis so it doesn't whitewash the tilted mirror!)
    float strip1 = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 1.15) - 0.30, abs(uv.y + 0.65) - 0.85));
    float strip2 = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.45) - 0.20, abs(uv.y - 0.35) - 1.10));

    // At the environment pole the surface normal has no azimuth.
    float az = dot(d.xz, d.xz) > 1e-12 ? atan(d.z, d.x) : 0.0;
    float win1 = exp(-sq((az - 2.35) / (0.14 + rough * 0.42))) * smoothstep(-0.05, 0.18, d.y) * smoothstep(0.65, 0.25, d.y);
    float win2 = exp(-sq((az + 0.75) / (0.16 + rough * 0.48))) * smoothstep(-0.05, 0.18, d.y) * smoothstep(0.62, 0.22, d.y);

    vec3 env = base;
    env += above * (vec3(1.15, 1.12, 1.08) * strip1 + vec3(0.85, 1.05, 1.32) * strip2);
    env += vec3(1.10, 1.08, 1.04) * win1 + vec3(0.75, 0.92, 1.15) * win2;

    if (mode == 2) {
        env *= 0.65;
        env += vec3(1.75, 1.55, 1.32) * exp(-sq((az - 2.55) / (0.11 + rough * 0.32))) * smoothstep(-0.05, 0.22, d.y) * smoothstep(0.55, 0.18, d.y);
    } else if (mode == 3) {
        env += vec3(1.95, 1.90, 1.84) * exp(-sq((az + 1.55) / (0.26 + rough * 0.42))) * smoothstep(-0.05, 0.35, d.y);
    } else if (mode == 1) {
        env = vec3(dot(env, vec3(0.2126, 0.7152, 0.0722)));
    }
    return env;
}

// -----------------------------------------------------------------------------
// Exact Analytical High-Index (n ~ 1.93) Cat's-Eye Glass Microsphere Raytracer!
// -----------------------------------------------------------------------------
// Traces a ray entering a single high-index glass sphere of radius r centered at c:
//   1. Refract into sphere (1 / ior)
//   2. Intersect rear hemisphere -> reflect off vapor-deposited aluminum mirror cap
//   3. Refract back out into air (ior) -> return exit ray direction & mirror hit mask
vec4 traceSingleBeadChannel(vec3 pHit, vec3 nFront, vec3 dIn, vec3 c, float r, float ior) {
    vec3 v1 = refract(dIn, nFront, 1.0 / ior);
    vec3 rel1 = pHit - c;
    // Exact chord distance inside sphere: t = -2 * dot(rel1, v1)
    float t1 = max(-2.0 * dot(rel1, v1), 0.0);
    vec3 pBack = pHit + v1 * t1;
    vec3 nBackOut = normalize(pBack - c);

    // Vapor-deposited aluminum mirror socket coats the embedded rear hemisphere (local y < 0.22*r)
    float hitMirrorCap = smoothstep(0.28 * r, 0.06 * r, pBack.y - c.y);

    // Reflect off rear concave mirror surface (inward normal is -nBackOut)
    vec3 v2 = reflect(v1, -nBackOut);
    vec3 rel2 = pBack - c;
    float t2 = max(-2.0 * dot(rel2, v2), 0.0);
    vec3 pExit = pBack + v2 * t2;
    vec3 nExitOut = normalize(pExit - c);

    // Refract back out into air
    vec3 vOut = refract(v2, -nExitOut, ior);
    if (dot(vOut, vOut) < 0.05) {
        // Total internal reflection on exit -> grazing rim trap
        return vec4(reflect(v2, -nExitOut), 0.15 * hitMirrorCap);
    }
    return vec4(normalize(vOut), hitMirrorCap);
}

// Exact ray-sphere entry intersection (returns t >= 0 or -1.0 if miss)
float intersectSphereEntry(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    float h = b * b - (dot(oc, oc) - r * r);
    if (h < 0.0) return -1.0;
    float s = sqrt(h);
    float t = -b - s;
    if (t > 0.0) return t;
    return -1.0;
}

// Shades the tilted optical swatch face:
//   - Left control strip (x < MIRROR_STRIP_X): plain flat specular aluminum mirror (reflects beam AWAY!)
//   - Main array (x >= MIRROR_STRIP_X): 3D hex-packed high-index n=1.93 glass microspheres in concave silver cups!
vec3 shadeBeadSwatch(vec3 pWorld, vec3 rdWorld, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);

    vec3 roL = worldToPlaque(pWorld) - dirWorldToPlaque(rdWorld) * 0.02; // step slightly outside slab
    vec3 rdL = normalize(dirWorldToPlaque(rdWorld));

    // Intersect binder plane y = 0 in plaque local space
    float tBinder = (0.0 - roL.y) / min(rdL.y, -1e-4);
    vec3 pBinder = roL + rdL * tBinder;

    // Scanning coaxial probe spotlight (nearly aligned with camera view direction, ~1.5 deg offset!)
    vec2 beamSpot = getBeamSpotLocal();
    vec3 coaxDirW = normalize(-rdWorld + vec3(0.015, 0.018, 0.0));
    vec3 coaxDirL = normalize(dirWorldToPlaque(coaxDirW));

    // --- Region A: Plain Flat Specular Aluminum Control Mirror Strip (x < MIRROR_STRIP_X) ---
    // Demonstrates that at 35 deg oblique tilt, a flat mirror reflects the coaxial beam AWAY into
    // the dark ceiling (staying dark smoky metallic silver) while the adjacent beads blaze back!
    if (pBinder.x < MIRROR_STRIP_X) {
        vec3 nM = dirPlaqueToWorld(vec3(0.0, 1.0, 0.0));
        vec3 R = reflect(rdWorld, nM);
        vec3 envR = studioEnv(R, 0.08, mode) * envGain;
        float brush = 0.98 + 0.02 * sin(pBinder.x * 160.0);
        // Subtle grazing diagonal reflection band so it reads unmistakably as a polished flat mirror
        float sheen = exp(-sq((pBinder.z - 0.35 * pBinder.x - 0.06) / 0.22)) * 0.16;
        float divider = 1.0 - smoothstep(0.004, 0.011, abs(pBinder.x - MIRROR_STRIP_X));
        // Very faint dust scatter when scanning probe beam passes over the flat mirror (proving beam is there!)
        float spotMask = exp(-dot(pBinder.xz - beamSpot, pBinder.xz - beamSpot) / 0.075);
        vec3 mirrorCol = (envR * 0.65 + vec3(0.08, 0.095, 0.11) * sheen) * brush;
        mirrorCol += vec3(0.08, 0.085, 0.09) * spotMask * ((mode == 1) ? 0.25 : 0.65);
        mirrorCol = mix(mirrorCol, vec3(0.015), divider);
        if (mode == 1) mirrorCol = vec3(dot(mirrorCol, vec3(0.2126, 0.7152, 0.0722)));
        return mirrorCol;
    }

    // --- Region B: Exact 3x3 Hexagonal Neighborhood 3D Glass Microsphere Raytracing! ---
    const float SQRT3_2 = 0.8660254;
    float tMid = (BEAD_CENTER_H - roL.y) / min(rdL.y, -1e-4);
    vec2 pMid = (roL + rdL * tMid).xz;
    float j0 = floor(pMid.y / (BEAD_PITCH * SQRT3_2) + 0.5);
    float i0 = floor((pMid.x - 0.5 * BEAD_PITCH * j0) / BEAD_PITCH + 0.5);

    float bestT = tBinder;
    bool hitBead = false;
    vec3 bestCenter = vec3(0.0);
    float bestR = BEAD_R;
    float bestHash = 0.0;
    float minSocketDist = 10.0;

    for (int dj = -1; dj <= 1; dj++) {
        for (int di = -1; di <= 1; di++) {
            float jj = j0 + float(dj);
            float ii = i0 + float(di);
            vec2 cXZ = vec2(ii * BEAD_PITCH + 0.5 * jj * BEAD_PITCH, jj * BEAD_PITCH * SQRT3_2);

            // Keep beads strictly inside the bead-bed aperture (right of mirror divider & inside bevel)
            if (cXZ.x < MIRROR_STRIP_X + BEAD_R * 1.18 || cXZ.x > SWATCH_HALF.x - BEAD_R * 0.92) continue;
            if (abs(cXZ.y) > SWATCH_HALF.y - BEAD_R * 0.92) continue;

            minSocketDist = min(minSocketDist, length(pBinder.xz - cXZ));

            // Realistic micro-manufacturing variation in bead diameter (+/- 4%) and seating height
            float h = hash21(vec2(ii, jj));
            float rBead = BEAD_R * (0.95 + 0.08 * h);
            float yBead = BEAD_CENTER_H + (h - 0.5) * 0.005;
            vec3 c = vec3(cXZ.x, yBead, cXZ.y);

            float tHit = intersectSphereEntry(roL, rdL, c, rBead);
            if (tHit > 0.0 && tHit < bestT) {
                vec3 pH = roL + rdL * tHit;
                if (pH.y >= 0.0) {
                    bestT = tHit;
                    hitBead = true;
                    bestCenter = c;
                    bestR = rBead;
                    bestHash = h;
                }
            }
        }
    }

    // Diagonal amber-gold safety-tinted retroreflective clearcoat band across the right portion
    vec2 bandCoord = hitBead ? bestCenter.xz : pBinder.xz;
    float diag = bandCoord.x * 0.86 + bandCoord.y * 0.51;
    float amberBand = smoothstep(0.20, 0.24, diag) * smoothstep(0.76, 0.72, diag);
    vec3 coatTint = (mode == 1) ? vec3(0.88) : mix(vec3(1.0), vec3(1.00, 0.58, 0.09), amberBand);

    // Clearcoat protective acrylic overlay slides away across the bead bed with uOpen!
    float filmEdge = mix(0.95, -0.58, clamp(uOpen, 0.0, 1.0));
    float hasTopFilm = step(bandCoord.x, filmEdge) * amberBand;

    // --- Shade Bead vs Concave Silvered Mirror Binder Floor ---
    if (!hitBead) {
        // Gleaming vapor-deposited metallic aluminum mirror binder with bright concave socket rims!
        float socketAO = smoothstep(BEAD_R * 0.85, BEAD_R * 1.45, minSocketDist);
        float rimCatch = exp(-sq((minSocketDist - BEAD_R * 1.04) / (BEAD_R * 0.16)));
        float spotMask = exp(-dot(pBinder.xz - beamSpot, pBinder.xz - beamSpot) / 0.085);

        vec3 nB = dirPlaqueToWorld(vec3(0.0, 1.0, 0.0));
        vec3 R = reflect(rdWorld, nB);
        vec3 envR = studioEnv(R, 0.24, mode) * envGain;
        float diff = max(dot(nB, keyDir), 0.0);
        vec3 silverBase = (mode == 1) ? vec3(0.18) : mix(vec3(0.16, 0.19, 0.23), vec3(0.26, 0.15, 0.04), amberBand * 0.75);
        vec3 rimMetal = (mode == 1) ? vec3(0.22) : mix(vec3(0.28, 0.32, 0.38), vec3(0.42, 0.26, 0.08), amberBand * 0.75);
        vec3 col = (silverBase * (0.24 + 0.55 * diff) + envR * 0.36) * (0.20 + 0.80 * socketAO) + rimMetal * rimCatch * 0.42;
        col += silverBase * spotMask * ((mode == 1) ? 0.04 : 0.10);
        if (mode == 1) col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
        return col;
    }

    // === EXACT HIGH-INDEX GLASS MICROSPHERE SHADING (SUSPENDED CAT'S-EYE PUPIL + CHROMATIC RING!) ===
    vec3 pHitL = roL + rdL * bestT;
    vec3 nFrontL = normalize(pHitL - bestCenter);
    vec3 nFrontW = normalize(dirPlaqueToWorld(nFrontL));

    float cosI = clamp(dot(-rdL, nFrontL), 0.001, 1.0);
    // Impact parameter rho in [0, 1]: 0 = sphere optical center, 1 = grazing crystal glass rim!
    float impact = sqrt(max(1.0 - cosI * cosI, 0.0));

    // High-index n=1.93 barium-titanate glass Fresnel (F0 ~ 0.101 -> crisp diamond-like front dome glint!)
    float f0 = sq((1.93 - 1.0) / (1.93 + 1.0));
    float fresnel = f0 + (1.0 - f0) * pow(1.0 - cosI, 5.0);

    // TIGHT scanning coaxial probe spotlight -> dramatic glowing cat's-eye pupils vs dark crystal unlit beads!
    float dSpot2 = dot(bestCenter.xz - beamSpot, bestCenter.xz - beamSpot);
    float spotIntensity = exp(-dSpot2 / 0.088);
    float coaxPower = 0.06 + 2.25 * spotIntensity;
    if (mode == 1) coaxPower = 0.10 + 0.52 * spotIntensity;
    else if (mode == 2) coaxPower = 0.04 + 1.65 * spotIntensity;

    // Chromatically dispersed 3-channel exact cat's-eye raytrace (n_R = 1.875, n_G = 1.930, n_B = 1.995)!
    vec4 chR = traceSingleBeadChannel(pHitL, nFrontL, rdL, bestCenter, bestR, 1.875);
    vec4 chG = traceSingleBeadChannel(pHitL, nFrontL, rdL, bestCenter, bestR, 1.930);
    vec4 chB = traceSingleBeadChannel(pHitL, nFrontL, rdL, bestCenter, bestR, 1.995);

    // Measure angular alignment of each exiting channel with the coaxial probe source!
    // Narrow physical cat's-eye pupil (inner focused core + crisp spherical-aberration ring at impact ~ 0.58)
    // surrounded by a DEEP transparent crystal glass shell (impact > 0.72) -> dramatic 3D glass marble depth!
    float alignR = max(dot(chR.xyz, coaxDirL), 0.0);
    float alignG = max(dot(chG.xyz, coaxDirL), 0.0);
    float alignB = max(dot(chB.xyz, coaxDirL), 0.0);

    // Physical radial spherical-aberration pupil profile: intense central cat's-eye focal core + caustic ring,
    // dropping smoothly into deep crystal glass around the outer 28% of the bead diameter!
    float pupilMask = smoothstep(0.84, 0.56, impact);
    float causticRingR = exp(-sq((impact - 0.55) / 0.095));
    float causticRingG = exp(-sq((impact - 0.58) / 0.095));
    float causticRingB = exp(-sq((impact - 0.61) / 0.095));

    vec3 retroLobe = vec3(
        (pow(alignR, 240.0) * 1.45 * pupilMask + pow(alignR, 65.0) * 0.52 * causticRingR) * chR.w,
        (pow(alignG, 240.0) * 1.45 * pupilMask + pow(alignG, 65.0) * 0.52 * causticRingG) * chG.w,
        (pow(alignB, 240.0) * 1.45 * pupilMask + pow(alignB, 65.0) * 0.52 * causticRingB) * chB.w
    );

    // Warm-white xenon coaxial illuminator * subtle bead-to-bead crystal sparkle variation
    float beadSparkle = 0.84 + 0.32 * fract(bestHash * 29.7);
    vec3 lampCol = (mode == 1) ? vec3(0.85) : vec3(1.06, 0.99, 0.88);
    vec3 retroCol = retroLobe * lampCol * coaxPower * beadSparkle;

    // Deep crystal refracted interior (unlit beads & outer rims read as lustrous high-index glass marbles!)
    vec3 exitW = normalize(dirPlaqueToWorld(chG.xyz));
    vec3 envThru = studioEnv(exitW, 0.12, mode) * envGain * (0.22 + 0.52 * chG.w);
    // Subtle dark sapphire-crown total-internal-reflection rim depth around outer 30% of each sphere
    float crystalRim = 0.24 + 0.76 * smoothstep(0.98, 0.45, impact);
    vec3 internalCol = (envThru * crystalRim + retroCol) * coatTint;

    // Exterior front dome specular reflection & razor-crisp offset studio pinpoint highlight on each sphere!
    vec3 Rfront = reflect(rdWorld, nFrontW);
    vec3 envFront = studioEnv(Rfront, 0.025, mode) * envGain;
    vec3 H1 = normalize(-rdWorld + keyDir);
    vec3 H2 = normalize(-rdWorld + rimDir);
    float sp1 = pow(max(dot(nFrontW, H1), 0.0), 280.0) * 2.15;
    float sp2 = pow(max(dot(nFrontW, H2), 0.0), 150.0) * 0.85;
    vec3 reflFront = envFront + keyCol * sp1 + rimCol * sp2;

    // Combine suspended internal cat's-eye focal pupil with exterior high-index glass dome glint
    vec3 col = mix(internalCol, reflFront, clamp(fresnel * 0.86 + 0.04, 0.05, 0.78));

    // Crisp acrylic clearcoat reflection over the amber stripe (retracted cleanly when uOpen == 1)
    if (hasTopFilm > 0.5) {
        vec3 nFilmW = dirPlaqueToWorld(vec3(0.0, 1.0, 0.0));
        vec3 filmRefl = studioEnv(reflect(rdWorld, nFilmW), 0.03, mode) * envGain * 0.45;
        float filmEdgeLine = 1.0 - smoothstep(0.004, 0.012, abs(pBinder.x - filmEdge));
        col = mix(col, filmRefl, 0.18) + vec3(0.35) * filmEdgeLine;
    }

    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Raymarching, Shadows, AO & PBR for Goniometer Hardware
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
        t += clamp(h.x * 0.78, 0.00022, 0.30);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 34; i++) {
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
        // Matte dark anodized optical breadboard
        vec2 gp = p.xz;
        vec2 cell = fract(gp / 0.38 + 0.5) - 0.5;
        float rHole = length(cell) * 0.38;
        float holeMask = 1.0 - smoothstep(0.016, 0.022, rHole);
        float rad = exp(-0.15 * dot(gp, gp));
        baseCol = vec3(0.030, 0.038, 0.048) * (0.76 + 0.52 * rad);
        baseCol = mix(baseCol, vec3(0.014, 0.018, 0.023), holeMask * 0.85);
        metal = 0.06;
        rough = 0.72;
    } else if (matId < 2.5) {
        // Black-anodized machined aluminum goniometer & sample plaque frame
        float brushed = 0.94 + 0.07 * sin(p.x * 200.0 + p.y * 120.0);
        baseCol = vec3(0.058, 0.064, 0.074) * brushed;
        metal = 0.76;
        rough = 0.27;
        // Engraved fine calibration markings on lower plaque bezel
        vec3 lp = worldToPlaque(p);
        if (lp.y > 0.028 && lp.z > SWATCH_HALF.y + 0.02 && lp.z < SWATCH_HALF.y + 0.075 && abs(lp.x) < 0.80) {
            float tick = 1.0 - smoothstep(0.0025, 0.0055, abs(fract(lp.x * 5.0 + 0.5) - 0.5) / 5.0);
            baseCol = mix(baseCol, vec3(0.72, 0.75, 0.78), tick * 0.65);
            metal = mix(metal, 0.15, tick);
        }
    } else if (matId < 3.5) {
        // Brushed precision brass (rotary vernier scale ring, micrometer lock knob, screws)
        baseCol = vec3(0.78, 0.58, 0.24);
        metal = 0.91;
        rough = 0.21;
        // Engraved dark degree ticks on the brass rotary base ring
        if (p.y > 0.106 && p.y < 0.122) {
            vec2 rp = p.xz - vec2(0.0, -0.08);
            float ang = atan(rp.y, rp.x);
            float tick = 1.0 - smoothstep(0.0025, 0.0055, abs(fract(ang * 36.0 / TAU + 0.5) - 0.5) / 36.0 * TAU * length(rp));
            baseCol = mix(baseCol, vec3(0.12, 0.10, 0.08), tick * 0.75);
        }
    } else {
        // Brushed stainless steel goniometer pivot axle
        baseCol = vec3(0.66, 0.69, 0.73);
        metal = 0.92;
        rough = 0.19;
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
        // Macro close-up: tight oblique view across glowing cat's-eye glass microspheres,
        // amber clearcoat boundary, and unlit crystal beads in concave silvered mirror cups!
        ro = vec3(0.56, 1.04, 0.98);
        ta = vec3(0.18, 0.65, 0.02);
        focal = 2.65;
    } else {
        // Hero 3/4 view: tilted optical goniometer fixture clearly showing oblique tilt, twin yoke,
        // brass micrometer knob, dark plain-mirror strip (left), and blazing cat's-eye bead array!
        ro = vec3(-0.98, 1.54, 2.58);
        ta = vec3(0.06, 0.56, -0.02);
        focal = 2.48;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.038, 0.048, 0.060), vec3(0.082, 0.100, 0.124), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));

    vec3 col;
    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        if (hit.y == 1.0) {
            col = shadeBeadSwatch(p, rd, uLightMode);
        } else {
            vec3 n = calcNormal(p);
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

    vec3 mapped = acesFilm(linear * 1.12);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
