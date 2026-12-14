extends GutTest

const EXTENSION_PATH := "res://native/bin/voxel_native.gdextension"
const NATIVE_CLASS := &"VoxelMesherNative"
const VOXEL_SIZE := 0.05


func test_extension_loads() -> void:
	if (
		not FileAccess.file_exists(EXTENSION_PATH)
		and not OS.has_environment("VOXEL_REQUIRE_NATIVE")
	):
		pending("Build voxel_native to exercise the native backend.")
		return
	assert_true(ClassDB.class_exists(NATIVE_CLASS), "The native mesher must register.")


func test_parity_random_chunks() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	random.seed = 93227
	for sample in 50:
		var grid := _make_random_grid(palette, random, sample)
		_assert_same_arrays(
			_build_native(grid, palette, Vector3i.ZERO),
			VoxelMesher.build_chunk_arrays(grid, palette, Vector3i.ZERO, VOXEL_SIZE),
			"random chunk %d" % sample
		)


func test_parity_overworld_chunks() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var params := OverworldParams.new()
	params.map_size = 320
	params.ground_y = 10
	params.river_width = 28
	params.river_meander = 17
	params.forest_band = 40
	var blueprint := params.create_blueprint() as OverworldBlueprint
	var grid := VoxelGrid.new()
	blueprint.build_terrain_region(grid, palette, Rect2i(0, 0, params.map_size, params.map_size))
	for row in 10:
		var depth := row * VoxelGrid.CHUNK_SIZE + 16
		var river := floori(blueprint.layout.river_center(depth) / VoxelGrid.CHUNK_SIZE)
		var path := floori(blueprint.layout.path_center(depth) / VoxelGrid.CHUNK_SIZE)
		for column in [river, path]:
			var key := Vector3i(column, 0, row)
			_assert_same_arrays(
				_build_native(grid, palette, key),
				VoxelMesher.build_chunk_arrays(grid, palette, key, VOXEL_SIZE),
				"overworld chunk %s" % key
			)


func test_parity_empty_border() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	var key := Vector3i(-1, 0, -1)
	var origin := key * VoxelGrid.CHUNK_SIZE
	grid.fill_box(origin, origin + Vector3i(31, 0, 31), palette.id_of(&"brick"))
	grid.set_voxel(origin + Vector3i(0, 1, 0), palette.id_of(&"window_glow"))
	grid.set_voxel(origin + Vector3i(31, 1, 31), palette.id_of(&"water"))
	_assert_same_arrays(
		_build_native(grid, palette, key),
		VoxelMesher.build_chunk_arrays(grid, palette, key, VOXEL_SIZE),
		"map edge with empty neighbours"
	)


func test_parallel_calls_equal_serial() -> void:
	if not _require_native_build_arrays():
		return
	var jobs: Array[Callable] = []
	var expected: Array[Dictionary] = []
	var results: Array[Dictionary] = []
	results.resize(16)
	var random := RandomNumberGenerator.new()
	random.seed = 21853
	for index in results.size():
		var palette := DefaultPalette.build()
		var grid := _make_random_grid(palette, random, index)
		expected.append(_build_native(grid, palette, Vector3i.ZERO))
		jobs.append(_build_native.bind(grid, palette, Vector3i.ZERO))
	var run_one := func(index: int) -> void: results[index] = jobs[index].call()
	var task := WorkerThreadPool.add_group_task(run_one, jobs.size(), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for index in results.size():
		_assert_same_arrays(results[index], expected[index], "parallel chunk %d" % index)


func test_benchmark_200_chunks() -> void:
	if not _require_native_build_arrays():
		return
	var random := RandomNumberGenerator.new()
	random.seed = 8369
	var palette := DefaultPalette.build()
	var grids: Array[VoxelGrid] = []
	for index in 20:
		grids.append(_make_random_grid(palette, random, index))
	VoxelMesher.build_chunk_arrays(grids[0], palette, Vector3i.ZERO, VOXEL_SIZE)
	_build_native(grids[0], palette, Vector3i.ZERO)
	var start := Time.get_ticks_usec()
	for index in 200:
		VoxelMesher.build_chunk_arrays(
			grids[index % grids.size()], palette, Vector3i.ZERO, VOXEL_SIZE
		)
	var script_time := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	for index in 200:
		_build_native(grids[index % grids.size()], palette, Vector3i.ZERO)
	var native_time := Time.get_ticks_usec() - start
	Log.info(
		(
			"200 chunks: GDScript %.1f ms, native %.1f ms (%.2fx)"
			% [script_time / 1000.0, native_time / 1000.0, float(script_time) / native_time]
		),
		"NativeMesher"
	)
	assert_gt(native_time, 0)


func _require_native_build_arrays() -> bool:
	if (
		not FileAccess.file_exists(EXTENSION_PATH)
		and not OS.has_environment("VOXEL_REQUIRE_NATIVE")
	):
		pending("Build voxel_native to exercise the native backend.")
		return false
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_arrays")
	assert_true(available, "The native extension must expose build_arrays.")
	return available


func _make_random_grid(
	palette: VoxelPalette, random: RandomNumberGenerator, sample: int
) -> VoxelGrid:
	var grid := VoxelGrid.new()
	var count := palette.materials.size()
	for id in range(1, count + 1):
		grid.set_voxel(VoxelGrid.position_of_index(id * 19), id)
	for index in 300 + sample * 25:
		var position := Vector3i(
			random.randi_range(-1, 32), random.randi_range(-1, 32), random.randi_range(-1, 32)
		)
		grid.set_voxel(position, random.randi_range(0, count))
	return grid


static func _build_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	var materials := VoxelMesher.PaletteTable.new(palette)
	var table := VoxelMesher._face_table.duplicate_for_thread()
	var result: Dictionary = ClassDB.class_call_static(
		NATIVE_CLASS,
		&"build_arrays",
		VoxelMesher.build_padded(grid, key),
		grid.get_chunk(key),
		materials.to_dictionaries(),
		table.to_dictionaries(),
		VOXEL_SIZE
	)
	return result


func _assert_same_arrays(actual: Dictionary, expected: Dictionary, fixture: String) -> void:
	for surface in ["opaque", "emissive", "water"]:
		assert_true(actual.has(surface), "%s has surface %s" % [fixture, surface])
		if not actual.has(surface):
			continue
		var arrays: Array = actual[surface]
		var reference: Array = expected[surface]
		assert_eq(arrays.size(), reference.size(), "%s %s slots" % [fixture, surface])
		for index in mini(arrays.size(), reference.size()):
			assert_true(
				var_to_bytes(arrays[index]) == var_to_bytes(reference[index]),
				"%s %s array %d is byte-identical" % [fixture, surface, index]
			)
