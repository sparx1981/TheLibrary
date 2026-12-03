import * as THREE from './vendor/three.module.js';
import { SoftwareRenderer } from './software-renderer.js';

const TAU = Math.PI * 2;

export const palettes = {
  nebula: {
    rings: [0x70eaff, 0xca67ff, 0x438aff, 0xff51cf, 0x9b7cff, 0x6fe4ff, 0x6958eb],
    halo: 0x593bdf, plasma: 0x4675ef, filament: 0xa955fa, spark: 0x88deff,
    orb: 0x8bdbff, white: 0xe6f7ff, sky: 0x14143a,
  },
  solar: {
    rings: [0xedff9b, 0xf0c850, 0x94e784, 0xf6bb55, 0xdbe768, 0x87f4b4, 0xaf9a51],
    halo: 0x6e653c, plasma: 0xb99c3b, filament: 0xcbad47, spark: 0xe5ff91,
    orb: 0xe6f696, white: 0xfff8d6, sky: 0x242318,
  },
  ember: {
    rings: [0xffca86, 0xff6a46, 0xf9558e, 0xff8c55, 0xd64971, 0xffba78, 0xd74950],
    halo: 0xa33062, plasma: 0xf16635, filament: 0xeb647c, spark: 0xffad80,
    orb: 0xff906c, white: 0xffe8d6, sky: 0x2e132a,
  },
};

function randomGenerator(seed) {
  return () => {
    seed = (Math.imul(1664525, seed) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
}

const skyVertex = /* glsl */ `
  varying vec3 vSky;
  void main() {
    vSky = normalize(position);
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const noise = /* glsl */ `
  float hash(vec3 p) {
    p = fract(p * 0.3183099 + vec3(0.1, 0.16, 0.13));
    p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
  }
  float noise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(mix(hash(i), hash(i+vec3(1,0,0)), f.x),
                   mix(hash(i+vec3(0,1,0)), hash(i+vec3(1,1,0)), f.x), f.y),
               mix(mix(hash(i+vec3(0,0,1)), hash(i+vec3(1,0,1)), f.x),
                   mix(hash(i+vec3(0,1,1)), hash(i+vec3(1,1,1)), f.x), f.y), f.z);
  }
`;

const skyFragment = /* glsl */ `
  varying vec3 vSky;
  uniform vec3 uSky;
  ${noise}
  void main() {
    vec3 dir = normalize(vSky);
    float band = exp(-pow((dir.y - 0.32*dir.x - 0.035) * 4.2, 2.0));
    vec3 site = dir * 8.4;
    float cloud = noise(site)*0.56 + noise(site*2.3)*0.28 + noise(site*5.1)*0.16;
    cloud = smoothstep(0.24, 0.84, cloud);
    float dust = noise(site*21.0) * noise(site*31.0);
    vec3 shade = vec3(0.00125, 0.00115, 0.0036);
    shade += uSky * (band * cloud * 0.24 + dust * 0.026);
    shade += vec3(0.003, 0.007, 0.022) * band * cloud * 0.36;
    gl_FragColor = vec4(shade, 1.0);
    #include <colorspace_fragment>
  }
`;

const pointVertex = /* glsl */ `
  attribute float size;
  attribute float shade;
  attribute float phase;
  uniform float uPixelRatio;
  uniform float uTime;
  uniform float uDepth;
  varying float vShade;
  varying float vPhase;
  void main() {
    vShade = shade;
    vPhase = phase;
    vec4 view = modelViewMatrix * vec4(position, 1.0);
    float perspective = clamp(uDepth / -view.z, 0.4, 1.7);
    gl_PointSize = max(1.0, size * uPixelRatio * perspective);
    gl_Position = projectionMatrix * view;
  }
