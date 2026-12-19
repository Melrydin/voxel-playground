# voxel-mesher — Voxel-Welt-Addon für Godot 4.8 (Forward+)

Das Addon erzeugt und rendert Voxel-Welten. Für eine eigene Karte lieferst du die
Kartengröße und den Terrain-Code. Modelle sind optional. Die mitgelieferte Szene
`scenes/voxel_world.tscn` verbindet Generator, Kamera und Licht.

**Voraussetzungen** sind Godot 4.8 mit Forward+ und die native Bibliothek. Für Linux
x86_64 liegen Debug- und Release-Bibliotheken bei.

## Was steckt im Addon?

| Pfad | Aufgabe |
|---|---|
| `voxel/data/` | Voxel-Gitter und Datenmodell für einzelne Assets |
| `voxel/formats/` | `.vxa` lesen und schreiben, `.gox` für Goxel schreiben |
| `voxel/materials/` | Materialdefinitionen, Standardpalette und saisonale Farben |
| `voxel/meshing/` | Sichtbare Flächen zusammenfassen, Mesh-Daten erzeugen, Modelle aushöhlen und verkleinern |
| `voxel/native_extension.gd`, `voxel/native/bin/` | Native C++-Bibliothek laden und verfügbare Methoden prüfen |
| `voxel/shaders/` | Voxel, Wasserströmung, Wind, Schnee, Nässe und globale Shader-Parameter |
| `world/assets/` | Asset-Packs laden, Platzierungen beschreiben und Modellgrößen berechnen |
| `world/generation/` | Kartenparameter, Blaupausen, Terrain, MultiMesh-Kacheln, LOD, Schatten, Mesh-Caches und Generierungsstatistik |
| `world/streaming/` | Regionen im Hintergrund vorbereiten, vorausladen und pro Frame mit begrenztem Aufwand einfügen |
| `scenes/` | Fertige Welt-Szene, Orbit-Kamera, Beleuchtung, Kameraparameter und Steuerung des Streamings |
| `plugin.cfg`, `plugin.gd`, `asset_export.gd` | Editor-Plugin, Shader-Registrierung und automatischer Export von Modellen und nativer Bibliothek |
| `core/log.gd`, `voxel/addon_paths.gd` | Protokollierung über `VoxelLog` und zentrale Addon-Pfade |

### Was bleibt im Playground?

- Die Overworld-Karte, ihre Platzierungsregeln, Wettersteuerung und Jahreszeitenuhr liegen in `demo/`.
- Schafe, Dorfbewohner, Tagesabläufe, Bewegung und Figuren-Shader liegen in `demo/world/agents/`.
  Die Addon-Szene enthält keinen `AgentDirector`. Die frühere Option `run_agents` entfällt.
- Modelle, Rezepte und gebackene Figuren liegen in `assets/`. Vorschau, Build-Werkzeuge,
  Performance-Messungen, Tests und C++-Quellen gehören ebenfalls zum Quellprojekt.

Die Demo bringt ihre eigene Palette, Vegetation, Modellgruppen und native
Terrainberechnung mit. Das separate Editor-Plugin `addons/overworld_export/` verpackt
die Terrainbibliothek der Demo. Für eigene Karten genügt `addons/voxel-mesher/`.

### Vorgaben pro Karte

Eine neue `WorldParams`-Unterklasse startet ohne Modellregeln. Die folgenden Felder
lassen sich im Inspektor oder im Skript der Karte setzen.

| Feld | Standard | Wirkung |
|---|---|---|
| `still_assets` | `[]` | Die genannten Modelle bleiben bei Wind unbewegt. |
| `full_shadow_assets` | `[]` | Für diese Modelle entfällt die LOD-Kopie. Das volle Mesh bleibt auch für Schatten und Fernansicht erhalten. |
| `leafless_variants` | `{}` | Ordnet Modellnamen ihre kahlen Varianten zu. `WorldGenerator.set_leafless(true)` aktiviert sie. |
| `initial_placement_size` | `0.0` | Seitenlänge des zentralen Platzierungsplans in Metern. Null erfasst die ganze Karte. Bei Streaming bleiben die einzelnen Regionen unabhängig davon erreichbar. |
| `palette_path` | leer | Verwendet die Standardpalette der Karte. Die Basisklasse liefert ein weißes Material namens `solid`. |

