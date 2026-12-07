#version 300 es
// Axicon annular focus: plano-conical fused-silica axicon producing a Bessel
// line-focus waist and an expanding hollow annular ring on a sliding target card.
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

// Optical bench & axicon geometry constants
const float AXIS_Y = 0.64;
const float AX_REAR_X = -0.60;
const float AX_BASE_X = -0.49;
const float AX_APEX_X = -0.32;
const float AX_RADIUS = 0.35;
const float TAN_ALPHA = (AX_APEX_X - AX_BASE_X) / AX_RADIUS; // ~0.4857 (alpha ~25.9 deg)
const float IOR_GLASS = 1.52;
// Exact Snell deflection for axial ray exiting cone into air:
// alpha ~25.9 deg -> n*sin(alpha)=0.664 -> theta2=41.6 deg -> beta=15.7 deg
const float TAN_BETA = 0.278;
const float SCALE_S = 1.0 + TAN_ALPHA * TAN_BETA;
const float BEAM_W0 = 0.088;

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

float sdCylinderX(vec3 p, float r, float halfLen, float bev) {
    vec2 d = vec2(length(p.yz) - r + bev, abs(p.x) - halfLen + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

// Smooth screen carriage position along the optical rail (3.0s seamless loop)
float getScreenX() {
    float phase = fract(uTime / 3.0);
    // At t=1.2 (phase=0.4): sin(0.8*PI)=+0.588 -> X ~ 0.99 (rRing ~ 0.365, comfortably inside 0.464 reticle)
    // At t=2.2 (phase=0.733): sin(1.467*PI)=-0.994 -> X ~ 0.56 (rRing ~ 0.245, tighter brighter ring)
    return 0.83 + 0.27 * sin(TAU * phase);
}

// Exact SDF for the plano-conical fused-silica axicon lens (aligned along +X)
float sdAxiconGlass(vec3 p) {
    vec3 q = p - vec3(0.0, AXIS_Y, 0.0);
    float rho = length(q.yz);
    // Plane normal for cone wall: (cosA, sinA) in (x, rho) where x + rho*tanA <= AX_APEX_X
    float cosA = 1.0 / sqrt(1.0 + TAN_ALPHA * TAN_ALPHA);
    float sinA = TAN_ALPHA * cosA;
    float dCone = ((q.x - AX_APEX_X) * cosA + rho * sinA);
    float dRear = AX_REAR_X - q.x;
    float dRim = rho - AX_RADIUS;
    // Slight smooth bevel on rim and apex tip so specular highlights catch cleanly
    float dBase = max(max(dRear, dRim), dCone);
    // Rounding radius 0.005 on edges
    vec3 w = max(vec3(dRear, dRim, dCone) + 0.004, 0.0);
    return length(w) + min(max(dRear + 0.004, max(dRim + 0.004, dCone + 0.004)), 0.0) - 0.004;
}

// Material IDs:
// 1 = Fused-silica axicon glass
// 2 = Black-anodized machined aluminum (rail, mounts, collimator barrel, screen frame)
// 3 = Brushed brass (knurled collars, thumbscrews, aperture ring)
// 4 = Brushed stainless steel (optical posts, rail T-slot)
// 5 = Matte ceramic laser viewing card (target screen face with reticle + annular beam)
// 6 = Collimator exit sapphire lens (emissive source window)
vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

vec2 mapHero(vec3 p) {
    float sx = getScreenX();
    vec2 res = vec2(FAR, -1.0);

    // 1. Fused-silica axicon lens
    float dGlass = sdAxiconGlass(p);
    res = opU(res, vec2(dGlass, 1.0));

    // 2. Optical rail along X in [-1.55, 1.62], sitting on bench y=0
    {
        vec3 rp = p - vec3(0.04, 0.062, 0.0);
        float dRail = sdBox(rp, vec3(1.62, 0.062, 0.215), 0.010);
        // Dovetail side bevel grooves
        float dGroove = sdBox(vec3(rp.x, rp.y - 0.012, abs(rp.z) - 0.215), vec3(1.65, 0.018, 0.022), 0.004);
        dRail = max(dRail, -dGroove);
        // Center T-slot channel
        float dSlot = sdBox(rp - vec3(0.0, 0.045, 0.0), vec3(1.63, 0.024, 0.046), 0.003);
        dRail = max(dRail, -dSlot);
        res = opU(res, vec2(dRail, 2.0));

        // Stainless steel inner rail track strip
        float dTrack = sdBox(rp - vec3(0.0, 0.022, 0.0), vec3(1.60, 0.006, 0.040), 0.002);
        res = opU(res, vec2(dTrack, 4.0));
    }

    // 3. Axicon precision lens cell & post assembly at X = -0.56
    {
        vec3 ap = p - vec3(-0.56, AXIS_Y, 0.0);
        float rho = length(ap.yz);
        // Fine diamond-machined knurling on outer anodized retaining ring (crisp high-frequency grip)
        float ang = atan(ap.z, ap.y);
        float knurl = 0.0018 * sin(ang * 84.0) * cos(ap.x * 165.0) * smoothstep(0.052, 0.020, abs(ap.x));
        float dRing = sdCylinderX(ap, 0.435 + knurl, 0.072, 0.011);
        // Inner bore clears the glass rim
        float dBore = -(rho - 0.346);
        dRing = max(dRing, dBore);
        // Front beveled clearance step so cone emerges proudly
        dRing = max(dRing, -max(-(ap.x - 0.032), rho - 0.382));
        // Cutaway controlled by uOpen (opens top-front 110 deg sector)
        if (uOpen > 0.01) {
            float cutAngle = mix(0.0, 0.96, clamp(uOpen, 0.0, 1.0));
            float aRel = atan(ap.z - ap.y * 0.2, ap.y + ap.z * 0.2);
            float dCut = abs(aRel - 0.35) - cutAngle;
            dRing = max(dRing, -dCut * 0.35);
        }
        res = opU(res, vec2(dRing, 2.0));

        // Brass retaining ring lip with fine machined chamfer & recessed spanner wrench slots
        float dBrassLip = max(sdCylinderX(ap - vec3(0.058, 0.0, 0.0), 0.390, 0.016, 0.004), -(rho - 0.348));
        // Twin spanner-wrench tightening notches at +/-Y on the brass retaining ring
        float dSpanner = sdBox(vec3(ap.x - 0.068, abs(ap.y) - 0.369, ap.z), vec3(0.010, 0.018, 0.014), 0.002);
        dBrassLip = max(dBrassLip, -dSpanner);
        if (uOpen > 0.01) {
            float aRel = atan(ap.z - ap.y * 0.2, ap.y + ap.z * 0.2);
            dBrassLip = max(dBrassLip, -(abs(aRel - 0.35) - 0.96 * clamp(uOpen, 0.0, 1.0)) * 0.35);
        }
        res = opU(res, vec2(dBrassLip, 3.0));

        // Brass clamping thumbscrew on side (+Z side facing camera)
        vec3 sp = p - vec3(-0.56, 0.142, 0.262);
        float sKnurl = 0.0018 * sin(atan(sp.y, sp.x) * 28.0) * smoothstep(0.032, 0.016, abs(sp.z));
        float dScrew = sdCylinderY(sp.xzy, 0.036 + sKnurl, 0.032, 0.006);
        res = opU(res, vec2(dScrew, 3.0));

        // Stainless post & anodized rail carrier under axicon
        float dPost = sdCylinderY(p - vec3(-0.56, 0.19, 0.0), 0.044, 0.11, 0.005);
        res = opU(res, vec2(dPost, 4.0));
        float dCarrier = sdBox(p - vec3(-0.56, 0.135, 0.0), vec3(0.115, 0.058, 0.245), 0.012);
        res = opU(res, vec2(dCarrier, 2.0));
    }

    // 4. Laser Collimator Snout on Left (X in [-1.52, -0.96])
    {
        vec3 cp = p - vec3(-1.25, AXIS_Y, 0.0);
        float dBarrel = sdCylinderX(cp, 0.178, 0.255, 0.014);
        // Cooling fins along barrel
        float fins = 0.007 * smoothstep(0.3, 0.9, sin(cp.x * 95.0)) * step(abs(cp.x + 0.03), 0.14);
        dBarrel -= fins;
        res = opU(res, vec2(dBarrel, 2.0));

        // Brass aperture nose bezel at X = -0.985
        float dNose = sdCylinderX(p - vec3(-0.985, AXIS_Y, 0.0), 0.165, 0.028, 0.007);
        float dAper = -(length(cp.yz) - 0.115);
        dNose = max(dNose, dAper);
        res = opU(res, vec2(dNose, 3.0));

        // Recessed luminous collimator exit window
        float dWin = sdCylinderX(p - vec3(-1.002, AXIS_Y, 0.0), 0.116, 0.010, 0.002);
        res = opU(res, vec2(dWin, 6.0));

        // Collimator support pillar & rail carrier
        float dCPost = sdCylinderY(p - vec3(-1.26, 0.30, 0.0), 0.048, 0.20, 0.006);
        res = opU(res, vec2(dCPost, 4.0));
        float dCCarrier = sdBox(p - vec3(-1.26, 0.135, 0.0), vec3(0.125, 0.058, 0.245), 0.012);
        res = opU(res, vec2(dCCarrier, 2.0));
    }

    // 5. Sliding Target Screen Assembly at X = sx
    {
        vec3 tp = p - vec3(sx, AXIS_Y, 0.0);
        // Anodized aluminum outer frame (slightly recessed front so ceramic face sits crisp)
        float dFrame = sdBox(tp - vec3(0.016, 0.0, 0.0), vec3(0.032, 0.515, 0.515), 0.016);
        // Cut front window out of frame for ceramic plate
        float dWinCut = sdBox(tp - vec3(-0.012, 0.0, 0.0), vec3(0.018, 0.462, 0.462), 0.008);
        dFrame = max(dFrame, -dWinCut);
        res = opU(res, vec2(dFrame, 2.0));

        // Matte ceramic viewing card face at X = sx - 0.012
        float dCard = sdBox(tp - vec3(-0.006, 0.0, 0.0), vec3(0.012, 0.464, 0.464), 0.004);
        res = opU(res, vec2(dCard, 5.0));

        // Four tiny brass corner fasteners on front bezel
        vec3 fp = vec3(tp.x + 0.018, abs(tp.y) - 0.486, abs(tp.z) - 0.486);
        float dFast = sdCylinderX(fp, 0.015, 0.006, 0.002);
        res = opU(res, vec2(dFast, 3.0));

        // Sliding rail carrier + stainless vernier index pointer + knurled brass lock thumbscrew
        float dSCarrier = sdBox(p - vec3(sx + 0.015, 0.120, 0.0), vec3(0.120, 0.056, 0.252), 0.012);
        res = opU(res, vec2(dSCarrier, 2.0));
        // Machined stainless steel vernier pointer plate overhanging front rail scale ticks
        float dVernier = sdBox(p - vec3(sx - 0.010, 0.102, 0.228), vec3(0.055, 0.012, 0.022), 0.003);
        res = opU(res, vec2(dVernier, 4.0));
        vec3 ssp = vec3(p.x - (sx + 0.048), p.z - 0.275, p.y - 0.125);
        float sKnurl2 = 0.0018 * sin(atan(ssp.z, ssp.x) * 28.0) * smoothstep(0.030, 0.015, abs(ssp.y));
        float dSScrew = sdCylinderY(ssp, 0.036 + sKnurl2, 0.030, 0.006);
        res = opU(res, vec2(dSScrew, 3.0));
    }

    return res;
}

vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    // Optical table bench at y = 0
    float dFloor = p.y;
    if (dFloor < hero.x) {
        return vec2(dFloor, 0.0);
    }
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0008;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

vec3 calcGlassNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0007;
    return normalize(
        k.xyy * sdAxiconGlass(p + k.xyy * e) +
        k.yyx * sdAxiconGlass(p + k.yyx * e) +
        k.yxy * sdAxiconGlass(p + k.yxy * e) +
        k.xxx * sdAxiconGlass(p + k.xxx * e)
    );
}

// -----------------------------------------------------------------------------
// Physical Axicon Laser Field Evaluation
// -----------------------------------------------------------------------------
// Returns vec2(beamIntensity, ringCoreRatio) at world point p
// Models:
//   1. Collimated Gaussian input beam from collimator to cone surface
//   2. Refracted converging conical sheet forming Bessel J0-like line focus waist
//   3. Diverging hollow annular cone projecting sharp ring onto screen
float evalAxiconField(vec3 p, float sx) {
    if (p.x < -1.01 || p.x > sx + 0.01) return 0.0;
    vec2 yz = p.yz - vec2(AXIS_Y, 0.0);
    float rho = length(yz);
    if (rho > 0.56) return 0.0;

    float xCone = AX_APEX_X - rho * TAN_ALPHA;

    // Region A: Collimated beam before conical exit face (air + inside glass)
    if (p.x < xCone) {
        float w = BEAM_W0;
        float g = exp(-2.0 * (rho * rho) / (w * w));
        // Slightly stronger scattering inside the fused-silica glass body
        float inGlass = smoothstep(AX_REAR_X - 0.008, AX_REAR_X + 0.008, p.x);
        return g * mix(1.38, 1.75, inGlass);
    }

    // Region B: Past the conical exit face (crisp Bessel needle waist -> dark-core hollow annular shell)
    float z = p.x - AX_APEX_X;
    float rRing = z * TAN_BETA;

    // Razor-crisp Bessel line-focus needle right past the cone apex (z in [0, 0.42]) with J0^2 coaxial rings
    float besselEnv = exp(-sq(max(z, 0.0) / 0.34)) * smoothstep(-0.045, 0.018, z);
    float kPerp = 96.0;
    float kr = kPerp * rho;
    float j0c = cos(kr - 0.25 * PI * smoothstep(0.0, 2.0, kr));
    float j0sq = (j0c * j0c) / (1.0 + 0.72 * kr);
    float besselCore = besselEnv * (4.4 * exp(-sq(rho / 0.012)) + 1.15 * j0sq * exp(-sq(rho / 0.068)));

    // Razor-edged hollow conical light shell (dramatically dark hollow interior once z > 0.22!)
    float hollowMask = smoothstep(0.08, 0.28, z);
    float ringCenter = max(rRing, 0.0) + 0.018 * (1.0 - hollowMask);
    float ringSigma = mix(0.036, 0.018, hollowMask);
    float dr = rho - ringCenter;
    float ringMain = exp(-sq(dr / ringSigma));

    // Crisp Fresnel diffraction side-band bracketing the hollow shell
    float ripple = 0.16 * exp(-sq((abs(dr) - 0.046) / 0.012)) * hollowMask;

    // Converging incoming cone skirt connecting glass exit cone to the Bessel focal needle
    float skirt = 0.0;
    if (z < 0.34) {
        float rSrc = (rho + z * TAN_BETA) / SCALE_S;
        float validSrc = smoothstep(0.0, 0.022, rSrc) * smoothstep(0.26, 0.14, rSrc);
        float inBeam = exp(-2.0 * sq(rSrc / (BEAM_W0 * 1.32)));
        float focusGain = 1.0 / (0.26 + rho * 2.6);
        skirt = validSrc * inBeam * focusGain * smoothstep(0.34, 0.05, z) * 0.72;
    }

    float spread = 1.0 / sqrt(1.0 + 3.4 * max(ringCenter, 0.0));
    float field = besselCore + (ringMain + ripple) * spread * 1.95 + skirt;

    float exitFade = smoothstep(xCone - 0.004, xCone + 0.010, p.x);
    return field * exitFade;
}

// Target card surface projection (crisper, higher-resolution annular focus + subtle Bessel ripples)
float evalScreenAnnulus(vec2 yz, float sx) {
    float rho = length(yz);
    float z = sx - AX_APEX_X;
    float rRing = z * TAN_BETA;

    // Sharp primary annular focus ring
    float dr = rho - rRing;
    float coreRing = exp(-sq(dr / 0.026));
    float softHalo = 0.28 * exp(-sq(dr / 0.068));

    // Inner & outer concentric Fresnel diffraction side-lobes around the annulus
    float side1 = 0.16 * exp(-sq((abs(dr) - 0.056) / 0.011));
    float side2 = 0.06 * exp(-sq((abs(dr) - 0.092) / 0.012));

    // Tiny residual Poisson/Arago axial spot at center (real diffraction signature!)
    float arago = 0.18 * exp(-sq(rho / 0.010)) * smoothstep(0.50, 0.15, rRing);

    return coreRing * 1.55 + softHalo + side1 + side2 + arago;
}

// -----------------------------------------------------------------------------
// Studio Lighting & Environment (4 Light Modes)
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        // Grazing: low raking side light emphasizing rail, knurling, and glass bevel
        keyDir = normalize(vec3(0.45, 0.28, 0.85));
        keyCol = vec3(2.8, 2.55, 2.25);
        rimDir = normalize(vec3(-0.82, 0.35, -0.45));
        rimCol = vec3(0.75, 0.95, 1.25);
        envGain = 0.65;
    } else if (mode == 3) {
        // Backlit: strong rim from behind the bench outlining the transparent cone
        keyDir = normalize(vec3(-0.35, 0.42, -0.84));
        keyCol = vec3(3.1, 3.0, 2.85);
        rimDir = normalize(vec3(0.55, 0.50, 0.66));
        rimCol = vec3(0.55, 0.72, 0.88);
        envGain = 0.85;
    } else if (mode == 1) {
        // Neutral grayscale inspection lighting
        keyDir = normalize(vec3(-0.48, 0.72, 0.50));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(0.70, 0.45, -0.55));
        rimCol = vec3(1.1);
        envGain = 0.95;
    } else {
        // Hero studio optical-lab lighting
        keyDir = normalize(vec3(-0.42, 0.76, 0.49));
        keyCol = vec3(2.35, 2.30, 2.22);
        rimDir = normalize(vec3(0.72, 0.44, -0.53));
        rimCol = vec3(0.95, 1.18, 1.42);
        envGain = 0.92;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    vec3 base = mix(vec3(0.055, 0.068, 0.082), vec3(0.18, 0.22, 0.27), smoothstep(-0.15, 0.75, d.y));
    float blur = 0.06 + rough * 0.65;

    // Overhead softbox bank
    vec2 uv = d.xz / max(0.18, d.y);
    float above = smoothstep(0.05, 0.25, d.y);
    float softbox1 = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.35) - 0.85, abs(uv.y - 0.25) - 0.55));
    float strip1 = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.15) - 0.22, abs(uv.y + 0.15) - 1.40));

    // Side window reflection for crisp cylindrical/conical highlights
    // At the environment pole the surface normal has no azimuth.
    float az = dot(d.xz, d.xz) > 1e-12 ? atan(d.z, d.x) : 0.0;
    float sideWin = exp(-sq((az - 1.25) / (0.14 + rough * 0.48))) * smoothstep(-0.1, 0.15, d.y) * smoothstep(0.75, 0.35, d.y);
    float backWin = exp(-sq((az + 1.85) / (0.20 + rough * 0.55))) * smoothstep(-0.05, 0.15, d.y) * smoothstep(0.65, 0.25, d.y);

    vec3 env = base;
    env += above * (vec3(1.55, 1.50, 1.42) * softbox1 + vec3(1.15, 1.42, 1.72) * strip1);
    env += vec3(1.45, 1.55, 1.65) * sideWin + vec3(0.95, 1.10, 1.30) * backWin;

    if (mode == 2) {
        env *= 0.65;
        env += vec3(1.8, 1.65, 1.45) * exp(-sq((az - 1.05) / (0.10 + rough * 0.3))) * smoothstep(-0.05, 0.22, d.y) * smoothstep(0.5, 0.15, d.y);
    } else if (mode == 3) {
        env += vec3(2.2, 2.15, 2.05) * exp(-sq((az + 1.95) / (0.25 + rough * 0.45))) * smoothstep(-0.1, 0.25, d.y);
    } else if (mode == 1) {
        float g = dot(env, vec3(0.2126, 0.7152, 0.0722));
        env = vec3(g);
    }
    return env;
}

