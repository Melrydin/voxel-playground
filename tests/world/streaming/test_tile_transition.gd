extends GutTest

const MAP_SIZE := 763
const PARENT := Vector3i(0, 1, 1)
const LEFT := Vector3i(0, 0, 2)
const RIGHT := Vector3i(1, 0, 2)

var _params := OverworldParams.new()
var _stream: TerrainRingStream
var _host: Node3D
var _tiles: Dictionary[Vector3i, Dictionary] = {}


func before_all() -> void:
	_params.map_size = MAP_SIZE
	_params.river_width = 28
	_params.puddle_count = 0
	_params.river_x = 0.17
	_params.grass_tuft_density = 0.0
	_params.flower_density = 0.0
	_params.streaming = true
	_params.terrain_rings = 1
	for key in [PARENT, LEFT, RIGHT]:
		_tiles[key] = FarRegionBuild.build(_params, key)


func before_each() -> void:
	_stream = TerrainRingStream.new()
	_stream.params = _params
	_host = add_child_autofree(Node3D.new())


func test_partial_startup_can_coarsen_into_full_cover() -> void:
	_install([LEFT])
	assert_true(_deliver(LEFT, 1))
	_stream._publish_ready(Rect2())
	assert_eq(_stream._visible.keys(), [LEFT])
	var generation := _install([PARENT])
	assert_true(_deliver(PARENT, generation))
	_publish_and_check([PARENT])


func test_edge_pendulum_keeps_a_single_cover_in_both_passes() -> void:
	assert_eq(TileTransition.required_children(PARENT, MAP_SIZE), 3)
	_install([PARENT])
	assert_true(_deliver(PARENT, 1))
	_publish_and_check([PARENT])
	_assert_river_height()

	for repetition in 2:
		var fine_generation := _install([LEFT, RIGHT])
		assert_false(_deliver(LEFT, fine_generation - 1), "obsolete result has no GPU upload")
		assert_true(_deliver(RIGHT, fine_generation), "the second child arrives first")
		_publish_and_check([PARENT])
		assert_false(_stream._staged[RIGHT].is_visible_in_tree())
		assert_false(_stream._staged[RIGHT].get_node("TerrainShadow").is_visible_in_tree())
		assert_true(_deliver(LEFT, fine_generation))
		_publish_and_check([LEFT, RIGHT])
		_assert_river_height()

		var coarse_generation := _install([PARENT])
		assert_false(_deliver(PARENT, coarse_generation - 1))
		_publish_and_check([LEFT, RIGHT])
		assert_true(_deliver(PARENT, coarse_generation))
		_publish_and_check([PARENT])
		_assert_river_height()
		assert_eq(_stream._group_of.size(), 0)
		assert_eq(_stream._staged.size(), 0)
		assert_false(_stream.busy())

	assert_gt(_stream.peak_mesh_bytes, _stream._mesh_bytes, "both mesh sets counted during overlap")
	await get_tree().process_frame
	assert_eq(_host.get_child_count(), 1, "retired cover and shadow nodes have been freed")


func test_changed_seams_are_in_the_same_group_as_their_new_neighbours() -> void:
	var neighbour := Vector3i(1, 1, 1)
	var before := _plans([PARENT, neighbour])
	var next := _plans([LEFT, RIGHT, neighbour])
	var groups := TerrainRingPlan.group_changes(before, next, MAP_SIZE)
	assert_eq(groups.size(), 1)
	assert_eq(groups[0].outgoing.size(), 2)
	assert_has(groups[0].outgoing, neighbour)
	assert_has(groups[0].plans, neighbour)
	assert_true(groups[0].plans[neighbour].has_finer(Vector2i.LEFT))
	assert_true(groups[0].plans[RIGHT].has_coarser(Vector2i.RIGHT))


