import { BufferGeometry, Float32BufferAttribute, Vector3 } from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';
import { buildLinework } from './bolt-ink.js';

const TAU = Math.PI * 2;
const SIDES = 24;
const HULL_SIDES = 10;

const profiles = [
  { id: 'hex', length: 2.30, radius: .21, pitch: .176, threaded: .68, head: 'hex', width: .40, height: .33 },
  { id: 'socket', length: 2.58, radius: .195, pitch: .158, threaded: .82, head: 'socket', width: .32, height: .44 },
  { id: 'carriage', length: 2.78, radius: .20, pitch: .183, threaded: .53, head: 'carriage', width: .43, height: .22 },
  { id: 'button', length: 1.91, radius: .19, pitch: .144, threaded: .87, head: 'button', width: .35, height: .25 },
  { id: 'flange', length: 1.99, radius: .235, pitch: .176, threaded: .86, head: 'flange', width: .50, height: .36 },
  { id: 'countersunk', length: 2.13, radius: .18, pitch: .145, threaded: .76, head: 'countersunk', width: .36, height: .30 },
  { id: 'square', length: 2.36, radius: .215, pitch: .201, threaded: .72, head: 'square', width: .39, height: .37 },
  { id: 'stud', length: 3.04, radius: .18, pitch: .151, threaded: .36 },
  { id: 'set-screw', length: 1.32, radius: .24, pitch: .19, threaded: 1, head: 'recess', width: .24, height: .02 },
  { id: 'shoulder', length: 2.66, radius: .24, pitch: .149, threaded: .38, head: 'socket', width: .36, height: .35, shoulder: true },
];

function polygonRadius(angle, sides) {
  if (!sides) return 1;
  const half = Math.PI / sides;
  const wrapped = angle - Math.round(angle / (2 * half)) * 2 * half;
  return Math.cos(half) / Math.cos(half - Math.abs(wrapped));
}

const ring = (y, radius, sides = 0) => ({ y, radius, sides });

function point(row, angle, offset = 0) {
  const radius = row.radius * polygonRadius(angle, row.sides) + (row.thread?.(angle) ?? 0) + offset;
  return { x: radius * Math.cos(angle), y: row.y, z: radius * Math.sin(angle) };
}

// Rings run from the underside to the top, then down the inside of any recess.
function surface(rows, faceted = false) {
  const vertices = [], indices = [];
  for (let j = 0; j < rows.length; j++) {
    const row = rows[j];
    for (let i = 0; i < SIDES; i++) {
      const { x, y, z } = point(row, i * TAU / SIDES);
      vertices.push(x, y, z);
      if (j === rows.length - 1) continue;
      const a = j * SIDES + i, b = j * SIDES + (i + 1) % SIDES;
      if (row.radius > 0) indices.push(a, b + SIDES, b);
      if (rows[j + 1].radius > 0) indices.push(a, a + SIDES, b + SIDES);
    }
  }
  let geometry = new BufferGeometry();
  geometry.setAttribute('position', new Float32BufferAttribute(vertices, 3));
  geometry.setIndex(indices);
  if (faceted) {
    const indexed = geometry;
    geometry = indexed.toNonIndexed();
    indexed.dispose();
  }
  geometry.computeVertexNormals();
  if (faceted) geometry.setIndex(Array.from({ length: geometry.attributes.position.count }, (_, i) => i));
  return geometry;
}

function lineBetween(vertices, a, b) {
  vertices.push(a.x, a.y, a.z, b.x, b.y, b.z);
}

function seam(vertices, row, offset = .003) {
  for (let i = 0; i < SIDES; i++) {
    lineBetween(vertices, point(row, i * TAU / SIDES, offset), point(row, (i + 1) * TAU / SIDES, offset));
  }
}

function corners(vertices, a, b, offset = .003) {
  for (let i = 0; i < a.sides; i++) {
    const angle = i * TAU / a.sides;
    const start = point(a, angle, offset), end = point(b, angle, offset);
    lineBetween(vertices, start, end);
  }
}

function hull(rows, sides) {
  return {
    type: 'hull',
    points: rows.flatMap(row => Array.from({ length: sides }, (_, i) => point(row, i * TAU / sides))),
    restitution: .12,
  };
}

const clamp01 = x => Math.max(0, Math.min(1, x));

