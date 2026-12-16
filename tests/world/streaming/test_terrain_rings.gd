extends GutTest
## TerrainRings plans disjoint quadtree tiles around the focus. Focus and area are in fine voxels,
## tile keys are Vector3i(tile_x, level, tile_z) on a grid anchored at the world origin.

const BASE := 256


# Erste Grenze
func test_perf_24_1() -> void:
	assert_eq(TerrainRings.level_for(24.99, 5), 0)
	assert_eq(TerrainRings.level_for(25.0, 5), 1)


# Größte Stufe
func test_perf_24_2() -> void:
	assert_eq(TerrainRings.level_for(799.0, 5), 5)


# Leerer Ausschnitt
func test_perf_24_3() -> void:
	assert_true(TerrainRings.tiles(Vector2.ZERO, Rect2(), 2000, 3).is_empty())


# Keine feine Zwischenstufe
func test_perf_24_4() -> void:
	assert_eq(FarSurface.stride_voxels(3), 8)
	assert_eq(FarSurface.stride_voxels(5), 32)


# Gleicher Weltpunkt in zwei Jobs
func test_perf_24_5() -> void:
	var params := OverworldParams.new()
	assert_eq(
		FarSurface.sample(params, 256, 512),
		FarSurface.sample(params.duplicate() as OverworldParams, 256, 512)
	)


func test_split_rule_boundaries_double_per_level() -> void:
	for level in range(1, 5):
		var boundary := 25.0 * pow(2.0, level - 1)
		assert_eq(TerrainRings.level_for(boundary - 0.01, 5), level - 1)
		assert_eq(TerrainRings.level_for(boundary, 5), level)
	assert_eq(TerrainRings.level_for(10000.0, 3), 3, "the last level caps the result")
	assert_eq(TerrainRings.level_for(10000.0, 0), 0)


func test_area_off_the_map_gives_no_tiles() -> void:
	var area := Rect2(5000, 5000, 400, 400)
	assert_true(TerrainRings.tiles(Vector2(100, 100), area, 2000, 3).is_empty())


func test_every_tile_within_the_first_ring_is_finest() -> void:
	var focus := Vector2(10000, 10000)
	var tiles := TerrainRings.tiles(
		focus, Rect2(focus - Vector2.ONE * 3000, Vector2.ONE * 6000), 20000, 5
	)
	var finest := 0
	for tile in tiles:
		if _distance_to_tile(focus, tile) * TerrainRings.VOXEL_SIZE_M < TerrainRings.FIRST_RING_M:
			assert_eq(tile.y, 0, "tile %s is inside the first ring" % tile)
			finest += 1
	assert_gt(finest, 0)
	assert_true(tiles.has(Vector3i(39, 0, 39)), "the base tile under the focus is finest")


func test_covers_every_base_tile_once_in_both_map_sizes() -> void:
	for map_voxels in [2000, 20000]:
		var focus := Vector2(map_voxels * 0.4, map_voxels * 0.55)
		var area := Rect2(focus - Vector2(900, 500), Vector2(1800, 1000))
		_assert_exact_cover(TerrainRings.tiles(focus, area, map_voxels, 5), area, map_voxels)


func test_covers_whole_map_once_with_camera_at_the_edge() -> void:
	for map_voxels in [2000, 20000]:
		var focus := Vector2(0, 0)
		var area := Rect2(-500, -500, map_voxels + 1000, map_voxels + 1000)
		_assert_exact_cover(TerrainRings.tiles(focus, area, map_voxels, 5), area, map_voxels)
		focus = Vector2(map_voxels, map_voxels * 0.5)
		_assert_exact_cover(TerrainRings.tiles(focus, area, map_voxels, 5), area, map_voxels)


func test_neighbouring_tiles_differ_by_at_most_one_level() -> void:
	for map_voxels in [2000, 20000]:
		var focus := Vector2(map_voxels * 0.3, map_voxels * 0.7)
		var area := Rect2(0, 0, map_voxels, map_voxels)
		var tiles := TerrainRings.tiles(focus, area, map_voxels, 5)
		var owner_of := _owner_by_base_cell(tiles)
		for cell: Vector2i in owner_of:
			for step in [Vector2i(1, 0), Vector2i(0, 1)]:
				var neighbour: Vector2i = cell + step
				if owner_of.has(neighbour):
					var gap: int = absi(
						(owner_of[cell] as Vector3i).y - (owner_of[neighbour] as Vector3i).y
					)
					assert_lte(gap, 1, "cells %s and %s" % [cell, neighbour])


func test_far_aligned_tile_has_the_configured_maximum_level() -> void:
	var tiles := TerrainRings.tiles(Vector2.ZERO, Rect2(0, 0, 20000, 20000), 20000, 5)
	assert_true(tiles.has(Vector3i(2, 5, 2)), "far corner tile at level 5")
	assert_false(tiles.has(Vector3i(64, 0, 64)))
	for tile in tiles:
		assert_lte(tile.y, 5)


