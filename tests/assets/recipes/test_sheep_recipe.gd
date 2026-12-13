extends GutTest
## creature.gdshader swings every vertex below LEG_TOP: a wool voxel down there would swing
## with the legs, a leg voxel above it would tear off the hip.

var palette: VoxelPalette
var sheep: VoxelAsset


func before_all() -> void:
	palette = DefaultPalette.build()
	sheep = AssetCatalog.build(&"sheep", palette)


func _voxels(asset: VoxelAsset) -> Array[Vector3i]:
	var found: Array[Vector3i] = []
	for key in asset.grid.chunk_keys():
		var chunk := asset.grid.get_chunk(key)
		for index in chunk.size():
			if chunk[index] != 0:
				found.append(key * VoxelGrid.CHUNK_SIZE + VoxelGrid.position_of_index(index))
	return found


func test_sheep_legs_only_below_leg_top() -> void:
	var columns: Dictionary[Vector2i, bool] = {}
	for voxel in _voxels(sheep):
		if voxel.y < SheepRecipe.LEG_TOP:
			columns[Vector2i(voxel.x, voxel.z)] = true
	assert_eq(columns.size(), 16, "four legs of 2 × 2 voxels")
	for column in columns:
		assert_ne(
			sheep.grid.get_voxel(Vector3i(column.x, 0, column.y)), 0, "leg %s stands" % column
		)
		for y in SheepRecipe.LEG_TOP:
			assert_ne(
				sheep.grid.get_voxel(Vector3i(column.x, y, column.y)), 0, "leg %s is whole" % column
			)


## Next to a 1.8 m villager a sheep stands about waist high.
func test_sheep_is_waist_high_and_faces_forward() -> void:
	var bounds := sheep.grid.bounds()
	assert_between(bounds.size.y * 0.05, 0.7, 0.9)
	assert_between(bounds.size.z * 0.05, 0.75, 0.95)
	assert_lt(bounds.size.x, bounds.size.z)
	var head := palette.id_of(&"wool_dark")
	var front_head := 0
	for voxel in _voxels(sheep):
		if sheep.grid.get_voxel(voxel) == head and voxel.y >= SheepRecipe.LEG_TOP:
			front_head += 1 if voxel.z > 0 else -1
	assert_gt(front_head, 0, "the dark face is at +z")


func test_catalog_lists_sheep_and_pen() -> void:
	assert_has(AssetCatalog.names(), &"sheep")
	assert_has(AssetCatalog.names(), &"sheep_pen")


func test_pen_has_a_post_at_every_corner() -> void:
	var pen := AssetCatalog.build(&"sheep_pen", palette)
	var post := palette.id_of(&"log_dark")
	var line := PenRecipe.HALF - Vector2i(2, 2)
	for corner in [
		Vector2i(-line.x, -line.y),
		Vector2i(line.x, -line.y),
		Vector2i(-line.x, line.y),
		Vector2i(line.x, line.y)
	]:
		var top := Vector3i(corner.x, PenRecipe.POST_TOP, corner.y)
		assert_eq(pen.grid.get_voxel(top), post, "post at %s" % corner)


## The body is an ellipsoid whose underside rises away from its middle; a leg that stops at
## LEG_TOP hangs in the air below it.
func test_every_leg_reaches_the_wool() -> void:
	var wool := palette.id_of(&"wool")
	for leg_x in SheepRecipe.LEG_X:
		for leg_z in SheepRecipe.LEG_Z:
			for column in [Vector2i(leg_x, leg_z), Vector2i(leg_x + 1, leg_z + 1)]:
				var y := 0
				while sheep.grid.get_voxel(Vector3i(column.x, y, column.y)) not in [0, wool]:
					y += 1
				assert_eq(
					sheep.grid.get_voxel(Vector3i(column.x, y, column.y)),
					wool,
					"leg %s gap at y %d" % [column, y]
				)
