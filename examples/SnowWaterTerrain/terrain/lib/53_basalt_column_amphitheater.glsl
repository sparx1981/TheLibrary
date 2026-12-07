#version 300 es
// Credits:
// Hash without Sine adapted from David Hoskins (MIT, https://www.shadertoy.com/view/4djSRW).
// Exact Voronoi border distance, polynomial smin, and tetrahedral SDF normals adapted from Inigo Quilez (MIT, https://iquilezles.org/).
// ACES fitted RRT/ODT transform by Stephen Hill, Baking Lab (MIT, https://github.com/TheRealMJP/BakingLab).
// Columnar basalt amphitheater SDF, exact neighbor-prism Voronoi extruder, coherent cross-joint cleavage planes,
// angular talus scree aprons, and diagnostics are original derivations.
precision highp float;
precision highp int;

// Bare columnar basalt amphitheater with irregular polygonal cooling-joint prisms,
// coherent broken cross-joint faces, angular talus aprons, and rugged stepped volcanic mesas.
// World coordinates in metres; +Y up. See terrain/README.md.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless atmospheric loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = dry volcanic basalt; > 0.5 = post-rain wet basalt sheen
uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Macro close-up of fractured prism heads & talus
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse amphitheater view
uniform int uLight;       // 0 = Default sun, 1 = High clear sun, 2 = Low raking alternate sun
uniform int uDebug;       // 0 = Beauty, 1 = Cell IDs + joint network + fracture relief, 2 = Landform/representation map
uniform float uSlide;     // lateral camera translation in metres
uniform bool uReference;  // finer primary traversal & near-field fracture precision
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR  = 540.0;
const float HAZE = 360.0;

// Curated survey cameras (world metres, +Y up)
const vec3 EYE     = vec3(-15.0,  9.2, -23.5);
const vec3 LOOK    = vec3(  4.5, 10.2,  26.0);
// Close / Macro frames crisp fractured foreground hexagonal prism heads, vertical striae & sunlit colonnade wall!
const vec3 CLOSE   = vec3( -9.8,  7.4, -15.6);
const vec3 CLOOK   = vec3(  2.5,  6.2,   6.0);
const vec3 REVERSE = vec3( 14.5, 22.0,  45.5);
const vec3 RLOOK   = vec3( -6.5,  4.8, -11.0);

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }
float band(float a, float b, float x) { return smoothstep(a, b, x); }

// Polynomial smooth minimum (Inigo Quilez, MIT)
float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - 0.25 * h * h * k;
}

// Hash without Sine (David Hoskins, MIT)
float hash12(vec2 p) {
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.x + a.y) * a.z);
}

vec2 hash22(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  vec2 u = f * f * (3.0 - 2.0 * f);
  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));
  return a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y;
}

const mat2 R2 = mat2(0.8, 0.6, -0.6, 0.8);

float fbm3(vec2 p) {
  float s = 0.56 * vnoise(p);
  p = R2 * p * 2.04 + vec2(13.7, -9.2);
  s += 0.28 * vnoise(p);
  p = R2 * p * 2.07 + vec2(-5.3, 11.4);
  s += 0.16 * vnoise(p);
  return s;
}

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R2 * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R2 * p * 2.06 + vec2(-6.4, 14.9);
  s += 0.14 * vnoise(p);
  p = R2 * p * 2.04 + vec2(9.2, -12.7);
  s += 0.08 * vnoise(p);
  return s;
}

float ridge(vec2 p) {
  float s = 2.0 * fbm3(p) - 1.0;
  return 1.0 - sqrt(s * s + 0.004);
}

// ============================================================================
// Macro Volcanic Amphitheater Geometry (metres)
// ============================================================================
const vec2 AMP_CENTER = vec2(2.0, 3.0);
const float COL_PITCH = 1.32;

float amphRimRadius(vec2 xz, float ang) {
  float breach = exp(-sq((ang - 0.14) / 0.28)) * 8.5;
  float wingLeft = exp(-sq((ang + 1.05) / 0.52)) * 5.0;
  float wingRight = exp(-sq((ang - 1.02) / 0.48)) * 4.5;
  return 31.0 + breach - wingLeft - wingRight
       + 3.8 * sin(ang * 3.0 + 0.4) + 2.2 * cos(ang * 5.0 - 0.7)
       + 4.5 * (fbm3(xz * 0.025) - 0.5);
}

