# AGENTS.md — Repository Guide for AI Agents

This repository (`glsl-studies`) contains **454+ standalone and modular procedural graphics studies** in **GLSL ES 3.00 / WebGL2**, each paired with a rendered preview image and documented attributions. Follow these rules whenever authoring, optimizing, auditing, or documenting shaders in this repo.

---

## 1. Repository Layout

- **Standalone shader collections**: `<collection>/lib/NN_descriptive_name.glsl`
  - Matching 4:3 hero preview JPGs live at `previews/<collection>/NN_descriptive_name.jpg` with the **exact same filename stem**.
  - Includes `mechanical`, `construction`, `textiles`, `wear`, `liquids`, `ice`, `plants`, `animal`, `minerals`, `print`, `optics`, `deformation`, `skin`, `ceramics`, `food`, `granular`, `thermal`, `metals`, `foams`, `electronics`, `fungi_marine`, `urban`, `vfx_palette`, `vfx_stylized`, `vfx_realistic`, and `vfx_animated` (plus `fur`, `fibres`, `leaves`, `terrain`).
- **Function-module collections**: `sculpt/`, `materials/`, `volumes/`, `interfaces/`
  - Composed from `00_common.glsl` (and `00_fibre.glsl` where applicable) plus numbered modules. **Never break** public `*Spec` structs, default constructors, or function signatures in these collections.
- **Documentation & Governance**:
  - `README.md` — Master collection table, total study count, usage instructions, and 3-column preview galleries.
  - `credit.md` — Per-shader provenance, physical/mathematical methods, look references, local helpers, and first-commit links.
  - `THIRD_PARTY_NOTICES.md` — Upstream license notices for adapted snippets (Hoskins hash, Narkowicz/Hill ACES, Quilez SDF/smin/Voronoi/normals, Appleby MurmurHash3, Jimenez IGN) and non-bundled visual reference disclosures.
  - `prompt.md` — Measured GPU optimization patterns and GLSL ES 3.00 / WebGL2 / SwiftShader pitfalls. **Read `prompt.md` before writing or optimizing any shader.**

---

## 2. Standalone Shader Contract

Every new standalone fragment shader MUST adhere to:

1. **Header & Precision**:
   - `#version 300 es`
   - `precision highp float;` and `precision highp int;`
   - 100% standalone procedural GLSL — **zero external textures, meshes, cubemaps, or binary assets**.
2. **Standard Uniforms**:
   ```glsl
   uniform vec2 uResolution;
   uniform float uTime;      // elapsed seconds (hero render sampled at t = 1.2)
   uniform float uOpen;      // 0.0 / 1.0 alternate state or cutaway where applicable
   uniform int uLightMode;   // 0 = Hero, 1 = Neutral Grayscale, 2 = Grazing, 3 = Backlit
   uniform int uCamMode;     // 0 = Hero framing, 1 = ~2.5x Macro close-up
   ```
   - Shaders must render a complete, balanced frame even when only `uResolution` is set (defaulting uniforms to `0`).
   - **`uLightMode == 1` (Neutral Grayscale)**: Must output strictly neutral grayscale (`R == G == B`) with emissive fire/plasma/glow muted so underlying SDF geometry, volumetric self-shadowing, and silhouette read clearly.
   - **`uCamMode == 1` (Macro Close-Up)**: Must frame the richest micro-detail cleanly from outside dense additive volumes (never inside whiteout fog).
3. **Visual & Physical Quality Bar**:
   - Follow all safety and performance rules in `prompt.md` (especially: never call `pow(negative, 2.0)`, use unit-sign tetrahedral SDF normals, keep `minStep < 0.5 * hitThreshold`, clamp volumetric `tFar` to solid hits, terminate transmittance `< 0.02`, avoid `ph` soft-shadow zebra banding, prevent grid-cell particle clipping).
   - **Exposure & Contrast**: Keep dark stages atmospheric with subtle floor/ambient bounce (`lumMin >= 4`, `%black < 2%`, `%clip < 1%`) using ACES filmic tonemapping.
   - **VFX Discipline**: Pure VFX and stage architecture only — **no human/character silhouettes**. Avoid stiff geometric tubes, flat wire rings, blurry unmodulated fog blobs, or clipart accents; use multi-octave curled/domain-warped turbulence, Beer–Lambert self-shadowing, and seamless 3.0-second loops (`phase = fract(uTime / 3.0)` with integer harmonics of `TAU * phase`).

---

## 3. Mandatory Validation & QA Workflow

Never consider a shader finished until it passes all three gates:

1. **Static Compilation**:
   - `glslangValidator -S frag <path/to/shader.glsl>` must exit `0` with zero errors.
2. **Multi-Mode WebGL2 Rendering & Numeric Checks**:
   - Render in headless WebGL2 across all 6 modes (`Hero t=1.2`, `Macro C=1`, `Grazing L=2`, `Backlit L=3`, `Grayscale L=1`, `Anim t=2.2`) and verify:
     - Zero runtime/link errors and zero `NaN` pixels.
     - `%black < 2%`, `%clip < 1%`, healthy luminance range.
     - Strict `R == G == B` in `uLightMode == 1`.
     - For animated/VFX studies, export and verify a 12-frame 3.0s looping animation with visible motion.
3. **Visual Inspection**:
   - Visually inspect rendered hero JPGs and 6-panel QA sheets (and contact sheets for full collections) before committing. Reject and revise any study with banding, stipple dithering, clipped framing, washed-out macros, or flat plastic shading.

---

## 4. Checklist for Adding Studies or Collections

1. **Keep existing IDs stable**: Never renumber or rename existing shaders or previews.
2. **Stage only clean repo artifacts**:
   - Commit `<collection>/lib/NN_name.glsl` and `previews/<collection>/NN_name.jpg` (`1200×900`).
   - **Never commit** scratch QA scripts, 6-panel contact sheets, temporary GIFs, or external look-development moodboard images (e.g., Seedream reference PNGs) into the repository.
3. **Update `README.md`**:
   - Increment the total study count on line 3.
   - Add the collection row to the top summary table and add its folder name to the standalone collections list under `## Running a study`.
   - Add a 3-column preview gallery section matching the existing link format.
4. **Update `credit.md` and `THIRD_PARTY_NOTICES.md`**:
   - Audit every new shader's source code for adapted snippets (Hoskins hash, Narkowicz/Hill ACES, Quilez SDF primitives / `smin` / Voronoi / `normalsSDF`, Jimenez IGN, Appleby MurmurHash3) and list them accurately per file in `credit.md`.
   - Disclose any non-bundled external look-development tools or references in both `credit.md` and `THIRD_PARTY_NOTICES.md`.
5. **Git hygiene**:
   - Always run `git pull --rebase origin main` before pushing to `origin/main`.
   - Wait for explicit user visual approval before pushing new shader collections.
