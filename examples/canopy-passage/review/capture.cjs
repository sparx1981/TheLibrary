const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { setTimeout: pause } = require('node:timers/promises');

const [name, query = '', rawWidth = '1280', rawHeight = '720', variant='dev'] = process.argv.slice(2);
const mode=variant==='gpu-night-test'?'nightTest':variant==='gpu-traverse'?'traverse':variant==='gpu-photo'?'production':variant==='gpu-profile'?'profile':
  ['hardware','offline','localgpu'].includes(variant)?'interaction':variant;
const width = Number(rawWidth);
const height = Number(rawHeight);
if (!name || !/^[\w-]+$/.test(name) || ![width, height].every(n => Number.isInteger(n) && n >= 64 && n <= 4096)) {
  throw new Error('Usage: node review/capture.cjs NAME "s=4&pitch=-0.8" [width height variant]');
}
const nativeGpu=['localgpu','gpu-photo','gpu-profile','gpu-traverse','gpu-night-test'].includes(variant);
const fileMode=variant==='offline'||nativeGpu;
const delivered=path.resolve(__dirname,'../Canopy Passage.html');
const offlineEntry=fs.existsSync(delivered)?delivered:path.resolve(__dirname,'../dist/index.html');
const base = fileMode?require('node:url').pathToFileURL(offlineEntry):
  new URL(process.env.REVIEW_BASE_URL || (['production','interaction','sequence','profile'].includes(mode)?'http://127.0.0.1:4173/':'http://127.0.0.1:5173/'));
if (!fileMode && !['127.0.0.1', 'localhost', '[::1]'].includes(base.hostname)) throw new Error('Review uses a local server');
if(mode==='audio')base.pathname='/review/listen.html';
if(mode==='walktest')base.pathname='/review/locomotion.html';
const [parameters,fragment='']=query.split('#');
base.search=parameters;base.hash=fragment;
if(!['interaction','sequence','profile','traverse','nightTest'].includes(mode))base.searchParams.set('still', '1');

const chromium = process.env.REVIEW_CHROMIUM || (nativeGpu ? 'C:/Program Files/Google/Chrome/Application/chrome.exe' :
  process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA,'ms-playwright/chromium_headless_shell-1248/chrome-headless-shell-win64/chrome-headless-shell.exe'));
if (!chromium || !fs.existsSync(chromium)) throw new Error('Set REVIEW_CHROMIUM to the full path of a Chromium executable.');
const outputDir = path.join(__dirname, 'output');
fs.mkdirSync(outputDir, { recursive: true });
const out = path.join(outputDir, name + '.png');
const tmp = fs.realpathSync(os.tmpdir());
const profile = fs.mkdtempSync(path.join(tmp, 'canopy-review-'));
const cpu = variant!=='hardware' && process.env.REVIEW_GPU !== 'hardware';
const gpuFlags = nativeGpu?['--headless=new','--enable-gpu','--use-gl=angle','--use-angle=d3d11','--ignore-gpu-blocklist']:
  cpu ? ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'] : [];
let proc;
try {
  proc = spawn(chromium, ['--remote-debugging-port=0', '--remote-debugging-address=127.0.0.1',
    '--user-data-dir=' + profile, '--disable-default-apps', '--no-first-run', '--no-sandbox',
    '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--hide-scrollbars',
    '--window-size=' + width + ',' + height, ...gpuFlags, 'about:blank'],
  { windowsHide: true, stdio: ['ignore', 'ignore', 'pipe'] });
} catch (error) {
  fs.rmdirSync(profile);
  throw error;
}
const exited = new Promise(resolve => { proc.once('exit', resolve); proc.once('error', resolve); });
const start = Date.now();
let browserOutput = '';
let socket;
let send;
const pageErrors=[];
proc.once('spawn', () => fs.writeFileSync(path.join(profile, 'canopy-review-owner.json'),
  JSON.stringify({ browserPid: proc.pid, start, chromium })));

