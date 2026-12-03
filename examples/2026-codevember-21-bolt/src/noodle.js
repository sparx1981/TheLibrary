import { CatmullRomCurve3, DynamicDrawUsage, Mesh, MeshBasicMaterial, Quaternion, TubeGeometry, Vector3 } from 'three';
import { FLOOR } from './bolt-choreography.js';
import { createChain } from './tangle/chain.js';

const LENGTH_SEGMENTS = 22;
const RADIAL_SEGMENTS = 6;
const SCALE = 3;
const RADIUS = .19*SCALE;

export function createNoodle() {
  const path = new CatmullRomCurve3([
    [-2.55,-.24], [-1.40,-.89], [-.16,-.49], [.68,.49], [1.52,.86], [2.42,.38],
  ].map(([x,z]) => new Vector3(x*SCALE,FLOOR+RADIUS,z*SCALE)));
  const pivot = path.getPointAt(.78);
  pivot.y = FLOOR;
  const geometry = new TubeGeometry(path,LENGTH_SEGMENTS,RADIUS,RADIAL_SEGMENTS);
  geometry.computeBoundingBox();
  const vertices = geometry.attributes.position;
  vertices.setUsage(DynamicDrawUsage);
  const material = new MeshBasicMaterial({color:0x3a6065,wireframe:true});
  const mesh = new Mesh(geometry,material);
  mesh.name = 'Noodle';
  mesh.frustumCulled = false;
  let chain, movingPath, floorBody, floorShape, boneScale = 1, radius = RADIUS, verticalRadius = RADIUS;
  let solverGravity = 0, floorLift = 0, midpointPull = 0;
  const midpoint = new Vector3();
  const center = new Vector3(), tangent = new Vector3(), localHead = new Vector3();
  const down = new Vector3(), side = new Vector3(), lastTangent = new Vector3(), twist = new Quaternion();
  const tailDown = new Vector3().fromBufferAttribute(vertices,0).sub(path.getPointAt(0)).normalize();
  const previousTail = path.getTangentAt(0), vertex = new Vector3();
  const length = path.getLength();
  const coilAxis = new Vector3(), coilSide = new Vector3(), coilUp = new Vector3();
  const guide = {points:path.getSpacedPoints(LENGTH_SEGMENTS),weight:0};
  // Resolve the helix in joint-space units. Each link gets the same available
  // length at every turn count, so winding trades forward reach for curvature.
  function guideCoil(flight) {
    coilAxis.copy(flight.direction).normalize();
    coilSide.set(coilAxis.z,0,-coilAxis.x).normalize();
    coilUp.crossVectors(coilAxis,coilSide);
    const sweep = 2*Math.PI*flight.turns;
    const radius = length*flight.motion.coilRadius/100*Math.min(1,flight.turns)/Math.max(2*Math.PI,sweep);
    const reach = Math.sqrt(Math.max(0,length*length-(radius*sweep)**2));
    for (let i=0;i<=LENGTH_SEGMENTS;i++) {
      const along = i/LENGTH_SEGMENTS;
      const angle = flight.phase-along*sweep;
      guide.points[i].copy(localHead)
        .addScaledVector(coilAxis,(.45-along)*reach)
        .addScaledVector(coilSide,radius*Math.cos(angle))
        .addScaledVector(coilUp,radius*Math.sin(angle));
    }
    guide.weight = flight.weight;
    localHead.lerp(guide.points[0],flight.weight);
  }
  function guideSway({angle,radius,archHeight,weight}) {
    // Walk back along the head's flight path by one link per station. A
    // steeper climb covers less horizontal angle for the same link length.
    const linkLength = length*boneScale/LENGTH_SEGMENTS;
    let phase = angle;
    const headX = radius*Math.sin(angle), headZ = -radius*Math.cos(angle);
    const headY = archHeight*Math.sin(angle)**2;
    for (let i=1;i<=LENGTH_SEGMENTS;i++) {
      const slope = archHeight*Math.sin(2*phase);
      const midpoint = phase-.5*linkLength/Math.hypot(radius,slope);
      phase -= linkLength/Math.hypot(radius,archHeight*Math.sin(2*midpoint));
      guide.points[i].set(radius*Math.sin(phase)-headX,archHeight*Math.sin(phase)**2-headY,
        -radius*Math.cos(phase)-headZ).divideScalar(boneScale).add(localHead);
    }
    guide.weight = weight;
  }
  // The joint solver works in bind-pose units. Scale its solved pose about
  // the floor for both the wireframe and the points that exert real forces.
  function scaleChainPoint(target) {
    if (midpointPull) target.lerp(midpoint,midpointPull);
    target.sub(pivot).multiplyScalar(boneScale).add(pivot);
    // Keep the bottom ring on the floor as link spacing changes independently of thickness.
    target.y += verticalRadius-RADIUS*boneScale+floorLift;
    return target;
  }

  function spinePoint(fraction,target = new Vector3()) {
    if (!movingPath) return path.getPointAt(fraction,target);
    return scaleChainPoint(movingPath.getPoint(fraction,target));
  }

  return {
    mesh,
    spinePoint,
    colliderCenter(index,target) {
      // Chain bodies run head to tail. Map their solver coordinates to the
      // same scaled pose used by the tube rings and bolt attachments.
      return scaleChainPoint(target.copy(chain.bodies[index].getPosition()));
    },
    bindSurface(along,around) {
      const u = along*LENGTH_SEGMENTS, v = around*RADIAL_SEGMENTS;
      const ring = Math.min(Math.floor(u),LENGTH_SEGMENTS-1);
      const side = Math.min(Math.floor(v),RADIAL_SEGMENTS-1);
      const x = u-ring, y = v-side;
      // TubeGeometry splits each quad along the (1,0) to (0,1) diagonal.
      const second = x+y>1;
      const offset = (ring*RADIAL_SEGMENTS+side)*6 + (second ? 3 : 0);
      const indices = geometry.index;
      return {
        a:indices.getX(offset), b:indices.getX(offset+1), c:indices.getX(offset+2),
        weights:second ? new Vector3(1-y,x+y-1,1-x) : new Vector3(1-x-y,x,y),
      };
    },
    surfacePoint({a,b,c,weights},target = new Vector3()) {
      return target.fromBufferAttribute(vertices,a).multiplyScalar(weights.x)
        .addScaledVector(vertex.fromBufferAttribute(vertices,b),weights.y)
        .addScaledVector(vertex.fromBufferAttribute(vertices,c),weights.z).applyMatrix4(mesh.matrix);
    },
    rotateAroundLens(eye,axis,angle) {
      if (angle===0 && mesh.quaternion.w===1 && mesh.position.lengthSq()===0) return;
      mesh.quaternion.setFromAxisAngle(axis,angle);
      mesh.position.copy(eye).applyQuaternion(mesh.quaternion).negate().add(eye);
      mesh.updateMatrix();
      if (!angle) return;
      // Lift the rotated surface only if its lower edge would enter the floor.
      const m = mesh.matrix.elements;
      let low = Infinity;
      for (let i=0;i<vertices.count;i++) {
        low = Math.min(low,m[1]*vertices.getX(i)+m[5]*vertices.getY(i)+m[9]*vertices.getZ(i)+m[13]);
      }
      if (low<FLOOR) {
        mesh.position.y += FLOOR-low;
        mesh.updateMatrix();
      }
    },
    configureJoints(settings) { chain?.configureJoints(settings); },
    startChain(jointSettings) {
      if (chain) return;
      const initialPoints = path.getSpacedPoints(LENGTH_SEGMENTS).reverse();
      chain = createChain({segments:initialPoints.length,radius:.33,core:.65,seed:0},
        {gravity:0,damping:2.8,followAcceleration:3.2,centerAttraction:0,twistResistance:7,
          colliderFriction:0,dragStrength:5},
        material,material,{enabled:false},{initialPoints,length:length/LENGTH_SEGMENTS,planar:true,open:true,jointSettings});
      movingPath = new CatmullRomCurve3(chain.bones.map(bone=>bone.position).reverse());
      chain.drag(0,initialPoints[0]);
    },
    unlockFlight() {
      if (!floorBody) {
        for (const body of chain.bodies) body.setMotionLocks({linearY:false,angularX:false,angularZ:false});
        floorBody = chain.world.createBody({type:'static',position:{x:0,y:FLOOR+RADIUS-.33-.5,z:0}});
        floorShape = floorBody.createBox({halfExtents:{x:100,y:.5,z:100},friction:.2});
      }
    },
    step(dt,target,lengthScale,radiusScale,gravity,flight,{heightRatio = 1, groundWidth = 1, holdPose = false, sway, gather = 0} = {}) {
      boneScale = lengthScale;
      radius = RADIUS*radiusScale;
      verticalRadius = radius*heightRatio;
      if (!holdPose) {
        const localGravity = gravity/boneScale;
        if (localGravity !== solverGravity) {
          solverGravity = localGravity;
          chain.world.setGravity({x:0,y:-localGravity,z:0});
        }
        localHead.copy(target).sub(pivot).divideScalar(boneScale).add(pivot);
        localHead.y = FLOOR+RADIUS+(target.y-FLOOR-RADIUS)/boneScale;
        if (sway) guideSway(sway);
        else if (flight) guideCoil(flight);
        chain.move(localHead);
        chain.update(dt,(flight || sway) ? guide : undefined);
      }
      // Gather around the solved chain where it landed, even far from its bind pose.
      midpointPull = .78*gather;
      if (midpointPull) movingPath.getPoint(.5,midpoint);
      floorLift = 0;
      let lowestY = Infinity;
      for (let i=0;i<=LENGTH_SEGMENTS;i++) {
        const fraction = i/LENGTH_SEGMENTS;
        spinePoint(fraction,center);
        movingPath.getTangent(fraction,tangent);
        // Parallel transport the cross section through climbs and overhangs.
        if (i === 0) {
          tailDown.applyQuaternion(twist.setFromUnitVectors(previousTail,tangent)).normalize();
          down.copy(tailDown);
          previousTail.copy(tangent);
        } else down.applyQuaternion(twist.setFromUnitVectors(lastTangent,tangent));
        side.crossVectors(down,tangent);
        lastTangent.copy(tangent);
        for (let j=0;j<=RADIAL_SEGMENTS;j++) {
          const angle = Math.PI*2*j/RADIAL_SEGMENTS;
          const a = radius*Math.cos(angle), b = radius*Math.sin(angle);
          const y = center.y+(a*down.y+b*side.y)*heightRatio;
          lowestY = Math.min(lowestY,y);
          vertices.setXYZ(i*(RADIAL_SEGMENTS+1)+j,
            center.x+(a*down.x+b*side.x)*groundWidth,
            y,
            center.z+(a*down.z+b*side.z)*groundWidth);
        }
      }
      // Lift the whole tube together so every barycentric attachment remains
      // on its original triangle even if the underlying chain grazes the floor.
      floorLift = Math.max(0,FLOOR-lowestY);
      if (floorLift>0) {
        for (let i=0;i<vertices.count;i++) vertices.setY(i,vertices.getY(i)+floorLift);
      }
      vertices.needsUpdate = true;
    },
    dispose() {
      chain?.dispose();
      floorShape?.delete();
      floorBody?.delete();
      geometry.dispose();
      material.dispose();
    },
  };
}
