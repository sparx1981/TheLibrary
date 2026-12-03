import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { createSetupHandler } from '../server/setup-api.js';
import { defaultSetup, validateSetup } from '../src/settings.js';

test('the inherited setup API round-trips the studio and rejects foreign writes', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'bolt-setup-'));
  const file = join(dir, 'settings.json');
  const handler = createSetupHandler(file);

  async function request(method, body, id = '21-bolt') {
    const req = Readable.from(body ? [JSON.stringify(body)] : []);
    Object.assign(req, { method, url: '/api/setup', headers: {
      host: '127.0.0.1:1234', 'content-type': 'application/json', 'x-sketch-id': id,
    } });
    let value;
    const headers = {};
    const res = { setHeader(key, data) { headers[key] = data; }, end(json) { value = JSON.parse(json); } };
    await handler(req, res, () => assert.fail('Unexpected route'));
    return { value, status: res.statusCode, headers };
  }

  try {
    const defaults = defaultSetup();
    assert.deepEqual((await request('GET')).value, defaults);
    const setup = defaultSetup();
    setup.generation.seed = 784;
    setup.motion = { ...setup.motion, speed: 1.75, playing: false, transitionSeconds:2.4 };
    Object.assign(setup.physics,{ dropGravity:28, gravity:14, boltFriction:.37, groundFriction:1.1, groundSize:315,
      linearDamping:1.2, angularDamping:2.3, restitution:.24, standingLift:87, noodlePull:2.25, marchStride:.75, marchSway:3, marchBoneLength:58,marchHeight:30,spreadGravity:.75 });
    Object.assign(setup.motion,{coilTurns:2.75,coilRadius:72,coilRate:-.5,flightHeight:23,spreadSize:5,spreadWinding:25,spreadRotation:-15});
    Object.assign(setup.physics,{marchGravity:15,flightGravity:.3,flightStiffness:124,flightDamping:1.2,jointStiffness:5,jointBendLimit:36,jointTwistMin:-25,jointTwistMax:75});
    setup.lighting.directional.height = 17;
    setup.lighting.spotlight.enabled = true;
    setup.lighting.fill.castShadow = true;
    setup.lighting.environment.rotation = 22;
    setup.lighting.occlusion.enabled = true;
    setup.focus.enabled = true;
    setup.bloom.enabled = true;
    setup.studio.backgroundStart = '#365889';
    setup.studio.backgroundStop = '#100819';
    setup.darkPalette.backgroundStart = '#46523b';
    setup.darkPalette.backgroundStop = '#030b0a';
    setup.drafting.darkMode = true;
    setup.audio.enabled = false;
    setup.audio.volume = .48;
    setup.audio.arrangement = 'Chamber Chorus';
    assert.equal(validateSetup({audio:{volume:.48}}).audio.arrangement,'Chamber Chorus');
    for (const name of ['Willow Harp','Processional Brass','Singing Iron']) {
      const {audio} = validateSetup({audio:{enabled:false,volume:.48,arrangement:name}});
      assert.deepEqual(audio,{enabled:false,volume:.48,arrangement:'Chamber Chorus'});
    }
    assert.equal(validateSetup({audio:{arrangement:'Original'}}).audio.arrangement,'Original');
    setup.materials.body.roughness = .16;
    setup.materials.body.wireframe = true;
    setup.paletteId = 'glacier';
    setup.camera.distance = 12;
    setup.cameraDamping = {position:0,aim:1.25};
    setup.visibility.fps = true;
    setup.visibility.noodle = true;

    assert.equal((await request('PUT', setup, '20-cocoon')).status, 409);
    assert.equal((await request('PUT', setup)).status, 200);
    const saved = await request('GET');
    assert.equal(saved.headers['X-Sketch-Id'], '21-bolt');
    assert.deepEqual(saved.value, setup);
    assert.deepEqual(JSON.parse(await readFile(file, 'utf8')), setup);
    assert.equal((await request('PUT', { ...setup, motion: { speed: -1 } })).status, 400);
    assert.equal((await request('PUT', { ...setup, audio: { volume: 2 } })).status, 400);
    assert.equal((await request('PUT', { ...setup, physics: { standingLift:100 } })).status, 400);
    assert.equal((await request('PUT', { ...setup, physics: { noodlePull:-1 } })).status, 400);
    assert.equal((await request('PUT', { ...setup, physics: { groundSize:0 } })).status, 400);
    assert.deepEqual((await request('GET')).value, setup);

    assert.deepEqual(validateSetup({}), defaults);
    assert.deepEqual(validateSetup({version:2,camera:{distance:10}}).cameraDamping,{position:.35,aim:.35});
    assert.equal(validateSetup({visibility:{fps:true}}).visibility.noodle,false);
    const oldGravity = validateSetup({physics:{gravity:13}}).physics;
    assert.equal(oldGravity.marchGravity,13);
    assert.equal(oldGravity.flightGravity,1.2);
    assert.equal(validateSetup({physics:{gravity:13,marchGravity:0}}).physics.marchGravity,0);
    const legacyFriction = validateSetup({ version:2, physics:{friction:.42} }).physics;
    assert.equal(legacyFriction.boltFriction,.42);
    assert.equal(legacyFriction.groundFriction,.42);
    assert.equal(validateSetup({ physics:{friction:.42,groundFriction:0} }).physics.groundFriction,0);
    assert.equal(validateSetup({ version: 1, materials: { body: { color: '#f8f4e9' } } }).materials.body.color, '#ffffff');
    assert.equal(validateSetup({ version: 1, materials: { body: { color: '#dd4422' } } }).materials.body.color, '#dd4422');
    assert.equal(validateSetup({ version: 2, materials: { body: { color: '#f8f4e9' } } }).materials.body.color, '#f8f4e9');
    const early = { ...setup, version: 0, motion: { ...setup.motion, feedSpeed: 1.75, speed:undefined },
      studio: { background: '#365889' }, darkPalette: { background: '#46523b' }, bassVoice: { waveform: 'sine', note: 48 } };
    assert.equal((await request('PUT', early)).status, 200);
    assert.deepEqual((await request('GET')).value, {
      ...setup,
      studio: { ...defaults.studio, backgroundStart: '#365889' },
      darkPalette: { ...defaults.darkPalette, backgroundStart: '#46523b' },
    });
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
