import { BufferGeometry, DoubleSide, Float32BufferAttribute, MeshStandardMaterial, Plane, ShaderMaterial, Vector2, Vector3 } from 'three';
import { FLOOR, SCENE_SCALE } from './bolt-choreography.js';
import { applyMaterialSettings } from './material-settings.js';

// Store one reusable ribbon for each drafted edge. A contour carries the two
// adjacent face normals, so the GPU can select the silhouette for any orbit.
export function buildLinework(strokes, shells) {
  const positions = [], ends = [], normalA = [], normalB = [], sides = [], indices = [];
  const a = new Vector3(), b = new Vector3(), c = new Vector3(), zero = new Vector3();
  function edge(start,end,n1,n2) {
    const index = sides.length/2;
    for (const n of [0,1,2,3]) {
      const back = n >= 2;
      positions.push(...(back ? end : start));
      ends.push(...(back ? start : end));
      normalA.push(...n1); normalB.push(...n2);
    }
    sides.push(-1,-1, 1,1, 1,-1, -1,1);
    indices.push(index,index+1,index+2,index+2,index+1,index+3);
  }
  for (let i=0; i<strokes.length; i+=6) edge(a.fromArray(strokes,i),b.fromArray(strokes,i+3),zero,zero);
  for (const shell of shells) {
    const attr = shell.attributes.position, lookup = new Map(), vertices = [], ids = [];
    for (let i=0; i<attr.count; i++) {
      a.fromBufferAttribute(attr,i);
      const key = [a.x,a.y,a.z].map(x=>Math.round(x*1e5)).join(',');
      if (!lookup.has(key)) { lookup.set(key,vertices.length); vertices.push(a.clone()); }
      ids.push(lookup.get(key));
    }
    const edges = new Map(), order = shell.index.array;
    for (let i=0; i<order.length; i+=3) {
      const face = [ids[order[i]],ids[order[i+1]],ids[order[i+2]]];
      const [p,q,r] = face.map(id=>vertices[id]);
      const normal = c.crossVectors(a.subVectors(q,p),b.subVectors(r,p)).normalize();
      if (!normal.lengthSq()) continue;
      for (let j=0; j<3; j++) {
        const u = face[j], v = face[(j+1)%3], key = Math.min(u,v)*vertices.length+Math.max(u,v);
        const first = edges.get(key);
        if (first) {
          if (first.dot(normal) < .9998) edge(vertices[u],vertices[v],first,normal);
          edges.delete(key);
        } else edges.set(key,normal.clone());
      }
    }
  }
  const g = new BufferGeometry();
  for (const [name,array,size] of [['position',positions,3],['otherEnd',ends,3],['faceA',normalA,3],['faceB',normalB,3],['sideSign',sides,2]])
    g.setAttribute(name,new Float32BufferAttribute(array,size));
  g.setIndex(indices);
  return g;
}

export function createBoltInk() {
  // The collision solver permits slight contact overlap. Hide just the portion
  // of a face or ink stroke on the underside of the floor.
  const clippingPlanes = [new Plane(new Vector3(0,1,0),-FLOOR*SCENE_SCALE)];
  const surface = new MeshStandardMaterial({ toneMapped:false, clippingPlanes, clipShadows:true });
  surface.onBeforeCompile = shader => {
    shader.fragmentShader = shader.fragmentShader.replace('#include <opaque_fragment>', `
      float relief = mix(.985, 1., clamp(luminance(outgoingLight), 0., 1.));
      outgoingLight = diffuseColor.rgb * relief + totalEmissiveRadiance;
      #include <opaque_fragment>`);
  };
  surface.customProgramCacheKey = () => 'bolt-paper';
  const strokes = new ShaderMaterial({
    transparent: true, depthWrite: false, side: DoubleSide, clipping:true, clippingPlanes,
    uniforms: { viewport: { value: new Vector2(1,1) }, alpha: { value: 1 } },
    vertexShader: `
      #include <clipping_planes_pars_vertex>
      attribute vec3 otherEnd, faceA, faceB;
      attribute vec2 sideSign;
      uniform vec2 viewport;
      uniform float alpha;
      varying float coverage, offset;
      void main() {
        mat4 mv = modelViewMatrix * instanceMatrix;
        vec4 p = mv * vec4(position,1.), q = mv * vec4(otherEnd,1.);
        vec4 mvPosition = p;
        #include <clipping_planes_vertex>
        vec4 clip = projectionMatrix * p, end = projectionMatrix * q;
        bool outline = dot(faceA,faceA) > .1;
        if (outline) {
          vec3 eye = -(p.xyz + q.xyz);
          if (alpha < 1. || dot(mat3(mv)*faceA,eye)*dot(mat3(mv)*faceB,eye) > 0.) {
            gl_Position = vec4(2.,2.,2.,1.); return;
          }
        }
        vec2 dir = (end.xy/end.w - clip.xy/clip.w)*viewport;
        vec2 perpendicular = vec2(-dir.y,dir.x)/max(length(dir),.00001);
        float width = outline ? 1.12 : .68;
        float feather = .65;
        clip.xy += perpendicular * sideSign.x * (width + feather) / viewport * clip.w;
        clip.z -= .000045 * clip.w;
        offset = sideSign.y * (width + feather);
        coverage = width;
        gl_Position = clip;
      }`,
    fragmentShader: `
      #include <clipping_planes_pars_fragment>
      uniform float alpha;
      varying float coverage, offset;
      void main() {
        #include <clipping_planes_fragment>
        float ink = 1.-smoothstep(coverage-.50,coverage+.50,abs(offset));
        gl_FragColor = vec4(0.,0.,0.,alpha*ink);
        #include <colorspace_fragment>
      }`,
  });
  // The ribbons are double sided but need a single transparent pass.
  strokes.forceSinglePass = true;
  return {
    surface, strokes,
    configure(settings) {
      applyMaterialSettings(surface,settings.materials.body);
      strokes.uniforms.alpha.value = settings.materials.body.opacity;
    },
    resize(w,h) { strokes.uniforms.viewport.value.set(Math.max(1,w),Math.max(1,h)); },
    dispose() { surface.dispose(); strokes.dispose(); },
  };
}
