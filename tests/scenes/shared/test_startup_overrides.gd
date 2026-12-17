extends GutTest
## The command line may override several world parameters at once; none of these tests builds a world.


func test_no_options_returns_source_unchanged() -> void:
	var source := OverworldParams.new()
	assert_same(StartupOverrides.resolve(source, {}), source)


func test_combined_overrides_copy_once() -> void:
	var source := OverworldParams.new()
	var before := [
		source.map_size, source.terrain_color8, source.native_padding, source.terrain_rings
	]
	var options := {
		"map-size": "4000",
		"terrain-format": "uv",
		"chunk-padding": "script",
		"terrain-rings": "2",
		"terrain-shadow": "12.5",
	}
	var resolved := StartupOverrides.resolve(source, options) as OverworldParams
	assert_ne(resolved, source)
	assert_eq(resolved.map_size, 4000)
	assert_false(resolved.terrain_color8)
	assert_false(resolved.native_padding)
	assert_eq(resolved.terrain_rings, 2)
	assert_eq(resolved.terrain_shadow_distance, 12.5)
	var after := [
		source.map_size, source.terrain_color8, source.native_padding, source.terrain_rings
	]
	assert_eq(after, before, "the shared resource stays untouched")
	assert_same(StartupOverrides.resolve(resolved, {}), resolved)


func test_invalid_values_warn_and_keep_defaults() -> void:
	var source := OverworldParams.new()
	var options := {
		"terrain-format": "rgb",
		"chunk-padding": "fast",
		"terrain-rings": "9",
		"terrain-shadow": "1e999",
	}
	assert_same(StartupOverrides.resolve(source, options), source)
	assert_push_warning("ignoring --terrain-format=rgb")
	assert_push_warning("ignoring --chunk-padding=fast")
	assert_push_warning("ignoring --terrain-rings=9")
	assert_push_warning("ignoring --terrain-shadow=1e999")
	assert_push_warning_count(4)


func test_malformed_terrain_shadow_is_ignored_with_a_warning() -> void:
	var source := OverworldParams.new()
	for value in ["45e", "inf", "nan", "-3", "", "1.2.3", "10001", "far", "4 5", "1e2"]:
		assert_same(StartupOverrides.resolve(source, {"terrain-shadow": value}), source, value)
		assert_push_warning("ignoring --terrain-shadow=%s" % value)


func test_terrain_shadow_takes_plain_distances() -> void:
	for value in ["0", "45", "12.5", "10000"]:
		var resolved := StartupOverrides.resolve(OverworldParams.new(), {"terrain-shadow": value})
		assert_eq(resolved.terrain_shadow_distance, float(value))


func test_missing_params_warn_instead_of_crashing() -> void:
	assert_null(StartupOverrides.resolve(null, {"chunk-padding": "native"}))
	assert_push_warning("the world has no params")
	assert_null(StartupOverrides.resolve(null, {"map-size": "4000"}))


func test_map_size_needs_an_overworld() -> void:
	var grove := load("res://tests/world/grove_params.gd").new() as WorldParams
	assert_same(StartupOverrides.resolve(grove, {"map-size": "4000"}), grove)
	assert_true(StartupOverrides.has_map_size({"map-size": "4000"}))
	assert_false(StartupOverrides.has_map_size({"map-size": "x"}))


## An old benchmark command line must not run the reference silently.
func test_retired_flags_warn() -> void:
	var options := CliOptions.parse(["--region-merge=on", "--seam=lower", "--map-size=2000"])
	ExperimentFlags.parse(options)
	assert_push_warning("ignoring --region-merge=on")
	assert_push_warning("ignoring --seam=lower")
	var resolved := StartupOverrides.resolve(OverworldParams.new(), options) as OverworldParams
	assert_eq(resolved.map_size, 2000)
	assert_push_warning_count(2)
