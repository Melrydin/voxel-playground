class_name StartupOverrides
extends RefCounted
## Command-line overrides of the world's parameters, resolved in one step. The shared resource is
## copied at most once and never modified; an invalid value is logged and the default stays.

const MAX_TERRAIN_SHADOW := 10000.0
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
	_collect_terrain_shadow(source, options, changes)
	return changes


static func _map_size(options: Dictionary) -> int:
	return int(String(options.get("map-size", "0")))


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
		VoxelLog.warn("ignoring --terrain-shadow=%s (metres, 0 to 10000)" % text, CATEGORY)
	elif source != null:
		changes["terrain_shadow_distance"] = float(text)
