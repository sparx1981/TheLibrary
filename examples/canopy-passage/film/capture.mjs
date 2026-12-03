import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as wait } from 'node:timers/promises';
import { createServer } from 'vite';
import { shots, fps } from './shots.mjs';

const filmDir = dirname(fileURLToPath(import.meta.url));
const root = resolve(filmDir, '..');
const chrome = process.env.FILM_CHROME;
const ffmpeg = process.env.FILM_FFMPEG || 'ffmpeg';
if (!chrome) throw new Error('Set FILM_CHROME to the path of Chrome or Chromium.');
const scout = process.argv.includes('--scout');
const selected = process.argv.slice(2).filter(arg => !arg.startsWith('--'));
const footage = shots.filter(shot => selected.length === 0 || selected.includes(shot.name));
if (!footage.length) throw new Error('No matching shots.');
const width = Number(process.env.FILM_WIDTH || 1280);
const height = Math.round(width * 9 / 16);
const sampleRate = Number(process.env.FILM_CAPTURE_FPS || fps);
const sceneHook = await readFile(join(filmDir, 'scene-hook.js'), 'utf8');

function replace(source, anchor, replacement) {
  if (source.split(anchor).length !== 2) throw new Error('Game entry changed at: ' + anchor);
  return source.replace(anchor, replacement);
}

// Load the actual game with a seekable camera. The Vite transform applies only to this capture server.
const server = await createServer({
  root, configFile: false, logLevel: 'error',
  server: { host: '127.0.0.1', port: 0 },
  plugins: [{
    name: 'canopy-film-camera',
    enforce: 'pre',
    transform(source, id) {
      if (id.replaceAll('\\', '/').replace(/\?.*$/, '') !== join(root, 'src/main.js').replaceAll('\\', '/')) return;
      source = "import { pathX } from './world/trail.js';\n" + source;
      source = replace(source, 'const economy=!stillFrame', 'const economy=query.has("economy") || !stillFrame');
      source = replace(source, "alpha:false", "alpha:false,preserveDrawingBuffer:true");
      source = replace(source, '  moveCrowns(elapsed);', '  if (filmPose) placeFilmCamera(filmPose);\n  moveCrowns(elapsed);');
      source = replace(source, '\nrenderer.setAnimationLoop(frame);', '\n' + sceneHook);
      return source;
    }
  }]
});

function connect(url) {
  const socket = new WebSocket(url);
  const pending = new Map();
  let id = 0;
  socket.addEventListener('message', event => {
    const message = JSON.parse(event.data);
    const waiter = pending.get(message.id);
    if (!waiter) return;
    pending.delete(message.id);
    if (message.error) waiter.reject(new Error(message.error.message));
    else waiter.resolve(message.result);
  });
  socket.addEventListener('close', () => {
    for (const waiter of pending.values()) waiter.reject(new Error('Chromium closed during capture.'));
  });
  return {
    socket,
    async send(method, params) {
      const key = ++id;
      return new Promise((resolve, reject) => {
        pending.set(key, { resolve, reject });
        socket.send(JSON.stringify({ id: key, method, params }));
      });
    }
  };
}

