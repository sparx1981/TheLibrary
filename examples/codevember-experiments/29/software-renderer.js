import { Matrix4, Vector3 } from './vendor/three.module.js';

const TAU = Math.PI * 2;
const ringPoint = new Vector3();
const center = new Vector3();
const axis = new Vector3();
const matrix = new Matrix4();

function ink(color, opacity = 1) {
  const style = color.getStyle();
  return style.replace('rgb(', 'rgba(').replace(')', `,${opacity})`);
}

// Project the same Three.js objects when a WebGL context isn't available.
export class SoftwareRenderer {
  constructor(canvas, mobile) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d', { alpha: false });
    if (!this.ctx) throw new Error('Canvas rendering is unavailable.');
    this.mobile = mobile;
    this.spriteCache = new Map();
  }

  setPixelRatio(ratio) { this.ratio = Math.min(ratio, this.mobile ? 1 : 1.3); }
  getPixelRatio() { return this.ratio; }

  setSize(width, height) {
    this.width = width;
    this.height = height;
    this.canvas.width = Math.round(width * this.ratio);
    this.canvas.height = Math.round(height * this.ratio);
    this.ctx.setTransform(this.ratio, 0, 0, this.ratio, 0, 0);
  }

  project(point, transform = this.projection) {
    const e = transform.elements;
    const { x, y, z } = point;
    const w = e[3] * x + e[7] * y + e[11] * z + e[15];
    return {
      x: (1 + (e[0] * x + e[4] * y + e[8] * z + e[12]) / w) * this.width / 2,
      y: (1 - (e[1] * x + e[5] * y + e[9] * z + e[13]) / w) * this.height / 2,
      depth: w,
    };
  }

  draw(owner) {
    const { camera, scene, palette } = owner;
    const ctx = this.ctx;
    scene.updateMatrixWorld();
    matrix.multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse);
    this.projection = matrix;
    this.focal = camera.projectionMatrix.elements[5] * this.height / 2;

    const projectedCenter = this.project(center.set(0, 0, 0));
    ctx.globalCompositeOperation = 'source-over';
    ctx.globalAlpha = 1;
    ctx.fillStyle = '#070713';
    ctx.fillRect(0, 0, this.width, this.height);
    this.cloud(palette.sky, projectedCenter.x - this.width * 0.23, projectedCenter.y + this.height * 0.14, this.width * 0.49, 0.46);
    this.cloud(0x181b4e, projectedCenter.x + this.width * 0.23, projectedCenter.y - this.height * 0.12, this.width * 0.54, 0.36);

    ctx.globalCompositeOperation = 'lighter';
    this.points(owner.stars, this.mobile ? 2 : 1);
    if (owner.shootingStar.head.visible) this.drawShootingStar(owner.shootingStar);
    for (const ring of owner.rings) {
      this.ring(ring.rim, ring.radius);
      this.points(ring.ringDust);
    }
    for (const { mesh } of owner.ripples) if (mesh.visible) this.ring(mesh, 1);
    this.volume(owner.volume);
    this.points(owner.sparks);
    for (const { orb } of owner.drifters) this.orb(orb);
    for (const { orb, trail } of owner.liveOrbs) {
      if (!orb.visible) continue;
      this.points(trail);
      this.orb(orb);
    }
    ctx.globalAlpha = 1;
  }

  drawShootingStar(star) {
    const from = this.project(star.tail);
    const to = this.project(star.head.position);
    if (Math.min(from.depth, to.depth) <= 0.1) return;

    const ctx = this.ctx;
    const tone = star.head.userData.light;
    const gradient = ctx.createLinearGradient(from.x, from.y, to.x, to.y);
    gradient.addColorStop(0, ink(tone, 0));
    gradient.addColorStop(0.65, ink(tone, 0.35));
    gradient.addColorStop(1, ink(tone));
    ctx.beginPath();
    ctx.moveTo(from.x, from.y);
    ctx.lineTo(to.x, to.y);
    ctx.strokeStyle = gradient;
    ctx.lineWidth = 3;
    ctx.globalAlpha = star.trail.material.opacity * 0.2;
    ctx.stroke();
    ctx.lineWidth = 1;
    ctx.globalAlpha = star.trail.material.opacity;
    ctx.stroke();
    this.orb(star.head);
  }

  cloud(color, x, y, radius, strength) {
    const ctx = this.ctx;
    const shade = `#${color.toString(16).padStart(6, '0')}`;
    const gradient = ctx.createRadialGradient(x, y, 0, x, y, radius);
    gradient.addColorStop(0, shade);
    gradient.addColorStop(0.5, shade + '48');
    gradient.addColorStop(1, shade + '00');
    ctx.globalAlpha = strength;
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, this.width, this.height);
    ctx.globalAlpha = 1;
  }

  sprite(color) {
    const key = color.getStyle();
    if (this.spriteCache.has(key)) return this.spriteCache.get(key);
    const surface = document.createElement('canvas');
    surface.width = surface.height = 40;
    const ctx = surface.getContext('2d');
    const glow = ctx.createRadialGradient(20, 20, 0, 20, 20, 20);
    glow.addColorStop(0, ink(color, 1));
    glow.addColorStop(0.24, ink(color, 0.74));
    glow.addColorStop(0.64, ink(color, 0.11));
    glow.addColorStop(1, ink(color, 0));
    ctx.fillStyle = glow;
    ctx.fillRect(0, 0, 40, 40);
    this.spriteCache.set(key, surface);
    if (this.spriteCache.size > 160) this.spriteCache.delete(this.spriteCache.keys().next().value);
    return surface;
  }

  points(points, skip = 1) {
    const attributes = points.geometry.attributes;
    const uniforms = points.material.uniforms;
    const transform = new Matrix4().multiplyMatrices(this.projection, points.matrixWorld);
    const time = uniforms.uTime.value;
    const nearShade = this.sprite(uniforms.uColorA.value);
    const farShade = this.sprite(uniforms.uColorB.value);
    const ctx = this.ctx;

    for (let i = 0; i < attributes.position.count; i += skip) {
      ringPoint.fromBufferAttribute(attributes.position, i);
      const projected = this.project(ringPoint, transform);
      const { x, y, depth } = projected;
      if (depth < 0.2 || x < -12 || y < -12 || x > this.width + 12 || y > this.height + 12) continue;
      const phase = attributes.phase.getX(i);
      const shade = attributes.shade.getX(i);
      const perspective = Math.min(1.7, Math.max(0.40, uniforms.uDepth.value / depth));
      const size = attributes.size.getX(i) * perspective;
      ctx.globalAlpha = (0.29 + phase * 0.65) * (0.77 + 0.23 * Math.sin(time * (1.1 + shade) + phase * 42));
      ctx.drawImage(shade > 0.47 ? farShade : nearShade, x - size / 2, y - size / 2, size, size);
      if (phase > 0.982 && size > 8) {
        ctx.fillStyle = '#d1d6ff';
        ctx.globalAlpha *= 0.29;
        ctx.fillRect(x - size * 0.48, y - 0.3, size * 0.96, 0.6);
        ctx.fillRect(x - 0.3, y - size * 0.48, 0.6, size * 0.96);
      }
    }
    ctx.globalAlpha = 1;
  }

  ring(mesh, radius) {
    const uniforms = mesh.material.uniforms;
    const opacity = uniforms.uOpacity.value;
    const pulse = uniforms.uPulse.value;
    const dashed = uniforms.uDashes.value;
    const transform = new Matrix4().multiplyMatrices(this.projection, mesh.matrixWorld);
    const ctx = this.ctx;
    const segments = dashed || 88;
    ctx.lineJoin = 'round';

    for (let i = 0; i < segments; i += dashed ? 1 : 8) {
      ctx.beginPath();
      const last = dashed ? i + 0.42 : Math.min(i + 8, segments);
      const steps = dashed ? 1 : last - i;
      for (let step = 0; step <= steps; step++) {
        const angle = (i + (last - i) * step / steps) / segments * TAU;
        ringPoint.set(radius * Math.cos(angle), radius * Math.sin(angle), 0);
        const { x, y } = this.project(ringPoint, transform);
        if (step === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      }
      const flow = i / segments * TAU - uniforms.uTime.value * 0.48 + uniforms.uOffset.value;
      const wave = 0.38 + 0.62 * (0.5 + 0.5 * Math.sin(flow * 2)) ** 2;
      const alpha = Math.min(0.95, opacity * (wave + pulse * 0.9) * 2.3);
      ctx.lineWidth = dashed ? 1.2 : 4.5;
      ctx.strokeStyle = ink(uniforms.uColor.value, alpha * 0.17);
      ctx.stroke();
      ctx.lineWidth = dashed ? 0.72 : 1.15 + pulse * 0.4;
      ctx.strokeStyle = ink(uniforms.uColor.value, alpha);
      ctx.stroke();
    }
  }

  volume(mesh) {
    const transform = new Matrix4().multiplyMatrices(this.projection, mesh.matrixWorld);
    const origin = this.project(center.set(0, 0, 0), transform);
    let xx = 0;
    let yy = 0;
    let xy = 0;
    for (let i = 0; i < 3; i++) {
      axis.set(0, 0, 0).setComponent(i, i === 2 ? 0.66 : 1);
      const plus = this.project(axis, transform);
      const minus = this.project(axis.negate(), transform);
      const x = (plus.x - minus.x) / 2;
      const y = (plus.y - minus.y) / 2;
      xx += x * x;
      yy += y * y;
      xy += x * y;
    }
    const spread = Math.hypot(xx - yy, 2 * xy);
    const r1 = Math.sqrt((xx + yy + spread) / 2);
    const r2 = Math.sqrt((xx + yy - spread) / 2);
    const angle = Math.atan2(2 * xy, xx - yy) / 2;
    const ctx = this.ctx;
    const u = mesh.material.uniforms;
    const intensity = u.uEnergy.value;

    ctx.save();
    ctx.translate(origin.x, origin.y);
    ctx.rotate(angle);
    ctx.scale(r1, r2);
    const violet = u.uHalo.value;
    const plasma = u.uPlasma.value;
    const filament = u.uFilament.value;
    const white = u.uWhite.value;
    const aura = ctx.createRadialGradient(0, 0, 0, 0, 0, 1.12);
    aura.addColorStop(0, ink(white, 0.96));
    aura.addColorStop(0.16, ink(white, 0.92));
    aura.addColorStop(0.29, ink(plasma, 0.75));
    aura.addColorStop(0.49, ink(filament, 0.39));
    aura.addColorStop(0.65, ink(violet, 0.21));
    aura.addColorStop(1, ink(violet, 0));
    ctx.fillStyle = aura;
    ctx.fillRect(-1.12, -1.12, 2.24, 2.24);

    const t = u.uTime.value * 0.32;
    // Fine wisps through the glowing opening.
    for (let i = 0; i < 15; i++) {
      const offset = i * 0.91;
      ctx.beginPath();
      for (let step = 0; step <= 27; step++) {
        const f = step / 27;
        const a = offset + f * (1.4 + i * 0.074) + t * (i % 3 === 1 ? 0.39 : 0.73);
        const r = (0.12 + f * (0.25 + i * 0.024)) * (1 + 0.075 * Math.sin(a * 5.4 + offset));
        const x = Math.cos(a) * r;
        const y = Math.sin(a) * r;
        if (step) ctx.lineTo(x, y);
        else ctx.moveTo(x, y);
      }
      ctx.lineWidth = (i % 5 === 0 ? 2.9 : 1.13) / r1;
      ctx.strokeStyle = ink(i % 3 === 0 ? white : filament, 0.055 + (i % 4) * 0.016);
      ctx.stroke();
    }

    const lumen = ctx.createRadialGradient(-0.024, -0.045, 0, 0, 0, 0.54 + intensity * 0.035);
    lumen.addColorStop(0, ink(white, 0.89));
    lumen.addColorStop(0.24, ink(white, 0.69));
    lumen.addColorStop(0.51, ink(white, 0.26 + intensity * 0.17));
    lumen.addColorStop(0.76, ink(plasma, 0.10 + intensity * 0.08));
    lumen.addColorStop(1, ink(plasma, 0));
    ctx.fillStyle = lumen;
    ctx.fillRect(-0.8, -0.8, 1.6, 1.6);
    ctx.restore();
  }

  orb(orb) {
    const [glow] = orb.children;
    const uniforms = glow.material.uniforms;
    const { x, y, depth } = this.project(center.setFromMatrixPosition(glow.matrixWorld));
    if (depth < 0.2) return;
    const r = glow.scale.x * this.focal / depth / 2;
    const ctx = this.ctx;
    const glowColor = uniforms.uColor.value;
    const light = ctx.createRadialGradient(x, y, 0, x, y, r);
    light.addColorStop(0, '#f1fbff');
    light.addColorStop(0.18, ink(glowColor, 0.90));
    light.addColorStop(0.46, ink(glowColor, 0.30));
    light.addColorStop(1, ink(glowColor, 0));
    ctx.globalAlpha = Math.min(1, uniforms.uStrength.value);
    ctx.fillStyle = light;
    ctx.fillRect(x - r, y - r, r * 2, r * 2);
    ctx.globalAlpha = 1;
  }
}