`;

const pointFragment = /* glsl */ `
  varying float vShade;
  varying float vPhase;
  uniform vec3 uColorA;
  uniform vec3 uColorB;
  uniform float uTime;
  uniform float uGlow;
  void main() {
    vec2 xy = (gl_PointCoord - 0.5) * 2.0;
    float r = length(xy);
    float disc = exp(-r*r*6.1) * (1.0 - smoothstep(0.68, 1.0, r));
    float flare = exp(-min(abs(xy.x), abs(xy.y))*18.0) * pow(max(0.0, 1.0-r), 2.0);
    float twinkle = 0.72 + 0.28*sin(uTime*(1.1 + vShade) + vPhase*42.0);
    vec3 color = mix(uColorA, uColorB, vShade);
    gl_FragColor = vec4(color, (disc + flare*uGlow) * twinkle * (0.38 + vPhase*0.57));
    #include <colorspace_fragment>
  }
`;

function makePoints(count, fill, colorA, colorB, depth, glow) {
  const geometry = new THREE.BufferGeometry();
  const position = new Float32Array(count * 3);
  const size = new Float32Array(count);
  const shade = new Float32Array(count);
  const phase = new Float32Array(count);
  for (let i = 0; i < count; i++) {
    const sample = fill(i);
    position.set(sample.position, i * 3);
    size[i] = sample.size;
    shade[i] = sample.shade;
    phase[i] = sample.phase;
  }
  geometry.setAttribute('position', new THREE.BufferAttribute(position, 3));
  geometry.setAttribute('size', new THREE.BufferAttribute(size, 1));
  geometry.setAttribute('shade', new THREE.BufferAttribute(shade, 1));
  geometry.setAttribute('phase', new THREE.BufferAttribute(phase, 1));
  return new THREE.Points(geometry, new THREE.ShaderMaterial({
    vertexShader: pointVertex,
    fragmentShader: pointFragment,
    uniforms: {
      uColorA: { value: new THREE.Color(colorA) },
      uColorB: { value: new THREE.Color(colorB) },
      uPixelRatio: { value: 1 },
      uTime: { value: 0 },
      uDepth: { value: depth },
      uGlow: { value: glow },
    },
    depthWrite: false,
    transparent: true,
    blending: THREE.AdditiveBlending,
  }));
}

const ringVertex = /* glsl */ `
  varying vec2 vRing;
  void main() {
    vRing = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const ringFragment = /* glsl */ `
  varying vec2 vRing;
  uniform vec3 uColor;
  uniform float uTime;
  uniform float uOffset;
  uniform float uOpacity;
  uniform float uPulse;
  uniform float uDashes;
  uniform float uSoft;
  void main() {
    float angle = vRing.x * 6.2831853;
    float flow = angle - uTime*0.48 + uOffset;
    float wave = 0.36 + 0.64*pow(0.5 + 0.5*sin(flow*2.0), 2.0);
    float lead = pow(0.5 + 0.5*cos(flow), 20.0);
    float dash = mix(1.0, smoothstep(0.36, 0.69, fract(vRing.x*uDashes)), step(1.,uDashes));
    float across = (vRing.y-0.5)*2.0;
    float edge = mix(1.0, max(0.0, exp(-across*across*8.0)-0.0004), uSoft);
    vec3 color = mix(uColor, vec3(0.71,0.88,1.0), min(0.7, lead*0.32 + uPulse*0.48));
    gl_FragColor = vec4(color, edge*dash*min(1.0,uOpacity*(wave + lead*0.27 + uPulse*1.2)));
    #include <colorspace_fragment>
  }
`;

function ringMaterial(index, opacity, soft, dashes = 0) {
  return new THREE.ShaderMaterial({
    vertexShader: ringVertex,
    fragmentShader: ringFragment,
    uniforms: {
      uColor: { value: new THREE.Color() },
      uTime: { value: 0 },
      uOffset: { value: index * 3.327 },
      uOpacity: { value: opacity },
      uPulse: { value: 0 },
      uDashes: { value: dashes },
      uSoft: { value: soft ? 1 : 0 },
    },
    side: soft ? THREE.DoubleSide : THREE.FrontSide,
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
  });
}

function makeRibbon(radius, width, segments) {
  const geometry = new THREE.BufferGeometry();
  const position = [];
  const uv = [];
  const indices = [];
  for (let i = 0; i <= segments; i++) {
    const turn = i / segments;
    const angle = turn * TAU;
    for (const edge of [0, 1]) {
      const r = radius + (edge - 0.5) * width;
      position.push(Math.cos(angle) * r, Math.sin(angle) * r, 0);
      uv.push(turn, edge);
    }
    if (i < segments) {
      const k = i * 2;
      indices.push(k, k + 1, k + 2, k + 1, k + 3, k + 2);
    }
  }
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(position, 3));
  geometry.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  geometry.setIndex(indices);
  return geometry;
}

