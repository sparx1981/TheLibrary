import { arrangements, chamberChorus } from './arrangements.js';
import { applyStudioPalette } from './studio-palettes.js';
import { defaultLighting, validateLighting } from './lighting-settings.js';
import { defaultMaterials, validateMaterials } from './material-settings.js';
import { defaultPaletteLibrary, validatePaletteLibrary, libraryPalettes } from './palette-library.js';
export const DEFAULT_CAMERA = { yaw: 23, elevation: 24, distance: 13.8, minDistance: .75, maxDistance: 600, offsetX: 0, offsetY: 0, offsetZ: 0 };
const backgroundFields = (start, stop) => ({
  backgroundStart: ['Paper color', start],
  backgroundStop: ['Paper tint', stop],
});

export const fields = {
  generation: { seed: ['Seed', 21, 0, 0xffffffff, 1] },
  motion: {
    playing: ['Playing', true], speed: ['Motion speed (×)', 1, .25, 3, .05],
    transitionSeconds: ['State transition (seconds)', 5, .1, 10, .1],
    coilTurns: ['Turns at full coil', 2.4, 0, 3, .05],
    coilRadius: ['Coil width (%)', 92, 0, 96, 1],
    coilRate: ['Winding speed (turns per bar)', .6, -1.5, 1.5, .05],
    spreadSize: ['Spread size', 6, 1, 10, .1],
    spreadRotation: ['Spread rotation (°/second)', 24, -90, 90, 1],
    spreadWinding: ['Spread opening winding (% of Rollercoaster)', 30, 0, 100, 1],
    flightHeight: ['Flight height', 15, 0, 32, .5],
  },
  physics: {
    jointStiffness: ['Joint spring stiffness (Hz)', 1.75, 0, 20, .05],
    jointBendLimit: ['Joint bend limit (°)', 60, 0, 180, 1],
    jointTwistMin: ['Joint twist minimum (°)', -90, -180, 0, 1],
    jointTwistMax: ['Joint twist maximum (°)', 90, 0, 180, 1],
    dropGravity: ['Drop gravity', 32, 0, 80, .1],
    gravity: ['Standing gravity', 10, 0, 40, .1],
    swayGravity: ['Sway gravity', 10, 0, 40, .1],
    marchGravity: ['Marching gravity', 10, 0, 40, .1],
    flightGravity: ['Rollercoaster gravity', 1.2, 0, 40, .1],
    spreadGravity: ['Spread gravity', 1.2, 0, 40, .1],
    boltFriction: ['Bolt friction', .68, 0, 2, .01],
    groundFriction: ['Ground friction', .68, 0, 2, .01],
    groundSize: ['Minimum ground width', 200, 8, 2000, 'any'],
    linearDamping: ['Linear damping', .38, 0, 8, .01],
    angularDamping: ['Angular damping', .78, 0, 12, .01],
    restitution: ['Bounce', .12, 0, 1, .01],
    standingLift: ['Standing lift (% of weight)', 94, 0, 99, 1],
    noodlePull: ['Noodle pull (×)', 1, 0, 3, .05],
    flightStiffness: ['Flight point stiffness', 80, 0, 240, 1],
    flightDamping: ['Flight point damping ratio', .8, 0, 2, .05],
    marchStride: ['March stride', .6, 0, 1.2, .05],
    marchSway: ['March sway', 4.5, 0, 8, .1],
    marchHeight: ['March bone height (%)', 45, 10, 100, 1],
    marchBoneLength: ['March bone length (%)', 33, 10, 100, 1],
  },
  drafting: { darkMode: ['Dark Mode', true] },
  darkPalette: backgroundFields('#000000', '#000000'),
  studio: { ...backgroundFields('#fffdf7', '#f0e9d9'), exposure: ['Exposure', 1, .1, 3, .01], shadowOpacity: ['Shadow opacity', .48, 0, 1, .01] },
  bloom: { enabled: ['Enable bloom', false], strength: ['Bloom strength', .85, 0, 4, .05], radius: ['Bloom radius', .45, 0, 1, .01], threshold: ['Bloom threshold', 1.4, 0, 3, .01] },
  focus: { enabled: ['Tilt blur', false], tilt: ['Sharp band angle °', 0, -85, 85, 1], band: ['Sharp band half-width', .18, .02, .5, .01], strength: ['Blur amount', 1.5, 0, 8, .1], offset: ['Band vertical offset', 0, -.5, .5, .01] },
  audio: {
    enabled: ['Sound', true], volume: ['Master volume', .3, 0, 1, .01],
    arrangement: ['Arrangement', chamberChorus, arrangements],
  },
  visibility: { fps: ['Show frame-rate meter', false], noodle: ['Show noodle wireframe', false] },
  cameraDamping: {
    position: ['Position damping (seconds)', .35, 0, 3, .01],
    aim: ['Aim damping (seconds)', .35, 0, 3, .01],
  },
  camera: {
    yaw: ['Yaw', DEFAULT_CAMERA.yaw, -360, 360, .1], elevation: ['Elevation', DEFAULT_CAMERA.elevation, -85, 85, .1],
    distance: ['Distance', DEFAULT_CAMERA.distance, .1, 10000, 'any'],
    minDistance: ['Minimum distance', DEFAULT_CAMERA.minDistance, .1, 10000, 'any'],
    maxDistance: ['Maximum distance', DEFAULT_CAMERA.maxDistance, .1, 10000, 'any'],
    offsetX: ['Target X', 0, -200, 200, .01],
    offsetY: ['Target Y', 0, -200, 200, .01], offsetZ: ['Target Z', 0, -200, 200, .01],
  },
};


