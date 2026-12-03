const files = [
  '12.png', '13.jpg', '15.png', '16.png', '17.png', '18.png', '19.png', '20.png',
  '22.png', '23.png', '24.png', '25.png', '26.png', '27.png', '29.png', 'social-preview.png',
];

const wall = document.getElementById('wall');
const message = document.getElementById('message');
const COLS = 16;
const CRACK = 600;
const SCATTER = 2200;
const SPREAD = 1600;
const TOTAL = CRACK + SPREAD + SCATTER;
let state = 'idle'; // idle | busy | done

const imgs = files.map((f, i) => {
  const cell = document.createElement('div');
  cell.className = 'cell';
  const img = new Image();
  img.src = f === 'social-preview.png' ? f : `images/${f}`;
  img.alt = `Day ${f === 'social-preview.png' ? 30 : parseInt(f, 10)} social preview`;
  img.draggable = false;
  cell.appendChild(img);
  wall.appendChild(cell);
  return img;
});

function fadeIn() {
  state = 'idle';
  message.classList.remove('show');
  [...imgs].sort(() => Math.random() - 0.5).forEach((img, i) => {
    img.classList.remove('gone');
    setTimeout(() => img.classList.add('in'), 80 + i * 90);
  });
}

function dissolve(img, startDelay) {
  const r = img.getBoundingClientRect();
  const dpr = window.devicePixelRatio || 1;
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(r.width * dpr);
  canvas.height = Math.round(r.height * dpr);
  Object.assign(canvas.style, {
    position: 'fixed', left: r.left + 'px', top: r.top + 'px',
    width: r.width + 'px', height: r.height + 'px', pointerEvents: 'none',
  });
  document.body.appendChild(canvas);
  const ctx = canvas.getContext('2d');
  ctx.scale(dpr, dpr);

  const size = r.width / COLS;
  const rows = Math.ceil(r.height / size);
  const tiles = [];
  const dir = Math.random() < 0.5 ? 1 : -1;
  // object-fit: cover crops the source, so map tiles to the visible source rect
  const nw = img.naturalWidth, nh = img.naturalHeight;
  const scale = Math.max(r.width / nw, r.height / nh);
  const vw = r.width / scale, vh = r.height / scale;
  const ox = (nw - vw) / 2, oy = (nh - vh) / 2;
  for (let y = 0; y < rows; y++) {
    for (let x = 0; x < COLS; x++) {
      const sweep = dir > 0 ? x / COLS : 1 - x / COLS;
      tiles.push({
        x, y,
        delay: CRACK + (Math.random() * 0.5 + sweep * 0.5) * SPREAD,
        dx: dir * 60 + (Math.random() - 0.5) * 100,
        dy: -20 - Math.random() * 100,
        rot: (Math.random() - 0.5) * 5,
        jx: (Math.random() - 0.5) * 2,
        jy: (Math.random() - 0.5) * 2,
      });
    }
  }

  const t0 = performance.now() + startDelay;

  function frame(now, first) {
    const t = Math.max(0, now - t0);
    ctx.clearRect(0, 0, r.width, r.height);
    const crack = Math.min(1, t / CRACK);
    for (const k of tiles) {
      const p = Math.min(1, Math.max(0, (t - k.delay) / SCATTER));
      if (p >= 1) continue;
      const e = p * p;
      const s = (1 - 0.7 * p) * (1 - crack / size * 1.2);
      ctx.save();
      ctx.globalAlpha = 1 - p;
      ctx.translate(k.x * size + size / 2 + k.jx * crack + k.dx * e, k.y * size + size / 2 + k.jy * crack + k.dy * e);
      ctx.rotate(k.rot * e);
      ctx.drawImage(img, ox + (k.x * size) / scale, oy + (k.y * size) / scale, size / scale, size / scale,
        -size * s / 2, -size * s / 2, size * s + 0.8 * (1 - crack), size * s + 0.8 * (1 - crack));
      ctx.restore();
    }
    if (first) return;
    if (t < TOTAL) requestAnimationFrame(frame);
    else canvas.remove();
  }
  // Paint the intact image on the canvas first, then hide the <img>, so there is no blank frame.
  frame(performance.now(), true);
  img.classList.add('gone');
  img.classList.remove('in');
  requestAnimationFrame(frame);
}

function dissolveAll() {
  state = 'busy';
  document.body.classList.add('busy');
  imgs.forEach((img) => dissolve(img, Math.random() * 600));
  setTimeout(() => {
    message.classList.add('show');
    state = 'done';
    document.body.classList.remove('busy');
    document.body.classList.add('done');
  }, TOTAL + 700);
}

function replay() {
  if (state !== 'done') return;
  document.body.classList.remove('done');
  fadeIn();
}

document.getElementById('replay').addEventListener('click', (event) => {
  event.stopPropagation();
  replay();
});

document.body.addEventListener('click', () => {
  if (state === 'idle') dissolveAll();
  else if (state === 'done') replay();
});

Promise.all(imgs.map((i) => i.decode().catch(() => {}))).then(() => fadeIn());
