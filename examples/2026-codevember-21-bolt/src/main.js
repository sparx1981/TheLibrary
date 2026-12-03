import { attachPlayerBridge } from './player-bridge.js';
// Studio shell inherited from 20-cocoon.
import './style.css';
import './mesh-style.css';
import {
  Color, NeutralToneMapping, DirectionalLight, HemisphereLight, PCFShadowMap,
  PerspectiveCamera, PMREMGenerator, Scene, SpotLight, SRGBColorSpace, Vector3, WebGLRenderer,
} from 'three';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { applyCameraView, captureCameraView, configureOrbitInputs } from './camera.js';
import { initPhysics } from './physics.js';
import { createScore } from './score.js';
import { CHORUS_BARS } from './score-cues.js';
import { createScoreTimeline } from './score-timeline.js';
import { VERTICAL_FOV } from './noodle-camera.js';
import { createBoltPile } from './bolt-pile.js';
import { FLOOR, SCENE_SCALE } from './bolt-choreography.js';
import { createControls } from './controls.js';
import { defaultSetup, validateSetup, DEFAULT_CAMERA } from './settings.js';
import { requestSetup } from './persistence.js';
import { libraryPalettes } from './palette-library.js';

import { createShadowFollow } from './shadows.js';
import { applyStudioLighting, bindLightingControls } from './lighting-controls.js';
import { drawerRequested } from './drawer-url.js';
import { bindMaterialControls } from './material-controls.js';
import { applyStudioPalette } from './studio-palettes.js';
import { createSceneEffects } from './scene-effects.js';
let settings = defaultSetup(), setupLoadError;
try { settings = await requestSetup(); } catch (error) { setupLoadError = error.message; console.warn(error.message); }
const score = createScore();
const [standingNotes] = await Promise.all([
  score.prepareNotes().catch(error => { console.warn(error); return []; }),
  initPhysics(),
]);
const canvas = document.querySelector('canvas');
const renderer = new WebGLRenderer({ canvas, antialias: true, stencil: true, powerPreference: 'high-performance' });
renderer.localClippingEnabled = true;
renderer.setPixelRatio(Math.min(devicePixelRatio, 1.5)); renderer.outputColorSpace = SRGBColorSpace;
renderer.toneMapping = NeutralToneMapping; renderer.toneMappingExposure = .9;
renderer.shadowMap.enabled = true; renderer.shadowMap.type = PCFShadowMap;
const scene = new Scene();
const paperTint = new Color();
scene.background = new Color();
// Preserve the studio camera range.
const camera = new PerspectiveCamera(VERTICAL_FOV, innerWidth / innerHeight, .1, 900);
const groundCamera = camera.clone();
const orbit = new OrbitControls(groundCamera, canvas);
configureOrbitInputs(orbit);
orbit.minPolarAngle = .09; orbit.maxPolarAngle = Math.PI - .09;
const cameraOrigin = new Vector3(0,(FLOOR+2)*SCENE_SCALE,0);
const pmrem = new PMREMGenerator(renderer), room = new RoomEnvironment();
let environmentBlur = settings.lighting.environment.blur;
let environment = pmrem.fromScene(room, environmentBlur); scene.environment = environment.texture;
function configureEnvironment() {
  const blur = settings.lighting.environment.blur;
  if (blur === environmentBlur) return;
  const previous = environment;
  environment = pmrem.fromScene(room, blur); environmentBlur = blur;
  scene.environment = environment.texture;
  previous.dispose();
}
const hemisphere = new HemisphereLight('#fff8ed', '#7e8b9d', 1.4); scene.add(hemisphere);
const light = new DirectionalLight('#fff5df', 3.1);
light.position.set(-8, 18, 10); light.castShadow = true; light.shadow.mapSize.set(2048, 2048);
Object.assign(light.shadow.camera, { left: -7, right: 7, top: 7, bottom: -7, near: .5, far: 900 });
light.shadow.camera.updateProjectionMatrix();
light.shadow.bias = -.00015; light.shadow.normalBias = .04; light.shadow.radius = 3;
scene.add(light, light.target);
const lightOffset = new Vector3();
const followShadow = createShadowFollow(light, () => { const l = settings.lighting.directional; return lightOffset.set(l.offsetX, l.height, l.offsetZ); });
const fill = new DirectionalLight('#c0e4ff', 1.1); fill.position.set(12, 8, -10);
fill.shadow.mapSize.set(2048, 2048); Object.assign(fill.shadow.camera, { left: -7, right: 7, top: 7, bottom: -7, near: .5, far: 900 });
fill.shadow.camera.updateProjectionMatrix();
scene.add(fill, fill.target);
const spotlight = new SpotLight(); spotlight.shadow.mapSize.set(2048, 2048);
spotlight.shadow.camera.near = 1; spotlight.shadow.camera.far = 240; scene.add(spotlight, spotlight.target);
const effects = createSceneEffects(renderer, scene, camera, { clampBeauty: false });

