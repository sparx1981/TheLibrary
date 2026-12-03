# GLSL Procedural Shader Optimization Prompt & Learnings

Use this guide when writing or optimizing procedural GLSL ES 3.00 / WebGL2 raymarched SDF and fibre shaders in this repository. Every rule below comes from measured A/B benchmarks and visual/diagnostic QA across all 39 active studies on Apple M4 (ANGLE Metal).

---

## 1. Non-Negotiable Constraints

1. **Preserve interfaces & defaults**: Never change public struct layouts (`*Spec`, result structs), default constructors (`*Spec()`), function signatures, supported parameter ranges, sampling budgets, shadows, or fibre passes.
2. **Preserve raymarch stability**: Candidate shaders must match baseline raymarch diagnostics (`nonFiniteDist`, `exhaustedNear`, `exhaustedHole`, `overshoot`, `nonFiniteShade`) across hero, grazing, close-up, zero/off, and high-stress views.
3. **Keep only measured wins**: Every modified file must demonstrate a repeatable, uncontended speedup over baseline. Revert any change that is neutral, noisy, or slower—even if it looks cleaner or does fewer operations on paper.

---

## 2. Proven High-Impact Optimizations

### A. Eliminate Large Local Arrays (Register Spill Prevention)
- **Biggest lever on GPU compilers** (`sculpt/lib/15_fracture.glsl`: **2.01× speedup**, 2093 → 1043 ms).
- Local arrays like `vec3 S[81]` / `float A[81]` spill out of registers into slow scratch/stack memory, dwarfing ALU cost.
- **Pattern**: Keep only the top-`K` winning candidates (e.g. top 3 per level) in small scalar/vec variables during the initial scan, and recompute neighbor sites on the fly (`fracture_siteAt`) in subsequent passes. Recomputing cheap hashes in registers beats reading spilled memory.

### B. Exact Conservative Lower-Bound Pruning
- Before evaluating expensive geometry (cubic Bezier Newton solvers, 5×5 / 5×5×5 Voronoi outer shells, multi-primitive relief, nested branches), compute a **mathematically exact lower bound** and skip when it cannot beat the current best distance (plus any smooth-min radius `k`).
- **Proven applications**:
  - `00_common.glsl` (`voronoi2` / `voronoi3`): Evaluate the 3×3 / 3×3×3 inner shell first to tighten `me`, then prune the 5×5 / 5×5×5 outer shell with exact AABB distance against `rmr + 2. * me` (`04_mudcrack`: **1.23×**).
  - `17_coiling.glsl`: Compute the convex-hull AABB lower bound (`bezLB`) of the cubic Bezier tail control points `P0..P3` and skip the 6-sample + 4-Newton-step solver whenever `bezLB >= d + c.kf && bezLB >= best` (**1.06×–1.37×**).
  - `15_fracture.glsl`: Early-exit the 27-neighbor wall loop once `w >= cutBound`, and skip conchoidal relief work when `pl + maxAdd <= w`.
  - `13_coral.glsl`: Prune child/bud branches with squared-distance bounding spheres and prune corallite cups with azimuthal lower bounds (`ay - 1.3 * rcMax >= c.d`).
  - `03_crater.glsl`, `11_claystrips.glsl`, `14_trimfacet.glsl`, `20_wrinkle.glsl`: Tighter bounding-volume skips before full primitive evaluation (**1.10×–1.24×**).

### C. Split Distance-Only Queries from Shading/Attribute Paths
- Raymarching calls the SDF tens to hundreds of times per pixel, but only the final hit needs tangents, IDs, UV derivatives, or gap-SDF masks.
- **Pattern**:
  - Provide a distance-only helper (e.g. `coralFork_locateDS` / `coralFork_branchDistDS` in `13_coral.glsl`) that defers `atan`, tangent frames, and shading attributes to the single winning branch or `mode == 1` shading call.
  - Add a boolean/mode flag (e.g. `featherVane_splitEx(..., needGap)` in `01_feather.glsl`) so forward/inverse `psi` queries skip gap-SDF derivative math (**1.17×** faster on the 1.5 s `01_feather` fibre pass).

### D. Cache `p`-Invariant Setup Across Raymarch Steps
- When an SDF computes a `p`-independent anchor, stack height, or spline endpoint inside the main entry point (`17_coiling.glsl` tail anchor `PE, TE, qE`), every raymarch step, normal tap, and shadow sample recomputes it identically.
- **Pattern**: Use a tiny fragment-global cache keyed on compact `vec4` hashes of the `p`-invariant parameters. On cache hit, reuse the precomputed values directly.