func test_summary_counts_tiles_and_base_cells_per_level() -> void:
	var tiles: Array[Vector3i] = [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(1, 1, 0)]
	assert_eq(TerrainRings.tiles_per_level(tiles, 2), [2, 1, 0])
	assert_eq(TerrainRings.cells_per_level(tiles, 2), [2, 4, 0])


func _distance_to_tile(point: Vector2, tile: Vector3i) -> float:
	var edge := float(BASE << tile.y)
	var rect := Rect2(tile.x * edge, tile.z * edge, edge, edge)
	return point.distance_to(point.clamp(rect.position, rect.end))


func _owner_by_base_cell(tiles: Array[Vector3i]) -> Dictionary:
	var owner_of := {}
	for tile in tiles:
		var span := 1 << tile.y
		for dz in span:
			for dx in span:
				var cell := Vector2i(tile.x * span + dx, tile.z * span + dz)
				assert_false(owner_of.has(cell), "base cell %s covered twice" % cell)
				owner_of[cell] = tile
	return owner_of


func _assert_exact_cover(tiles: Array[Vector3i], area: Rect2, map_voxels: int) -> void:
	var owner_of := _owner_by_base_cell(tiles)
	var clipped := area.intersection(Rect2(0, 0, map_voxels, map_voxels))
	var expected := 0
	for cell_z in ceili(map_voxels / float(BASE)):
		for cell_x in ceili(map_voxels / float(BASE)):
			var rect := Rect2(cell_x * BASE, cell_z * BASE, BASE, BASE)
			if rect.intersects(clipped):
				expected += 1
				assert_true(
					owner_of.has(Vector2i(cell_x, cell_z)),
					"base cell %d,%d missing" % [cell_x, cell_z]
				)
	for tile in tiles:
		var edge := float(BASE << tile.y)
		assert_true(
			Rect2(tile.x * edge, tile.z * edge, edge, edge).intersects(clipped),
			"%s is outside" % tile
		)
	assert_gte(owner_of.size(), expected)


func test_far_columns_match_four_fine_cutouts() -> void:
	var params := OverworldParams.new()
	var palette := DefaultPalette.build()
	var layout := OverworldLayout.new(params)
	var river := Vector2i(360, 512)
	var trail := Vector2i(1000, 1088)
	var meadow := Vector2i(800, 640)
	var forest := Vector2i(40, 640)
	assert_true(layout.is_river(river.x, river.y))
	assert_true(layout.is_on_path(trail.x, trail.y))
	assert_eq(layout.forest_strength(meadow.x, meadow.y), 0.0)
	assert_eq(layout.forest_strength(forest.x, forest.y), 1.0)
	for point in [river, trail, meadow, forest]:
		_assert_sample_matches_cutout(params, palette, layout, Rect2i(point, Vector2i.ONE).grow(2))


func test_far_columns_keep_puddles_banks_and_boulders() -> void:
	var params := OverworldParams.new()
	var palette := DefaultPalette.build()
	var layout := OverworldLayout.new(params)
	var puddle := layout.puddle_centres()[0]
	var stone := layout.river_stones()[8]
	var bank := Vector2i(roundi(layout.river_center(512) + params.river_width * 0.5), 512)
	assert_eq(FarSurface.sample(params, puddle.x, puddle.y), Vector2i(37, palette.id_of(&"water")))
	assert_eq(FarSurface.sample(params, stone.x, stone.y).x, 42)
	_assert_sample_matches_cutout(params, palette, layout, Rect2i(puddle, Vector2i.ONE).grow(24))
	_assert_sample_matches_cutout(params, palette, layout, Rect2i(stone, Vector2i.ONE).grow(7))
	_assert_sample_matches_cutout(params, palette, layout, Rect2i(bank, Vector2i.ONE).grow(7))


func test_level_zero_matches_region_build() -> void:
	var params := OverworldParams.new()
	params.map_size = 128
	var fine := RegionBuild.build(params, DefaultPalette.build(), {}, {}, Vector2i.ZERO)
	var tile := FarRegionBuild.build(params, Vector3i.ZERO)
	assert_eq(tile.key, Vector3i.ZERO)
	assert_eq(tile.main_samples, 0)
	assert_eq(tile.edge_samples, 0)
	assert_eq(tile.terrain, fine.terrain)


func test_level_one_keeps_step_walls_and_exact_water_top() -> void:
	var params := OverworldParams.new()
	params.map_size = 121
	params.river_x = 0.4
	params.ground_y = 63
	params.puddle_count = 0
	var tile := FarRegionBuild.build(params, Vector3i(0, 1, 0))
	var mesh := VoxelMeshArrays.build_mesh(tile.terrain, null, null)
	assert_not_null(mesh)
	assert_eq(tile.main_samples, 61 * 61)
	assert_eq(tile.layout_queries, tile.main_samples + tile.edge_samples)
	assert_eq(mesh.surface_get_name(1), &"water")
	var normals: PackedVector3Array = tile.terrain.opaque[Mesh.ARRAY_NORMAL]
	assert_true(normals.has(Vector3.LEFT) or normals.has(Vector3.RIGHT))
	_assert_river_top(tile, params)


