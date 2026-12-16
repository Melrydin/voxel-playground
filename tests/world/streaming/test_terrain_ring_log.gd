extends GutTest
## The ring log must describe the current footprint and zoom, not the first one it saw.

var params: OverworldParams
var ring_log: TerrainRingLog


func before_each() -> void:
	params = OverworldParams.new()
	params.map_size = 20000
	params.terrain_rings = 5
	ring_log = TerrainRingLog.new()


func test_zoom_change_logs_even_with_the_same_counts() -> void:
	var focus := Vector2(500, 500)
	var area := Rect2(480, 480, 40, 40)
	assert_ne(ring_log.update(params, focus, area, 30.0), "")
	assert_eq(ring_log.update(params, focus, area, 30.2), "", "same rounded zoom")
	var line := ring_log.update(params, focus, area, 31.0)
	assert_string_contains(line, "zoom 31 m")


func test_dropped_look_ahead_logs_the_current_footprint() -> void:
	var focus := Vector2(500, 500)
	var view := Rect2(480, 480, 40, 40)
	var with_lookahead := view.merge(Rect2(560, 480, 40, 40))
	var first := ring_log.update(params, focus, with_lookahead, 30.0)
	var second := ring_log.update(params, focus, view, 30.0)
	assert_ne(first, "")
	assert_ne(second, "", "the smaller footprint has other counts")
	assert_ne(first, second)


func test_off_returns_nothing() -> void:
	params.terrain_rings = 0
	assert_eq(ring_log.update(params, Vector2(500, 500), Rect2(480, 480, 40, 40), 30.0), "")


func test_footprint_leaving_the_map_logs_zero_counts() -> void:
	params.map_size = 2000
	var focus := Vector2(99, 49)
	assert_string_contains(
		ring_log.update(params, focus, Rect2(99, 49, 1, 1), 30.0), "[1, 0, 0, 0, 0, 0]"
	)
	var line := ring_log.update(params, focus, Rect2(101, 49, 1, 1), 30.0)
	assert_string_contains(line, "[0, 0, 0, 0, 0, 0]")
