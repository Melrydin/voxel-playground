class_name ExperimentFlags
extends RefCounted
## Command-line switches of the performance experiments that act outside the world's parameters
## (see StartupOverrides for those). Each one changes behaviour only when it is given; an unknown
## value is logged and the default stays.

const RETIRED := {
	"seam": "--seam=lower brought no visible gain; terrain rings always join exactly",
	"region-merge": "the region merge trial was dropped",
	"particles": "the precipitation capacity trial was dropped",
	"face-cull":
	"the face-direction trial was dropped; directions_by_surface stays in the perf metrics",
}
const VEGETATION_SHADOWS := &"shadows"
const VEGETATION_FOREST := &"forest"

## `--vegetation=shadows` shortens the shadow range of bushes and large trees. Empty keeps the
## reference layout. `forest` is a separate trial with the reference shadow settings.
var vegetation: StringName = &""


static func parse(options: Dictionary) -> ExperimentFlags:
	var flags := ExperimentFlags.new()
	_warn_retired(options)
	if options.has("vegetation"):
		var group := StringName(String(options["vegetation"]))
		if group == VEGETATION_SHADOWS or group == VEGETATION_FOREST:
			flags.vegetation = group
		else:
			Log.warn("ignoring --vegetation=%s (shadows or forest)" % group, "ExperimentFlags")
	return flags


static func _warn_retired(options: Dictionary) -> void:
	for key: String in RETIRED:
		if options.has(key):
			Log.warn("ignoring --%s=%s (%s)" % [key, options[key], RETIRED[key]], "ExperimentFlags")
