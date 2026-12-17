class_name StartupOverrides
extends RefCounted
## Command-line overrides of the world's parameters, resolved in one step. The shared resource is
## copied at most once and never modified; an invalid value is logged and the default stays.

const MAX_TERRAIN_SHADOW := 10000.0
const MAX_TERRAIN_RINGS := 5
const CATEGORY := "StartupOverrides"


static func resolve(source: WorldParams, options: Dictionary) -> WorldParams:
	var changes := _collect(source, options)
	if changes.is_empty():
		return source
	var params := source.duplicate() as WorldParams
	for property: String in changes:
		params.set(property, changes[property])
	return params


## True when `--map-size` asks for another size, which also centres the camera.
static func has_map_size(options: Dictionary) -> bool:
	return _map_size(options) > 0


static func _collect(source: WorldParams, options: Dictionary) -> Dictionary:
	var changes := {}
	if source is OverworldParams and _map_size(options) > 0:
		changes["map_size"] = _map_size(options)
	_collect_terrain_format(source, options, changes)
	_collect_chunk_padding(source, options, changes)
	_collect_terrain_rings(source, options, changes)
	_collect_terrain_shadow(source, options, changes)
	return changes


static func _map_size(options: Dictionary) -> int:
	return int(String(options.get("map-size", "0")))


## `--terrain-format=uv` brings back the UV stream of streamed terrain, `color8` is the default.
static func _collect_terrain_format(
	source: WorldParams, options: Dictionary, changes: Dictionary
) -> void:
	if not options.has("terrain-format"):
		return
	var format := String(options["terrain-format"])
	if not ["color8", "uv"].has(format) or source == null:
		Log.warn("ignoring --terrain-format=%s (color8 or uv)" % format, CATEGORY)
		return
	changes["terrain_color8"] = format == "color8"


## `--chunk-padding=native` pads chunks inside the native mesher, `script` keeps the GDScript padding.
static func _collect_chunk_padding(
	source: WorldParams, options: Dictionary, changes: Dictionary
) -> void:
	if not options.has("chunk-padding"):
		return
	var mode := String(options["chunk-padding"])
	if not ["native", "script"].has(mode):
		Log.warn("ignoring --chunk-padding=%s (native or script)" % mode, CATEGORY)
	elif source == null:
		Log.warn("ignoring --chunk-padding=%s (the world has no params)" % mode, CATEGORY)
	else:
		changes["native_padding"] = mode == "native"


## `--terrain-rings=<0..5>` selects the maximum detail-ring level; 0 keeps the regular streamer.
static func _collect_terrain_rings(
	source: WorldParams, options: Dictionary, changes: Dictionary
) -> void:
	if not options.has("terrain-rings"):
		return
	var value := String(options["terrain-rings"])
	if (
		not value.is_valid_int()
		or int(value) < 0
		or int(value) > MAX_TERRAIN_RINGS
		or source == null
	):
		Log.warn("ignoring --terrain-rings=%s (0 to 5)" % value, CATEGORY)
		return
	changes["terrain_rings"] = int(value)


## `--terrain-shadow=<metres>` overrides the terrain shadow distance. is_valid_float accepts "45e"
## and "1e999" (infinity), so the token is matched by hand.
static func _collect_terrain_shadow(
	source: WorldParams, options: Dictionary, changes: Dictionary
) -> void:
	if not options.has("terrain-shadow"):
		return
	var text := String(options["terrain-shadow"])
	var plain := RegEx.create_from_string("^[0-9]+(\\.[0-9]+)?$")
	if plain.search(text) == null or float(text) > MAX_TERRAIN_SHADOW:
		Log.warn("ignoring --terrain-shadow=%s (metres, 0 to 10000)" % text, CATEGORY)
	elif source != null:
		changes["terrain_shadow_distance"] = float(text)
