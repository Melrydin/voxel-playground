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
	var tiles := _make_forest_tiles([&"oak_1", &"oak_1_bare", &"cabin"])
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
	forest.include_region(Vector2i.ZERO, loaded)
	assert_false(forest.busy())
	assert_null(world.get_node_or_null("Forest_0_0"))
	assert_eq(tree.visibility_range_end, 0.0)
	assert_eq(tree.cast_shadow, AssetTiles.SHADOW_ON)
	for region: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		loaded[region] = _add_forest_test_region(world, tiles, [])
		forest.include_region(region, loaded)
	assert_true(forest.busy())
	assert_eq(tree.visibility_range_end, 0.0)
	assert_true(await _activate_forest(forest, world, loaded, seasonal))
	var proxy := world.get_node_or_null("Forest_0_0") as MeshInstance3D
	assert_not_null(proxy)
	if proxy == null:
		return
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
	var bark := DefaultPalette.build().id_of(&"bark")
	assert_gt(_count_palette_vertices(proxy.mesh, bark), _count_palette_vertices(summer, bark))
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


func test_forest_rejects_unsupported_region_width_and_lod_distance() -> void:
	var tiles := AssetTiles.new()
	assert_null(ForestStream.create(tiles, 512), "240 does not divide 512")
	tiles.tile_size = 0
	assert_null(ForestStream.create(tiles, 512))
	tiles.tile_size = 256
	tiles.lod_distance = ForestProxy.START_DISTANCE
	assert_null(ForestStream.create(tiles, 512))
	assert_false(tiles.keep_forest_transforms)


# The corner group intersects one region. Its winter crowns wait for a free spawn slot.
func test_forest_truncated_group_waits_for_spawn_budget_and_keeps_winter_crowns() -> void:
	var world := WorldStreamer.new()
	add_child_autofree(world)
	world.set_process(false)
	world.spawn_budget_us = 1
	var tiles := _make_forest_tiles([&"pine_1", &"birch_1"])
	var seasonal := SeasonalAssets.new()
	var params := OverworldParams.new()
	params.map_size = 600
	world.setup(params, tiles, {}, seasonal)
	var forest := ForestStream.create(tiles, params.map_size)
	world.forest = forest
	var edge := Vector2i(2, 2)
	world._loaded[edge] = _add_forest_test_region(
		world,
		tiles,
		[
			AssetPlacement.new(&"pine_1", Vector3i(520, 40, 520), 0),
			AssetPlacement.new(&"birch_1", Vector3i(580, 40, 580), 0),
		]
	)
	forest.include_region(edge, world._loaded)
	var tasks := forest._jobs.keys()
	assert_eq(tasks.size(), 1)
	if tasks.is_empty():
		return
	var task: int = tasks[0]
	var deadline := Time.get_ticks_msec() + 3000
	while not WorkerThreadPool.is_task_completed(task) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	assert_true(WorkerThreadPool.is_task_completed(task))
	seasonal.leafless = true
	var region := RegionResult.new()
	region.terrain = {"opaque": [], "emissive": []}
	world._finished[region.region] = region
	world._spawn_some([region.region])
	assert_eq(world.last_spawned, 1)
	assert_null(world.get_node_or_null("Forest_1_1"))
	assert_true(world.busy())
	world._spawn_some([])
	var proxy := world.get_node_or_null("Forest_1_1") as MeshInstance3D
	assert_not_null(proxy)
	if proxy == null:
		return
	assert_false(world.busy())
	assert_eq(proxy.mesh, proxy.get_meta(ForestProxy.LEAFLESS_META))
	var palette := DefaultPalette.build()
	assert_gt(_count_palette_vertices(proxy.mesh, palette.id_of(&"pine_green")), 0)
	assert_gt(_count_palette_vertices(proxy.mesh, palette.id_of(&"birch_leaves")), 0)


# A completed worker can still hold the old tree data when a region returns at the same key.
func test_forest_discards_unloaded_group_even_when_key_is_loaded_again() -> void:
	var world := Node3D.new()
	add_child_autofree(world)
	var tiles := _make_forest_tiles([&"pine_1"])
	var forest := ForestStream.create(tiles, 256)
	var seasonal := SeasonalAssets.new()
	var region := Vector2i.ZERO
	var loaded: Dictionary[Vector2i, Node3D] = {
		region:
		_add_forest_test_region(
			world, tiles, [AssetPlacement.new(&"pine_1", Vector3i(40, 40, 40), 0)]
		),
	}
	forest.include_region(region, loaded)
	forest.exclude_region(region, loaded)
	loaded[region].queue_free()
	loaded[region] = _add_forest_test_region(
		world, tiles, [AssetPlacement.new(&"pine_1", Vector3i(100, 40, 100), 0)]
	)
	assert_false(await _activate_forest(forest, world, loaded, seasonal))
	assert_null(world.get_node_or_null("Forest_0_0"))
	var fresh_tree := loaded[region].get_node("Far/pine_1_0_0") as MultiMeshInstance3D
	assert_eq(fresh_tree.visibility_range_end, 0.0)
	forest.include_region(region, loaded)
	assert_true(await _activate_forest(forest, world, loaded, seasonal))
	assert_eq(fresh_tree.visibility_range_end, ForestProxy.START_DISTANCE)


func _activate_forest(
	forest: ForestStream,
	world: Node3D,
	loaded: Dictionary[Vector2i, Node3D],
	seasonal: SeasonalAssets
) -> bool:
	var deadline := Time.get_ticks_msec() + 3000
	while forest.busy() and Time.get_ticks_msec() < deadline:
		if forest.spawn_ready(world, loaded, seasonal):
			return true
		await get_tree().process_frame
	assert_false(forest.busy(), "worker completion timed out")
	forest.finish()
	return false


func _count_palette_vertices(mesh: Mesh, column: int) -> int:
	var uvs: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var count := 0
	for uv in uvs:
		count += int(uv.y == float(column))
	return count


func _make_forest_tiles(assets: Array[StringName]) -> AssetTiles:
	var tiles := AssetTiles.new()
	tiles.tile_size = 256
	var mesh := ArrayMesh.new()
	var box := BoxMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
	for asset in assets:
		tiles.full[asset] = mesh
		tiles.half[asset] = mesh
	return tiles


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
