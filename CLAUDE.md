# voxel-playground

Experiment project: a voxel world in a Ghibli-like look, in Godot 4.8 (Forward+, GDScript,
statically typed). The start scene is the overworld (`scenes/overworld/`), the game view after
`docs/references/ref3_draufsicht.png`: a 100 × 100 m meadow with oaks, bushes and the cabin, a
river with current and boulders, a path with puddles, trees swaying in the wind and ground mist,
under a WASD camera. Light, colours and models follow the summer references `ref4_huette.png` to
`ref8_nah.png`: a procedural terrain with placed voxel assets (log cabin with hipped roof, pines,
birches, round oaks, bushes). The earlier diorama after `ref1_insel.png` has no scene any more;
its world (`DioramaParams`, `DioramaBlueprint`) stays in `world/`, covered by the generator tests.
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

Top-level folders are domains. `voxel/` groups scripts into `data/`, `formats/`, `materials/`,
`meshing/` and `shaders/`. `world/` keeps shared terrain and caching in `generation/`,
asset loading and placement in `assets/`, settings and layout in `overworld/` and
`diorama/`, and animals and villagers in `agents/`. The top-level `assets/` holds the recipes, the built `voxel/*.vxa`,
their half-resolution copies `voxel/lod/*.vxa` and the Goxel exports `gox/*.gox`;
`characters/` holds the rigged villagers (`*.glb`, from `blender/characters/`) and their
baked copies `characters/baked/*.res`.
`scenes/` holds `overworld/` (the start scene), `asset_preview/` and `shared/` for lighting,
camera, command-line options and `world_view.gd`, the overworld's view script.
`core/` contains `Log`. `tests/` groups tests by domain, `tools/` contains project utilities,
and `addons/` contains GUT (git-ignored).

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
<GODOT> --path <PROJ> -- --fps-report=8 [--spot=<name>] [camera options]   # vsync off
<GODOT> --path <PROJ> -- --agents=<sheep>,<villagers>   # overrides the 12 sheep and 2 villagers
<GODOT> --path <PROJ> -- --season=<value>   # 0 spring, 1 summer (default), 2 autumn, 3 winter
tools/perf/benchmark.sh [seconds]   # cabin, river, edge, far and crowd (500 + 1000) spots
```

The perf line holds average, minimum and 1 % low FPS, draw calls, objects, primitives, video
and static memory, and `sim`, the agents' step time in milliseconds. The benchmark script exits non-zero when a spot logs no perf line.

`--target=<x>,<z>` puts the camera's target at that ground spot in metres: the cabin is at 50,50
and the river runs near x = 22. W/A/S/D drive the camera in screen
directions and the wheel zooms between 18 and 50 m; the pitch stays between −70° and −50° and
the target inside 20–80 m.

Voxel assets (cabin, pines, birches, oaks and their bare winter twins, bushes, factory hall, sheep, sheep pen) are not built at runtime. Their recipes in
`assets/recipes/` run once through the build tool, which writes `assets/voxel/<name>.vxa`
(loaded by the game), `assets/voxel/lod/<name>.vxa` (half resolution) and
`assets/gox/<name>.gox` (opens in Goxel, any size). The build tool hollows every asset: the
visible skin stays, backed by one layer of `hidden` filler, and everything deeper is removed,
so faces and AO stay the same. The cube count in the overlay counts drawn cubes only. After
editing a recipe, the hollower or the downsampler, or adding a recipe to `AssetCatalog`,
rebuild and commit the files:

```bash
<GODOT> --headless --path <PROJ> -s tools/assets/build_assets.gd [-- --only=<name>]
<GODOT> --path <PROJ> res://scenes/asset_preview/asset_preview.tscn -- --asset=<name> [--screenshot=/abs/path.png] [--yaw=..] [--pitch=..]
```

`.vxa` stores materials by name, so palette edits never break the files; adding or renaming a
material a recipe uses does need a rebuild.

Each world is a `WorldParams` resource (`DioramaParams`, `OverworldParams`) whose
`create_blueprint()` returns a `WorldBlueprint` that places the assets, builds the terrain and
hands over the water's flow map; `DioramaGenerator` builds any of them.

Placed assets are MultiMeshes per asset and 240-voxel tile (`asset_tile_size`). Near the camera
the full mesh shows and the half-resolution copy casts its shadow; beyond `lod_distance` (70 m,
in `WorldParams`) the copy replaces both. The cabin keeps its own full shadow
(`DioramaGenerator.OWN_SHADOW_ASSETS`), because its one-voxel window frames vanish in the copy.
Vertex colours carry only face shade × AO as grey (white for glowing and water faces), `UV.x`
the material's variation and `UV.y` its column in the season palette; `voxel.gdshader` gives
each cube its brightness from a hash of its cell. Only then can the mesher merge equal faces
(same material, same AO at all four corners) into rectangles. The colours come from the global
shader texture `voxel_palette` (`SeasonPalette`, 256 × 4, linear; rows spring, summer, autumn,
winter from `DefaultPalette.SEASONS`), set by `DioramaGenerator.apply_palette`; the shaders
blend two rows by the global `season`, and `snow_cover` whitens a share of the upward faces.
A loaded `.vxa` keeps its file-local ids, so its palette's `color_ids` name the world column.
`SeasonClock` in `overworld.tscn` (`year_seconds` 0 = frozen) sets both globals from
`SeasonState` and calls `DioramaGenerator.set_leafless`, which swaps every oak tile in all three
layers for its `oak_<n>_bare` twin (`SeasonalAssets`); a season change rebuilds nothing.
Materials marked `liquid` (`water`, `water_deep`) still cull their neighbours, as the water is
drawn opaque, but go into a third surface `water`, drawn by `voxel/shaders/water.gdshader` with the
flow map (RG direction, B speed, A foam). Wind is `wind_sway` in `voxel.gdshader` (metres at a
5 m crown, from `WorldParams.wind_sway`, 0 in the diorama); the cell hash reads the unswayed
position, and `DioramaGenerator.STILL_ASSETS` (the cabin) never sway. The overworld's map edge
hides behind dense `FogVolume` walls over a wide ground plane (`overworld_lighting.tscn`): mist
shows only on geometry, never on the plain background colour.

The terrain is meshed in 32³ chunks on worker threads, and each square region of
`terrain_region_chunks` × `terrain_region_chunks` chunks (8, i.e. 12.8 m, in `WorldParams`) over
the full height is joined into one mesh, so the overworld draws about 400 instead of 4200 calls.
Terrain region meshes are cached under `user://voxel_cache<suffix>/<params-hash>_<code-hash>/`, one root
per world type (no suffix for the diorama, `_overworld` for the overworld), because each root
keeps only its newest key; asset meshes
under `user://voxel_cache_assets/<hash>/`, their half-resolution copies under
`user://voxel_cache_assets_lod/<hash>/` (`~/.local/share/godot/app_userdata/voxel-playground/`).
The terrain key covers every parameter, the scripts in `voxel/` and `world/` recursively
(excluding `mesh_cache.gd`), and the asset key. The asset key covers the `.vxa` files, every
script under `voxel/`, the voxel size and the palette's names, variations and colour columns
(colours are looked up in the shader, so editing one needs no rebuild). An uncached build takes about 10 s for the diorama and
about 25 s for the overworld. Opening the project in
the editor also builds (the generator is `@tool`); every script it calls must be `@tool` too,
or it silently builds nothing.

