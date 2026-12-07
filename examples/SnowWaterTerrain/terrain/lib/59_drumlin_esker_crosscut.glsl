#version 300 es
// Credits:
// Hash functions adapted from David Hoskins, Hash without Sine (MIT), https://www.shadertoy.com/view/4djSRW
// ACES fitted transform by Stephen Hill, Baking Lab (MIT), https://github.com/TheRealMJP/BakingLab/blob/master/BakingLab/ACES.hlsl
// Polynomial smooth minimum adapted from Inigo Quilez (MIT), https://iquilezles.org/articles/smin/
// Geomorphological formulation (elongated stoss-lee drumlin swarm, discordant sharp-crested
// ice-contact esker with downslope gravel rills, lateral braided spill fans, kettle meltwater
// ponds, and DDA-traversed rooted boreal stands) is original.
precision highp float;
precision highp int;

// Sinuous ice-contact esker cutting obliquely across streamlined glacial drumlins.
// Exposes distinct sharp-crested gravel spine, beaded nodes, lateral braided spill fans,
// kettle meltwater ponds, rooted boreal spruce/birch vegetation, and ice-flow vs meltwater axes.
// World coordinates in metres; +Y up.
uniform vec2 uResolution;
uniform float uTime;      // elapsed seconds (3.0s seamless loop; hero sampled at t = 1.2)
uniform float uOpen;      // 0.0 = natural landscape; > 0.5 = subtle ice-flow & meltwater axis overlay
uniform int uLightMode;   // 0 = Hero, 1 = Strict Neutral Grayscale, 2 = Grazing, 3 = Backlit
uniform int uCamMode;     // 0 = Hero framing, 1 = Close-up on esker crest, spill fan & drumlin contact
uniform int uView;        // 0 = Hero, 1 = Close, 2 = Reverse
uniform int uLight;       // 0 = Default hero sun, 1 = High daylight, 2 = Grazing, 3 = Backlit
uniform int uDebug;       // 0 = Beauty, 1 = Ice-flow vs meltwater axes, 2 = Landform/placement/representation
uniform float uSlide;     // lateral camera translation in metres
uniform int uReference;   // 0 = Real-time traversal, 1 = Higher precision traversal & micro-detail
uniform vec3 uEye, uTarget;
out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const float FAR     = 2950.0;
const float SLOPE   = 2.65;
const float HAZE    = 2850.0;
const float WATER_Y = 2.45;

// Pleistocene ice-sheet flow axis (~42 deg east of +Z: sweeping clearly from lower-left to upper-right)
const vec2 ICE_DIR  = vec2(0.669131, 0.743145);
const vec2 ICE_PERP = vec2(-0.743145, 0.669131);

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
  vec3 a = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
  a += dot(a, a.yzx + 33.33);
  return fract((a.xx + a.yz) * a.zy);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), f.x),
             mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), f.x), f.y);
}

const mat2 R = mat2(0.8, 0.6, -0.6, 0.8);

float fbm4(vec2 p) {
  float s = 0.52 * vnoise(p);
  p = R * p * 2.03 + vec2(17.1, -8.3);
  s += 0.26 * vnoise(p);
  p = R * p * 2.04 + vec2(-11.4, 9.2);
  s += 0.14 * vnoise(p);
  p = R * p * 2.02 + vec2(5.7, 13.6);
  s += 0.08 * vnoise(p);
  return s;
}

float fbm3(vec2 p) {
  float s = 0.58 * vnoise(p);
  p = R * p * 2.05 + vec2(11.3, -4.9);
  s += 0.28 * vnoise(p);
  p = R * p * 2.03 + vec2(-7.2, 8.1);
  s += 0.14 * vnoise(p);
  return s;
}

float ridge(vec2 p) {
  float v = 2.0 * fbm4(p) - 1.0;
  return 1.0 - sqrt(v * v + 0.004);
}

vec3 voronoi2(vec2 p) {
  vec2 b = floor(p);
  float d1 = 8.0, d2 = 9.0, idh = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 g = b + vec2(float(i), float(j));
      vec2 h = hash22(g);
      vec2 v = g + 0.14 + 0.72 * h - p;
      float d = dot(v, v);
      if (d < d1) {
        d2 = d1;
        d1 = d;
        idh = h.x;
      } else {
        d2 = min(d2, d);
      }
    }
  }
  return vec3(sqrt(d1), sqrt(d2) - sqrt(d1), idh);
}

// --- Sinuous Ice-Contact Esker Centerline (Meltwater Axis cutting obliquely ~68 deg across ice flow) ---
float eskerCenterX(float z) {
  return -0.24 * z
       + 24.0 * sin(0.0145 * z + 0.35)
       + 9.5  * sin(0.036  * z - 0.85)
       + 3.2  * sin(0.078  * z + 1.15);
}

float eskerCenterDX(float z) {
  return -0.24
       + 24.0 * 0.0145 * cos(0.0145 * z + 0.35)
       + 9.5  * 0.036  * cos(0.036  * z - 0.85)
       + 3.2  * 0.078  * cos(0.078  * z + 1.15);
}

float eskerCenterDDX(float z) {
  return -24.0 * 0.0145 * 0.0145 * sin(0.0145 * z + 0.35)
       -  9.5  * 0.036  * 0.036  * sin(0.036  * z - 0.85)
       -  3.2  * 0.078  * 0.078  * sin(0.078  * z + 1.15);
}

struct EskerCoord {
  float n;       // signed perpendicular distance to gravel crest (m)
  float s;       // along-esker projection parameter (m)
  vec2  tang;    // unit meltwater flow tangent
  float width;   // local asymmetric half-width of gravel spine (m)
  float bead;    // beaded subglacial fan node factor [0, 1]
  float asym;    // signed asymmetry factor (-1 steeper ice-contact face, +1 broader apron flank)
};

EskerCoord evalEskerCoord(vec2 p) {
  float z = p.y;
  for (int i = 0; i < 2; i++) {
    float x = eskerCenterX(z);
    float dx = eskerCenterDX(z);
    float f = (x - p.x) * dx + (z - p.y);
    float df = 1.0 + dx * dx;
    z -= clamp(f / df, -24.0, 24.0);
  }
  float xc = eskerCenterX(z);
  float dx = eskerCenterDX(z);
  float ddx = eskerCenterDDX(z);
  vec2 tang = normalize(vec2(dx, 1.0));
  vec2 norm = vec2(tang.y, -tang.x);
  float nDist = dot(p - vec2(xc, z), norm);

  float bead = 0.5 + 0.32 * sin(0.044 * z + 0.55) + 0.18 * sin(0.105 * z - 0.7);
  // Smooth C-infinity asymmetric broad esker width: steeper cut-side (~14-17m), broader apron flank (~22-28m)
  // Using bendSign smoothly (never a hard step!) eliminates any inflection-point cliff discontinuity!
  float bendSign = tanh(ddx * 140.0 + 0.42 * sin(0.021 * z + 0.8));
  float sideT = smoothstep(-8.0, 8.0, nDist * bendSign);
  float wSteep  = 14.0 + 3.6 * bead;
  float wGentle = 23.0 + 5.6 * bead;
  float halfW = mix(wSteep, wGentle, sideT);
  return EskerCoord(nDist, z, tang, halfW, bead, sideT);
}

// Graceful, elongated whaleback stoss-and-lee drumlin kernel (3.8:1 to 4.8:1 streamlined ratio)
float drumlinKernel(vec2 p, vec2 center, float lenStoss, float lenLee, float halfW, float amp, float yaw,
                    inout float stossOut) {
  vec2 d = p - center;
  float cs = cos(yaw), sn = sin(yaw);
  vec2 dir = vec2(ICE_DIR.x * cs - ICE_DIR.y * sn, ICE_DIR.x * sn + ICE_DIR.y * cs);
  vec2 prp = vec2(-dir.y, dir.x);
  float along = dot(d, dir);
  float across = dot(d, prp);
  float L = (along < 0.0) ? lenStoss : lenLee;
  float u = along / L;
  float taper = (along > 0.0) ? (1.0 - 0.42 * sat(u)) : (1.0 - 0.14 * sat(-u));
  float v = across / max(halfW * taper, 1.0);
  float r2 = u * u + v * v;
  if (r2 >= 1.0) return 0.0;
  float prof = 1.0 - r2;
  // Smooth streamlined whaleback profile: fuller blunt stoss, gracefully tapered lee tail
  float shape = (along < 0.0) ? pow(prof, 1.45) : pow(prof, 1.85);
  float h = amp * shape;
  if (along < 0.0 && h > 2.0) {
    stossOut = max(stossOut, band(0.0, -0.50, u) * band(2.0, 8.0, h));
  }
  return h;
}