Für eine Palette aus Code überschreibst du `build_default_palette() -> VoxelPalette`.
Ein gültiger `palette_path` hat Vorrang. Beim Umstieg von der Playground-Version müssen
Karten mit deren Materialnamen eine passende Palette mitbringen.

## Installation im Host-Projekt

1. Diesen Ordner nach `res://addons/voxel-mesher/` kopieren (der Ordnername ist fest —
   die `preload`-Pfade sind literal).
2. Das Projekt im Editor öffnen und den ersten Scan abwarten. Alternativ einmal
   `godot --headless --path /pfad/zum/projekt --import` ausführen.
3. Plugin aktivieren: Project Settings → Plugins → „voxel-mesher" (schreibt
   `res://addons/voxel-mesher/plugin.cfg` in den `[editor_plugins]`-Block der
   `project.godot`, das geht auch von Hand).
4. Native Library: Linux x86_64 (debug/release) ist committed enthalten
   (`voxel/native/bin/voxel_native.gdextension.cfg` plus die beiden `.so`). Ohne Library
   mesht der Mesher leer (einmaliger Fehler im Log) — die Library ist Pflichtbestandteil
   des Addons. Für Windows und macOS fehlen noch die Bibliotheken und die zugehörigen
   Einträge im GDExtension-Descriptor.

Beim Update den bisherigen Addon-Ordner vollständig ersetzen. Die alte `.gdextension`
darf nicht zurückbleiben. Das Addon lädt die Bibliothek über `.gdextension.cfg`, um einen
Absturz beim ersten Import mit Godot 4.8 zu vermeiden.

### Native Library bauen (nur im Quell-Repo nötig)

SCons baut den Mesher aus `native/src/` und die Demo-Bibliothek aus `native/overworld/`
getrennt. Das Veröffentlichungsskript kopiert nur den Mesher mit dem Downsampler ins
Addon. Die Bibliothek für die Overworld landet in `demo/native/bin/`.

```sh
git submodule update --init native/godot-cpp
scons -C native platform=linux target=template_debug
scons -C native platform=linux target=template_release
tools/native/publish_bin.sh
```

Nach dem Bauen Godot neu starten. Bei geänderter Mesh-Ausgabe die Versionsnummer in
`VoxelMesherNative::version()` erhöhen, damit die Cache-Schlüssel wechseln.

## Shader-Parameter

Die Shader-Globals (`voxel_palette`,
`season`, `snow_cover`, `wind_strength`, `wetness`, `cloud_cover`, `cloud_noise`,
`weather_wind_offset`) registriert das Addon selbst — `ShaderGlobals.ensure()` in
`voxel/shaders/shader_globals.gd`, aufgerufen aus `WorldGenerator._ready()` und aus dem
Editor-Plugin. Deklariert der Host einzelne Namen doch selbst in einem `[shader_globals]`-
Block, werden diese übersprungen (erneutes Anlegen wäre ein Engine-Fehler). Forward+ und
Godot 4.8 sind Voraussetzung.

## Schnellstart: eigene Map

1. Eigene Main-Scene anlegen und darin `res://addons/voxel-mesher/scenes/voxel_world.tscn`
   instanziieren (Kamera, Licht, View und Generator sind verdrahtet).
