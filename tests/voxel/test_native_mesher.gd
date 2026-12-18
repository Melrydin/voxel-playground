extends GutTest

const Support = preload("res://tests/voxel/native_mesher_test_support.gd")
const NATIVE_CLASS := Support.NATIVE_CLASS
const VOXEL_SIZE := Support.VOXEL_SIZE


func test_perf_21_4() -> void:
	if not _require_build_packed():
		return
	assert_true(
		PackedChunk.build(VoxelGrid.new(), DefaultPalette.build(), Vector3i.ZERO).opaque.is_empty()
	)


func test_perf_21_5() -> void:
	if not _require_build_packed():
		return
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	assert_eq(PackedChunk.build(grid, palette, Vector3i.ZERO).opaque.size(), 48)


## Pins the native packed stream on a fixture that mixes opaque, hidden, water and glow:
## without the GDScript reference these values are the output guard.
func test_packed_native_records_and_expansion() -> void:
	if not _require_build_packed():
		return
	var palette := DefaultPalette.build()
	_remap_brick(palette)
	var key := Vector3i(-1, 1, 2)
	var grid := _make_packed_fixture(palette, key)
	var packed := PackedChunk.build(grid, palette, key)
	var first := QuadCodec.unpack(packed.opaque.slice(0, QuadCodec.BYTE_SIZE))
	assert_eq(first.cell, Vector3i(4, 4, 4))
	assert_eq(first.column, 255)
	assert_eq(first.ao, PackedInt32Array([2, 3, 3, 3]))
	assert_true(first.flip)
	assert_false(packed.emissive.is_empty())
	assert_false(packed.water.is_empty())
	assert_false(packed.requires_classic)
	var expanded := PackedChunk.expand(packed, VOXEL_SIZE)
	for surface in ["opaque", "emissive", "water"]:
		assert_false(expanded[surface].is_empty(), "%s expands" % surface)


func test_packed_conflicting_variations_require_classic_arrays() -> void:
	if not _require_build_packed():
		return
	var palette := DefaultPalette.build()
	var brick := palette.id_of(&"brick")
	var water := palette.id_of(&"water")
	palette.color_ids.resize(water + 1)
	palette.color_ids[brick] = 255
	palette.color_ids[water] = 255
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, brick)
	grid.set_voxel(Vector3i.ONE * 3, water)
	var packed := PackedChunk.build(grid, palette, Vector3i.ZERO)
	assert_true(packed.requires_classic)
	assert_true(PackedChunk.expand(packed, VOXEL_SIZE).is_empty())


func test_packed_native_failure_normalizes_to_classic_shape() -> void:
	var result := PackedChunk.normalize_native_result({})
	assert_true(result.requires_classic)
	assert_true(result.opaque.is_empty() and result.emissive.is_empty() and result.water.is_empty())
	assert_true(result.variations.is_empty())
	assert_true(PackedChunk.expand(result, VOXEL_SIZE).is_empty())


func test_packed_expand_rejects_malformed_record() -> void:
	var data := {
		"opaque": PackedByteArray([1, 2, 3]),
		"emissive": PackedByteArray(),
		"water": PackedByteArray(),
		"variations": {},
		"requires_classic": false,
	}
	assert_true(PackedChunk.expand(data, VOXEL_SIZE).is_empty())
	assert_push_error("malformed packed record")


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
	var has_columns := ClassDB.class_has_method(NATIVE_CLASS, &"build_overworld_columns")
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


func _require_build_packed() -> bool:
	if not Support.require_native_build_arrays(self):
		return false
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_packed")
	assert_true(available, "The native extension must expose build_packed.")
	return available


static func _remap_brick(palette: VoxelPalette) -> void:
	var brick := palette.id_of(&"brick")
	palette.color_ids.resize(brick + 1)
	palette.color_ids[brick] = 255


static func _make_packed_fixture(palette: VoxelPalette, key: Vector3i) -> VoxelGrid:
	var grid := VoxelGrid.new()
	var origin := key * VoxelGrid.CHUNK_SIZE
	var brick := palette.id_of(&"brick")
	grid.set_voxel(origin + Vector3i(4, 4, 4), brick)
	grid.set_voxel(origin + Vector3i(5, 3, 3), palette.id_of(&"hidden"))
	grid.fill_box(origin + Vector3i(8, 8, 8), origin + Vector3i(11, 9, 10), brick)
	grid.fill_box(
		origin + Vector3i(17, 8, 8), origin + Vector3i(18, 8, 10), palette.id_of(&"water")
	)
	grid.set_voxel(origin + Vector3i(24, 8, 8), palette.id_of(&"window_glow"))
	grid.set_voxel(origin + Vector3i(31, 8, 8), brick)
	grid.set_voxel(origin + Vector3i(32, 8, 8), palette.id_of(&"hidden"))
	return grid
