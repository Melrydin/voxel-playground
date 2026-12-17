extends GutTest
## Every placer keeps crowns apart by this reach, so it must cover the widest voxel.


func test_footprint_of_asset_is_its_widest_reach() -> void:
	var asset := VoxelAsset.new()
	asset.grid.set_voxel(Vector3i(-3, 0, 0), 1)
	asset.grid.set_voxel(Vector3i(0, 9, 7), 1)
	assert_eq(AssetPlacer.footprint_of(asset), 8)
