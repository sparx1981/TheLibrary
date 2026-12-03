import { chamberChorus, orchestrateChorus } from './arrangements.js';
import { syllableAt } from './chorus-underlay.js';
import { resumeAudioContext } from './audio-autoplay.js';
import { CHORUS_BARS as chorusBars, SCORE_CPS } from './score-cues.js';

const loadChorus = async () => (await import('./va-pensiero.strudel?raw')).default;
export function createScore(load = () => import('@strudel/web'), readChorus = loadChorus) {
  let api, context, pending, activation, audio, repl, starting;
  let wanted = false, silentPlayback = false, ready = false, disposed = false;
  let finished = false, musicNotes = 0;
  let tempo = 1, baseCps;
  let chorus, performancePattern, patternReady;
  let offset = 0, seekRevision = 0;

  function unlock() {
    if (!wanted || !context || context.state === 'running' || activation) return;
    const request = resumeAudioContext(context);
    activation = request;
    request.ready.catch(console.warn).finally(() => {
      if (activation === request) activation = undefined;
    });
  }

  // Evaluate once without an AudioContext so muted playback and timeline seeks
  // can follow the same note attacks, rests and ties as the audio scheduler.
  function prepareNotes() {
    patternReady ??= (async () => {
      const [library, source] = await Promise.all([load(), readChorus()]);
      api = library;
      await api.evalScope({ mini: api.mini, note: api.note, stack: api.stack, slowcat: api.slowcat });
      const reader = api.repl({getTime:()=>0, transpiler:api.transpiler, defaultOutput() {}});
      chorus = await reader.evaluate(source,false);
      if (!chorus) throw reader.state.evalError ?? new Error('Could not read the chorus.');
      const chamber = orchestrateChorus(chorus,api,syllableAt);
      performancePattern = new api.Pattern(state => (
        audio?.arrangement===chamberChorus ? chamber : chorus
      ).query(state));
      baseCps = reader.scheduler.cps;
      const notes = new Map();
      for (const hap of chorus.queryArc(0,chorusBars)) {
        const start = +hap.whole.begin;
        if (!hap.hasOnset() || hap.value.s!=='triangle') continue;
        // Follow the upper voice through its rests; use the keys in the instrumental bookends.
        if (start>=11 && start<49.25 && !hap.value.vib) continue;
        const end = +hap.endClipped, gain = hap.value.gain;
        const chord = notes.get(start);
        if (chord) {
          chord.end = Math.max(chord.end,end);
          chord.gain = Math.max(chord.gain,gain);
        } else notes.set(start,{start,end,gain});
      }
      return [...notes.values()].sort((a,b)=>a.start-b.start);
    })().catch(error => { patternReady = undefined; throw error; });
    return patternReady;
  }

  async function prepare() {
    await prepareNotes();
    if (disposed) return;
    context = api.getAudioContext();
    unlock();
    await api.initAudio({ disableWorklets: true, maxPolyphony: 40 });
    if (disposed) return;
    api.registerSynthSounds();
    repl = api.webaudioRepl({
      audioContext: context,
      transpiler: api.transpiler,
      defaultOutput(hap, deadline, duration, cps, time) {
        const mixed = hap.withValue(v => ({...v, gain:v.gain*audio.volume}));
        musicNotes++;
        return api.webaudioOutput(mixed, deadline, duration, cps, time);
      },
    });
    await repl.setPattern(performancePattern,false);
    if (disposed) return;
    repl.setCps(baseCps * tempo);
    ready = true;
    if (wanted) unlock();
    else if (context.state === 'running') await context.suspend();
  }

  const running = () => !!(wanted && ready && context?.state === 'running');
  const position = () => finished ? chorusBars : Math.min(chorusBars, offset + Math.max(0, repl?.scheduler.now() || 0));

  function seek(cycle) {
    if (!Number.isFinite(cycle)) return;
    offset = Math.max(0,Math.min(chorusBars,cycle));
    finished = offset === chorusBars;
    seekRevision++;
    if (ready) {
      repl.stop();
      api.resetGlobalEffects();
    }
  }

  async function startAtOffset(revision) {
    // Shift the evaluated score through Strudel's Pattern API. Its scheduler
    // starts at zero and the transport reports the original score position.
    await repl.setPattern(offset > 0 ? performancePattern.early(offset) : performancePattern,false);
    if (revision !== seekRevision || !running() || finished) return;
    await repl.start();
    if (revision !== seekRevision) repl.stop();
  }

  return {
    // The native Strudel scheduler runs on the audio clock, independently of physics or rendering.
    tick(dt = 0) {
      if (silentPlayback && !finished) {
        offset = Math.min(chorusBars,offset + dt*SCORE_CPS*tempo);
        finished = offset === chorusBars;
        return finished;
      }
      if (!running() || finished) return false;
      if (!repl.scheduler.started && !starting) {
        starting = startAtOffset(seekRevision).catch(console.warn).finally(() => { starting = undefined; });
      } else if (repl.scheduler.started && position() >= chorusBars) {
        finished = true;
        repl.stop();
        return true;
      }
      return false;
    },
    reset() {
      musicNotes = 0;
      seek(0);
    },
    seek, prepareNotes,
    configure(value, playing, speed = 1) {
      const nextSilent = !disposed && playing && value.enabled && value.volume === 0;
      if (nextSilent && !silentPlayback && (repl?.scheduler.started || starting)) seek(position());
      silentPlayback = nextSilent;
      audio = value;
      tempo = speed;
      if (ready) repl.setCps(baseCps * tempo);
      wanted = !disposed && playing && value.enabled && value.volume > 0;
      if (wanted) {
        pending ??= prepare().catch(error => { pending = undefined; console.warn(error); });
        unlock();
      } else {
        activation?.cancel();
        activation = undefined;
        if (context?.state === 'running') void context.suspend().then(unlock).catch(console.warn);
      }
    },
    get finished() { return finished; },
    get cycle() { return position(); },
    get audible() { return running() && repl.scheduler.started && !finished; },
    get advancing() { return silentPlayback || this.audible; },
    get state() {
      const cycle = position();
      return { engine: 'Strudel', running: running(), musicNotes, finished,
        bar: Math.min(chorusBars, Math.floor(cycle) + 1), bars: chorusBars };
    },
    dispose() {
      disposed = true;
      wanted = false;
      seekRevision++;
      repl?.stop();
      activation?.cancel();
      if (context && context.state !== 'closed') void context.close().catch(console.warn);
    },
  };
}