let simulation;
function rebuild(next) {
  const candidate = createBoltPile(next,standingNotes);
  candidate.resize(innerWidth, innerHeight);
  simulation?.dispose();
  simulation = candidate;
  scene.add(simulation.root);
  invalidateShadows();
  score.reset();
}
rebuild(settings);
let controls, lightingControls, materialControls;
const lights = { directional: light, hemisphere, spotlight, fill };
const finished = () => simulation.finished && score.finished;
const playing = () => settings.motion.playing && !finished();
const running = () => playing() && !document.hidden;

function seek(cycle) {
  if (!Number.isFinite(cycle)) return;
  const target = Math.max(0,Math.min(CHORUS_BARS,cycle));
  score.seek(target);
  simulation.seek(target);
  syncSound();
  timeline?.update(target,playing(),simulation.activeCue);
  controls?.set(settings);
}

function syncSound() {
  score.configure(settings.audio, running(), settings.motion.speed);
}

function selectCue(cue) {
  simulation.selectCue(cue);
  timeline?.update(score.cycle,playing(),simulation.activeCue);
}

function invalidateShadows() {
  for (const source of [light, fill, spotlight]) {
    source.shadow.autoUpdate = false;
    if (source.castShadow) source.shadow.needsUpdate = true;
  }
}

function configure(restoreCamera = false) {
  simulation.configure(settings);
  syncSound();
  if (restoreCamera) applyCameraView(settings.camera, groundCamera, orbit, cameraOrigin);
  const paper = settings.drafting.darkMode ? settings.darkPalette : settings.studio;
  scene.background.set(paper.backgroundStart).lerp(paperTint.set(paper.backgroundStop),.5);
  renderer.toneMappingExposure = settings.studio.exposure;
  materialControls?.set(settings.materials);
  configureEnvironment();
  const env = settings.lighting.environment;
  scene.environmentRotation.y = env.rotation * Math.PI / 180;
  scene.environmentIntensity = env.enabled ? env.intensity : 0;
  applyStudioLighting(settings.lighting, lights, orbit.target);
  lightingControls?.set(settings.lighting);
  for (const source of [light, fill, spotlight]) {
    source.shadow.intensity = settings.studio.shadowOpacity;
  }
  invalidateShadows();
  effects.configure(settings.lighting.occlusion);
  effects.configureBloom(settings.bloom);
  effects.configureFocus(settings.focus);
  if (settings.visibility.fps && !controls) mountControls();
  controls?.set(settings);
}

function restore(value) {
  const next = validateSetup(value);
  rebuild(next);
  settings = next;
  document.activeElement?.blur();
  configure(true);
  controls?.set(settings,true);
  controls?.syncPalette();
}

