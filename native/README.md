# Native voxel mesher

The godot-cpp submodule pins commit `7d69bf214ce5f4bd2a75ce9047f606bdd536e679`.
SCons selects its Godot 4.8 API.

Run these commands from the project root on Linux x86-64.

```sh
git submodule update --init native/godot-cpp
pipx install scons
scons -C native platform=linux target=template_debug
scons -C native platform=linux target=template_release
```

Start or restart Godot after building. The editor and debug runs load
`template_debug`. Release runs load `template_release`. Meshing, Overworld column generation and
downsampling require the matching library and descriptor. SCons writes both into
`native/bin/`, which is ignored by Git; `tools/native/publish_bin.sh` then copies them into
`addons/voxel-mesher/voxel/native/bin/`, where the descriptor and libraries are committed
and ship with the addon. NativeExtension loads the `.gdextension.cfg` explicitly because
Godot 4.8 can crash on shutdown when a fresh scan discovers a `.gdextension`. The plugin
exports the descriptor and copies the Linux x86_64 library beside the executable.
Run `GODOT=/path/to/godot tools/native/test_fresh_import.sh` to test a clean host.

To require the extension in GUT, run the suite with `VOXEL_REQUIRE_NATIVE=1`.
The native tests cover mesh arrays, Overworld voxel chunks and half-resolution
grids. The asset build tool downsamples natively, and the output
must stay byte-identical: rebuilding the assets must leave `assets/voxel/lod/`
unchanged in Git.

Bump `VoxelMesherNative::version()` when changing native output so both
the terrain and asset cache keys change.
