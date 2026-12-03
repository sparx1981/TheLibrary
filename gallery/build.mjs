import { access, cp, mkdir, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { extname, join } from 'node:path';

const projects = JSON.parse(await readFile('gallery/projects.json', 'utf8'));
const collections = JSON.parse(await readFile('gallery/collections.json', 'utf8'));
const prompts = JSON.parse(await readFile('gallery/prompts.json', 'utf8'));
const site = 'dist';
const source = 'https://github.com/sparx1981/TheLibrary/tree/main/examples/';
const base = process.env.PAGES_BASE_PATH ?? '/TheLibrary';
const esc = value => String(value).replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
})[char]);
function page(title, content) {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${esc(title)}</title><meta name="theme-color" content="#0b0b0d"><link rel="stylesheet" href="gallery.css"></head><body>${content}</body></html>`;
}
function run(command, args, cwd) {
  const windows = process.platform === 'win32';
  execFileSync(windows ? 'cmd.exe' : command, windows ? ['/d', '/s', '/c', [command, ...args].join(' ')] : args, { cwd, stdio: 'inherit' });
}

async function addCard({ folder, day, title, series, description = '', href, sourcePath, previews }) {
  let image;
  for (const candidate of previews) {
    try { await access(candidate); } catch (error) {
      if (error.code !== 'ENOENT') throw error;
      continue;
    }
    const filename = href.slice('demos/'.length, -1).replaceAll('/', '-') + extname(candidate);
    image = 'previews/' + filename;
    await cp(candidate, join(site, image));
    break;
  }
  if (!image) throw new Error('Missing preview for ' + href);
  cards.push({ day, html: `<article><div class="preview-frame"><img class="preview" src="${image}" alt="" width="480" height="270" loading="lazy" decoding="async"></div><h2>${esc(title)}</h2><p class="context">${esc(series)}</p>${description ? `<p class="description">${esc(description)}</p>` : ''}<nav class="card-actions" aria-label="${esc(`${title}, ${series}`)}"><a class="button button-primary" href="${href}">Open demo</a><a class="button" href="${source}${folder}${sourcePath}">Source code</a></nav></article>` });
}
async function preserveNotices(from, to) {
  for (const file of await readdir(from, { withFileTypes: true })) {
    if (file.isFile() && /^(licen[cs]e|copying|notice|third_party_notices|credits?)(\.[^/]+)?$/i.test(file.name)) {
      await cp(join(from, file.name), join(to, file.name));
    }
  }
}
async function pageWithoutAuthorMetadata(file) {
  const html = await readFile(file, 'utf8');
  return html.replace(/<meta\b[^>]*\bname=["'](?:author|twitter:creator|twitter:site)["'][^>]*>\s*/gi, '');
}
async function buildCollection(from, to, folder, slug) {
  const tillberg = folder.startsWith('Ttillberg');
  const windows = process.platform === 'win32';
  const scriptPath = join(from, 'scripts', 'build.mjs');
  const script = await readFile(scriptPath, 'utf8');
  const readmePath = join(from, 'README.md');
  const readme = await readFile(readmePath);
  const libPath = join(from, 'scripts', 'lib.mjs');
  const windowsLib = tillberg && windows ? await readFile(libPath, 'utf8') : null;
  const adjusted = tillberg
    ? script.replace('const base = `/${REPO}/${d.dir}/`;', () => 'const base = `' + base + '/demos/' + slug + '/${d.dir}/`;')
    : (windows ? script.replace('cwd, stdio: "inherit"', 'cwd, stdio: "inherit", shell: true') : script)
      .replace(/\$\{footer\(day, folder\)\}/, '<footer id="codevember"><a href="../../../">The Library</a></footer>');
  try {
    if (tillberg) run('pnpm', ['install', '--frozen-lockfile'], from);
    if (windowsLib) {
      await writeFile(libPath, "import { fileURLToPath } from 'node:url';\n"
        + windowsLib.replace("new URL('..', import.meta.url).pathname", "fileURLToPath(new URL('..', import.meta.url))"));
    }
    await writeFile(scriptPath, adjusted);
    run(tillberg ? 'pnpm' : 'npm', ['run', 'build'], from);
    await cp(join(from, 'dist'), to, { recursive: true });
  } finally {
    await writeFile(scriptPath, script);
    if (windowsLib) await writeFile(libPath, windowsLib);
    await writeFile(readmePath, readme);
  }
}

await rm(site, { recursive: true, force: true });
await mkdir(join(site, 'previews'), { recursive: true });
await writeFile(join(site, '.nojekyll'), '');
await cp('gallery/gallery.css', join(site, 'gallery.css'));
await cp('gallery/fonts', join(site, 'fonts'), { recursive: true });
const cards = [];
for (const [folder, title, description, type, files] of projects) {
  const from = join('examples', folder);
  const to = join(site, 'demos', folder);
  await mkdir(to, { recursive: true });
  console.log(`Preparing ${folder}`);
  if (type === 'vite') {
    run('pnpm', ['install', '--frozen-lockfile'], from);
    run('pnpm', ['run', 'build'], from);
    await cp(join(from, 'dist'), to, { recursive: true });
  } else {
    for (const file of files) await cp(join(from, file), join(to, file), { recursive: true });
  }
  const entry = join(to, 'index.html');
  await writeFile(entry, await pageWithoutAuthorMetadata(entry));
  await preserveNotices(from, to);
  await addCard({ folder, day: Number(folder.split('-')[2]), title, series: 'Standalone sketches',
    description: description.replace(/^Day \d+ · /, '').replace('Interactive sketch.', ''),
    href: `demos/${folder}/`, sourcePath: '', previews: [join(to, 'thumbnail.jpg')] });
}

for (const [folder, slug, series, type] of collections) {
  const from = join('examples', folder);
  const to = join(site, 'demos', slug);
  await mkdir(to, { recursive: true });
  console.log(`Preparing ${slug}`);
  const dayFolders = (await readdir(from, { withFileTypes: true }))
    .filter(entry => entry.isDirectory() && /^\d{1,3}(?:-[\w-]+)?$/.test(entry.name))
    .map(entry => entry.name);
  if (type === 'collection') {
    await buildCollection(from, to, folder, slug);
  } else if (type === 'vite-collection') {
    run('npm', ['ci'], from);
    run('npm', ['run', 'build'], from);
    await cp(join(from, 'dist'), to, { recursive: true });
  } else if (type === 'mixed-collection') {
    await cp(join(from, 'favicon.svg'), join(to, 'favicon.svg'));
    for (const day of dayFolders) {
      const sketch = join(from, day);
      const target = join(to, day);
      if (day === '22') {
        run('npm', ['ci'], sketch);
        run('npm', ['run', 'build'], sketch);
        await cp(join(sketch, 'dist'), target, { recursive: true });
      } else {
        await cp(sketch, target, { recursive: true });
      }
    }
  } else {
    for (const dir of [...dayFolders, 'assets', 'css', 'default', 'modules', 'shaders', 'third_party']) {
      await cp(join(from, dir), join(to, dir), { recursive: true });
    }
  }
  const descriptions = new Map();
  const titles = new Map();
  if (type === 'static-collection') {
    const readme = await readFile(join(from, 'README.md'), 'utf8');
    for (const match of readme.matchAll(/^\| \[(\d+)\]\([^)]+\) \| [^|]+ \| ([^|]+) \|/gm)) {
      descriptions.set(Number(match[1]), match[2].trim());
    }
  }
  if (type === 'mixed-collection') {
    const readme = await readFile(join(from, 'README.md'), 'utf8');
    for (const match of readme.matchAll(/^- Day (\d+): \[([^\]]+)\]/gm)) {
      titles.set(Number(match[1]), match[2]);
    }
  }
  await preserveNotices(from, to);
  await writeFile(join(to, 'index.html'), '<!doctype html><html lang="en"><meta charset="utf-8"><title>The Library</title><meta http-equiv="refresh" content="0; url=../../"><a href="../../">The Library</a></html>');
  for (const folderDay of dayFolders) {
    const day = Number(folderDay.split('-')[0]);
    const urlDay = folder.startsWith('Akella') ? String(day) : folderDay;
    const entry = join(to, urlDay, 'index.html');
    const html = await pageWithoutAuthorMetadata(entry);
    await writeFile(entry, html);
    const title = titles.get(day) ?? prompts[day - 1];
    const description = descriptions.get(day) ?? '';
    const previewPaths = {
      'codevember-studio': [join(to, urlDay, 'cover.jpg')],
      'codevember-playground': [join(to, urlDay, 'screengrab.png'), join(from, folderDay, 'about', 'before-after.jpg')],
      'codevember-realtime': [join(from, 'screenshots', urlDay + '.jpg')],
      'codevember-interactive': [join(to, 'thumbs', folderDay + '.jpg')],
      'codevember-experiments': [join(to, urlDay, 'social-preview.png'), join(to, urlDay, 'social-preview.jpg')],
    };
    await addCard({ folder, day, title, series, description, href: `demos/${slug}/${urlDay}/`, sourcePath: `/${folderDay}`, previews: previewPaths[slug] });
  }
}
cards.sort((a, b) => a.day - b.day);


await writeFile(join(site, 'index.html'), page('The Library', `
<header class="site-header"><div class="header-inner"><a class="brand" href="https://www.reposhelf.co.uk/" aria-label="RepoShelf"><span class="brand-mark" aria-hidden="true">r.</span></a><a class="current-section" href="./" aria-current="page">The Library</a><a class="button repository-link" href="https://github.com/sparx1981/TheLibrary">GitHub repository</a></div></header>
<main><div class="intro"><h1>The Library</h1><p>Browse ${cards.length} Codevember 2026 demos. Some interactive sketches require WebGL 2 or WebGPU.</p></div>
<div class="search-field"><label for="search">Find a demo</label><input type="search" id="search" placeholder="Search by title or series"></div>
<p id="empty" role="status" hidden>No matching demos.</p><div class="grid">${cards.map(card => card.html).join('')}</div></main>
<script>
const search = document.querySelector('#search');
const cards = [...document.querySelectorAll('article')];
search.addEventListener('input', () => {
  const query = search.value.trim().toLowerCase();
  for (const card of cards) card.hidden = !card.textContent.toLowerCase().includes(query);
  document.querySelector('#empty').hidden = cards.some(card => !card.hidden);
});
</script>`));