function change(group, key, value) {
  const next = { ...settings, [group]: { ...settings[group], [key]: value } };
  settings = validateSetup(next);
  if (group === 'physics') {
    simulation.configurePhysics(settings.physics);
    controls?.set(settings);
  } else if (group === 'cameraDamping') {
    simulation.shot.setDamping(settings.cameraDamping);
    controls?.set(settings);
  } else if (group === 'motion') {
    simulation.configureMotion(settings.motion);
    if (key==='playing' || key==='speed') syncSound();
    controls?.set(settings);
  } else if (group === 'audio') {
    syncSound();
    controls?.set(settings);
  } else configure(group === 'camera');
  controls?.status('Unsaved changes');
}

function render() {
  const shot = simulation.shot;
  shot.setBase(groundCamera.position,orbit.target);
  orbit.enabled = !shot.mounted;
  if (camera.far !== groundCamera.far) {
    camera.far = groundCamera.far;
    camera.updateProjectionMatrix();
  }
  camera.position.copy(shot.position);
  camera.lookAt(shot.target);
  camera.updateMatrixWorld();
  followShadow(shot.target);
  effects.render(shot.target);
}

function setPlaying(value) {
  if (value === playing()) return;
  if (value && finished()) rebuild(settings);
  if (settings.motion.playing !== value) change('motion', 'playing', value);
  else {
    syncSound();
    controls?.set(settings);
  }
}

function captureSetup() {
  return { ...settings, camera:captureCameraView(groundCamera,orbit,cameraOrigin) };
}

const actions = {
  change,
  applySeed(generation) {
    const next=validateSetup({...settings,generation});
    rebuild(next);
    settings=next;
    syncSound();controls?.set(settings,true);
    controls?.status('Bolts restarted. Unsaved changes.');
  },
  async save() {
    if(controls?.seedDraft)actions.applySeed(controls.seedDraft);
    settings = captureSetup();
    const saved = await requestSetup('PUT', settings);
    controls?.status(import.meta.env.PROD ? 'Saved on this device.' : 'Saved to public/settings.json.');
    return saved;
  },
  async copySettings() {
    const json = JSON.stringify(captureSetup(),null,2);
    try {
      await navigator.clipboard.writeText(json);
    } catch {
      // Some embedded browsers allow copying only from a selection.
      const previous = document.activeElement;
      const text = document.createElement('textarea');
      text.value = json;
      text.style.cssText = 'position:fixed;opacity:0;pointer-events:none';
      document.body.append(text);
      try {
        text.select();
        if (!document.execCommand('copy')) throw Error('Clipboard access unavailable.');
      } finally {
        text.remove();
        previous?.focus({preventScroll:true});
      }
    }
    controls?.status('Settings copied.');
  },
  async reload() {
    restore(await requestSetup());
    controls?.status('Settings reloaded.');
    return structuredClone(settings);
  },
  reset() {
    restore(defaultSetup());
    controls?.status('Defaults restored.');
  },
  regenerate() {
    const generation = { seed: crypto.getRandomValues(new Uint32Array(1))[0] };
    actions.applySeed(generation);
  },
  resetView() {
    const { minDistance, maxDistance } = settings.camera;
    settings = validateSetup({ ...settings, camera: { ...DEFAULT_CAMERA, minDistance, maxDistance } });
    configure(true);
  },
  togglePlaying() {
    setPlaying(!playing());
  },
  selectPalette(id) {
    settings.lighting = applyStudioPalette(settings.lighting, id, libraryPalettes(settings.paletteLibrary));
    settings.paletteId = id;
    configure();
    controls?.status('Unsaved changes');
  },
  changeLibrary(library) {
    settings.paletteLibrary = library;
    controls?.set(settings);
    controls?.syncPalette();
    controls?.status('Unsaved changes');
  },
  exportDrawing() {
    render();
    canvas.toBlob(blob => {
      if (!blob) return controls?.status('PNG export failed.', true);
      const url = URL.createObjectURL(blob), link = document.createElement('a');
      link.href = url;
      link.download = '21-bolt.png';
      link.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    }, 'image/png');
  },
};
let timeline;

