# The Library

[Open the Codevember 2026 gallery](https://sparx1981.github.io/TheLibrary/). Every card includes an original preview image, a direct demo link, and a link to its code in this repository.

The source snapshots live under `examples/`. The collection includes five collections and eight standalone sketches. The original 2026 catalogue is also retained as source.

## Build the demo gallery

Use Node.js 24 and pnpm 12.8.1. Run `node gallery/build.mjs` at the repository root and serve the resulting `dist/` directory over HTTP. Set `PAGES_BASE_PATH` to an empty string before building if your server serves the gallery at its root. GitHub Actions supplies the base path for GitHub Pages.

The static Vite sketches save settings in browser storage. Each project folder contains its usage instructions.