const volumeVertex = /* glsl */ `
  varying vec3 vPosition;
  void main() {
    vPosition = position;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const volumeFragment = /* glsl */ `
  varying vec3 vPosition;
  uniform vec3 uCamera;
  uniform vec3 uHalo;
  uniform vec3 uPlasma;
  uniform vec3 uFilament;
  uniform vec3 uWhite;
  uniform float uTime;
  uniform float uEnergy;
  ${noise}
  void main() {
    vec3 direction = normalize(vPosition - uCamera);
    float b = dot(uCamera, direction);
    float impact = dot(uCamera, uCamera) - b*b;
    float halfRay = sqrt(max(0.0, 1.0 - impact));
    float span = 2.0 * halfRay;
    float start = -b - halfRay;
    float aura = 0.0;
    float plasma = 0.0;
    float center = 0.0;
    float flow = 0.0;
    for (int i = 0; i < VOLUME_STEPS; i++) {
      float t = (float(i) + 0.5) / float(VOLUME_STEPS);
      vec3 p = uCamera + direction * (start + t*span);
      float spherical = dot(p, p);
      float disk = dot(p.xy, p.xy) + p.z*p.z*5.1;
      float radius = length(p.xy);
      float angle = atan(p.y, p.x);
      float spiral = angle*3.0 - radius*18.0 + p.z*5.0 - uTime*0.71;
      float grain = noise(p*9.0 + vec3(uTime*0.036, uTime*0.022, 0.0));
      float arms = pow(0.5 + 0.5*sin(spiral + 3.8*grain), 5.0);
      float edge = max(0.0, 1.0-spherical);
      aura += edge*edge * exp(-disk*2.0);
      plasma += exp(-disk*8.9) * mix(0.5, 1.4, grain);
      center += exp(-disk*36.0);
      flow += arms*edge*exp(-disk*4.2) * smoothstep(0.09, 0.31, radius) * (0.42 + grain*0.58);
    }
    float stepSize = span / float(VOLUME_STEPS);
    vec3 energy = (uHalo*aura*0.63 + uPlasma*plasma*1.5 + uWhite*center*7.1
      + uFilament*flow*1.65) * stepSize;
    energy *= 1.0 + uEnergy*0.50;
    energy = 1.0 - exp(-energy*1.55);
    gl_FragColor = vec4(energy, smoothstep(0.0, 0.22, span));
    #include <colorspace_fragment>
  }
`;

const orbVertex = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    vec4 center = modelViewMatrix * vec4(0.0, 0.0, 0.0, 1.0);
    float size = length(modelMatrix[0].xyz);
    center.xy += position.xy * size;
    gl_Position = projectionMatrix * center;
  }
`;

const orbFragment = /* glsl */ `
  uniform vec3 uColor;
  uniform float uStrength;
  varying vec2 vUv;
  void main() {
    vec2 p = 2.0*vUv - 1.0;
    float r = length(p);
    float center = exp(-r*r*25.0);
    float glow = exp(-r*r*6.5);
    float ray = exp(-min(abs(p.x), abs(p.y))*18.0) * pow(max(0.0, 1.0-r), 2.5);
    vec3 color = mix(uColor, vec3(0.92,0.98,1.0), center*0.83);
    gl_FragColor = vec4(color, (center*0.76 + glow*0.38 + ray*0.37)
      * (1.0-smoothstep(0.65,1.0,r))*uStrength);
    #include <colorspace_fragment>
  }
`;

const orbGeometry = new THREE.PlaneGeometry(1, 1);
const orbSolid = new THREE.SphereGeometry(1, 12, 8);