const profile = await mkdtemp(join(tmpdir(), 'canopy-cinema-'));
const output = scout ? join(root, 'review/output/film-scout') : join(filmDir, 'assets');
let browser;
let cdp;
try {
  await mkdir(output, { recursive: true });
  await server.listen();
  const graphics = process.env.FILM_GPU === 'native'
    ? ['--enable-gpu', '--use-gl=angle', '--use-angle=d3d11', '--ignore-gpu-blocklist']
    : ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'];
  browser = spawn(chrome, [
    '--headless=new', '--no-first-run', '--disable-default-apps', '--mute-audio',
    '--remote-debugging-port=0', '--remote-debugging-address=127.0.0.1',
    '--user-data-dir=' + profile, ...graphics, 'about:blank'
  ], { stdio: 'ignore', windowsHide: true });
  let launchError;
  browser.on('error', error => { launchError = error; });
  let target;
  for (let i = 0; i < 150 && !target; i++) {
    if (launchError) throw launchError;
    if (browser.exitCode !== null) throw new Error('Chromium exited before opening a capture tab.');
    try {
      const [port] = (await readFile(join(profile, 'DevToolsActivePort'), 'utf8')).split(/\s/);
      const pages = await (await fetch('http://127.0.0.1:' + port + '/json/list')).json();
      target = pages.find(page => page.type === 'page');
    } catch { await wait(100); }
  }
  if (!target) throw new Error('No Chromium capture tab.');
  cdp = connect(target.webSocketDebuggerUrl);
  await once(cdp.socket, 'open');
  const evaluate = async expression => {
    const result = await cdp.send('Runtime.evaluate', { expression, returnByValue: true });
    if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description || result.exceptionDetails.text);
    return result.result.value;
  };
  await cdp.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
  const url = new URL(server.resolvedUrls.local[0]);
  url.searchParams.set('still', '1');
  if (process.env.FILM_ECONOMY) url.searchParams.set('economy', '1');
  await cdp.send('Page.navigate', { url: url.href });
  for (let i = 0; i < 240; i++) {
    if (await evaluate('typeof window.captureCanopy === "function"')) break;
    if (i === 239) throw new Error('The film camera did not initialize.');
    await wait(200);
  }
  console.log('Game loaded at ' + width + ' × ' + height + ' · ' + await evaluate('window.canopyDriver'));

  for (const shot of footage) {
    const count = Math.ceil(shot.frames * sampleRate / fps);
    const take = async frame => {
      const time = frame / sampleRate;
      const progress = Math.min(1, time * fps / (shot.frames - 1));
      const data = await evaluate('window.captureCanopy(' + JSON.stringify({ shot, time, progress }) + ')');
      return Buffer.from(data.slice(data.indexOf(',') + 1), 'base64');
    };
    if (scout) {
      for (const frame of [0, Math.floor(count / 2), count - 1]) {
        await writeFile(join(output, shot.name + '-' + frame + '.jpg'), await take(frame));
      }
      console.log('Scouted ' + shot.name);
      continue;
    }
    const part = join(output, shot.name + '.partial.mp4');
    const encoder = spawn(ffmpeg, [
      '-hide_banner', '-loglevel', 'error', '-y', '-f', 'image2pipe', '-framerate', String(sampleRate),
      '-vcodec', 'mjpeg', '-i', '-', '-vf', 'fps=' + fps + ',tpad=stop_mode=clone:stop_duration=0.1',
      '-frames:v', String(shot.frames), '-c:v', 'libx264', '-preset', 'fast', '-crf', '16',
      '-pix_fmt', 'yuv420p', '-movflags', '+faststart', part
    ], { stdio: ['pipe', 'ignore', 'inherit'], windowsHide: true });
    const exit = once(encoder, 'exit');
    encoder.stdin.on('error', error => console.error(error.message));
    try {
      for (let frame = 0; frame < count; frame++) {
        if (!encoder.stdin.write(await take(frame))) await once(encoder.stdin, 'drain');
        if ((frame + 1) % 30 === 0) console.log(`${shot.name} ${frame + 1}/${count}`);
      }
    } finally {
      encoder.stdin.end();
    }
    const [code] = await exit;
    if (code !== 0) throw new Error('Encoding failed for ' + shot.name);
    await rename(part, join(output, shot.name + '.mp4'));
    console.log('Encoded ' + shot.name);
  }
} finally {
  if (cdp?.socket.readyState === WebSocket.OPEN) {
    await Promise.race([cdp.send('Browser.close').catch(() => {}), wait(1500)]);
    cdp.socket.close();
  }
  if (browser?.pid && browser.exitCode === null) browser.kill();
  await server.close();
  await rm(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }).catch(() => {});
}