float amphitheaterMacro(vec2 xz) {
  vec2 d = xz - AMP_CENTER;
  float r = length(d);
  float ang = atan(d.x, d.y);
  float rimR = amphRimRadius(xz, ang);

  float amphMask = 1.0 - band(1.52, 2.30, abs(ang));

  float s = r - rimR;
  float lowerBench = band(-10.0, -2.0, s) * 7.2;
  float mainWall   = band(-3.2,  5.5, s) * 16.5;
  float upperTier  = band( 8.5, 20.0, s) * 6.5;

  // Asymmetric foreground broken basalt causeway terrace + right colonnade buttress
  vec2 fgLeft = xz - vec2(-11.5, -9.0);
  float fgProm = (1.0 - band(3.5, 13.5, length(fgLeft * vec2(0.82, 1.05)))) * 5.2;
  vec2 fgRight = xz - vec2(13.5, -5.0);
  float fgButtress = (1.0 - band(2.8, 13.0, length(fgRight * vec2(0.90, 1.05)))) * 7.8;

  // Rugged Icelandic trap-basalt horizon ridges (recessed below amphitheater rim on right, craggy stepped skyline!)
  float farMask = band(68.0, 155.0, r);
  float rawM = fbm4(xz * 0.0095 + vec2(4.8, -1.5));
  float crag1 = ridge(xz * 0.022 - vec2(1.8, 4.7));
  float crag2 = ridge(xz * 0.048 + vec2(5.1, -3.2));
  float crag3 = ridge(xz * 0.095 - vec2(7.4, 2.1));
  float rawHeight = 32.0 * band(0.28, 0.78, rawM) + 18.0 * crag1 * band(0.22, 0.68, rawM)
                  + 7.5 * crag2 + 3.0 * crag3;
  float trapStep = 8.0;
  float trapH = floor(rawHeight / trapStep) * trapStep
              + trapStep * band(0.14, 0.44, fract(rawHeight / trapStep));
  float farMesa = farMask * mix(rawHeight, trapH, 0.66);

  float valleyFloor = -0.30 + 1.05 * fbm3(xz * 0.048) + 0.30 * sin(xz.x * 0.07 + xz.y * 0.05);
  float colEnvelope = amphMask * (lowerBench + mainWall + upperTier) + max(fgProm, fgButtress);
  return max(valleyFloor + colEnvelope, valleyFloor + farMesa * (0.42 + 0.58 * amphMask));
}

// Faceted angular basalt talus blocks (flat-topped shattered prism slabs)
float angularTalusBlocks(vec2 xz) {
  vec2 q = xz * 0.78;
  vec2 b = floor(q);
  float md = 8.0;
  vec2 mr = vec2(0.0);
  vec2 bestId = b;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      vec2 jit = hash22(id + vec2(19.3, -7.1));
      vec2 r = id + 0.14 + 0.72 * jit - q;
      float d2 = dot(r, r);
      if (d2 < md) {
        md = d2;
        mr = r;
        bestId = id;
      }
    }
  }
  float dEdge = 8.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = b + vec2(float(i), float(j));
      if (abs(id.x - bestId.x) < 0.5 && abs(id.y - bestId.y) < 0.5) continue;
      vec2 jit = hash22(id + vec2(19.3, -7.1));
      vec2 r = id + 0.14 + 0.72 * jit - q;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-6) {
        dEdge = min(dEdge, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
      }
    }
  }
  vec2 seed = hash22(bestId + vec2(43.7, 11.2));
  float slabMask = band(0.02, 0.14, dEdge);
  float tilt = dot(mr, (seed - 0.5) * 0.55);
  float slabH = (0.14 + 0.34 * seed.x + tilt) * slabMask;
  float gravel = 0.11 * ridge(xz * 1.9 + vec2(4.1, -2.8)) + 0.06 * (fbm3(xz * 4.5) - 0.5);
  return slabH + gravel;
}

