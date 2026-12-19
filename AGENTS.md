# voxel-playground

Experiment project: a voxel world in a Ghibli-like look, in Godot 4.8 (Forward+, GDScript,
statically typed). The start scene is the overworld (`demo/scenes/overworld/`), the game view after
`docs/references/ref3_draufsicht.png`: a 100 × 100 m meadow with oaks, bushes and the cabin, a
river with current and boulders, a path with puddles, trees swaying in the wind and ground mist,
under a WASD camera. Light, colours and models follow the summer references `ref4_huette.png` to
`ref8_nah.png`: a procedural terrain with placed voxel assets (log cabin with hipped roof, pines,
birches, round oaks, bushes).
The factory hall from Dungeon-Factory exists as an asset but is not placed.
Whether and how any of this flows into Dungeon-Factory is decided later. Solo project.

Conventions and workflow are taken over from Dungeon-Factory
(`/home/clemens/Documents/Programming/Godot/DungonFactoryProjekt/dungeonFactory/CLAUDE.md`).
Only what applies here is repeated below; Dungeon-Factory's architecture rules (autoloads,
`ServiceLocator`, `SignalBus`, commands, 2D specifics) do **not** apply to this project.

## Where things are

| | |
|---|---|
| Repository (git, branch `main`) | `/home/clemens/Documents/Programming/Godot/voxel-playground` |
| Godot 4.8 binary (not on `PATH`) | `/home/clemens/Documents/Programming/Godot/DungonFactoryProjekt/Godot_v4.8-stable_linux.x86_64` |
| `gdformat` / `gdlint` | `~/.local/bin/` |
| Design and plan | `docs/superpowers/specs/`, `docs/superpowers/plans/` (git-ignored, as in Dungeon-Factory) |
| Style references | `docs/references/` |

The demo owns its palette, tree families, leafless variants and wind/shadow exceptions in
`demo/world/overworld/` (`PlaygroundParams` and `DefaultPalette`). Only `OverworldParams`
limits the initial streaming placement plan to 100 m. Generic worlds start with the
`solid` material, empty asset folders and no model-specific rules. The separate
`OverworldColumnsNative` library lives in `demo/native/bin/`. Its export plugin is
`addons/overworld_export/`. Hosts only need `addons/voxel-mesher/`.

