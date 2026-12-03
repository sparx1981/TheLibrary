import { CatmullRomCurve3, DynamicDrawUsage, Group, InstancedMesh, MathUtils, Matrix4, Quaternion, Vector3, Vector4 } from 'three';
import { createBoltInk } from './bolt-ink.js';
import { createBoltModels } from './bolt-models.js';
import { BOLT_COUNT, BOLT_STATE, DROP_AIRTIME, DROP_DURATION, FLOOR, SCENE_SCALE, applyStandingForce, makePlaces, marchSteps, standingPulse, transitionAmount } from './bolt-choreography.js';
import { createNoodleCamera } from './noodle-camera.js';
import { createNoodle } from './noodle.js';
import { createPhysics } from './physics.js';
import { randomSource } from './random.js';
import { BEATS_PER_BAR, CHORUS_BARS, cueAt, MARCH_END, MARCH_START, phraseStrength, SCORE_CPS, SCORE_CUES } from './score-cues.js';

const UP = new Vector3(0,1,0), ONE = new Vector3(1,1,1);

const DROP_HZ = 120;
const PILE_RADIUS = 4;
const NOODLE_DAMPING = .6;
const MAX_NOODLE_ACCELERATION = 3.2;
const MARCH_BEATS = (MARCH_END-MARCH_START)*BEATS_PER_BAR;
const marchRoute = new CatmullRomCurve3([
  [0,0], [5,-1.75], [-7,-2.9], [-21,-1], [-23,.95],
  [-11,1.6], [8,.2], [-4,-2.4], [-16,-.45],
].map(([x,z]) => new Vector3(x,0,z)));

// One two-bar flight phrase. The crossing passes are at different heights.
const flightRoute = new CatmullRomCurve3([
  [0,0,0], [4,2,-3], [5,6,-6], [1,9,-5], [-3,7,-2],
  [-5,4,2], [-2,2,5], [2,3,5], [3,5,2], [0,2,1],
].map(([x,y,z])=>new Vector3(x,y,z)),true);
const usesCoilGuide = state => state===BOLT_STATE.ROLLERCOASTER || state===BOLT_STATE.SPREAD;
const FLIGHT_SCALE = 2.15;