func test_heightfield_reuses_grid_indices_and_counts_edges_separately() -> void:
	var params := OverworldParams.new()
	params.map_size = 2050
	var key := Vector3i(0, 3, 0)
	var tile := FarRegionBuild.build(params, key)
	assert_eq(tile.key, key)
	assert_eq(tile.area, Rect2i(0, 0, 2048, 2048))
	assert_eq(tile.main_samples, 257 * 257)
	assert_eq(tile.edge_samples, 4 * 256)
	assert_eq(tile.layout_queries, tile.main_samples + tile.edge_samples)
	var edge := Vector2i(2048, 4)
	assert_eq(tile.edge_columns[edge], FarSurface.sample(params, edge.x, edge.y))
	var mesh := VoxelMeshArrays.build_mesh(tile.terrain, null, null)
	assert_not_null(mesh)
	assert_eq(mesh.surface_get_name(0), &"opaque")
	assert_eq(mesh.surface_get_name(1), &"water")
	assert_gt(mesh.surface_get_array_index_len(0), mesh.surface_get_array_len(0) * 4)


func test_heightfield_keeps_water_flat_and_clips_at_the_map_edge() -> void:
	var params := OverworldParams.new()
	params.map_size = 1037
	params.river_x = 0.99
	params.river_width = 16
	params.river_meander = 0
	params.terrain_color8 = false
	var tile := FarRegionBuild.build(params, Vector3i(1, 2, 0))
	assert_eq(tile.area, Rect2i(1024, 0, 13, 1024))
	assert_eq(tile.main_samples, 5 * 257)
	var x_end := 13 * params.voxel_size
	for surface in [tile.terrain.opaque, tile.terrain.water]:
		if surface.is_empty():
			continue
		for point: Vector3 in surface[Mesh.ARRAY_VERTEX]:
			assert_true(point.x >= 0.0 and point.x <= x_end + 0.00001)
	_assert_river_top(tile, params)
	var empty := FarRegionBuild.build(params, Vector3i(2, 2, 0))
	assert_eq(empty.layout_queries, 0)
	assert_true(empty.terrain.opaque.is_empty())
	assert_true(empty.terrain.water.is_empty())


func _assert_sample_matches_cutout(
	params: OverworldParams, palette: VoxelPalette, layout: OverworldLayout, area: Rect2i
) -> void:
	var fine := VoxelGrid.new()
	var sampler := FarSurface.new(params, palette, area)
	OverworldTerrain.build_region(fine, palette, params, layout, area)
	var tuft := palette.id_of(&"grass_tuft")
	var flowers: Array[int] = []
	for name in TerrainBuilder.FLOWERS:
		flowers.append(palette.id_of(name))
	var compared := 0
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			for y in range(
				params.ground_y + TerrainBuilder.TUFT_MAX_HEIGHT, params.ground_y - 4, -1
			):
				var id := fine.get_voxel(Vector3i(x, y, z))
				if id != 0 and id != tuft and not flowers.has(id):
					assert_eq(sampler.sample_column(x, z), Vector2i(y, id), "%d,%d" % [x, z])
					compared += 1
					break
	assert_eq(compared, area.get_area(), "every fine column has a surface to compare")
	assert_eq(sampler.layout_queries, area.get_area())


func _assert_river_top(tile: Dictionary, params: OverworldParams) -> void:
	assert_false(tile.terrain.water.is_empty())
	var normals: PackedVector3Array = tile.terrain.water[Mesh.ARRAY_NORMAL]
	var vertices: PackedVector3Array = tile.terrain.water[Mesh.ARRAY_VERTEX]
	var river_top := (params.ground_y - 1) * params.voxel_size
	for index in vertices.size():
		if normals[index] == Vector3.UP:
			assert_almost_eq(vertices[index].y, river_top, 0.000001)


func test_far_column_does_not_depend_on_earlier_queries_or_area() -> void:
	var params := OverworldParams.new()
	var palette := DefaultPalette.build()
	var layout := OverworldLayout.new(params)
	var puddle := layout.puddle_centres()[0]
	var stone := layout.river_stones()[8]
	var warm := FarSurface.new(params, palette, Rect2i(0, 0, params.map_size, params.map_size))
	for warmup in [Vector2i(5, 700), Vector2i(900, 40), stone, puddle]:
		warm.sample_column(warmup.x, warmup.y)
	for point in [puddle, stone, Vector2i(360, 512), Vector2i(1000, 1088)]:
		var cold := FarSurface.new(params, palette, Rect2i(point, Vector2i.ONE))
		assert_eq(
			warm.sample_column(point.x, point.y), cold.sample_column(point.x, point.y), "%s" % point
		)