Top-level folders are domains. `addons/voxel-mesher/` is the reusable addon: `voxel/`
(grid, palette, mesher with greedy face merging, shader, hollower, downsampler, `.vxa` reader
and writer, `.gox` writer, `shaders/shader_globals.gd`, `native/bin/`), `world/` (generation,
streaming, assets), `scenes/voxel_world.tscn` (ready-made world scene for hosts),
`scenes/shared/` (lighting, camera, command-line options, `world_view.gd`), `core/` (`VoxelLog`) and `plugin.cfg`/`plugin.gd` (the editor plugin; it and
`WorldGenerator._ready()` call `ShaderGlobals.ensure()`, which registers the eight shader
globals (`voxel_palette`, `season`, `snow_cover`, `wind_strength`, `wetness`, `cloud_cover`,
`cloud_noise`, `weather_wind_offset`) unless the host's `[shader_globals]` block declares them).
`demo/` is the playground itself: `world/` (`overworld/` for the overworld's layout, placer,
terrain and flow map, plus agents, seasons and weather), `scenes/` (`overworld/` (the start scene),
`asset_preview/`, `shared/`), `core/` (perf samplers). `assets/` holds `recipes/` that build
the voxel assets, the built `voxel/*.vxa`, their half-resolution copies `voxel/lod/*.vxa` and
`gox/*.gox`, all committed. `tests/` (mirrors the structure), `tools/`, `addons/gut`
(git-ignored).

## Commands

Always call Godot with `--path`; never `cd` into the project for it.

Full test suite, headless:

```bash
/home/clemens/Documents/Programming/Godot/DungonFactoryProjekt/Godot_v4.8-stable_linux.x86_64 --headless --path /home/clemens/Documents/Programming/Godot/voxel-playground -s addons/gut/gut_cmdln.gd
```

Narrow it down with `-gdir=res://tests/voxel -ginclude_subdirs` or `-gselect=<file>`.

Format and lint:

```bash
tools/quality/gate.sh   # gdformat + gdlint + check_gdscript (uses the gdtoolkit pipx venv)
```

Look and performance checks without a person at the mouse (not headless):

```bash
<GODOT> --path <PROJ> -- --screenshot=/abs/path.png [--target=22,45] [--yaw=20] [--pitch=-60] [--distance=30]
<GODOT> --path <PROJ> -- --fps-report=8 [camera options]   # vsync off, logs min/avg FPS
<GODOT> --path <PROJ> -- --fps-report=8 --perf-detail   # adds frame times and streaming statistics
<GODOT> --fixed-fps 60 --path <PROJ> -- --screenshot=/abs/path.png --route=bounded --route-time=20
tools/perf/benchmark.sh --pair [--spots=cabin,far] [--pairs=5] 8 -- --<flag>=<value>
tools/perf/routes.sh --baseline | --compare --<flag>=<value>   # camera rides over growing maps
```

`--target=<x>,<z>` puts the camera's target at that ground spot in metres: the cabin is at 50,50
and the river runs near x = 22. W/A/S/D drive the camera in screen
directions and the wheel zooms between 18 and 50 m; the pitch stays between −70° and −50° and
the target inside 20–80 m.

Voxel assets (cabin, pines, birches, oaks, bushes, factory hall) are not built at runtime. Their recipes in
`assets/recipes/` run once through the build tool, which writes `assets/voxel/<name>.vxa`
(loaded by the game), `assets/voxel/lod/<name>.vxa` (half resolution) and
`assets/gox/<name>.gox` (opens in Goxel, any size). The build tool hollows every asset: the
visible skin stays, backed by one layer of `hidden` filler, and everything deeper is removed,
so faces and AO stay the same. The cube count in the overlay counts drawn cubes only. After
editing a recipe, the hollower or the downsampler, or adding a recipe to `AssetCatalog`,
rebuild and commit the files:

```bash
<GODOT> --headless --path <PROJ> -s tools/assets/build_assets.gd [-- --only=<name>]
<GODOT> --path <PROJ> res://demo/scenes/asset_preview/asset_preview.tscn -- --asset=<name> [--pack=<folder>] [--screenshot=/abs/path.png] [--yaw=..] [--pitch=..]
```

`.vxa` stores materials by name, so palette edits never break the files; adding or renaming a
material a recipe uses does need a rebuild.

Each world is a `WorldParams` resource (`OverworldParams`; the tests add small worlds such as
`tests/world/grove_params.gd`) whose `create_blueprint()` returns a `WorldBlueprint` that places the
assets, builds the terrain and hands over the water's flow map; `WorldGenerator` builds any of them.
The base classes assert in `world_size()`, `create_blueprint()` and `build_terrain(grid, palette)`, so
every world implements them; terrain never depends on the placements. The overworld places the workshop
and the pen from one ordered landmark list in `OverworldPlacer`, anchored at the cabin.

Placed assets are MultiMeshes per asset and tile. The overworld uses region-sized tiles; worlds
that do not stream use `asset_tile_size` (240 voxels by default). Near the camera the full mesh shows and
the half-resolution copy casts its shadow; beyond `lod_distance` (70 m, in `WorldParams`) the
copy replaces both, with no range margins, so the layers meet without a gap. The cabin keeps its
own full shadow (`WorldParams.full_shadow_assets`), because its one-voxel window frames vanish
in the copy. The streaming overworld meshes only `WorldBlueprint.placeable_assets()` plus their
bare twins. A streamed region's terrain casts no shadow itself; a shadow-only copy casts within
`WorldParams.terrain_shadow_distance` (30 m by default, 0 turns terrain shadows off).
Vertex colours carry only face shade × AO as grey (white for glowing and water faces), `UV.x`
the material's variation and `UV.y` its column in the season palette; `voxel.gdshader` gives
each cube its brightness from a hash of its cell. Only then can the mesher merge equal faces
(same material, same AO at all four corners) into rectangles. Surfaces use compressed attributes
(16-bit positions within the surface AABB), so the cell lookup keeps its half-voxel offset.
Streamed terrain has no UV stream: `COLOR.a` holds the palette column / 255
(`TerrainAttributes`), the variation comes from the palette's alpha, and `WorldMaterials` builds its
materials from the shaders with `TERRAIN_COLOR8` defined.
Materials marked `liquid` (`water`, `water_deep`) still cull their neighbours, as the water is
drawn opaque, but go into a third surface `water`, drawn by `addons/voxel-mesher/voxel/shaders/water.gdshader` with
the flow map (RG direction, B speed, A foam). Wind is `wind_sway` in `voxel.gdshader` (metres at
a 5 m crown, from `WorldParams.wind_sway`, 0 by default); the cell hash reads the unswayed
position, and `WorldParams.still_assets` (cabin, factory hall, workshop and sheep pen) never
sway. The overworld's map edge hides behind dense `FogVolume` walls over a wide ground plane
(`overworld_lighting.tscn`): mist shows only on geometry, never on the plain background colour.

Each terrain chunk's 34³ buffer is built in C++: `VoxelMesherNative.build_arrays_from_neighbours`
takes the 27 neighbour chunks. Without the library the mesher logs an error once and returns empty surfaces.
The hollower and reference benchmark use `build_padded`. `tools/perf/region_phases.gd` prints the phase
breakdown (script padding timed for reference) and a hash of the region arrays in the reference UV
vertex format.

`--route=stream|bounded` rides the camera along a fixed route (`bounded` never moves the focus faster
than 10 m/s). With `--screenshot`, `--route-time=<s>` freezes the camera at that second of the route;
`--fixed-fps 60` before the `--` is required for comparable images but not sufficient: the capture waits
for the streamed view, so the number of frames before it (agents, clouds, wind) can differ. Compare a
candidate against several base runs; it must equal one of them. After a ride the run times a
reload and reports it as `reload_ms` (-1 on timeout). `--perf-detail` with `--fps-report` saves PerfJSON
and a Markdown report; the scripts set `--session-id`, `--revision`, `--variant` and `--frame-trace=<path>`
themselves, so none of them may be the experiment. `benchmark.sh --pair` and `routes.sh --compare` run
the default (baseline) against one `--<flag>=<value>` (candidate) in alternating order. Pair 0 is a
warm-up and dropped. `compare_runs.py report --experiment` lets only the declared flag change its own
reported field; everything else must match. Before generation
`StartupOverrides.resolve` applies the command-line world overrides (map size, terrain shadow) to one
copy of the params; `PerfRun` drives warm-up, ride, endpoint
and reload clock and hands the report to `PerfReport`. `PERF_MAP_SIZES="2000 5000"`
picks a prefix of the map-size ladder, `PERF_PAIRS` sets the pairs per rung (default 5). Results go to
`PERF_RESULTS_DIR` (default `$TMPDIR`); point it at `docs/superpowers/results/` (git-ignored). The scripts
need `rg`, `systemd-run --user` with cgroup v2 `memory.peak`, and Python 3.11 or newer; the unit tests run
with `python3 -m unittest discover -s tools/perf`.

The streaming overworld has no terrain cache. A whole-map build (the tests' worlds, the editor's overworld) caches its
terrain meshes under `WorldGenerator.terrain_cache_base` (`user://voxel_cache`) plus `WorldParams.cache_suffix()`
(`_overworld_full` for the overworld), in `<root>/<params-hash>_<code-hash>/`. Asset meshes are cached per asset under
`user://voxel_cache_asset_meshes/<asset>/<key>/`, their half-resolution copies under
`user://voxel_cache_asset_meshes_lod/`, the agents' under `user://voxel_cache_agent_meshes[_lod]/`
(`~/.local/share/godot/app_userdata/voxel-playground/`). Each asset keeps only its newest key,
and startup deletes the generator's `obsolete_cache_roots` (default `MeshCache.OBSOLETE_ROOTS`, among them the old
`voxel_cache_overworld`); an active root never belongs on that list. The terrain key covers every parameter, the `.gd` files in the params script's folder tree, every script under
`addons/voxel-mesher/voxel/` and `addons/voxel-mesher/world/` (recursively, without `mesh_cache.gd`)
and the folder-wide
`AssetLibrary.cache_key()`. Each asset's mesh key covers the mesher backend ID, every script in
`addons/voxel-mesher/voxel/`, that asset's `.vxa` bytes, the voxel size and its own palette. Opening the project in the editor also builds (the generator is
`@tool`); every script it calls must be `@tool` too, or it silently builds nothing.

