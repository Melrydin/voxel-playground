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
   (`voxel/native/bin/voxel_native.gdextension` plus die beiden `.so`). Ohne Library
   mesht der Mesher leer (einmaliger Fehler im Log) — die Library ist Pflichtbestandteil
   des Addons. Für Windows und macOS fehlen noch die Bibliotheken und die zugehörigen
   Einträge im GDExtension-Descriptor. Godot kann dort bereits beim Import Ladefehler melden.

### Native Library bauen (nur im Quell-Repo nötig)

Die C++-Quellen liegen im Quell-Repo unter `native/` (godot-cpp-Submodul, `SConstruct`) und
bauen per SCons in das git-ignored `native/bin/`. Danach veröffentlicht
`tools/native/publish_bin.sh` Descriptor + Libraries nach
`addons/voxel_playground/voxel/native/bin/` — dort liegen sie committed und shippen mit dem
Addon:

```sh
git submodule update --init native/godot-cpp
scons -C native platform=linux target=template_debug
scons -C native platform=linux target=template_release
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

1. Eigene Main-Scene anlegen und darin `res://addons/voxel_playground/scenes/voxel_world.tscn`
   instanziieren (Kamera, Licht, View, Generator und AgentDirector sind verdrahtet).
2. Am Root der Instanz `params` setzen: eine eigene Resource,
   `class_name MyMapParams extends WorldParams`, mit `world_size() -> int`,
   `create_blueprint() -> WorldBlueprint` und `cache_suffix() -> String`.
   Die Blueprint-Subklasse implementiert mindestens `build_terrain(grid, palette)`; dazu
   optional `placeable_assets()`, `place_assets()` / `place_assets_in()`, `ground_height()`,
   `is_walkable_ground()`, `flow_map()`, `door_offset(asset)` und `path_points()` (ohne
   Überschreiben liefern sie nichts bzw. 0, `is_walkable_ground()` liefert `true`). Vertrag: Terrain hängt nie von den Placements ab.
3. Optional am selben Root: `asset_folders` (Asset-Packs, siehe unten) und `run_agents`.
   Eine eigene Palette setzt `palette_path` an der Params-Resource.
4. `run/main_scene` des Hosts auf die eigene Szene zeigen lassen.

Die Werte am Root erreichen den Generator nur zur Laufzeit; im Editor gibt es keine Vorschau.
Die Kamera startet in der Kartenmitte, `-- --target=<x>,<z>` (Meter) setzt sie woanders hin.

**Map-Code in einen eigenen Ordner legen.** Der Terrain-Cache-Key hasht das Params-Skript und
jedes `.gd` in dessen Ordnerbaum, damit Änderungen an der Map den Cache verwerfen. Liegt das
Skript direkt unter `res://`, wird jedes Skript des Projekts gehasht.

**`run_agents`** braucht zusätzlich: `sheep.vxa` (mit `lod/`-Kopie) in einem Pack und die
gebackenen Dorfbewohner unter `res://assets/characters/baked/`. Beides liegt nicht im Addon;
ohne diese Dateien bricht der Start der Agenten mit Fehlern ab.

## Asset-Packs (extern, aufteilbar)

- Jeder Pack ist ein Ordner mit `*.vxa`-Dateien plus optionalem Unterordner `lod/`
  (Half-Resolution-Kopien für ferne Tiles und Schatten; ein Pack ohne `lod/` ist erlaubt,
  dann zeigt das Addon auch in der Ferne das volle Mesh). Eine Kopie gilt nur für das Asset
  desselben Packs.
- Ein Generator liest eine Liste von Packs: `WorldGenerator.asset_folders =
  ["res://assets/packs/forest", "res://assets/packs/village"]`. Die Packs werden in
  Reihenfolge gemergt; Namenskollision: der **erste** Pack gewinnt, `VoxelLog.warn`.
  Pro Asset liegt der Mesh-Cache unter dem eigenen Root (`user://voxel_cache_asset_meshes/
  <asset>/<key>/`), also kollidieren zwei Packs mit gleichem Namen nicht im Cache.
- `.vxa` speichert Materialien **per Name** — die Palette muss alle Namen kennen, die die
  Packs verwenden. Umgekehrt brechen Palette-Edits die Dateien nicht.
- Die Palette pro Welt: `WorldParams.palette_path` auf eine `VoxelPalette`-Resource (.tres)
  setzen; leer (Default) baut das Addon `DefaultPalette.build()`. Generator und Streamer
  lösen sie über `WorldParams.palette()` auf und setzen die `voxel_palette`-Textur zur
  Laufzeit (`WorldMaterials.apply_palette`). Die Textur ist ein Shader-Global: Pro laufendem
  Spiel gilt **eine** Palette, die der zuletzt gebauten Welt.
  Terrain- und Asset-Cache-Keys decken die Palette ab (Variation ja, reine Farb-Edits nein —
  die liest der Shader zur Laufzeit).
- Mesh-Caches liegen unter `user://voxel_cache_asset_meshes*/` pro Host-Projekt
  (`app_userdata/<Projektname>`), ebenso der Terrain-Cache unter `user://voxel_cache/`.

## Export

Für Linux x86_64 das Plugin aktivieren und im Exportprofil alle Ressourcen exportieren.
Godot lädt die `.gdextension` automatisch und legt die passende Debug- oder Release-Library
neben die ausführbare Datei. Den gesamten Ausgabeordner weitergeben. Ein einzelnes PCK
enthält die native Library nicht.

Das Plugin packt alle `.vxa` unter `res://` einschließlich `lod/` ein, auch ungenutzte
Packs. Ein zusätzlicher Exportfilter ist überflüssig. Versteckte Ordner, Verzeichnislinks
und Ordner mit `.gdignore` werden übersprungen.

## Inhalt des Addons

| Pfad | Inhalt |
|---|---|
| `plugin.cfg` / `plugin.gd` | Editor-Plugin (registriert Shader-Globals und exportiert Voxel-Assets) |
| `core/log.gd` | `VoxelLog` — leveled Logger (`VoxelLog.info(msg, "Kategorie")`) |
| `voxel/` | Grid, Palette, Materialien, Formate (`.vxa`/`.gox`), Mesher (nativ), Hollower, Downsampler, Shader inkl. `shaders/shader_globals.gd`, `native/bin/` |
| `world/` | `generation` (Generator, Blaupausen, Params, Caches), `streaming`, `assets`, `agents` (Herden, NPC-Schedules, Crowds) |
| `scenes/` | `voxel_world.tscn` / `voxel_world.gd` (fertige Welt-Szene), `shared/` (`WorldView`, `OrbitCamera`, `CliOptions`, `lighting.tscn`) |

Nicht enthalten: Assets/Rezepte, die Overworld-Demo, Wetter/Jahreszeiten, Perf-/Benchmark-Tools,
Tests, GUT. Die liegen im Quell-Repo (voxel-playground).

## Lizenz / Quelle

Quell-Repo: voxel-playground (privat). Host-Nutzung: Ordner kopieren, siehe oben.
