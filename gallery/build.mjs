import { cp, mkdir, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { join, relative } from 'node:path';

const projects = JSON.parse(await readFile('gallery/projects.json', 'utf8'));
const site = 'dist';
const source = 'https://github.com/sparx1981/TheLibrary/tree/main/examples/';
const base = process.env.PAGES_BASE_PATH ?? '/TheLibrary';
const esc = value => String(value).replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'
})[char]);
const pathUrl = path => path.split('/').map(encodeURIComponent).join('/');
const style = `
:root { color-scheme: dark; font: 100%/1.55 system-ui, sans-serif; background: #111519; color: #e9f0ed; }
body { margin: 0 auto; max-width: 72rem; padding: clamp(1rem, 4vw, 3rem); }
header { border-bottom: 1px solid #334340; padding: 1rem 0 1.75rem; margin-bottom: 2rem; }
h1 { font-size: clamp(2.8rem, 8vw, 5rem); line-height: 1; letter-spacing: -.065em; margin: .35em 0 .18em; }
h2 { font-size: 1.3rem; line-height: 1.2; margin: .1rem 0; }
p { color: #b5c4bf; margin: .4em 0 1em; }
a { color: #a9efca; text-underline-offset: .18em; }
a:focus-visible, input:focus-visible { outline: 3px solid #a9efca; outline-offset: 3px; }
input { box-sizing: border-box; display: block; background: #192126; border: 1px solid #627a72; color: inherit; font: inherit; border-radius: .4rem; width: min(100%, 30rem); padding: .6rem .75rem; margin: .3rem 0 1.5rem; }
.grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 16rem), 1fr)); gap: 1rem; }
article { display: flex; flex-direction: column; border: 1px solid #334340; border-radius: .75rem; padding: 1.2rem; background: #192126; }
article[hidden] { display: none; }
nav { display: flex; gap: 1rem; flex-wrap: wrap; margin-top: auto; }
img { display: block; width: 100%; height: auto; border-radius: .4rem; }
figure { margin: 0; }
figcaption { padding: .5rem 0 1rem; }
`;
function page(title, content) {
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${esc(title)}</title><style>${style}</style></head><body>${content}</body></html>`;
}
function run(command, args, cwd) {
  const windows = process.platform === 'win32';
  execFileSync(windows ? 'cmd.exe' : command, windows ? ['/d', '/s', '/c', [command, ...args].join(' ')] : args, { cwd, stdio: 'inherit' });
}

await rm(site, { recursive: true, force: true });
await mkdir(site, { recursive: true });
await writeFile(join(site, '.nojekyll'), '');
const cards = [];
for (const [name, title, description, type, data] of projects) {
  const from = join('examples', name);
  const to = join(site, 'demos', name);
  await mkdir(to, { recursive: true });
  console.log(`Preparing ${name}`);
  if (type === 'vite') {
    run('pnpm', ['install', '--frozen-lockfile'], from);
    run('pnpm', ['run', 'build'], from);
    await cp(join(from, 'dist'), to, { recursive: true });
  } else if (type === 'built') {
    const tillberg = name.startsWith('Ttillberg');
    const buildScript = join(from, 'scripts', 'build.mjs');
    const original = await readFile(buildScript, 'utf8');
    const adjusted = tillberg
      ? original.replace('const base = `/${REPO}/${d.dir}/`;', `const base = \`${base}/demos/${name}/\${d.dir}/\`;`)
      : process.platform === 'win32'
        ? original.replace('cwd, stdio: "inherit"', 'cwd, stdio: "inherit", shell: true')
        : original;
    const libPath = join(from, 'scripts', 'lib.mjs');
    const windowsLib = tillberg && process.platform === 'win32'
      ? await readFile(libPath, 'utf8')
      : null;
    const readmePath = join(from, 'README.md');
    const readme = await readFile(readmePath);
    try {
      if (tillberg) run('pnpm', ['install', '--frozen-lockfile'], from);
      if (windowsLib) {
        const portableLib = "import { fileURLToPath } from 'node:url';\n"
          + windowsLib.replace("new URL('..', import.meta.url).pathname", "fileURLToPath(new URL('..', import.meta.url))");
        await writeFile(libPath, portableLib);
      }
      await writeFile(buildScript, adjusted);
      run(tillberg ? 'pnpm' : 'npm', ['run', 'build'], from);
      await cp(join(from, 'dist'), to, { recursive: true });
    } finally {
      await writeFile(buildScript, original);
      if (windowsLib) await writeFile(libPath, windowsLib);
      await writeFile(readmePath, readme);
    }
  } else if (type === 'static') {
    for (const item of data) await cp(join(from, item), join(to, item), { recursive: true });
    if (name === 'codevember') {
      const indexPath = join(to, 'index.html');
      const index = await readFile(indexPath, 'utf8');
      const localProjects = new Set(projects.map(([folder]) => folder));
      const localIndex = index.replace(/href="https:\/\/larsberg\.github\.io\/(2026-codevember-[\w-]+)\/"/g,
        (link, folder) => localProjects.has(folder) ? `href="../${folder}/"` : link);
      await writeFile(indexPath, localIndex);
    }
    if (name === 'mattdesl-codevember') {
      const gridPath = join(to, 'static', 'grid.js');
      const grid = await readFile(gridPath, 'utf8');
      const localGrid = grid.replace(/https?:\/\/mattdesl\.github\.io\/codevember\/(\d+\.html)/g,
        (url, sketch) => data.includes(sketch) ? `./${sketch}` : url);
      await writeFile(gridPath, localGrid);
    }
  } else if (type === 'portable') {
    await cp(join(from, data), join(to, 'index.html'));
  } else {
    let content;
    if (type === 'sketches') {
      const days = (await readdir(from)).filter(day => /^Day \d+ - /.test(day))
        .sort((a, b) => parseInt(a.slice(4)) - parseInt(b.slice(4)));
      for (const day of days) await cp(join(from, day), join(to, day), { recursive: true });
      content = `<ol>${days.map(day => `<li><a href="${pathUrl(day)}/">${esc(day)}</a></li>`).join('')}</ol>`;
    } else if (type === 'images') {
      const images = (await readdir(join(from, data), { recursive: true, withFileTypes: true }))
        .filter(file => file.isFile() && /\.(jpg|png|webp)$/i.test(file.name))
        .map(file => relative(join(from, data), join(file.parentPath, file.name)).replaceAll('\\', '/')).sort();
      await cp(join(from, data), join(to, 'media'), { recursive: true });
      content = `<div class="grid">${images.map(image => {
        const label = image.split('/').at(-1).replace(/\.\w+$/, '').replaceAll(/[_-]/g, ' ');
        return `<figure><a href="media/${pathUrl(image)}"><img src="media/${pathUrl(image)}" alt="${esc(label)}" loading="lazy"></a><figcaption>${esc(label)}</figcaption></figure>`;
      }).join('')}</div>`;
    } else {
      await cp(join(from, data), join(to, 'case-studies.gif'));
      content = '<p><a href="case-studies.gif">Open the animated case studies</a></p>';
    }
    await writeFile(join(to, 'index.html'), page(title, `<header><a href="../../">The Library</a><h1>${esc(title)}</h1><p>${esc(description)}</p></header>${content}`));
  }
  for (const file of await readdir(from, { withFileTypes: true })) {
    if (file.isFile() && /^(licen[cs]e|copying|notice|third_party_notices|credits?)(\.[^/]+)?$/i.test(file.name)) {
      await cp(join(from, file.name), join(to, file.name));
    }
  }
  await readFile(join(to, 'index.html'));
  const label = ['media', 'images'].includes(type) ? 'View previews' : 'Open demo';
  cards.push(`<article><h2>${esc(title)}</h2><p>${esc(description)}</p><nav aria-label="${esc(title)} links"><a href="demos/${name}/">${label}</a><a href="${source}${name}">Source code</a></nav></article>`);
}

await writeFile(join(site, 'index.html'), page('The Library', `
<header><a href="https://github.com/sparx1981/TheLibrary">GitHub repository</a><h1>The Library</h1>
<p>Creative coding experiments, tools, and 3D studies. Some interactive sketches require WebGL 2 or WebGPU.</p></header>
<main><label for="search">Find a project</label><input type="search" id="search" placeholder="Search the collection">
<p id="empty" role="status" hidden>No matching projects.</p><div class="grid">${cards.join('')}</div></main>
<script>
const search = document.querySelector('#search');
const cards = [...document.querySelectorAll('article')];
search.addEventListener('input', () => {
  const query = search.value.trim().toLowerCase();
  for (const card of cards) card.hidden = !card.textContent.toLowerCase().includes(query);
  document.querySelector('#empty').hidden = cards.some(card => !card.hidden);
});
</script>`));

