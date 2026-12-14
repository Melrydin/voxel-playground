extends GutTest
## The native downsampler must give the GDScript reference's coarse grid byte for byte, or the
## look would depend on whether the binary is present.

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
		"Dispatch falls back to GDScript without this method."
	)


func test_terrain_like_grid_matches_reference() -> void:
	if not _native_available():
		return
	var asset := _terrain_asset(Vector3i(-3, 5, 7))
	_assert_same_coarse_grid(asset, "terrain at an odd, negative pivot")


func test_terrain_like_grid_matches_at_even_pivot() -> void:
	if not _native_available():
		return
	_assert_same_coarse_grid(_terrain_asset(Vector3i.ZERO), "terrain at pivot zero")


func test_lowered_threshold_matches_reference() -> void:
	if not _native_available():
		return
	_assert_same_coarse_grid(_terrain_asset(Vector3i(-3, 5, 7)), "terrain at threshold 4", 4)


func test_tie_goes_to_first_material_met() -> void:
	if not _native_available():
		return
	var grass := palette.id_of(&"grass_tuft")
	var dirt := palette.id_of(&"dirt")
	assert_lt(grass, dirt, "the fixture needs the first-met material to differ from the lowest id")
	for first_met: int in [dirt, grass]:
		var other := grass if first_met == dirt else dirt
		var asset := _tie_asset(first_met, other)
		_assert_same_coarse_grid(asset, "four against four, %d first" % first_met)
		var coarse := VoxelDownsampler.downsample_native(asset)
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
	_assert_same_coarse_grid(asset, "hidden filler")


func _native_available() -> bool:
	if not VoxelMesher.is_native_enabled() or not ClassDB.class_exists(NATIVE_CLASS):
		if OS.has_environment("VOXEL_REQUIRE_NATIVE"):
			fail_test("The native downsampler must register.")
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


func _assert_same_coarse_grid(
	asset: VoxelAsset, label: String, threshold: int = VoxelDownsampler.SOLID_THRESHOLD
) -> void:
	# Called directly, so a silent GDScript fallback in the dispatch cannot make this pass vacuously.
	var native := VoxelDownsampler.downsample_native(asset, threshold)
	var reference := VoxelDownsampler.downsample_gdscript(asset, threshold)
	assert_gt(reference.grid.voxel_count(), 0, "%s: the fixture must not be empty" % label)
	var keys := reference.grid.chunk_keys()
	# Saved files list chunks in this order, so rebuilding assets must not shuffle it.
	assert_eq(native.grid.chunk_keys(), keys, "%s: chunk order" % label)
	for key in keys:
		assert_eq(
			native.grid.get_chunk(key), reference.grid.get_chunk(key), "%s: chunk %s" % [label, key]
		)