function makeOrb(size, strength, withCenter = true) {
  const group = new THREE.Group();
  const material = new THREE.ShaderMaterial({
    vertexShader: orbVertex,
    fragmentShader: orbFragment,
    uniforms: { uColor: { value: new THREE.Color() }, uStrength: { value: strength } },
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
  });
  const glow = new THREE.Mesh(orbGeometry, material);
  glow.scale.setScalar(size);
  group.add(glow);
  if (withCenter) {
    const core = new THREE.Mesh(orbSolid, new THREE.MeshBasicMaterial({
      color: 0xeaf7ff, transparent: true, depthWrite: false,
      blending: THREE.AdditiveBlending, opacity: 0.78,
    }));
    core.scale.setScalar(size * 0.075);
    group.add(core);
  }
  group.userData.light = material.uniforms.uColor.value;
  group.userData.strength = strength;
  return group;
}

const ringSpecs = [
  // Radius, tilt X, tilt Y, roll, precession rate, and opacity.
  [1.65, 0.73,  0.14, -0.52,  0.17, 0.48],
  [2.06, 0.24, -0.64,  0.64, -0.22, 0.70],
  [2.43, 0.64,  0.46,  0.19,  0.14, 0.66],
  [2.79, 0.36, -0.52, -0.32, -0.11, 0.83],
  [3.15, 0.71, -0.14,  0.36,  0.09, 0.50],
  [3.48, 0.27,  0.55, -0.42, -0.075, 0.60],
  [3.70, 0.29, -0.21,  0.27,  0.05, 0.16],
];

export class PortalScene {
  constructor(canvas, mobile) {
    const settings = { antialias: !mobile, alpha: false, powerPreference: 'high-performance' };
    const context = canvas.getContext('webgl2', settings);
    this.software = !context;
    this.renderer = context
      ? new THREE.WebGLRenderer({ canvas, context, ...settings })
      : new SoftwareRenderer(canvas, mobile);
    if (context) this.renderer.setClearColor(0x060611);
    this.scene = new THREE.Scene();
    this.camera = new THREE.PerspectiveCamera(42, 1, 0.1, 140);
    this.root = new THREE.Group();
    this.root.scale.set(0.9, 1.055, 1);
    this.scene.add(this.root);
    this.rng = randomGenerator(41029);
    this.mobile = mobile;
    this.makeSky();
    this.shootingStar = this.makeShootingStar();
    this.makeRings();
    this.makeVolume();
    this.makeSparks();
    this.liveOrbs = [];
    this.ripples = Array.from({ length: 12 }, () => this.makeRipple());
    this.setPalette('nebula');
  }

  makeSky() {
    const material = new THREE.ShaderMaterial({
      vertexShader: skyVertex,
      fragmentShader: skyFragment,
      uniforms: { uSky: { value: new THREE.Color() } },
      side: THREE.BackSide,
      depthWrite: false,
    });
    const sky = new THREE.Mesh(new THREE.SphereGeometry(86, 32, 20), material);
    sky.renderOrder = -2;
    this.scene.add(sky);
    this.skyColor = material.uniforms.uSky.value;

    const random = this.rng;
    this.stars = makePoints(this.mobile ? 2400 : 4600, () => {
      const z = random() * 2 - 1;
      const angle = random() * TAU;
      const belt = Math.sqrt(1 - z * z);
      const depth = 12 + random() * 64;
      const bright = random();
      return {
        position: [depth * belt * Math.cos(angle), depth * belt * Math.sin(angle), depth * z],
        shade: random(), phase: bright,
        size: bright > 0.97 ? 6 + random() * 6 : 1.65 + random() * 3.1,
      };
    }, 0x8f9acc, 0xf2e1ff, 54, 0.52);
    this.stars.renderOrder = -1;
    this.scene.add(this.stars);
  }

