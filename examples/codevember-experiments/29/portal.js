import * as THREE from './vendor/three.module.js';
import { PortalScene } from './scene.js';

const canvas = document.querySelector('#cosmos');
const stage = document.querySelector('#scene');
const status = document.querySelector('#status');
const soundButton = document.querySelector('#sound');
const sendOrbButton = document.querySelector('#send-orb');
const burstButton = document.querySelector('#burst');
const swatches = [...document.querySelectorAll('.palette button')];
const motionPreference = matchMedia('(prefers-reduced-motion: reduce)');
const mobile = matchMedia('(any-pointer: coarse)').matches || Math.min(innerWidth, innerHeight) < 560;
const home = { theta: 0.12, phi: Math.PI / 2 - 0.084 };
const arpeggio = [523.25, 659.25, 783.99, 1046.50];
const view = { ...home };
const effects = [];
const pulses = [];
const raycaster = new THREE.Raycaster();
const pointer = new THREE.Vector2();
const hitScale = new THREE.Vector3(3.55, 3.65, 1.36);
const focusShell = new THREE.Sphere(new THREE.Vector3(), 1);
const castStart = new THREE.Vector3();
const castEnd = new THREE.Vector3();
const orbOrigin = new THREE.Vector3();
const cast = new THREE.Ray();
const audio = new PortalAudio();

let scene;
let reduced = motionPreference.matches;
let idleTime = 0;
let lastFrame = 0;
let frame = 0;
let drag = null;
let contextLost = false;
let soundPending = false;
let note = 0;
let announceHandle = 0;

function announce(message) {
  clearTimeout(announceHandle);
  status.textContent = '';
  announceHandle = setTimeout(() => { status.textContent = message; }, 35);
}

function wake() {
  if (!frame && !contextLost) frame = requestAnimationFrame(tick);
}

function tick(milliseconds) {
  frame = 0;
  const now = milliseconds / 1000;
  if (!reduced && lastFrame) idleTime += Math.min(0.041, now - lastFrame);
  lastFrame = now;

  while (effects.length && effects[0].time <= now) {
    const effect = effects.shift();
    if (effect.type === 'launch') {
      audio.launch(effect.pitch);
      if (reduced) pulses.push({ time: now, amount: 0.26, length: 0.39 });
    } else {
      audio.arrive(effect.pitch);
      if (effect.flight && scene.liveOrbs.includes(effect.flight)) scene.removeOrb(effect.flight);
      if (!reduced) scene.ripple(now);
      pulses.push({ time: now, amount: reduced ? 0.43 : 0.81, length: reduced ? 0.65 : 0.72 });
    }
  }

  let energy = 0;
  for (let i = pulses.length - 1; i >= 0; i--) {
    const { time, length, amount } = pulses[i];
    const age = (now - time) / length;
    if (age >= 1) pulses.splice(i, 1);
    else energy += amount * Math.sin(Math.PI * age) ** 1.2;
  }

  scene.view(view.theta, view.phi);
  scene.render(now, idleTime, Math.min(1.7, energy), reduced);
  if (!reduced || effects.length || pulses.length) wake();
  else lastFrame = 0;
}

function resize() {
  if (!scene || contextLost) return;
  const bounds = canvas.getBoundingClientRect();
  const box = stage.getBoundingClientRect();
  if (bounds.width < 1 || bounds.height < 1 || box.width < 1 || box.height < 1) return;
  scene.resize(bounds.width, bounds.height, {
    left: box.left - bounds.left, top: box.top - bounds.top, width: box.width, height: box.height,
  });
  scene.view(view.theta, view.phi);
  wake();
}

function portalHit(event) {
  const box = canvas.getBoundingClientRect();
  pointer.set((event.clientX - box.left) / box.width * 2 - 1, 1 - (event.clientY - box.top) / box.height * 2);
  raycaster.setFromCamera(pointer, scene.camera);
  const ray = raycaster.ray;
  castStart.copy(ray.origin).divide(scene.root.scale).divide(hitScale);
  castEnd.copy(ray.origin).add(ray.direction).divide(scene.root.scale).divide(hitScale);
  cast.set(castStart, castEnd.sub(castStart).normalize());
  const hit = cast.intersectSphere(focusShell, orbOrigin);
  return hit ? hit.multiply(hitScale).clone() : null;
}

