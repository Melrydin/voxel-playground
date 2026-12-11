extends GutTest
## The terrain carries most of ref1's colour: yellow-green meadow in front, dark forest
## floor with undergrowth under the trees, a dark needle spot under every pine.

const PATH_RECT := Rect2i(24, 40, 16, 24)


func _params() -> DioramaParams:
	var params := DioramaParams.new()
	params.island_size = 64
	params.ground_y = 10
	return params


func _build(params: DioramaParams, placements: Array[AssetPlacement] = []) -> VoxelGrid:
	var grid := VoxelGrid.new()
	TerrainBuilder.build(
		grid, DefaultPalette.build(), params, WorldLayout.new(params), placements, PATH_RECT
	)
	return grid


func _ids(names: Array) -> Array:
	var palette := DefaultPalette.build()
	return names.map(func(material_name: StringName) -> int: return palette.id_of(material_name))


func test_meadow_uses_meadow_colours_and_is_hollow() -> void:
	var grid := _build(_params())
	assert_has(
		_ids([&"meadow_dark", &"meadow_mid", &"meadow_light"]), grid.get_voxel(Vector3i(50, 9, 50))
	)
	assert_eq(grid.get_voxel(Vector3i(32, 3, 20)), 0, "island interior is hollow")
	assert_gt(grid.get_voxel(Vector3i(0, 3, 20)), 0, "side wall exists")
	assert_gt(grid.get_voxel(Vector3i(63, 0, 63)), 0, "far corner wall exists")


func test_forest_floor_under_forest() -> void:
	var grid := _build(_params())
	var floor_ids := _ids(
		[&"forest_floor", &"forest_floor_dark", &"undergrowth", &"undergrowth_light"]
	)
	for x in range(2, 62, 6):
		assert_has(floor_ids, grid.get_voxel(Vector3i(x, 9, 3)), str(x))


func test_dark_spot_under_pines() -> void:
	var params := _params()
	var pine := AssetPlacement.new(&"pine_3", Vector3i(32, 10, 8), 0)
	var grid := _build(params, [pine] as Array[AssetPlacement])
	var dark: int = _ids([&"forest_floor_dark"])[0]
	for offset in [Vector3i.ZERO, Vector3i(6, 0, 0), Vector3i(0, 0, -6)]:
		assert_eq(grid.get_voxel(Vector3i(32, 9, 8) + offset), dark)
		assert_eq(grid.get_voxel(Vector3i(32, 10, 8) + offset), 0, "no plants under the crown")


func test_nothing_outside_island() -> void:
	var grid := _build(_params())
	assert_eq(grid.get_voxel(Vector3i(64, 9, 10)), 0)
	assert_eq(grid.get_voxel(Vector3i(-1, 9, 10)), 0)


func test_path_surface() -> void:
	var grid := _build(_params())
	assert_has(_ids([&"path", &"path_stone"]), grid.get_voxel(Vector3i(31, 9, 50)))


func test_no_tufts_on_path() -> void:
	var grid := _build(_params())
	for z in range(PATH_RECT.position.y + 4, PATH_RECT.end.y):
		assert_eq(grid.get_voxel(Vector3i(31, 10, z)), 0)


func test_deterministic_per_seed() -> void:
	assert_eq(_build(_params()).voxel_count(), _build(_params()).voxel_count())


func test_tufts_exist_on_meadow() -> void:
	var params := _params()
	params.grass_tuft_density = 0.3
	var grid := _build(params)
	var tufts := 0
	for x in range(40, 56):
		for z in range(44, 64):
			if grid.get_voxel(Vector3i(x, 10, z)) != 0 and not (x >= 20 and x < 44):
				tufts += 1
	assert_gt(tufts, 0)


func test_cache_key_changes_with_params() -> void:
	var params := DioramaParams.new()
	var key := params.cache_key()
	params.world_seed = 2
	assert_ne(params.cache_key(), key)
	params.world_seed = 1
	params.pine_spacing = 50
	assert_ne(params.cache_key(), key)