  makeShootingStar() {
    const head = makeOrb(0.53, 0.9, false);
    head.userData.light.setHex(0xc9dfff);
    head.renderOrder = -1;

    const geometry = new THREE.BufferGeometry();
    const position = new THREE.Float32BufferAttribute(new Float32Array(6), 3);
    geometry.setAttribute('position', position.setUsage(THREE.DynamicDrawUsage));
    const light = head.userData.light;
    geometry.setAttribute('color', new THREE.Float32BufferAttribute([0, 0, 0, light.r, light.g, light.b], 3));
    const trail = new THREE.Line(geometry, new THREE.LineBasicMaterial({
      vertexColors: true, transparent: true, depthWrite: false, blending: THREE.AdditiveBlending,
    }));
    trail.renderOrder = -1;
    trail.frustumCulled = false;
    head.visible = trail.visible = false;
    this.scene.add(head, trail);

    return {
      head, trail, from: new THREE.Vector3(), to: new THREE.Vector3(), tail: new THREE.Vector3(),
      startedAt: -Infinity, duration: 1, nextAt: 5 + Math.random() * 3,
    };
  }

  skyPosition(target, x, y) {
    const { left, top, width, height } = this.skyArea;
    target.set(2 * (left + x * width) - 1, 1 - 2 * (top + y * height), 0.5);
    target.unproject(this.camera).sub(this.camera.position);
    return target.multiplyScalar(-(this.distance + 32) / target.dot(viewDirection)).add(this.camera.position);
  }

  updateShootingStar(time, reduced) {
    const star = this.shootingStar;
    if (reduced) {
      star.startedAt = -Infinity;
      star.head.visible = star.trail.visible = false;
      return;
    }
    if (time >= star.nextAt) {
      const side = Math.random() < 0.5 ? -1 : 1;
      this.skyPosition(star.from, 0.5 + side * (0.38 + Math.random() * 0.06), 0.06 + Math.random() * 0.16);
      this.skyPosition(star.to, 0.5 + side * (0.16 + Math.random() * 0.09), 0.31 + Math.random() * 0.12);
      star.startedAt = time;
      star.duration = 0.95 + Math.random() * 0.25;
      star.nextAt = time + 8 + Math.random() * 7;
    }
    const progress = (time - star.startedAt) / star.duration;
    star.head.visible = star.trail.visible = progress < 1;
    if (!star.head.visible) return;

    const fade = THREE.MathUtils.smoothstep(progress, 0, 0.14)
      * (1 - THREE.MathUtils.smoothstep(progress, 0.56, 1));
    star.head.position.lerpVectors(star.from, star.to, progress);
    star.tail.lerpVectors(star.from, star.to, Math.max(0, progress - 0.30));
    star.head.children[0].material.uniforms.uStrength.value = star.head.userData.strength * fade;
    star.trail.material.opacity = fade * 0.7;
    const position = star.trail.geometry.attributes.position;
    position.setXYZ(0, star.tail.x, star.tail.y, star.tail.z);
    position.setXYZ(1, star.head.position.x, star.head.position.y, star.head.position.z);
    position.needsUpdate = true;
  }

  makeRings() {
    const random = this.rng;
    this.rings = ringSpecs.map(([radius, x, y, roll, rate, opacity], index) => {
      const segmentCount = this.mobile ? 144 : 208;
      const group = new THREE.Group();
      group.rotation.order = 'ZYX';
      const dashed = index === 6;
      const narrow = ringMaterial(index, opacity, false, dashed ? 108 : 0);
      const soft = ringMaterial(index, opacity * 0.40, true, dashed ? 108 : 0);
      const tube = new THREE.Mesh(new THREE.TorusGeometry(radius, dashed ? 0.005 : 0.0085, 6, segmentCount), narrow);
      const rim = new THREE.Mesh(makeRibbon(radius, dashed ? 0.05 : 0.146, segmentCount), soft);
      group.add(tube, rim);
      this.root.add(group);

      const ringDust = makePoints(dashed ? 24 : 32, () => {
        const angle = random() * TAU;
        const r = radius + (random() - 0.5) * 0.14;
        return {
          position: [r * Math.cos(angle), r * Math.sin(angle), (random() - 0.5) * 0.09],
          size: 2.5 + random() * (dashed ? 2.2 : 5.9), shade: random(), phase: random(),
        };
      }, 0xffffff, 0xffffff, 11, 0.13);
      group.add(ringDust);
      return { group, tube, rim, ringDust, x, y, roll, rate, radius };
    });
  }

