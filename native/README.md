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

Open the editor once after building so Godot discovers the extension. For a
headless scan, run `godot --headless --path /path/to/voxel-playground --editor --quit`.
The libraries and their descriptor live together in `native/bin/`.
