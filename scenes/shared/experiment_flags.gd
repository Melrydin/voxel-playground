class_name ExperimentFlags
extends RefCounted
## Command-line switches of the performance experiments. Each one changes behaviour only when it
## is given; an unknown value is logged and the default stays.

const SEAM_JOIN := &"join"
const SEAM_LOWER := &"lower"
const MAX_TERRAIN_SHADOW := 10000.0
const VEGETATION_SHADOWS := &"shadows"
const PARTICLES_LOW := &"low"

## `--seam=join` joins terrain rings exactly (the default); `lower` adds a dry cover that hangs one
## fine cell below the border. It only matters while `--terrain-rings` is above zero.
var seam_mode: StringName = SEAM_JOIN
## `--vegetation=shadows` shortens the shadow range of bushes and large trees. Empty keeps the
## reference layout. (A `tiles` variant lost its paired measurements and is gone.)
var vegetation: StringName = &""
## `--terrain-shadow=<metres>` overrides WorldParams.terrain_shadow_distance for measurements;
## negative keeps it. Only a plain decimal up to MAX_TERRAIN_SHADOW counts.
var terrain_shadow := -1.0
## `--particles=low` halves the rain and snow capacity (see WeatherController.particle_capacity).
var low_particles := false


static func parse(options: Dictionary) -> ExperimentFlags:
	var flags := ExperimentFlags.new()
	if options.has("seam"):
		var value := StringName(String(options["seam"]))
		if value == SEAM_JOIN or value == SEAM_LOWER:
			flags.seam_mode = value
		else:
			Log.warn("ignoring --seam=%s (join or lower)" % value, "ExperimentFlags")
	if options.has("vegetation"):
		var group := StringName(String(options["vegetation"]))
		if group == VEGETATION_SHADOWS:
			flags.vegetation = group
		else:
			Log.warn("ignoring --vegetation=%s (shadows)" % group, "ExperimentFlags")
	if options.has("terrain-shadow"):
		_parse_terrain_shadow(flags, String(options["terrain-shadow"]))
	if options.has("particles"):
		var mode := StringName(String(options["particles"]))
		if mode == PARTICLES_LOW:
			flags.low_particles = true
		else:
			Log.warn("ignoring --particles=%s (low)" % mode, "ExperimentFlags")
	return flags


## is_valid_float accepts "45e" and "1e999" (infinity), so the token is matched by hand.
static func _parse_terrain_shadow(flags: ExperimentFlags, text: String) -> void:
	var plain := RegEx.create_from_string("^[0-9]+(\\.[0-9]+)?$")
	if plain.search(text) != null and float(text) <= MAX_TERRAIN_SHADOW:
		flags.terrain_shadow = float(text)
	else:
		Log.warn("ignoring --terrain-shadow=%s (metres, 0 to 10000)" % text, "ExperimentFlags")
