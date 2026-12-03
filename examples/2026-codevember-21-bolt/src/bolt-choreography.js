import { MathUtils } from 'three';
import { DROP_BARS, SCORE_CPS } from './score-cues.js';
export { BOLT_STATE } from './score-cues.js';

export const BOLT_COUNT = 224;
export const FLOOR = -4.8;
export const SCENE_SCALE = .35;
export const DROP_DURATION = DROP_BARS/SCORE_CPS;
export const DROP_AIRTIME = .95;
const TAU = Math.PI * 2;

export function transitionAmount(elapsed,seconds) {
  return MathUtils.smoothstep(elapsed,0,seconds);
}

export function marchSteps(beats) {
  const whole = Math.floor(beats);
  return whole + MathUtils.smoothstep(beats-whole,0,.72);
}

export function applyStandingForce(body, point, weight, amount, liftFraction, noteLift = 0) {
  const center = body.getWorldCenterOfMass();
  const spin = body.getAngularVelocity();
  const verticalSpeed = body.getLinearVelocity().y;
  const rise = verticalSpeed + spin.z*(point.x-center.x) - spin.x*(point.z-center.z);
  // Ease the pull on a tip already rising. The weight still exceeds the lift
  // at rest, so the bolt settles onto its heavy end under its own weight.
  const lift = liftFraction*weight*amount/(1+.55*Math.max(0,rise)+.65*Math.max(0,verticalSpeed));
  body.applyForce({x:0,y:lift + weight*liftFraction*noteLift,z:0},point,true);
}

// Sample the articulated note at a station along the noodle. The delay travels
// from one end to the other in just under a quarter of a beat.
export function standingPulse(notes,cycle,station) {
  const time = cycle-.055*station;
  let lo = 0, hi = notes.length;
  while (lo<hi) {
    const mid = (lo+hi)>>>1;
    if (notes[mid].start<=time) lo = mid+1;
    else hi = mid;
  }
  const note = notes[lo-1];
  if (!note || time>=note.end) return 0;
  const phase = (time-note.start)/(note.end-note.start);
  // A rounded attack, then a longer descent over the written note.
  const crest = Math.min(.32,.04/(note.end-note.start));
  const height = phase<crest ? phase/crest : (1-phase)/(1-crest);
  return MathUtils.smoothstep(height,0,1)*Math.min(1,.45+note.gain*.65);
}

export function makePlaces(random) {
  return Array.from({length:BOLT_COUNT}, (_,i) => {
    // Two independent, center-weighted offsets fill the middle of the heap.
    const x = (random()-random())*4.7, z = (random()-random())*3.9;
    return { x,z,height:4+1.4*random(),
      // Leave enough airtime for the last bolt to land at the end of the opening four bars.
      release:i*(DROP_DURATION-DROP_AIRTIME)/(BOLT_COUNT-1), heading:random()*TAU, tilt:random()*Math.PI };
  });
}
