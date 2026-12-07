# Terrain studies

Each numbered file in [lib](lib) is a complete GLSL ES 3.00 fragment shader. See the [terrain gallery](../README.md#procedural-terrain-studies) for previews.

Draw a full-screen triangle in WebGL2 and set `uResolution` to the drawing-buffer size. Start with the remaining uniforms at zero. The shader supplies its reference camera and lighting.

| Uniform | Use |
| --- | --- |
| `uView` | Select the built-in hero (0), close (1), or reverse (2) camera. |
| `uEye`, `uTarget` | Set distinct positions for a custom camera. World coordinates use metres with +Y up. |
| `uSlide` | Translate the camera sideways in metres. |
| `uLight` | Select the default sun (0) or alternate illumination (1 or 2). |
| `uDebug` | Use 0 for the final image. Modes 1 and 2 expose study-specific diagnostics. |
| `uReference` | Enable finer traversal when checking intersections. |

Some water studies expose additional controls. For example, [tidal marsh](lib/08_tidal_marsh.glsl) and the connected salt-marsh topology fixtures ([creek fork](lib/35_marsh_creek_fork.glsl), [blocked levee](lib/36_marsh_blocked_levee.glsl), and [submerged bank](lib/37_marsh_submerged_bank.glsl)) accept both `uTide` (in `[-1, 1]`, with `0` at the `+0.18` m test tide) and `uTime`. Studies 31–33 share an exact C² analytic cross-section contract on `[-16, +16]²` m with zero-gradient boundary sockets (`inlet`, `outlet`, `mudbank`, `levee`, `open-water`) and interior-windowed breakup noise; `uDebug == 1` renders neutral grayscale geometry relief and `uDebug == 2` overlays tile rails, boundary-blend zones, socket flow markers, and dry-vs-submerged clearance bands.

Birch peat upland supports `uWindStrength` (0–1), `uTime` (seconds), and `uWindHeading` (world XZ direction). A gust front travels 48 metres in five seconds, sampled at each tree root. The trunk and main fork keep their original geometry. Outer branches, foliage intersections and the shadows cast by those crowns follow the gust.

[Tidal breach cutaway & sluice weir](lib/31_tidal_breach_cutaway.glsl) follows the standalone cutaway uniform contract: `uResolution`, `uTime` (3.0 s seamless loop; hero sampled at `t = 1.2`), `uOpen` (`0.0` = active tidal breach cutaway with open sluice, bore wave, meniscus waterline, phreatic saturation curve, scoured plunge pool, sediment plume, and foreset sandbar; `1.0` = closed-gate zero-state fixture matching exact `inletBed(p)` unmodified with static headwater and dry downstream channel), `uLightMode` (`0` = Hero, `1` = Neutral Grayscale strict `R == G == B`, `2` = Grazing, `3` = Backlit), `uCamMode` (`0` = Hero 3/4 cutaway, `1` = ~2.5x Macro close-up), plus optional `uTide` and `uDebug`.

### Reference studies 32–33

Both studies render standalone when only `uResolution` is set (all other uniforms default to `0`), support `uWindStrength`, `uWindHeading`, `uTime`, `uLightMode == 1` (aliases `uLight == 3`, strict `R == G == B` neutral grayscale), and `uCamMode == 1` (macro close-up when `uView == 0`).

- **[Backlit tree stand](lib/32_backlit_tree_stand.glsl)**: Sparse stand of three wind-sculpted upland trees with visible sky gaps and low golden backlight. `uView`: `0` hero (gentle uphill orbit when `uTime > 0`), `1` close-up, `2` reverse uphill look-back, `3` wind-only static hero. `uLight`: `0` low golden backlight, `1` high daylight, `2` grazing side light, `3` neutral grayscale (`R == G == B`). `uDebug`: `0` beauty, `1` reference silhouette/coverage + sky-gap mask, `2` world normals, `3` tree instance/part IDs, `4` neutral grayscale (`R == G == B`).
- **[Wet slate reed bank](lib/33_wet_slate_reed_bank.glsl)**: Wet dark cleaved slate bank beside reflective water showing a bright sky break with wind-swaying reeds crossing the reflection. `uView` presets: `0` static hero, `1` strafe, `2` wind-only, `3` disocclusion sweep, `4` cut. `uDebug`: `0` raw beauty, `1` world normals, `2` linear depth + reflection virtual hit depth, `3` feature IDs (sky / slate / water-sky reflection / water-geom reflection / reed), `4` foliage rest-vs-deformed correspondence offset, `5` neutral grayscale (`R == G == B`).

Snow ridge crossing a patch boundary ([`34_snow_ridge_patch_boundary.glsl`](lib/34_snow_ridge_patch_boundary.glsl)) also honors the standalone study uniforms `uTime` (3.0 s seamless traveling grazing light loop; hero sampled at `1.2`), `uOpen` (`0.0` pristine ridge; `> 0.5` overlays the `z = 0` patch boundary, 2:1 edge-stitching mesh wireframe, and elevation contours), `uLightMode` (`0` Hero, `1` Neutral Grayscale, `2` Grazing, `3` Backlit), and `uCamMode` (`0` Hero, `1` Macro close-up along the ridge/boundary seam).

## Studies 38–67

These scenes generate their geometry and shading inside standalone fragment shaders. Repeated trees, grass, rocks and shrubs use deterministic world-space instances. The forest impostors evaluate their silhouettes and depth procedurally.

### Compare terrain techniques

| Question | Studies to open | What to compare |
| --- | --- | --- |
| How does a tree keep its silhouette when the camera moves? | [Spruce](lib/38_spruce_fan_impostors.glsl) · [Juniper](lib/41_juniper_octahedral_views.glsl) · [Snags](lib/42_snag_cross_card_burn.glsl) · [Willow](lib/43_willow_layered_depth.glsl) | Move from the hero camera to the reverse view. Compare azimuth blending, three-direction sampling, intersecting silhouette cards and separated depth layers. |
| What makes a stand look like a population? | [Aspen](lib/39_aspen_clone_mosaic.glsl) · [Sagebrush](lib/44_sagebrush_blue_noise_steppe.glsl) · [Beech](lib/45_beech_gap_recruitment.glsl) | Compare clustered relatives, minimum-distance spacing and recruitment in canopy gaps. Use the debug views to see the placement fields underneath the crowns. |
| Which changes belong to the plant and which belong to its habitat? | [Heather](lib/48_heather_burn_age_mosaic.glsl) · [Saltbush](lib/49_saltbush_gilgai.glsl) · [Krummholz](lib/50_krummholz_flag_treeline.glsl) | Compare patch age, microrelief and wind exposure. Watch how they affect crown shape, local density and the gaps between plants. |
| How do landforms retain a recognizable structure at close range? | [Basalt](lib/53_basalt_column_amphitheater.glsl) · [Meander](lib/56_incised_meander_neck.glsl) · [Esker](lib/59_drumlin_esker_crosscut.glsl) | Inspect near and reverse views. Follow joints through a cliff face, trace a channel around its meander neck and follow an esker across the underlying drumlins. |

### Forest stands and recruitment

**[38 · Spruce fan impostors](lib/38_spruce_fan_impostors.glsl)**

Up close, each spruce has a trunk and branching whorls. Farther down the fan, the shader blends two of eight azimuth views and uses their relief depth to sort overlapping trees.

Mode 1 shows the azimuth sectors and blending. Mode 2 locates the change from branches to impostors against the fan and its washes.

**[39 · Aspen clone mosaic](lib/39_aspen_clone_mosaic.glsl)**

Aspen stems recruit around a shared parent. Clone identity controls autumn color while local age, gaps and terrain vary the individual crowns.

Compare clone territories and parent centers in mode 1 with individual stems and age cohorts in mode 2.

**[40 · Mangrove prop root creek](lib/40_mangrove_prop_root_creek.glsl)**

The creek bed and saline mudbank control where mangroves take root. Branching prop roots cross the waterline, so an arch can pass through air, water and exposed mud.

Mode 1 shows tidal elevations and recruitment bands. Mode 2 separates individual mangroves and root structure.

### Directional and layered impostors

**[41 · Juniper octahedral impostors](lib/41_juniper_octahedral_views.glsl)**

Each juniper selects three nearby directions in a hemi-octahedral view grid. The shader reconstructs silhouette and depth for each direction and adjusts the samples for parallax. A nearby 3D version provides a reference.

Mode 1 exposes the three interpolation weights. Mode 2 marks tree roots, terrain and the representation boundary.

**[42 · Snag cross card burn](lib/42_snag_cross_card_burn.glsl)**

Three world-anchored silhouette planes represent distant burnt snags. Their cutout branches share the ground position and orientation of the nearby solid stems.

Mode 1 assigns a color to each card so you can inspect the edge-on handoff. Mode 2 shows root positions and the transition to solid stems.

**[43 · Willow layered depth](lib/43_willow_layered_depth.glsl)**

Willow foliage occupies separate depth slices around solid trunks. Intersections with those slices preserve depth order as the camera moves along the oxbow.

Mode 1 colors slices in depth order and leaves trunks pale. Mode 2 relates plant placement to the bank and water.

### Habitat and spacing

**[44 · Sagebrush blue noise steppe](lib/44_sagebrush_blue_noise_steppe.glsl)**

Each candidate sagebrush competes with nearby candidates by priority. Minimum-distance rejection breaks up the jittered grid and keeps crowns apart on suitable slopes.

Mode 1 marks accepted plants and rejected neighbors with exclusion rings. Mode 2 maps landform and representation.

**[45 · Beech gap recruitment](lib/45_beech_gap_recruitment.glsl)**

An opening in a veteran beech canopy drives sapling recruitment. The windthrow gap, fallen log and exposed root plate give the age gradient a visible origin.

Mode 1 shows canopy openness and sapling ages. Mode 2 distinguishes veterans, saplings and fallen wood.

**[46 · Alpine cushion exposure](lib/46_alpine_cushion_exposure.glsl)**

Lee shelter, exposure and persistent snow control which crevices can host cushion plants. Each hummock has a flowering rim and a wind-scoured side.

Mode 1 exposes the habitat fields. Mode 2 distinguishes landform, boulders and cushion structure.

### Ground cover and succession

**[47 · Marram dune succession](lib/47_marram_dune_succession.glsl)**

From the beach to the back of the foredune, marram tussocks change density and trap sand. Close blades give way to a simpler representation across the slope. At the waterline, refracted light carries the same wet-sand material through the swash.

Inspect succession zones in mode 1 and the placement and representation of individual tussocks in mode 2.

**[48 · Heather burn age mosaic](lib/48_heather_burn_age_mosaic.glsl)**

A warped patch-age field drives the transition from young heather to mature woody crowns and gaps in senescent stands. Ragged boundaries mix age classes across the moor.

Mode 1 maps growth stages and dieback. Mode 2 identifies the burn patches beneath the vegetation.

**[49 · Saltbush gilgai](lib/49_saltbush_gilgai.glsl)**

Raised clay mounds, runoff shelves and cracked pans each support a different density and form of saltbush. Terrain relief and plant placement share the same ecological bands.

Mode 1 colors the bands and desiccation cracks. Mode 2 keeps the relief neutral and separates individual shrubs.

### Mountain vegetation

**[50 · Krummholz flag treeline](lib/50_krummholz_flag_treeline.glsl)**

The mountain saddle channels wind across the treeline. Sheltered upright spruce become one-sided flag trees and then prostrate mats as exposure increases.

Mode 1 shows exposure, wind direction and growth form. Mode 2 marks the placement grid and root anchors.

**[51 · Cloud inversion fir islands](lib/51_cloud_inversion_fir_islands.glsl)**

Fog integrates along the view ray up to the terrain. The inversion has a height limit, so fir crowns on ridges can emerge above a submerged drainage.

Mode 1 separates optical density from crown coverage. Compare submerged firs with emergent ones while changing the camera.

**[52 · Avalanche chute succession](lib/52_avalanche_chute_succession.glsl)**

An avalanche corridor cuts through mature forest. Time since disturbance varies across the chute, producing pioneer shrubs, young trees and surviving older firs.

Use the diagnostics to follow the disturbance across the corridor and inspect the vegetation rooted inside it.

### Rock structure

**[53 · Basalt column amphitheater](lib/53_basalt_column_amphitheater.glsl)**

Extruded polygonal cells form individual basalt columns. Broken caps, transverse joints and the angular talus below the wall expose different parts of the same outcrop.

Mode 1 identifies individual columns and joints. Mode 2 separates shafts, broken tops and fallen talus.

**[54 · Sandstone fin windows](lib/54_sandstone_fin_windows.glsl)**

Subtractive openings cut all the way through inclined sandstone fins. Opposing rock faces, overhanging soffits and the sand visible beyond them give the windows depth.

Mode 1 measures wall thickness and outlines the openings. Mode 2 distinguishes the two faces and the undersides of the arches.

**[55 · Limestone pavement grikes](lib/55_limestone_pavement_grikes.glsl)**

Persistent master joints intersect shorter cross-joints to divide the limestone pavement into clints. Fluted tops, vertical walls and recessed floors reveal how far each grike opens.

Mode 1 exposes joint hierarchy and intersections. Mode 2 separates the pavement tops, walls and floors.

### Fluvial landforms

**[56 · Incised meander neck](lib/56_incised_meander_neck.glsl)**

The river wraps around an incised neck. The bend cuts into the outer bank while a slip-off slope rises on the inside, producing different cross-sections on opposite sides of one channel.

Mode 1 traces the connected flow path, undercut banks and narrow saddle. Mode 2 shows normals and elevation contours.

**[57 · Alluvial fan avulsion](lib/57_alluvial_fan_avulsion.glsl)**

Successive channels spread from a common fan apex. Fresh deposits, abandoned channels and older terraces preserve different generations of flow and downstream grain sorting.

Mode 1 colors channel generations. Mode 2 overlays elevation and radial distance from the apex.

**[58 · Waterfall plunge amphitheater](lib/58_waterfall_plunge_amphitheater.glsl)**

A resistant caprock lip overhangs a recessed shale wall. A falling water curtain, impact pool and circulating spray occupy the eroded amphitheater.

Mode 1 separates the caprock, undercut, falling water and spray. Mode 2 exposes relief and elevation contours.

### Glacial and periglacial landforms

**[59 · Drumlin esker crosscut](lib/59_drumlin_esker_crosscut.glsl)**

A sinuous esker crosses an older field of ice-aligned drumlins. Different axes for ice and meltwater keep the two landforms distinguishable where they meet.

Mode 1 traces ice-flow lines and the esker crest. Mode 2 separates till, ridge, spill fans and kettle water.

**[60 · Rock glacier pressure ridges](lib/60_rock_glacier_pressure_ridges.glsl)**

Curved coordinates carry compression ridges along a rock-glacier tongue into a lobate toe. Unequal side lobes taper into outwash bars, and surface blocks vary in size across the tongue and its margins.

Mode 1 traces flow lines, compression arcs and shear margins. Mode 2 maps block size and representation.

**[61 · Thermokarst retrogressive slump](lib/61_thermokarst_retrogressive_slump.glsl)**

A retreating thaw headwall exposes ground ice beneath a peat lip. Rotated blocks and a saturated debris tongue connect the failure scar to a sediment plume in the lake.

Mode 1 separates intact ground, exposed ice, slump blocks and plume concentration. Mode 2 reveals surface orientation and landform boundaries.

### Coastal deposition and inundation

**[62 · Raised beach staircase](lib/62_raised_beach_staircase.glsl)**

A staircase of former shorelines encircles a raised coast. Wave-cut risers, platforms and strandline cobbles retain the elevations of earlier water levels.

Mode 1 marks shoreline epochs. Mode 2 distinguishes erosional cliffs, abrasion platforms and deposits.

**[63 · Ria drowned valleys](lib/63_ria_drowned_valleys.glsl)**

One tidal datum floods a branching river network. Following the submerged trunk upstream reveals how former tributaries become side inlets and upland gullies.

Mode 1 removes the water surface to expose bathymetry and channel order. Mode 2 identifies tributary catchments.

**[64 · Tombolo wave shadow](lib/64_tombolo_wave_shadow.glsl)**

Shelter behind an offshore island controls where a connecting sandbar accumulates. The two flanks of the tombolo face different wave fields.

Mode 1 shows wave energy and bending crests. Mode 2 exposes the bar and its surroundings.

### Desert landforms

**[65 · Star dune slipfaces](lib/65_star_dune_slipfaces.glsl)**

Three wind regimes build unequal arms around a star-dune summit. Stoss slopes carry ripples while the lee side of each brink falls into a steep slipface.

Mode 1 identifies wind orientation, brinks and slipfaces. Mode 2 separates the three arms from the central crest and interdune floor.

**[66 · Inselberg pediment](lib/66_inselberg_pediment.glsl)**

A granite dome rises from a beveled pediment. Exfoliation ledges and jointed tors expose bedrock, and sheetwash carries gravel onto the lower slope.

Mode 1 separates joints, exfoliation and transported gravel. Mode 2 maps the dome, tors and pediment.

**[67 · Desert pavement wadi](lib/67_desert_pavement_wadi.glsl)**

A wadi cuts through dark desert pavement into inset benches and fresh gravel bars. Near pavement clasts have individual geometry that transitions to surface detail farther away.

Mode 1 distinguishes varnished pavement, cutbanks, terraces and active channel. Mode 2 marks clast identity and the near-to-far handoff.