// Streamlined whaleback drumlin swarm strictly confined to the glaciated lowland plain
float evalDrumlins(vec2 p, float valleyFade, out float stossMask, out float fluting) {
  stossMask = 0.0;
  fluting = 0.0;
  if (valleyFade <= 0.001) return 0.0;

  vec2 ic = vec2(dot(p, ICE_DIR), dot(p, ICE_PERP));
  ic.y += 12.0 * sin(ic.x * 0.0038) + 4.0 * (vnoise(p * 0.006) - 0.5);

  float best = 0.0;
  // Hero foreground & midground elongated whaleback drumlins framing the crosscut clearly
  best = max(best, drumlinKernel(p, vec2(-58.0, -16.0), 42.0, 128.0, 31.0, 13.8,  0.03, stossMask));
  best = max(best, drumlinKernel(p, vec2( 22.0,  62.0), 48.0, 152.0, 35.0, 15.8, -0.02, stossMask));
  best = max(best, drumlinKernel(p, vec2( 96.0, -10.0), 44.0, 138.0, 32.0, 14.2,  0.02, stossMask));
  best = max(best, drumlinKernel(p, vec2(-98.0, 118.0), 50.0, 162.0, 36.0, 16.2, -0.02, stossMask));
  best = max(best, drumlinKernel(p, vec2(108.0, 145.0), 52.0, 168.0, 37.0, 16.5,  0.01, stossMask));
  best = max(best, drumlinKernel(p, vec2( -8.0, 215.0), 54.0, 174.0, 38.0, 17.0, -0.02, stossMask));

  // Infinite staggered drumlin swarm across the valley floor (wider, longer cells -> graceful whalebacks)
  const float CELL_W = 86.0;
  const float CELL_L = 225.0;
  float col0 = floor(ic.y / CELL_W);
  for (int j = -1; j <= 1; j++) {
    float col = col0 + float(j);
    float stagger = hash12(vec2(col, 3.1)) * CELL_L;
    float alongS = ic.x + stagger;
    float row0 = floor(alongS / CELL_L);
    for (int i = -1; i <= 1; i++) {
      vec2 cid = vec2(row0 + float(i), col);
      vec2 jitter = hash22(cid + 19.7);
      float cAlong = (cid.x + 0.22 + 0.56 * jitter.x) * CELL_L;
      float cAcross = (col + 0.22 + 0.56 * jitter.y) * CELL_W;
      float du = alongS - cAlong;
      float dv = ic.y - cAcross;
      float hRnd = hash12(cid + 71.3);
      float lenS = 38.0 + 18.0 * hRnd;
      float lenL = 112.0 + 58.0 * hash12(cid + 43.2);
      float hw   = 26.0 + 12.0 * hash12(cid + 11.9);
      float L = (du < 0.0) ? lenS : lenL;
      float u = du / L;
      float taper = (du > 0.0) ? (1.0 - 0.42 * sat(u)) : (1.0 - 0.14 * sat(-u));
      float v = dv / max(hw * taper, 1.0);
      float r2 = u * u + v * v;
      if (r2 < 1.0) {
        float prof = 1.0 - r2;
        float amp = 8.5 + 9.0 * hRnd;
        float val = amp * ((du < 0.0) ? pow(prof, 1.45) : pow(prof, 1.85));
        if (val > best) {
          best = val;
          if (du < 0.0) stossMask = max(stossMask, band(0.0, -0.50, u) * band(2.0, 8.0, val));
        }
      }
    }
  }

  // Subtle mega-scale glacial fluting parallel to ICE_DIR + natural till erosion breakup
  float fluteWave = sin(ic.y * 0.32 + 1.8 * fbm3(vec2(ic.x * 0.012, ic.y * 0.045)));
  fluting = fluteWave * band(2.0, 9.5, best) * valleyFade;
  float tillBreak = 1.15 * (fbm3(p * 0.028) - 0.5) * band(1.5, 8.0, best);
  return (best + 0.42 * fluting + tillBreak) * valleyFade;
}

// Lateral ice-contact braided spill fans bursting from breaches along the esker
struct SpillFanInfo {
  float height;
  float mask;
  float rills;
  float prox;
};

void addSpillFan(vec2 p, float zApex, float sideSign, float radius, float spreadAng, float amp,
                 inout SpillFanInfo info) {
  float xc = eskerCenterX(zApex);
  float dx = eskerCenterDX(zApex);
  vec2 tang = normalize(vec2(dx, 1.0));
  vec2 outDir = vec2(tang.y, -tang.x) * sideSign;
  vec2 fanAxis = normalize(outDir + 0.24 * tang);
  vec2 fanPerp = vec2(-fanAxis.y, fanAxis.x);

  vec2 apex = vec2(xc, zApex) + outDir * 5.0;
  vec2 rel = p - apex;
  float fwd = dot(rel, fanAxis);
  float lat = dot(rel, fanPerp);
  if (fwd < -6.0 || fwd > radius + 12.0) return;

  float r = length(rel);
  if (r > radius + 10.0 || r < 0.01) return;

  float ang = atan(lat, max(fwd, 0.001));
  float angEnv = 1.0 - band(spreadAng * 0.50, spreadAng, abs(ang));
  float radEnv = band(-2.0, 5.0, fwd) * (1.0 - band(radius * 0.55, radius, r));
  float lobe = 0.84 + 0.16 * fbm3(vec2(ang * 4.2, r * 0.06) + zApex * 0.13);
  float m = angEnv * radEnv * lobe;
  if (m <= 0.001) return;

  // Natural irregular radiating braided distributary bars & channels (domain-warped, zero stripes)
  float rWarp = 2.8 * (fbm3(p * 0.065) - 0.5);
  float braid = ridge(vec2(ang * 5.8 + rWarp * 0.35, r * 0.055));
  float rillCut = (1.0 - braid) * band(5.0, 16.0, r) * (1.0 - band(radius * 0.78, radius, r));
  float prox = 1.0 - sat(r / radius);
  float h = m * amp * (0.20 + 0.80 * pow(prox, 1.05)) - 0.36 * m * rillCut;

  if (m > info.mask) {
    info.mask = m;
    info.prox = prox;
    info.rills = rillCut;
  }
  info.height = max(info.height, h);
}

SpillFanInfo evalSpillFans(vec2 p) {
  SpillFanInfo info = SpillFanInfo(0.0, 0.0, 0.0, 0.0);
  // Prominent hero-visible right spill fan fanning across the foreground-midground swale into the kettle pond
  addSpillFan(p,  16.0,  1.0, 56.0, 0.88, 5.2, info);
  // Foreground-right lower spill fan near macro close-up
  addSpillFan(p, -26.0,  1.0, 44.0, 0.82, 4.2, info);
  // Midground-left spill fan cascading over drumlin flank
  addSpillFan(p,  68.0, -1.0, 58.0, 0.84, 5.0, info);
  // Mid-far right spill fan
  addSpillFan(p, 142.0,  1.0, 62.0, 0.84, 5.2, info);
  // Reverse-view spill fan
  addSpillFan(p, -84.0, -1.0, 46.0, 0.80, 4.2, info);
  return info;
}

float breachNotch(float s) {
  float b = exp(-sq((s - 16.0) / 7.5))
          + exp(-sq((s + 26.0) / 7.0))
          + exp(-sq((s - 68.0) / 8.0))
          + exp(-sq((s - 142.0) / 9.0))
          + exp(-sq((s + 84.0) / 7.5));
  return sat(b);
}

struct TerrainSample {
  float h;
  float drumlinH;
  float eskerH;
  float eskerMask;
  float apronMask;
  float crestMask;
  float fanMask;
  float fanProx;
  float fanRills;
  float stossMask;
  float fluting;
  float eskerRill;
  EskerCoord ec;
};