// -----------------------------------------------------------------------------
// Raymarching, Soft Shadows & AO
// -----------------------------------------------------------------------------
vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 140; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.0006) {
            if (h.x < 0.0 && i > 0) {
                // Binary bisection refinement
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
        t += clamp(h.x * 0.78, 0.00025, 0.35);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

// Safe soft shadow without ph zebra banding (per prompt.md H.4)
float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 36; i++) {
        vec2 h = mapHero(p + ldir * t);
        if (h.y == 1.0) {
            // Transparent glass casts a soft partial caustic shadow
            res = min(res, 0.64 + 0.36 * clamp(h.x * 4.5 / t, 0.0, 1.0));
            t += clamp(abs(h.x) * 0.75, 0.025, 0.22);
        } else {
            res = min(res, clamp(6.0 * h.x / t, 0.0, 1.0));
            if (res < 0.02) break;
            t += max(h.x * 0.85, 0.015);
        }
        if (t > 3.5) break;
    }
    return clamp(res, 0.04, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.024 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.22, 1.0);
}

// GGX Microfacet PBR Specular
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

    // Key direct
    vec3 H1 = normalize(v + keyDir);
    float NoL1 = max(dot(n, keyDir), 0.0);
    float NoH1 = max(dot(n, H1), 0.0);
    float VoH1 = max(dot(v, H1), 0.0);
    vec3 F1 = F_Schlick(VoH1, F0);
    float spec1 = D_GGX(NoH1, a) / (4.0 * (NoL1 + 0.14) * (NoV + 0.14));
    vec3 diff1 = (1.0 - F1) * (1.0 - metal) * baseCol / PI;
    vec3 direct = (diff1 + F1 * min(spec1, 4.0)) * keyCol * NoL1 * sh;

    // Rim direct
    vec3 H2 = normalize(v + rimDir);
    float NoL2 = max(dot(n, rimDir), 0.0);
    float NoH2 = max(dot(n, H2), 0.0);
    float VoH2 = max(dot(v, H2), 0.0);
    vec3 F2 = F_Schlick(VoH2, F0);
    float spec2 = D_GGX(NoH2, a) / (4.0 * (NoL2 + 0.14) * (NoV + 0.14));
    vec3 diff2 = (1.0 - F2) * (1.0 - metal) * baseCol / PI;
    direct += (diff2 + F2 * min(spec2, 4.0)) * rimCol * NoL2;

    // IBL ambient
    vec3 R = reflect(-v, n);
    vec3 envS = studioEnv(R, rough, mode);
    vec3 envD = studioEnv(n, 0.85, mode);
    vec3 Fv = F_Schlick(NoV, F0);
    vec3 ibl = ((1.0 - metal) * (1.0 - Fv) * baseCol * envD * 0.55 + Fv * envS * mix(0.85, 0.35, rough)) * envGain * ao;

    return max(vec3(0.0), direct + ibl);
}