export function createBoltPile(settings,standingNotes = []) {
  const root = new Group();
  root.name = 'Bolt chorus';
  root.scale.setScalar(SCENE_SCALE);
  const ink = createBoltInk(), models = createBoltModels();
  const noodle = createNoodle();
  root.add(noodle.mesh);
  let properties = settings.physics;
  let gravity = properties.dropGravity;
  const physics = createPhysics({ gravity, friction:properties.boltFriction });
  function createGround(halfWidth,groundFriction) {
    return physics.addBody({
      body: {type:'static',position:{x:0,y:FLOOR-.5,z:0}},
      shapes: [{type:'box',halfExtents:{x:halfWidth,y:.5,z:halfWidth},friction:groundFriction}],
    });
  }
  let groundHalfWidth = properties.groundSize/2;
  let ground = createGround(groundHalfWidth,properties.groundFriction);
  function resizeGround(halfWidth,friction) {
    const previous = ground;
    ground = createGround(halfWidth,friction);
    groundHalfWidth = halfWidth;
    physics.removeBody(previous);
  }
  const shot = createNoodleCamera(physics,noodle,settings.camera,settings.cameraDamping);
  const random = randomSource(settings.generation.seed);
  for (let i=models.length-1; i>0; i--) {
    const j = Math.floor(random()*(i+1));
    [models[i],models[j]] = [models[j],models[i]];
  }
  const batches = models.map((model, family) => {
    const count = Math.ceil((BOLT_COUNT-family)/models.length);
    const solid = new InstancedMesh(model.geometry,ink.surface,count);
    const strokes = new InstancedMesh(model.linework,ink.strokes,count);
    solid.instanceMatrix.setUsage(DynamicDrawUsage);
    strokes.instanceMatrix = solid.instanceMatrix;
    solid.name = model.id;
    strokes.name = model.id + ' ink';
    solid.count = strokes.count = 0;
    solid.castShadow = solid.receiveShadow = true;
    solid.layers.enable(1);
    solid.frustumCulled = strokes.frustumCulled = false;
    strokes.renderOrder = 2;
    root.add(solid,strokes);
    return { model,solid,strokes };
  });

  const bolts = [];
  let colliderCount = 0;
  const axis = new Vector3();
  const rotation = new Quaternion(), matrix = new Matrix4();
  const places = makePlaces(random);
  for (const [i,place] of places.entries()) {
    const batch = batches[i%batches.length];
    const position = new Vector3(place.x,FLOOR+place.height,place.z);
    const tiltAxis = new Vector3(Math.cos(place.heading),0,Math.sin(place.heading));
    const birthRotation = new Quaternion().setFromAxisAngle(tiltAxis,place.tilt);
    bolts.push({ place,batch,position,birthRotation,index:Math.floor(i/models.length) });
  }
  // Keep nearby releases on nearby sections of the tube.
  const orderedBolts = [...bolts].sort((a,b)=>a.place.x-b.place.x);
  for (const [i,bolt] of orderedBolts.entries()) {
    bolt.station = (i+.5)/BOLT_COUNT;
    bolt.surface = noodle.bindSurface(bolt.station,random());
    bolt.target = noodle.surfacePoint(bolt.surface);
    bolt.targetVelocity = new Vector3();
  }

  let emitted = 0, dropTime = 0, dropClockOffset = 0, followDropClock = false;
  let standingCycle = 0;
  let transitionProgress = 1;
  // Drop, Marching, Rollercoaster and Spread weights. Standing is the remaining weight.
  const weights = new Vector4(1,0,0,0), fromWeights = weights.clone(), toWeights = weights.clone();
  let flightBeat = 0, swayBeat = 0, swayWeight = 0, fromSway = 0;
  let phrase = SCORE_CUES[0], phraseBeats = 0;
  let finalPile = 0, fromFinalPile = 0, landingPull = 1;
  const swayOrigin = new Vector3();
  const sway = {angle:0,radius:9.5,archHeight:0,weight:0};
  let scoreCue = SCORE_CUES[0], manualCue;
  const flight = {phase:0,turns:0,direction:new Vector3(),motion:settings.motion,weight:0};
  let spreadAngle = 0, exitAngle = 0;
  const orbitEye = new Vector3(), orbitAxis = new Vector3();
  const takeoff = new Vector3(), flightOffset = new Vector3();
  let marchBeat = 0, marchTravel = 0, marchScale = 1, chainStarted = false;
  const headHome = noodle.spinePoint(1), headTarget = headHome.clone();
  const turn = new Vector3();
  let state = BOLT_STATE.DROP, finished = false, elapsed = 0, cycle = 0, scoreClockRunning = false;
  function release(bolt) {
    const {position:lane,birthRotation,batch} = bolt;
    const model = batch.model;
    const bounds = Math.hypot(Math.max(-model.low,model.high),model.radius);
    bolt.bounds = bounds;
    const position = shot.dropEntry(lane,bounds);
    // Enter already falling. Aim back at the seeded lane on low camera orbits.
    const linearVelocity = lane.clone().sub(position).divideScalar(DROP_AIRTIME);
    linearVelocity.y = Math.min(0,(FLOOR+1-position.y)/DROP_AIRTIME + .5*gravity*DROP_AIRTIME);
    const {linearDamping,angularDamping,restitution} = properties;
    bolt.entry = physics.addBody({
      shapes:batch.model.colliders.map(shape=>({...shape,restitution})),
      body:{position,rotation:birthRotation,linearVelocity,linearDamping,angularDamping},
    });
    const {body,shapes} = bolt.entry;
    bolt.body = body;
    bolt.mass = body.getMass();
    colliderCount += shapes.length;
    batch.solid.count++;
    batch.strokes.count = batch.solid.count;
  }
  function updateInstances() {
    for (let i=0; i<emitted; i++) {
      const bolt = bolts[i], pose = bolt.body.getTransform();
      matrix.compose(pose.position,rotation.copy(pose.rotation).normalize(),ONE);
      bolt.batch.solid.setMatrixAt(bolt.index,matrix);
    }
    for (const {solid} of batches) solid.instanceMatrix.needsUpdate = true;
  }

  function stateGravity() {
    return swayWeight*(properties.swayGravity-properties.gravity)+weights.x*properties.dropGravity+weights.y*properties.marchGravity+weights.z*properties.flightGravity
      +weights.w*properties.spreadGravity+(1-weights.x-weights.y-weights.z-weights.w)*properties.gravity;
  }

  function setGravity() {
    gravity = stateGravity();
    physics.configure({gravity,friction:properties.boltFriction});
  }

  function refreshContacts(body) {
    // Box3D mixes material coefficients when a contact is created.
    const linear = body.getLinearVelocity(), angular = body.getAngularVelocity();
    body.setEnabled(false);
    body.setEnabled(true);
    body.setLinearVelocity(linear);
    body.setAngularVelocity(angular);
  }

  function configurePhysics(next) {
    const previous = properties;
    const groundSizeChanged = next.groundSize !== previous.groundSize;
    if (groundSizeChanged) resizeGround(next.groundSize/2,next.groundFriction);
    properties = next;
    if (next.jointStiffness!==previous.jointStiffness || next.jointBendLimit!==previous.jointBendLimit ||
        next.jointTwistMin!==previous.jointTwistMin || next.jointTwistMax!==previous.jointTwistMax) {
      noodle.configureJoints(next);
    }
    const boltFrictionChanged = next.boltFriction !== previous.boltFriction;
    const groundFrictionChanged = next.groundFriction !== previous.groundFriction;
    ground.shapeOptions[0].friction = next.groundFriction;
    if (groundSizeChanged || boltFrictionChanged || groundFrictionChanged ||
      stateGravity() !== gravity) {
      setGravity();
    }
    if (groundFrictionChanged && !groundSizeChanged && !boltFrictionChanged) refreshContacts(ground.body);
    const linearChanged = next.linearDamping !== previous.linearDamping;
    const angularChanged = next.angularDamping !== previous.angularDamping;
    const bounceChanged = next.restitution !== previous.restitution;
    if (!linearChanged && !angularChanged && !bounceChanged && !boltFrictionChanged) return;
    for (let i=0; i<emitted; i++) {
      const {body,shapes} = bolts[i].entry;
      if (linearChanged) body.setLinearDamping(next.linearDamping);
      if (angularChanged) body.setAngularDamping(next.angularDamping);
      if (bounceChanged) for (const shape of shapes) shape.setRestitution(next.restitution);
      if (boltFrictionChanged || bounceChanged) refreshContacts(body);
    }
  }

  function enter(next, restart = false) {
    if (next === state && !restart) return;
    if (usesCoilGuide(state) || state===BOLT_STATE.SWAY) {
      headTarget.y = headHome.y;
    }
    state = next;
    if (next===BOLT_STATE.STANDING) {
      standingCycle = manualCue?.cycle ?? Math.max(cycle,SCORE_CUES[1].cycle);
    }
    phrase = manualCue ?? scoreCue;
    const following = SCORE_CUES[SCORE_CUES.indexOf(phrase)+1];
    phraseBeats = ((following?.cycle ?? CHORUS_BARS)-phrase.cycle)*BEATS_PER_BAR;
    exitAngle = Math.atan2(Math.sin(spreadAngle),Math.cos(spreadAngle));
    fromSway = swayWeight;
    fromFinalPile = finalPile;
    fromWeights.copy(weights);
    toWeights.set(Number(next===BOLT_STATE.DROP),Number(next===BOLT_STATE.MARCHING),Number(next===BOLT_STATE.ROLLERCOASTER),Number(next===BOLT_STATE.SPREAD));
    transitionProgress = 0;
    if (next === BOLT_STATE.MARCHING || next===BOLT_STATE.SWAY || usesCoilGuide(next) || (phrase.finalPile && next===BOLT_STATE.DROP)) {
      noodle.startChain(properties);
      chainStarted = true;
    }
    if (next === BOLT_STATE.SWAY) {
      swayBeat = 0;
      noodle.spinePoint(1,swayOrigin);
      noodle.unlockFlight();
    }
    if (next === BOLT_STATE.MARCHING) {
      marchBeat = marchTravel = 0;
      marchScale = 1;
      turn.set(0,0,0);
    }
    if (usesCoilGuide(next)) {
      flightBeat = 0;
      flight.phase = 0;
      noodle.spinePoint(1,takeoff);
      noodle.unlockFlight();
    }
  }

  function nextBeat(current,start,total,dt) {
    const beatStep = dt*SCORE_CPS*BEATS_PER_BAR;
    const scoreBeat = (cycle-start)*BEATS_PER_BAR;
    const next = scoreClockRunning && !manualCue ? scoreBeat : current+beatStep;
    return Math.min(total,Math.max(current,next));
  }

  function advanceNoodle(dt) {
    const cue = cueAt(cycle);
    if (cue !== scoreCue) {
      scoreCue = cue;
      manualCue = undefined;
      enter(cue.state,true);
    }
    if ((!manualCue && scoreCue===SCORE_CUES[0] && state===BOLT_STATE.DROP && dropTime===DROP_DURATION && !followDropClock && !scoreClockRunning) ||
        (state===BOLT_STATE.MARCHING && marchBeat>=MARCH_BEATS) ||
        (state===BOLT_STATE.ROLLERCOASTER && flightBeat>=phraseBeats)) {
      enter(BOLT_STATE.STANDING);
    }
    const blendSeconds = Math.min(flight.motion.transitionSeconds,(phrase.blendBeats ?? Infinity)/(BEATS_PER_BAR*SCORE_CPS));
    transitionProgress = Math.min(1,transitionProgress+dt/blendSeconds);
    const blend = transitionAmount(transitionProgress,1);
    weights.lerpVectors(fromWeights,toWeights,blend);
    finalPile = MathUtils.lerp(fromFinalPile,Number(!!phrase.finalPile),blend);
    swayWeight = MathUtils.lerp(fromSway,Number(state===BOLT_STATE.SWAY),blend);
    const blendedGravity = stateGravity();
    if (blendedGravity !== gravity) {
      gravity = blendedGravity;
      physics.world.setGravity({x:0,y:-gravity,z:0});
    }
    const air = weights.z+weights.w;
    spreadAngle = state===BOLT_STATE.SPREAD
      ? (spreadAngle+MathUtils.degToRad(flight.motion.spreadRotation)*dt*weights.w)%(2*Math.PI)
      : exitAngle*(1-blend);
    const coil = usesCoilGuide(state);
    const settling = phrase.finalPile && state===BOLT_STATE.DROP;
    const holdPose = settling || (state===BOLT_STATE.SPREAD && transitionProgress===1);
    // Once the tonic releases, hold the landing site still. Let go over the
    // last downbeat so gravity and contact friction finish the pile at rest.
    landingPull = settling ? 1-MathUtils.smoothstep(cycle,CHORUS_BARS-1,CHORUS_BARS-.5) : 1;
    if (state === BOLT_STATE.MARCHING) {
      const previousTurnX = turn.x;
      marchBeat = nextBeat(marchBeat,MARCH_START,MARCH_BEATS,dt);
      const bar = Math.floor(marchBeat/BEATS_PER_BAR);
      const beatInBar = marchBeat%BEATS_PER_BAR;
      // The first three bass figures have three attacks and a beat of rest.
      // The fourth bar carries its tremolo through to the downbeat.
      const activeBeats = bar < 3 ? 3 : BEATS_PER_BAR;
      const progress = bar + Math.min(1,marchSteps(beatInBar)/activeBeats);
      marchRoute.getPoint(progress*BEATS_PER_BAR/MARCH_BEATS,turn);
      marchScale = 1+3*MathUtils.smoothstep(marchBeat,0,8);
      marchTravel += (turn.x-previousTurnX)*properties.marchStride;
      const edge = properties.groundSize/2-1;
      headTarget.x = Math.max(-edge,Math.min(edge,headHome.x+marchTravel));
      headTarget.z = Math.max(-edge,Math.min(edge,headHome.z+turn.z*properties.marchSway));
    } else if (state===BOLT_STATE.SWAY) {
      swayBeat = nextBeat(swayBeat,phrase.cycle,manualCue ? Infinity : phraseBeats,dt);
      const bars = swayBeat/BEATS_PER_BAR;
      sway.angle = Math.PI*bars;
      sway.archHeight = 6+6*phraseStrength(phrase,bars);
      sway.weight = swayWeight;
      // One lap in two bars, with one climb and dive per bar.
      const height = headHome.y+4.5+sway.archHeight*Math.sin(sway.angle)**2;
      headTarget.set(swayOrigin.x+swayWeight*sway.radius*Math.sin(sway.angle),
        MathUtils.lerp(swayOrigin.y,height,swayWeight),
        swayOrigin.z+swayWeight*sway.radius*(1-Math.cos(sway.angle)));
    } else if (coil && !holdPose) {
      const winding = state===BOLT_STATE.SPREAD ? flight.motion.spreadWinding/100 : 1;
      const previousBeat = flightBeat;
      flightBeat = nextBeat(flightBeat,phrase.cycle,phraseBeats,dt);
      const strength = manualCue ? 1 : phraseStrength(phrase,flightBeat/BEATS_PER_BAR);
      flight.phase += (flightBeat-previousBeat)/BEATS_PER_BAR*2*Math.PI*flight.motion.coilRate*winding;
      // Wind on the first bar of each pair and open the spacing on the answer.
      flight.turns = flight.motion.coilTurns*winding*strength*(.82-.18*Math.cos(Math.PI*flightBeat/BEATS_PER_BAR));
      const lap = flightBeat/16;
      flightRoute.getPointAt(lap%1,flightOffset);
      flightRoute.getTangentAt(lap%1,flight.direction);
      // Each crossing gains altitude on the ascent and unwinds into the landing.
      const launch = MathUtils.smoothstep(flightBeat,0,2);
      const landing = 1-MathUtils.smoothstep(flightBeat,phraseBeats-3,phraseBeats);
      const altitude = launch*landing;
      flight.weight = air*altitude;
      headTarget.set(takeoff.x+flightOffset.x*1.6*landing,
        headHome.y+altitude*strength*flight.motion.flightHeight*(.65+.055*flightOffset.y+.10*lap),
        takeoff.z+flightOffset.z*1.5*landing);
    }
    if (!chainStarted) return;
    const radiusScale = 1+(marchScale-1)*weights.y+(FLIGHT_SCALE-1)*air
      +FLIGHT_SCALE*(3*flight.motion.spreadSize-1)*weights.w;
    const lengthScale = 1+(marchScale*properties.marchBoneLength/100-1)*weights.y
      +(FLIGHT_SCALE-1)*weights.z+(2*FLIGHT_SCALE-1)*weights.w;
    const heightRatio = MathUtils.lerp(1,properties.marchHeight/100,weights.y);
    // The closing chord draws the assigned surface points into a short stretch
    // of noodle. Each bolt still gathers by its own tip as the lift releases.
    noodle.step(dt,headTarget,lengthScale,radiusScale,gravity,coil ? flight : undefined,{
      heightRatio, groundWidth:1+weights.y, holdPose, gather:finalPile, sway:state===BOLT_STATE.SWAY ? sway : undefined,
    });
  }

  physics.onBeforeStep(dt => {
    if (dropTime < DROP_DURATION) {
      dropTime = Math.min(DROP_DURATION,followDropClock ? Math.max(dropTime,cycle/SCORE_CPS+dropClockOffset) : dropTime+dt);
      while (emitted<BOLT_COUNT && bolts[emitted].place.release<=dropTime) release(bolts[emitted++]);
      if (state === BOLT_STATE.DROP && transitionProgress===1 && !manualCue && cycle<SCORE_CUES[1].cycle) return;
    }

    advanceNoodle(dt);
    // At the written rests, let standing bolts bow onto their sides. A short
    // lateral pull at each raised tip loses leverage as that tip reaches the floor.
    if (state===BOLT_STATE.DROP && phrase.recline) {
      for (let i=0;i<emitted;i++) {
        const {body,batch,mass,place} = bolts[i];
        const tip = body.getWorldPoint(batch.model.localForcePoint);
        const raised = MathUtils.smoothstep(tip.y-FLOOR,batch.model.radius+.05,batch.model.high-batch.model.low);
        const force = weights.x*mass*gravity*raised*landingPull;
        if (force>0) body.applyForce({x:.6*force*Math.cos(place.heading),y:-.4*force,z:.6*force*Math.sin(place.heading)},tip,true);
      }
    }
    const lift = 1-weights.x-weights.z-weights.w-swayWeight;
    const liftFraction = properties.standingLift/100;
    if (lift <= 0 || liftFraction === 0 || gravity === 0) return;
    const standing = Math.max(0,lift-weights.y);
    standingCycle = scoreClockRunning ? cycle : standingCycle+dt*SCORE_CPS;
    for (let i=0; i<emitted; i++) {
      const bolt = bolts[i];
      const point = bolt.body.getWorldPoint(bolt.batch.model.localForcePoint);
      let noteLift = 0;
      if (standing>0 && standingNotes.length) {
        const pulse = standingPulse(standingNotes,standingCycle,bolt.station);
        // Taper the musical lift above the standing tip height. Gravity
        // brings the bolt down again as the note releases.
        const model = bolt.batch.model;
        const clearance = Math.max(0,point.y-FLOOR-(model.high-model.low));
        noteLift = standing*Math.max(0,2.6*pulse-2.4*clearance);
      }
      applyStandingForce(bolt.body,point,bolt.mass*gravity,lift,liftFraction,noteLift);
    }
  });

  const groupCenter = new Vector3();
  let closingRadius = 0;
  physics.onBeforeStep(dt => {
    // Compose the camera from the unrotated spine first. Its lens is the pivot
    // and its viewing direction is the axis for both the wireframe and springs.
    const followPile = weights.y + finalPile;
    if (followPile>0) {
      groupCenter.set(0,0,0);
      for (let i=0;i<emitted;i++) groupCenter.add(bolts[i].body.getPosition());
      groupCenter.divideScalar(emitted);
    }
    if (phrase.finalPile && state===BOLT_STATE.DROP && weights.x>.5) {
      // Keep the widest measured extent through the release so the closing
      // camera holds its distance as individual bolts roll to rest.
      for (let i=0;i<emitted;i++) {
        const bolt = bolts[i];
        closingRadius = Math.max(closingRadius,groupCenter.distanceTo(bolt.body.getPosition())+bolt.bounds);
      }
    } else closingRadius = 0;
    const frameRadius = Math.max(PILE_RADIUS+2,closingRadius)*SCENE_SCALE;
    shot.step(dt,groupCenter,followPile,swayWeight,weights.z,weights.w,(flight.motion.spreadSize-1)*weights.w,finalPile,frameRadius);
    if (!chainStarted) return;
    orbitEye.copy(shot.position).divideScalar(SCENE_SCALE);
    orbitAxis.subVectors(shot.target,shot.position).normalize();
    noodle.rotateAroundLens(orbitEye,orbitAxis,spreadAngle);
    for (const {surface,target,targetVelocity} of bolts) {
      targetVelocity.copy(target);
      noodle.surfacePoint(surface,target);
      targetVelocity.subVectors(target,targetVelocity).multiplyScalar(1/dt);
    }
  });

  const noodleForce = new Vector3(), lever = new Vector3(), relativeVelocity = new Vector3();
  physics.onBeforeStep(dt => {
    const pull = properties.noodlePull*landingPull;
    if (pull === 0) return;
    // Bring the stronger pull in with the lift so the initial heap can open up.
    const gathering = 1-weights.x;
    const tow = weights.y + finalPile*weights.x;
    const air = Math.min(1,weights.z+weights.w+swayWeight);
    // Reserve the standing lift. Ground attraction can use the remaining weight
    // to follow a raised or lowered face without lifting a resting bolt free.
    const verticalBudget = gravity*(1-gathering*properties.standingLift/100);
    const stiffness = properties.flightStiffness*pull;
    const damping = 2*Math.sqrt(stiffness)*properties.flightDamping;
    const springGain = air/(1+dt*damping+dt*dt*stiffness);
    for (let i=0; i<emitted; i++) {
      const {body,mass,target,targetVelocity,batch} = bolts[i];
      const tip = body.getWorldPoint(batch.model.localForcePoint);
      lever.subVectors(tip,body.getWorldCenterOfMass());
      relativeVelocity.crossVectors(body.getAngularVelocity(),lever).add(body.getLinearVelocity());
      relativeVelocity.subVectors(targetVelocity,relativeVelocity);
      if (air>0 && stiffness>0) {
        noodleForce.subVectors(target,tip).multiplyScalar(stiffness);
        noodleForce.addScaledVector(relativeVelocity,damping).clampLength(0,4*stiffness)
          .multiplyScalar(mass*springGain);
        body.applyForce(noodleForce,tip,true);
      }
      if (air===1) continue;
      noodleForce.subVectors(target,tip);
      noodleForce.y *= gathering;
      const distance = noodleForce.length();
      // Rein in outliers while giving bolts in the pile space to pivot upright.
      const outside = Math.max(0,distance-PILE_RADIUS);
      const gatheringForce = Math.min(.32,.18*distance)+1.15*outside*gathering;
      const acceleration = MathUtils.lerp(gatheringForce,5*distance,tow);
      const groundDamping = MathUtils.lerp(NOODLE_DAMPING*Math.min(1,outside)*gathering,3,tow);
      noodleForce.setLength(acceleration);
      noodleForce.x += groundDamping*relativeVelocity.x;
      noodleForce.y += groundDamping*relativeVelocity.y*gathering;
      noodleForce.z += groundDamping*relativeVelocity.z;
      noodleForce.clampLength(0,MathUtils.lerp(MAX_NOODLE_ACCELERATION,24,tow)).multiplyScalar(mass*pull*(1-air));
      const limit = mass*verticalBudget*(1-air);
      noodleForce.y = gathering ? MathUtils.clamp(noodleForce.y,-limit,limit) : 0;
      body.applyForce(noodleForce,tip,true);
    }
  });

  // Box3D uses finite boxes. Extend the slab before a bolt can cross its edge,
  // including on steps when the attraction is off or the minimum width shrank.
  physics.onBeforeStep(dt => {
    let required = 0, substeps = 4;
    for (let i=0;i<emitted;i++) {
      const body = bolts[i].body;
      const p = body.getPosition(), v = body.getLinearVelocity();
      // Resolve fast landings in increments smaller than a bolt's shaft.
      if (p.y+Math.min(0,v.y)*dt<FLOOR+2) {
        substeps = Math.max(substeps,Math.ceil(-v.y*dt/.1));
      }
      const extent = Math.max(Math.abs(p.x)+dt*Math.abs(v.x),Math.abs(p.z)+dt*Math.abs(v.z));
      required = Math.max(required,extent+2); // Includes the longest bolt's half-length.
    }
    if (required>=groundHalfWidth) resizeGround(Math.max(groundHalfWidth*2,required*1.25),properties.groundFriction);
    return {substeps};
  });


  function stepSimulation(dt, scoreCycle, scoreAdvancing, useScoreForDrop = scoreAdvancing) {
    if (dt <= 0) return false;
    cycle = scoreCycle;
    scoreClockRunning = scoreAdvancing;
    followDropClock = useScoreForDrop;
    elapsed += dt;
    const stepped = dropTime < DROP_DURATION ? physics.step(dt,1/DROP_HZ) : physics.step(dt);
    if (stepped) finished = !manualCue && cycle >= CHORUS_BARS;
    return stepped;
  }

  const study = {
    root, shot, configurePhysics,
    get finished() { return finished; },
    get movement() { return state; },
    get state() {
      let meanHeight = 0, meanTilt = 0, meanRadius = 0, tipDistance = 0;
      for (let i=0; i<emitted; i++) {
        const bolt = bolts[i], pose = bolt.body.getTransform();
        tipDistance += bolt.target.distanceTo(bolt.body.getWorldPoint(bolt.batch.model.localForcePoint));
        meanHeight += pose.position.y - FLOOR;
        meanRadius += Math.hypot(pose.position.x,pose.position.z);
        meanTilt += Math.abs(axis.copy(UP).applyQuaternion(pose.rotation).y);
      }
      return { count:BOLT_COUNT, types:models.map(m=>m.id), colliders:colliderCount, elapsed,
        emitted, dropTime, meanHeight:meanHeight/Math.max(1,emitted),
        meanTilt:meanTilt/Math.max(1,emitted), meanRadius:meanRadius/Math.max(1,emitted),
        cycle, movement:state, meanTipDistance:tipDistance/Math.max(1,emitted),
        gravity, boltFriction:properties.boltFriction, groundFriction:properties.groundFriction, groundSize:properties.groundSize,
        noodlePull:properties.noodlePull, finished };
    },
    configureMotion(next) { flight.motion = next; },
    configure(next) {
      study.configureMotion(next.motion);
      shot.setDamping(next.cameraDamping);
      configurePhysics(next.physics);
      ink.configure(next);
      noodle.mesh.visible = next.visibility.noodle;
      const {wireframe,opacity} = next.materials.body;
      for (const {strokes} of batches) strokes.visible = !wireframe && opacity > 0;
    },
    resize(width,height) {
      ink.resize(width,height);
      shot.setAspect(width/height);
    },
    selectCue(cue) {
      manualCue = cue;
      scoreCue = cueAt(cycle);
      finished = false;
      enter(cue.state,phrase!==cue);
    },
    get activeCue() {
      const cue = manualCue ?? scoreCue;
      return cue.label && cue.state===state ? cue : SCORE_CUES.find(entry=>entry.label && entry.state===state);
    },
    seek(targetCycle) {
      if (!Number.isFinite(targetCycle)) return;
      cycle = MathUtils.clamp(targetCycle,0,CHORUS_BARS);
      const cue = cueAt(cycle);
      // Keep the release cadence independent of the distance jumped.
      dropClockOffset = dropTime-cycle/SCORE_CPS;
      manualCue = undefined;
      scoreCue = cue;
      if (phrase!==cue || state!==cue.state) enter(cue.state,true);
      const beat = (cycle-cue.cycle)*BEATS_PER_BAR;
      if (state===BOLT_STATE.MARCHING) marchBeat = beat;
      if (state===BOLT_STATE.SWAY) swayBeat = beat;
      if (usesCoilGuide(state)) {
        const winding = state===BOLT_STATE.SPREAD ? flight.motion.spreadWinding/100 : 1;
        flight.phase += (beat-flightBeat)/BEATS_PER_BAR*2*Math.PI*flight.motion.coilRate*winding;
        flightBeat = beat;
      }
      standingCycle = cycle;
      finished = cycle===CHORUS_BARS;
    },
    step(dt, scoreCycle, scoreAdvancing, useScoreForDrop) {
      if (!stepSimulation(dt,scoreCycle,scoreAdvancing,useScoreForDrop)) return false;
      updateInstances();
      return true;
    },
    dispose() {
      physics.dispose(); noodle.dispose(); root.removeFromParent(); ink.dispose();
      for (const {solid,strokes,model} of batches) {
        solid.dispose(); strokes.dispose(); model.geometry.dispose(); model.linework.dispose();
      }
    },
  };
  study.configure(settings);
  release(bolts[emitted++]);
  updateInstances();
  return study;
}