const endpoint = new Promise((resolve, reject) => {
  proc.on('error', reject);
  proc.once('exit', code => reject(new Error('Chromium exited (' + code + ') ' + browserOutput)));
  proc.stderr.on('data', chunk => {
    browserOutput = (browserOutput + chunk).slice(-8000);
    const match = browserOutput.match(/DevTools listening on ws:\/\/127\.0\.0\.1:(\d+)/);
    if (match) resolve('http://127.0.0.1:' + match[1]);
  });
});

async function protocol(wsURL) {
  socket = new WebSocket(wsURL);
  await new Promise((resolve, reject) => {
    socket.addEventListener('open', resolve, { once: true });
    socket.addEventListener('error', () => reject(new Error('Could not connect to Chromium')), { once: true });
  });
  const pending = new Map();
  let nextId = 0;
  socket.addEventListener('message', ({ data }) => {
    const message = JSON.parse(data);
    if (message.id) {
      const waiter = pending.get(message.id);
      if (!waiter) return;
      pending.delete(message.id);
      if (message.error) waiter.reject(new Error(waiter.method + ': ' + message.error.message));
      else waiter.resolve(message.result);
    } else if (message.method === 'Runtime.exceptionThrown') {
      const d = message.params.exceptionDetails;
      pageErrors.push(d.exception?.description || d.text);
      console.error('[page exception]', d.exception?.description || d.text);
    } else if (message.method === 'Runtime.consoleAPICalled' && ['warning', 'error'].includes(message.params.type)) {
      if(message.params.type==='error')pageErrors.push(message.params.args.map(v=>v.value??v.description).join(' '));
      console.error('[page ' + message.params.type + ']', ...message.params.args.map(v => v.value ?? v.description));
    }
  });
  socket.addEventListener('close', () => {
    for (const waiter of pending.values()) waiter.reject(new Error('Chromium closed during ' + waiter.method));
    pending.clear();
  });
  return (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++nextId;
    pending.set(id, { method, resolve, reject });
    socket.send(JSON.stringify({ id, method, params }));
  });
}

