class_name ExperimentFlags
extends RefCounted
## Command-line switches of the performance experiments. Each one changes behaviour only when it
## is given; an unknown value is logged and the default stays.

const SEAM_JOIN := &"join"
const SEAM_LOWER := &"lower"

## `--seam=join` joins terrain rings exactly (the default); `lower` adds a dry cover that hangs one
## fine cell below the border. It only matters while `--terrain-rings` is above zero.
var seam_mode: StringName = SEAM_JOIN


static func parse(options: Dictionary) -> ExperimentFlags:
	var flags := ExperimentFlags.new()
	if options.has("seam"):
		var value := StringName(String(options["seam"]))
		if value == SEAM_JOIN or value == SEAM_LOWER:
			flags.seam_mode = value
		else:
			Log.warn("ignoring --seam=%s (join or lower)" % value, "ExperimentFlags")
	return flags
