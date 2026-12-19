# voxel-playground

Experiment project: a voxel world in a Ghibli-like look, in Godot 4.8 (Forward+, GDScript,
statically typed). The start scene is the overworld (`demo/scenes/overworld/`), the game view after
`docs/references/ref3_draufsicht.png`: a 100 × 100 m meadow with oaks, bushes and the cabin, a
river with current and boulders, a path with puddles, trees swaying in the wind and ground mist,
under a WASD camera. Light, colours and models follow the summer references `ref4_huette.png` to
`ref8_nah.png`: a procedural terrain with placed voxel assets (log cabin with hipped roof, pines,
birches, round oaks, bushes).
A log workshop with a double gate stands to the left of the cabin in the overworld, a fenced
sheep pen with twelve sheep to its right, and a man and a woman walk round the cabin and down
the path.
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
groups scripts into `data/`, `formats/`, `materials/`, `meshing/` and `shaders/` (incl.
`shader_globals.gd`); `world/` keeps shared terrain and caching in `generation/`, asset
loading and placement in `assets/` and region streaming in `streaming/`. `scenes/` holds `voxel_world.tscn` for hosts, and
`scenes/shared/` lighting, camera, command-line options and `world_view.gd`; `core/` contains `VoxelLog`; `plugin.cfg`/`plugin.gd` is the editor plugin.
The plugin and `WorldGenerator._ready()` call `ShaderGlobals.ensure()`, which registers the
eight shader globals (`voxel_palette`, `season`, `snow_cover`, `wind_strength`, `wetness`,
`cloud_cover`, `cloud_noise`, `weather_wind_offset`) unless the host's `[shader_globals]`
block declares them — hosts need no such block.
`demo/` is the playground itself: `world/` keeps the overworld's settings and layout in
`overworld/`, animals and villagers in `agents/` and the weather in `weather/`, `scenes/` holds `overworld/` (the start scene),
`asset_preview/` and `shared/`, `core/` the perf samplers. The top-level `assets/` holds the recipes, the built `voxel/*.vxa`,
their half-resolution copies `voxel/lod/*.vxa` and the Goxel exports `gox/*.gox`;
`characters/` holds the rigged villagers (`*.glb`, from `blender/characters/`) and their
baked copies `characters/baked/*.res`.
`tests/` groups tests by domain, `tools/` contains project utilities,
and `addons/` contains GUT (git-ignored) and `voxel-mesher`.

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

Build the required mesher, Overworld column builder and downsampler with SCons on Linux x86-64.

```bash
git submodule update --init native/godot-cpp
pipx install scons
scons -C native platform=linux target=template_debug
scons -C native platform=linux target=template_release
tools/native/publish_bin.sh   # publishes the mesher to the addon and the column builder to the demo
```

The mesher ships in `addons/voxel-mesher/voxel/native/bin/` and the column builder in
`demo/native/bin/`. The git-ignored `/native/bin/` is only the
SCons output. The editor and debug runs use the debug build. The generator logs the native backend ID at startup.
Build the extension before running the game or rebuilding assets.
`NativeExtension` loads the library and checks which methods it exposes.
Set `VOXEL_REQUIRE_NATIVE=1` for GUT runs that must exercise the extension.
See [native/README.md](native/README.md) for the binding version and cache rules.

Look and performance checks without a person at the mouse (not headless):

```bash
<GODOT> --path <PROJ> -- --screenshot=/abs/path.png [--target=22,45] [--yaw=20] [--pitch=-60] [--distance=30]
<GODOT> --path <PROJ> -- --fps-report=8 [--spot=<name>] [camera options]   # vsync off
<GODOT> --path <PROJ> -- --agents=<sheep>,<villagers>   # overrides the 12 sheep and 2 villagers
<GODOT> --path <PROJ> -- --season=<value>   # 0 spring, 1 summer (default), 2 autumn, 3 winter
<GODOT> --path <PROJ> -- --weather=storm   # clear, overcast, rain, storm or snow
<GODOT> --path <PROJ> -- --map-size=20000 --target=500,500   # a 1 km overworld at 5 cm per voxel
tools/perf/benchmark.sh [seconds]   # cabin, river, edge, far, crowd (500 + 1000) and storm
<GODOT> --path <PROJ> -- --fps-report=8 --perf-detail   # adds frame times and streaming statistics
<GODOT> --fixed-fps 60 --path <PROJ> -- --screenshot=/abs/path.png --route=bounded --route-time=20
tools/perf/benchmark.sh --pair [--spots=cabin,far] [--pairs=5] 8 -- --<flag>=<value>
tools/perf/routes.sh --baseline | --compare --<flag>=<value>   # camera rides over growing maps
```

The perf line holds average, minimum and 1 % low FPS, draw calls, objects, primitives, video
and static memory. For agents, `sim` is the simulation time and `views` is the time to prepare and
upload instance buffers, both in milliseconds per physics tick. The benchmark script exits non-zero
when a spot logs no perf line.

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