  makeVolume() {
    const material = new THREE.ShaderMaterial({
      vertexShader: volumeVertex,
      fragmentShader: volumeFragment,
      defines: { VOLUME_STEPS: this.mobile ? 11 : 17 },
      uniforms: {
        uCamera: { value: new THREE.Vector3() }, uTime: { value: 0 }, uEnergy: { value: 0 },
        uHalo: { value: new THREE.Color() }, uPlasma: { value: new THREE.Color() },
        uFilament: { value: new THREE.Color() }, uWhite: { value: new THREE.Color() },
      },
      blending: THREE.AdditiveBlending,
      transparent: true,
      depthWrite: false,
    });
    this.volume = new THREE.Mesh(new THREE.SphereGeometry(1, 40, 30), material);
    this.volume.scale.set(2.91, 2.94, 2.08);
    this.root.add(this.volume);
  }

  makeSparks() {
    const random = this.rng;
    this.sparks = makePoints(this.mobile ? 160 : 280, () => {
      const angle = random() * TAU;
      const radius = 0.3 + Math.pow(random(), 0.53) * 3.62;
      return {
        position: [Math.cos(angle) * radius, Math.sin(angle) * radius, (random() - 0.5) * (3.3 - radius * 0.35)],
        size: 2.6 + Math.pow(random(), 2) * 8.8, shade: random(), phase: random(),
      };
    }, 0xffffff, 0xffffff, 11, 0.22);
    this.root.add(this.sparks);

    this.drifters = Array.from({ length: this.mobile ? 4 : 6 }, (_, i) => {
      const orb = makeOrb(0.19 + random() * 0.16, 0.44 + random() * 0.49);
      this.root.add(orb);
      return { orb, seed: i * 2.16 + 0.55, radius: 2 + random() * 1.55, speed: 0.18 + random() * 0.19 };
    });
  }

  makeRipple() {
    const material = ringMaterial(0, 0, true);
    const mesh = new THREE.Mesh(makeRibbon(1, 0.106, this.mobile ? 80 : 112), material);
    mesh.visible = false;
    this.root.add(mesh);
    return { mesh, start: -10 };
  }

  setPalette(name) {
    this.palette = palettes[name];
    const { sky, rings, spark, halo, plasma, filament, orb, white } = this.palette;
    this.skyColor.setHex(sky);
    this.rings.forEach(({ tube, rim, ringDust }, i) => {
      tube.material.uniforms.uColor.value.setHex(rings[i]);
      rim.material.uniforms.uColor.value.setHex(rings[i]);
      ringDust.material.uniforms.uColorA.value.setHex(rings[i]);
      ringDust.material.uniforms.uColorB.value.setHex(spark);
    });
    const uniforms = this.volume.material.uniforms;
    uniforms.uHalo.value.setHex(halo);
    uniforms.uPlasma.value.setHex(plasma);
    uniforms.uFilament.value.setHex(filament);
    uniforms.uWhite.value.setHex(white);
    this.sparks.material.uniforms.uColorA.value.setHex(filament);
    this.sparks.material.uniforms.uColorB.value.setHex(spark);
    for (const { orb: light } of this.drifters) light.userData.light.setHex(orb);
  }