float talusHeight(vec2 xz, out float talusWeight) {
  vec2 d = xz - AMP_CENTER;
  float r = length(d);
  float ang = atan(d.x, d.y);
  float rimR = amphRimRadius(xz, ang);
  float amphMask = 1.0 - band(1.48, 2.22, abs(ang));

  float s = r - rimR;
  float linearSlope = clamp((s + 16.5) / 17.5, 0.0, 1.0);
  float chuteCones = 0.78 + 0.42 * fbm3(vec2(ang * 5.8, r * 0.04));
  float chuteRibs = 0.45 * ridge(vec2(ang * 14.0, r * 0.08));
  float baseFloor = -0.30 + 1.05 * fbm3(xz * 0.048) + 0.30 * sin(xz.x * 0.07 + xz.y * 0.05);

  float fanMask = band(-17.5, -10.5, s) * (1.0 - band(2.0, 10.5, s));
  float apronH = baseFloor + amphMask * (pow(max(linearSlope, 1e-6), 1.15) * 10.2 * chuteCones + fanMask * chuteRibs);

  float basinFloorMask = 1.0 - band(14.0, 22.0, r);
  float fgScree = (1.0 - band(5.0, 15.0, length((xz - vec2(-4.5, -4.0)) * vec2(0.85, 1.1))))
                * band(0.32, 0.74, fbm3(xz * 0.16 + 4.1)) * 1.15;

  talusWeight = sat(amphMask * fanMask * 1.30 + fgScree * 0.65 + basinFloorMask * 0.55);
  float blocks = (talusWeight > 0.04) ? angularTalusBlocks(xz) : 0.0;
  return apronH + fgScree + talusWeight * blocks;
}

vec4 columnSpec(vec2 cellId, vec2 cellWorldXZ) {
  float macroH = amphitheaterMacro(cellWorldXZ);
  vec2 rnd = hash22(cellId + vec2(7.13, 29.41));
  float rnd3 = hash12(cellId * 1.37 + vec2(53.2, -11.8));

  float slumpZone = fbm3(cellWorldXZ * 0.062 + vec2(4.2, -3.1));
  float tierStep = 1.75;
  float quantized = floor((macroH + (rnd.x - 0.5) * 2.8 + (slumpZone - 0.5) * 2.4) / tierStep) * tierStep;

  float colExposure = band(1.0, 7.0, macroH);
  float h = mix(macroH, quantized + (rnd.y - 0.35) * 1.65, 0.72 * colExposure);

  vec2 inward = normalize(AMP_CENTER - cellWorldXZ + vec2(0.001));
  vec2 randTilt = (hash22(cellId + 91.7) - 0.5) * 0.28;
  vec2 tilt = inward * (0.11 + 0.11 * slumpZone) + randTilt;

  float bowl = (rnd3 - 0.48) * 0.14;
  return vec4(h, tilt.x, tilt.y, bowl);
}

vec2 toColLattice(vec2 xz) {
  vec2 warp = 0.40 * vec2(
    sin(xz.y * 0.055 + 0.4) + 0.45 * sin(xz.x * 0.095 - 0.8),
    cos(xz.x * 0.052 - 0.3) + 0.45 * sin(xz.y * 0.088 + 1.1)
  );
  return (xz + warp) / COL_PITCH;
}

vec2 fromColLatticeApprox(vec2 lp, vec2 refXZ) {
  vec2 warp = 0.40 * vec2(
    sin(refXZ.y * 0.055 + 0.4) + 0.45 * sin(refXZ.x * 0.095 - 0.8),
    cos(refXZ.x * 0.052 - 0.3) + 0.45 * sin(refXZ.y * 0.088 + 1.1)
  );
  return lp * COL_PITCH - warp;
}

vec2 cellSite(vec2 cellId) {
  vec2 j = hash22(cellId);
  float hexRow = mod(cellId.y, 2.0) * 0.46 - 0.23;
  return cellId + vec2(hexRow, 0.0) + 0.23 + 0.54 * j;
}

// Coherent broken cross-joint top cleavage plane for any cell
float columnTopPlane(vec2 pXZ, vec2 centerXZ, vec2 cellId, vec4 spec) {
  vec2 loc = pXZ - centerXZ;
  float r2 = dot(loc, loc);
  float stepDir = dot(loc, normalize(spec.yz + vec2(0.01)));
  float stepLedge = 0.024 * band(-0.18, 0.18, stepDir - 0.10 * (hash12(cellId + 19.0) - 0.5));
  return spec.x + dot(loc, spec.yz) + spec.w * r2 + stepLedge;
}

// ============================================================================
// Exact 3D Extruded Polygonal Basalt Prism + Angular Talus SDF
// Uses exact neighbor top-plane evaluation (ZERO ghost-box inflation or overlap!)
// ============================================================================
struct HitInfo {
  vec2 cellId;
  float edgeDist;
  float colTopH;
  float fractureVal;
  float isTalus;
  float isFar;
};

