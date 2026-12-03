import { cp, mkdir, rm } from 'node:fs/promises';

const dist = new URL('./dist/', import.meta.url);
await rm(dist, { recursive: true, force: true });
await mkdir(dist);
for (const name of ['index.html', 'portal.js', 'portal.svg', 'scene.js', 'software-renderer.js', 'styles.css', 'social-preview.png', 'vendor']) {
  await cp(new URL(`./${name}`, import.meta.url), new URL(`./${name}`, dist), { recursive: true });
}
