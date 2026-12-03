// Render the same Strudel graph as the sketch on an offline Web Audio device.
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import * as audio from 'node-web-audio-api';
import { orchestrateChorus } from '../src/arrangements.js';
import { CHORUS_BARS, SCORE_CPS } from '../src/score-cues.js';

Object.assign(globalThis,audio,{window:new EventTarget(),document:new EventTarget()});
const api = await import('@strudel/web/dist/index.mjs');
const readSource = file => readFile(new URL('../src/'+file,import.meta.url),'utf8');
const [score,underlay] = await Promise.all([readSource('va-pensiero.strudel'),readSource('chorus-underlay.js')]);
const source = [
  score.trimEnd(), underlay.replace('export function syllableAt','function syllableAt'),
  orchestrateChorus.toString(), 'orchestrateChorus(original,{stack,note,pure,timeCat},syllableAt)',
].join('\n\n')+'\n';
const destination = new URL('../previews/audio/',import.meta.url);
await mkdir(destination,{recursive:true});
await api.evalScope({mini:api.mini,stack:api.stack,slowcat:api.slowcat,note:api.note,pure:api.pure,timeCat:api.timeCat});
const reader = api.repl({getTime:()=>0,transpiler:api.transpiler,defaultOutput() {}});
const pattern = await reader.evaluate(source,false);
if (!pattern) throw reader.state.evalError;
const rate = 44100;
const context = new OfflineAudioContext(2,Math.round(CHORUS_BARS*rate/SCORE_CPS),rate);
api.setAudioContext(context);
const haps = pattern.queryArc(0,CHORUS_BARS,{_cps:SCORE_CPS})
  .filter(h => h.hasOnset()).sort((a,b) => a.whole.begin-b.whole.begin);
// Schedule a few seconds ahead. Keep one continuous graph so vocal releases,
// reverb and the final echo carry across windows exactly as in playback.
await api.initAudio({disableWorklets:true,maxPolyphony:haps.length});
api.registerSynthSounds();
let next = 0;
async function scheduleThrough(limit) {
  while (next<haps.length && Number(haps[next].whole.begin)/SCORE_CPS<limit) {
    const hap = haps[next++], time = Number(hap.whole.begin)/SCORE_CPS;
    await api.webaudioOutput(hap,time,Number(hap.duration)/SCORE_CPS,SCORE_CPS,time);
  }
}
const windowSeconds = 2;
await scheduleThrough(windowSeconds+.05);
const pauses = [];
for (let time=windowSeconds;time<context.length/rate;time+=windowSeconds) {
  pauses.push({time,ready:context.suspend(time)});
}
const playback = context.startRendering();
for (const {time,ready} of pauses) {
  await ready;
  await scheduleThrough(time+windowSeconds+.05);
  await context.resume();
}
const rendered = await playback;
const left = rendered.getChannelData(0), right = rendered.getChannelData(1);
const stereo = new Float32Array(rendered.length*2);
for (let i=0;i<rendered.length;i++) {
  stereo[2*i] = left[i]; stereo[2*i+1] = right[i];
}
function ffmpeg(args) {
  const run = spawnSync('ffmpeg',['-hide_banner','-nostats','-f','f32le','-ar',String(rate),
    '-ac','2','-i','pipe:0',...args],{input:Buffer.from(stereo.buffer)});
  if (run.error) throw run.error;
  if (run.status!==0) throw Error(run.stderr.toString());
  return run.stderr.toString();
}
const stats = ffmpeg(['-af','loudnorm=print_format=json','-f','null','-']);
const meter = JSON.parse(stats.slice(stats.lastIndexOf('{'),stats.lastIndexOf('}')+1));
const gain = Math.min(-20-Number(meter.input_i),-1.6-Number(meter.input_tp));
if (!Number.isFinite(gain)) throw Error('Invalid Strudel mix level');
ffmpeg(['-af','volume='+gain+'dB','-c:a','libmp3lame','-b:a','160k',
  '-metadata','title=Va, pensiero — Strudel Chamber Chorus','-metadata','composer=Giuseppe Verdi',
  '-y',new URL('strudel-chamber-chorus.mp3',destination).pathname]);
await writeFile(new URL('chamber-chorus.strudel',destination),source);
console.log('Rendered %d native Strudel events over %d bars',haps.length,CHORUS_BARS);
