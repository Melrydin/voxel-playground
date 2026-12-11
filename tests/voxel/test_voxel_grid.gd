extends GutTest


func test_set_get_roundtrip() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(5, 6, 7), 3)
	assert_eq(grid.get_voxel(Vector3i(5, 6, 7)), 3)
	assert_eq(grid.get_voxel(Vector3i(5, 6, 8)), 0)


## Chunk keys must use floor division, or -1 lands in chunk 0 and overwrites voxel 31.
func test_negative_coordinates() -> void:
	assert_eq(VoxelGrid.chunk_key_of(Vector3i(-1, 0, 31)), Vector3i(-1, 0, 0))
	assert_eq(VoxelGrid.chunk_key_of(Vector3i(-33, 32, 0)), Vector3i(-2, 1, 0))
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(-1, -1, -1), 2)
	assert_eq(grid.get_voxel(Vector3i(-1, -1, -1)), 2)
	assert_eq(grid.get_voxel(Vector3i(31, 31, 31)), 0)


func test_empty_writes_create_no_chunks() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(100, 0, 0), 0)
	assert_eq(grid.chunk_keys().size(), 0)


func test_fill_box_inclusive_and_unordered() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(3, 3, 3), Vector3i(0, 0, 0), 1)
	assert_eq(grid.voxel_count(), 64)


func test_fill_box_spans_chunks() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(30, 0, 0), Vector3i(33, 0, 0), 1)
	assert_eq(grid.chunk_keys().size(), 2)


func test_fill_ellipsoid_only_empty() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ZERO, 9)
	grid.fill_ellipsoid(Vector3.ZERO, Vector3(2.0, 2.0, 2.0), 1, true)
	assert_eq(grid.get_voxel(Vector3i.ZERO), 9)
	assert_eq(grid.get_voxel(Vector3i(1, 0, 0)), 1)


func test_fill_ellipsoid_respects_radii() -> void:
	var grid := VoxelGrid.new()
	grid.fill_ellipsoid(Vector3.ZERO, Vector3(4.0, 1.0, 1.0), 1)
	assert_eq(grid.get_voxel(Vector3i(4, 0, 0)), 1)
	assert_eq(grid.get_voxel(Vector3i(0, 2, 0)), 0)


func test_get_chunk_index_layout() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 2, 3), 7)
	var data := grid.get_chunk(Vector3i.ZERO)
	assert_eq(data[1 + 2 * 32 + 3 * 32 * 32], 7)
	assert_eq(grid.get_chunk(Vector3i(5, 5, 5)).size(), 0)


func test_bounds_cover_all_voxels() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(-3, 0, 5), 1)
	grid.set_voxel(Vector3i(40, 7, 5), 1)
	assert_eq(grid.bounds(), AABB(Vector3(-3, 0, 5), Vector3(44, 8, 1)))
	assert_eq(VoxelGrid.new().bounds().size, Vector3.ZERO)


func test_erase_chunk_removes_its_voxels() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(0, -1, 0), 1)
	grid.set_voxel(Vector3i(0, 0, 0), 1)
	grid.erase_chunk(Vector3i(0, -1, 0))
	assert_eq(grid.get_voxel(Vector3i(0, -1, 0)), 0)
	assert_eq(grid.voxel_count(), 1)


## The overlay counts only cubes that can be drawn; hidden filler is not one.
func test_drawn_voxel_count_skips_hidden() -> void:
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(2, 2, 2), palette.id_of(&"bark"))
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"hidden"))
	assert_eq(grid.drawn_voxel_count(palette), 26)
