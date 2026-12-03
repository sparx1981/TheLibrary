# Working on Canopy Passage

Run commands from the repository root. Install the locked dependencies with `npm ci` (Node.js 22.12 or newer). Start the local Vite server with `npm run dev`.

## Where to edit

| Area | Start here |
| --- | --- |
| Page shell, canvas and accessibility text | `index.html` |
| Scene assembly, animation loop and day/night switching | `src/main.js` |
| Keyboard, mouse and touch navigation | `src/walk.js` |
| Terrain, plants, wildlife, ruins and water | `src/world/` (`trail.js` defines the route) |
| Seeded randomness and procedural textures | `src/procedural.js` |
| Lighting and rendering effects | `src/atmosphere/pipeline.js` |
| Stereo ambience, wildlife and footsteps | `src/sound/field.js` |
| Single-file packaging | `vite.config.js` |

## How to verify a change

- Run `npm run build` after editing game code. It embeds the game in `dist/index.html` and refreshes the distributable `Canopy Passage.html`. Make game edits in the source files.
- For geometry or detail-level changes, run `npm run check:geometry`. It samples views along the trail and checks that nearby geometry is restored after switching detail levels.
- For player-facing changes, open the portable HTML in a WebGL 2 browser. Walk, turn, press **N** to change the lighting, and listen after the first input. Load `#night` to check a moonlit start.
- For visual comparisons, start the dev server and run `node review/capture.cjs trail "s=4" 1280 720`. Set `REVIEW_CHROMIUM` to the full path of a Chromium executable and `REVIEW_BASE_URL` if Vite serves a port other than 5173. New captures go in `review/output/`. Historical frames and audio are in `review/reference/`.