// -----------------------------------------------------------------------------
// Bench & Opaque Surface Shading
// -----------------------------------------------------------------------------
vec3 shadeOpaque(vec3 p, vec3 n, vec3 rd, float matId, float sx, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;
    float ao = calcAO(p, n);

    vec3 baseCol = vec3(0.14);
    float metal = 0.0;
    float rough = 0.45;
    vec3 emissive = vec3(0.0);
    vec3 laserCol = (mode == 1) ? vec3(0.32) : vec3(0.06, 0.96, 0.82);

    if (matId < 0.5) {
        // Matte dark anodized optical breadboard with M6 threaded mounting hole grid
        vec2 gp = p.xz;
        vec2 cell = fract(gp / 0.36 + 0.5) - 0.5;
        float rHole = length(cell) * 0.36;
        float holeMask = 1.0 - smoothstep(0.017, 0.023, rHole);
        float chamferRing = smoothstep(0.026, 0.021, rHole) * smoothstep(0.016, 0.020, rHole);
        float radialFade = exp(-0.14 * dot(gp, gp));
        float grain = hash21(floor(gp * 260.0)) * 0.025;
        baseCol = vec3(0.032, 0.042, 0.052) * (0.72 + 0.58 * radialFade + grain);
        baseCol = mix(baseCol, vec3(0.015, 0.019, 0.024), holeMask * 0.85);
        baseCol += vec3(0.032, 0.040, 0.048) * chamferRing * 0.55;
        metal = 0.08;
        rough = mix(0.66, 0.78, holeMask);
        // Subtle reflected cyan floor bounce directly beneath the beam path
        if (p.x > -0.95 && p.x < sx + 0.15) {
            float along = smoothstep(-1.05, -0.35, p.x) * smoothstep(sx + 0.25, sx - 0.05, p.x);
            float spreadZ = exp(-sq(p.z / (0.28 + max(p.x - AX_APEX_X, 0.0) * 0.32)));
            float bounceGain = (mode == 1) ? 0.012 : 0.095;
            emissive += laserCol * along * spreadZ * bounceGain;
        }
    } else if (matId < 2.5) {
        // Black-anodized machined aluminum (rail, lens cell, collimator, screen frame)
        float brushed = 0.94 + 0.08 * sin(p.x * 160.0 + p.y * 80.0);
        baseCol = vec3(0.068, 0.076, 0.086) * brushed;
        metal = 0.72;
        rough = 0.28;
        // Engraved white millimeter scale ticks along front side of optical rail
        if (p.y < 0.125 && p.z > 0.185 && abs(p.x) < 1.50) {
            float tick = fract(p.x * 10.0);
            float maj = step(0.92, fract(p.x * 2.0 + 0.04));
            float tickH = mix(0.018, 0.032, maj);
            float onTick = smoothstep(0.08, 0.02, abs(tick - 0.5)) * step(abs(p.y - 0.095), tickH * 0.5);
            baseCol = mix(baseCol, vec3(0.62, 0.66, 0.70), onTick * 0.75);
            metal = mix(metal, 0.1, onTick);
            rough = mix(rough, 0.55, onTick);
        }
    } else if (matId < 3.5) {
        // Brushed precision brass (retaining collar, aperture nose, thumbscrews)
        float micro = 0.94 + 0.09 * sin(atan(p.z, p.y - AXIS_Y) * 60.0 + p.x * 90.0);
        baseCol = vec3(0.76, 0.57, 0.24) * micro;
        metal = 0.90;
        rough = 0.22;
    } else if (matId < 4.5) {
        // Brushed stainless steel (optical posts, inner rail track)
        baseCol = vec3(0.64, 0.67, 0.71);
        metal = 0.92;
        rough = 0.20;
    } else if (matId < 5.5) {
        // Matte ceramic laser viewing card with calibrated polar reticle + projected annular ring!
        vec2 yz = p.yz - vec2(AXIS_Y, 0.0);
        float rho = length(yz);
        baseCol = vec3(0.66, 0.65, 0.61);
        metal = 0.02;
        rough = 0.78;

        // Crisp dark reticle on the front face (n.x < -0.5)
        if (n.x < -0.5) {
            // Concentric calibrated rings at r = 0.15, 0.30, 0.45
            float rGrid = min(abs(rho - 0.15), min(abs(rho - 0.30), abs(rho - 0.44)));
            float circleLine = 1.0 - smoothstep(0.0020, 0.0042, rGrid);
            // Crosshairs
            float crossLine = max(
                1.0 - smoothstep(0.0018, 0.0038, abs(yz.x)),
                1.0 - smoothstep(0.0018, 0.0038, abs(yz.y))
            ) * smoothstep(0.45, 0.43, max(abs(yz.x), abs(yz.y)));
            // Small ruler ticks along axes every 0.05
            float tickY = (1.0 - smoothstep(0.0015, 0.0035, abs(fract(yz.x * 20.0 + 0.5) - 0.5) / 20.0)) * step(abs(yz.y), 0.014);
            float tickZ = (1.0 - smoothstep(0.0015, 0.0035, abs(fract(yz.y * 20.0 + 0.5) - 0.5) / 20.0)) * step(abs(yz.x), 0.014);
            float reticle = clamp(circleLine * 0.75 + crossLine * 0.65 + (tickY + tickZ) * 0.55, 0.0, 1.0);
            baseCol = mix(baseCol, vec3(0.16, 0.18, 0.20), reticle);

            // Projected glowing annular focus ring!
            float ann = evalScreenAnnulus(yz, sx);
            float emGain = (mode == 1) ? 0.30 : 2.35;
            vec3 coreHot = (mode == 1) ? vec3(0.45) : mix(laserCol, vec3(0.85, 1.0, 0.96), smoothstep(0.75, 1.55, ann));
            emissive += coreHot * ann * emGain;
        }
    } else {
        // Collimator sapphire exit window
        vec2 yz = p.yz - vec2(AXIS_Y, 0.0);
        float rho = length(yz);
        baseCol = vec3(0.05, 0.10, 0.11);
        metal = 0.1;
        rough = 0.08;
        float g = exp(-2.0 * sq(rho / BEAM_W0));
        emissive += laserCol * g * ((mode == 1) ? 0.35 : 2.8);
    }

    if (mode == 1) {
        float lum = dot(baseCol, vec3(0.2126, 0.7152, 0.0722));
        baseCol = vec3(lum);
    }

    vec3 col = shadePBR(p, n, v, baseCol, metal, rough, ao, keyDir, keyCol, rimDir, rimCol, envGain, mode) + emissive;
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Fused-Silica Axicon Glass Refraction, Internal Reflection & Beam Transmission
// -----------------------------------------------------------------------------
float traverseGlass(vec3 ro, vec3 rd) {
    float t = 0.002;
    for (int i = 0; i < 72; i++) {
        float d = -sdAxiconGlass(ro + rd * t);
        if (d < 0.0004) break;
        t += clamp(d * 0.85, 0.0005, 0.15);
        if (t > 1.2) break;
    }
    return t;
}

vec3 shadeBackground(vec3 ro, vec3 rd, float sx, int mode) {
    vec2 h = traceScene(ro, rd, FAR);
    if (h.y < 0.0) {
        return studioEnv(rd, 0.45, mode) * 0.55;
    }
    vec3 p = ro + rd * h.x;
    vec3 n = calcNormal(p);
    if (h.y == 1.0) {
        return studioEnv(reflect(rd, n), 0.12, mode) * 0.6;
    }
    return shadeOpaque(p, n, rd, h.y, sx, mode);
}

vec3 shadeAxiconGlass(vec3 p, vec3 n, vec3 rd, float sx, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);

    float cosI = clamp(dot(-rd, n), 0.0, 1.0);
    float f0 = sq((IOR_GLASS - 1.0) / (IOR_GLASS + 1.0));
    float fresnel = f0 + (1.0 - f0) * pow(1.0 - cosI, 5.0);

    // Refract into fused silica
    vec3 vIn = refract(rd, n, 1.0 / IOR_GLASS);
    vec3 oIn = p - n * 0.0025;
    float distIn = traverseGlass(oIn, vIn);
    vec3 pExit = oIn + vIn * distIn;
    vec3 nExit = calcGlassNormal(pExit);
    vec3 vOut = refract(vIn, -nExit, IOR_GLASS);

    // Handle up to 2 total internal reflections (very characteristic of conical axicon walls!)
    float totalPath = distIn;
    for (int b = 0; b < 2; b++) {
        if (dot(vOut, vOut) > 0.05) break;
        vIn = reflect(vIn, nExit);
        oIn = pExit - nExit * 0.0025;
        float stepD = traverseGlass(oIn, vIn);
        totalPath += stepD;
        pExit = oIn + vIn * stepD;
        nExit = calcGlassNormal(pExit);
        vOut = refract(vIn, -nExit, IOR_GLASS);
    }

    vec3 transCol;
    if (dot(vOut, vOut) < 0.05) {
        transCol = studioEnv(reflect(vIn, -nExit), 0.10, mode) * 0.72;
    } else {
        transCol = shadeBackground(pExit + nExit * 0.005, vOut, sx, mode);
    }

    // Subtle optical crown/fused-silica extinction tint (barely perceptible cool blue-green edge tint)
    vec3 glassTint = (mode == 1) ? vec3(0.28) : vec3(0.45, 0.14, 0.18);
    transCol *= exp(-glassTint * totalPath);

    // Smooth internal Rayleigh scattering along the refracted path inside fused silica (zero dotted rim artifacts!)
    float intBeam = 0.0;
    for (int j = 0; j < 18; j++) {
        float f = (float(j) + 0.5) / 18.0;
        vec3 sp = mix(p, pExit, f);
        float spRho = length(sp.yz - vec2(AXIS_Y, 0.0));
        intBeam += exp(-2.0 * sq(spRho / BEAM_W0));
    }
    intBeam *= (distIn / 18.0);
    vec3 laserCol = (mode == 1) ? vec3(0.24) : vec3(0.06, 0.96, 0.84);
    float glowGain = (mode == 1) ? 0.28 : 2.10;
    transCol += laserCol * intBeam * glowGain;

    // Smooth conical apex exit caustic glow (clean radial Gaussian without hard step ringing)
    vec2 yzCone = p.yz - vec2(AXIS_Y, 0.0);
    float coneExitGlow = exp(-2.0 * sq(length(yzCone) / (BEAM_W0 * 1.18))) * smoothstep(AX_BASE_X - 0.02, AX_APEX_X - 0.01, p.x);
    transCol += laserCol * coneExitGlow * ((mode == 1) ? 0.10 : 0.62);

    // Subtle AR-coating cyan-violet micro-sheen & crisp specular highlights on the polished conical face
    vec3 R = reflect(rd, n);
    vec3 reflCol = studioEnv(R, 0.035, mode) * envGain;
    vec3 H1 = normalize(-rd + keyDir);
    vec3 H2 = normalize(-rd + rimDir);
    float sp1 = pow(max(dot(n, H1), 0.0), 210.0) * 1.55;
    float sp2 = pow(max(dot(n, H2), 0.0), 110.0) * 0.80;
    vec3 arTint = (mode == 1) ? vec3(1.0) : mix(vec3(0.86, 0.98, 0.95), vec3(1.0), fresnel);
    reflCol = reflCol * arTint + keyCol * sp1 + rimCol * sp2;

    vec3 col = mix(transCol, reflCol, clamp(fresnel * 1.05 + 0.03, 0.04, 0.86));
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Analytical Ray-Box Bound + Volumetric Conical Beam March
// -----------------------------------------------------------------------------
vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + vec3(1e-7));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tmin = min(t0, t1);
    vec3 tmax = max(t0, t1);
    float tNear = max(max(tmin.x, tmin.y), tmin.z);
    float tFar = min(min(tmax.x, tmax.y), tmax.z);
    return vec2(tNear, tFar);
}

