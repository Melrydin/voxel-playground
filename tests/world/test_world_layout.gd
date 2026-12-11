extends GutTest
## The ref1 composition: forest at the back and the sides, open meadow towards the front,
## the cabin in a clearing at the forest edge.

var params: DioramaParams
var layout: WorldLayout


func before_each() -> void:
	params = DioramaParams.new()
	layout = WorldLayout.new(params)


func test_layout_back_is_forest_front_is_meadow() -> void:
	var size := params.island_size
	assert_gte(layout.forest_strength(size / 2, roundi(size * 0.1)), 0.5)
	assert_lt(layout.forest_strength(size / 2, roundi(size * 0.85)), 0.5)


func test_sides_are_forest() -> void:
	var size := params.island_size
	assert_gte(layout.forest_strength(roundi(size * 0.08), size / 2), 0.5)
	assert_gte(layout.forest_strength(roundi(size * 0.95), size / 2), 0.5)


func test_cabin_spot_is_meadow_next_to_forest() -> void:
	var cabin := layout.cabin_position()
	assert_eq(cabin.y, params.ground_y)
	assert_lt(layout.forest_strength(cabin.x, cabin.z), 0.5)
	assert_gte(layout.forest_strength(cabin.x, cabin.z - 150), 0.5)


func test_strength_stays_between_zero_and_one() -> void:
	for z in range(0, params.island_size, 37):
		for x in range(0, params.island_size, 37):
			assert_between(layout.forest_strength(x, z), 0.0, 1.0)


func test_clearing_scales_with_the_island() -> void:
	assert_eq(layout.clearing_radius(), 70)
	params.island_size = 480
	assert_eq(WorldLayout.new(params).clearing_radius(), 35)
