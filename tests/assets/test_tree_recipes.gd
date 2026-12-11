extends GutTest
## The tree variants are built once and committed; these checks keep a recipe edit from
## shipping an empty, floating or leaking variant.

var palette: VoxelPalette
var built: Dictionary[StringName, VoxelAsset] = {}


func before_all() -> void:
	palette = DefaultPalette.build()
	for asset_name in AssetCatalog.names():
		if not String(asset_name).begins_with("cabin") and asset_name != &"factory_hall":
			built[asset_name] = AssetCatalog.build(asset_name, palette)


func _count(asset: VoxelAsset, material_name: StringName) -> int:
	var id := palette.id_of(material_name)
	var total := 0
	for key in asset.grid.chunk_keys():
		total += asset.grid.get_chunk(key).count(id)
	return total


func test_catalog_lists_tree_variants() -> void:
	for asset_name in [
		&"pine_1", &"pine_6", &"birch_1", &"birch_2", &"oak_1", &"oak_3", &"bush_1", &"bush_3"
	]:
		assert_true(AssetCatalog.names().has(asset_name), str(asset_name))


func test_variants_stand_on_the_ground_around_the_pivot() -> void:
	for asset_name in built:
		var asset := built[asset_name]
		var bounds := asset.grid.bounds()
		assert_gt(asset.grid.voxel_count(), 100, str(asset_name))
		assert_eq(bounds.position.y, 0.0, str(asset_name))
		assert_eq(asset.pivot, Vector3i.ZERO, str(asset_name))
		assert_true(bounds.position.x < 0 and bounds.end.x > 0, str(asset_name))
		assert_true(bounds.position.z < 0 and bounds.end.z > 0, str(asset_name))
		assert_same(asset.palette, palette)


func test_pines_have_distinct_heights_in_range() -> void:
	var heights := []
	for index in range(1, 7):
		var height := built[StringName("pine_%d" % index)].grid.bounds().size.y
		assert_between(height, 150.0, 320.0, "pine_%d" % index)
		assert_false(heights.has(height), "pine_%d repeats a height" % index)
		heights.append(height)


## ref1's pines are slender: much taller than wide.
func test_pines_are_slender() -> void:
	for index in range(1, 7):
		var size := built[StringName("pine_%d" % index)].grid.bounds().size
		assert_lt(maxf(size.x, size.z), size.y * 0.5, "pine_%d" % index)


func test_pines_use_green_pine_colours() -> void:
	for index in range(1, 7):
		var pine := built[StringName("pine_%d" % index)]
		for material_name in [&"pine_green", &"pine_green_dark", &"pine_green_light", &"bark"]:
			assert_gt(_count(pine, material_name), 0, "pine_%d %s" % [index, material_name])


## ref5's summer birch: white trunk with black marks, green tufts close to the trunk.
func test_birches_are_white_with_green_tufts_and_marks() -> void:
	for asset_name in [&"birch_1", &"birch_2"]:
		assert_gt(_count(built[asset_name], &"bark_birch"), 0)
		assert_gt(_count(built[asset_name], &"birch_leaves"), 0)
		assert_gt(_count(built[asset_name], &"birch_mark"), 10)
		assert_eq(_count(built[asset_name], &"birch_orange"), 0)


func test_pines_got_lighter() -> void:
	const PINE_6_BEFORE_SUMMER := 774265
	assert_lt(built[&"pine_6"].grid.voxel_count(), PINE_6_BEFORE_SUMMER)


## ref6/ref7: short, round leaf trees, wider than half their height.
func test_oaks_are_round_and_short() -> void:
	for asset_name in [&"oak_1", &"oak_2", &"oak_3"]:
		var size := built[asset_name].grid.bounds().size
		assert_lt(size.y, 120.0, str(asset_name))
		assert_gte(maxf(size.x, size.z), size.y * 0.5, str(asset_name))
		assert_gt(_count(built[asset_name], &"bark"), 0, str(asset_name))
		var leaves := 0
		for shade in [&"oak_leaves", &"oak_leaves_light", &"oak_leaves_dark"]:
			leaves += _count(built[asset_name], shade)
		assert_gt(leaves, 1000, str(asset_name))


## The dark holes in ref6/ref8's crowns are what make them read as leaves, not as balls.
func test_crowns_have_shadow_pockets() -> void:
	for asset_name in [&"oak_2", &"bush_2"]:
		assert_gte(_count_pockets(built[asset_name].grid), 20, str(asset_name))


func _count_pockets(grid: VoxelGrid) -> int:
	var bounds := grid.bounds()
	var pockets := 0
	for z in range(int(bounds.position.z), int(bounds.end.z)):
		for y in range(int(bounds.position.y), int(bounds.end.y)):
			for x in range(int(bounds.position.x), int(bounds.end.x)):
				var position := Vector3i(x, y, z)
				if grid.get_voxel(position) == 0 and _leafy_neighbours(grid, position) >= 4:
					pockets += 1
	return pockets


func _leafy_neighbours(grid: VoxelGrid, position: Vector3i) -> int:
	var count := 0
	for step in [
		Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK
	]:
		if grid.get_voxel(position + step) != 0:
			count += 1
	return count


func test_same_name_builds_the_same_asset() -> void:
	var again := AssetCatalog.build(&"pine_3", palette)
	assert_eq(again.grid.voxel_count(), built[&"pine_3"].grid.voxel_count())
	assert_eq(again.grid.bounds(), built[&"pine_3"].grid.bounds())


## No hidden filler voxel may touch open air, or it shows as a hole through the tree.
func test_hidden_filler_never_touches_air() -> void:
	var hidden := palette.id_of(&"hidden")
	for asset_name in built:
		var grid := built[asset_name].grid
		var exposed := 0
		for key in grid.chunk_keys():
			var data := grid.get_chunk(key)
			if not data.has(hidden):
				continue
			for index in data.size():
				if data[index] != hidden:
					continue
				var position := key * 32 + VoxelGrid.position_of_index(index)
				for step in [
					Vector3i.UP,
					Vector3i.DOWN,
					Vector3i.LEFT,
					Vector3i.RIGHT,
					Vector3i.FORWARD,
					Vector3i.BACK
				]:
					if grid.get_voxel(position + step) == 0:
						exposed += 1
		assert_eq(exposed, 0, str(asset_name))
