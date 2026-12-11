extends GutTest
## The factory hall is the largest asset (wider than a .vox model may be); it proves that
## big objects survive the recipe → .vxa → .gox path.

var palette: VoxelPalette
var hall: VoxelAsset
var counts: Dictionary


func before_all() -> void:
	palette = DefaultPalette.build()
	hall = AssetCatalog.build(&"factory_hall", palette)
	counts = {}
	for key in hall.grid.chunk_keys():
		var data := hall.grid.get_chunk(key)
		for id in palette.materials.size() + 1:
			counts[id] = counts.get(id, 0) + data.count(id)


func _count(material_name: StringName) -> int:
	return counts.get(palette.id_of(material_name), 0)


func test_factory_hall_exceeds_256() -> void:
	assert_gt(hall.grid.bounds().size.x, 256.0)


func test_pivot_sits_in_front_of_the_gate() -> void:
	assert_eq(hall.pivot, Vector3i.ZERO)
	assert_eq(hall.grid.get_voxel(Vector3i(3, 30, -3)), palette.id_of(&"wood_door"))
	assert_eq(hall.grid.get_voxel(Vector3i(3, 30, -1)), 0, "recess stays open")


func test_nothing_below_ground() -> void:
	assert_eq(hall.grid.bounds().position.y, 0.0)


func test_chimney_top_height() -> void:
	var chimney := (
		Vector3i(HallRecipe.CHIMNEY_CENTER.x, 0, HallRecipe.CHIMNEY_CENTER.y)
		+ HallRecipe.ASSET_ORIGIN
	)
	assert_gt(hall.grid.get_voxel(chimney + Vector3i(0, HallRecipe.CHIMNEY_HEIGHT - 1, 0)), 0)
	assert_eq(hall.grid.get_voxel(chimney + Vector3i(0, HallRecipe.CHIMNEY_HEIGHT + 1, 0)), 0)


func test_front_wall_has_brick_variation() -> void:
	var seen := {}
	for x in range(10, 120):
		seen[hall.grid.get_voxel(HallRecipe.ASSET_ORIGIN + Vector3i(x, 20, 159))] = true
	assert_true(seen.has(palette.id_of(&"brick")), "brick")
	assert_true(seen.has(palette.id_of(&"brick_dark")), "brick_dark")
	assert_true(seen.has(palette.id_of(&"mortar")), "mortar")


func test_hall_materials_present() -> void:
	assert_gt(_count(&"slate"), 1000)
	assert_gt(_count(&"moss"), 100)
	assert_gt(_count(&"window_glow"), 0)
	assert_gt(_count(&"ivy"), 0)
	assert_gt(_count(&"plaster"), 0)
	assert_gt(_count(&"timber"), 0)
	assert_gt(_count(&"firewood"), 0)
	assert_gt(_count(&"lantern_glow"), 0)


func test_moss_density_zero_means_no_moss() -> void:
	var bare := VoxelGrid.new()
	HallRecipe.build(bare, palette, Vector3i.ZERO, 1, 0.0, 0.4)
	for key in bare.chunk_keys():
		var data := bare.get_chunk(key)
		assert_false(
			data.has(palette.id_of(&"moss")) or data.has(palette.id_of(&"moss_light")), str(key)
		)
