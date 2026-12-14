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
`template_debug`. Release runs load `template_release`. Godot uses GDScript
when the matching library and descriptor are absent. Both live in
`native/bin/`, which is ignored by Git. These commands cover runs from the project
directory. To use the native backend in an exported build, configure the
export to ship the descriptor and shared library as loose files.

To require the extension in GUT, run the suite with `VOXEL_REQUIRE_NATIVE=1`.
The native tests compare the mesh arrays, Overworld voxel chunks and
half-resolution grids with their GDScript reference implementations. The asset
build tool downsamples natively when the extension is present, and the output
must stay byte-identical: rebuilding the assets must leave `assets/voxel/lod/`
unchanged in Git.

Bump `VoxelMesherNative::version()` when changing native output so both
the terrain and asset cache keys change.
