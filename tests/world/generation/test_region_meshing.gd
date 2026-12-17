extends GutTest

var params: OverworldParams
var palette := DefaultPalette.build()


func before_all() -> void:
	params = OverworldParams.new()
	params.map_size = 256
	params.ground_y = 10
	params.forest_band = 30
	params.river_x = 0.3
	params.river_width = 20
	params.river_meander = 10
	params.puddle_count = 2
	params.terrain_region_chunks = 4


func test_region_of_floors_negative_keys() -> void:
	assert_eq(RegionMeshing.region_of(Vector3i(-1, 3, -9), 8), Vector3i(-1, 0, -2))
	assert_eq(RegionMeshing.region_of(Vector3i(7, -2, 8), 8), Vector3i(0, 0, 1))
	assert_eq(RegionMeshing.region_of(Vector3i(5, 0, 6), 3), Vector3i(1, 0, 2))


func test_group_by_region_negative_edge() -> void:
	var keys: Array[Vector3i] = [Vector3i(-1, 0, -1), Vector3i.ZERO]
	var regions := RegionMeshing.group_by_region(keys, 8)
	assert_eq(regions.size(), 2)
	assert_eq(regions[keys[0]], [keys[0]])
	assert_eq(regions[keys[1]], [keys[1]])


func test_region_matches_full_build() -> void:
	var grid := VoxelGrid.new()
	params.create_blueprint().build_terrain(grid, palette, [])
	for region in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var result := RegionBuild.build(params, palette, {}, {}, region)
		assert_eq(result.region, region)
		var full := _full_region_arrays(grid, region)
		assert_eq(_sorted_vertices(result.terrain), _sorted_vertices(full), str(region))
		var expected_count := 0
		for key in grid.chunk_keys():
			if RegionMeshing.region_of(key, 4) == Vector3i(region.x, 0, region.y):
				expected_count += grid.chunk_voxel_count(key)
		assert_eq(result.voxel_count, expected_count, str(region))


func _full_region_arrays(grid: VoxelGrid, region: Vector2i) -> Dictionary:
	var key := Vector3i(region.x, 0, region.y)
	var regions := RegionMeshing.group_by_region(grid.chunk_keys(), 4)
	var chunks: Array[Vector3i] = []
	chunks.assign(regions[key])
	return RegionMeshing.mesh_region(grid, palette, key, chunks, 4, params.voxel_size)


func _sorted_vertices(arrays: Dictionary) -> Array:
	var sorted := []
	for surface in ["opaque", "emissive", "water"]:
		if arrays[surface].is_empty():
			continue
		for vertex: Vector3 in arrays[surface][Mesh.ARRAY_VERTEX]:
			sorted.append([surface, vertex.snappedf(0.0001)])
	sorted.sort()
	return sorted
