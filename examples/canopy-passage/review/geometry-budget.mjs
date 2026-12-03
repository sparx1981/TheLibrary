import * as T from 'three';
import {buildTrees} from '../src/world/trees.js';
import {buildCrowns} from '../src/world/crowns.js';
import {buildFloorDetail} from '../src/world/floor-detail.js';
import {buildUnderstory} from '../src/world/understory.js';
import {buildWaterfall} from '../src/world/waterfall.js';
import {buildReliefs} from '../src/world/reliefs.js';
import {buildRuins} from '../src/world/ruins.js';
import {buildRuinPlants} from '../src/world/ruin-plants.js';
import {buildPool} from '../src/world/pool.js';
import {prepareCanopyGaps} from '../src/atmosphere/gaps.js';
import {pathX,terrainY} from '../src/world/trail.js';
import {readFileSync} from 'node:fs';
async function variant(file,name,edits) {
 const url=new URL('../src/world/'+file,import.meta.url);
 let src=readFileSync(url,'utf8').replace(/from '([^']+)'/g,(all,p)=>"from '"+(p[0]==='.'?new URL(p,url).href:import.meta.resolve(p))+"'");
 for(const [a,b] of edits)src=src.replace(a,b);
 return (await import('data:text/javascript;base64,'+Buffer.from(src).toString('base64')))[name];
}
const ctx=(props)=>new Proxy(props,{get:(obj,k)=>k in obj?obj[k]:()=>{}});
const imageData=(w,h)=>({data:new Uint8ClampedArray(w*h*4)});
globalThis.document={createElement(){const canvas={width:1,height:1};const fake=ctx({canvas,createLinearGradient:()=>({addColorStop(){}}),createRadialGradient:()=>({addColorStop(){}}),getImageData:(x,y,w,h)=>imageData(w,h),createImageData:imageData});canvas.getContext=()=>fake;return canvas;}};
globalThis.Path2D=class{constructor(){return ctx({});}};
const scene=new T.Scene(), sun=new T.Vector3(-.47,.72,-.49).normalize();
const light=new T.DirectionalLight();light.castShadow=true;light.position.copy(sun).multiplyScalar(64);scene.add(light,light.target);
const floor=buildFloorDetail(scene);
floor.traverse(o=>{if(o.isMesh&&!o.material.transparent)o.castShadow=true;});
const treeW=Number(process.env.DETAIL_TREE_W),crownW=Number(process.env.DETAIL_CROWN_W);
const treeMaker=treeW?await variant('trees.js','buildTrees',[['Math.floor(x/18)','Math.floor((x+14)/'+treeW+')']]):buildTrees;
const crownMaker=crownW?await variant('crowns.js','buildCrowns',[['Math.floor((x+52)/17)','Math.floor((x+52)/'+crownW+')']]):buildCrowns;
const forest=treeMaker(scene);crownMaker(scene,forest);
const under=buildUnderstory(scene);
const extras=process.argv.includes('--extras');
if(extras){const terrain=new T.Group();terrain.material=new T.MeshStandardMaterial();terrain.name='Forest loam';scene.add(terrain);}
const ruins=buildRuins(scene);buildReliefs(scene,ruins.reliefSites,ruins.material);buildWaterfall(scene);
if(extras){buildRuinPlants(scene,ruins.plantSites);buildPool(scene,{},new T.PerspectiveCamera(61,16/9,.055,180),{sunDirection:sun,skyTexture:null});}
prepareCanopyGaps(scene,sun);
scene.updateMatrixWorld();
const detail=process.argv.includes('--new')?(await import('../src/world/scene-detail.js')).createSceneDetail(scene):null;
function tris(o) {
 const n=Math.min(o.geometry.drawRange.count,o.geometry.index?.count??o.geometry.attributes.position.count);
 const inst=o.isInstancedMesh?o.count:o.geometry.isInstancedBufferGeometry?o.geometry.instanceCount:1;
 return n/3*inst;
}
const totalByName={};
scene.traverse(o=>{if(o.isMesh){ const key=o.name.startsWith('Eroded ashlar')?'Eroded ashlar':o.name; const s=totalByName[key]??=[0,0];s[0]++;s[1]+=tris(o); }});
console.log('all counts',JSON.stringify(totalByName));
const camera=new T.PerspectiveCamera(61,16/9,.055,180),shadow=new T.OrthographicCamera(-29,29,29,-29,1,129),target=new T.Vector3();
if(extras){
 const show=new Set(['Ancient sandstone masonry','Sanctuary root and ledge vegetation','Raised aerated water and drifting foam beneath the falls','Water spilling over the escarpment']);
 const first=new T.Vector3(pathX(0),terrainY(pathX(0),0)+1.58,0),bounds=new T.Box3();
 scene.traverse(o=>{if(o.isMesh&&(show.has(o.parent.name)||o.name.includes('cobbles')||o.name.includes('wash')||o.name.includes('lotus'))){
  if(o.geometry.isInstancedBufferGeometry&&o.geometry.boundingSphere) o.geometry.boundingSphere.getBoundingBox(bounds).applyMatrix4(o.matrixWorld);else bounds.setFromObject(o);
  console.log('range',o.name,Math.round(bounds.distanceToPoint(first)),tris(o));
 }});
}
const category=o=>o.parent===floor?'floor':o.name==='Understory'?'under':/Broadleaf crown|Fine outer bough/.test(o.name)?'crowns':/bark|lianas/.test(o.name)?'trees':o.parent.name.includes('spilling')?'falls':'ruins';
function frustum(c){c.updateMatrixWorld();return new T.Frustum().setFromProjectionMatrix(new T.Matrix4().multiplyMatrices(c.projectionMatrix,c.matrixWorldInverse));}
const totals=[];
for(const s of [0,11,26,43,55,66,80,94])for(const yaw of [0,Math.PI,-Math.PI/2,Math.PI/2]) {
 const dir=-Math.atan2(pathX(s+4)-pathX(s-1),5)+yaw;
 camera.position.set(pathX(s),ruins.floorAt(pathX(s),-s)+1.58,-s);camera.rotation.set(-.065,dir,0,'YXZ');
 target.copy(camera.position).add(new T.Vector3(0,4.6,-8));shadow.position.copy(target).addScaledVector(sun,64);shadow.lookAt(target);
 const cf=frustum(camera),sf=frustum(shadow);
 under.update(0,camera);detail?.update(camera);
 const sample={s,yaw,view:{total:0,draw:0},shadow:{total:0,draw:0}};
 scene.traverseVisible(o=>{if(!o.isMesh)return;const key=category(o),n=tris(o);
 if(cf.intersectsObject(o)){sample.view[key]=(sample.view[key]??0)+n;sample.view.total+=n;sample.view.draw++;}
 if(o.castShadow&&sf.intersectsObject(o)){o.onBeforeShadow();const ns=tris(o);o.onAfterShadow();sample.shadow[key]=(sample.shadow[key]??0)+ns;sample.shadow.total+=ns;sample.shadow.draw++;}
 });
 totals.push(sample);
}
console.log('sample',JSON.stringify(totals.filter(row=>row.yaw===0)));
const categoryKeys=['floor','under','crowns','trees','ruins','falls','total','draw'];
for(const pass of ['view','shadow'])console.log('means',pass,categoryKeys.map(key=>key+' '+Math.round(totals.reduce((s,v)=>s+(v[pass][key]??0),0)/totals.length)).join(', '));
if(detail) {
 const full=new Map(),box=new T.Box3(),p=new T.Vector3(),a=new T.Vector3(),b=new T.Vector3(),c=new T.Vector3(),n=new T.Vector3();
 scene.traverse(o=>{if(o.isMesh){box.setFromObject(o);box.getCenter(p);camera.position.copy(p);detail.update(camera);full.set(o,o.geometry.index);}});
 camera.position.set(800,800,800);detail.update(camera);
 const brief={};let validated=0;
 for(const [o,near] of full) {
  const g=o.geometry,far=g.index;if(far===near||!near||!far)continue;
  const keep=new Uint8Array(g.attributes.position.count);
  for(const i of near.array)keep[i]=1;
  for(const i of far.array){if(!keep[i])throw Error('Invalid or restored pruned vertex in '+o.name);}
  if(far.count%3||far.count>near.count)throw Error('Invalid count in '+o.name);
  validated++;
  const key=category(o),d=brief[key]??=[0,0];d[0]+=near.count/3;d[1]+=far.count/3;
  if(o.userData.ruinMasonry){
    let inverted=0;
    for(let j=0;j<far.count;j+=3){
      const [ia,ib,ic]=far.array.subarray(j,j+3);a.fromBufferAttribute(g.attributes.position,ia);b.fromBufferAttribute(g.attributes.position,ib).sub(a);c.fromBufferAttribute(g.attributes.position,ic).sub(a);
      n.fromBufferAttribute(g.attributes.normal,ia);if(b.cross(c).dot(n)<-1e-8)inverted++;
    }
    if(inverted>far.count/3*.01)console.log('inverted masonry far',inverted,far.count/3);
  }
 }
 for(const [o,near] of full){
  box.setFromObject(o);box.getCenter(p);camera.position.copy(p);detail.update(camera);
  if(o.geometry.index!==near)throw Error('Close level not restored '+o.name);
 }
 console.log('validated',validated,'levels; close/far',JSON.stringify(brief));
}