async function capture() {
  const debugHttp = await endpoint;
  const pages = await (await fetch(debugHttp + '/json/list')).json();
  const page = pages.find(t => t.type === 'page');
  if (!page) throw new Error('Chromium opened no screenshot page');
  send = await protocol(page.webSocketDebuggerUrl);
  await Promise.all([send('Page.enable'), send('Runtime.enable'), send('Emulation.setDeviceMetricsOverride',
    { width, height, deviceScaleFactor: 1, mobile: false })]);
  if(fileMode){
    await send('Network.enable');
    await send('Network.emulateNetworkConditions',{offline:true,latency:0,downloadThroughput:0,uploadThroughput:0});
  }
  if(mode==='nightTest')await send('Page.addScriptToEvaluateOnNewDocument',{source:`
    const glp=WebGL2RenderingContext.prototype, locations=new WeakMap();
    const get=glp.getUniformLocation, scalar=glp.uniform1f, matrix=glp.uniformMatrix4fv;
    window.computedLight={camera:null,night:null,intermediate:false};
    glp.getUniformLocation=function(program,name){const loc=get.call(this,program,name);if(loc)locations.set(loc,name);return loc;};
    glp.uniform1f=function(loc,v){if(locations.get(loc)==='nightAmount'){
      computedLight.night=v;if(v>.02&&v<.98)computedLight.intermediate=true;
    }return scalar.apply(this,arguments);};
    glp.uniformMatrix4fv=function(loc,transpose,v){if(locations.get(loc)==='cameraToWorld'){
      computedLight.camera=[v[12],v[13],v[14]];
    }return matrix.apply(this,arguments);};
    const NativeAudio=window.AudioContext;window.AudioContext=new Proxy(NativeAudio,{construct(target,args){
      const ctx=new target(...args);window.testAudio=ctx;return ctx;
    }});
  `});
  if(mode==='profile')await send('Page.addScriptToEvaluateOnNewDocument',{source:`
    const proto=WebGL2RenderingContext.prototype, original=proto.useProgram, names=new WeakMap();
    let programName='none', frameCount=0; window.__profile=[];let current={};
    proto.useProgram=function(p){if(p){if(!names.has(p)){
      const code=this.getAttachedShaders(p).map(s=>this.getShaderSource(s)).join(' ');
      const vars=['vCanopy','vForestSurface','vBumpMapUv','rockCover','vDamp','stickP','featherPosition','vStone','minnowPose','shadowMatrix','instPos','vMapUv','flex','leafWind','forestVisibility','vColor','morphTargetInfluences','vWeather','seconds','fullscreen'];
      names.set(p,(code.match(/#define SHADER_NAME (\\w+)/)?.[1]??'shader')+' '+vars.filter(v=>code.includes(v)).join('.'));}
      programName=names.get(p);}return original.apply(this,arguments);};
    for(const [key,countIndex,instIndex] of [['drawElements',1,0],['drawArrays',2,0],['drawElementsInstanced',1,4]]){
      const fn=proto[key];proto[key]=function(){const n=arguments[countIndex]*(instIndex?arguments[instIndex]:1);
        current[programName]=(current[programName]||0)+n/3;return fn.apply(this,arguments);};}
    const native=window.requestAnimationFrame.bind(window);
    window.requestAnimationFrame=fn=>native(t=>{current={};fn(t);
      if(document.documentElement?.dataset.ready){
        const gl=document.querySelector('canvas').getContext('webgl2');
        gl.readPixels(0,0,1,1,gl.RGBA,gl.UNSIGNED_BYTE,new Uint8Array(4));
        window.__profile.push({t:performance.now(),c:current});if(window.__profile.length>20)window.__profile.shift();
      }});
  `});
  if(mode==='interaction')await send('Page.addScriptToEvaluateOnNewDocument',{source:`
    window.__qaAudio=[];window.__qaFrames=[];
    const Audio=window.AudioContext;
    window.AudioContext=new Proxy(Audio,{construct(target,args){
      const context=new target(...args);window.__qaAudio.push(context);return context;
    }});
    const Native=window.requestAnimationFrame.bind(window);
    window.requestAnimationFrame=fn=>Native(t=>{window.__qaFrames.push(t);fn(t);});
  `});
  const nav = await send('Page.navigate', { url: base.href });
  if (nav.errorText) throw new Error(nav.errorText + ' for ' + base.href);
  console.log('Local viewport opened.');
  const limit = Date.now() + 150000;
  let ready = false;
  while (Date.now() < limit) {
    if(pageErrors.length)throw new Error('Page failed to initialize: '+pageErrors[0]);
    try {
      const result = await send('Runtime.evaluate', { expression: "document.documentElement?.dataset.ready === 'true'", returnByValue: true });
      if (result.result.value) { ready = true; break; }
    } catch (err) {
      if (!/context|navigat/i.test(err.message)) throw err;
    }
    await pause(110);
  }
  if (!ready) throw new Error('Readiness timed out at ' + base.href + '\n' + browserOutput);
  console.log('Scene submitted after '+((Date.now()-start)/1000).toFixed(1)+'s.');
  if(mode==='nightTest'){
    const read=async expr=>(await send('Runtime.evaluate',{expression:expr,returnByValue:true})).result.value;
    const check=async (expr,label)=>{
      const until=Date.now()+15000;
      while(Date.now()<until){
        if(pageErrors.length)throw Error(pageErrors.join(' '));
        if(await read(expr))return;
        await pause(80);
      }
      throw Error(label+' timed out: '+JSON.stringify(await read('[document.documentElement.dataset.timeOfDay,computedLight]')));
    };
    const key=(type,key,code,n,extra={})=>send('Input.dispatchKeyEvent',{type,key,code,windowsVirtualKeyCode:n,...extra});
    const selectWanted=night=>check('document.documentElement.dataset.timeOfDay==="'+(night?'night':'day')+
      '" && computedLight.night==='+Number(night),'Light state '+night);
    await selectWanted(false);
    const startPosition=await read('computedLight.camera');
    await key('keyDown','n','KeyN',78);await key('keyDown','n','KeyN',78,{autoRepeat:true});
    await key('keyUp','n','KeyN',78);await selectWanted(true);
    await check("window.testAudio?.state==='running'",'Stereo audio');
    const afterSwitch=await read('computedLight.camera');
    if(Math.hypot(...afterSwitch.map((v,i)=>v-startPosition[i]))>.035)throw Error('Camera moved during toggle.');
    const shot=await send('Page.captureScreenshot',{format:'png',fromSurface:true});
    fs.writeFileSync(out,Buffer.from(shot.data,'base64'));
    await key('keyDown','w','KeyW',87);await pause(950);
    await key('keyDown','n','KeyN',78);await key('keyUp','n','KeyN',78);
    await selectWanted(false);await key('keyUp','w','KeyW',87);
    const afterWalk=await read('computedLight.camera');
    if(startPosition[2]-afterWalk[2]<1.3)throw Error('Walking stopped during the light transition.');
    await send('Emulation.setTouchEmulationEnabled',{enabled:true,maxTouchPoints:4});
    const points=[{x:width*.36,y:height*.60,id:1},{x:width*.65,y:height*.57,id:2}];
    const touch=(type,pts)=>send('Input.dispatchTouchEvent',{type,touchPoints:pts});
    const tap=async()=>{await touch('touchStart',points);await pause(46);await touch('touchEnd',[]);};
    await tap();
    if(await read("document.documentElement.dataset.timeOfDay!=='day'"))throw Error('One touch chord switched time.');
    await pause(570);await tap();await pause(99);await tap();await selectWanted(true);
    await pause(560);
    await touch('touchStart',points);
    await touch('touchMove',points.map((p,i)=>({...p,x:p.x+(i?18:0),y:p.y-(i?0:50)})));
    await touch('touchEnd',[]);await pause(85);await tap();
    if(await read("document.documentElement.dataset.timeOfDay!=='night'"))throw Error('Walking gesture switched time.');
    const health=await read(`({audio:testAudio.state,stereoChannels:testAudio.destination.channelCount,
      transition:computedLight.intermediate,visibleText:document.body.innerText.trim(),
      remoteRequests:performance.getEntriesByType('resource').filter(x=>/^https?:/.test(x.name)).length})`);
    if(!health.transition || health.visibleText || health.remoteRequests)throw Error(JSON.stringify(health));
    console.log(JSON.stringify({startPosition,afterSwitch,afterWalk,...health,touch:'double chord only'}));return;
  }
  if(mode==='traverse'){
    const picture=async label=>{
      const shot=await send('Page.captureScreenshot',{format:'png',fromSurface:true});
      fs.writeFileSync(path.join(outputDir,name+'-'+label+'.png'),Buffer.from(shot.data,'base64'));
      console.log('Walking camera: '+label);
    };
    await picture('entrance');
    await send('Input.dispatchKeyEvent',{type:'keyDown',key:'w',code:'KeyW',windowsVirtualKeyCode:87});
    const entered=Date.now();
    for(const [seconds,label] of [[20,'narrow'],[38,'ruins'],[61,'bank']]){
      await pause(Math.max(0,entered+seconds*1000-Date.now()));await picture(label);
      if(pageErrors.length)throw Error('Walk failed '+pageErrors.join(' '));
    }
    await send('Input.dispatchKeyEvent',{type:'keyUp',key:'w',code:'KeyW',windowsVirtualKeyCode:87});
    return;
  }
  if(mode==='profile'){
    const pt=await send('Runtime.evaluate',{expression:`new Promise(done=>{const id=setInterval(()=>{if(__profile.length>=10){
     clearInterval(id);done(__profile.map(({t,c},i)=>({delta:i?Math.round(t-__profile[i-1].t):0,
       c:i===5?Object.entries(c).sort((a,b)=>b[1]-a[1]).slice(0,8):undefined,all:Math.round(Object.values(c).reduce((x,y)=>x+y,0))})));}},90);})`,
     awaitPromise:true,returnByValue:true});
    console.log(JSON.stringify(pt.result.value));return;
  }
  if(mode==='sequence'){
    for(let frame=0;frame<4;frame++){
      if(frame===1)await send('Input.dispatchKeyEvent',{type:'keyDown',key:'w',code:'KeyW',windowsVirtualKeyCode:87});
      if(frame)await pause(460);
      const snapshot=await send('Page.captureScreenshot',{format:'png',fromSurface:true});
      const file=path.join(outputDir,name+'-'+frame+'.png');
      fs.writeFileSync(file,Buffer.from(snapshot.data,'base64'));
      console.log(file,((Date.now()-start)/1000).toFixed(1)+'s');
    }
    await send('Input.dispatchKeyEvent',{type:'keyUp',key:'w',code:'KeyW',windowsVirtualKeyCode:87});
    if(pageErrors.length)throw Error('Errors on walking sequence '+JSON.stringify(pageErrors));
    return;
  }
  if(mode==='walktest'){
    const result=await send('Runtime.evaluate',{expression:'window.walkReport',returnByValue:true});
    if(pageErrors.length||!result.result.value?.passed)throw Error('Path validation failed '+JSON.stringify([result.result.value,pageErrors]));
    console.log(JSON.stringify(result.result.value));return;
  }
  if(mode==='interaction'){
    const evaluate=async expression=>(await send('Runtime.evaluate',{expression,returnByValue:true})).result.value;
    const imageHash=async()=>require('node:crypto').createHash('sha256').update(
      (await send('Page.captureScreenshot',{format:'png',fromSurface:true})).data).digest('hex');
    const before=await imageHash();
    await send('Input.dispatchKeyEvent',{type:'keyDown',key:'w',code:'KeyW',windowsVirtualKeyCode:87});
    await pause(1550);
    await send('Input.dispatchKeyEvent',{type:'keyUp',key:'w',code:'KeyW',windowsVirtualKeyCode:87});
    await send('Input.dispatchMouseEvent',{type:'mousePressed',x:width/2,y:height/2,button:'left',clickCount:1});
    await send('Input.dispatchMouseEvent',{type:'mouseReleased',x:width/2,y:height/2,button:'left',clickCount:1});
    const nativeLock=await send('Runtime.evaluate',{expression:`(async()=>{const end=performance.now()+850;
      while(!document.pointerLockElement&&performance.now()<end)await new Promise(r=>setTimeout(r,32));
      return document.pointerLockElement===document.querySelector('canvas');})()`,awaitPromise:true,returnByValue:true});
    const locked=nativeLock.result.value;
    await send('Input.dispatchMouseEvent',{type:'mouseMoved',x:width/2+44,y:height/2+3});
    await send('Input.dispatchKeyEvent',{type:'keyDown',key:'ArrowRight',code:'ArrowRight',windowsVirtualKeyCode:39});
    await pause(650);
    await send('Input.dispatchKeyEvent',{type:'keyUp',key:'ArrowRight',code:'ArrowRight',windowsVirtualKeyCode:39});
    if(locked)await send('Runtime.evaluate',{expression:'document.exitPointerLock()'});
    const after=await imageHash();
    const suspended=await send('Runtime.evaluate',{expression:`(async()=>{
      window.dispatchEvent(new Event('blur'));const deadline=performance.now()+6000;
      while(__qaAudio[0]?.state!=='suspended'&&performance.now()<deadline)await new Promise(r=>setTimeout(r,75));
      return __qaAudio[0]?.state;
    })()`,awaitPromise:true,returnByValue:true});
    await send('Runtime.evaluate',{expression:"window.dispatchEvent(new Event('focus'))"});
    await send('Input.dispatchKeyEvent',{type:'keyDown',key:'ArrowUp',code:'ArrowUp',windowsVirtualKeyCode:38});
    await send('Input.dispatchKeyEvent',{type:'keyUp',key:'ArrowUp',code:'ArrowUp',windowsVirtualKeyCode:38});
    const resumeDeadline = Date.now() + 10000;
    while (await evaluate("window.__qaAudio[0]?.state") !== 'running' && Date.now() < resumeDeadline) {
      await pause(100);
    }
    const details=await evaluate(`({
      frames:window.__qaFrames.length,
      audio:window.__qaAudio.map(c=>({state:c.state,seconds:c.currentTime,channels:c.destination.channelCount})),
      driver:(()=>{const gl=document.querySelector('canvas').getContext('webgl2'),info=gl.getExtension('WEBGL_debug_renderer_info');
        return info?gl.getParameter(info.UNMASKED_RENDERER_WEBGL):gl.getParameter(gl.RENDERER);})(),
      medianFrameIntervalMs:(()=>{const t=window.__qaFrames.slice(2);const d=t.slice(1).map((v,i)=>v-t[i]).filter(n=>n>1).sort((a,b)=>a-b);
        return +(d[Math.floor(d.length/2)]||0).toFixed(1);})(),
      remote:performance.getEntriesByType('resource').filter(r=>/^https?:/.test(r.name)&&new URL(r.name).origin!==location.origin).map(r=>r.name),
      visibleText:document.body.innerText.trim(),canvas:[document.querySelector('canvas').width,document.querySelector('canvas').height]
    })`);
    if(suspended.result.value!=='suspended'||!details.audio.some(a=>a.state==='running'&&a.seconds>.1)||details.remote.length||details.visibleText||before===after||pageErrors.length)
      throw Error('Interactive validation failed '+JSON.stringify({details,changed:before!==after,pageErrors}));
    console.log('Interactive controls and audio',JSON.stringify({...details,locked,changed:before!==after,blur:suspended.result.value}));
    return;
  }
  if(mode==='audio'){
    const recording=await send('Runtime.evaluate',{expression:'window.reviewAudio',returnByValue:true});
    if(!recording.result.value)throw new Error('No offline recording was available');
    const audioFile=path.join(outputDir,name+'.wav');
    fs.writeFileSync(audioFile,Buffer.from(recording.result.value,'base64'));
    console.log(audioFile,fs.statSync(audioFile).size+' bytes');
    return;
  }
  await within(send('Runtime.evaluate', { expression: 'new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))', awaitPromise: true }),4500).catch(()=>{});
  const result = await send('Page.captureScreenshot', { format: 'png', fromSurface: true, captureBeyondViewport: false });
  fs.writeFileSync(out, Buffer.from(result.data, 'base64'));
  console.log(`${out} ${width}x${height} ${((Date.now() - start) / 1000).toFixed(1)}s`);
}