function makeShaft(spec, ink) {
  const { id, length, radius, pitch, threaded, shoulder } = spec;
  const bottom = -length / 2, top = length / 2;
  const cut = radius * (shoulder ? .76 : spec.head === 'recess' ? .86 : .85);
  const threadRadius = shoulder ? radius * .83 : radius;
  const bevel = .064;
  const ranges = [[bottom + .015, bottom + length * threaded - .018]];
  if (id === 'stud') ranges.push([top - length * .31, top - .035]);
  const depth = (threadRadius - cut) * .90;

  function rootAt(y) {
    if (y < bottom + bevel) return cut * (.76 + .24 * clamp01((y - bottom) / bevel));
    if (shoulder) return cut + (radius - cut) * clamp01((y - ranges[0][1]) / .095);
    // Align the root with the unthreaded shank as a cut runs out.
    const edge = id === 'stud' && y >= 0 ? ranges[1][0] - y : y - ranges[0][1];
    const weight = clamp01(1 - edge / .11);
    const radiusAtY = radius - (radius - cut) * weight;
    const chamfer = id === 'stud' ? .024 * clamp01(1 - (top - y) / .052) : 0;
    return radiusAtY - chamfer;
  }

  function edgeFade(start, end, y) {
    return clamp01(Math.min((y - start) / (.77 * pitch), (end - y) / (.82 * pitch)));
  }

  const count = Math.ceil(length / (pitch / 6));
  const rows = [ring(bottom, 0)];
  for (let i = 0; i <= count; i++) {
    const y = bottom + length * i / count;
    const row = ring(y, rootAt(y));
    const range = ranges.find(([start, end]) => y >= start && y <= end);
    if (range) {
      const [start, end] = range;
      const amplitude = depth * edgeFade(start, end, y);
      row.thread = angle => {
        const phase = (y - start) / pitch - angle / TAU;
        const distance = Math.abs(phase - Math.round(phase));
        return amplitude * clamp01((.43 - distance) / .28);
      };
    }
    rows.push(row);
  }

  for (const [start, end] of ranges) {
    const first = start + .44 * pitch, last = end - .46 * pitch;
    const steps = Math.ceil((last - first) / pitch * SIDES);
    let previous;
    for (let i = 0; i <= steps; i++) {
      const y = first + (last - first) * i / steps;
      const angle = TAU * (y - start) / pitch;
      const crest = rootAt(y) + depth * edgeFade(start, end, y);
      const next = point(ring(y, crest), angle, .003);
      if (previous) lineBetween(ink, previous, next);
      previous = next;
    }
  }

  seam(ink, ring(bottom, rootAt(bottom)));
  if (shoulder) {
    const y = ranges[0][1] + .095;
    seam(ink, ring(y, rootAt(y)));
  }
  if (id === 'stud') seam(ink, ring(top, rootAt(top)));
  if (spec.head !== 'recess') rows.push(ring(top, 0));

  const collisionRadius = r => r / Math.cos(Math.PI / HULL_SIDES);
  const shaftHull = [
    ring(bottom, collisionRadius(rootAt(bottom))),
    ring(bottom + .105, collisionRadius(threadRadius)),
    ring(shoulder ? ranges[0][1] + .045 : top + (spec.head === 'recess' ? spec.height : 0),
      collisionRadius(shoulder ? threadRadius : radius)),
  ];
  const colliders = [hull(shaftHull, HULL_SIDES)];
  if (shoulder) colliders.push(hull([
    ring(ranges[0][1] + .032, collisionRadius(threadRadius)),
    ring(ranges[0][1] + .105, collisionRadius(radius)),
    ring(top, collisionRadius(radius)),
  ], HULL_SIDES));
  const envelope = [ring(bottom,0), ring(bottom,rootAt(bottom)), ring(bottom+bevel,threadRadius)];
  if (shoulder) envelope.push(ring(ranges[0][1],threadRadius),ring(ranges[0][1]+.095,radius));
  envelope.push(ring(top,radius),ring(top,0));
  return { geometry: surface(rows), envelope: surface(envelope), colliders, top };
}

