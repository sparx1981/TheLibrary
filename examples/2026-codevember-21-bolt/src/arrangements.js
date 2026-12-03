export const chamberChorus = 'Chamber Chorus';
export const arrangements = ['Original', chamberChorus];

// All layers below are Strudel patterns. One cycle is one printed bar.
export function orchestrateChorus(score, {stack, note, pure, timeCat}, syllableAt) {
  const singers = score.filterValues(v => v.vib).withHap(h => {
    const cycle = Number(h.whole.begin);
    const bar = Math.floor(cycle)+1;
    const call = bar===29 || bar===33;
    const hush = (cycle>=29+5/6 && cycle<32) || (cycle>=33+5/6 && cycle<39);
    return h.withValue(v => ({
      note:v.note, clip:v.clip, syllable:syllableAt(cycle), upper:v.s==='triangle',
      gain:v.gain*(bar===12 ? .83 : call ? 1.10 : hush ? .51 : bar===49 ? .31 : bar===48 ? .57 : .93),
      room:call ? .30 : hush ? .12 : .19,
    }));
  });

  // Carry the pitch in one section while the other opens and closes its mouth.
  // A nasal attack or a second vowel gets its own short part of the same note.
  const mouth = singers.squeezeBind(v => {
    const vowels = v.syllable.match(/[aeiou]/g);
    const first = vowels[0], last = vowels.at(-1);
    const nasal = /^[mn]/.test(v.syllable);
    const shape = letter => pure({...v,vowel:letter});
    if (!nasal && first===last) return shape(first);
    const parts = [[7,shape(first)]];
    if (nasal) parts.unshift([1,shape('un')]);
    if (last!==first) parts.push([1,shape(last)]);
    return timeCat(...parts);
  }).s('sawtooth').sustain(.90).release(.10).lpf(5600)
    .fmap(v => ({...v, gain:v.gain*.84, attack:v.syllable.startsWith('-') ? .014 : .043,
      vib:v.upper ? 5.18 : 4.65, vibmod:v.upper ? .105 : .083, pan:v.upper ? .62 : .33}));

  // The slower vibrato, five-cent detune and second entrance keep the vowel
  // audible as an ensemble even between the narrow peaks of the formant filter.
  const chest = singers.s('triangle').fm(.74).fmh(1).fmattack(.09).fmdecay(.22)
    .fmsustain(.34).attack(.067).sustain(.84).release(.15).late(1/512)
    .fmap(v => ({...v, octave:-5/1200, gain:v.gain*.46, cutoff:/^[^aeiou]*[iu]/.test(v.syllable) ? 1250 : 2200,
      vib:v.upper ? 4.72 : 5.02, vibmod:.071, pan:v.upper ? .43 : .55}));

  const diction = singers.filterValues(v => v.upper && /^[sfvchzj]/.test(v.syllable))
    .s('pink').hpf(1800).lpf(5900).attack(.012).decay(.046).sustain(0).release(.018)
    .fmap(v => ({...v,gain:v.gain*.20,pan:.54}));
  const breath = note('c4').s('pink').bpf(1850).bpq(.85).attack(.12).decay(.10)
    .sustain(0).release(.04).gain(.16).pan(.49).clip(.066)
    .filterWhen(t => t>=0 && t<1).late(11+2/3);

  const pit = score.filterValues(v => !v.vib).withHap(h => {
    const cycle = Number(h.whole.begin), bar = Math.floor(cycle)+1;
    const slot = Math.round((cycle%1)*48);
    return h.withValue(v => {
      const upper = v.s==='triangle';
      let desk = 'bow', level = .65;
      if (bar<=10) {
        if (upper && (bar===5 || bar>=9)) desk = bar===9 ? 'reed' : 'flute';
        if (bar>=6 && bar<=8) level = .86;
      } else if (bar<=36) {
        if ((bar===12 && slot===32) || ((bar===31 || bar===35) && slot%6!==0)) return null;
        desk = slot%12===0 ? 'pluck' : 'bow';
        level = desk==='pluck' ? .65 : .39;
      } else if (bar<=40 && upper) {
        desk = bar===38 || bar===40 ? 'reed' : 'flute';
      } else if (bar<=48 && /[56]$/.test(v.note)) {
        if (slot%12!==6) return null;
        desk = bar%2 ? 'flute' : 'reed';
        level = .54;
      } else if (bar>=49) {
        desk = 'pluck'; level = .38-(bar-49)*.085;
      }
      return {desk,note:v.note,gain:v.gain*level,clip:v.clip};
    });
  }).filterValues(Boolean);
  const desk = name => pit.filterValues(v => v.desk===name);
  const strings = desk('bow').s('sawtooth').attack(.045).sustain(.70).release(.095)
    .lpf(880).lpenv(1.3).lpattack(.07).lpdecay(.16).lpsustain(.24)
    .vib(4.85).vibmod(.036).pan(.38).room(.13);
  const bass = desk('pluck').s('triangle').attack(.004).decay(.14).sustain(.12)
    .release(.09).lpf(680).lpenv(2.1).lpattack(.003).lpdecay(.09).lpsustain(0).pan(.32);
  const flute = desk('flute').s('sine').fm(.46).fmh(2)
    .attack(.042).sustain(.80).release(.11).vib(5.4).vibmod(.055).pan(.68).room(.15);
  const reed = desk('reed').s('square').lpf(1420).lpq(.8).attack(.036)
    .sustain(.71).release(.09).pan(.58).room(.12);

  // The final metal sound has its own written entrance on the vocal release.
  const aftertone = note('f#3').s('sine').fm(2.4).fmh(2.73).fmdecay(.52).fmsustain(.08)
    .attack(.09).decay(.55).sustain(.12).release(.75).clip(.20).gain(.115)
    .pan(.56).delay(.13).delaytime(.155).delayfeedback(.19).room(.20)
    .filterWhen(t => t>=0 && t<1).late(49.25);

  return stack(mouth,chest,diction,breath,strings,bass,flute,reed,aftertone)
    .roomsize(1.4).roomlp(5300).roomdim(1450);
}
