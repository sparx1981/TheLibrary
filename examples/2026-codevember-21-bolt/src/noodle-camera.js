import { MathUtils, Quaternion, Spherical, Vector3 } from 'three';
import { FLOOR, SCENE_SCALE } from './bolt-choreography.js';

export const VERTICAL_FOV = 42;
const GROUND_DISTANCE_SCALE = .4;
function followAmount(dt,halfLife) {
  return halfLife===0 ? 1 : -Math.expm1(-Math.LN2*dt/halfLife);
}

// Solve the camera and its collider on the same fixed step as the bolt bodies.
// State weights arrive eased by the choreography's smoothstep transition.
export function createNoodleCamera(physics, noodle, view, damping) {
  const baseAim = new Vector3(view.offsetX,view.offsetY+(FLOOR+2)*SCENE_SCALE,view.offsetZ);
  const baseEye = new Vector3().setFromSpherical(new Spherical(view.distance,
    MathUtils.degToRad(90-view.elevation),MathUtils.degToRad(view.yaw))).add(baseAim);
  const position = baseEye.clone(), target = baseAim.clone();
  const head = new Vector3(), mount = new Vector3(), middle = new Vector3();
  const boomEye = new Vector3(), boomAim = new Vector3();
  const rideEye = new Vector3(), rideAim = new Vector3();
  const pileCenter = new Vector3(), pileAim = new Vector3();
  const anchor = new Vector3();
  const lens = new Vector3(), rotation = new Quaternion();
  position.lerpVectors(baseAim,baseEye,GROUND_DISTANCE_SCALE);
  const {body} = physics.addBody({body:{type:'kinematic',position:lens.copy(position).divideScalar(SCENE_SCALE)},
    shapes:[{type:'sphere',radius:1.45,friction:.12,restitution:0}]});
  const swayCenter = new Vector3(), swayAim = new Vector3();
  let pile = 0, sway = 0, ride = 0, spread = 0, heading = 0, tracking = false;
  let finalPile = 0, pileRadius = 0;
  const halfFov = MathUtils.degToRad(VERTICAL_FOV/2);
  let radiusToDistance = 1/(.88*Math.sin(halfFov));
  function compose() {
    const ground = 1-ride-spread;
    target.copy(baseAim).multiplyScalar(ground-pile-sway)
      .addScaledVector(pileAim,pile).addScaledVector(swayAim,sway);
    position.subVectors(baseEye,baseAim);
    const baseDistance = position.length();
    const extra = baseDistance ? Math.max(0,pileRadius*radiusToDistance/baseDistance-GROUND_DISTANCE_SCALE) : 0;
    position.multiplyScalar(GROUND_DISTANCE_SCALE*ground+extra*finalPile)
      .addScaledVector(baseAim,ground-pile-sway)
      .addScaledVector(pileCenter,pile).addScaledVector(swayCenter,sway)
      .addScaledVector(rideEye,ride).addScaledVector(boomEye,spread);
    target.addScaledVector(rideAim,ride).addScaledVector(boomAim,spread);
  }
  return {
    position,target,
    dropEntry(lane,radius) {
      // Signed distance to the top frustum plane, in physics-world units.
      const forward = new Vector3().subVectors(target,position).normalize();
      const up = new Vector3(0,1,0).addScaledVector(forward,-forward.y).normalize();
      const halfAngle = MathUtils.degToRad(VERTICAL_FOV/2);
      const normal = up.clone().multiplyScalar(Math.cos(halfAngle)).addScaledVector(forward,-Math.sin(halfAngle));
      const above = normal.dot(lane)-normal.dot(position)/SCENE_SCALE;
      const gap = Math.max(0,radius+.3-above);
      const entry = lane.clone();
      if (normal.y>.25) entry.y += gap/normal.y;
      else entry.addScaledVector(up,gap/Math.cos(halfAngle)); // Orbit looking up from below.
      return entry;
    },
    setAspect(aspect) {
      // Fit the bounding sphere to the narrower frustum dimension with a margin.
      const halfAngle = Math.atan(Math.tan(halfFov)*Math.min(1,aspect));
      radiusToDistance = 1/(.88*Math.sin(halfAngle));
    },
    get mounted() { return ride+spread > .001; },
    setDamping(next) { damping = next; },
    setBase(eye,aim) {
      baseEye.copy(eye);
      baseAim.copy(aim);
      compose();
    },
    step(dt,groupCenter,pileWeight,swayWeight,rideWeight,spreadWeight,extraWidth,finalPileWeight,frameRadius) {
      const positionFollow = followAmount(dt,damping.position);
      const aimFollow = followAmount(dt,damping.aim);
      // Seed each newly active shot at its own anchor. The cue blend eases it
      // into view while the filter absorbs subsequent movement of the bodies.
      if (pileWeight>0) {
        anchor.copy(groupCenter).multiplyScalar(SCENE_SCALE);
        pileCenter.lerp(anchor,pile>0 ? positionFollow : 1);
        pileAim.lerp(anchor,pile>0 ? aimFollow : 1);
      }
      if (swayWeight>0 || spreadWeight>0) noodle.spinePoint(.5,middle);
      if (swayWeight>0) {
        anchor.copy(middle);
        anchor.y += .8;
        anchor.multiplyScalar(SCENE_SCALE);
        swayCenter.lerp(anchor,sway>0 ? positionFollow : 1);
        swayAim.lerp(anchor,sway>0 ? aimFollow : 1);
      }
      if (rideWeight>0) {
        noodle.colliderCenter(4,anchor).multiplyScalar(SCENE_SCALE);
        anchor.y += 3; // World-space Y, after the sketch scale.
        rideEye.lerp(anchor,ride>0 ? positionFollow : 1);
        noodle.colliderCenter(2,anchor);
        rideAim.lerp(anchor.multiplyScalar(SCENE_SCALE),ride>0 ? aimFollow : 1);
      }
      if (spreadWeight>0) {
        noodle.spinePoint(1,head);
        noodle.spinePoint(1-3/22,mount);
        const dx = head.x-mount.x, dz = head.z-mount.z;
        if (Math.hypot(dx,dz)>.15) {
          const angle = Math.atan2(dx,dz);
          const turn = Math.atan2(Math.sin(angle-heading),Math.cos(angle-heading));
          heading = tracking ? heading+turn*followAmount(dt,.4*damping.position) : angle;
        }
        const x = Math.sin(heading), z = Math.cos(heading);
        // A shoulder boom leaves room to see the curve between mount and nose.
        anchor.set(-8*x+9*z,7.5,-8*z-9*x).multiplyScalar(1+.35*extraWidth)
          .add(mount).multiplyScalar(SCENE_SCALE);
        boomEye.lerp(anchor,spread>0 ? positionFollow : 1);
        anchor.copy(mount).lerp(head,.55).lerp(middle,.20+.25*extraWidth/(1+extraWidth)).multiplyScalar(SCENE_SCALE);
        boomAim.lerp(anchor,spread>0 ? aimFollow : 1);
        tracking = true;
      } else tracking = false;
      finalPile = finalPileWeight;
      pileRadius = frameRadius;
      pile = pileWeight; sway = swayWeight; ride = rideWeight; spread = spreadWeight;
      compose();
      lens.copy(position).divideScalar(SCENE_SCALE);
      body.setTargetTransform({position:lens,rotation},dt,true);
    },
  };
}
