# voxel-mesher — Voxel worlds for Godot 4.8 (Forward+)

This add-on generates and renders voxel worlds. To create a map, provide its size and
the code that builds its terrain. Models are optional. The included scene
`scenes/voxel_world.tscn` connects the generator, camera and lighting.

**Requirements** include Godot 4.8 with Forward+ and the native library. The add-on
ships with debug and release builds for Linux x86_64.

## What's in the add-on?

| Path | Purpose |
|---|---|
| `voxel/data/` | Voxel grid and data model for individual assets |
| `voxel/formats/` | Read and write `.vxa` files and write `.gox` files for Goxel |
| `voxel/materials/` | Material definitions, default palette and seasonal colors |
| `voxel/meshing/` | Merge visible faces, generate mesh data, hollow out models and downsample them |
| `voxel/native_extension.gd`, `voxel/native/bin/` | Load the native C++ library and check which methods are available |
| `voxel/shaders/` | Voxel rendering, water flow, wind, snow, wetness and global shader parameters |
| `world/assets/` | Load asset packs, describe placements and calculate model dimensions |
| `world/generation/` | Map parameters, blueprints, terrain, MultiMesh tiles, LOD, shadows, mesh caches and generation statistics |
| `world/streaming/` | Prepare regions in the background, preload them and add them to the scene within a per-frame budget |
| `scenes/` | Ready-to-use world scene, orbit camera, lighting, camera settings and streaming controls |
| `plugin.cfg`, `plugin.gd`, `asset_export.gd` | Editor plugin, shader registration and automatic export of models and the native library |
| `core/log.gd`, `voxel/addon_paths.gd` | Logging through `VoxelLog` and shared add-on paths |

### What stays in the playground?

- `demo/` contains the Overworld map, placement rules, weather controller and season clock.
- `demo/world/agents/` contains sheep, villagers, daily routines, movement and character shaders.
  The add-on scene has no `AgentDirector`. The `run_agents` option has been removed.
- `assets/` contains models, recipes and baked characters. The asset preview, build tools,
  performance benchmarks, tests and C++ sources also stay in the source project.

The demo provides its own palette, vegetation, model groups and native terrain generation.
A separate editor plugin in `addons/overworld_export/` packages the demo's terrain library.
For your own maps, you only need `addons/voxel-mesher/`.

### Map defaults

A new `WorldParams` subclass starts without any model-specific rules. You can set the
following fields in the Inspector or in your map script.

| Field | Default | Effect |
|---|---|---|
| `still_assets` | `[]` | Listed models stay still in the wind. |
| `full_shadow_assets` | `[]` | Listed models skip the LOD copy and use the full mesh for shadows and distant views. |
| `leafless_variants` | `{}` | Maps model names to their leafless variants. Call `WorldGenerator.set_leafless(true)` to activate them. |
| `initial_placement_size` | `0.0` | Side length in meters of the initial placement area centered on the map. Zero covers the entire map. Streaming can still reach every region regardless of this setting. |
| `palette_path` | empty | Uses the map's default palette. The base class provides one white material named `solid`. |

To define a palette in code, override `build_default_palette() -> VoxelPalette`.
A valid `palette_path` takes precedence. If you're migrating a map that uses material
names from the playground, supply a palette that defines those names.

## Install in a host project

1. Copy this folder to `res://addons/voxel-mesher/`. Keep the folder name unchanged
   because the `preload` paths are hardcoded.
2. Open the project in the editor and wait for the initial scan to finish. Alternatively,
   run `godot --headless --path /path/to/project --import` once.
3. Enable **voxel-mesher** under **Project Settings → Plugins**. This adds
   `res://addons/voxel-mesher/plugin.cfg` to the `[editor_plugins]` section of
   `project.godot`. You can also add it manually.
4. Check that the native library is present. The repository includes
   `voxel/native/bin/voxel_native.gdextension.cfg` and both `.so` files for Linux x86_64
   (debug and release). Without the library, the mesher logs an error once and returns
   empty meshes. Windows and macOS still need binaries and matching entries in the
   GDExtension descriptor.

When updating, replace the entire add-on folder. Remove any leftover `.gdextension`
file. The add-on loads the library through `.gdextension.cfg` to avoid a crash during
the first import in Godot 4.8.

### Build the native library (source repository only)

