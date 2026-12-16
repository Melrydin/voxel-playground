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
