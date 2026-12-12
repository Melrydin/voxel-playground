extends GutTest
## The overworld's composition after ref3: a river on the left running front to back, forest
## around the edges, the cabin in open meadow in the middle and a path leaving its door.

var params: OverworldParams
var layout: OverworldLayout


func before_each() -> void:
	params = OverworldParams.new()
	layout = OverworldLayout.new(params)


func test_river_runs_front_to_back_in_the_left_part() -> void:
	var size := params.map_size
	var previous := layout.river_center(0)
	for z in size:
		var centre := layout.river_center(z)
		assert_between(centre, size * 0.10, size * 0.35, "z %d" % z)
		assert_lte(absf(centre - previous), 2.0, "the river must not jump at z %d" % z)
		previous = centre


func test_edges_are_forest_middle_is_meadow() -> void:
	var size := params.map_size
	for along in range(0, size, 97):
		assert_gte(layout.forest_strength(along, 5), 0.5, "back edge")
		assert_gte(layout.forest_strength(5, along), 0.5, "left edge")
		assert_gte(layout.forest_strength(size - 6, along), 0.5, "right edge")
		assert_gte(layout.forest_strength(along, size - 6), 0.5, "front edge")
	assert_lt(layout.forest_strength(size / 2 + 300, size / 2 - 300), 0.5)


func test_strength_stays_between_zero_and_one() -> void:
	for z in range(0, params.map_size, 53):
		for x in range(0, params.map_size, 53):
			assert_between(layout.forest_strength(x, z), 0.0, 1.0)


func test_river_is_as_wide_as_the_params_say() -> void:
	var z := params.map_size / 2
	var centre := roundi(layout.river_center(z))
	assert_true(layout.is_river(centre, z))
	assert_true(layout.is_river(centre + params.river_width / 2 - 1, z))
	assert_false(layout.is_river(centre + params.river_width / 2 + 2, z))
	assert_almost_eq(
		layout.river_offset(centre + 10, z), centre + 10 - layout.river_center(z), 0.001
	)


func test_cabin_in_meadow_away_from_river() -> void:
	var cabin := layout.cabin_position()
	assert_eq(cabin, Vector3i(params.map_size / 2, params.ground_y, params.map_size / 2))
	assert_gt(absf(layout.river_offset(cabin.x, cabin.z)), 300.0)
	assert_lt(layout.forest_strength(cabin.x, cabin.z), 0.5)


func test_path_leaves_from_the_door_and_avoids_the_river() -> void:
	var door := layout.cabin_position() + DioramaGenerator.CABIN_DOOR_OFFSET
	assert_true(layout.is_on_path(door.x, door.z))
	assert_false(layout.is_on_path(door.x, door.z - 5), "nothing behind the door")
	for z in range(door.z, params.map_size):
		var centre := roundi(layout.path_center(z))
		assert_true(layout.is_on_path(centre, z), "z %d" % z)
		assert_false(layout.is_river(centre, z), "z %d" % z)
	var points := layout.path_points()
	assert_gt(points.size(), 10)
	assert_almost_eq(points[0], Vector2(door.x, door.z), Vector2.ONE)


func test_puddles_lie_on_the_path() -> void:
	var door := layout.cabin_position() + DioramaGenerator.CABIN_DOOR_OFFSET
	var puddles := layout.puddle_centres()
	assert_eq(puddles.size(), params.puddle_count)
	for puddle in puddles:
		assert_true(layout.is_on_path(puddle.x, puddle.y), str(puddle))
		assert_gte(puddle.y, door.z + 60, "not right at the door")


func test_path_opens_out_and_varies_in_width() -> void:
	var door := layout.door()
	var entrance := _path_width(door.z)
	var narrowest := 100
	var widest := 0
	for z in range(door.z + 80, params.map_size, 8):
		var width := _path_width(z)
		narrowest = mini(narrowest, width)
		widest = maxi(widest, width)
	assert_gt(widest, entrance + 10)
	assert_gte(widest - narrowest, 8)


func _path_width(z: int) -> int:
	var centre := roundi(layout.path_center(z))
	var width := 0
	for x in range(centre - 40, centre + 41):
		if layout.is_on_path(x, z):
			width += 1
	return width


func test_deterministic_per_seed() -> void:
	var again := OverworldLayout.new(params)
	assert_eq(again.river_center(700), layout.river_center(700))
	assert_eq(again.puddle_centres(), layout.puddle_centres())
	var other := params.duplicate() as OverworldParams
	other.world_seed = 9
	assert_ne(OverworldLayout.new(other).river_center(700), layout.river_center(700))
