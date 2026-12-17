extends GutTest
## A body keeps its herd, walkers and schedules at the same indices, whatever the director
## does with the views.


func _schedule(stops: Array[Vector3]) -> NpcSchedule:
	var schedule := NpcSchedule.new()
	schedule.stops = stops
	return schedule


func test_body_skips_empty_route_keeps_indices() -> void:
	var walk := WalkMap.new(0.5, 20.0)
	var astar := walk.to_astar()
	var body := VillagerBody.new(&"villager_man", 1.1)
	assert_true(body.add(_schedule([Vector3(2, 2, 0.0), Vector3(8, 2, 12.0)]), walk, astar))
	assert_false(body.add(_schedule([]), walk, astar))
	assert_true(body.add(_schedule([Vector3(5, 5, 0.0)]), walk, astar))
	assert_eq(body.herd.size(), 2)
	assert_eq(body.walkers.size(), 2)
	assert_eq(body.schedules.size(), 2)
	assert_eq(body.herd.positions[1], Vector2(5, 5))
	assert_eq(body.schedules[1].stop_point(0), Vector2(5, 5))
	assert_eq(body.herd.walk_speed, 1.1)


func test_far_villagers_jump_every_tick_and_mid_ones_collect_time() -> void:
	var walk := WalkMap.new(0.5, 20.0)
	var astar := walk.to_astar()
	var body := VillagerBody.new(&"villager_woman", 1.1)
	body.add(_schedule([Vector3(2, 2, 6.0), Vector3(9, 9, 18.0)]), walk, astar)
	body.add(_schedule([Vector3(2, 2, 0.0), Vector3(9, 2, 12.0)]), walk, astar)
	body.herd.tiers[0] = AgentTiers.FAR
	body.herd.tiers[1] = AgentTiers.MID
	body.tick(0.1, 1, 1, 19.0, walk, astar)
	assert_eq(body.herd.positions[0], Vector2(9, 9), "far: at the current stop at once")
	assert_eq(body.herd.pending[0], 0.0)
	assert_false(AgentTiers.due(AgentTiers.MID, 1, 1), "frame 1 is not this mid villager's turn")
	assert_almost_eq(body.herd.pending[1], 0.1, 0.0001, "mid: time is kept")