TerrainSample evalTerrainFull(vec2 p) {
  TerrainSample ts;
  float rFar = length(p - vec2(0.0, 75.0));
  float valleyFade = 1.0 - band(360.0, 560.0, rFar);

  float stoss = 0.0, flute = 0.0;
  float drumH = evalDrumlins(p, valleyFade, stoss, flute);

  EskerCoord ec = evalEskerCoord(p);
  float an = abs(ec.n);

  // Asymmetric, broad, laterally tapering esker spine + wide gravel aprons blending into drumlins
  // (Eliminates angular near-conical pinched tips!)
  float flankWarp = fbm3(vec2(ec.s * 0.068, ec.n * 0.12));
  float scallopedN = an + 2.4 * (flankWarp - 0.5) * band(2.5, 14.0, an);
  float uAsym = scallopedN / ec.width;

  // Broad rounded cobble spine (C2 Gaussian-like crown ~5-7m broad, zero pinched cone!)
  float spineProf = exp(-pow(max(uAsym * 1.12, 0.0), 2.15));
  // Wide laterally tapering gravel apron feathering smoothly onto adjacent drumlin flanks
  float apronProf = exp(-sq(scallopedN / (ec.width * 1.65)));

  float notch = breachNotch(ec.s);
  float crestBreak = 1.0 + 0.14 * (fbm3(vec2(ec.s * 0.048, 2.3)) - 0.5);
  float eskerAmp = (7.4 + 2.1 * ec.bead + 0.85 * sin(ec.s * 0.10 + 0.9)) * crestBreak * (1.0 - 0.22 * notch);

  // Natural gentle downslope gravel wash rills across flanks & apron
  float rillVal = ridge(vec2(ec.s * 0.26 + 0.85 * flankWarp, an * 0.062));
  float eskerRill = (1.0 - rillVal) * band(2.2, 9.5, an) * band(0.08, 0.62, spineProf);
  float eskerH = (eskerAmp * (0.76 * spineProf + 0.28 * apronProf) - 0.48 * eskerRill) * valleyFade;
  float eskerMask = band(0.14, 0.62, spineProf) * valleyFade;
  float apronMask = band(0.12, 0.68, apronProf) * valleyFade;
  float crestMask = exp(-sq(ec.n / 4.2)) * valleyFade;

  // Shallow, continuous basal ice-contact kettle swale depressions (gently rimmed, zero steep pits)
  float moatRing = exp(-sq((an - ec.width * 1.48) / 9.5)) * valleyFade;
  float kettleBead = band(0.32, 0.76, vnoise(vec2(ec.s * 0.028, sign(ec.n) * 3.7)));
  float moatCut = moatRing * (0.75 + 1.45 * kettleBead);

  SpillFanInfo fan = evalSpillFans(p);

  // Regional undulating till plain + gently sloping inter-drumlin kettle basins
  float swaleBase = 3.35 + 2.35 * fbm4(p * 0.0085) + 0.72 * fbm3(p * 0.030) - 1.85 * exp(-sq(drumH / 4.4));
  float fgKettle = 2.6 * exp(-(sq((p.x - 46.0) / 36.0) + sq((p.y + 28.0) / 44.0)));
  float mgKettle = 2.4 * exp(-(sq((p.x + 50.0) / 34.0) + sq((p.y - 46.0) / 42.0)));

  // Broad glaciated alpine massifs & rounded glacial arêtes on far horizon (zero meaningless narrow needle tips!)
  float footStart = band(430.0, 880.0, rFar);
  float peakStart = band(720.0, 1620.0, rFar);
  float massif = 0.56 * fbm4(p * 0.00145 + vec2(1.4, -0.8))
               + 0.28 * ridge(R * p * 0.0024 + vec2(5.2, 2.7))
               + 0.16 * fbm3(p * 0.0052 - vec2(3.1, 4.9));
  float valleyMod = 0.45 + 0.72 * fbm4(p * 0.0014 + vec2(-2.1, 3.4));
  float alpineRange = footStart * (14.0 + 36.0 * fbm4(p * 0.0032))
                    + peakStart * (26.0 + 285.0 * smoothstep(0.18, 0.92, massif) * valleyMod);
  float horizonMask = 0.42 + 0.58 * band(-160.0, 480.0, p.y);

  // Smooth C1 blend of broad esker spine + gravel aprons onto streamlined drumlins
  float tillBase = swaleBase + drumH - moatCut * (1.0 - 0.70 * fan.mask) - fgKettle - mgKettle;
  float eskerOverDrum = eskerH * (1.0 - 0.52 * band(2.5, 13.5, drumH));
  float eskerPlusFan = max(eskerOverDrum, fan.height * valleyFade);
  float localH = tillBase + eskerPlusFan;

  // Physically continuous shallow littoral shelf around kettle pond rims (prevents steep bank cuts into water!)
  float dhWater = localH - WATER_Y;
  localH -= 0.44 * dhWater * exp(-sq(dhWater / 1.25)) * valleyFade;

  float micro = 0.24 * (fbm3(p * 0.18) - 0.5) * (1.0 + 0.75 * apronMask);

  ts.h = localH + alpineRange * horizonMask + micro;
  ts.drumlinH = drumH;
  ts.eskerH = eskerH;
  ts.eskerMask = eskerMask;
  ts.apronMask = apronMask;
  ts.crestMask = crestMask;
  ts.fanMask = fan.mask * valleyFade;
  ts.fanProx = fan.prox;
  ts.fanRills = fan.rills;
  ts.stossMask = stoss;
  ts.fluting = flute;
  ts.eskerRill = eskerRill;
  ts.ec = ec;
  return ts;
}

float height(vec2 p) {
  return evalTerrainFull(p).h;
}

// --- Deterministic Rooted Boreal Vegetation (3D Ray-Intersected Proxy Stands) ---
// Procedural analog of world-space instancing: 2D grid cells queried via DDA along the ray.
const float VEG_CELL = 8.2;
const float VEG_MAX_DIST = 265.0;

struct VegInfo {
  bool exists;
  vec3 root;
  float height;
  float radius;
  int species; // 0 = ragged boreal black spruce, 1 = autumn subarctic birch/willow
  float age;
  float seed;
};

VegInfo getVegInCell(vec2 cellId) {
  VegInfo vi;
  vi.exists = false;
  vec2 h2 = hash22(cellId * 1.13 + vec2(17.3, 41.9));
  float h3 = hash12(cellId * 2.41 + vec2(9.7, 3.3));
  vec2 rootXZ = (cellId + 0.16 + 0.68 * h2) * VEG_CELL;

  if (length(rootXZ - vec2(-64.0, -106.0)) < 12.0) return vi;
  if (length(rootXZ - vec2(-24.0,  -36.0)) <  9.0) return vi;

  TerrainSample ts = evalTerrainFull(rootXZ);
  if (ts.h < WATER_Y + 0.55) return vi;
  if (ts.eskerMask > 0.10) return vi;
  if (ts.fanMask > 0.18) return vi;
  if (length(rootXZ) > 350.0) return vi;

  float standPatch = fbm3(rootXZ * 0.024 + vec2(4.2, -2.7));
  float crestSparse = 1.0 - 0.55 * band(9.5, 16.5, ts.drumlinH);
  float prob = (0.30 + 0.55 * band(0.30, 0.72, standPatch)) * crestSparse;
  if (h3 > prob) return vi;

  vi.exists = true;
  vi.root = vec3(rootXZ.x, ts.h - 0.14, rootXZ.y);
  vi.seed = h3 * 37.0 + h2.x * 13.0;
  float spScore = hash12(cellId + vec2(83.1, 12.7)) + 0.20 * band(3.0, 11.0, ts.drumlinH);
  vi.species = (spScore > 0.62) ? 1 : 0;
  vi.age = hash12(cellId + vec2(5.9, 64.2));
  if (vi.species == 0) {
    vi.height = 4.6 + 6.4 * vi.age;
    vi.radius = 1.05 + 1.05 * vi.age;
  } else {
    vi.height = 1.8 + 2.5 * vi.age;
    vi.radius = 1.05 + 1.25 * vi.age;
  }
  return vi;
}

