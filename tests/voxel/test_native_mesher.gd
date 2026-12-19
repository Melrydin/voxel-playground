extends GutTest

const Support = preload("res://tests/voxel/native_mesher_test_support.gd")
const NATIVE_CLASS := Support.NATIVE_CLASS


func test_extension_loads() -> void:
	if not NativeExtension.has_binary() and not OS.has_environment("VOXEL_REQUIRE_NATIVE"):
		pending("Build voxel_native to exercise the native backend.")
		return
	assert_true(ClassDB.class_exists(NATIVE_CLASS), "The native mesher must register.")


## Meshing must be deterministic across worker threads: the per-thread face table copies are
## the reason build_chunk_arrays is safe to call in parallel.
func test_parallel_calls_equal_serial() -> void:
	if not Support.require_native_build_arrays(self):
		return
	var jobs: Array[Callable] = []
	var expected: Array[Dictionary] = []
	var results: Array[Dictionary] = []
	results.resize(16)
	var random := RandomNumberGenerator.new()
	random.seed = 21853
	for index in results.size():
		var palette := DefaultPalette.build()
		var grid := Support.make_random_grid(palette, random, index)
		expected.append(Support.build_native(grid, palette, Vector3i.ZERO))
		jobs.append(Support.build_native.bind(grid, palette, Vector3i.ZERO))
	var run_one := func(index: int) -> void: results[index] = jobs[index].call()
	var task := WorkerThreadPool.add_group_task(run_one, jobs.size(), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for index in results.size():
		Support.assert_same_arrays(
			self, results[index], expected[index], "parallel chunk %d" % index
		)


## The native terrain columns are the only path now; this pins that they build the region's chunks.
func test_native_overworld_columns_build_region_chunks() -> void:
	if not Support.require_native_build_arrays(self):
		return
	assert_false(ClassDB.class_has_method(NATIVE_CLASS, &"build_overworld_columns"))
	var has_columns := OverworldTerrain._has_native_columns
	assert_true(has_columns, "The native extension must build Overworld columns.")
	if not has_columns:
		return
	var palette := DefaultPalette.build()
	var params := OverworldParams.new()
	params.map_size = 319
	var layout := OverworldLayout.new(params)
	var area := Rect2i(1, 161, 318, 159)
	var context := OverworldTerrain._make_context(VoxelGrid.new(), palette, params, layout, area)
	assert_false(OverworldTerrain._build_native_columns(context).is_empty())
	var built := VoxelGrid.new()
	OverworldTerrain.build_region(built, palette, params, layout, area)
	assert_false(built.chunk_keys().is_empty())
