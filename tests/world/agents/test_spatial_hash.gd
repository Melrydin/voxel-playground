extends GutTest
## Separation asks for neighbours every step, so a query must only look at the few cells
## around the point, even with a thousand agents on the map.


func test_near_finds_only_within_radius() -> void:
	var spatial := SpatialHash.new(1.0)
	spatial.rebuild(PackedVector2Array([Vector2(0, 0), Vector2(0.5, 0), Vector2(3, 0)]))
	var found := Array(spatial.near(Vector2(0.1, 0), 0.8))
	found.sort()
	assert_eq(found, [0, 1])


func test_query_checks_bounded_for_spread_agents() -> void:
	var points := PackedVector2Array()
	for index in 1000:
		points.append(Vector2(WorldHash.unit(1, index, 0, 1), WorldHash.unit(1, index, 0, 2)) * 100)
	var spatial := SpatialHash.new(1.0)
	spatial.rebuild(points)
	spatial.near(Vector2(50, 50), 1.0)
	assert_lt(spatial.last_query_checks, 50)


func test_pile_on_one_spot_still_answers() -> void:
	var points := PackedVector2Array()
	for index in 500:
		points.append(Vector2(10, 10))
	var spatial := SpatialHash.new(1.0)
	spatial.rebuild(points)
	assert_eq(spatial.near(Vector2(10, 10), 0.5).size(), 500)
	assert_eq(spatial.near(Vector2(20, 20), 0.5).size(), 0)
	assert_eq(spatial.last_query_checks, 0)


## Separation needs only a few neighbours; a pile of 500 must not cost 500 checks per agent.
func test_pile_query_stops_at_the_limit() -> void:
	var points := PackedVector2Array()
	for index in 500:
		points.append(Vector2(10, 10))
	var spatial := SpatialHash.new(1.0)
	spatial.rebuild(points)
	assert_eq(spatial.near(Vector2(10, 10), 0.5, 8).size(), 8)
	assert_lte(spatial.last_query_checks, 8)
