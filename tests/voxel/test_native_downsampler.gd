extends GutTest
## The native downsampler is the only path; these pin its coarse grid on fixtures, including the
## chunk order, so rebuilding an asset cannot silently shuffle a saved file.

const NATIVE_CLASS := &"VoxelDownsamplerNative"

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()


func test_native_class_registers() -> void:
	if not _native_available():
		return
	assert_true(ClassDB.class_exists(NATIVE_CLASS))
	assert_true(
		ClassDB.class_has_method(NATIVE_CLASS, &"downsample_chunks"),
		"VoxelDownsampler.downsample needs this method."
	)


func test_translated_terrain_has_the_same_coarse_chunks_in_save_order() -> void:
	if not _native_available():
		return
	var at_origin := VoxelDownsampler.downsample(_terrain_asset(Vector3i.ZERO))
	var translated := VoxelDownsampler.downsample(_terrain_asset(Vector3i(-3, 5, 7)))
	var keys: Array[Vector3i] = [
		Vector3i(-1, 0, -1), Vector3i(-1, 0, 0), Vector3i(0, 0, -1), Vector3i.ZERO
	]
	assert_eq(at_origin.grid.chunk_keys(), keys)
	assert_eq(translated.grid.chunk_keys(), keys)
	assert_eq(at_origin.grid.get_voxel(Vector3i.ZERO), palette.id_of(&"dirt"))
	for key in keys:
		assert_eq(translated.grid.get_chunk(key), at_origin.grid.get_chunk(key), "chunk %s" % key)


func test_tie_goes_to_first_material_met() -> void:
	if not _native_available():
		return
	var grass := palette.id_of(&"grass_tuft")
	var dirt := palette.id_of(&"dirt")
	assert_lt(grass, dirt, "the fixture needs the first-met material to differ from the lowest id")
	for first_met: int in [dirt, grass]:
		var other := grass if first_met == dirt else dirt
		var coarse := VoxelDownsampler.downsample(_tie_asset(first_met, other))
		assert_eq(
			coarse.grid.get_voxel(Vector3i.ZERO), first_met, "the first material met wins a tie"
		)


func test_hidden_filler_is_skipped_when_drawn_material_exists() -> void:
	if not _native_available():
		return
	var asset := _blank_asset(Vector3i(0, 0, 0))
	var hidden := _hidden_id()
	assert_ne(hidden, 0, "the palette needs a hidden material")
	asset.grid.fill_box(Vector3i(0, 0, 0), Vector3i(1, 1, 1), hidden)
	asset.grid.set_voxel(Vector3i(0, 0, 0), palette.id_of(&"bark"))
	asset.grid.fill_box(Vector3i(4, 0, 0), Vector3i(5, 1, 1), hidden)
	var coarse := VoxelDownsampler.downsample(asset)
	assert_eq(coarse.grid.voxel_count(), 2)
	assert_eq(coarse.grid.get_voxel(Vector3i.ZERO), palette.id_of(&"bark"))
	assert_eq(coarse.grid.get_voxel(Vector3i(2, 0, 0)), hidden)


func _native_available() -> bool:
	if not NativeExtension.has_native_method(NATIVE_CLASS, &"downsample_chunks"):
		if OS.has_environment("VOXEL_REQUIRE_NATIVE"):
			fail_test("The native downsampler must expose downsample_chunks.")
		else:
			pending("Build voxel_native to exercise the native backend.")
		return false
	return true


## Corner order is x, then y, then z: four of each material, `first_met` at corner 0.
func _tie_asset(first_met: int, other: int) -> VoxelAsset:
	var asset := _blank_asset(Vector3i(1, -1, 0))
	var ids := [first_met, other, other, first_met, other, first_met, first_met, other]
	for corner in 8:
		asset.grid.set_voxel(
			asset.pivot + Vector3i(corner & 1, (corner >> 1) & 1, corner >> 2), ids[corner]
		)
	return asset


func _hidden_id() -> int:
	for index in palette.materials.size():
		if palette.materials[index].hidden:
			return index + 1
	return 0


func _blank_asset(pivot: Vector3i) -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.name = &"probe"
	asset.palette = palette
	asset.pivot = pivot
	return asset


func _terrain_asset(pivot: Vector3i) -> VoxelAsset:
	var asset := _blank_asset(pivot)
	var grass := palette.id_of(&"grass_tuft")
	var dirt := palette.id_of(&"dirt")
	var stone := palette.id_of(&"river_stone")
	var water := palette.id_of(&"water")
	var random := RandomNumberGenerator.new()
	random.seed = 4711
	var low := pivot - Vector3i(40, 0, 48)
	for x in 96:
		for z in 96:
			var height := 12 + int(random.randi() % 3 == 0)
			var top := grass if random.randf() > 0.3 else dirt
			var column := low + Vector3i(x, 0, z)
			asset.grid.fill_box(column, column + Vector3i(0, height - 1, 0), dirt)
			asset.grid.set_voxel(column + Vector3i(0, height, 0), top)
			if x == 30:
				asset.grid.set_voxel(column + Vector3i(0, height, 0), 0)
			if x in range(60, 66):
				asset.grid.fill_box(
					column + Vector3i(0, height, 0), column + Vector3i(0, height + 1, 0), water
				)
	asset.grid.fill_box(low + Vector3i(10, 12, 10), low + Vector3i(14, 17, 13), stone)
	return asset