func test_stale_worker_is_joined_and_cannot_repopulate_the_staging_area() -> void:
	var generation := _install([PARENT])
	var job := TerrainRingStream.BuildJob.new()
	job.key = PARENT
	job.generation = generation
	job.task = WorkerThreadPool.add_task(func() -> void: job.built = _tiles[PARENT])
	_stream._jobs.append(job)
	_stream._clear_staging()
	_install([PARENT])
	while not WorkerThreadPool.is_task_completed(job.task):
		await get_tree().process_frame
	_stream._collect_meshes(_host, 2, 500)
	assert_eq(_stream._jobs.size(), 0)
	assert_eq(_stream._staged.size(), 0)
	assert_eq(_host.get_child_count(), 0)
	_stream._clear_staging()
	assert_false(_stream.busy())


func test_half_child_hysteresis_delays_coarsening() -> void:
	var area := Rect2(0, 0, 512, 512)
	var parent := Vector3i(0, 1, 0)
	for scale: float in [0.05, 0.1]:
		var edge := 512.0 * scale
		assert_does_not_have(
			TerrainRings.tiles(Vector2((edge + 24.9) / scale, 0), area, 2048, 1, scale), parent
		)
		var outside := Vector2((edge + 25.1) / scale, 0)
		assert_has(TerrainRings.tiles(outside, area, 2048, 1, scale), parent)
		assert_does_not_have(
			TerrainRings.tiles(outside, area, 2048, 1, scale, {parent: true}), parent
		)
		var beyond_margin := Vector2((edge + 25.1 + edge * 0.25) / scale, 0)
		assert_has(TerrainRings.tiles(beyond_margin, area, 2048, 1, scale, {parent: true}), parent)


func _install(keys: Array[Vector3i]) -> int:
	_stream._generation += 1
	_stream._groups = TerrainRingPlan.group_changes(_stream._seams, _plans(keys), MAP_SIZE)
	for group in _stream._groups:
		group.generation = _stream._generation
	_stream._queue_plan(Vector2.ZERO)
	_stream._queue.clear()
	return _stream._generation


func _plans(keys: Array[Vector3i]) -> Dictionary[Vector3i, TerrainSeam.Plan]:
	var result: Dictionary[Vector3i, TerrainSeam.Plan] = {}
	for key in keys:
		result[key] = TerrainSeam.plan_for(key, keys, false)
	return result


func _deliver(key: Vector3i, generation: int) -> bool:
	var job := TerrainRingStream.BuildJob.new()
	job.key = key
	job.generation = generation
	job.built = _tiles[key]
	return _stream._stage(_host, job)


func _publish_and_check(expected: Array[Vector3i]) -> void:
	_stream._publish_ready(Rect2())
	assert_eq(_stream._visible.size(), expected.size())
	var count := {}
	for node: Node3D in _host.get_children():
		var terrain := node.get_node("Terrain") as MeshInstance3D
		var shadow := node.get_node("TerrainShadow") as MeshInstance3D
		assert_eq(terrain.is_visible_in_tree(), shadow.is_visible_in_tree())
		if terrain.is_visible_in_tree():
			var key: Vector3i = _stream._visible.find_key(node)
			assert_has(expected, key)
			for cell in TerrainRingPlan.owners_of({key: true}, MAP_SIZE):
				count[cell] = count.get(cell, 0) + 1
	assert_eq(count, {Vector2i(0, 2): 1, Vector2i(1, 2): 1})


func _assert_river_height() -> void:
	var heights := {}
	for key in _stream._visible:
		var water: Array = _tiles[key].terrain.water
		if water.is_empty():
			continue
		for index in water[Mesh.ARRAY_VERTEX].size():
			if water[Mesh.ARRAY_NORMAL][index].y > 0.99:
				heights[snappedf(water[Mesh.ARRAY_VERTEX][index].y, 0.0001)] = true
	assert_eq(heights.size(), 1, "river tops are present at exactly one height")
	if heights.size() == 1:
		assert_almost_eq(float(heights.keys()[0]), 1.95, 0.0001)


func test_returning_to_the_old_edge_keeps_its_cover_and_seams() -> void:
	_install([PARENT])
	assert_true(_deliver(PARENT, 1))
	_publish_and_check([PARENT])
	_install([])
	var area := Rect2(1.0, 27.0, 1.0, 1.0)
	_stream._publish_ready(area)
	_publish_and_check([PARENT])
	assert_false(_stream.busy())
