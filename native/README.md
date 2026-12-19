# Native voxel mesher

The godot-cpp submodule pins commit `7d69bf214ce5f4bd2a75ce9047f606bdd536e679`.
SCons selects its Godot 4.8 API.

Run these commands from the project root on Linux x86-64.

```sh
git submodule update --init native/godot-cpp
pipx install scons
scons -C native platform=linux target=template_debug
scons -C native platform=linux target=template_release
tools/native/publish_bin.sh
```

Restart Godot after publishing. SCons builds two separate libraries in `native/bin/`.
The editor and debug builds load `template_debug`. Release builds load `template_release`.

| Source | Published binaries | Contents | Export plugin |
|---|---|---|---|
| `native/src/` | `addons/voxel-mesher/voxel/native/bin/` | Meshing and downsampling | `voxel-mesher` |
| `native/overworld/` | `demo/native/bin/` | Overworld terrain columns | `overworld_export` |

Both loaders read their `.gdextension.cfg` explicitly because
Godot 4.8 can crash on shutdown when a fresh scan discovers a `.gdextension`. Each plugin
exports its descriptor and copies its Linux x86_64 library beside the executable.
Run `GODOT=/path/to/godot tools/native/test_fresh_import.sh` to test a clean host.

To require the extension in GUT, run the suite with `VOXEL_REQUIRE_NATIVE=1`.
The native tests cover mesh arrays, Overworld voxel chunks and half-resolution
grids. The asset build tool downsamples natively, and the output
must stay byte-identical: rebuilding the assets must leave `assets/voxel/lod/`
unchanged in Git.

Bump `VoxelMesherNative::version()` when changing native output so both
the terrain and asset cache keys change.
