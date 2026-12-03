// From 04-tangle-drafting. Bolt supplies an open, floor-level starting pose.
import { getPhysicsEngine } from '../physics.js';
import { createBassPush, defaultBassPush } from './bass-push.js';
import { MathUtils, Bone, CylinderGeometry, Float32BufferAttribute, Skeleton, SkinnedMesh, Sphere, Uint16BufferAttribute, Vector3, Quaternion } from 'three';
export function createChain(shape, motion, outerMaterial, innerMaterial, bass=defaultBassPush(),
  { initialPoints, length=.4, planar=false, open=false, jointSettings } = {}) {
  const engine=getPhysicsEngine();
  const count=Math.round(shape.segments),radius=shape.radius;
  const world=new engine.World({gravity:{x:0,y:-motion.gravity,z:0},enableSleep:false,enableContinuous:true,contactHertz:60,contactDampingRatio:1,contactSpeed:10});
  const bodies=[],bones=[],shapes=[],joints=[],masses=[];
  const up=new Vector3(0,1,0),axis=new Vector3(1,0,0),bindRotation=new Quaternion().setFromUnitVectors(up,axis);
  for(let i=0;i<count;i++){
    const x=(i-(count-1)/2)*length;
    const bone=new Bone();bone.position.set(x,.65,0);bone.quaternion.copy(bindRotation);bone.updateMatrixWorld(true);bones.push(bone);
  }
  const skeleton=new Skeleton(bones);skeleton.calculateInverses();
  function skin(r,material,endInset=0){
    const geometry=new CylinderGeometry(r,r,count*length-2*endInset,20,count*4,false);geometry.rotateZ(-Math.PI/2);geometry.translate(0,.65,0);
    const pos=geometry.attributes.position,uv=geometry.attributes.uv,indices=[],weights=[];
    for(let v=0;v<pos.count;v++){
      const along=Math.max(0,Math.min(count-1,(pos.getX(v)-bones[0].position.x)/length)),i=Math.floor(along),a=along-i;
      for(const o of [-1,0,1,2])indices.push(Math.max(0,Math.min(count-1,i+o)));
      weights.push((1-a)**3/6,(3*a**3-6*a*a+4)/6,(-3*a**3+3*a*a+3*a+1)/6,a**3/6);
      uv.setXY(v,pos.getX(v)/(count*length)+.5,uv.getX(v));
    }
    geometry.setAttribute('skinIndex',new Uint16BufferAttribute(indices,4));geometry.setAttribute('skinWeight',new Float32BufferAttribute(weights,4));
    const mesh=new SkinnedMesh(geometry,material);mesh.frustumCulled=false;mesh.bind(skeleton);mesh.receiveShadow=true;mesh.boundingSphere=new Sphere(new Vector3(),count*length);return mesh;
  }
  const coreRadius=radius*shape.core;
  // Leave one full wick thickness between each wick cap and the glass cap.
  const outer=skin(radius,outerMaterial),core=skin(coreRadius,innerMaterial,2*coreRadius);core.castShadow=true;
  const points=initialPoints ?? [];let angle=shape.seed*.71;
  if(!initialPoints)for(let i=0;i<count;i++){const r=2.1+.009*i;angle+=length/r;points.push(new Vector3(Math.cos(angle)*r,.65+.18*Math.sin(angle*1.7),Math.sin(angle)*r));}
  const rotations=points.map((p,i)=>new Quaternion().setFromUnitVectors(up,new Vector3().subVectors(points[Math.min(count-1,i+1)],points[Math.max(0,i-1)]).normalize()));
  const {jointStiffness=motion.twistResistance*.25,jointBendLimit=60,
    jointTwistMin=-90,jointTwistMax=90} = jointSettings ?? {};
  for(let i=0;i<count;i++){
    const body=world.createBody({type:'dynamic',position:points[i],rotation:rotations[i],
      linearDamping:motion.damping,angularDamping:motion.damping,
      ...(planar ? {motionLocks:{linearY:true,angularX:true,angularZ:true}} : {})});
    const collider=body.createCapsule({height:Math.max(.02,length-2*radius),radius,density:18,friction:motion.colliderFriction});
    bodies.push(body);shapes.push(collider);masses.push(body.getMass());
    if(!i)continue;
    const pivot=new Vector3().addVectors(points[i-1],points[i]).multiplyScalar(.5);
    const frame=new Quaternion().setFromUnitVectors(axis,new Vector3().subVectors(points[i],points[i-1]).normalize());
    const joint=world.createSphericalJoint(bodies[i-1],body,{
      localFrameA:{position:bodies[i-1].getLocalPoint(pivot),rotation:rotations[i-1].clone().invert().multiply(frame)},
      localFrameB:{position:body.getLocalPoint(pivot),rotation:rotations[i].clone().invert().multiply(frame)},
      collideConnected:false,enableConeLimit:true,coneAngle:MathUtils.degToRad(jointBendLimit),enableTwistLimit:true,
      lowerTwistAngle:MathUtils.degToRad(jointTwistMin),upperTwistAngle:MathUtils.degToRad(jointTwistMax),
      enableSpring:jointStiffness>0,hertz:jointStiffness,dampingRatio:.7
    });joints.push(joint);
  }
  let settings=motion,accumulator=0,grab=null;
  const bassPush=createBassPush(count,shape.seed,bass);
  const pull=new Vector3(),p=new Vector3(),v=new Vector3(),center=new Vector3();
  const positions=points.map(p=>p.clone());
  function tick(guide){
    const outward=bassPush.step(1/120);
    for(let i=0;i<count;i++)positions[i].copy(bodies[i].getPosition());
    for(let i=0;i<count;i++){
      const b=bodies[i];p.copy(positions[i]);
      if(i>0||!open){
        pull.subVectors(positions[(i+count-1)%count],p).normalize().multiplyScalar(masses[i]*settings.followAcceleration);b.applyForceToCenter(pull,true);
      }
      if(guide && i>0){
        // Motor each link toward its station while the spherical joints carry the load.
        v.copy(b.getLinearVelocity());
        pull.subVectors(guide.points[i],p).multiplyScalar(100).addScaledVector(v,-14);
        pull.clampLength(0,180).multiplyScalar(masses[i]*guide.weight);
        b.applyForceToCenter(pull,true);
      }
      pull.subVectors(center,p).normalize().multiplyScalar(masses[i]*settings.centerAttraction);b.applyForceToCenter(pull,true);
      if(outward[i]>0){pull.subVectors(p,center).normalize().multiplyScalar(masses[i]*outward[i]);b.applyForceToCenter(pull,true);}
    }
    if(grab){const b=bodies[grab.index];p.copy(b.getPosition());v.copy(b.getLinearVelocity());pull.subVectors(grab.target,p).multiplyScalar(260*settings.dragStrength).addScaledVector(v,-18*Math.sqrt(settings.dragStrength));pull.clampLength(0,420*settings.dragStrength);b.applyForceToCenter(pull,true);}
    world.step(1/120,4);
  }
  function sync(){for(let i=0;i<count;i++){bones[i].position.copy(bodies[i].getPosition());bones[i].quaternion.copy(bodies[i].getRotation());bones[i].updateMatrixWorld(true);}skeleton.update();}
  sync();
  return {outer,core,bodies,bones,skeleton,world,
    configure(m,bassSettings){settings=m;if(bassSettings)bassPush.configure(bassSettings);world.setGravity({x:0,y:-m.gravity,z:0});for(let i=0;i<count;i++){bodies[i].setLinearDamping(m.damping);bodies[i].setAngularDamping(m.damping);shapes[i].setFriction(m.colliderFriction);}for(const j of joints){j.enableSpring(m.twistResistance>0);j.setSpringHertz(m.twistResistance*.25);}},
    configureJoints({jointStiffness,jointBendLimit,jointTwistMin,jointTwistMax}) {
      for (const joint of joints) {
        joint.enableSpring(jointStiffness>0);
        joint.setSpringHertz(jointStiffness);
        joint.setConeLimit(MathUtils.degToRad(jointBendLimit));
        joint.setTwistLimits(MathUtils.degToRad(jointTwistMin),MathUtils.degToRad(jointTwistMax));
      }
    },
    triggerBass(strength=1){bassPush.trigger(strength);},get bassState(){return bassPush.state;},
    update(dt,guide){accumulator+=Math.min(dt,.05);while(accumulator>=1/120){tick(guide);accumulator-=1/120;}sync();},
    drag(index,target){grab={index:Math.max(0,Math.min(count-1,index)),target:target.clone()};},move(target){grab?.target.copy(target);},release(){grab=null;},
    dispose(){world.destroy();joints.forEach(j=>j.delete());shapes.forEach(s=>s.delete());bodies.forEach(b=>b.delete());world.delete();outer.geometry.dispose();core.geometry.dispose();skeleton.dispose();}
  };
}
