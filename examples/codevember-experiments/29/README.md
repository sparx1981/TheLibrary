# Portal Pulse

An interactive Three.js experience for Codevember 2026, Day 29.

Serve this directory over HTTP and open the server root. The directory is self-contained and can also be copied directly into a static project such as the Codevember GitHub Pages repository. When serving the repository root, open `/29/` instead.

```sh
python3 -m http.server 8000
```

For a deployment build, run `node build.mjs`. The script copies the static site into `dist/`. All browser dependencies are included, so no installation or CDN access is necessary.

Drag to orbit. Tap the portal or select Send Orb to launch one orb. With the scene focused, use the arrows to look around, Enter to launch an orb, and Home to reset the view. Burst launches four orbs. Sound is muted on load. The portal follows the system's reduced-motion preference.

Three.js renders the stars, portal, particles, and camera in 3D. On devices without WebGL 2, a Canvas renderer projects the same 3D scene. Third-party notices are in `vendor/`.