  resize(width, height, stage) {
    const limit = this.mobile ? 1.35 : 1.65;
    const pixelRatio = Math.min(window.devicePixelRatio || 1, limit, Math.sqrt(3100000 / (width * height)));
    this.renderer.setPixelRatio(pixelRatio);
    this.renderer.setSize(width, height, false);
    this.camera.aspect = width / height;
    const centerX = stage.left + stage.width / 2;
    const centerY = stage.top + stage.height / 2;
    this.camera.setViewOffset(width, height, width / 2 - centerX, height / 2 - centerY, width, height);
    this.skyArea = { left: stage.left / width, top: stage.top / height, width: stage.width / width, height: stage.height / height };
    const projectedHeight = Math.min(stage.height * 0.99, 660);
    const projectedWidth = Math.min(stage.width * 0.99, 660);
    const viewScale = height / (2 * Math.tan(THREE.MathUtils.degToRad(this.camera.fov / 2)));
    this.distance = Math.max(8, viewScale * Math.max(7.72 / projectedHeight, 7.03 / projectedWidth));
    for (const points of [this.stars, this.sparks, ...this.rings.map(({ ringDust }) => ringDust)]) {
      points.material.uniforms.uPixelRatio.value = this.renderer.getPixelRatio();
      if (points !== this.stars) points.material.uniforms.uDepth.value = this.distance;
    }
  }

  view(theta, phi) {
    this.camera.position.setFromSphericalCoords(this.distance, phi, theta);
    this.camera.lookAt(0, 0, 0);
    viewDirection.copy(this.camera.position).normalize();
    this.camera.updateMatrixWorld();
  }

  addOrb(start, time, duration, direction) {
    const orb = makeOrb(0.64, 1.10);
    orb.userData.light.setHex(this.palette.orb);
    const trailLength = this.mobile ? 23 : 33;
    const trail = makePoints(trailLength, (i) => {
      const fraction = i / (trailLength - 1);
      return { position: [0, 0, 0], size: 1.6 + fraction * 6, shade: fraction, phase: fraction };
    }, this.palette.filament, this.palette.orb, this.distance, 0.05);
    trail.material.uniforms.uPixelRatio.value = this.renderer.getPixelRatio();
    trail.frustumCulled = false;
    orb.visible = false;
    trail.visible = false;
    this.root.add(orb, trail);

    const radius = Math.hypot(start.x, start.y);
    const angle = radius > 0.01 ? Math.atan2(start.y, start.x) : Math.PI / 7;
    const flight = { orb, trail, startTime: time, duration, origin: start, radius, angle, direction };
    this.liveOrbs.push(flight);
    while (this.liveOrbs.length > 20) this.removeOrb(this.liveOrbs[0]);
    return flight;
  }

  removeOrb(flight) {
    flight.orb.removeFromParent();
    flight.trail.removeFromParent();
    for (const child of flight.orb.children) child.material.dispose();
    flight.trail.geometry.dispose();
    flight.trail.material.dispose();
    this.liveOrbs.splice(this.liveOrbs.indexOf(flight), 1);
  }

  ripple(now) {
    const ripple = this.ripples.reduce((oldest, current) => current.start < oldest.start ? current : oldest);
    ripple.start = now;
    ripple.mesh.material.uniforms.uColor.value.setHex(this.palette.spark);
    ripple.mesh.rotation.set((this.rng() - 0.5) * 0.5, (this.rng() - 0.5) * 0.65, this.rng() * TAU);
  }

  clearEffects() {
    while (this.liveOrbs.length) this.removeOrb(this.liveOrbs[0]);
    for (const ripple of this.ripples) {
      ripple.start = -10;
      ripple.mesh.visible = false;
    }
  }

  shadeOrb(orb) {
    lightPosition.copy(orb.position).multiply(this.root.scale);
    const depth = viewDirection.dot(lightPosition);
    const offset = Math.sqrt(Math.max(0, lightPosition.lengthSq() - depth * depth));
    const opacity = 1 - 0.84 * THREE.MathUtils.smoothstep(-depth, 0.55, 1.85)
      * (1 - THREE.MathUtils.smoothstep(offset, 0.42, 1.62));
    const [glow, core] = orb.children;
    glow.material.uniforms.uStrength.value = orb.userData.strength * opacity;
    if (core) core.material.opacity = 0.78 * opacity;
  }