export function defaultSetup() {
  const result = Object.fromEntries(Object.entries(fields).map(([group, entries]) => [group,
    Object.fromEntries(Object.entries(entries).map(([key, [, initial]]) => [key, initial]))]));
  result.version = 2;
  result.sketch = '21-bolt';
  result.lighting = defaultLighting(); result.materials = defaultMaterials();
  result.lighting.spotlight.enabled = false;
  result.lighting.directional.enabled = true;
  Object.assign(result.lighting.directional, { intensity: 2.05, offsetX: -8, height: 7, offsetZ: 1.5 });
  Object.assign(result.lighting.fill, { enabled: true, color: '#e4edff', intensity: .65, offsetX: 5, height: 4, offsetZ: -7 });
  result.lighting.hemisphere.intensity = .72;
  result.lighting.environment.intensity = .78;
  Object.assign(result.lighting.occlusion, { enabled: false, intensity: .35, radius: .16 });
  result.paletteLibrary = defaultPaletteLibrary();
  result.paletteId = 'ink';
  result.lighting = applyStudioPalette(result.lighting, result.paletteId);
  return result;
}
export function validateSetup(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw Error('Invalid setup.');
  if (value.sketch !== undefined && value.sketch !== '21-bolt') throw Error('Expected a 21-bolt setup file.');
  if (value.version !== undefined && ![0, 1, 2].includes(value.version)) throw Error('Unsupported setup version.');
  const result = defaultSetup();
  if ((value.version ?? 0) < 1) {
    const motion = value.motion ?? {};
    value = { ...value, motion: { ...motion, speed: motion.speed ?? motion.windSpeed ?? motion.feedSpeed ?? motion.weaveSpeed } };
    for (const group of ['studio', 'darkPalette']) {
      const color = value[group]?.background;
      if (typeof color === 'string') value[group] = { backgroundStart: color, ...value[group] };
    }
  }
  if (['Willow Harp','Processional Brass','Singing Iron'].includes(value.audio?.arrangement)) {
    value = {...value, audio:{...value.audio, arrangement:chamberChorus}};
  }
  const savedPhysics = value.physics;
  if (savedPhysics?.gravity !== undefined) result.physics.marchGravity = savedPhysics.gravity;
  if (savedPhysics?.gravity !== undefined) result.physics.swayGravity = savedPhysics.gravity;
  if (savedPhysics?.flightGravity !== undefined) result.physics.spreadGravity = savedPhysics.flightGravity;
  if (savedPhysics?.friction !== undefined) {
    value = { ...value, physics: {
      ...savedPhysics,
      boltFriction: savedPhysics.boltFriction ?? savedPhysics.friction,
      groundFriction: savedPhysics.groundFriction ?? savedPhysics.friction,
    }};
  }
  for (const [group, entries] of Object.entries(fields)) for (const [key, [, initial, min, max, step]] of Object.entries(entries)) {
    const x = value[group]?.[key] ?? result[group][key];
    const valid = Array.isArray(min) ? min.includes(x)
      : typeof initial === 'number' ? Number.isFinite(x) && x >= min && x <= max && (step !== 1 || Number.isInteger(x))
      : typeof initial === 'boolean' ? typeof x === 'boolean' : typeof x === 'string' && /^#[0-9a-f]{6}$/i.test(x);
    if (!valid) throw Error(`Invalid ${group}.${key}.`);
    result[group][key] = x;
  }
  const camera = result.camera;
  if (camera.minDistance > camera.maxDistance) throw Error('Minimum camera distance exceeds maximum distance.');
  camera.distance = Math.min(camera.maxDistance, Math.max(camera.minDistance, camera.distance));
  result.lighting = validateLighting(Object.fromEntries(Object.entries(result.lighting).map(([key, defaults]) => [key, { ...defaults, ...value.lighting?.[key] }])));
  result.materials = validateMaterials(value.materials);
  if ((value.version ?? 0) < 2 && result.materials.body.color === '#f8f4e9') {
    result.materials.body.color = '#ffffff';
  }
  result.paletteLibrary = validatePaletteLibrary(value.paletteLibrary ?? result.paletteLibrary);
  result.paletteId = value.paletteId ?? result.paletteId;
  if (!libraryPalettes(result.paletteLibrary).some(p => p.id === result.paletteId)) throw Error('Invalid palette.');
  return result;
}