### E. Tightening Search Order & Early-Exit Convergence
- **Center-first neighbor order**: In lattice/ring loops (`13_coral.glsl`), visit `0` before `-1, +1` so the best distance tightens immediately and subsequent iterations prune more aggressively.
- **Newton early exit**: Break iterative solvers once `abs(r) < 1e-6` (`01_feather.glsl` `featherVane_invert` / `featherBarbAt`).
- **Guard zero-amplitude branches**: Skip `sin`/`cos`/`pow` blocks when amplitude is zero (`wander > 0.` in `01_feather.glsl`, `t < 0.` start puddle in `17_coiling.glsl`).

### F. Safe Algebraic Simplifications
- Reuse `i = floor(p)` as `f = p - i` instead of calling `fract(p)` (`00_common.glsl` `vnoise`, `noised`, `voronoi2`, `voronoi3`).
- In Voronoi exact border distance, replace `dot(.5 * (mr + r), normalize(dr))` with `.5 * (dot(r, r) - md) * inversesqrt(dr2)` (reusing `md = dot(mr, mr)` and `dr2 = dot(dr, dr)`).
- Replace `length(v) > thr` with squared distance `dot(v, v) > thr * thr` **only when guarded by `thr > 0.`** (see Pitfall E).

---

## 3. Pitfalls & Anti-Patterns (Learned from Reverts & Bugs)

1. **Do not micro-optimize already-fast or fibre-shading math blindly**:
   - Rewriting `00_fibre.glsl` Gaussian/TT `exp`/`pow` expressions caused both a ~200 ms regression on `10_weave` and visual drift (PSNR ~38–50 dB).
   - Speculative ALU tweaks on `06_scales`, `07_knurl`, `08_panels`, `10_weave`, `08_ferrofluid`, and `20_gills` produced 0% or negative hero speedups and were reverted.
2. **Never break runner-up distance tracking**:
   - In multi-cell SDFs (`15_fracture.glsl`), `second`/`third` distances are needed for bevels, gaps, and Lipschitz continuity. Folding runner-up bounds into the primary `cutBound` early exit caused severe artifacts (`maxDiff = 219`) until runner-up tracking was kept intact.
3. **Keep loop indices monotonic outside branches**:
   - Never place `m++` inside a conditional `if` or skip `m++` on `continue` when `m` identifies a neighbor cell; index drift silently mismatches `m != owner`.
4. **Initialize skipped-branch outputs to geometrically valid defaults**:
   - When an AABB lower bound skips a branch (`17_coiling.glsl` Bezier tail), initialize all outputs used downstream (`Bq = P3`, `ub = 1.`, `tanT = vec3(0, 1, 0)`) so fallback geometry (like a connected vertical strand) remains exact.
5. **Sign trap in squared-distance culling**:
   - `length(v) > thr` is **not** equivalent to `dot(v, v) > thr * thr` when `thr <= 0.` (squaring flips the sign and culls valid geometry). Always write `if (thr > 0. && dot(v, v) > thr * thr) continue;`.
6. **Guard `smin` skip thresholds with the exact blend radius**:
   - Only bypass `smin(a, b, k)` when `b >= a + k` (never tighter than `k`), or smooth fillets will develop a hard crease.

---

## 4. Verification & Benchmarking Workflow

1. **Isolated A/B harness**: Overlay baseline (`git` HEAD) and candidate `lib/` trees separately onto the same renderer harness. Never modify harness files in the repo.
2. **Uncontended GPU measurements**: Run only one GPU benchmark process at a time. Concurrent WebGL2 runs invalidate timings.
3. **Warm-up + repeated medians**: Run at least 1 warm-up pass and 3 timed repetitions at full hero resolution (`1200×900`, `1× SS`), recording draw time and fibre pass time separately.
4. **Bundle compile + link check**: Verify the concatenated bundle compiles standalone and links with every scene shader.
5. **Multi-view & stress parity QA**: For every modified study, compare baseline vs candidate across hero, grazing, close-up, `zero_*` (off), and `high_*` (stress) cases:
   - **Diagnostics**: `nonFiniteDist`, `exhaustedNear`, `exhaustedHole`, `overshoot`, `nonFiniteShade` must match baseline exactly.
   - **Numeric parity**: Aim for bit-exact (`maxDiff = 0`, PSNR 99.99 dB) or sub-pixel rounding only (`pctGt3 <= 0.004%`, PSNR ≥ 65–70 dB).
   - **Visual sign-off**: Inspect side-by-side renders for any case with `maxDiff > 10` before keeping the optimization.
