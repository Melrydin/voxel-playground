extends GutTest
## The simulation is the only thing between a sheep and the river: it must turn at blocked
## cells, spread piles apart, and bring a far agent back where it would have walked to.

const SEED := 3


func _open_map(size_m: float = 20.0) -> WalkMap:
	return WalkMap.new(0.5, size_m)


func _herd(count: int, at: Vector2) -> Herd:
	var herd := Herd.new(&"sheep")
	for index in count:
		herd.add(at + Vector2(index % 5, index / 5) * 0.8, 0.0)
	return herd


func _run(herd: Herd, walk: WalkMap, steps: int, delta: float = 1.0 / 30.0) -> void:
	var spatial := SpatialHash.new(1.0)
	for frame in steps:
		spatial.rebuild(herd.positions)
		AgentSimulation.step_herd(herd, spatial, walk, delta, frame, SEED)


func test_agents_never_enter_river() -> void:
	var walk := _open_map()
	walk.block_rect(Rect2(8, 0, 2, 20))
	var herd := _herd(10, Vector2(3, 3))
	var spatial := SpatialHash.new(1.0)
	for frame in 1000:
		spatial.rebuild(herd.positions)
		AgentSimulation.step_herd(herd, spatial, walk, 1.0 / 10.0, frame, SEED)
		for position in herd.positions:
			assert_true(walk.is_walkable(position), "frame %d at %s" % [frame, position])
			if not walk.is_walkable(position):
				return
	var moved := herd.positions[0].distance_to(Vector2(3, 3))
	assert_gt(moved, 0.5, "the herd actually walks")


func test_agents_stay_home() -> void:
	var herd := _herd(6, Vector2(5, 5))
	herd.home = Rect2(4, 4, 4, 3)
	herd.positions = PackedVector2Array()
	for index in 6:
		herd.positions.append(Vector2(5 + index * 0.4, 5.5))
	_run(herd, _open_map(), 2000, 0.1)
	for position in herd.positions:
		assert_true(herd.home.has_point(position), str(position))


func test_separation_spreads_a_pile() -> void:
	var herd := Herd.new(&"sheep")
	for index in 8:
		herd.add(Vector2(10, 10) + Vector2(index * 0.01, 0), 0.0)
	_run(herd, _open_map(), 120)
	var closest := INF
	for first in herd.size():
		for second in range(first + 1, herd.size()):
			closest = minf(closest, herd.positions[first].distance_to(herd.positions[second]))
	assert_gt(closest, 0.3)


func test_mid_tier_updates_every_15th_frame() -> void:
	var herd := _herd(1, Vector2(5, 5))
	herd.goals[0] = Vector2(15, 5)
	herd.tiers[0] = AgentTiers.MID
	var spatial := SpatialHash.new(1.0)
	var moves := 0
	for frame in 30:
		var before := herd.positions[0]
		spatial.rebuild(herd.positions)
		AgentSimulation.step_herd(herd, spatial, _open_map(), 1.0 / 30.0, frame, SEED)
		if herd.positions[0] != before:
			moves += 1
			assert_eq(frame % 15, 0, "moved on frame %d" % frame)
	assert_eq(moves, 2)
	# Frame 0 walks its own 1/30 s, frame 15 the 15 frames since; 14 frames stay pending.
	assert_almost_eq(herd.positions[0].x, 5.0 + herd.walk_speed * 16.0 / 30.0, 0.01)


func test_far_agent_catches_up_on_return() -> void:
	var herd := _herd(1, Vector2(2, 5))
	herd.goals[0] = Vector2(6, 5)
	herd.tiers[0] = AgentTiers.FAR
	_run(herd, _open_map(), 300)
	assert_eq(herd.positions[0], Vector2(2, 5), "far agents are not simulated")
	var expected := Herd.new(&"sheep")
	expected.add(Vector2(2, 5), 0.0)
	expected.goals[0] = Vector2(6, 5)
	AgentSimulation.project_far(expected, 0, 10.0)
	herd.tiers[0] = AgentTiers.NEAR
	var spatial := SpatialHash.new(1.0)
	spatial.rebuild(herd.positions)
	AgentSimulation.step_herd(herd, spatial, _open_map(), 0.0, 300, SEED)
	assert_almost_eq(herd.positions[0].x, expected.positions[0].x, 0.01)
	assert_true(herd.positions[0].x <= 6.0 + 0.001, "no jump beyond the goal")


func test_project_far_clamps_to_goal() -> void:
	var herd := _herd(1, Vector2(2, 5))
	herd.goals[0] = Vector2(4, 5)
	AgentSimulation.project_far(herd, 0, 100.0)
	assert_eq(herd.positions[0], Vector2(4, 5))


## Perf test: 500 near agents must step well inside the frame budget.
func test_step_cost() -> void:
	var herd := Herd.new(&"sheep")
	for index in 500:
		herd.add(
			(
				Vector2(WorldHash.unit(1, index, 0, 1), WorldHash.unit(1, index, 0, 2)) * 90
				+ Vector2(5, 5)
			),
			0.0
		)
	var walk := _open_map(100.0)
	var spatial := SpatialHash.new(1.0)
	var start := Time.get_ticks_usec()
	for frame in 60:
		spatial.rebuild(herd.positions)
		AgentSimulation.step_herd(herd, spatial, walk, 1.0 / 60.0, frame, SEED)
	var per_step := (Time.get_ticks_usec() - start) / 60.0 / 1000.0
	gut.p("step_herd: %.2f ms/step for 500 near agents" % per_step)
	assert_lt(per_step, 2.0)


## A far agent is moved straight along its goal line; that line may cross the river.
func test_far_agent_is_not_parked_in_the_river() -> void:
	var walk := _open_map()
	walk.block_rect(Rect2(8, 0, 2, 20))
	var herd := _herd(1, Vector2(7, 5))
	herd.goals[0] = Vector2(12, 5)
	herd.tiers[0] = AgentTiers.FAR
	_run(herd, walk, 120)
	herd.tiers[0] = AgentTiers.NEAR
	_run(herd, walk, 1)
	assert_true(walk.is_walkable(herd.positions[0]), str(herd.positions[0]))


func test_far_agent_does_not_cross_a_river_even_if_the_end_is_walkable() -> void:
	var walk := _open_map()
	walk.block_rect(Rect2(8, 0, 2, 20))
	var herd := _herd(1, Vector2(7, 5))
	herd.goals[0] = Vector2(12, 5)
	herd.tiers[0] = AgentTiers.FAR
	_run(herd, walk, 600, 0.1)
	herd.tiers[0] = AgentTiers.NEAR
	AgentSimulation.step_herd(herd, SpatialHash.new(1.0), walk, 0.0, 600, SEED)
	assert_lt(herd.positions[0].x, 8.0)


func test_crowd_near_steps_keep_elapsed_movement() -> void:
	var herd := _herd(1, Vector2(5, 5))
	herd.goals[0] = Vector2(10, 5)
	var spatial := SpatialHash.new(1.0)
	var walk := _open_map()
	for frame in 4:
		spatial.rebuild(herd.positions)
		AgentSimulation.step_herd(herd, spatial, walk, 0.1, frame, SEED, 3)
		if frame in [1, 2]:
			assert_almost_eq(herd.positions[0].x, 5.05, 0.001)
	assert_almost_eq(herd.positions[0].x, 5.2, 0.001)