bool intersectVeg(vec3 ro, vec3 rd, VegInfo vi, float tMax, float loopAng,
                  out float hitT, out vec3 hitN, out vec3 hitCol, out int hitPart, out float hitOcc) {
  hitT = tMax;
  hitPart = 0;
  hitOcc = 1.0;
  vec3 bCenter = vi.root + vec3(0.0, vi.height * 0.52, 0.0);
  float bRad = max(vi.height * 0.58, vi.radius * 1.40);
  vec3 oc = ro - bCenter;
  float b = dot(oc, rd);
  float disc = b * b - (dot(oc, oc) - bRad * bRad);
  if (disc < 0.0) return false;
  float sqd = sqrt(disc);
  float t0 = max(0.05, -b - sqd);
  float t1 = min(tMax, -b + sqd);
  if (t0 >= t1) return false;

  float windPhase = loopAng + dot(vi.root.xz, vec2(0.055, 0.035)) + vi.seed;
  vec2 swayVec = vec2(0.11 * sin(windPhase) + 0.04 * sin(2.0 * windPhase + 0.7),
                      0.07 * cos(windPhase));
  // Subtle natural trunk lean
  vec2 leanBase = vec2(sin(vi.seed * 1.9), cos(vi.seed * 2.7)) * 0.06;

  // Trunk cylinder near root
  float trunkH = (vi.species == 0) ? vi.height * 0.28 : vi.height * 0.42;
  float trunkR = (vi.species == 0) ? 0.12 + 0.07 * vi.age : 0.08 + 0.05 * vi.age;
  bool found = false;
  {
    vec2 dro = ro.xz - vi.root.xz;
    vec2 drd = rd.xz;
    float A = dot(drd, drd);
    if (A > 1e-6) {
      float B = dot(dro, drd);
      float C = dot(dro, dro) - trunkR * trunkR;
      float D = B * B - A * C;
      if (D > 0.0) {
        float tt = (-B - sqrt(D)) / A;
        if (tt >= t0 && tt < hitT) {
          float py = ro.y + rd.y * tt - vi.root.y;
          if (py >= -0.2 && py <= trunkH) {
            hitT = tt;
            vec2 np = normalize((ro.xz + rd.xz * tt) - vi.root.xz);
            hitN = vec3(np.x, 0.10, np.y);
            hitCol = (vi.species == 0) ? vec3(0.075, 0.055, 0.042) : vec3(0.36, 0.34, 0.30);
            hitPart = 1;
            hitOcc = 0.65;
            found = true;
          }
        }
      }
    }
  }

  float crownLo = vi.height * ((vi.species == 0) ? 0.12 : 0.22);
  float crownSpan = max(vi.height - crownLo, 0.4);
  int nSteps = 16;
  float dt = (t1 - t0) / float(nSteps);
  float tPrev = t0, dPrev = 1.0;

  for (int i = 0; i <= 16; i++) {
    float tc = t0 + float(i) * dt;
    if (tc >= hitT) break;
    vec3 p = ro + rd * tc;
    float hy = (p.y - vi.root.y - crownLo) / crownSpan;
    if (hy < -0.12 || hy > 1.12) { tPrev = tc; dPrev = 1.0; continue; }
    vec2 lean = (leanBase + swayVec * 0.18) * max(0.0, hy) * vi.height;
    vec2 q = p.xz - vi.root.xz - lean;
    float rHor = length(q);
    float ang = atan(q.y, q.x);

    float d;
    float rNorm;
    if (vi.species == 0) {
      // Ragged boreal black spruce: narrow tiered irregular bough whorls & drooping branchlets
      float tier = fract(hy * 7.5 + vi.seed * 0.17);
      float boughFlare = 0.62 + 0.46 * pow(1.0 - tier, 1.35);
      float spokes = 0.78 + 0.28 * sin(ang * 5.0 + floor(hy * 7.5) * 2.4 + vi.seed)
                   + 0.16 * sin(ang * 9.0 - hy * 14.0 + vi.seed);
      float taper = pow(max(0.0, 1.0 - sat(hy)), 0.92) * (0.28 + 0.72 * band(0.0, 0.10, hy));
      float envR = vi.radius * taper * boughFlare * spokes;
      float needles = 0.28 * (fbm3(p.xz * 2.8 + vec2(p.y * 2.2, vi.seed)) - 0.50);
      d = (rHor - envR) + needles;
      if (hy < 0.0) d = max(d, -hy * crownSpan);
      if (hy > 1.0) d = max(d, (hy - 1.0) * crownSpan);
      rNorm = sat(rHor / max(envR, 0.12));
    } else {
      // Airy crooked subarctic birch/willow with ragged multi-clump foliage breakup
      vec2 subOff = vec2(sin(vi.seed * 3.1 + hy * 4.2), cos(vi.seed * 2.3 + hy * 3.5)) * vi.radius * 0.28;
      float rr = length(q - subOff);
      float yOff = (hy - 0.50) * 1.92;
      float ell = sqrt(sq(rr / vi.radius) + sq(yOff));
      float ragged = 0.36 * (fbm3(p.xz * 2.6 + vec2(p.y * 2.4, vi.seed)) - 0.44)
                   + 0.14 * sin(ang * 5.0 + hy * 6.0 + vi.seed);
      d = (ell - 0.80 + ragged) * vi.radius;
      rNorm = sat(ell / 0.82);
    }

    if (d <= 0.0) {
      float frac = (dPrev > 0.0) ? clamp(dPrev / max(dPrev - d, 1e-5), 0.0, 1.0) : 0.0;
      float th = mix(tPrev, tc, frac);
      if (th < hitT) {
        hitT = th;
        vec3 hp = ro + rd * th;
        vec3 fromC = hp - (vi.root + vec3(0.0, crownLo + 0.45 * crownSpan, 0.0));
        float nTex = fbm3(hp.xz * 4.2 + vec2(hp.y * 3.4, vi.seed));
        hitN = normalize(vec3(
          fromC.x / max(vi.radius, 0.2) + 0.55 * (nTex - 0.5),
          0.32 + 0.72 * (fromC.y / max(crownSpan, 0.3)),
          fromC.z / max(vi.radius, 0.2) + 0.55 * (vnoise(hp.xz * 5.2 - hp.y * 2.8 + vi.seed + 5.0) - 0.5)
        ));
        // Internal crown ambient occlusion: darker deep inside branches, brighter on outer tips
        hitOcc = 0.46 + 0.54 * sat(rNorm * 0.65 + hy * 0.45);
        if (vi.species == 0) {
          vec3 spDark = vec3(0.026, 0.056, 0.032);
          vec3 spMid  = vec3(0.054, 0.095, 0.044);
          hitCol = mix(spDark, spMid, sat(0.20 + 0.48 * hy + 0.42 * nTex));
        } else {
          float phen = fract(vi.seed * 0.317);
          vec3 gold = vec3(0.36, 0.22, 0.048);
          vec3 rust = vec3(0.27, 0.082, 0.034);
          vec3 oliv = vec3(0.13, 0.155, 0.046);
          vec3 baseB = mix(gold, rust, band(0.32, 0.78, phen));
          baseB = mix(baseB, oliv, band(0.76, 0.96, phen) * 0.75);
          hitCol = baseB * (0.68 + 0.56 * nTex);
        }
        hitPart = (vi.species == 0) ? 2 : 3;
        found = true;
      }
      break;
    }
    tPrev = tc;
    dPrev = d;
  }
  return found;
}

