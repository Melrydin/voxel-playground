extends GutTest


func test_vegetation_accepts_tiles_and_shadows() -> void:
	assert_eq(ExperimentFlags.parse({"vegetation": "tiles"}).vegetation, &"tiles")
	assert_eq(ExperimentFlags.parse({"vegetation": "shadows"}).vegetation, &"shadows")


func test_invalid_vegetation_is_ignored() -> void:
	assert_eq(ExperimentFlags.parse({"vegetation": "huge"}).vegetation, &"")
	assert_eq(ExperimentFlags.parse({}).vegetation, &"")


func test_terrain_shadow_overrides_only_valid_distances() -> void:
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "45"}).terrain_shadow, 45.0)
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "0"}).terrain_shadow, 0.0)
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "-3"}).terrain_shadow, -1.0)
	assert_eq(ExperimentFlags.parse({"terrain-shadow": "far"}).terrain_shadow, -1.0)
