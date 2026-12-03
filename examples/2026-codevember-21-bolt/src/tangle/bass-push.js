export const bassFields={
  enabled:['Bass pushes the tube',true],
  strength:['Outward acceleration',650,0,1800,10],
  duration:['Push duration (s)',.18,.04,.5,.01],
  exponent:['Selection sharpness',4,1,12,.25],
  waves:['Selection lobes',2,1,6,1],
  travel:['Selection travel (cycles/s)',.13,0,1,.01],
};
export const defaultBassPush=()=>Object.fromEntries(Object.entries(bassFields).map(([key,[,value]])=>[key,value]));

// Half of the wave is exactly zero. Raising its positive half to the fourth
// power concentrates the push around a few smoothly tapered sections.
export function colliderWeight(index,count,phase,settings) {
  const position=index/Math.max(1,count);
  return Math.max(0,Math.sin(2*Math.PI*(position*settings.waves-phase)))**settings.exponent;
}

// A bass hit has an immediate attack and a smooth release. This envelope is
// integrated on the physics clock, so changing display FPS cannot add force.
export function pulseEnvelope(age,duration) {
  if(age<0||age>=duration)return 0;
  return Math.cos(age/duration*Math.PI/2)**4;
}

export function createBassPush(count,seed=0,initial=defaultBassPush()) {
  let settings={...initial},time=0,phase=(seed*.071)%1,hits=0,lastWeights=new Float64Array(count);
  const pulses=[],accelerations=new Float64Array(count);
  return {
    configure(next){settings={...next};if(!settings.enabled)pulses.length=0;},
    trigger(strength=1) {
      if(!settings.enabled||settings.strength===0||!Number.isFinite(strength)||strength<=0)return;
      lastWeights=Float64Array.from({length:count},(_,i)=>colliderWeight(i,count,phase,settings));
      pulses.push({start:time,duration:settings.duration,strength:Math.min(1,strength)*settings.strength,weights:lastWeights});
      // At the maximum tempo/duration only two pulses overlap; cap queued
      // triggers as well so a stalled audio callback cannot create a burst.
      if(pulses.length>4)pulses.shift();hits++;
    },
    step(dt) {
      accelerations.fill(0);
      if(settings.enabled)for(let p=pulses.length-1;p>=0;p--) {
        const pulse=pulses[p],age=time-pulse.start+dt*.5;
        if(age>=pulse.duration){pulses.splice(p,1);continue;}
        const amplitude=pulse.strength*pulseEnvelope(age,pulse.duration);
        for(let i=0;i<count;i++)accelerations[i]+=amplitude*pulse.weights[i];
      }
      time+=dt;phase=(phase+dt*settings.travel)%1;
      return accelerations;
    },
    get state(){return {hits,active:pulses.length,phase,peak:Math.max(0,...accelerations),selected:lastWeights.reduce((n,w)=>n+(w>.1),0)};},
  };
}