bool traceVegetation(vec3 ro, vec3 rd, float maxT, float loopAng, int maxCells,
                     out float outT, out vec3 outN, out vec3 outCol, out int outPart, out float outOcc) {
  outT = min(maxT, VEG_MAX_DIST);
  outN = vec3(0.0, 1.0, 0.0);
  outCol = vec3(0.0);
  outPart = 0;
  outOcc = 1.0;

  if (outT <= 0.1) return false;
  if (ro.y > 95.0 && rd.y >= 0.0) return false;

  vec2 invDir = 1.0 / (abs(rd.xz) + vec2(1e-6));
  vec2 stepDir = vec2(rd.x >= 0.0 ? 1.0 : -1.0, rd.z >= 0.0 ? 1.0 : -1.0);
  vec2 pos = ro.xz / VEG_CELL;
  vec2 cell = floor(pos);
  vec2 tDelta = VEG_CELL * invDir;
  vec2 tSide = vec2(
    (rd.x >= 0.0 ? (cell.x + 1.0 - pos.x) : (pos.x - cell.x)) * VEG_CELL * invDir.x,
    (rd.z >= 0.0 ? (cell.y + 1.0 - pos.y) : (pos.y - cell.y)) * VEG_CELL * invDir.y
  );

  bool hitAny = false;
  float tCell = 0.0;
  for (int i = 0; i < 38; i++) {
    if (i >= maxCells || tCell > outT) break;
    VegInfo vi = getVegInCell(cell);
    if (vi.exists) {
      float ht, ho; vec3 hn, hc; int hp;
      if (intersectVeg(ro, rd, vi, outT, loopAng, ht, hn, hc, hp, ho)) {
        outT = ht;
        outN = hn;
        outCol = hc;
        outPart = hp;
        outOcc = ho;
        hitAny = true;
      }
    }
    if (tSide.x < tSide.y) {
      tCell = tSide.x;
      tSide.x += tDelta.x;
      cell.x += stepDir.x;
    } else {
      tCell = tSide.y;
      tSide.y += tDelta.y;
      cell.y += stepDir.y;
    }
  }
  return hitAny;
}

// --- Atmospheric Sub-Arctic Sky with Seamless 3.0s Cloud Drift ---
vec3 skyColor(vec3 v, vec3 sun, float loopAng, bool neutral, float skySunGain) {
  float y = max(0.002, v.y);
  float s = max(dot(v, sun), 0.0);
  vec3 zenith  = neutral ? vec3(0.22) : vec3(0.068, 0.195, 0.45);
  vec3 horizon = neutral ? vec3(0.72) : mix(vec3(0.58, 0.69, 0.81), vec3(0.96, 0.78, 0.56), pow(max(s, 1e-6), 2.3));
  vec3 col = mix(horizon, zenith, pow(sat(y), 0.47));
  if (!neutral) {
    col += vec3(0.46, 0.28, 0.12) * pow(max(s, 1e-6), 5.5) * (1.0 - 0.52 * sat(y)) * skySunGain;
  }

  vec2 drift = vec2(0.090 * cos(loopAng), 0.055 * sin(loopAng));
  vec2 q = v.xz / (y + 0.072) + drift;
  q = R * q * vec2(0.65, 1.35) + vec2(32.0, 14.0);
  float cloud = 0.62 * fbm4(q * 0.68) + 0.26 * fbm3(q * 2.35 + 4.1) + 0.12 * vnoise(q * 7.8);
  float cloudLit = 0.62 * fbm4((q + sun.xz * 0.11) * 0.68) + 0.26 * fbm3((q + sun.xz * 0.11) * 2.35 + 4.1);
  float vapor = band(0.47, 0.70, cloud) * band(0.015, 0.17, y);
  float lit = sat(0.48 + 1.85 * (cloud - cloudLit) + 0.35 * sq(s));
  vec3 cShadow = neutral ? vec3(0.44) : vec3(0.38, 0.47, 0.59);
  vec3 cBright = neutral ? vec3(0.84) : vec3(1.12, 0.99, 0.84);
  col = mix(col, mix(cShadow, cBright, lit), vapor * 0.86);

  if (!neutral) {
    col += vec3(0.42, 0.30, 0.16) * pow(max(s, 1e-6), 28.0) * skySunGain;
    col += vec3(1.30, 1.10, 0.84) * band(0.9994, 0.99995, s) * skySunGain;
  }
  return col;
}

// ACES fitted transform (Stephen Hill / Baking Lab, MIT)
vec3 aces(vec3 x) {
  const mat3 m1 = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
  const mat3 m2 = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
  vec3 v = m1 * x;
  vec3 a = v * (v + 0.0245786) - 0.000090537;
  vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081;
  return clamp(m2 * (a / b), 0.0, 1.0);
}

// Fast local ground-contact shadow & autumn leaf-litter ring directly beneath rooted boreal trees
vec2 vegContact(vec2 q) {
  vec2 baseCell = floor(q / VEG_CELL);
  float ao = 0.0, litter = 0.0;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      vec2 cid = baseCell + vec2(float(i), float(j));
      vec2 h2 = hash22(cid * 1.13 + vec2(17.3, 41.9));
      float h3 = hash12(cid * 2.41 + vec2(9.7, 3.3));
      vec2 rootXZ = (cid + 0.16 + 0.68 * h2) * VEG_CELL;
      float d2 = dot(q - rootXZ, q - rootXZ);
      if (d2 > 14.0) continue;
      // Only query full placement if within canopy footprint radius
      VegInfo vi = getVegInCell(cid);
      if (!vi.exists) continue;
      float r = vi.radius * 1.45;
      float w = exp(-d2 / max(r * r, 0.5));
      ao = max(ao, w * 0.62);
      if (vi.species == 1) litter = max(litter, w * 0.78);
    }
  }
  return vec2(ao, litter);
}

// Irregular multi-scale glaciofluvial gravel & scattered cobbles (Nyquist-faded, zero uniform snakeskin tiling!)
vec3 gravelDetail(vec2 q, float baseDiam, float px) {
  float fade1 = 1.0 - band(0.12, 0.82, px / baseDiam);
  float fade2 = 1.0 - band(0.10, 0.78, px / (baseDiam * 0.42));
  if (fade1 <= 0.001 && fade2 <= 0.001) return vec3(0.0);

  // Domain-warped non-periodic gravel bed + sparse protruding cobbles
  vec2 qw = q + 0.35 * (vec2(vnoise(q * 0.8), vnoise(q * 0.8 + 19.3)) - 0.5);
  float val = 0.0, crev = 0.0, cobPop = 0.0;
  if (fade1 > 0.001) {
    vec3 c1 = voronoi2(qw / (baseDiam * 1.55));
    // Only ~38% of cells hold protruding glacial cobbles (breaks up uniform tiling completely!)
    float keep = band(0.56, 0.72, c1.z);
    float dom = (1.0 - band(0.12, 0.42, c1.x)) * keep;
    cobPop += dom * (0.4 + 0.8 * fract(c1.z * 7.3)) * fade1;
    crev = max(crev, (1.0 - band(0.02, 0.14, c1.y)) * keep * 0.65 * fade1);
  }
  if (fade2 > 0.001) {
    float grit = fbm3(R * qw / (baseDiam * 0.52) + vec2(4.2, -7.1)) - 0.5;
    float peb  = vnoise(qw / (baseDiam * 0.24) + 11.7) - 0.5;
    val += (0.58 * grit + 0.42 * peb) * fade2;
  }
  return vec3(val, crev, cobPop);
}

