extends GutTest
## SeasonState decides which palette rows the shaders blend, when snow lies and when oaks
## drop their leaves; the year must wrap without a jump from winter to spring.


func test_rows_blend_summer_into_autumn() -> void:
	assert_eq(SeasonState.rows(1.25), Vector3(1, 2, 0.25))


func test_rows_wrap_winter_to_spring() -> void:
	var rows := SeasonState.rows(3.9)
	assert_eq(Vector2(rows.x, rows.y), Vector2(3, 0))
	assert_almost_eq(rows.z, 0.9, 0.0001)
	assert_eq(SeasonState.rows(4.1).x, 0.0)
	assert_eq(SeasonState.rows(-0.5).x, 3.0)


func test_snow_peaks_in_winter() -> void:
	assert_eq(SeasonState.snow_cover(3.1), 1.0)
	assert_eq(SeasonState.snow_cover(1.0), 0.0)
	assert_eq(SeasonState.snow_cover(2.7), 0.0)
	assert_eq(SeasonState.snow_cover(3.8), 0.0)
	assert_between(SeasonState.snow_cover(3.4), 0.1, 0.9)
	assert_between(SeasonState.snow_cover(2.9), 0.1, 0.9)


func test_leafless_window() -> void:
	assert_false(SeasonState.is_leafless(2.7))
	assert_true(SeasonState.is_leafless(2.8))
	assert_true(SeasonState.is_leafless(3.5))
	assert_false(SeasonState.is_leafless(3.6))
	assert_false(SeasonState.is_leafless(1.0))
	assert_true(SeasonState.is_leafless(7.0))


# Adjacent forest groups must not claim the same cell.
func test_perf_26_4() -> void:
	assert_eq(ForestProxy.group_key(Vector2i(511, 512), 512), Vector2i(0, 1))
	assert_eq(ForestProxy.group_key(Vector2i(-1, -513), 512), Vector2i(-1, -2))


# A building keeps its own meshes even if classified as a tree.
func test_perf_26_5() -> void:
	assert_false(ForestProxy.accepts(true, true))
	assert_false(ForestProxy.accepts(false, false))
	assert_true(ForestProxy.accepts(true, false))
