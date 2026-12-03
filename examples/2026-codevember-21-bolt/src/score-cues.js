export const BOLT_STATE = Object.freeze({ DROP:'drop', STANDING:'standing', MARCHING:'marching', SWAY:'sway', ROLLERCOASTER:'rollercoaster', SPREAD:'spread' });

export const CHORUS_BARS = 51;
export const SCORE_CPS = 54/240;
export const DROP_BARS = 4;
export const MARCH_START = 5;
export const MARCH_END = 9;
export const FLIGHT_START = 11.5; // Beat three of printed bar 12.
export const FLIGHT_END = 20;
export const SPREAD_START = 28; // Arpa d’or, bars 29–36.
export const SPREAD_END = 36;
export const BEATS_PER_BAR = 4;
export const SCORE_CUES = [
  { cycle:0, state:BOLT_STATE.DROP, label:'Drop' },
  { cycle:DROP_BARS, state:BOLT_STATE.STANDING, label:'Standing' },
  { cycle:MARCH_START, state:BOLT_STATE.MARCHING, label:'Marching' },
  { cycle:MARCH_END, state:BOLT_STATE.STANDING, label:'Standing after march' },
  { cycle:10, state:BOLT_STATE.DROP, recline:true }, // General pause before the vocal pickup.
  { cycle:11, state:BOLT_STATE.STANDING, blendBeats:1 },
  { cycle:FLIGHT_START, state:BOLT_STATE.ROLLERCOASTER, label:'Rollercoaster',
    dynamics:[[0,.48],[1.5,.78],[2.5,.53],[3.5,.85],[4.5,.48],[5.5,.75],[7.5,1],[8.5,.45]] },
  { cycle:FLIGHT_END, state:BOLT_STATE.STANDING, label:'Landing' },
  { cycle:21, state:BOLT_STATE.SWAY, label:'Sway',
    dynamics:[[0,.45],[1.5,1],[3,.52],[5,.92],[7,.35]] },
  { cycle:SPREAD_START, state:BOLT_STATE.SPREAD, label:'Spread' },
  { cycle:SPREAD_END, state:BOLT_STATE.STANDING, label:'Standing after spread' },
  { cycle:38, state:BOLT_STATE.SWAY, dynamics:[[0,.3],[1,.65]] },
  // Chromatic ascent in bar 40, then the two swells on “al patire virtù”.
  { cycle:39, state:BOLT_STATE.ROLLERCOASTER,
    dynamics:[[0,.3],[1,.60],[2,.52],[3,.83],[4,.66],[5,1.25],[6,.60],[7,1.10],[8,.28]] },
  { cycle:47, state:BOLT_STATE.STANDING, finalPile:true },
  { cycle:49.25, state:BOLT_STATE.DROP, recline:true, finalPile:true }, // The tied vocal tonic releases.
];

export function cueAt(cycle) {
  return SCORE_CUES.findLast(cue => cue.cycle <= cycle) ?? SCORE_CUES[0];
}

// Smoothly interpolate the marked dynamics in bars from a phrase's entrance.
export function phraseStrength(cue,bars) {
  const marks = cue.dynamics;
  if (!marks) return 1;
  for (let i=1;i<marks.length;i++) {
    const [end,to] = marks[i];
    if (bars>end) continue;
    const [start,from] = marks[i-1];
    const t = Math.max(0,(bars-start)/(end-start));
    return from+(to-from)*t*t*(3-2*t);
  }
  return marks.at(-1)[1];
}