function within(work, ms) {
  let timer;
  return Promise.race([work, new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error('Timed out after ' + ms + 'ms')), ms);
  })]).finally(() => clearTimeout(timer));
}

async function shutdown() {
  if (send && socket.readyState === WebSocket.OPEN) {
    // Commit a new, GPU-free document before asking Chromium to unwind the process tree.
    try {
      await within(send('Page.navigate', { url: 'about:blank' }), 10000);
      await within(send('Page.getFrameTree'), 3000);
    } catch { /* A renderer may already be gone after a page or GPU failure. */ }
    try { await within(send('Browser.close'), 7000); } catch { /* Socket loss accompanies normal exit. */ }
  }
  try {
    await within(exited, 12000);
  } catch {
    if (proc.pid && proc.exitCode === null && proc.signalCode === null) {
      console.error('Chromium shutdown timed out; closing this capture process tree, PID', proc.pid);
      if (process.platform === 'win32') {
        const killer = spawn('taskkill.exe', ['/PID', String(proc.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' });
        await within(new Promise(resolve => { killer.once('close', resolve); killer.once('error', resolve); }), 7000).catch(() => {});
      }
      if (proc.exitCode === null && proc.signalCode === null) proc.kill();
      await within(exited, 3000).catch(() => {});
    }
  }
  if (socket?.readyState === WebSocket.OPEN) socket.close();
  proc.stderr.destroy();
  const actual = fs.realpathSync(profile);
  if (path.dirname(actual) === tmp && path.basename(actual).startsWith('canopy-review-')) {
    try { fs.rmSync(actual, { recursive: true, force: true, maxRetries: 7, retryDelay: 200 }); }
    catch (error) { console.error('Isolated Chromium profile was still in use:', error.message); }
  }
}

const interrupted = new Promise((_, reject) => {
  process.once('SIGINT', () => reject(new Error('Capture interrupted')));
  process.once('SIGTERM', () => reject(new Error('Capture interrupted')));
});
within(Promise.race([capture(), interrupted]), 240000).catch(error => {
  console.error(error.message);
  process.exitCode = 1;
}).finally(shutdown);
