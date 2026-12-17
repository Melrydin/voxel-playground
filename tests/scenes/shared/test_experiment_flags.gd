extends GutTest


func test_vegetation_accepts_shadows_or_forest() -> void:
	assert_eq(ExperimentFlags.parse({"vegetation": "shadows"}).vegetation, &"shadows")
	assert_eq(ExperimentFlags.parse({"vegetation": "forest"}).vegetation, &"forest")


func test_invalid_vegetation_is_ignored() -> void:
	for value in ["huge", "tiles", "forest,shadows"]:
		assert_eq(ExperimentFlags.parse({"vegetation": value}).vegetation, &"")
		assert_push_warning("ignoring --vegetation=%s" % value)
	assert_eq(ExperimentFlags.parse({}).vegetation, &"")


func test_terrain_shadow_takes_plain_distances() -> void:
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "45"}).terrain_shadow, 45.0)
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "0"}).terrain_shadow, 0.0)
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "12.5"}).terrain_shadow, 12.5)


## String.is_valid_float accepts "45e" and "1e999", so malformed numbers must be refused here.
func test_malformed_terrain_shadow_is_ignored_with_a_warning() -> void:
	for value in ["45e", "1e999", "inf", "nan", "-3", "", "1.2.3", "10001", "far", "4 5", "1e2"]:
		assert_eq(ExperimentFlags.parse({"terrain-shadow": value}).terrain_shadow, -1.0, value)
		assert_push_warning("ignoring --terrain-shadow=%s" % value)


## An old benchmark command line must not run the reference silently.
func test_retired_particles_flag_warns() -> void:
	ExperimentFlags.parse({"particles": "low"})
	assert_push_warning("ignoring --particles=low")


func test_retired_region_merge_warns() -> void:
	var options := CliOptions.parse(["--region-merge=on"])
	var defaults := ExperimentFlags.parse({})
	var flags := ExperimentFlags.parse(options)
	assert_eq(flags.vegetation, defaults.vegetation)
	assert_eq(flags.terrain_shadow, defaults.terrain_shadow)
	assert_push_warning("ignoring --region-merge=on")
	assert_push_warning_count(1)


## The switch copies the generator's params, so the shared resource keeps the default.
func test_chunk_padding_switch_copies_params() -> void:
	var generator := WorldGenerator.new()
	var shared := OverworldParams.new()
	assert_true(shared.native_padding, "native padding is the default")
	generator.params = shared
	ExperimentFlags.apply_chunk_padding({"chunk-padding": "script"}, generator)
	assert_false((generator.params as WorldParams).native_padding)
	assert_true(shared.native_padding)
	ExperimentFlags.apply_chunk_padding({"chunk-padding": "native"}, generator)
	assert_true((generator.params as WorldParams).native_padding)
	generator.free()


func test_invalid_chunk_padding_is_ignored() -> void:
	var generator := WorldGenerator.new()
	var params := OverworldParams.new()
	params.native_padding = true
	generator.params = params
	ExperimentFlags.apply_chunk_padding({"chunk-padding": "fast"}, generator)
	assert_true((generator.params as WorldParams).native_padding)
	assert_push_warning("ignoring --chunk-padding=fast")
	generator.free()


func test_chunk_padding_without_params_names_the_missing_generator_setup() -> void:
	var generator := WorldGenerator.new()
	ExperimentFlags.apply_chunk_padding({"chunk-padding": "native"}, generator)
	assert_push_warning("the generator has no params")
	generator.free()