function scheduleOrb(origin, now, offset, duration, pitch, direction) {
  const start = now + offset;
  const flight = reduced ? null : scene.addOrb(origin, start, duration, direction);
  effects.push({ type: 'launch', time: start, pitch }, { type: 'arrive', time: start + duration, pitch, flight });
  effects.sort((left, right) => left.time - right.time);
}

function launch(origin) {
  if (contextLost) return;
  const now = performance.now() / 1000;
  const pitch = arpeggio[note % arpeggio.length];
  const direction = note % 2 ? -1 : 1;
  note++;
  scheduleOrb(origin, now, 0, reduced ? 0.53 : 1.26, pitch, direction);
  announce('Orb sent.');
  wake();
}

function sendOrb() {
  const angle = idleTime * 0.48 + note * 1.77;
  launch(new THREE.Vector3(2.75 * Math.cos(angle), 2.75 * Math.sin(angle), 0.7));
}

function burst() {
  if (contextLost) return;
  const now = performance.now() / 1000;
  for (const [i, pitch] of arpeggio.entries()) {
    const angle = now * 0.7 + i * Math.PI / 2;
    const start = new THREE.Vector3(2.9 * Math.cos(angle), 2.9 * Math.sin(angle), 0.36 * Math.sin(angle + 1));
    scheduleOrb(start, now, i * 0.13, reduced ? 0.53 : 1.06 + i * 0.075, pitch, i % 2 ? -1 : 1);
  }
  announce('Four orbs sent.');
  wake();
}

function orbit(dx, dy) {
  view.theta += dx;
  view.phi = THREE.MathUtils.clamp(view.phi + dy, 0.14, Math.PI - 0.14);
  scene.view(view.theta, view.phi);
  wake();
}

function start() {
  try {
    scene = new PortalScene(canvas, mobile);
  } catch (error) {
    document.querySelector('#fallback').hidden = false;
    stage.tabIndex = -1;
    for (const button of [...swatches, sendOrbButton, burstButton, soundButton]) button.disabled = true;
    announce('The 3D portal could not start.');
    console.error(error);
    return;
  }

  motionPreference.addEventListener('change', (event) => {
    reduced = event.matches;
    if (reduced) scene.clearEffects();
    lastFrame = 0;
    wake();
  });
  for (const button of swatches) {
    button.addEventListener('click', () => {
      const name = button.dataset.palette;
      document.body.dataset.palette = name;
      for (const other of swatches) other.setAttribute('aria-pressed', String(button === other));
      scene.setPalette(name);
      wake();
    });
  }
  sendOrbButton.addEventListener('click', sendOrb);
  burstButton.addEventListener('click', burst);
  soundButton.addEventListener('click', async () => {
    if (soundPending) return;
    soundPending = true;
    try {
      await audio.toggle();
      soundButton.setAttribute('aria-pressed', String(audio.enabled));
    } catch {
      announce('Sound is unavailable in this browser.');
    } finally {
      soundPending = false;
    }
  });

  stage.addEventListener('pointerdown', (event) => {
    if (drag || event.button !== 0 || !event.isPrimary || contextLost) return;
    stage.focus({ preventScroll: true });
    stage.setPointerCapture(event.pointerId);
    drag = { id: event.pointerId, startX: event.clientX, startY: event.clientY, x: event.clientX, y: event.clientY, moved: false };
  });
  stage.addEventListener('pointermove', (event) => {
    if (contextLost) return;
    if (!drag) {
      if (event.pointerType === 'mouse') stage.toggleAttribute('data-hit', Boolean(portalHit(event)));
      return;
    }
    if (event.pointerId !== drag.id) return;
    if (!drag.moved && Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY) < 7) return;
    drag.moved = true;
    stage.setAttribute('data-dragging', '');
    orbit(-0.0085 * (event.clientX - drag.x), -0.0085 * (event.clientY - drag.y));
    drag.x = event.clientX;
    drag.y = event.clientY;
  });
  stage.addEventListener('pointerup', (event) => {
    if (!drag || drag.id !== event.pointerId) return;
    if (!drag.moved && Math.hypot(event.clientX - drag.startX, event.clientY - drag.startY) < 7) {
      const origin = portalHit(event);
      if (origin) launch(origin);
    }
    clearPointer(event);
  });
  stage.addEventListener('pointercancel', clearPointer);
  stage.addEventListener('lostpointercapture', clearPointer);
  stage.addEventListener('pointerleave', () => stage.removeAttribute('data-hit'));

  stage.addEventListener('keydown', (event) => {
    if (event.altKey || event.metaKey || event.ctrlKey || contextLost) return;
    const jump = 0.12;
    switch (event.key) {
      case 'ArrowLeft': orbit(-jump, 0); break;
      case 'ArrowRight': orbit(jump, 0); break;
      case 'ArrowUp': orbit(0, -jump); break;
      case 'ArrowDown': orbit(0, jump); break;
      case 'Enter':
        if (!event.repeat) sendOrb();
        break;
      case 'Home':
        Object.assign(view, home);
        wake();
        announce('View reset.');
        break;
      default: return;
    }
    event.preventDefault();
  });

  canvas.addEventListener('webglcontextlost', (event) => {
    event.preventDefault();
    contextLost = true;
    cancelAnimationFrame(frame);
    frame = 0;
    lastFrame = 0;
    effects.length = pulses.length = 0;
    scene.clearEffects();
    document.querySelector('#fallback').textContent = 'The 3D connection was interrupted. Waiting for it to return.';
    document.querySelector('#fallback').hidden = false;
    sendOrbButton.disabled = true;
    burstButton.disabled = true;
  });
  canvas.addEventListener('webglcontextrestored', () => {
    contextLost = false;
    document.querySelector('#fallback').hidden = true;
    sendOrbButton.disabled = false;
    burstButton.disabled = false;
    resize();
  });
  const observer = new ResizeObserver(resize);
  observer.observe(canvas);
  observer.observe(stage);
  resize();
}

