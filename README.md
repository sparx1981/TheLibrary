# The Library

[Open the Codevember 2026 gallery](https://sparx1981.github.io/TheLibrary/). Every card includes an original preview image, a direct demo link, and a link to its code in this repository.

The source snapshots live under `examples/`. The collection includes five collections and eight standalone sketches. The original 2026 catalogue is also retained as source.

## Refreshed source snapshots

SnowWaterTerrain and papercraft are available under `examples/` as source archives.

| Snapshot | Upstream commit |
| --- | --- |
| [Akella---Codevember-2026](examples/Akella---Codevember-2026) | [`16f83bfd4dc0`](https://github.com/sparx1981/Akella---Codevember-2026/commit/16f83bfd4dc091b48f6b673a8023852d35d588f4) |
| [Ttillberg---Codevember-2026](examples/Ttillberg---Codevember-2026) | [`1e29bfd7a1cc`](https://github.com/sparx1981/Ttillberg---Codevember-2026/commit/1e29bfd7a1ccb8ffdf07a8833a0f8ee68512cbe6) |
| [SnowWaterTerrain](examples/SnowWaterTerrain) | [`119144724910`](https://github.com/sparx1981/SnowWaterTerrain/commit/119144724910b6c8f0f565609c05d7647d769a4a) |
| [papercraft](examples/papercraft) | [`30e9aaff8aa2`](https://github.com/sparx1981/papercraft/commit/30e9aaff8aa244e2237f3ea8921952dcd2e8cda8) |

## Build the demo gallery

Use Node.js 24 and pnpm 12.8.1. Run `node gallery/build.mjs` at the repository root and serve the resulting `dist/` directory over HTTP. Set `PAGES_BASE_PATH` to an empty string before building if your server serves the gallery at its root. GitHub Actions supplies the base path for GitHub Pages.

The static Vite sketches save settings in browser storage. Each project folder contains its usage instructions.
