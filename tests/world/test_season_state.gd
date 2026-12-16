extends GutTest
## SeasonState decides which palette rows the shaders blend, when snow lies and when oaks
## drop their leaves; the year must wrap without a jump from winter to spring.


func test_rows_blend_summer_into_autumn() -> void:
	assert_eq(SeasonState.rows(1.25), Vector3(1, 2, 0.25))


func test_rows_wrap_winter_to_spring() -> void:
	var rows := SeasonState.rows(3.9)
	assert_eq(Vector2(rows.x, rows.y), Vector2(3, 0))
	assert_almost_eq(rows.z, 0.9, 0.0001)
	assert_eq(SeasonState.rows(4.1).x, 0.0)
	assert_eq(SeasonState.rows(-0.5).x, 3.0)


func test_snow_peaks_in_winter() -> void:
	assert_eq(SeasonState.snow_cover(3.1), 1.0)
	assert_eq(SeasonState.snow_cover(1.0), 0.0)
	assert_eq(SeasonState.snow_cover(2.7), 0.0)
	assert_eq(SeasonState.snow_cover(3.8), 0.0)
	assert_between(SeasonState.snow_cover(3.4), 0.1, 0.9)
	assert_between(SeasonState.snow_cover(2.9), 0.1, 0.9)


func test_leafless_window() -> void:
	assert_false(SeasonState.is_leafless(2.7))
	assert_true(SeasonState.is_leafless(2.8))
	assert_true(SeasonState.is_leafless(3.5))
	assert_false(SeasonState.is_leafless(3.6))
	assert_false(SeasonState.is_leafless(1.0))
	assert_true(SeasonState.is_leafless(7.0))


# Adjacent forest groups must not claim the same cell.
func test_perf_26_4() -> void:
	assert_eq(ForestProxy.group_key(Vector2i(511, 512), 512), Vector2i(0, 1))
	assert_eq(ForestProxy.group_key(Vector2i(-1, -513), 512), Vector2i(-1, -2))


# A building keeps its own meshes even if classified as a tree.
func test_perf_26_5() -> void:
	assert_false(ForestProxy.accepts(true, true))
	assert_false(ForestProxy.accepts(false, false))
	assert_true(ForestProxy.accepts(true, false))


# Unfinished groups keep their far casters, including when a member streams out again.
func test_forest_handover_requires_every_region_and_swaps_winter_mesh() -> void:
	var world := Node3D.new()
	add_child_autofree(world)
	var tiles := AssetTiles.new()
	tiles.tile_size = 256
	for asset in [&"oak_1", &"oak_1_bare", &"cabin"]:
		var mesh := ArrayMesh.new()
		var box := BoxMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
		tiles.full[asset] = mesh
		tiles.half[asset] = mesh
	var seasonal := SeasonalAssets.new()
	seasonal.remember(tiles.full, tiles.half)
	var forest := ForestStream.create(tiles, 512)
	var loaded: Dictionary[Vector2i, Node3D] = {}
	var first := _add_forest_test_region(
		world,
		tiles,
		[
			AssetPlacement.new(&"oak_1", Vector3i(124, 40, 124), 0),
			AssetPlacement.new(&"cabin", Vector3i(136, 40, 130), 0),
		]
	)
	loaded[Vector2i.ZERO] = first
	var tree := first.get_node("Far/oak_1_0_0") as MultiMeshInstance3D
	var building := first.get_node("Far/cabin_0_0") as MultiMeshInstance3D
	forest.include_region(world, Vector2i.ZERO, loaded, seasonal)
	assert_null(world.get_node_or_null("Forest_0_0"))
	assert_eq(tree.visibility_range_end, 0.0)
	assert_eq(tree.cast_shadow, AssetTiles.SHADOW_ON)
	for region: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		loaded[region] = _add_forest_test_region(world, tiles, [])
		forest.include_region(world, region, loaded, seasonal)
	var proxy := world.get_node("Forest_0_0") as MeshInstance3D
	assert_eq(proxy.visibility_range_begin, 100.0)
	assert_eq(tree.visibility_range_end, proxy.visibility_range_begin)
	assert_eq(tree.custom_aabb, proxy.custom_aabb)
	assert_eq(tree.cast_shadow, AssetTiles.SHADOW_ON)
	assert_eq(proxy.cast_shadow, AssetTiles.SHADOW_ON)
	assert_eq(building.visibility_range_end, 0.0)
	assert_eq(building.custom_aabb, AABB())
	var near := first.get_node("Near/oak_1_0_0") as MultiMeshInstance3D
	var shadow := first.get_node("Shadows/oak_1_0_0") as MultiMeshInstance3D
	assert_eq(near.custom_aabb, tree.custom_aabb)
	assert_eq(shadow.custom_aabb, tree.custom_aabb)
	assert_eq(tree.visibility_range_begin, near.visibility_range_end)
	assert_eq(tree.visibility_range_begin, shadow.visibility_range_end)
	var summer := proxy.mesh
	var summer_arrays := summer.surface_get_arrays(0)
	assert_between(summer.get_aabb().position.y, 1.99, 2.0001)
	assert_gt(summer.get_aabb().end.y, 2.0)
	var roots: PackedFloat32Array = summer_arrays[Mesh.ARRAY_CUSTOM0]
	assert_lt(Vector3(roots[0], roots[1], roots[2]).distance_to(Vector3(6.2, 2.0, 6.2)), 0.0001)
	seasonal.leafless = true
	forest.apply_season(seasonal)
	assert_ne(proxy.mesh, summer)
	assert_eq(proxy.custom_aabb, tree.custom_aabb)
	seasonal.leafless = false
	forest.apply_season(seasonal)
	assert_eq(proxy.mesh, summer)
	forest.exclude_region(Vector2i(1, 1), loaded)
	assert_false(proxy.visible)
	assert_eq(tree.visibility_range_end, 0.0)
	assert_eq(tree.custom_aabb, AABB())
	assert_eq(near.custom_aabb, AABB())
	assert_eq(shadow.custom_aabb, AABB())


func _add_forest_test_region(
	world: Node3D, tiles: AssetTiles, placements: Array[AssetPlacement]
) -> Node3D:
	var region := Node3D.new()
	world.add_child(region)
	var layers: Array[Node3D] = []
	for layer_name in ["Near", "Shadows", "Far"]:
		var layer := Node3D.new()
		layer.name = layer_name
		region.add_child(layer)
		layers.append(layer)
	tiles.spawn(layers[0], layers[1], layers[2], placements)
	return region