Agents (`world/agents/`) never touch the scene tree per agent. A `Herd` keeps one species in
packed arrays; `AgentSimulation` steps it with `SpatialHash` separation, and `WalkMap`
(0.5 m cells, built from the blueprint and the placements) keeps it out of the river, the
buildings, tree trunks and the pen's fence. Sheep roam the pen's inside (`Herd.home`).
`AgentTiers` steps agents within 30 m of the camera's focus every physics frame, those
within 60 m every 15th, and parks the rest. Far villagers stand at their `NpcSchedule` stop.
Near ones walk the stops with `AStarGrid2D` (`NpcWalker`, `NpcDriver`) and work a few seconds
at each. `AgentDirector` in `overworld.tscn` owns them all; `world_view.gd` starts it after
the generator and feeds it the camera target. Agent scripts stay out of the terrain cache
key. Each species is drawn as one MultiMesh, allocated once; only `visible_instance_count`
moves. Sheep use `HerdView` with `voxel/shaders/creature.gdshader`. It swings every vertex
below `SheepRecipe.LEG_TOP` by the gait phase in `INSTANCE_CUSTOM`, and shares the cell hash
with `voxel.gdshader` through `voxel_common.gdshaderinc`. Villagers use `VillagerCrowd` with
`villager.gdshader`, which poses each vertex from a baked bone texture: the vertex's bone in
`UV.x`, one row of 3 × 4 matrices per frame. After changing a villager `.glb`, bake again and
commit the `.res` files:

```bash
<GODOT> --headless --path <PROJ> -s tools/assets/bake_villagers.gd
```

`docs/screenshots/` holds the accepted look; compare against it and `docs/references/`.

## Rules

- **`RefCounted` / `Resource` for logic and data**, `Node` only when the scene tree,
  `_process` or a transform is genuinely needed. Builders and the mesher are static
  functions on plain classes and never touch nodes.
- **Logging goes through `Log`** (`core/log.gd`): `Log.info(msg, "Generator")`, `Log.debug`,
  `Log.warn`, `Log.error`. Direct console output is restricted to `Log` itself;
  `tools/quality/check_gdscript.py` enforces this.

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

- **Trunk based.** Every commit goes straight to `main` in small focused steps. No feature
  branch, no pull request.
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
