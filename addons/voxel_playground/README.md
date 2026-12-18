# voxel_playground — Voxel-Welt-Addon für Godot 4.8 (Forward+)

Prozedurale Voxel-Welten in Godot 4.8: Terrain als Region-Meshes aus einem Voxel-Grid,
platzierte Voxel-Assets (`.vxa`) als MultiMesh-Instanzen mit LOD, greedy Face-Merging im
nativen C++-Mesher, gestreamte Welten ab `WorldParams.streaming`, Wind-Sway, Agenten
(Schafe, Dorfbewohner mit Tagesablauf) als Crowd-MultiMeshes.

Das Addon ist **minimal**: Engine + View + Plugin + native Library. Assets, die
Overworld-Demo, Wetter/Jahreszeiten, Perf-Tools, Build-Tools und Tests liegen nicht im
Addon, sondern im Quell-Repo des Playgrounds.

## Installation im Host-Projekt

1. Diesen Ordner nach `res://addons/voxel_playground/` kopieren (der Ordnername ist fest —
   die `preload`-Pfade sind literal).
2. Editor neu starten und einmalig `--headless --editor --quit` ausführen, damit die
   `class_name`s gescannt werden (sonst: „Identifier not declared").
3. Plugin aktivieren: Project Settings → Plugins → „voxel_playground" (schreibt
   `res://addons/voxel_playground/plugin.cfg` in den `[editor_plugins]`-Block der
   `project.godot`, das geht auch von Hand).
4. Native Library: Linux x86_64 (debug/release) ist committed enthalten
   (`voxel/native/bin/voxel_native.gdextension.cfg` plus die beiden `.so`). Ohne Library
   mesht der Mesher leer (einmaliger Fehler im Log) — die Library ist Pflichtbestandteil
   des Addons. Windows/macOS: TODO, sobald das Distributionsziel feststeht die `.dll`/`.dylib`
   in derselben `bin/`-Ebene legen und als weitere `[libraries]`-Einträge in die cfg eintragen
   (`NativeExtension.has_binary()` prüft dann pro Plattform).

### Native Library bauen (nur im Quell-Repo nötig)

Die C++-Quellen liegen im Quell-Repo unter `native/` (godot-cpp-Submodul, `SConstruct`) und
bauen per SCons in das git-ignored `native/bin/`. Danach veröffentlicht
`tools/native/publish_bin.sh` cfg + Libraries nach
`addons/voxel_playground/voxel/native/bin/` — dort liegen sie committed und shippen mit dem
Addon:

```sh
git submodule update --init native/godot-cpp
scons -C native platform=linux target=template_debug
scons -C native platform=template_release
tools/native/publish_bin.sh
```

Nach einem Rebuild Godot neu starten; `VoxelMesherNative::version()` bei geänderter Ausgabe
bumpen, damit die Cache-Keys wechseln.

Es sind **keine** `project.godot`-Änderungen nötig: Die Shader-Globals (`voxel_palette`,
`season`, `snow_cover`, `wind_strength`, `wetness`, `cloud_cover`, `cloud_noise`,
`weather_wind_offset`) registriert das Addon selbst — `ShaderGlobals.ensure()` in
`voxel/shaders/shader_globals.gd`, aufgerufen aus `WorldGenerator._ready()` und aus dem
Editor-Plugin. Deklariert der Host einzelne Namen doch selbst in einem `[shader_globals]`-
Block, werden diese übersprungen (erneutes Anlegen wäre ein Engine-Fehler). Forward+ und
Godot 4.8 sind Voraussetzung.

## Schnellstart: eigene Map

1. Eigene Main-Scene anlegen, ein `WorldView` (Node3D) als Root mit:
   - Kind `Camera` vom Typ `OrbitCamera`,
   - Kind `WorldGenerator` (daran `params` setzen, s. u.),
   - optional Kind `AgentDirector` (für Agenten; braucht `door_offset()`/`path_points()`),
   - Beleuchtung über `scenes/shared/lighting.tscn`.
2. `params`: eigene Resource, `class MyMapParams extends WorldParams` mit
   `world_size() -> int`, `create_blueprint() -> WorldBlueprint` und `cache_suffix() -> String`.
   Die Blueprint-Subklasse implementiert mindestens `build_terrain(grid, palette)`; dazu
   optional `placeable_assets()`, `place_assets()` / `place_assets_in()`, `ground_height()`,
   `is_walkable_ground()`, `flow_map()`, `door_offset(asset)`, `path_points()` (die letzten
   drei defaulten leer bzw. null). Vertrag: Terrain hängt nie von den Placements ab.
   Die Palette ist `DefaultPalette` — die Materialien der Asset-Packs müssen deren Namen kennen.
3. Am `WorldGenerator` optional `asset_folder` (ein Asset-Pack, siehe unten) und `use_cache`.
4. `run/main_scene` des Hosts auf die eigene Szene zeigen lassen.

## Asset-Packs (extern, aufteilbar)

- Jeder Pack ist ein Ordner mit `*.vxa`-Dateien plus optionalem Unterordner `lod/`
  (Half-Resolution-Kopien für ferne Tiles und Schatten).
- Ein Generator liest genau einen Pack (`asset_folder`); für mehrere Packs kommen die
  `.vxa`-Dateien in einen gemeinsamen Ordner. Namenskollision: letzter Pack gewinnt,
  `VoxelLog.warn`.
- `.vxa` speichert Materialien **per Name** — die Palette (`palette_path` bzw. Default)
  muss alle Namen kennen, die die Packs verwenden. Umgekehrt brechen Palette-Edits die
  Dateien nicht.
- Mesh-Caches liegen unter `user://voxel_cache_asset_meshes*/` pro Host-Projekt
  (`app_userdata/<Projektname>`), ebenso der Terrain-Cache unter `user://voxel_cache/`.

## Inhalt des Addons

| Pfad | Inhalt |
|---|---|
| `plugin.cfg` / `plugin.gd` | Editor-Plugin (registriert Shader-Globals im Editor) |
| `core/log.gd` | `VoxelLog` — leveled Logger (`VoxelLog.info(msg, "Kategorie")`) |
| `voxel/` | Grid, Palette, Materialien, Formate (`.vxa`/`.gox`), Mesher (nativ), Hollower, Downsampler, Shader inkl. `shaders/shader_globals.gd`, `native/bin/` |
| `world/` | `generation` (Generator, Blaupausen, Params, Caches), `streaming`, `assets`, `agents` (Herden, NPC-Schedules, Crowds) |
| `scenes/` | `shared/` (`WorldView`, `OrbitCamera`, `CliOptions`, `lighting.tscn`) |

Nicht enthalten: Assets/Rezepte, die Overworld-Demo, Wetter/Jahreszeiten, Perf-/Benchmark-Tools,
Tests, GUT. Die liegen im Quell-Repo (voxel-playground).

## Lizenz / Quelle

Quell-Repo: voxel-playground (privat). Host-Nutzung: Ordner kopieren, siehe oben.
