# voxel-playground

Experiment project: a voxel diorama in a Ghibli-like look, in Godot 4.8 (Forward+, GDScript,
statically typed). The world's layout follows `docs/references/ref1_insel.png`; its light, colours and
models follow the summer references `ref4_huette.png` to `ref8_nah.png`: a procedural terrain
with placed voxel assets (log cabin with hipped roof, pines, birches, round oaks, bushes). The factory hall from
Dungeon-Factory exists as an asset but is not placed.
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

Top-level folders are domains: `voxel/` (grid, palette, mesher with greedy face merging,
shader, hollower, downsampler, `.vxa` reader and writer, `.gox` writer), `world/` (terrain,
layout, placement, asset library, generator, cache), `assets/` (`recipes/` that build the voxel
assets, the built `voxel/*.vxa`, their half-resolution copies `voxel/lod/*.vxa` and
`gox/*.gox`, all committed), `scenes/` (one folder per scene: `main/`, `asset_preview/`, and `shared/` for lighting,
camera and command-line options), `core/` (`Log`),
`tests/` (mirrors the structure), `tools/`, `addons/` (GUT, git-ignored).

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
<GODOT> --path <PROJ> -- --screenshot=/abs/path.png [--yaw=20] [--pitch=-32] [--distance=30]
<GODOT> --path <PROJ> -- --fps-report=8 [camera options]   # vsync off, logs min/avg FPS
```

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
<GODOT> --path <PROJ> res://scenes/asset_preview/asset_preview.tscn -- --asset=<name> [--screenshot=/abs/path.png] [--yaw=..] [--pitch=..]
```

`.vxa` stores materials by name, so palette edits never break the files; adding or renaming a
material a recipe uses does need a rebuild.

Placed assets are MultiMeshes per asset and 240-voxel tile (`asset_tile_size`). Near the camera
the full mesh shows and the half-resolution copy casts its shadow; beyond `lod_distance` (112 m,
in `DioramaParams`) the copy replaces both. The cabin keeps its own full shadow
(`DioramaGenerator.OWN_SHADOW_ASSETS`), because its one-voxel window frames vanish in the copy.
Vertex colours carry the material colour with face shade and AO, `UV.x` the material's
variation; `voxel.gdshader` gives each cube its brightness from a hash of its cell. Only then
can the mesher merge equal faces (same material, same AO at all four corners) into rectangles.

Terrain meshes are cached under `user://voxel_cache/<params-hash>_<code-hash>/`, asset meshes
under `user://voxel_cache_assets/<hash>/`, their half-resolution copies under
`user://voxel_cache_assets_lod/<hash>/` (`~/.local/share/godot/app_userdata/voxel-playground/`).
The terrain key covers every parameter, every script in `DioramaGenerator.CODE_FOLDERS`
(`voxel/`, `world/`) and the asset key; the asset key covers the `.vxa` files, every script in `voxel/`, the
voxel size and the palette colours. An uncached build takes about 10 s. Opening the project in
the editor also builds (the generator is `@tool`); every script it calls must be `@tool` too,
or it silently builds nothing.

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
