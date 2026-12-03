import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { setImmediate } from 'node:timers/promises';
import { standingPulse } from '../src/bolt-choreography.js';
import { orchestrateChorus } from '../src/arrangements.js';
import { syllableAt } from '../src/chorus-underlay.js';
import { createScore } from '../src/score.js';
import { cueAt, MARCH_START, phraseStrength, SCORE_CPS } from '../src/score-cues.js';
import { defaultSetup } from '../src/settings.js';

// The published browser bundle installs pointer listeners on import. Its pattern evaluator
// and scheduler run directly in Node with a clock and output supplied by the test.
globalThis.window = new EventTarget();
globalThis.document = new EventTarget();
const strudel = await import('@strudel/web/dist/index.mjs');
const source = await readFile(new URL('../src/va-pensiero.strudel', import.meta.url), 'utf8');

test('the saved zero-volume setup reaches Marching from Play and respects pause, seek and speed', () => {
  const score = createScore();
  const muted = {enabled:true,volume:0};
  try {
    score.configure(muted,true);
    for (let i=0;i<24*60;i++) score.tick(1/60);
    assert.ok(score.cycle>MARCH_START && score.advancing && !score.audible);
    const at = score.cycle;
    score.configure(muted,false);
    score.tick(5);
    assert.equal(score.cycle,at);
    score.seek(8);
    score.configure(muted,true,2);
    score.tick(1);
    assert.equal(score.cycle,8+2*SCORE_CPS);
    score.tick(200);
    assert.ok(score.finished);
    assert.equal(score.cycle,51);
  } finally { score.dispose(); }
});

test('the complete Strudel chorus plays once, keeps time through a pause and rewinds with the pile', async () => {
  const music = [];
  let advanceScheduler, compiled, roomResets = 0;
  const context = Object.assign(new EventTarget(), {
    currentTime: 1, state: 'running',
    async suspend() { this.state = 'suspended'; },
    async resume() { this.state = 'running'; this.dispatchEvent(new Event('statechange')); },
    async close() { this.state = 'closed'; },
  });
  const api = {
    ...strudel,
    getAudioContext: () => context,
    async initAudio() {},
    registerSynthSounds() {},
    webaudioRepl(options) {
      compiled = strudel.repl({
        ...options, getTime: () => context.currentTime,
        setInterval(fn) { advanceScheduler = fn; return 1; },
        clearInterval() { advanceScheduler = undefined; },
      });
      return compiled;
    },
    async webaudioOutput(hap) { music.push(hap); },
    resetGlobalEffects() { roomResets++; },
  };
  const score = createScore(async () => api, async () => source);
  const audio = {...defaultSetup().audio, arrangement:'Original'};
  const advance = (seconds) => {
    for (let i = 0; i < Math.ceil(seconds * 10); i++) {
      if (context.state === 'running') context.currentTime += .1;
      advanceScheduler?.();
      score.tick();
    }
  };
  try {
    score.configure(audio, true);
    await setImmediate();
    assert.equal(compiled.scheduler.cps, 54 / 240);
    score.configure(audio, true, 2);
    assert.equal(compiled.scheduler.cps, 108 / 240);
    score.configure(audio, true, 1);
    const pattern = compiled.scheduler.pattern;
    const haps = pattern.queryArc(0, 51).filter(h => h.hasOnset());
    for (let bar = 0; bar < 51; bar++) {
      const sounded = haps.some(h => Math.floor(+h.whole.begin) === bar);
      assert.equal(sounded, bar !== 10, 'printed bar ' + (bar + 1));
    }
    const voices = haps.filter(h => h.value.vib);
    const firstVoice = voices.find(h => h.value.note === 'a#4');
    assert.equal(+firstVoice.whole.begin, 11.75);
    assert.ok(voices.every(h => h.whole.begin >= 11.75));
    assert.deepEqual(voices.filter(h => +h.whole.begin === 28).map(h => h.value.note).sort(),
      ['c#3','c#5','e#5','g#4']);
    const held = voices.filter(h => +h.whole.begin === 48);
    assert.equal(held.length, 4);
    assert.ok(held.every(h => +h.endClipped === 49.25));
    assert.equal(cueAt(10.999).state,'drop');
    assert.equal(cueAt(11).state,'standing');
    assert.equal(cueAt(11.499).state,'standing');
    assert.equal(cueAt(11.5).state,'rollercoaster');
    assert.equal(cueAt(+firstVoice.whole.begin).state,'rollercoaster');
    assert.equal(cueAt(3.999).state,'drop');
    assert.equal(cueAt(4).state,'standing');
    assert.equal(cueAt(28).state,'spread');
    for (const cycle of [30,32,34,35.999]) assert.equal(cueAt(cycle),cueAt(28));
    assert.equal(cueAt(36).state,'standing');
    const notes = await score.prepareNotes();
    assert.equal(notes.find(n=>n.start===48).end,49.25);
    assert.equal(notes.filter(n=>n.start===28).length,1);
    assert.equal(standingPulse(notes,10.5,0),0);
    assert.equal(standingPulse(notes,11.80,1),0);
    assert.ok(standingPulse(notes,11.80,0)>.5);
    assert.ok(standingPulse(notes,11.855,1)>.5);
    for (const cycle of [44,46]) {
      assert.ok(voices.some(h=>+h.whole.begin===cycle && h.value.note==='d#5'));
      const cue = cueAt(cycle);
      assert.equal(cue.state,'rollercoaster');
      assert.ok(phraseStrength(cue,cycle-cue.cycle)>phraseStrength(cue,cycle-cue.cycle-1));
    }
    assert.ok(cueAt(+held[0].endClipped).recline);
    assert.equal(pattern.queryArc(51, 53).length, 0);

    score.tick();
    await setImmediate();
    assert.ok(music.length > 0);
    assert.equal(music[0].value.gain, haps[0].value.gain * audio.volume);
    advance(60);
    assert.ok(score.audible);
    score.configure(audio, false);
    assert.equal(score.state.running, false);
    assert.equal(score.audible,false);
    const pausedCycle = score.cycle;
    const pausedBar = score.state.bar;
    const pausedNotes = music.length;
    assert.ok(pausedBar > 12);
    advance(10);
    assert.equal(music.length, pausedNotes);
    assert.equal(score.state.bar, pausedBar);
    assert.equal(score.cycle,pausedCycle);

    score.configure(audio, true);
    advance(175);
    assert.ok(score.finished);
    assert.equal(score.cycle,51);
    assert.equal(score.audible,false);
    assert.equal(score.state.bar, 51);
    assert.ok(music.some(h => +h.whole.begin === 50 && h.value.note === 'f#2'));
    assert.equal(advanceScheduler, undefined);

    score.reset();
    assert.equal(roomResets, 1);
    assert.equal(score.finished, false);
    assert.equal(score.state.bar, 1);
    assert.equal(score.cycle,0);
    const previousNotes = music.length;
    score.tick();
    await setImmediate();
    assert.ok(score.state.musicNotes > 0);
    assert.equal(+music[previousNotes].whole.begin, 0);
    assert.equal(music[previousNotes].value.note, 'g#3');

    score.configure(audio,false);
    score.seek(28);
    assert.equal(score.cycle,28);
    assert.equal(score.state.bar,29);
    const beforeJump = music.length;
    advance(1);
    assert.equal(music.length,beforeJump);
    score.configure({...audio,arrangement:'Chamber Chorus'},true);
    score.tick();
    await setImmediate();
    assert.ok(music.slice(beforeJump).some(h=>h.value.s==='sawtooth' && h.value.note==='c#5' && h.value.vowel==='o'));
    assert.ok(music.slice(beforeJump).some(hap=>+hap.whole.begin===0 && hap.value.note==='c#5'));
    advance(1);
    assert.ok(score.cycle>28 && score.cycle<29);

    const switchAt = score.cycle;
    const noteCount = music.length;
    score.configure({...audio,arrangement:'Original'},true);
    assert.equal(score.cycle,switchAt);
    advance(2);
    assert.ok(music.slice(noteCount).some(h => h.value.s==='triangle' && h.value.vib));
    assert.equal(roomResets,2);
    const beforeMute = score.cycle;
    score.configure({...audio,volume:0},true);
    score.tick(2);
    assert.ok(Math.abs(score.cycle-beforeMute-2*SCORE_CPS)<1e-6);
    const beforeUnmute = score.cycle;
    score.configure(audio,true);
    score.tick();
    await setImmediate();
    advance(1);
    assert.ok(score.audible && score.cycle>beforeUnmute && score.cycle<beforeUnmute+1);

    score.seek(51);
    assert.ok(score.finished);
    assert.equal(advanceScheduler,undefined);
    score.seek(0);
    score.tick();
    await setImmediate();
    assert.equal(score.state.bar,1);
    assert.ok(!score.finished);
  } finally {
    score.dispose();
  }
});