SCons builds the mesher from `native/src/` and the demo library from `native/overworld/`
separately. The publish script copies only the mesher and downsampler into the add-on.
It places the Overworld library in `demo/native/bin/`.

```sh
git submodule update --init native/godot-cpp
scons -C native platform=linux target=template_debug
scons -C native platform=linux target=template_release
tools/native/publish_bin.sh
```

Restart Godot after building. If the mesh output changes, bump the version number
in `VoxelMesherNative::version()` to invalidate the cache keys.

## Shader parameters

The add-on registers eight global shader parameters automatically (`voxel_palette`,
`season`, `snow_cover`, `wind_strength`, `wetness`, `cloud_cover`, `cloud_noise` and
`weather_wind_offset`). Both `WorldGenerator._ready()` and the editor plugin call
`ShaderGlobals.ensure()` in `voxel/shaders/shader_globals.gd`. It skips any names
the host already declares in its `[shader_globals]` section because registering a
name twice causes an engine error. This requires Godot 4.8 with Forward+.

## Create your first map

1. Create a main scene and instantiate `res://addons/voxel-mesher/scenes/voxel_world.tscn`
   in it. The camera, lighting, view and generator are already connected.
2. Assign a custom resource to `params` on the instance root. Define it with
   `class_name MyMapParams extends WorldParams` and implement `world_size() -> int`
   and `create_blueprint() -> WorldBlueprint`. You can also override `cache_suffix() -> String`.

   Your blueprint subclass must implement `build_terrain(grid, palette)`.
   **Terrain generation must be independent of asset placements.** For efficient
   streaming, implement `build_terrain_region()`. Other optional methods include
   `placeable_assets()`, `place_assets()`, `place_assets_in()`, `ground_height()`,
   `is_walkable_ground()`, `flow_map()`, `door_offset(asset)` and `path_points()`.
   The defaults return empty results or zero, except for `is_walkable_ground()`,
   which returns `true`.
3. Optionally, set `asset_folders` on the same root to load asset packs (see below).
   For a custom palette, set `palette_path` on the parameters resource.
4. Set the host project's `run/main_scene` to your main scene.

The root passes these settings to the generator at runtime, so the editor shows no
preview. The camera starts at the center of the map. Pass `-- --target=<x>,<z>` to
choose a different target in meters.

**Keep map code in its own folder.** The terrain cache key includes a hash of the
parameters script and every `.gd` file in its directory tree so that map changes
invalidate the cache. Placing the script directly under `res://` causes every script
in the project to be hashed.

## Asset packs

The generator loads models only from packs listed in `asset_folders`. Register each
pack explicitly, even if it already exists in the project. Terrain-only maps need
no asset folder.

- Each pack is a folder of `*.vxa` files. An optional `lod/` subfolder holds
  half-resolution copies for distant tiles and shadows. Each copy applies only to
  the matching asset in the same pack. Without `lod/`, the add-on uses the full
  mesh even at a distance.
- A generator can load several packs in order, for example
  `WorldGenerator.asset_folders = ["res://assets/packs/forest", "res://assets/packs/village"]`.
  If names collide, the first model that loads successfully wins. `VoxelLog` reports
  the collision.
- The `.vxa` format stores materials **by name**. The palette must define all names
  used by the packs. Changing palette values leaves the files valid.
- To set a world's palette, point `WorldParams.palette_path` to a `VoxelPalette`
  resource (.tres). The generator and streamer resolve it through `WorldParams.palette()`
  and call `WorldMaterials.apply_palette` to set the `voxel_palette` texture at runtime.
  This texture is a global shader parameter, so the running game uses **one palette**
  shared by all worlds. The most recently built world sets it. Terrain and asset
  cache keys include material variation but exclude color-only changes because the
  shader reads colors at runtime.
- Each host project has its own data directory (`app_userdata/<project_name>`).
  Asset mesh caches live under `user://voxel_cache_asset_meshes*/` and the terrain
  cache under `user://voxel_cache/`.

## Export

For Linux x86_64, enable the plugin and select all resources in the export preset.
The plugin exports the descriptor and places the matching debug or release library
beside the executable. **Distribute the entire output folder.** The PCK alone
doesn't contain the native library.

The plugin packages all `.vxa` files under `res://`, including `lod/` folders and
unused packs. No extra export filter is needed. It skips hidden folders, symbolic
links to directories and folders containing `.gdignore`.
