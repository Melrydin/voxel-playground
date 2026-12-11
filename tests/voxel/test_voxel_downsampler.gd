extends GutTest
## The half-resolution copy only casts the shadows; it must sit exactly where the full asset is.

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()


func _asset(pivot: Vector3i = Vector3i.ZERO) -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.name = &"probe"
	asset.palette = palette
	asset.pivot = pivot
	return asset


func test_full_block_becomes_one_cell() -> void:
	var asset := _asset()
	asset.grid.fill_box(Vector3i(0, 0, 0), Vector3i(1, 1, 1), palette.id_of(&"bark"))
	var coarse := VoxelDownsampler.downsample(asset)
	assert_eq(coarse.grid.voxel_count(), 1)
	assert_eq(coarse.grid.get_voxel(Vector3i.ZERO), palette.id_of(&"bark"))
	assert_eq(coarse.pivot, Vector3i.ZERO)
	assert_eq(coarse.palette, palette)
	assert_eq(coarse.name, &"probe")


func test_sparse_block_stays_empty() -> void:
	var asset := _asset()
	asset.grid.fill_box(Vector3i(0, 0, 0), Vector3i(1, 0, 0), palette.id_of(&"bark"))
	asset.grid.set_voxel(Vector3i(0, 1, 0), palette.id_of(&"bark"))
	assert_eq(VoxelDownsampler.downsample(asset).grid.voxel_count(), 0, "3 of 8 is too few")


func test_cell_takes_most_frequent_drawn_material() -> void:
	var asset := _asset()
	asset.grid.fill_box(Vector3i(0, 0, 0), Vector3i(1, 0, 1), palette.id_of(&"pine_green"))
	asset.grid.set_voxel(Vector3i(0, 1, 0), palette.id_of(&"bark"))
	asset.grid.set_voxel(Vector3i(1, 1, 0), palette.id_of(&"hidden"))
	asset.grid.set_voxel(Vector3i(0, 1, 1), palette.id_of(&"hidden"))
	asset.grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"hidden"))
	var coarse := VoxelDownsampler.downsample(asset)
	assert_eq(coarse.grid.get_voxel(Vector3i.ZERO), palette.id_of(&"pine_green"))


func test_hidden_only_block_becomes_hidden() -> void:
	var asset := _asset()
	asset.grid.fill_box(Vector3i(0, 0, 0), Vector3i(1, 1, 1), palette.id_of(&"hidden"))
	var coarse := VoxelDownsampler.downsample(asset)
	assert_eq(coarse.grid.get_voxel(Vector3i.ZERO), palette.id_of(&"hidden"))


## Cells are cut from the pivot, so an odd pivot must not shift the copy by half a cell.
func test_lod_cells_cover_pivot_relative_blocks() -> void:
	var asset := _asset(Vector3i(3, 0, 5))
	var corner := Vector3i(3, 0, 5) + Vector3i(4, 2, -2)
	asset.grid.fill_box(corner, corner + Vector3i.ONE, palette.id_of(&"bark"))
	var coarse := VoxelDownsampler.downsample(asset)
	assert_eq(coarse.grid.voxel_count(), 1)
	assert_eq(coarse.grid.get_voxel(Vector3i(2, 1, -1)), palette.id_of(&"bark"))