`--target=<x>,<z>` puts the camera's target at that ground spot in metres: the cabin is at 50,50
and the river runs near x = 22 on the default map. W/A/S/D move in screen directions, and the
wheel zooms between 10 and 70 m. The target stays 20 m inside each edge on the default and
larger maps. With `--map-size` and no explicit target the camera starts in the centre.

Voxel assets (cabin, pines, birches, oaks and their bare winter twins, bushes, factory hall, sheep, sheep pen) are not built at runtime. Their recipes in
`assets/recipes/` run once through the build tool, which writes `assets/voxel/<name>.vxa`
(loaded by the game), `assets/voxel/lod/<name>.vxa` (half resolution) and
`assets/gox/<name>.gox` (opens in Goxel, any size). The build tool hollows every asset: the
visible skin stays, backed by one layer of `hidden` filler, and everything deeper is removed,
so faces and AO stay the same. After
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
that do not stream use `asset_tile_size` (240 voxels by default). Near the camera
the full mesh shows and the half-resolution copy casts its shadow; beyond `lod_distance` (70 m,
in `WorldParams`) the copy replaces both. The cabin keeps its own full shadow
(`WorldParams.full_shadow_assets`), because its one-voxel window frames vanish in the copy.
The streaming overworld meshes only `WorldBlueprint.placeable_assets()` plus their bare twins.
Vertex colours carry only face shade × AO as grey (white for glowing and water faces), `UV.x`
the material's variation and `UV.y` its column in the season palette; `voxel.gdshader` gives
each cube its brightness from a hash of its cell. Only then can the mesher merge equal faces
(same material, same AO at all four corners) into rectangles. Surfaces are added with compressed
attributes (16-bit positions within the surface AABB), so the cell lookup keeps its half-voxel
offset. Streamed terrain has no UV stream: `COLOR.a` holds the palette column / 255
(`TerrainAttributes`), the variation comes from the palette's alpha, and `WorldMaterials` builds its
materials from the shaders with `TERRAIN_COLOR8` defined. The colours come from the global shader
texture `voxel_palette` (`SeasonPalette`, 256 × 4, linear; rows spring, summer, autumn, winter from `DefaultPalette.SEASONS`), set by
`WorldMaterials.apply_palette`; the shaders blend two rows by the global `season`, and
`snow_cover` whitens a share of the upward faces.
A loaded `.vxa` keeps its file-local ids, so its palette's `color_ids` name the world column.
`SeasonClock` in `overworld.tscn` (`year_seconds` 0 = frozen) sets both globals from
`SeasonState` and calls `WorldGenerator.set_leafless`, which swaps every oak tile in all three
layers for its `oak_<n>_bare` twin (`SeasonalAssets`); a season change rebuilds nothing.
Materials marked `liquid` (`water`, `water_deep`) still cull their neighbours, as the water is
drawn opaque, but go into a third surface `water`, drawn by `addons/voxel-mesher/voxel/shaders/water.gdshader` with the
flow map (RG direction, B speed, A foam). Wind is `wind_sway` in `voxel.gdshader` (metres at a
5 m crown, from `WorldParams.wind_sway`, 0 by default); the cell hash reads the unswayed
position, and `WorldParams.still_assets` (cabin, factory hall, workshop, sheep pen) never sway.
The overworld's map edge hides behind dense `FogVolume` walls over a wide ground plane (`overworld_lighting.tscn`): mist
shows only on geometry, never on the plain background colour.

Terrain is meshed in 32³ chunks, joined over the full height into square regions of
`terrain_region_chunks` × `terrain_region_chunks` chunks (8, i.e. 12.8 m, by default; `RegionMeshing`).
`WorldStreamer` builds nearby overworld regions on worker threads with a one-voxel border
for face culling and ambient occlusion. It prioritizes the camera's ground footprint and
prefetches ahead while walking. The main thread spawns up to two regions per frame and
frees distant regions after a one-region margin. The overlay counts loaded
regions for streaming worlds and drawn cubes for the others. Screenshots and FPS reports wait
for the initial regions. Startup logs the time to the first full view and to the end of prefetch. The whole-map flow
texture stays within 1024 × 1024 texels, and the mist and fallback ground extend to the map edges.
A streamed region's terrain casts no shadow itself; a shadow-only copy casts within
`WorldParams.terrain_shadow_distance` (30 m by default, 0 turns terrain shadows off).
Each terrain chunk's 34³ buffer is built in C++: `VoxelMesherNative.build_arrays_from_neighbours`
takes the 27 neighbour chunks. Without the library the mesher logs an error once and returns empty surfaces.
The hollower and reference benchmark use `build_padded`. `tools/perf/region_phases.gd` prints the phase
breakdown (script padding timed for reference) and a hash of the region arrays in the reference UV
vertex format.

