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
3. Plugin aktivieren: Project Settings → Plugins → „voxel_playground".
4. Native Library: Linux x86_64 (debug/release) ist enthalten
   (`voxel/native/bin/`). Windows/macOS: Libs aus dem Quell-Repo bauen und in dieselben
   Pfade legen. Ohne Library mesht der Mesher leer (einmaliger Fehler im Log).

Es sind **keine** `project.godot`-Änderungen nötig: Die Shader-Globals (`voxel_palette`,
`season`, `snow_cover`, `wind_strength`, `wetness`, `cloud_cover`, `cloud_noise`,
`weather_wind_offset`) registriert das Addon selbst (`ShaderGlobals.ensure()` aus
`WorldGenerator._ready()` und aus dem Editor-Plugin). Forward+ und Godot 4.8 sind
Voraussetzung.

## Schnellstart: eigene Map

1. Szene `res://addons/voxel_playground/scenes/voxel_world.tscn` in die eigene Main-Scene
   instanziieren.
2. Am `WorldGenerator` setzen:
   - `params`: eigene Resource, `class MyMapParams extends WorldParams` mit
     `world_size() -> int`, `create_blueprint() -> WorldBlueprint`, `cache_suffix() -> String`.
     Die Blueprint-Subklasse implementiert `place_assets()` / `place_assets_in()`,
     `build_terrain(grid, palette)`, `flow_map()`, `placeable_assets()`, `ground_height()`,
     `is_walkable_ground()`. Vertrag: Terrain hängt nie von den Placements ab.
   - `asset_folders`: Liste der Asset-Packs (siehe unten).
   - optional `palette_path`: eigene Palette (leer = `DefaultPalette`).
3. `run/main_scene` des Hosts auf die eigene Szene zeigen lassen.

## Asset-Packs (extern, aufteilbar)

- Jeder Pack ist ein Ordner mit `*.vxa`-Dateien plus optionalem Unterordner `lod/`
  (Half-Resolution-Kopien für ferne Tiles und Schatten).
- Mehrere Packs kombinieren: `asset_folders = ["res://assets/packs/forest", "res://assets/packs/village"]`.
  Namenskollision zwischen Packs: letzter Pack gewinnt, `VoxelLog.warn`.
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
| `voxel/` | Grid, Palette, Materialien, Formate (`.vxa`/`.gox`), Mesher (nativ), Hollower, Downsampler, Shader, `native/bin/` |
| `world/` | `generation` (Generator, Blaupausen, Params, Caches), `streaming`, `assets`, `agents` (Herden, NPC-Schedules, Crowds) |
| `scenes/` | `voxel_world.tscn` (fertige Welt-Szene), `shared/` (`WorldView`, `OrbitCamera`, `CliOptions`, `lighting.tscn`) |

Nicht enthalten: Assets/Rezepte, die Overworld-Demo, Wetter/Jahreszeiten, Perf-/Benchmark-Tools,
Tests, GUT. Die liegen im Quell-Repo (voxel-playground).

## Lizenz / Quelle

Quell-Repo: voxel-playground (privat). Host-Nutzung: Ordner kopieren, siehe oben.