2. Am Root der Instanz `params` setzen: eine eigene Resource,
   `class_name MyMapParams extends WorldParams`, mit `world_size() -> int` und `create_blueprint() -> WorldBlueprint`.
   `cache_suffix() -> String` ist optional.
   Die Blueprint-Subklasse implementiert mindestens `build_terrain(grid, palette)`; dazu
   optional `build_terrain_region()` für effizientes Streaming, `placeable_assets()`, `place_assets()` / `place_assets_in()`, `ground_height()`,
   `is_walkable_ground()`, `flow_map()`, `door_offset(asset)` und `path_points()` (ohne
   Überschreiben liefern sie nichts bzw. 0, `is_walkable_ground()` liefert `true`). Vertrag: Terrain hängt nie von den Placements ab.
3. Optional am selben Root: `asset_folders` (Asset-Packs, siehe unten).
   Eine eigene Palette setzt `palette_path` an der Params-Resource.
4. `run/main_scene` des Hosts auf die eigene Szene zeigen lassen.

Die Werte am Root erreichen den Generator nur zur Laufzeit; im Editor gibt es keine Vorschau.
Die Kamera startet in der Kartenmitte, `-- --target=<x>,<z>` (Meter) setzt sie woanders hin.

**Map-Code in einen eigenen Ordner legen.** Der Terrain-Cache-Key hasht das Params-Skript und
jedes `.gd` in dessen Ordnerbaum, damit Änderungen an der Map den Cache verwerfen. Liegt das
Skript direkt unter `res://`, wird jedes Skript des Projekts gehasht.

## Asset-Packs (extern, aufteilbar)

Ohne `asset_folders` lädt der Generator keine Modelle. Für eine reine Terrain-Karte
brauchst du keinen Asset-Ordner. Auch vorhandene Packs müssen explizit eingetragen werden.

- Jeder Pack ist ein Ordner mit `*.vxa`-Dateien plus optionalem Unterordner `lod/`
  (Half-Resolution-Kopien für ferne Tiles und Schatten; ein Pack ohne `lod/` ist erlaubt,
  dann zeigt das Addon auch in der Ferne das volle Mesh). Eine Kopie gilt nur für das Asset
  desselben Packs.
- Ein Generator liest eine Liste von Packs: `WorldGenerator.asset_folders =
  ["res://assets/packs/forest", "res://assets/packs/village"]`. Die Packs werden in
  Reihenfolge gelesen. Bei gleichen Namen gewinnt das erste erfolgreich geladene
  Modell. `VoxelLog` meldet die Kollision.
- `.vxa` speichert Materialien **per Name** — die Palette muss alle Namen kennen, die die
  Packs verwenden. Umgekehrt brechen Palette-Edits die Dateien nicht.
- Die Palette pro Welt: `WorldParams.palette_path` auf eine `VoxelPalette`-Resource (.tres)
  setzen. Generator und Streamer
  lösen sie über `WorldParams.palette()` auf und setzen die `voxel_palette`-Textur zur
  Laufzeit (`WorldMaterials.apply_palette`). Die Textur ist ein Shader-Global: Pro laufendem
  Spiel gilt **eine** Palette, die der zuletzt gebauten Welt.
  Terrain- und Asset-Cache-Keys decken die Palette ab (Variation ja, reine Farb-Edits nein —
  die liest der Shader zur Laufzeit).
- Mesh-Caches liegen unter `user://voxel_cache_asset_meshes*/` pro Host-Projekt
  (`app_userdata/<Projektname>`), ebenso der Terrain-Cache unter `user://voxel_cache/`.

## Export

Für Linux x86_64 das Plugin aktivieren und im Exportprofil alle Ressourcen exportieren.
Das Plugin exportiert den Descriptor und legt die passende Debug- oder Release-Library
neben die ausführbare Datei. Den gesamten Ausgabeordner weitergeben. Ein einzelnes PCK
enthält die native Library nicht.

Das Plugin packt alle `.vxa` unter `res://` einschließlich `lod/` ein, auch ungenutzte
Packs. Ein zusätzlicher Exportfilter ist überflüssig. Versteckte Ordner, Verzeichnislinks
und Ordner mit `.gdignore` werden übersprungen.
