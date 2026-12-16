class_name ExperimentFlags
extends RefCounted
## Command-line switches of the performance experiments. Each one changes behaviour only when it
## is given; an unknown value is logged and the default stays.

const SEAM_JOIN := &"join"
const SEAM_LOWER := &"lower"
const VEGETATION_TILES := &"tiles"
const VEGETATION_SHADOWS := &"shadows"

## `--seam=join` joins terrain rings exactly (the default); `lower` adds a dry cover that hangs one
## fine cell below the border. It only matters while `--terrain-rings` is above zero.
var seam_mode: StringName = SEAM_JOIN
## `--vegetation=tiles` narrows the tiles of large trees, `shadows` shortens the shadow range of
## bushes and large trees. Empty keeps the reference layout.
var vegetation: StringName = &""
## `--terrain-shadow=<metres>` overrides WorldParams.terrain_shadow_distance for measurements; negative keeps it.
var terrain_shadow := -1.0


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
		if group == VEGETATION_TILES or group == VEGETATION_SHADOWS:
			flags.vegetation = group
		else:
			Log.warn("ignoring --vegetation=%s (tiles or shadows)" % group, "ExperimentFlags")
	if options.has("terrain-shadow"):
		var metres := String(options["terrain-shadow"])
		if metres.is_valid_float() and float(metres) >= 0.0:
			flags.terrain_shadow = float(metres)
		else:
			Log.warn("ignoring --terrain-shadow=%s (metres, 0 or more)" % metres, "ExperimentFlags")
	return flags
