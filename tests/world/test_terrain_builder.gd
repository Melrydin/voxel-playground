extends GutTest

const PATH_RECT := Rect2i(24, 40, 16, 24)


func _params() -> DioramaParams:
	var params := DioramaParams.new()
	params.island_size = 64
	params.ground_y = 10
	return params


func _build(params: DioramaParams) -> VoxelGrid:
	var grid := VoxelGrid.new()
	TerrainBuilder.build(grid, DefaultPalette.build(), params, PATH_RECT)
	return grid


func test_surface_is_grass_and_hollow() -> void:
	var palette := DefaultPalette.build()
	var grid := _build(_params())
	var top := grid.get_voxel(Vector3i(10, 9, 10))
	var grass := [
		palette.id_of(&"grass_dark"), palette.id_of(&"grass_mid"), palette.id_of(&"grass_light")
	]
	assert_has(grass, top)
	assert_eq(grid.get_voxel(Vector3i(32, 3, 20)), 0, "island interior is hollow")
	assert_gt(grid.get_voxel(Vector3i(0, 3, 20)), 0, "side wall exists")
	assert_gt(grid.get_voxel(Vector3i(63, 0, 63)), 0, "far corner wall exists")


func test_nothing_outside_island() -> void:
	var grid := _build(_params())
	assert_eq(grid.get_voxel(Vector3i(64, 9, 10)), 0)
	assert_eq(grid.get_voxel(Vector3i(-1, 9, 10)), 0)


func test_path_surface() -> void:
	var palette := DefaultPalette.build()
	var grid := _build(_params())
	assert_has(
		[palette.id_of(&"path"), palette.id_of(&"path_stone")], grid.get_voxel(Vector3i(31, 9, 50))
	)


func test_no_tufts_on_path() -> void:
	var grid := _build(_params())
	for z in range(PATH_RECT.position.y + 4, PATH_RECT.end.y):
		assert_eq(grid.get_voxel(Vector3i(31, 10, z)), 0)


func test_deterministic_per_seed() -> void:
	assert_eq(_build(_params()).voxel_count(), _build(_params()).voxel_count())


func test_tufts_exist_on_grass() -> void:
	var params := _params()
	params.grass_tuft_density = 0.2
	var grid := _build(params)
	var tufts := 0
	for x in 64:
		if grid.get_voxel(Vector3i(x, 10, 5)) != 0:
			tufts += 1
	assert_gt(tufts, 0)


func test_cache_key_changes_with_params() -> void:
	var params := DioramaParams.new()
	var key := params.cache_key()
	params.world_seed = 2
	assert_ne(params.cache_key(), key)
	params.world_seed = 1
	params.moss_density = 0.5
	assert_ne(params.cache_key(), key)
