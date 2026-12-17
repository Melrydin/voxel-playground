class_name ExperimentFlags
extends RefCounted
## Command-line switches of the performance experiments. Each one changes behaviour only when it
## is given; an unknown value is logged and the default stays.

const RETIRED := {
	"seam": "--seam=lower brought no visible gain; terrain rings always join exactly",
	"region-merge": "the region merge trial was dropped",
	"particles": "the precipitation capacity trial was dropped",
}
const MAX_TERRAIN_SHADOW := 10000.0
const VEGETATION_SHADOWS := &"shadows"
const VEGETATION_FOREST := &"forest"

## `--vegetation=shadows` shortens the shadow range of bushes and large trees. Empty keeps the
## reference layout. `forest` is a separate trial with the reference shadow settings.
var vegetation: StringName = &""
## `--terrain-shadow=<metres>` overrides WorldParams.terrain_shadow_distance for measurements;
## negative keeps it. Only a plain decimal up to MAX_TERRAIN_SHADOW counts.
var terrain_shadow := -1.0


static func parse(options: Dictionary) -> ExperimentFlags:
	var flags := ExperimentFlags.new()
	_warn_retired(options)
	if options.has("vegetation"):
		var group := StringName(String(options["vegetation"]))
		if group == VEGETATION_SHADOWS or group == VEGETATION_FOREST:
			flags.vegetation = group
		else:
			Log.warn("ignoring --vegetation=%s (shadows or forest)" % group, "ExperimentFlags")
	if options.has("terrain-shadow"):
		_parse_terrain_shadow(flags, String(options["terrain-shadow"]))
	return flags


static func _warn_retired(options: Dictionary) -> void:
	for key: String in RETIRED:
		if options.has(key):
			Log.warn("ignoring --%s=%s (%s)" % [key, options[key], RETIRED[key]], "ExperimentFlags")


## is_valid_float accepts "45e" and "1e999" (infinity), so the token is matched by hand.
static func _parse_terrain_shadow(flags: ExperimentFlags, text: String) -> void:
	var plain := RegEx.create_from_string("^[0-9]+(\\.[0-9]+)?$")
	if plain.search(text) != null and float(text) <= MAX_TERRAIN_SHADOW:
		flags.terrain_shadow = float(text)
	else:
		Log.warn("ignoring --terrain-shadow=%s (metres, 0 to 10000)" % text, "ExperimentFlags")


## `--chunk-padding=native` pads chunks inside the native mesher, `script` keeps the GDScript
## padding. The generator's parameters are copied first, so the shared resource stays untouched.
static func apply_chunk_padding(options: Dictionary, generator: WorldGenerator) -> void:
	if not options.has("chunk-padding"):
		return
	var mode := String(options["chunk-padding"])
	if not ["native", "script"].has(mode):
		Log.warn("ignoring --chunk-padding=%s (native or script)" % mode, "ExperimentFlags")
		return
	if generator.params == null:
		Log.warn(
			"ignoring --chunk-padding=%s (the generator has no params)" % mode, "ExperimentFlags"
		)
		return
	var params := generator.params.duplicate() as WorldParams
	params.native_padding = mode == "native"
	generator.params = params