function clearPointer(event) {
  if (!drag || drag.id !== event.pointerId) return;
  drag = null;
  stage.removeAttribute('data-dragging');
}

function PortalAudio() {
  let context;
  let output;
  this.enabled = false;

  this.toggle = async () => {
    if (this.enabled) {
      this.enabled = false;
      output.gain.setTargetAtTime(0.00001, context.currentTime, 0.018);
      return;
    }
    if (!context) {
      const AudioContext = window.AudioContext || window.webkitAudioContext;
      context = new AudioContext();
      const limiter = context.createDynamicsCompressor();
      limiter.threshold.value = -18;
      limiter.ratio.value = 5;
      output = context.createGain();
      output.gain.value = 0.00001;
      output.connect(limiter).connect(context.destination);
    }
    await context.resume();
    this.enabled = true;
    output.gain.setTargetAtTime(0.39, context.currentTime, 0.022);
  };

  function tone(startHz, endHz, strength, length, delay = 0) {
    const now = context.currentTime + delay;
    const voice = context.createOscillator();
    const envelope = context.createGain();
    voice.type = 'sine';
    voice.frequency.setValueAtTime(startHz, now);
    voice.frequency.exponentialRampToValueAtTime(endHz, now + length * 0.83);
    envelope.gain.setValueAtTime(0.0001, now);
    envelope.gain.exponentialRampToValueAtTime(strength, now + 0.022);
    envelope.gain.exponentialRampToValueAtTime(0.0001, now + length);
    voice.connect(envelope).connect(output);
    voice.start(now);
    voice.stop(now + length + 0.02);
    voice.addEventListener('ended', () => {
      voice.disconnect();
      envelope.disconnect();
    }, { once: true });
  }

  this.launch = (pitch) => {
    if (!this.enabled) return;
    tone(pitch * 0.42, pitch * 0.73, 0.075, 0.28);
    tone(pitch * 0.88, pitch * 1.12, 0.027, 0.34, 0.05);
  };
  this.arrive = (pitch) => {
    if (!this.enabled) return;
    tone(pitch, pitch * 0.998, 0.185, 0.84);
    tone(pitch * 2.005, pitch * 2.001, 0.053, 0.47);
    tone(pitch * 3.018, pitch * 3.005, 0.023, 0.26);
    tone(pitch, pitch, 0.024, 0.62, 0.16);
  };
}

start();