  render(now, idleTime, energy, reduced) {
    const ringEnergy = this.ripples.flatMap(({ mesh, start }) => {
      const progress = (now - start) / 0.96;
      mesh.visible = !reduced && progress >= 0 && progress < 1;
      if (!mesh.visible) return [];
      const eased = 1 - (1 - progress) ** 1.63;
      const radius = 0.55 + eased * 3.37;
      mesh.scale.set(radius, radius, radius);
      mesh.material.uniforms.uOpacity.value = Math.sin(progress * Math.PI) * (0.80 - progress * 0.32);
      return [{ radius, strength: (1 - progress) * 1.48 }];
    });

    for (const ring of this.rings) {
      const { group, tube, rim, ringDust, x, y, roll, rate, radius } = ring;
      const time = idleTime * rate;
      group.rotation.set(x + Math.sin(time + roll) * 0.13, y + Math.sin(time * 0.77) * 0.20, roll + time * 0.42);
      tube.rotation.z = time * 1.17;
      rim.rotation.z = tube.rotation.z;
      ringDust.rotation.z = time * 1.69;
      ringDust.material.uniforms.uTime.value = idleTime;
      const flash = ringEnergy.reduce((value, wave) => value + wave.strength * Math.max(0, 1 - Math.abs(radius - wave.radius) / 0.62), 0);
      for (const part of [tube, rim]) {
        part.material.uniforms.uTime.value = idleTime * (0.48 + Math.abs(rate) * 3.4);
        part.material.uniforms.uPulse.value = Math.min(1.5, flash);
      }
    }
    this.stars.material.uniforms.uTime.value = idleTime;
    this.updateShootingStar(idleTime, reduced);
    this.sparks.material.uniforms.uTime.value = idleTime;
    this.sparks.rotation.set(0.06 * Math.sin(idleTime * 0.16), idleTime * 0.038, idleTime * -0.079);
    for (const { orb, seed, radius, speed } of this.drifters) {
      const t = idleTime * speed + seed;
      orb.position.set(Math.cos(t) * radius, Math.sin(t) * radius, 1.42 * Math.sin(t * 1.1 + seed));
      this.shadeOrb(orb);
    }
    for (const flight of this.liveOrbs) {
      updateFlight(flight, now);
      if (flight.orb.visible) this.shadeOrb(flight.orb);
    }

    const volumeUniforms = this.volume.material.uniforms;
    volumeUniforms.uCamera.value.copy(this.camera.position);
    this.volume.worldToLocal(volumeUniforms.uCamera.value);
    volumeUniforms.uTime.value = idleTime;
    volumeUniforms.uEnergy.value = energy;
    if (this.software) this.renderer.draw(this);
    else this.renderer.render(this.scene, this.camera);
  }
}

function flightPoint(flight, progress, position) {
  const firstArc = Math.min(progress / 0.49, 1);
  const inward = Math.max(0, (progress - 0.49) / 0.51);
  const rim = Math.min(3.42, Math.max(2.46, flight.radius));
  const approach = Math.sin(firstArc * Math.PI / 2);
  const radius = THREE.MathUtils.lerp(flight.radius, rim, approach) * (1 - inward ** 1.48);
  const angle = flight.angle + flight.direction * (firstArc * 1.47 + inward * 2.57);
  const z = THREE.MathUtils.lerp(flight.origin.z, 0.86 * flight.direction, firstArc) * (1 - inward);
  position.set(Math.cos(angle) * radius, Math.sin(angle) * radius, z + Math.sin(progress * Math.PI * 2) * 0.38);
}

const tailPosition = new THREE.Vector3();
const viewDirection = new THREE.Vector3();
const lightPosition = new THREE.Vector3();

function updateFlight(flight, now) {
  const progress = (now - flight.startTime) / flight.duration;
  flight.orb.visible = flight.trail.visible = progress >= 0 && progress < 1;
  if (!flight.orb.visible) return;
  flightPoint(flight, progress, flight.orb.position);
  const tail = flight.trail.geometry.attributes.position;
  for (let i = 0; i < tail.count; i++) {
    const age = 1 - i / (tail.count - 1);
    flightPoint(flight, Math.max(0, progress - age * 0.17), tailPosition);
    tail.setXYZ(i, tailPosition.x, tailPosition.y, tailPosition.z);
  }
  tail.needsUpdate = true;
}
