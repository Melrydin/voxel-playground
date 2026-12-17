extends GutTest


func test_vegetation_accepts_shadows_or_forest() -> void:
	assert_eq(ExperimentFlags.parse({"vegetation": "shadows"}).vegetation, &"shadows")
	assert_eq(ExperimentFlags.parse({"vegetation": "forest"}).vegetation, &"forest")


func test_invalid_vegetation_is_ignored() -> void:
	for value in ["huge", "tiles", "forest,shadows"]:
		assert_eq(ExperimentFlags.parse({"vegetation": value}).vegetation, &"")
		assert_push_warning("ignoring --vegetation=%s" % value)
	assert_eq(ExperimentFlags.parse({}).vegetation, &"")


## An old benchmark command line must not run the reference silently.
func test_retired_particles_flag_warns() -> void:
	ExperimentFlags.parse({"particles": "low"})
	assert_push_warning("ignoring --particles=low")


func test_retired_region_merge_warns() -> void:
	var options := CliOptions.parse(["--region-merge=on"])
	var defaults := ExperimentFlags.parse({})
	var flags := ExperimentFlags.parse(options)
	assert_eq(flags.vegetation, defaults.vegetation)
	assert_push_warning("ignoring --region-merge=on")
	assert_push_warning_count(1)