`docs/screenshots/` holds the accepted look; compare against it and `docs/references/`.

## Rules

- **`RefCounted` / `Resource` for logic and data**, `Node` only when the scene tree,
  `_process` or a transform is genuinely needed. Builders and the mesher are static
  functions on plain classes and never touch nodes.
- **Logging goes through `VoxelLog`** (`addons/voxel-mesher/core/log.gd`):
  `VoxelLog.info(msg, "Generator")`, `VoxelLog.debug`,
  `VoxelLog.warn`, `VoxelLog.error`. Direct console output is restricted to `VoxelLog` itself;
  `tools/quality/check_gdscript.py` enforces this.

## Design principles

- **KISS.** Choose the simplest design that solves today's problem. No speculative
  abstraction, no base class or interface for a single implementation, no configuration
  nobody sets. A plain static function beats a class; a `const` table beats a registry.
  When KISS and SOLID pull apart, KISS wins until a second real use case exists.
- **SOLID**, read for typed GDScript:
  - *Single responsibility* — a class or script changes for one reason. Data
    (`Resource`), pure logic (`RefCounted`, static functions) and scene glue (`Node`) live
    apart. A file approaching the 500-line cap is a sign of mixed responsibilities, not a
    reason to raise the cap or move code to a vague `utils`.
  - *Open/closed* — extend by adding a class or a data entry (a new `WorldParams`
    subclass, a recipe in `AssetCatalog`, a weather preset), not by growing `match` or
    `if` chains in a central script.
  - *Liskov substitution* — a subclass honours its parent's contract: a `WorldParams`
    subclass returns a complete `WorldBlueprint`, a mesher backend returns the same arrays.
  - *Interface segregation* — functions take the narrow data they need (a grid, a palette,
    a few scalars), not a whole generator, view or params object "just in case".
  - *Dependency inversion* — logic depends on data contracts and injected parameters, not
    on concrete nodes, autoload-style globals or the scene tree. Keep native calls behind
    typed GDScript functions.

