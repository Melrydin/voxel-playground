extends GutTest
## Hollowing must only drop cubes nobody can see: the mesh stays byte for byte the same.

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()


func _count(grid: VoxelGrid, id: int) -> int:
	var total := 0
	for key in grid.chunk_keys():
		total += grid.get_chunk(key).count(id)
	return total


func _blob() -> VoxelGrid:
	var grid := VoxelGrid.new()
	grid.fill_ellipsoid(Vector3(30, 12, 6), Vector3(9, 7, 8), palette.id_of(&"pine_green"))
	grid.fill_ellipsoid(Vector3(33, 14, 6), Vector3(4, 4, 4), palette.id_of(&"bark"))
	grid.fill_ellipsoid(Vector3(30, 12, 6), Vector3(5, 3, 4), palette.id_of(&"hidden"))
	return grid


func _all_arrays(grid: VoxelGrid) -> Dictionary:
	var result := {}
	for key in grid.chunk_keys():
		result[key] = VoxelMesher.build_chunk_arrays(grid, palette, key, 0.05)
	return result


func test_solid_cube_keeps_skin_and_seal() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(6, 6, 6), palette.id_of(&"bark"))
	VoxelHollower.hollow(grid, palette)
	assert_eq(_count(grid, palette.id_of(&"bark")), 218, "the visible skin stays")
	assert_eq(_count(grid, palette.id_of(&"hidden")), 98, "one sealing layer behind it")
	assert_eq(grid.voxel_count(), 316, "the 3³ core is gone")


func test_hollowing_keeps_the_mesh() -> void:
	var grid := _blob()
	var before := _all_arrays(grid)
	var voxels_before := grid.voxel_count()
	VoxelHollower.hollow(grid, palette)
	assert_lt(grid.voxel_count(), voxels_before, "something was removed")
	var after := _all_arrays(grid)
	for key in before:
		for surface in ["opaque", "emissive"]:
			var old_arrays: Array = before[key][surface]
			var new_arrays: Array = after.get(key, {}).get(surface, [])
			assert_eq(new_arrays.size(), old_arrays.size(), "%s %s" % [key, surface])
			if old_arrays.is_empty() or new_arrays.is_empty():
				continue
			for index in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
				assert_eq(new_arrays[index], old_arrays[index], "%s %s %d" % [key, surface, index])


## Hidden filler next to air that was open before is a hole through the asset; the seal may
## only face the emptied inside.
func test_seal_never_faces_outside_air() -> void:
	var original := _blob()
	var grid := _blob()
	VoxelHollower.hollow(grid, palette)
	var hidden := palette.id_of(&"hidden")
	var sides: Array[Vector3i] = [
		Vector3i.RIGHT, Vector3i.LEFT, Vector3i.UP, Vector3i.DOWN, Vector3i.FORWARD, Vector3i.BACK
	]
	var holes := 0
	for key in grid.chunk_keys():
		var data := grid.get_chunk(key)
		for index in data.size():
			if data[index] != hidden:
				continue
			var position := key * VoxelGrid.CHUNK_SIZE + VoxelGrid.position_of_index(index)
			for side in sides:
				if original.get_voxel(position + side) == 0:
					holes += 1
	assert_eq(holes, 0)


func test_palette_without_hidden_leaves_grid_alone() -> void:
	var bare := VoxelPalette.new()
	var definition := VoxelMaterialDef.new()
	definition.name = &"stone"
	var id := bare.add(definition)
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(4, 4, 4), id)
	VoxelHollower.hollow(grid, bare)
	assert_eq(grid.voxel_count(), 125)
