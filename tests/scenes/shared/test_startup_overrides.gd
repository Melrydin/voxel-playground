extends GutTest
## The command line may override several world parameters at once; none of these tests builds a world.


func test_no_options_returns_source_unchanged() -> void:
	var source := OverworldParams.new()
	assert_same(StartupOverrides.resolve(source, {}), source)


func test_combined_overrides_copy_once() -> void:
	var source := OverworldParams.new()
	var before := [source.map_size, source.terrain_shadow_distance]
	var options := {"map-size": "4000", "terrain-shadow": "12.5"}
	var resolved := StartupOverrides.resolve(source, options) as OverworldParams
	assert_ne(resolved, source)
	assert_eq(resolved.map_size, 4000)
	assert_eq(resolved.terrain_shadow_distance, 12.5)
	assert_eq(
		[source.map_size, source.terrain_shadow_distance],
		before,
		"the shared resource stays untouched"
	)
	assert_same(StartupOverrides.resolve(resolved, {}), resolved)


func test_invalid_map_size_is_ignored() -> void:
	var source := OverworldParams.new()
	assert_same(StartupOverrides.resolve(source, {"map-size": "fast"}), source)
	assert_false(StartupOverrides.has_map_size({"map-size": "fast"}))


func test_malformed_terrain_shadow_is_ignored_with_a_warning() -> void:
	var source := OverworldParams.new()
	for value in ["45e", "inf", "nan", "-3", "", "1.2.3", "10001", "far", "4 5", "1e2"]:
		assert_same(StartupOverrides.resolve(source, {"terrain-shadow": value}), source, value)
		assert_push_warning("ignoring --terrain-shadow=%s" % value)


func test_terrain_shadow_takes_plain_distances() -> void:
	for value in ["0", "45", "12.5", "10000"]:
		var resolved := StartupOverrides.resolve(OverworldParams.new(), {"terrain-shadow": value})
		assert_eq(resolved.terrain_shadow_distance, float(value))


func test_missing_params_returns_null_without_crashing() -> void:
	assert_null(StartupOverrides.resolve(null, {"terrain-shadow": "12"}))
	assert_null(StartupOverrides.resolve(null, {"map-size": "4000"}))


func test_map_size_needs_an_overworld() -> void:
	var grove := load("res://tests/world/grove_params.gd").new() as WorldParams
	assert_same(StartupOverrides.resolve(grove, {"map-size": "4000"}), grove)
	assert_true(StartupOverrides.has_map_size({"map-size": "4000"}))
	assert_false(StartupOverrides.has_map_size({"map-size": "x"}))


## Retired experiment flags are simply ignored now; the world overrides still apply.
func test_retired_flags_are_ignored() -> void:
	var options := CliOptions.parse(["--region-merge=on", "--seam=lower", "--map-size=2000"])
	var resolved := StartupOverrides.resolve(OverworldParams.new(), options) as OverworldParams
	assert_eq(resolved.map_size, 2000)
