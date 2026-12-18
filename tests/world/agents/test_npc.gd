extends GutTest
## Villagers walk from stop to stop with A*; they must go round the river, wait instead of
## freezing the game when no way exists, and appear by schedule while nobody looks.


func _river_map() -> WalkMap:
	var walk := WalkMap.new(0.5, 20.0)
	walk.block_rect(Rect2(8, 0, 2, 16))
	return walk


func test_place_wraps_midnight() -> void:
	var schedule := NpcSchedule.new()
	schedule.stops = [Vector3(1, 1, 8.0), Vector3(5, 5, 12.0), Vector3(9, 9, 20.0)]
	assert_eq(schedule.place_at(10.0), Vector2(1, 1))
	assert_eq(schedule.place_at(13.0), Vector2(5, 5))
	assert_eq(schedule.place_at(23.0), Vector2(9, 9))
	assert_eq(schedule.place_at(3.0), Vector2(9, 9), "before the first stop: last night's")


func test_walker_follows_path_around_river() -> void:
	var walk := _river_map()
	var walker := NpcWalker.new()
	assert_true(walker.plan(walk.to_astar(), walk, Vector2(4, 5), Vector2(14, 5)))
	var position := Vector2(4, 5)
	for step in 400:
		position = walker.advance(0.1)
		assert_true(walk.is_walkable(position), str(position))
	assert_almost_eq(position, Vector2(14.25, 5.25), Vector2.ONE * 0.3)
	assert_true(walker.arrived())


func test_unreachable_goal_waits_without_moving() -> void:
	var walk := WalkMap.new(0.5, 20.0)
	walk.block_rect(Rect2(8, 0, 2, 20))
	var walker := NpcWalker.new()
	assert_false(walker.plan(walk.to_astar(), walk, Vector2(4, 5), Vector2(14, 5)))
	assert_true(walker.waiting)
	assert_eq(walker.advance(1.0), Vector2(4, 5))
	assert_false(walker.retry_due(1.0))
	assert_true(walker.retry_due(1.5))


func test_far_npc_snaps_to_schedule() -> void:
	var herd := Herd.new(&"villager_man")
	herd.add(Vector2(1, 1), 0.0)
	herd.tiers[0] = AgentTiers.FAR
	var schedule := NpcSchedule.new()
	schedule.stops = [Vector3(3, 4, 6.0), Vector3(7, 8, 18.0)]
	var walker := NpcWalker.new()
	var walk := WalkMap.new(0.5, 20.0)
	NpcDriver.step(herd, 0, walker, schedule, walk, walk.to_astar(), 0.1, 19.0)
	assert_eq(herd.positions[0], Vector2(7, 8))


func test_near_npc_walks_to_the_next_stop() -> void:
	var herd := Herd.new(&"villager_man")
	herd.add(Vector2(2, 2), 0.0)
	var schedule := NpcSchedule.new()
	schedule.stops = [Vector3(2, 2, 0.0), Vector3(6, 2, 12.0)]
	var walker := NpcWalker.new()
	var walk := WalkMap.new(0.5, 20.0)
	var astar := walk.to_astar()
	for step in 200:
		NpcDriver.step(herd, 0, walker, schedule, walk, astar, 0.05, 1.0)
	assert_gt(herd.positions[0].distance_to(Vector2(2, 2)), 1.0, "it walks")
	assert_gt(herd.speeds.size(), 0)


## A stop inside a closed fence is walkable but unreachable; retrying it forever would freeze
## the villager and run a full A* search every two seconds.
func test_unreachable_stop_is_skipped_on_retry() -> void:
	var walk := WalkMap.new(0.5, 20.0)
	walk.block_outline(Rect2(12, 2, 6, 6), 0.3)
	var herd := Herd.new(&"villager_woman")
	herd.add(Vector2(4, 15), 0.0)
	var schedule := NpcSchedule.new()
	schedule.stops = [Vector3(4, 15, 0.0), Vector3(15, 5, 8.0), Vector3(8, 15, 16.0)]
	var walker := NpcWalker.new()
	var astar := walk.to_astar()
	walker.plan(astar, walk, Vector2(4, 15), Vector2(4, 15))
	var furthest := 0.0
	for step in 600:
		NpcDriver.step(herd, 0, walker, schedule, walk, astar, 0.05, 1.0)
		furthest = maxf(furthest, herd.positions[0].x)
	assert_gt(furthest, 6.0, "went on to the next stop")


## A far villager is only placed; planning a path to its own spot every frame was wasted A*.
func test_far_npc_stands_without_a_path() -> void:
	var herd := Herd.new(&"villager_man")
	herd.add(Vector2(1, 1), 0.0)
	herd.tiers[0] = AgentTiers.FAR
	var schedule := NpcSchedule.new()
	schedule.stops = [Vector3(3, 4, 6.0), Vector3(7, 8, 18.0)]
	var walker := NpcWalker.new()
	var walk := WalkMap.new(0.5, 20.0)
	NpcDriver.step(herd, 0, walker, schedule, walk, walk.to_astar(), 0.1, 19.0)
	assert_true(walker.arrived(), "stands, ready to head for the next stop")
	assert_eq(walker.position, Vector2(7, 8))


## The driver only writes the action byte; mapping it to a clip belongs to the renderer.
func test_npc_actions_without_renderer() -> void:
	var source := FileAccess.get_file_as_string(
		"res://addons/voxel_playground/world/agents/npc_driver.gd"
	)
	assert_false(source.contains("VillagerCrowd"), "driver does not reach into the view")
	var herd := Herd.new(&"villager_man")
	herd.add(Vector2(2, 2), 0.0)
	var schedule := NpcSchedule.new()
	schedule.stops = [Vector3(2, 2, 0.0), Vector3(3, 2, 12.0)]
	var walker := NpcWalker.new()
	var walk := WalkMap.new(0.5, 20.0)
	var astar := walk.to_astar()
	var worked := false
	for step in 200:
		NpcDriver.step(herd, 0, walker, schedule, walk, astar, 0.05, 1.0)
		worked = worked or herd.actions[0] == Herd.Action.WORK
	assert_true(worked, "works at the stop")
	assert_eq(Herd.Action.WORK, 1)
	assert_eq(Herd.Action.WAVE, 2)
