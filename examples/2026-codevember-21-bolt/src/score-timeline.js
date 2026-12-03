import { CHORUS_BARS, SCORE_CUES } from './score-cues.js';

export function createScoreTimeline(container, { seek, selectCue, togglePlaying }) {
  const timeline = document.createElement('section');
  timeline.className = 'score-timeline';
  timeline.setAttribute('aria-label','Score timeline');
  timeline.innerHTML = `
    <button type="button" class="score-timeline-play">Pause</button>
    <div class="score-timeline-track">
      <input type="range" min="0" max="${CHORUS_BARS}" step="any" value="0" aria-label="Score position">
      <div class="score-timeline-cues" aria-label="State cues"></div>
    </div>
    <output class="score-timeline-bar"></output>`;
  const play = timeline.querySelector('.score-timeline-play');
  const slider = timeline.querySelector('input');
  const cues = timeline.querySelector('.score-timeline-cues');
  const bar = timeline.querySelector('output');
  let editing = false;
  play.addEventListener('click',togglePlaying);
  const stateButtons = SCORE_CUES.filter(cue=>cue.label);
  const cueButtons = stateButtons.map(cue => {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = cue.label;
    button.addEventListener('click',()=>selectCue(cue));
    cues.append(button);
    return button;
  });

  function showBar(cycle) {
    const label = `Bar ${Math.min(CHORUS_BARS,Math.floor(cycle)+1)} / ${CHORUS_BARS}`;
    if (bar.value === label) return;
    bar.value = label;
    slider.setAttribute('aria-valuetext',label);
  }
  slider.addEventListener('input',()=>{ editing = true; showBar(slider.valueAsNumber); });
  slider.addEventListener('change',()=>{ editing = false; seek(slider.valueAsNumber); });
  slider.addEventListener('pointercancel',()=>{ editing = false; });
  slider.addEventListener('blur',()=>{ editing = false; });
  // An explicit step keeps keyboard seeking consistent across native sliders.
  slider.addEventListener('keydown',event=>{
    const moves = { ArrowLeft:-1, ArrowDown:-1, ArrowRight:1, ArrowUp:1, PageDown:-8, PageUp:8 };
    const move = moves[event.key];
    if (move === undefined && event.key !== 'Home' && event.key !== 'End') return;
    event.preventDefault();
    const cycle = event.key === 'Home' ? 0 : event.key === 'End' ? CHORUS_BARS
      : Math.max(0,Math.min(CHORUS_BARS,Math.floor(slider.valueAsNumber)+move));
    seek(cycle);
  });
  container.append(timeline);
  return {
    remove() { timeline.remove(); },
    update(cycle, playing, active) {
      if (!editing) {
        slider.valueAsNumber = cycle;
        showBar(cycle);
      }
      const label = playing ? 'Pause' : 'Play';
      if (play.textContent !== label) play.textContent = label;
      for (const [i,button] of cueButtons.entries()) {
        const current = stateButtons[i] === active;
        if (current !== button.hasAttribute('aria-current')) {
          if (current) button.setAttribute('aria-current','true');
          else button.removeAttribute('aria-current');
        }
      }
    },
  };
}
