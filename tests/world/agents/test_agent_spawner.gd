extends GutTest
## Where the agents start and walk decides what the user sees first: twelve sheep inside the
## fence, and a man and a woman walking round the cabin and down the path.

const VOXEL := 0.05


func _pen() -> AssetPlacement:
	return AssetPlacement.new(&"sheep_pen", Vector3i(300, 40, 200), 0)


func _bounds() -> Dictionary[StringName, Rect2i]:
	return {&"sheep_pen": Rect2i(-70, -50, 140, 100), &"cabin": Rect2i(-40, -32, 80, 72)}


func test_pen_home_lies_inside_the_fence() -> void:
	var home := AgentSpawner.pen_home([_pen()], _bounds(), VOXEL)
	assert_true(Rect2(11.5, 7.5, 7, 5).encloses(home), str(home))
	assert_gt(home.get_area(), 15.0)


func test_no_pen_no_home() -> void:
	assert_false(AgentSpawner.pen_home([], _bounds(), VOXEL).has_area())


func test_sheep_spawn_inside_the_pen() -> void:
	var walk := WalkMap.new(0.5, 30.0)
	var home := AgentSpawner.pen_home([_pen()], _bounds(), VOXEL)
	var herd := Herd.new(&"sheep")
	AgentSpawner.spawn_sheep(herd, 12, home, walk, 1)
	assert_eq(herd.size(), 12)
	assert_eq(herd.home, home)
	for position in herd.positions:
		assert_true(home.has_point(position), str(position))
	for first in herd.size():
		for second in range(first + 1, herd.size()):
			assert_gt(herd.positions[first].distance_to(herd.positions[second]), 0.3)


func test_more_sheep_than_the_pen_holds_roam_the_meadow() -> void:
	var walk := WalkMap.new(0.5, 30.0)
	walk.block_rect(Rect2(0, 0, 30, 5))
	var herd := Herd.new(&"sheep")
	AgentSpawner.spawn_sheep(herd, 100, Rect2(10, 10, 2, 2), walk, 1)
	assert_eq(herd.size(), 100)
	assert_false(herd.home.has_area())
	for position in herd.positions:
		assert_true(walk.is_walkable(position), str(position))


func test_house_route_circles_the_cabin_and_visits_the_path() -> void:
	var cabin := Rect2(13, 8.4, 4, 3.6)
	var pen := Rect2(16.5, 7.5, 7, 5)
	var path := PackedVector2Array([Vector2(14.4, 12.5), Vector2(14.6, 18), Vector2(15, 24)])
	var walk := WalkMap.new(0.5, 40.0)
	walk.block_rect(cabin)
	var stops := AgentSpawner.house_route(
		cabin, Vector2(14.4, 12.2), path, Rect2(20, 7.5, 7, 5), walk
	)
	assert_gt(stops.size(), 6)
	var angles: Array[float] = []
	var reaches_path := false
	for stop in stops:
		var point := Vector2(stop.x, stop.y)
		assert_true(walk.is_walkable(point), str(point))
		angles.append(fposmod((point - cabin.get_center()).angle(), TAU))
		reaches_path = reaches_path or point.y > 20.0
	assert_true(reaches_path, "walks down the path")
	angles.sort()
	var widest_gap := TAU - angles[-1] + angles[0]
	for index in range(1, angles.size()):
		widest_gap = maxf(widest_gap, angles[index] - angles[index - 1])
	assert_lt(widest_gap, PI * 0.75, "stops on every side of the cabin")
	assert_ne(pen, Rect2(), "pen only shapes the route")


func test_route_hours_rise_through_the_day() -> void:
	var walk := WalkMap.new(0.5, 40.0)
	var stops := AgentSpawner.house_route(
		Rect2(13, 8, 4, 4), Vector2(14, 12.2), PackedVector2Array(), Rect2(), walk
	)
	for index in range(1, stops.size()):
		assert_gt(stops[index].z, stops[index - 1].z)
	assert_lt(stops[-1].z, 24.0)


func test_random_routes_stay_out_of_closed_areas() -> void:
	var walk := WalkMap.new(0.5, 40.0)
	walk.block_outline(Rect2(14, 14, 12, 12), 0.3)
	for villager in 40:
		for stop in AgentSpawner.random_route(Vector2(20, 20), 5.0, walk, 1, villager):
			assert_true(walk.in_main_region(Vector2(stop.x, stop.y)), str(stop))


func test_scattered_sheep_stay_out_of_closed_areas() -> void:
	var walk := WalkMap.new(0.5, 30.0)
	walk.block_outline(Rect2(5, 5, 20, 20), 0.3)
	var herd := Herd.new(&"sheep")
	AgentSpawner.spawn_sheep(herd, 60, Rect2(), walk, 1)
	for position in herd.positions:
		assert_true(walk.in_main_region(position), str(position))


func test_counts_split_by_quotient_and_remainder() -> void:
	assert_eq(AgentSpawner.split_counts(12, 3), [4, 4, 4] as Array[int])
	assert_eq(AgentSpawner.split_counts(13, 2), [7, 6] as Array[int])
	assert_eq(AgentSpawner.split_counts(1, 2), [1, 0] as Array[int])
	assert_eq(AgentSpawner.split_counts(0, 2), [0, 0] as Array[int])


func test_missing_pen_adds_no_pen_stops() -> void:
	var cabin := Rect2(13, 8, 4, 4)
	var door := Vector2(14, 12.2)
	var walk := WalkMap.new(0.5, 40.0)
	walk.block_rect(cabin)
	var without := AgentSpawner.pen_keepout(AgentSpawner.pen_home([], _bounds(), VOXEL))
	assert_false(without.has_area())
	var bare := AgentSpawner.house_points(cabin, door, PackedVector2Array(), Rect2(), walk)
	assert_eq(AgentSpawner.house_points(cabin, door, PackedVector2Array(), without, walk), bare)
	var home := AgentSpawner.pen_home([_pen()], _bounds(), VOXEL)
	assert_true(AgentSpawner.pen_keepout(home).encloses(home))


func test_loop_order_reverses_and_starts_from_the_other_end() -> void:
	var points: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(3, 0)]
	assert_eq(AgentSpawner.loop_order(points, false), points)
	var reversed := AgentSpawner.loop_order(points, true)
	assert_eq(
		reversed, [Vector2(1, 0), Vector2(0, 0), Vector2(3, 0), Vector2(2, 0)] as Array[Vector2]
	)
