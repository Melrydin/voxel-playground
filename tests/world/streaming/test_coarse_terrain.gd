extends GutTest
## The coarse surface is found per full-height column, so ground that crosses a coarse chunk
## boundary in y still recolours only its real top cell.


func test_surface_colour_applies_only_to_the_top_cell_across_a_chunk_boundary() -> void:
	var palette := DefaultPalette.build()
	var surface := palette.id_of(&"meadow_light")
	var lower := palette.id_of(&"meadow_dark")
	var upper := palette.id_of(&"meadow_mid")
	var grid := VoxelGrid.new()
	# Coarse chunks split at coarse y 32 = fine y 64. Cell 31 (fine 62, 63) ties two ids and
	# the first met wins; a top found per chunk would recolour it from its upper layer.
	grid.fill_box(Vector3i(0, 62, 0), Vector3i(3, 62, 3), lower)
	grid.fill_box(Vector3i(0, 63, 0), Vector3i(3, 63, 3), upper)
	grid.fill_box(Vector3i(0, 64, 0), Vector3i(3, 64, 3), lower)
	grid.fill_box(Vector3i(0, 65, 0), Vector3i(3, 65, 3), surface)
	var coarse := CoarseTerrain.downsample(grid, palette, Vector3i.ZERO, 64).grid
	assert_eq(coarse.get_voxel(Vector3i(0, 31, 0)), lower, "interior cell keeps its majority")
	assert_eq(coarse.get_voxel(Vector3i(0, 32, 0)), surface, "top cell takes the surface colour")
	assert_eq(coarse.get_voxel(Vector3i(1, 32, 1)), surface)
