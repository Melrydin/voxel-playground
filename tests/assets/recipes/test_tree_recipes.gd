extends GutTest
## The tree variants are built once and committed; these checks keep a recipe edit from
## shipping an empty, floating or leaking variant.

var palette: VoxelPalette
var built: Dictionary[StringName, VoxelAsset] = {}


func before_all() -> void:
	palette = DefaultPalette.build()
	for asset_name in AssetCatalog.names():
		if String(asset_name).get_slice("_", 0) in ["pine", "birch", "oak", "bush"]:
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


func test_brown_trunks_have_both_dark_fissures_and_light_plates() -> void:
	for material_name in [&"bark_fissure", &"bark_ridge"]:
		assert_true(palette.has(material_name), str(material_name))
		if palette.has(material_name):
			for asset_name in [&"oak_1", &"oak_2", &"oak_3", &"pine_1", &"pine_6"]:
				assert_gt(_count(built[asset_name], material_name), 0, str(asset_name))


func test_birch_marks_break_across_multiple_rows() -> void:
	var grid := built[&"birch_1"].grid
	var mark := palette.id_of(&"birch_mark")
	var stepped_marks := 0
	for y in range(1, 150):
		for x in range(-2, 1):
			if grid.get_voxel(Vector3i(x, y, -2)) != mark:
				continue
			for offset in [Vector3i(1, 1, 0), Vector3i(1, -1, 0)]:
				if grid.get_voxel(Vector3i(x, y, -2) + offset) == mark:
					stepped_marks += 1
	assert_gt(stepped_marks, 0)


func test_oaks_have_broad_compact_crowns() -> void:
	for asset_name in [&"oak_1", &"oak_2", &"oak_3"]:
		var size := built[asset_name].grid.bounds().size
		assert_lt(size.y, 120.0, str(asset_name))
		assert_gte(maxf(size.x, size.z), size.y * 0.5, str(asset_name))
		assert_gt(_count(built[asset_name], &"bark"), 0, str(asset_name))
		var leaves := 0
		for shade in [&"oak_leaves", &"oak_leaves_light", &"oak_leaves_dark"]:
			leaves += _count(built[asset_name], shade)
		assert_gt(leaves, 1000, str(asset_name))


func test_oak_trunks_bend_and_fork_toward_the_crown() -> void:
	for asset_name in [&"oak_1", &"oak_2", &"oak_3"]:
		var grid := built[asset_name].grid
		var lower := _oak_wood_slice(grid, 7)
		var middle := _oak_wood_slice(grid, 18)
		var center_shift := lower.get_center().distance_to(middle.get_center())
		assert_gt(center_shift, 1.5, str(asset_name))
		var fork := _oak_wood_slice(grid, 30)
		assert_gt(maxi(fork.size.x, fork.size.y), 8, str(asset_name))


func _oak_wood_slice(grid: VoxelGrid, y: int) -> Rect2i:
	var bounds := grid.bounds()
	var bark_ids := [
		palette.id_of(&"bark"), palette.id_of(&"bark_fissure"), palette.id_of(&"bark_ridge")
	]
	var slice := Rect2i()
	for z in range(int(bounds.position.z), int(bounds.end.z)):
		for x in range(int(bounds.position.x), int(bounds.end.x)):
			if grid.get_voxel(Vector3i(x, y, z)) in bark_ids:
				var cell := Rect2i(x, z, 1, 1)
				slice = slice.merge(cell) if slice.has_area() else cell
	return slice


## The dark holes in ref6/ref8's crowns are what make them read as leaves, not as balls.
func test_crowns_have_shadow_pockets() -> void:
	for asset_name in [&"oak_2", &"bush_2"]:
		assert_gte(_count_pockets(built[asset_name].grid), 20, str(asset_name))


func test_exported_bushes_are_darker_than_the_meadow() -> void:
	var meadow := palette.get_def(palette.id_of(&"meadow_dark"))
	var brightness := meadow.color.srgb_to_linear().get_luminance()
	for folder in [PlaygroundParams.ASSET_FOLDER, PlaygroundParams.LOD_FOLDER]:
		for asset_name in PlaygroundParams.BUSHES:
			var path := String(folder).path_join(asset_name + ".vxa")
			var asset := VoxelAssetFile.load_file(path, palette)
			assert_not_null(asset, path)
			if asset == null:
				continue
			for material in asset.palette.materials:
				if not material.hidden:
					assert_lt(material.color.srgb_to_linear().get_luminance(), brightness, path)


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


## In winter the generator swaps each oak for its bare twin; any difference in the wood would
## make the trunk jump at the swap.
func test_bare_oak_has_no_leaves_and_same_trunk() -> void:
	var leaves: Array[int] = []
	for shade in TreeRecipes.OAK_LEAF_SHADES:
		leaves.append(palette.id_of(shade))
	for index in AssetCatalog.OAK_HEIGHTS.size():
		var full := built[StringName("oak_%d" % (index + 1))].grid
		var bare := built[StringName("oak_%d_bare" % (index + 1))].grid
		var wood := 0
		for key in full.chunk_keys():
			var full_chunk := full.get_chunk(key)
			var bare_chunk := bare.get_chunk(key)
			for voxel in full_chunk.size():
				var expected := 0 if full_chunk[voxel] in leaves else full_chunk[voxel]
				var actual := 0 if bare_chunk.is_empty() else bare_chunk[voxel]
				if actual != expected:
					fail_test("oak_%d_bare differs in chunk %s" % [index + 1, key])
					return
				wood += int(expected != 0)
		assert_eq(bare.voxel_count(), wood, "oak_%d_bare has nothing extra" % (index + 1))
		assert_gt(wood, 100)