float mapScene(vec3 p, bool needMeta, out HitInfo info) {
  info.cellId = vec2(0.0);
  info.edgeDist = 1.0;
  info.colTopH = 0.0;
  info.fractureVal = 0.0;
  info.isTalus = 0.0;
  info.isFar = 0.0;

  float distOrigin = length(p.xz - AMP_CENTER);
  float talusW = 0.0;
  float dTalus = (p.y - talusHeight(p.xz, talusW)) * 0.78;

  // Far rugged stepped volcanic plateau ridges (> 78m)
  if (distOrigin > 78.0) {
    float farH = amphitheaterMacro(p.xz) + 1.65 * ridge(p.xz * 0.062);
    float dFar = (p.y - farH) * 0.62;
    if (dTalus < dFar) {
      info.isTalus = 1.0;
      return dTalus;
    }
    info.isFar = 1.0;
    return dFar;
  }

  vec2 lp = toColLattice(p.xz);
  vec2 baseCell = floor(lp);

  // Pass 1: nearest Voronoi cooling-column center
  float md = 1e9;
  vec2 mr = vec2(0.0);
  vec2 bestId = baseCell;
  vec2 bestSite = baseCell;

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = baseCell + vec2(float(i), float(j));
      vec2 s = cellSite(id);
      vec2 r = s - lp;
      float d2 = dot(r, r);
      if (d2 < md) {
        md = d2;
        mr = r;
        bestId = id;
        bestSite = s;
      }
    }
  }

  vec2 centerXZ = fromColLatticeApprox(bestSite, bestSite * COL_PITCH);
  vec4 spec0 = columnSpec(bestId, centerXZ);
  float topPlane = columnTopPlane(p.xz, centerXZ, bestId, spec0);

  // Crisp horizontal cross-joint fracture seams & chisel-mark striae along vertical basalt prism shafts
  float cellPhase = hash12(bestId + 12.3) * TAU;
  float crossJointY = fract((p.y + hash12(bestId + 5.7) * 1.75) / 1.75) - 0.5;
  float crossGroove = 0.022 * exp(-sq(crossJointY / 0.065)); // incised horizontal cross-joint ring!
  float striae = 0.010 * sin(p.y * 5.4 + cellPhase) + 0.005 * sin(p.y * 12.0 - cellPhase * 1.4) + crossGroove;

  // Pass 2: exact Voronoi polygonal border distance (Quilez) + conservative neighbor prism distance
  float dBorder = 1e9;
  float dNeighborMin = 1e9;
  // Smooth distance-stable cooling-joint gap (crisp near, never sub-pixel sliver-aliasing in midground!)
  float jointHalfW = 0.034 + 0.016 * band(-1.0, 0.15, p.y - spec0.x);
  float bevelR = 0.044;

  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 id = baseCell + vec2(float(i), float(j));
      if (abs(id.x - bestId.x) < 0.5 && abs(id.y - bestId.y) < 0.5) continue;
      vec2 s = cellSite(id);
      vec2 r = s - lp;
      vec2 dr = r - mr;
      float dr2 = dot(dr, dr);
      if (dr2 > 1e-6) {
        float dPlane = 0.5 * (dot(r, r) - md) * inversesqrt(dr2) * COL_PITCH;
        dBorder = min(dBorder, dPlane);

        vec2 nXZ = fromColLatticeApprox(s, s * COL_PITCH);
        vec4 nSpec = columnSpec(id, nXZ);
        // Conservative exact neighbor prism distance (includes bevel margin so grazing rays never clip vertical edges!)
        float nTop = columnTopPlane(p.xz, nXZ, id, nSpec);
        vec2 qN = vec2(max(dPlane + jointHalfW, 0.0), max(p.y - nTop, 0.0));
        dNeighborMin = min(dNeighborMin, length(qN));
      }
    }
  }

  float dPrism2D = (jointHalfW + striae) - dBorder;
  float dTop = p.y - topPlane;
  vec2 q0 = vec2(dPrism2D + bevelR, dTop + bevelR);
  float dThisCol = length(max(q0, 0.0)) + min(max(q0.x, q0.y), 0.0) - bevelR;

  float dCols = min(dThisCol, dNeighborMin);

  if (distOrigin > 64.0) {
    float farH = amphitheaterMacro(p.xz) + 1.65 * ridge(p.xz * 0.062);
    float dFar = (p.y - farH) * 0.62;
    float blend = band(64.0, 78.0, distOrigin);
    dCols = mix(dCols, dFar, blend);
    info.isFar = blend;
  }

  float dFinal = min(dCols, dTalus);

  if (needMeta) {
    info.cellId = bestId;
    info.edgeDist = dBorder;
    info.colTopH = topPlane;
    info.fractureVal = sat(0.45 + 8.0 * striae + 0.72 * length(spec0.yz) + 1.6 * abs(spec0.w));
    info.isTalus = (dTalus < dCols + 0.02) ? 1.0 : 0.0;
  }
  return dFinal;
}