The streaming overworld has no terrain mesh cache. A whole-map build (the tests' worlds, the editor's
overworld) caches its terrain under `WorldGenerator.terrain_cache_base` (`user://voxel_cache`) plus the
world's `WorldParams.cache_suffix()` (`_overworld_full` for the overworld), in
`<root>/<params-hash>_<code-hash>/`. The terrain key covers every parameter,
the `.gd` files in the params script's folder tree (host map code),
the scripts in `addons/voxel-mesher/voxel/` and `addons/voxel-mesher/world/` recursively (excluding `mesh_cache.gd`),
and the folder-wide asset key from `AssetLibrary.cache_key()`. Meshes from `.vxa` assets are
cached per asset under `<root>/<asset_name>/<asset_key>/`, so scenes that load different
selections no longer evict each other. The roots are `user://voxel_cache_asset_meshes` and
`user://voxel_cache_asset_meshes_lod` for the world's assets, and
`user://voxel_cache_agent_meshes` and `user://voxel_cache_agent_meshes_lod` for the agents.
An asset's key covers the mesher backend ID, which carries the native version for C++ builds,
every script under `addons/voxel-mesher/voxel/`, its `.vxa` bytes, the voxel size and its own palette's names,
variations, colour columns and `emissive`, `hidden` and `liquid` flags. Each asset keeps only its newest key, so a changed asset
rebuilds alone. That terrain key includes the mesher backend ID too. At startup
`WorldGenerator.generate` deletes the roots in its `obsolete_cache_roots` (default `MeshCache.OBSOLETE_ROOTS`:
the old `voxel_cache_overworld`, `voxel_cache_assets[_lod]` and `voxel_cache_agents[_lod]`); an active root
never belongs on that list.
Once the agents have started, `overworld_view.gd` calls
`WorldGenerator.release_voxel_assets()`,
which empties `last_plan.assets` and frees about 30 MB of static memory.
The editor also builds the world through the `@tool` generator. Its runtime dependencies
need `@tool` too.

Weather defaults to `clear`. Use `--weather=<name>` for a fixed preset or set
`WeatherController.auto_change_seconds` above zero to cycle through presets with the world
seed. `WeatherMix` blends wind, rain, snow, cloud cover, fog and lightning, starting from the
current mix if a transition is interrupted. Full rain can wet the ground in 30 seconds, and
soaked ground takes 180 seconds to dry in clear weather. Wetter upward faces darken and get
smoother. The shader globals `wind_strength`, `weather_wind_offset`, `wetness`, `cloud_cover`
and `cloud_noise` drive the changes. `SeasonClock` uses whichever is greater, seasonal snow
cover or the weather's snowfall value.

Rain and snow each use one world-space GPU emitter above the camera target, capped at 6,000
drops and 4,000 flakes over a 90 m square. A padded heightfield with 2 m movement increments
covers terrain and roofs. It refreshes when nearby regions appear and the precipitation is
active. Weather adjusts the existing fog and sun without remeshing terrain. Compare the
`storm` and `cabin` spots at 1080p in the same sitting.

Agents (`demo/world/agents/`) never touch the scene tree per agent. A `Herd` keeps one species in
packed arrays; `AgentSimulation` steps it with `SpatialHash` separation, and `WalkMap`
(0.5 m cells, built from the blueprint and the placements) keeps it out of the river, the
buildings, tree trunks and the pen's fence. On a large streaming map the walk grid covers the
100 × 100 m square around the village. Sheep roam the pen's inside (`Herd.home`).
`AgentTiers` assigns near agents within 30 m of the camera's focus, mid agents within 60 m,
and far agents beyond that. Near agents normally step on every physics tick and mid agents
every 15th. Far villagers stand at their `NpcSchedule` stop. Near ones walk the stops with
`AStarGrid2D` (`NpcWalker`, `NpcDriver`) and work a few seconds at each. `VillagerBody` keeps each
body's herd, walkers and schedules; `NpcDriver` writes `Herd.Action` values, which `VillagerCrowd` maps to
clips. `AgentDirector` in
`overworld.tscn` owns them all; `overworld_view.gd` starts it and feeds it the camera target.
Agent scripts stay out of the terrain cache key.

Each villager body uses one MultiMesh. Sheep use a near and a far MultiMesh. Each is
allocated once, and only its `visible_instance_count` moves. For a population of at least
256 sheep or villagers, near agents are spread across three physics ticks and walk the
accumulated elapsed time. At 256 or more agents in total, the renderer updates one group
per tick and omits instances outside the camera footprint plus a margin. With 256 or more
sheep, the near layer also uses the half-resolution asset. With 256 or more villagers, both
bodies use coarser baked meshes with the same bone animation. These large populations omit
individual cast shadows.

Sheep use `HerdView` with `demo/world/agents/creature.gdshader`. It swings every vertex below
the leg top (`SHEEP_LEG_TOP_VOXELS` in the addon's `agent_director.gd`, kept equal to the
recipe's `SheepRecipe.LEG_TOP`) by the gait phase in `INSTANCE_CUSTOM` and shares the cell hash with
`voxel.gdshader` through `voxel_common.gdshaderinc`. Villagers use `VillagerCrowd` with
`villager.gdshader`, which poses each vertex from a baked bone texture. The vertex's bone is
in `UV.x`, and the texture has one row of 3 × 4 matrices per frame. The coarse mesh is baked
from each body's 5 cm voxel surface in the bind pose, with one rigid bone per coarse voxel.
After changing a villager `.glb`, bake again and commit the `.res` files.

```bash
<GODOT> --headless --path <PROJ> -s tools/assets/bake_villagers.gd
```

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