function mountControls() {
  if (controls) return;
  controls = createControls({ ...actions, settings, isPlaying: playing });
  lightingControls = bindLightingControls(controls.element, (group, key, value) => {
    change('lighting', group, { ...settings.lighting[group], [key]: value });
  });
  materialControls = bindMaterialControls(controls.element, (group, key, value) => {
    change('materials', group, { ...settings.materials[group], [key]: value });
  });
  lightingControls.set(settings.lighting);
  materialControls.set(settings.materials);
  controls.set(settings);
  controls.showControls(false);
  if (setupLoadError) controls.status(setupLoadError, true);
}

let uiVisible = false;
function showControls(show) {
  if (show) {
    mountControls();
    timeline ??= createScoreTimeline(canvas.parentElement, { seek, selectCue, togglePlaying: actions.togglePlaying });
  } else if (timeline) {
    timeline.remove();
    timeline = undefined;
  }
  uiVisible = show;
  controls?.showControls(show);
}
let urlFlag = drawerRequested(location.href);
configure(true);
showControls(urlFlag);
window.addEventListener('hashchange', () => {
  const next = drawerRequested(location.href);
  if (next !== urlFlag) showControls(next);
  urlFlag = next;
});
document.addEventListener('keydown', event => {
  if (!document.hasFocus() || event.repeat || event.isComposing || event.metaKey || event.ctrlKey || event.altKey ||
      event.target.closest('input,textarea,select,[contenteditable="true"]')) return;
  switch (event.code) {
    case 'KeyH': event.preventDefault(); showControls(!uiVisible); break;
    case 'Escape': controls?.close(); break;
    case 'KeyM': event.preventDefault(); change('audio', 'enabled', !settings.audio.enabled); break;
    case 'KeyP': event.preventDefault(); actions.togglePlaying(); break;
  }
});

function resize() {
  renderer.setSize(innerWidth, innerHeight, false);
  simulation.resize(innerWidth, innerHeight);
  effects.resize(innerWidth, innerHeight);
  camera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix();
  groundCamera.aspect = camera.aspect;
  groundCamera.updateProjectionMatrix();
}
window.addEventListener('resize', resize);
resize();
orbit.addEventListener('end', () => {
  settings.camera = captureCameraView(groundCamera, orbit, cameraOrigin);
  controls?.set(settings);
});
let previousTime;
renderer.setAnimationLoop(now => {
  const dt = (now - (previousTime ?? now)) / 1000;
  previousTime = now;
  if (running()) {
    simulation.shot.setBase(groundCamera.position,orbit.target);
    const ended = score.tick(dt);
    const followDropClock = settings.audio.enabled && standingNotes.length>0;
    if (simulation.step(dt*settings.motion.speed,score.cycle,score.advancing,followDropClock)) invalidateShadows();
    if (ended || finished()) {
      syncSound();
      controls?.set(settings);
    }
  }
  render();
  timeline?.update(score.cycle,playing(),simulation.activeCue);
  controls?.frame();
});
document.addEventListener('visibilitychange', () => {
  previousTime = undefined;
  syncSound();
});

const sketch = {
  getSetup: () => structuredClone(settings),
  getState: () => ({ playing: playing(), physics: 'Box3D', ...simulation.state, audio: score.state }),
  setup(value) { restore(value); return sketch.getSetup(); },
  play() { setPlaying(true); },
  pause() { setPlaying(false); },
  reset: actions.reset, saveSetup: actions.save, loadSetup: actions.reload, seek,
};
window.__boltSketch = sketch;
const detachPlayer = attachPlayerBridge(sketch);
window.addEventListener('pagehide', () => {
  renderer.setAnimationLoop(null);
  detachPlayer();
  score.dispose();
  simulation.dispose();
  orbit.dispose();
  effects.dispose();
  for (const source of [light, fill, spotlight]) source.shadow.dispose();
  environment.dispose();
  room.dispose();
  pmrem.dispose();
  renderer.dispose();
  window.removeEventListener('resize', resize);
}, { once: true });