test('native chorus layers follow the syllables, rests, ties, and the final release', async () => {
  await strudel.evalScope({mini:strudel.mini,note:strudel.note,stack:strudel.stack,slowcat:strudel.slowcat});
  const reader = strudel.repl({getTime:()=>0,transpiler:strudel.transpiler,defaultOutput() {}});
  const original = await reader.evaluate(source,false);
  const chamber = orchestrateChorus(original,strudel,syllableAt);
  const onsets = (p,end=51) => p.queryArc(0,end).filter(h=>h.hasOnset());
  const haps = onsets(chamber);
  const vowels = haps.filter(h=>h.value.vowel);
  const starts = new Set(vowels.map(h=>h.whole.begin+' '+h.value.note));
  for (const h of onsets(original).filter(h=>h.value.vib)) {
    assert.ok(starts.has(h.whole.begin+' '+h.value.note));
  }
  assert.equal(vowels[0].value.syllable,'va');
  assert.ok(vowels.some(h=>h.value.syllable==='dei' && h.value.vowel==='i'));
  assert.ok(haps.every(h=>['sawtooth','triangle','square','sine','pink'].includes(h.value.s)));
  assert.ok(!haps.some(h=>Math.floor(+h.whole.begin)===10));
  const breath = haps.filter(h=>h.value.s==='pink' && !h.value.syllable);
  assert.equal(breath.length,1);
  assert.ok(Math.abs(+breath[0].whole.begin-(11+2/3))<1e-9);
  const held = vowels.filter(h=>+h.whole.begin===48);
  assert.equal(held.length,4);
  assert.ok(held.every(h=>h.value.vowel==='u' && +h.endClipped===49.25));
  const metal = haps.filter(h=>h.value.fmh===2.73 || h.value.fmh?.[0]===2.73);
  assert.equal(metal.length,1);
  assert.equal(+metal[0].whole.begin,49.25);
  assert.equal(chamber.queryArc(51,52).length,0);
});