float mapDist(vec3 p) {
  HitInfo dummy;
  return mapScene(p, false, dummy);
}

// Unit-sign tetrahedral SDF normal (Inigo Quilez, MIT; prompt.md H.2)
vec3 calcNormal(vec3 p, float eps) {
  const vec2 k = vec2(1.0, -1.0);
  return normalize(
    k.xyy * mapDist(p + k.xyy * eps) +
    k.yyx * mapDist(p + k.yyx * eps) +
    k.yxy * mapDist(p + k.yxy * eps) +
    k.xxx * mapDist(p + k.xxx * eps)
  );
}

// ============================================================================
// Seamless 3.0s Periodic Atmospheric Sky & Highland Clouds
// ============================================================================
vec3 skyColor(vec3 v, vec3 sun, float phase, bool neutral) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);

  vec3 zenith  = vec3(0.070, 0.195, 0.46);
  vec3 horizon = mix(vec3(0.54, 0.65, 0.76), vec3(0.92, 0.74, 0.54), pow(max(s, 1e-6), 2.8));
  vec3 col = mix(horizon, zenith, pow(max(sat(y), 1e-6), 0.48));
  col += vec3(0.40, 0.25, 0.12) * pow(max(s, 1e-6), 6.0) * (1.0 - 0.55 * sat(y));

  float ang = TAU * phase;
  vec2 drift = vec2(cos(ang), sin(ang)) * 0.42;
  vec2 q = v.xz / (y + 0.068);
  q = R2 * q * vec2(0.65, 1.35) + vec2(14.0, -6.0) + drift;
  float c0 = fbm4(q * 0.68);
  float c1 = fbm3(q * 2.15 - drift * 1.4);
  float cloud = 0.68 * c0 + 0.32 * c1;
  float vapor = band(0.43, 0.72, cloud) * band(0.012, 0.16, y);

  vec3 cDark = mix(vec3(0.32, 0.40, 0.50), vec3(0.58, 0.55, 0.54), pow(max(s, 1e-6), 2.5));
  vec3 cLit  = vec3(1.14, 1.04, 0.90);
  float litMask = band(0.44, 0.70, cloud) * (0.48 + 0.52 * pow(max(s, 1e-6), 2.0));
  col = mix(col, mix(cDark, cLit, litMask), vapor * 0.86);

  float sunGain = neutral ? 0.18 : 1.0;
  col += sunGain * (vec3(0.44, 0.30, 0.14) * pow(max(s, 1e-6), 24.0)
                  + vec3(1.25, 1.06, 0.78) * band(0.9993, 0.99992, s));
  return col;
}

float cloudDapple(vec2 xz, float phase) {
  float ang = TAU * phase;
  vec2 p = xz * 0.022 + vec2(cos(ang) * 0.55, sin(ang) * 0.38);
  float c = fbm3(p) * 0.65 + 0.35 * sin(xz.x * 0.035 + cos(ang) * 1.2 + xz.y * 0.024);
  return 0.78 + 0.30 * band(0.28, 0.78, c);
}

vec3 cellPalette(vec2 id) {
  float h = hash12(id + vec2(3.7, 11.3));
  float h2 = hash12(id * 1.9 + vec2(-8.1, 4.9));
  vec3 a = vec3(0.52, 0.50, 0.52);
  vec3 b = vec3(0.40, 0.38, 0.36);
  vec3 c = vec3(1.0, 1.0, 1.0);
  vec3 d = vec3(0.05, 0.33, 0.67);
  return (a + b * cos(TAU * (c * h + d))) * (0.76 + 0.36 * h2);
}

// ACES fitted transform (Stephen Hill, Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(
    0.59719, 0.07600, 0.02840,
    0.35458, 0.90834, 0.13383,
    0.04823, 0.01566, 0.83777
  );
  const mat3 m2 = mat3(
     1.60475, -0.10208, -0.00327,
    -0.53108,  1.10813, -0.07276,
    -0.07367, -0.00605,  1.07602
  );
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