## Conventions

- `snake_case` for variables, functions, signals, files and folders;
  `SCREAMING_SNAKE_CASE` for constants; `PascalCase` for `class_name`.
- Descriptive names, no abbreviations.
- Functions start with a verb, contain at most 20 executable statements and hold one
  level of abstraction (`check_gdscript.py`; test files are exempt). Lines cap at 120
  characters, files at 500 (`.gdlintrc`).
- Static type hints everywhere they fit.
- **Comments only where the code cannot show the *why*** — engine pitfalls, deliberate
  ordering, surprising detours. In tests, a sentence on *why this test exists* is usually earned.

## How the work goes

- **Commit only when asked.** Commit steps in a plan Clemens has approved count as asked.
  Conventional commits (`feat`, `fix`, `refactor`, `perf`, `style`, `test`, `docs`, `build`,
  `ops`, `chore`, optional scope, imperative, lowercase, no trailing dot). Every commit ends
  with the Claude co-author trailer.
- **Never push.** Clemens pushes himself. Do not run `git push`, do not offer it.
- A code change and a documentation update are **separate commits**.

## Godot pitfalls

- **A new `class_name` is invisible to headless GUT runs** until the project has been
  scanned again: the test fails with `Identifier "Foo" not declared in the current scope`,
  and GUT quietly reports one script fewer. Fix: run
  `--headless --path <PROJ> --editor --quit` once, then run again. Always check the
  `Scripts` count in the GUT summary against the number of test files you expect.
- **Only compare performance measurements within a single sitting**; discard the first run
  and trust ratios rather than absolute milliseconds.