void main() {
  int camMode = (uCamMode != 0) ? uCamMode : uView;
  bool neutral = (uLightMode == 1);
  bool refMode = (uReference != 0);

  // Exact seamless 3.0s loop
  float phase = mod(uTime, 3.0) / 3.0;
  float loopAng = TAU * phase;

  // --- Camera Presets (world metres, +Y up) ---
  vec3 eye, look;
  if (camMode == 1) {
    // Open sunlit close-up from west shoulder looking right across the sunlit gravel esker spine,
    // cobble slump rills, braided lateral spill fan spilling into the kettle pond & wooded drumlin flank
    vec2 eXZ = vec2(-24.0, -36.0);
    vec2 lXZ = vec2( 22.0,  20.0);
    eye  = vec3(eXZ.x, max(height(eXZ) + 15.0, 26.0), eXZ.y);
    look = vec3(lXZ.x, height(lXZ) + 1.5, lXZ.y);
  } else if (camMode == 2) {
    // Reverse vantage: looking back down the sinuous esker cutting across streamlined whaleback drumlins
    vec2 eXZ = vec2(48.0, 192.0);
    vec2 lXZ = vec2(-8.0,  10.0);
    eye  = vec3(eXZ.x, max(height(eXZ) + 24.0, 48.0), eXZ.y);
    look = vec3(lXZ.x, height(lXZ) + 2.0, lXZ.y);
  } else {
    // Hero 3/4 landscape vantage: foreground drumlin till shoulder & rooted spruce/birch ->
    // sharp sinuous gravel esker spine + braided lateral spill fan into kettle pond ->
    // oblique elongated whaleback drumlin field -> jagged alpine mountain horizon
    vec2 eXZ = vec2(-64.0, -106.0);
    vec2 lXZ = vec2( 12.0,   64.0);
    eye  = vec3(eXZ.x, max(height(eXZ) + 23.0, 44.0), eXZ.y);
    look = vec3(lXZ.x, height(lXZ) + 4.0, lXZ.y);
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
  vec3 rd = normalize(fwd + 0.50 * (uv.x * right + uv.y * up));

  // --- Lighting Modes ---
  int effLight = (uLightMode != 0) ? uLightMode : uLight;
  vec3 sun, sunCol, skyAmb, bounceCol;
  if (neutral) {
    sun = normalize(vec3(-0.74, 0.42, -0.52));
    sunCol = vec3(1.55);
    skyAmb = vec3(0.32);
    bounceCol = vec3(0.22);
  } else if (effLight == 2) {
    sun = normalize(vec3(-0.88, 0.19, -0.43));
    sunCol = vec3(2.45, 1.52, 0.82);
    skyAmb = vec3(0.18, 0.28, 0.48);
    bounceCol = vec3(0.18, 0.16, 0.12);
  } else if (effLight == 3) {
    sun = normalize(vec3(0.36, 0.23, 0.90));
    sunCol = vec3(2.25, 1.64, 1.06);
    skyAmb = vec3(0.20, 0.30, 0.48);
    bounceCol = vec3(0.16, 0.18, 0.15);
  } else if (uLightMode == 0 && uLight == 1) {
    sun = normalize(vec3(-0.36, 0.84, -0.40));
    sunCol = vec3(1.85, 1.78, 1.66);
    skyAmb = vec3(0.24, 0.34, 0.52);
    bounceCol = vec3(0.18, 0.19, 0.16);
  } else {
    // Hero golden-hour sub-Arctic light raking obliquely for strong drumlin-vs-esker relief contrast
    sun = normalize(vec3(-0.80, 0.30, -0.52));
    sunCol = vec3(2.36, 1.68, 1.04);
    skyAmb = vec3(0.17, 0.29, 0.52);
    bounceCol = vec3(0.18, 0.16, 0.12);
  }

  // --- Primary Terrain / Water Raymarch ---
  float t = 0.0, lo = 0.0;
  bool hit = false;
  int steps = 0;
  float ceiling = 460.0;
  if (eye.y > ceiling) {
    t = (rd.y < 0.0) ? (eye.y - ceiling) / -rd.y : FAR + 1.0;
  }

  int maxSteps = refMode ? 960 : 480;
  float stepMul = refMode ? 0.52 : 0.92;
  for (int i = 0; i < 960; i++) {
    steps = i;
    if (i >= maxSteps || t > FAR) break;
    vec3 p = eye + t * rd;
    if (p.y > ceiling + 0.5 && rd.y >= 0.0) {
      t = FAR + 1.0;
      break;
    }
    float surf = max(height(p.xz), WATER_Y);
    float gap = p.y - surf;
    if (gap <= 0.0) {
      hit = true;
      break;
    }
    lo = t;
    float minSt = max(0.02, t * (refMode ? 0.0012 : 0.0022));
    float bound = gap / (0.18 + max(0.0, -rd.y) + (refMode ? SLOPE * 1.45 : SLOPE) * length(rd.xz));
    t += max(minSt, min(bound * stepMul, FAR * 0.014));
  }

  if (hit) {
    for (int i = 0; i < 7; i++) {
      float m = 0.5 * (t + lo);
      vec3 pm = eye + m * rd;
      if (pm.y > max(height(pm.xz), WATER_Y)) lo = m;
      else t = m;
    }
  }

  // --- 3D Rooted Boreal Vegetation Ray Intersection ---
  float vegT, vegOcc;
  vec3 vegN, vegCol;
  int vegPart = 0;
  bool vegHit = false;
  if (uDebug != 1) {
    vegHit = traceVegetation(eye, rd, hit ? t : FAR, loopAng, refMode ? 38 : 28, vegT, vegN, vegCol, vegPart, vegOcc);
  }

  vec2 cloudShift = vec2(28.0 * cos(loopAng), 18.0 * sin(loopAng));
  vec3 color = skyColor(rd, sun, loopAng, neutral, neutral ? 0.25 : 1.0);

  if (vegHit) {
    vec3 p = eye + vegT * rd;
    float cShad = 0.78 + 0.22 * band(0.32, 0.74, fbm3((p.xz + cloudShift) * 0.0055));
    float tVis = 1.0;
    for (int j = 1; j <= 6; j++) {
      float r = float(j * j) * 2.2;
      vec3 a = p + sun * r;
      if (a.y < height(a.xz)) { tVis = 0.22; break; }
    }
    float nd = max(dot(vegN, sun), 0.0);
    float wrap = sat((dot(vegN, sun) + 0.34) / 1.34);
    float diffTerm = (vegPart == 1) ? nd : wrap;
    float sss = (vegPart == 3 && !neutral) ? pow(max(sat(dot(rd, sun)), 1e-6), 3.0) * 0.42 * tVis : 0.0;
    vec3 baseAlb = neutral ? vec3(dot(vegCol, vec3(0.2126, 0.7152, 0.0722))) : vegCol;
    vec3 illum = skyAmb * (0.48 + 0.52 * vegN.y) * vegOcc
               + bounceCol * (0.50 - 0.50 * vegN.y) * vegOcc
               + sunCol * diffTerm * tVis * cShad * (0.42 + 0.58 * vegOcc);
    color = baseAlb * illum + baseAlb * vec3(1.5, 1.15, 0.45) * sss;

    float haze = 1.0 - exp(-vegT / HAZE);
    vec3 fogCol = mix(skyColor(vec3(rd.x, 0.04, rd.z), sun, loopAng, neutral, 0.65),
                      neutral ? vec3(0.58) : vec3(0.46, 0.56, 0.68), 0.32);
    color = mix(color, fogCol, haze);

    if (uDebug == 2) {
      vec3 repCol = (vegPart == 1) ? vec3(0.65, 0.42, 0.22)
                  : (vegPart == 2) ? vec3(0.10, 0.85, 0.42)
                                   : vec3(0.95, 0.72, 0.14);
      color = repCol * (0.45 + 0.55 * sat(dot(vegN, sun) * 0.7 + 0.3));
    }
  } else if (hit) {
    vec3 p = eye + t * rd;
    vec2 q = p.xz;
    TerrainSample ts = evalTerrainFull(q);
    float depth = max(0.0, WATER_Y - ts.h);
    float footprint = max(0.0005, t / max(1.0, uResolution.y));
    float eps = max(0.032, footprint * (refMode ? 0.52 : 0.82));

    float hx = height(q + vec2(eps, 0.0)) - height(q - vec2(eps, 0.0));
    float hz = height(q + vec2(0.0, eps)) - height(q - vec2(0.0, eps));
    vec3 N = normalize(vec3(-hx, 2.0 * eps, -hz));

    float nBroad = fbm4(q * 0.018);
    float nMed   = fbm3(q * 0.095);
    float nFine  = fbm3(q * 0.52);

    // --- 1. Streamlined Drumlin Till & Rich Boreal Heath/Tundra Carpet ---
    vec2 ic = vec2(dot(q, ICE_DIR), dot(q, ICE_PERP));
    float fluteTex = 0.5 + 0.5 * sin(ic.y * 0.38 + 2.0 * fbm3(q * 0.025));
    vec3 heathOlive = mix(vec3(0.078, 0.118, 0.044), vec3(0.165, 0.188, 0.064), nBroad);
    vec3 heathRust  = mix(vec3(0.21, 0.095, 0.042), vec3(0.29, 0.185, 0.074), nMed);
    vec3 lichenPale = vec3(0.28, 0.29, 0.23);
    vec3 tillCol = mix(heathOlive, heathRust, band(0.32, 0.76, fbm3(q * 0.028 + 3.1)));
    tillCol = mix(tillCol, lichenPale, band(7.5, 15.0, ts.drumlinH) * band(0.45, 0.80, nMed) * 0.46);
    tillCol *= 0.86 + 0.22 * fluteTex * band(1.8, 8.5, ts.drumlinH);

    // Meter-scale foreground drumlin micro-detail: heather/sedge blades & mossy dwarf-shrub patches
    float tussFade = 1.0 - band(0.03, 0.28, footprint);
    if (tussFade > 0.001) {
      float sedgeBlades = fbm3(vec2(q.x * 2.8 + q.y * 1.1, q.y * 0.95));
      float mossClumps  = fbm3(q * 0.95 + vec2(3.7, -8.1));
      tillCol *= 0.84 + 0.34 * mix(nFine, sedgeBlades, 0.55) * tussFade;
      tillCol = mix(tillCol, vec3(0.068, 0.095, 0.036), band(0.62, 0.86, mossClumps) * 0.42 * tussFade);
    }

    // Ground-contact shadow & golden birch leaf-litter ring directly beneath rooted trees!
    float treeAO = 0.0;
    if (t < 245.0 && depth <= 0.0) {
      vec2 vc = vegContact(q);
      treeAO = vc.x;
      tillCol = mix(tillCol, vec3(0.32, 0.18, 0.045), vc.y * 0.65);
    }

    // Damp sedge-peat inter-drumlin swales near water table
    float swaleWet = (1.0 - band(0.35, 2.8, ts.h - WATER_Y)) * (1.0 - ts.eskerMask);
    vec3 peatSedge = mix(vec3(0.055, 0.075, 0.036), vec3(0.14, 0.12, 0.050), nMed);
    tillCol = mix(tillCol, peatSedge, swaleWet * 0.78);

    // --- 2. Broad Asymmetric Esker Spine & Laterally Tapering Gravel Aprons Blending into Drumlins ---
    vec3 gravLight = vec3(0.36, 0.30, 0.225);
    vec3 gravSlate = vec3(0.145, 0.155, 0.165);
    vec3 gravOchre = vec3(0.42, 0.275, 0.155);
    float lensNoise = fbm4(vec2(ts.ec.s * 0.095, ts.ec.n * 0.32) + vec2(p.y * 0.16, 0.0));
    float midBreak  = fbm4(q * 0.16 + vec2(3.1, -5.4));
    vec3 eskerCol = mix(gravSlate, gravLight, 0.22 + 0.78 * lensNoise);
    eskerCol = mix(eskerCol, gravOchre, band(0.36, 0.76, nMed) * 0.56);
    eskerCol *= 0.84 + 0.34 * midBreak;
    eskerCol *= 1.0 - 0.38 * ts.eskerRill;
    vec3 gE = gravelDetail(q, 0.52, footprint);
    eskerCol *= (0.94 + 0.44 * gE.x) * (1.0 - 0.30 * gE.y);
    eskerCol = mix(eskerCol, mix(vec3(0.22, 0.23, 0.24), vec3(0.42, 0.36, 0.28), fract(nFine * 3.7)), gE.z * 0.65);

    // Broad gravelly-lichen transition apron feathering organically into surrounding drumlin till!
    float skirtNoise = fbm3(q * 0.085 + vec2(2.4, -3.7));
    vec3 apronCol = mix(tillCol * 0.92, eskerCol, 0.46 + 0.36 * skirtNoise);
    float steepFace = 1.0 - band(0.76, 0.94, N.y);
    float gravelBare = sat((0.68 * ts.eskerMask + 0.45 * ts.crestMask + 0.38 * steepFace * ts.apronMask) * (0.62 + 0.58 * skirtNoise));

    // --- 3. Lateral Braided Spill Fans (size-graded cobble apex to pale-tan sandbar toe) ---
    float fanCobDiam = mix(0.24, 0.62, ts.fanProx);
    vec3 gF = gravelDetail(q + 3.1, fanCobDiam, footprint);
    vec3 fanApexCol = vec3(0.23, 0.21, 0.175);
    vec3 fanToeCol  = vec3(0.40, 0.33, 0.235);
    vec3 fanCol = mix(fanToeCol, fanApexCol, ts.fanProx);
    fanCol = mix(fanCol, vec3(0.11, 0.10, 0.082), ts.fanRills * 0.66);
    fanCol *= (0.94 + 0.38 * gF.x) * (1.0 - 0.28 * gF.y);
    fanCol = mix(fanCol, vec3(0.32, 0.30, 0.26), gF.z * 0.58);

    // Continuous littoral gravel/silt beach & wet capillary rim around all kettle pond margins
    float aboveWater = ts.h - WATER_Y;
    float shoreBeach = (1.0 - band(-0.6, 1.35, aboveWater)) * (1.0 - band(320.0, 480.0, length(q)));
    vec3 beachCol = mix(vec3(0.16, 0.145, 0.115), vec3(0.26, 0.23, 0.175), nMed) * (0.90 + 0.28 * gE.x);

    vec3 albedo = mix(tillCol, apronCol, band(0.08, 0.68, ts.apronMask) * 0.78);
    albedo = mix(albedo, fanCol, band(0.10, 0.52, ts.fanMask) * 0.92);
    albedo = mix(albedo, eskerCol, band(0.14, 0.64, gravelBare));
    albedo = mix(albedo, beachCol, shoreBeach * (0.48 + 0.36 * (1.0 - ts.eskerMask)));

    // Wet darkened capillary fringe directly above and across the shallow submerged kettle shoreline
    float wetRim = 1.0 - band(0.0, 0.85, max(0.0, aboveWater));
    albedo *= 1.0 - 0.34 * wetRim * (0.55 + 0.45 * nMed);

    // --- 4. Distant Jagged Glaciated Alpine Horizon (deep indigo-granite arêtes vs bright sunlit snow) ---
    float rFar = length(q - vec2(0.0, 75.0));
    float farRockMask = band(420.0, 700.0, rFar);
    if (farRockMask > 0.001) {
      float rockStrata = ridge(vec2(q.x * 0.014, p.y * 0.026 + 1.6 * nBroad));
      vec3 alpineRock = mix(vec3(0.055, 0.072, 0.115), vec3(0.19, 0.20, 0.225), 0.48 * nBroad + 0.52 * rockStrata);
      // Dark exposed granite faces & cirque ridges; crisp sunlit snow on benches & gullies
      float snowPatch = band(115.0, 220.0, p.y + 44.0 * (nBroad - 0.5)) * band(0.62, 0.84, N.y);
      alpineRock = mix(alpineRock, vec3(0.84, 0.88, 0.95), snowPatch * 0.92);
      albedo = mix(albedo, alpineRock, farRockMask);
    }

    // Multi-scale micro-normal bump (crisp tussock/gravel relief on foreground hills & esker!)
    float bScale = mix(0.42, 0.24, max(ts.eskerMask, ts.fanMask));
    float bFade = 1.0 - band(0.08, 0.78, footprint / bScale);
    if (bFade > 0.001) {
      vec2 bp = q / bScale;
      float bnX = fbm3(bp + vec2(0.12, 0.0)) - fbm3(bp - vec2(0.12, 0.0));
      float bnZ = fbm3(bp + vec2(0.0, 0.12)) - fbm3(bp - vec2(0.0, 0.12));
      float bAmp = mix(0.32, 0.50, max(ts.eskerMask, ts.fanMask)) * bFade;
      N = normalize(N + vec3(bnX * bAmp, 0.0, bnZ * bAmp));
    }

    // Soft terrain self-shadowing (prompt.md H.4)
    float vis = 1.0;
    float reach = 0.25;
    vec3 sOrig = p + N * 0.08;
    for (int i = 0; i < 48; i++) {
      vec3 a = sOrig + sun * reach;
      float g = a.y - height(a.xz);
      if (g <= 0.0) { vis = 0.0; break; }
      vis = min(vis, 9.0 * g / reach);
      if (vis < 0.005 || reach > 280.0) break;
      reach += clamp(g * 0.52, 0.12 + 0.045 * reach, 1.3 + 0.18 * reach);
    }
    vis = sat(vis);

    float cShad = 0.78 + 0.22 * band(0.30, 0.76, fbm3((q + cloudShift) * 0.0055));
    float nd = max(dot(N, sun), 0.0);
    vec3 halfV = normalize(sun - rd);
    float gravelSpec = pow(max(dot(N, halfV), 0.0), 28.0) * max(ts.eskerMask, ts.fanMask) * vis * nd * 0.18;

    vec3 surfAlb = neutral ? vec3(dot(albedo, vec3(0.2126, 0.7152, 0.0722))) : albedo;
    float contactAO = 1.0 - treeAO;
    vec3 illum = skyAmb * (0.46 + 0.54 * N.y) * contactAO
               + bounceCol * (0.50 - 0.50 * N.y) * contactAO
               + sunCol * nd * vis * cShad * (1.0 - 0.65 * treeAO);
    color = surfAlb * illum + sunCol * gravelSpec * cShad;

    // Subtle damp sky-sheen on the wet capillary shoreline right above WATER_Y so water contact is seamless!
    if (wetRim > 0.01 && depth <= 0.0) {
      vec3 reflS = reflect(rd, N);
      float fresS = 0.03 + 0.85 * pow(max(1.0 - sat(dot(-rd, N)), 1e-6), 5.0);
      vec3 shoreSky = skyColor(reflS, sun, loopAng, neutral, 0.72);
      color = mix(color, shoreSky * (0.76 + 0.24 * vis), fresS * wetRim * 0.42);
    }

    // Inter-drumlin kettle meltwater ponds (physically continuous shallow littoral transition, zero hard cut!)
    if (depth > 0.0) {
      float wFade = 1.0 - band(0.06, 0.65, footprint / 0.55);
      vec2 wShift = vec2(0.65 * cos(loopAng), 0.45 * sin(loopAng));
      vec2 wq = q * 0.62 + wShift;
      float wx = fbm3(wq + vec2(0.08, 0.0)) - fbm3(wq - vec2(0.08, 0.0));
      float wz = fbm3(wq + vec2(0.0, 0.08)) - fbm3(wq - vec2(0.0, 0.08));
      float slick = 0.45 + 0.55 * vnoise(q * 0.08 + wShift * 0.25);
      float ripDamp = band(0.02, 0.42, depth);
      vec3 wN = normalize(vec3(wx * 0.24 * slick * wFade * ripDamp, 1.0, wz * 0.24 * slick * wFade * ripDamp));
      vec3 refl = reflect(rd, wN);
      vec3 rSky = skyColor(refl, sun, loopAng, neutral, neutral ? 0.25 : 0.90);
      float fres = 0.04 + 0.90 * pow(max(1.0 - sat(dot(-rd, wN)), 1e-6), 5.0);

      // Beer-Lambert optical attenuation over actual submerged gravel/peat substrate (clear shallow rim!)
      vec3 wShallow = neutral ? vec3(0.22) : vec3(0.11, 0.145, 0.125);
      vec3 wDeep    = neutral ? vec3(0.13) : vec3(0.032, 0.078, 0.102);
      vec3 wTint    = mix(wShallow, wDeep, band(0.15, 1.45, depth));
      float trans   = exp(-depth / 1.35);
      vec3 subBed   = color * mix(0.94, 0.64, band(0.0, 0.85, depth));
      vec3 bedCol   = mix(wTint * (skyAmb + sunCol * 0.28), subBed, trans);

      // Reflection ramps smoothly from matching damp shoreline sheen into full Fresnel water reflection
      float reflBlend = fres * mix(0.32, 1.0, band(0.0, 0.52, depth));
      vec3 waterCol = mix(bedCol, rSky * (0.76 + 0.24 * vis), reflBlend);
      float sunGlint = pow(max(dot(refl, sun), 0.0), 320.0) * vis * cShad * ripDamp * (neutral ? 0.35 : 1.15);
      waterCol += sunCol * sunGlint;
      color = mix(subBed, waterCol, band(0.0, 0.26, depth));
    }

    // Subtle uOpen geomorphic axis overlay
    float openAmt = band(0.2, 0.6, uOpen);
    if (openAmt > 0.001 && uDebug == 0) {
      float iceStripes = 1.0 - band(0.0, 0.10, abs(fract(ic.y / 16.0) - 0.5));
      float eskLine = exp(-sq(ts.ec.n / 1.4));
      float elevLine = 1.0 - band(0.0, 0.07, abs(fract(ts.h / 5.0) - 0.5));
      vec3 ov = mix(color, vec3(0.20, 0.72, 0.95), iceStripes * band(2.0, 9.0, ts.drumlinH) * 0.38 * openAmt);
      ov = mix(ov, vec3(0.98, 0.54, 0.12), eskLine * 0.72 * openAmt);
      ov = mix(ov, vec3(0.92, 0.92, 0.94), elevLine * 0.18 * openAmt);
      color = ov;
    }

    float haze = 1.0 - exp(-t / HAZE);
    float sunS = max(dot(rd, sun), 0.0);
    vec3 fogCol = mix(neutral ? vec3(0.56) : vec3(0.38, 0.50, 0.68),
                      neutral ? vec3(0.68) : vec3(0.86, 0.72, 0.54), pow(max(sunS, 1e-6), 3.0) * 0.55);
    color = mix(color, fogCol, haze * 0.82);

    // --- Diagnostic Modes ---
    if (uDebug == 1) {
      float shade = 0.42 + 0.58 * sat(dot(N, sun) * 0.75 + 0.25);
      float iceLines = 1.0 - band(0.0, 0.08, abs(fract(ic.y / 14.0) - 0.5));
      float eskLines = 1.0 - band(0.0, 0.09, abs(fract(ts.ec.n / 4.5) - 0.5));
      float crossTicks = (1.0 - band(0.0, 0.08, abs(fract(ts.ec.s / 24.0) - 0.5))) * ts.eskerMask;

      vec3 iceCol = mix(vec3(0.10, 0.26, 0.52), vec3(0.18, 0.78, 0.92), sat(ts.drumlinH / 16.0));
      iceCol = mix(iceCol, vec3(0.55, 0.92, 1.0), ts.stossMask * 0.45 + iceLines * 0.45);
      if (rFar > 460.0) iceCol = vec3(0.26, 0.30, 0.38);
      if (depth > 0.0) iceCol = vec3(0.06, 0.14, 0.32);

      vec3 fanDiag = mix(vec3(0.92, 0.76, 0.18), vec3(0.98, 0.46, 0.08), ts.fanProx);
      vec3 eskDiag = mix(vec3(0.92, 0.34, 0.08), vec3(1.00, 0.88, 0.35), ts.crestMask);
      eskDiag = mix(eskDiag, vec3(1.0, 0.98, 0.92), crossTicks * 0.65 + eskLines * 0.35);

      vec3 dCol = mix(iceCol, fanDiag, band(0.12, 0.45, ts.fanMask));
      dCol = mix(dCol, eskDiag, band(0.12, 0.42, ts.eskerMask));
      color = dCol * shade;
    } else if (uDebug == 2) {
      float shade = 0.45 + 0.55 * sat(dot(N, sun) * 0.7 + 0.3);
      vec3 cls = vec3(0.24, 0.48, 0.34);
      if (ts.drumlinH > 3.5) cls = mix(vec3(0.28, 0.56, 0.36), vec3(0.45, 0.72, 0.44), sat((ts.drumlinH - 3.5) / 13.0));
      if (ts.fanMask > 0.18) cls = vec3(0.88, 0.68, 0.22);
      if (ts.eskerMask > 0.18) cls = vec3(0.88, 0.28, 0.18);
      if (rFar > 500.0) cls = vec3(0.42, 0.44, 0.52);
      if (depth > 0.0) cls = vec3(0.14, 0.44, 0.82);
      float distRing = 1.0 - band(0.0, 0.04, abs(fract(t / 50.0) - 0.5));
      float stepHeat = sat(float(steps) / float(maxSteps));
      cls = mix(cls, vec3(0.95, 0.95, 0.98), distRing * 0.32);
      cls = mix(cls, vec3(0.96, 0.18, 0.78), band(0.55, 0.95, stepHeat) * 0.5);
      color = cls * shade;
    }
  } else if (uDebug == 1) {
    color = vec3(0.16, 0.22, 0.30);
  } else if (uDebug == 2) {
    color = vec3(0.12, 0.16, 0.22);
  }

  if (uDebug == 0) {
    color = aces(color * 1.04);
  }

  vec3 outCol = pow(max(color, 0.0), vec3(1.0 / 2.2));
  if (neutral) {
    float l = dot(outCol, vec3(0.2126, 0.7152, 0.0722));
    outCol = vec3(l);
  }
  fragColor = vec4(outCol, 1.0);
}