function makeHead(spec, y, ink) {
  const { head, height: h, width: r, radius } = spec;
  const bottom = ring(y - .006, 0);
  const top = y + h;
  const profile = (t, scale, sides) => ring(y + h * t, r * scale, sides);
  let outer, cuts = [], flangeHead, solid, socket = 0, faceted = false;

  if (['hex', 'square', 'flange'].includes(head)) {
    const sides = head === 'square' ? 4 : 6;
    const a = profile(head === 'flange' ? .39 : .19, head === 'flange' ? .79 : 1, sides);
    const b = profile(.82, head === 'flange' ? .79 : 1, sides);
    const rim = profile(1, head === 'flange' ? .63 : sides === 4 ? .68 : .83);
    outer = [profile(0, .88), a, b, rim];
    solid = [outer[0], a, b, rim];
    if (head === 'flange') {
      const flange = [profile(0, .92), profile(.09, 1), profile(.25, 1), profile(.36, .70)];
      outer = [...flange, a, b, rim];
      solid = [flange[0], flange[1], flange[2], flange[3]];
      flangeHead = [profile(.30, .79, sides), b, rim];
      cuts.push(flange[1], flange[2], flange[3]);
    }
    corners(ink, a, b);
    cuts.push(a, b, rim);
    faceted = true;
  } else if (head === 'carriage' || head === 'button') {
    outer = [profile(0, .92), profile(.10, 1), profile(.31, .97), profile(.57, .85),
      profile(.82, .64), profile(1, .36)];
    cuts = [outer[1]];
    if (head === 'button') {
      outer[5] = profile(1, .46);
      socket = .39;
    }
    solid = [outer[0], outer[1], outer[3], outer[5]];
  } else if (head === 'countersunk') {
    outer = [ring(y, radius), profile(.84, 1), profile(1, .95)];
    solid = outer;
    cuts = outer.slice(1);
    socket = .47;
  } else if (head === 'socket') {
    outer = [profile(0, .86), profile(.10, 1), profile(.87, 1), profile(1, .89)];
    solid = outer;
    cuts = outer.slice(1);
    socket = .62;
  } else {
    outer = [ring(y, radius * .86), profile(1, .86)];
    socket = .67;
  }

  if (head !== 'recess') seam(ink, outer[0]);
  cuts.forEach(row => seam(ink, row));
  const rows = head === 'recess' ? [...outer] : [bottom, ...outer];
  if (socket) {
    const mouth = ring(top, r * socket, 6);
    const wall = ring(top - Math.min(r * .42, head === 'recess' ? .12 : h * .71), r * socket * .91, 6);
    rows.push(mouth, wall, ring(wall.y, 0));
    // Lift the inner strokes into the recess so the socket walls do not hide them.
    seam(ink, mouth, -.002);
    const floorEdge = { ...wall, y: wall.y + .002 };
    seam(ink, floorEdge, -.002);
    corners(ink, mouth, floorEdge, -.002);
  } else {
    rows.push(ring(top, 0));
  }

  const geometry = [surface(rows, faceted)];
  const colliders = solid ? [hull(solid, faceted ? 12 : HULL_SIDES)] : [];
  if (flangeHead) colliders.push(hull(flangeHead, 6));
  if (head === 'carriage') {
    const neckBottom = ring(y - .24, radius * 1.43, 4), neckTop = ring(y + .015, radius * 1.43, 4);
    geometry.push(surface([ring(neckBottom.y, 0), neckBottom, neckTop, ring(neckTop.y, 0)], true));
    colliders.push(hull([neckBottom, neckTop], 4));
    seam(ink, neckBottom);
    corners(ink, neckBottom, neckTop);
  }
  return { geometry, colliders };
}

// For uniform metal the centroid is the volume-weighted mean of the mesh's
// signed tetrahedra. The visible thread cuts and socket count toward balance.
function lightEndAttachment(geometry, low, high) {
  const positions = geometry.attributes.position, indices = geometry.index.array;
  const a = new Vector3(), b = new Vector3(), c = new Vector3(), cross = new Vector3();
  let volume = 0, moment = 0;
  for (let i = 0; i < indices.length; i += 3) {
    a.fromBufferAttribute(positions,indices[i]);
    b.fromBufferAttribute(positions,indices[i+1]);
    c.fromBufferAttribute(positions,indices[i+2]);
    const signedVolume = a.dot(cross.crossVectors(b,c))/6;
    volume += signedVolume;
    moment += signedVolume*(a.y+b.y+c.y)/4;
  }
  const bias = moment/volume - (low+high)/2;
  // Pick the same threaded end for balanced studs on every release.
  return new Vector3(0,bias >= -.005*(high-low) ? low : high,0);
}

export function createBoltModels() {
  const models = [];
  for (const spec of profiles) {
    const strokes = [];
    const shaft = makeShaft(spec, strokes);
    const head = spec.head && makeHead(spec, shaft.top, strokes);
    const parts = [shaft.geometry, ...(head?.geometry ?? [])];
    const geometry = mergeGeometries(parts);
    const linework = buildLinework(strokes,[shaft.envelope,...(head?.geometry ?? [])]);
    shaft.envelope.dispose();
    for (const part of parts) part.dispose();
    const low = -spec.length/2, high = spec.length/2 + (spec.height ?? 0);
    models.push({ id: spec.id, geometry, linework, low, high, radius: spec.width ?? spec.radius,
      localForcePoint: lightEndAttachment(geometry,low,high),
      colliders: [...shaft.colliders, ...(head?.colliders ?? [])] });
  }
  return models;
}
