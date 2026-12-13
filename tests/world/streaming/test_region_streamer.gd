extends GutTest
## Decides which 12.8 m regions exist around the camera; wrong keys either leave holes in the
## view or build regions off the map.

var streamer := RegionStreamer.new(10.0, 100.0)


func _distance_to(region: Vector2i, focus: Vector2) -> float:
	var low := Vector2(region) * 10.0
	return focus.distance_to(focus.clamp(low, low + Vector2(10.0, 10.0)))


func test_wanted_is_sorted_nearest_first() -> void:
	var focus := Vector2(52.0, 47.0)
	var wanted := streamer.wanted(focus, 25.0)
	assert_eq(wanted[0], Vector2i(5, 4), "the region under the focus comes first")
	var last := -1.0
	for region in wanted:
		var centre := (Vector2(region) + Vector2(0.5, 0.5)) * 10.0
		assert_gte(centre.distance_to(focus), last - 0.0001)
		last = centre.distance_to(focus)
		assert_lte(_distance_to(region, focus), 25.0)


func test_wanted_covers_the_whole_circle() -> void:
	var focus := Vector2(50.0, 50.0)
	var wanted := streamer.wanted(focus, 18.0)
	for x in 10:
		for z in 10:
			var region := Vector2i(x, z)
			assert_eq(wanted.has(region), _distance_to(region, focus) <= 18.0, str(region))


func test_wanted_clips_to_map() -> void:
	for focus in [Vector2.ZERO, Vector2(100.0, 100.0), Vector2(-30.0, 120.0)]:
		for region in streamer.wanted(focus, 30.0):
			assert_true(region.x >= 0 and region.y >= 0, str(region))
			assert_true(region.x < 10 and region.y < 10, str(region))


func test_partial_last_region_is_on_the_map() -> void:
	var odd := RegionStreamer.new(12.8, 100.0)
	assert_has(odd.wanted(Vector2(99.0, 99.0), 1.0), Vector2i(7, 7))
	assert_does_not_have(odd.wanted(Vector2(99.0, 99.0), 5.0), Vector2i(8, 7))


func test_region_on_the_rim_is_kept_until_past_margin() -> void:
	var loaded: Array[Vector2i] = [Vector2i(7, 5)]
	assert_eq(streamer.to_unload(loaded, Vector2(50.0, 55.0), 15.0).size(), 0, "15 m away")
	assert_eq(streamer.to_unload(loaded, Vector2(50.0, 55.0), 10.0).size(), 0, "20 m < 10 + 10")
	assert_eq(streamer.to_unload(loaded, Vector2(45.0, 55.0), 10.0), loaded, "25 m away")


func test_unload_far_regions() -> void:
	var loaded: Array[Vector2i] = [Vector2i(5, 5), Vector2i(0, 0), Vector2i(9, 9)]
	var far := streamer.to_unload(loaded, Vector2(55.0, 55.0), 20.0)
	assert_eq(far, [Vector2i(0, 0), Vector2i(9, 9)] as Array[Vector2i])
