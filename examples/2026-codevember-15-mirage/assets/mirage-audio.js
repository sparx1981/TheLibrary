// The score, instruments and contact sounds are supplied by the Mirage sketch.
export function createMirageAudio({
  loadStrudel, instruments, rhythm, createScore, createContacts, compositionAt,
  createContext = () => new AudioContext(),
  isHidden = () => document.hidden,
  onError = error => console.warn('Mirage audio:', error),
}) {
  let settings, context, api, repl, output, analyser, contacts;
  let preparing, starting, ready = false, active = false, playing = true, disposed = false;
  const wantsSound = () => settings?.enabled && playing && !disposed && !isHidden();
  const cycle = () => repl?.scheduler.now() ?? 0;
  const audible = () => active && context?.state === 'running' && settings.volume > 0;

  function setPattern() {
    rhythm.clear();
    repl.setCps(settings.tempo / 240);
    const score = createScore(api, { ...settings, enabled: true, volume: 1 }, instruments, hit => rhythm.schedule(hit));
    return repl.setPattern(score, false);
  }

  async function prepare() {
    api = await loadStrudel();
    if (disposed) return;
    api.setAudioContext(context);
    api.miniAllStrings();
    await Promise.all([api.registerSynthSounds(), api.initAudio()]);
    if (disposed) return;
    repl = api.webaudioRepl({ audioContext: context });
    output = api.getSuperdoughAudioController().output.destinationGain;
    analyser = context.createAnalyser();
    analyser.fftSize = 2048;
    output.connect(analyser);
    output.gain.setValueAtTime(settings.volume, context.currentTime);
    contacts = createContacts(api, context);
    await setPattern();
    ready = true;
  }

  function pause() {
    active = false;
    rhythm.clear();
    contacts?.clear();
    repl?.pause();
    if (context?.state === 'running') context.suspend().catch(onError);
  }

  async function start() {
    await repl.start();
    if (wantsSound() && context.state === 'running') active = true;
    else repl.pause();
  }

  async function unlock() {
    if (disposed || !playing || settings?.enabled === false || isHidden()) return;
    // Safari must see resume() during the gesture, even if an earlier request
    // is pending. A tap on the loading screen can unlock this same context.
    context ??= createContext();
    if (context.state !== 'running') await context.resume();
    if (!settings) return;
    if (!wantsSound()) { if (!disposed) pause(); return; }
    if (context.state !== 'running' || active) return;
    preparing ??= prepare().catch(error => { preparing = undefined; throw error; });
    await preparing;
    if (!wantsSound() || context.state !== 'running' || active) return;
    starting ??= start().finally(() => { starting = undefined; });
    await starting;
  }

  function syncTransport() {
    if (wantsSound()) {
      if (context) unlock().catch(onError);
    } else {
      pause();
    }
  }

  return {
    unlock,
    configure(next) {
      const previous = settings;
      settings = { ...next };
      if (output) output.gain.setTargetAtTime(settings.volume, context.currentTime, .035);
      if (ready && Object.keys(next).some(key => key !== 'volume' && key !== 'enabled' && previous[key] !== next[key])) {
        setPattern().catch(onError);
      }
      if (previous?.enabled !== settings.enabled) syncTransport();
    },
    update(dt, run, points, collisions) {
      if (points) instruments.update(points, dt);
      if (playing !== run) {
        playing = run;
        syncTransport();
      }
      const sound = audible();
      contacts?.update(collisions, dt, Math.max(0, cycle()), settings, rhythm.sample(context.currentTime, sound), sound);
    },
    get unlocked() { return context?.state === 'running'; },
    get state() {
      return {
        active, ready, engine: 'Strudel synthesis', masterGain: output?.gain.value,
        orbits: ready ? Object.keys(api.getSuperdoughAudioController().nodes) : [],
        context: context?.state ?? 'locked', instruments: instruments.state,
        composition: compositionAt(cycle()), rhythm: rhythm.state, contacts: contacts?.state,
      };
    },
    get moment() { return compositionAt(cycle()); },
    get motion() {
      const sound = audible();
      return { active: sound, cycle: Math.max(0, cycle()), levels: rhythm.sample(context?.currentTime ?? 0, sound) };
    },
    get analyser() { return analyser; },
    get output() { return output; },
    dispose() {
      disposed = true;
      active = false;
      rhythm.clear();
      contacts?.dispose();
      repl?.stop();
      analyser?.disconnect();
      if (context && context.state !== 'closed') context.close().catch(onError);
    },
  };
}

export function bindAudioGestures(page, unlock, onError) {
  const retry = event => {
    if (event.type === 'pointerdown' && event.pointerType !== 'mouse') return;
    if (event.target.closest?.('.scene-canvas, #loading-status')) unlock().catch(onError);
  };
  for (const type of ['pointerdown', 'pointerup', 'touchend', 'click']) {
    page.addEventListener(type, retry, { capture: true, passive: true });
  }
}