void main() {
  float phase = fract(uTime / 3.0);
  float ang = TAU * phase;

  vec3 eye = EYE, look = LOOK;
  if (uView == 1 || (uView == 0 && uCamMode == 1)) {
    eye = CLOSE;
    look = CLOOK;
  } else if (uView == 2) {
    eye = REVERSE;
    look = RLOOK;
  }
  if (length(uEye - uTarget) > 0.001) {
    eye = uEye;
    look = uTarget;
  }

  vec3 fwd = normalize(look - eye);
  vec3 right = normalize(cross(abs(fwd.y) > 0.999 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0), fwd));
  vec3 up = cross(fwd, right);
  eye += uSlide * right;

  vec2 uv = (2.0 * gl_FragCoord.xy - uResolution) / max(1.0, uResolution.y);
  float fovScale = (uCamMode == 1 && uView == 0) ? 0.45 : 0.56;
  vec3 rd = normalize(fwd + fovScale * (uv.x * right + uv.y * up));

  int lightMode = uLightMode;
  bool neutral = (lightMode == 1);
  vec3 sun;
  if (lightMode == 2) {
    sun = normalize(vec3(0.92, 0.19, -0.34));
  } else if (lightMode == 3) {
    sun = normalize(vec3(0.24, 0.28, 0.93));
  } else if (lightMode == 1) {
    sun = normalize(vec3(-0.72, 0.48, -0.50));
  } else {
    if (uLight == 1)      sun = normalize(vec3(-0.32, 0.82, -0.48));
    else if (uLight == 2) sun = normalize(vec3(0.90, 0.21, -0.38));
    else                  sun = normalize(vec3(-0.80, 0.40, -0.44) + vec3(0.055 * sin(ang), 0.022 * (1.0 - cos(ang)), 0.035 * (1.0 - cos(ang))));
  }

  float t = 0.0;
  float lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 84.0;
  if (eye.y > ceiling && rd.y >= 0.0) {
    t = FAR + 1.0;
  } else if (eye.y > ceiling && rd.y < 0.0) {
    t = (ceiling - eye.y) / rd.y;
  }

  int maxSteps = uReference ? 280 : 225;
  float stepMul = uReference ? 0.44 : 0.54;

  for (int i = 0; i < 280; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.2 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float d = mapDist(p);
    float hitEps = max(0.0022, t * (uReference ? 0.00034 : 0.00058));
    if (d <= hitEps || (i == maxSteps - 1 && d < 0.22)) {
      if (d < 0.0) {
        float a = lo, b = t;
        for (int k = 0; k < 5; k++) {
          float m = 0.5 * (a + b);
          if (mapDist(eye + m * rd) > 0.0) a = m;
          else b = m;
        }
        t = b;
      }
      hit = true;
      break;
    }
    lo = t;
    float minStep = 0.35 * hitEps;
    t += max(minStep, min(d * stepMul, max(0.26, t * 0.068)));
  }

  vec3 color = skyColor(rd, sun, phase, neutral);

  if (hit) {
    vec3 p = eye + t * rd;
    float footprint = max(0.0003, t / max(1.0, uResolution.y));
    HitInfo info;
    mapScene(p, true, info);

    float normEps = max(0.005, footprint * (uReference ? 0.60 : 0.95));
    vec3 N = calcNormal(p, normEps);

    float isTopFace = band(0.56, 0.86, N.y) * (1.0 - info.isTalus) * (1.0 - info.isFar);

    // Nyquist-filtered basalt cleavage & crystalline volcanic micro-grain normal perturbation
    float fade1 = 1.0 - band(0.05, 0.42, footprint);
    float fade2 = 1.0 - band(0.015, 0.14, footprint);
    vec2 gPos = p.xz * 3.1 + vec2(p.y * 1.65, -p.y * 1.15);
    float g0 = fbm3(gPos);
    float gx = fbm3(gPos + vec2(0.06, 0.0)) - g0;
    float gz = fbm3(gPos + vec2(0.0, 0.06)) - g0;
    // Fine basaltic cleavage facets + hackle micro-texture on broken tops & vertical prism walls
    float grainScale = mix(0.24, 0.38, info.isTalus) * fade1;
    N = normalize(N + vec3(gx, 0.0, gz) * grainScale);

    float cellTone = hash12(info.cellId + vec2(17.4, 5.2));
    float cellWarm = hash12(info.cellId + vec2(-23.1, 41.8));
    float fineGrain = fbm3(p.xz * 7.2 + vec2(p.y * 3.6, 0.0));

    // Fresh fractured dark obsidian-charcoal basalt with rich warm iron-oxide weathering along cooling seams
    vec3 freshBasalt = mix(vec3(0.044, 0.050, 0.062), vec3(0.115, 0.122, 0.130), cellTone * 0.65 + fineGrain * 0.35);
    vec3 warmOxide   = vec3(0.32, 0.158, 0.072);
    vec3 seamPatina  = vec3(0.20, 0.155, 0.105);
    vec3 topDust     = mix(vec3(0.145, 0.152, 0.148), vec3(0.245, 0.22, 0.175), fbm3(p.xz * 0.52));

    // Crisp vertical fracture darkening at cooling joints + subtle horizontal cross-joint seam line!
    float crossSeam = exp(-sq((fract((p.y + hash12(info.cellId + 5.7) * 1.75) / 1.75) - 0.5) / 0.055)) * (1.0 - isTopFace);
    float jointMask = 1.0 - band(0.02, 0.16, info.edgeDist + footprint * 0.5);
    float oxidePatch = band(0.36, 0.74, fbm3(vec2(p.x * 0.18 + p.z * 0.14, p.y * 0.12)))
                     * (0.35 + 0.65 * cellWarm);
    vec3 prismCol = freshBasalt;
    prismCol = mix(prismCol, warmOxide, oxidePatch * 0.44);
    prismCol = mix(prismCol, seamPatina, jointMask * 0.46);
    prismCol *= 0.55 + 0.45 * band(0.01, 0.09, info.edgeDist + footprint * 0.35);
    prismCol *= 1.0 - 0.34 * crossSeam;
    prismCol = mix(prismCol, topDust, isTopFace * 0.58);

    // Subtle olive-ochre volcanic crust lichen on high weathered flat prism crowns
    float crust = band(0.56, 0.82, fbm3(p.xz * 0.72 + 7.2)) * isTopFace * band(3.5, 22.0, p.y);
    prismCol = mix(prismCol, vec3(0.24, 0.22, 0.11), crust * 0.36);

    // Angular dark volcanic talus apron (contrasting dark fractured chunks + warm volcanic ash silt)
    float clastVar = fbm3(p.xz * 1.45 - vec2(3.1, 6.4));
    vec3 talusCol = mix(vec3(0.062, 0.066, 0.074), vec3(0.185, 0.160, 0.130), clastVar);
    float fineSilt = band(0.55, 0.86, N.y) * band(0.32, 0.72, fbm3(p.xz * 0.42));
    talusCol = mix(talusCol, vec3(0.195, 0.165, 0.132), fineSilt * 0.42);

    // Rugged stepped distant volcanic trap-basalt horizon ridges (layered dark lava flows + cold scree)
    float farTrap = band(0.35, 0.72, fract(p.y / 9.5));
    float farCrag = ridge(p.xz * 0.065);
    vec3 farCol = mix(vec3(0.055, 0.062, 0.075), vec3(0.145, 0.140, 0.132), farTrap * 0.65 + farCrag * 0.35);

    vec3 albedo = mix(prismCol, talusCol, info.isTalus);
    albedo = mix(albedo, farCol, info.isFar);
    albedo *= 0.88 + 0.22 * (fineGrain - 0.5) * fade2;

    float wet = sat(uOpen);
    albedo *= mix(1.0, 0.58, wet * (0.55 + 0.45 * band(0.3, 0.85, N.y)));

    // Consistent soft raymarched shadows (prompt.md H.4)
    float vis = 1.0;
    float shT = 0.08;
    vec3 shOrigin = p + N * 0.055;
    float shK = (lightMode == 2) ? 10.5 : 8.0;
    for (int i = 0; i < 42; i++) {
      float h = mapDist(shOrigin + sun * shT);
      if (h <= 0.002) {
        vis = 0.0;
        break;
      }
      vis = min(vis, shK * h / shT);
      if (vis < 0.005 || shT > 75.0) break;
      shT += clamp(h * 0.62, 0.05 + 0.025 * shT, 0.65 + 0.18 * shT);
    }
    vis = sat(vis);

    // 3-tap consistent SDF cavity AO
    float ao = 0.0;
    float aoScale = 1.0;
    for (int i = 1; i <= 3; i++) {
      float distA = 0.18 * float(i) * float(i);
      float da = mapDist(p + N * distA);
      ao += (distA - da) * aoScale;
      aoScale *= 0.52;
    }
    ao = sat(1.0 - ao * 0.72);
    ao *= 0.72 + 0.28 * band(0.0, 0.14, info.edgeDist);

    float dapple = (lightMode == 1) ? 1.0 : cloudDapple(p.xz, phase);
    float nd = max(dot(N, sun), 0.0);
    vec3 sunCol = neutral          ? vec3(1.75)
                : (lightMode == 2) ? vec3(2.85, 1.72, 0.95)
                : (lightMode == 3) ? vec3(2.45, 1.62, 0.98)
                : (uLight == 1)    ? vec3(1.95, 1.88, 1.76)
                                   : vec3(2.55, 1.86, 1.24);
    vec3 skyAmb = neutral ? vec3(0.36) : vec3(0.22, 0.34, 0.55);
    vec3 bounceCol = neutral ? vec3(0.18) : vec3(0.24, 0.19, 0.14);

    vec3 illum = skyAmb * (0.42 + 0.58 * N.y) * ao
               + bounceCol * (0.55 - 0.45 * N.y) * (0.55 + 0.45 * ao)
               + sunCol * nd * vis * dapple;

    vec3 H = normalize(sun - rd);
    float rough = mix(mix(0.64, 0.82, info.isTalus), 0.20, wet);
    float specPow = mix(56.0, 12.0, rough);
    float fres = 0.04 + 0.96 * pow(max(1.0 - max(dot(N, -rd), 0.0), 1e-6), 5.0);
    float spec = pow(max(dot(N, H), 0.0), specPow) * vis * nd * dapple * mix(0.11, 0.92, wet);
    vec3 envSpec = skyColor(reflect(rd, N), sun, phase, neutral) * fres * ao * mix(0.05, 0.48, wet);

    color = albedo * illum + sunCol * spec + envSpec;

    float haze = 1.0 - exp(-t / HAZE);
    float valleyMist = exp(-max(p.y - 1.5, 0.0) * 0.068) * (1.0 - exp(-t / 105.0)) * 0.20;
    vec3 fogCol = mix(vec3(0.48, 0.58, 0.69), skyColor(vec3(rd.x, 0.04, rd.z), sun, phase, neutral) * 0.92, 0.55);
    color = mix(color, fogCol, sat(haze + valleyMist));

    // Diagnostics
    if (uDebug == 1) {
      vec3 idCol = cellPalette(info.cellId);
      float jointLine = 1.0 - band(0.015, 0.065, info.edgeDist);
      float reliefShade = 0.48 + 0.52 * sat(0.35 + 0.65 * dot(N, sun));
      float fracContour = 1.0 - band(0.0, 0.14, abs(fract(p.y * 1.4) - 0.5));
      vec3 colVis = mix(idCol * (0.68 + 0.42 * info.fractureVal), vec3(0.04, 0.05, 0.07), jointLine * 0.85);
      colVis = mix(colVis, vec3(1.0, 0.95, 0.72), fracContour * 0.22 * (1.0 - isTopFace));
      colVis *= (1.0 + 0.20 * isTopFace);
      vec3 talusVis = vec3(0.42, 0.36, 0.32) * (0.65 + 0.35 * fbm3(p.xz * 2.5));
      color = mix(colVis, talusVis, info.isTalus) * reliefShade;
    } else if (uDebug == 2) {
      vec3 shaftC = vec3(0.18, 0.50, 0.86);
      vec3 topC   = vec3(0.95, 0.68, 0.22);
      vec3 talusC = vec3(0.84, 0.30, 0.44);
      vec3 farC   = vec3(0.22, 0.66, 0.56);
      vec3 zone = mix(shaftC, topC, isTopFace);
      zone = mix(zone, talusC, info.isTalus);
      zone = mix(zone, farC, info.isFar);
      float contour = 1.0 - band(0.0, 0.08, abs(fract(p.y * 0.5) - 0.5));
      float shade = 0.45 + 0.55 * sat(dot(N, normalize(vec3(-0.6, 0.7, -0.4))) * 0.5 + 0.5);
      color = mix(zone * shade, vec3(0.96, 0.98, 1.0), contour * 0.35);
    }
  } else if (uDebug == 1 || uDebug == 2) {
    color = vec3(0.08, 0.10, 0.13);
  }

  if (uDebug == 0) {
    color = aces(color * 1.14);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