vec3 marchBeamVolume(vec3 ro, vec3 rd, float tSolid, float sx, int mode) {
    vec3 bMin = vec3(-1.02, AXIS_Y - 0.56, -0.56);
    vec3 bMax = vec3(sx + 0.02, AXIS_Y + 0.56, 0.56);
    vec2 boxT = intersectBox(ro, rd, bMin, bMax);
    float tStart = max(boxT.x, 0.02);
    float tEnd = min(boxT.y, tSolid);
    if (tEnd <= tStart) return vec3(0.0);

    const int STEPS = 64;
    float dt = (tEnd - tStart) / float(STEPS);
    float accum = 0.0;
    float accumHot = 0.0;

    for (int i = 0; i < STEPS; i++) {
        float t = tStart + (float(i) + 0.5) * dt;
        vec3 p = ro + rd * t;
        // Skip interior of glass (already integrated with refracted paths)
        if (sdAxiconGlass(p) < 0.002) continue;
        float dens = evalAxiconField(p, sx);
        if (dens > 0.001) {
            accum += dens * dt;
            accumHot += max(dens - 0.95, 0.0) * dt;
        }
    }

    vec3 laserCol = (mode == 1) ? vec3(0.28) : vec3(0.04, 0.95, 0.82);
    vec3 hotCol = (mode == 1) ? vec3(0.36) : vec3(0.72, 1.0, 0.97);
    float gain = (mode == 1) ? 0.16 : 0.78;
    return (laserCol * accum + hotCol * accumHot * 0.55) * gain;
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
// Camera & Pixel Render
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(1.0, min(uResolution.y, uResolution.x * 0.75));
    float sx = getScreenX();

    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // Macro close-up: framing the conical fused-silica axicon apex, knurled ring, refracted cone skirt, and Bessel focal waist
        ro = vec3(0.38, 0.98, 1.24);
        ta = vec3(-0.34, 0.63, -0.02);
        focal = 2.45;
    } else {
        // Hero 3/4 optical bench view: full collimator -> axicon -> Bessel line waist -> hollow cone -> glowing ring on target card
        ro = vec3(-0.28, 1.54, 3.16);
        ta = vec3(-0.08, 0.54, 0.0);
        focal = 2.42;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.042, 0.054, 0.068), vec3(0.088, 0.112, 0.138), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));
    vec3 col;
    float tSolid = hit.x;

    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeAxiconGlass(p, n, rd, sx, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, sx, uLightMode);
        }
        // Smooth studio sweep fog so distant bench dissolves cleanly into the backdrop with zero harsh horizon
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.042 * max(hit.x - 2.6, 0.0) * max(hit.x - 2.6, 0.0));
            col = mix(col, bg, clamp(fog, 0.0, 0.96));
        }
    }

    // Add volumetric beam scattering clamped strictly to tSolid
    col += marchBeamVolume(ro, rd, tSolid, sx, uLightMode);

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    // 2x rotated-grid supersampling for razor-sharp glass rims and reticle lines
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    // Gentle exposure & ACES filmic curve
    vec3 mapped = acesFilm(linear * 1.05);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
