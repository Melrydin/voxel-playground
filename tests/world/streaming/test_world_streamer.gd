extends GutTest
## The streamer keeps only the regions around the focus in the scene. A region that is wrong
## here either leaves a hole under the camera, piles up regions the camera has left, or
## stalls a frame by spawning too much at once.

const ASSET_CACHE := "user://voxel_cache_test_stream_assets"
const MAX_FRAMES := 900


func after_all() -> void:
	MeshCache.clear_all(ASSET_CACHE)
	MeshCache.clear_all(ASSET_CACHE + AssetLibrary.LOD_CACHE_SUFFIX)


## 512 voxels = 25.6 m, regions of 128 voxels = 6.4 m: a 4 × 4 map.
static func _params() -> OverworldParams:
	var params := OverworldParams.new()
	params.map_size = 512
	params.ground_y = 10
	params.forest_band = 60
	params.river_x = 0.3
	params.river_width = 20
	params.river_meander = 10
	params.puddle_count = 2
	params.terrain_region_chunks = 4
	params.asset_tile_size = 128
	params.view_radius = 3.0
	return params


func _streamer(
	spawns_per_frame: int = 2, shadow_distance: float = 20.0, materials: Dictionary = {}
) -> WorldStreamer:
	var streamer := WorldStreamer.new()
	streamer.spawns_per_frame = spawns_per_frame
	var params := _params()
	params.terrain_shadow_distance = shadow_distance
	streamer.setup(params, AssetTiles.new(), materials, SeasonalAssets.new())
	return streamer


func _settle(streamer: WorldStreamer) -> void:
	for frame in MAX_FRAMES:
		await get_tree().process_frame
		if streamer.pending_in_view() == 0 and not streamer.busy():
			return
	fail_test("streamer did not settle")


func _sorted(regions: Array[Vector2i]) -> Array[Vector2i]:
	var copy := regions.duplicate()
	copy.sort()
	return copy


func test_streamer_shows_wanted_regions() -> void:
	var streamer := _streamer()
	streamer.focus = Vector2(6.4, 6.4)
	add_child_autofree(streamer)
	await _settle(streamer)
	var expected: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	assert_eq(_sorted(streamer.loaded_regions()), _sorted(expected))
	assert_eq(streamer.get_child_count(), 4)
	assert_not_null(streamer.get_node_or_null("region_1_1/Terrain"))


func test_moving_focus_frees_old_regions() -> void:
	var streamer := _streamer()
	streamer.focus = Vector2(6.4, 6.4)
	add_child_autofree(streamer)
	await _settle(streamer)
	streamer.focus = Vector2(20.0, 20.0)
	await _settle(streamer)
	var expected: Array[Vector2i] = [Vector2i(2, 2), Vector2i(3, 2), Vector2i(2, 3), Vector2i(3, 3)]
	assert_eq(_sorted(streamer.loaded_regions()), _sorted(expected))
	await get_tree().process_frame
	assert_eq(streamer.get_child_count(), 4, "the old regions are freed")


func test_region_finished_after_leaving_is_dropped() -> void:
	var streamer := _streamer()
	streamer.measure = true
	var shown: Array[Vector2i] = []
	streamer.region_shown.connect(func(region: Vector2i) -> void: shown.append(region))
	streamer.focus = Vector2(1.0, 1.0)
	add_child_autofree(streamer)
	await get_tree().process_frame
	assert_true(streamer.busy(), "the corner region was submitted")
	streamer.focus = Vector2(12.8, 1.0)
	await _settle(streamer)
	assert_does_not_have(shown, Vector2i(0, 0))
	assert_null(streamer.get_node_or_null("region_0_0"))
	assert_eq(streamer.region_counts().discarded, 1)


func test_spawn_budget_per_frame() -> void:
	var streamer := _streamer(2)
	var per_frame: Dictionary[int, int] = {}
	streamer.region_shown.connect(
		func(_region: Vector2i) -> void:
			var frame := Engine.get_process_frames()
			per_frame[frame] = per_frame.get(frame, 0) + 1
	)
	streamer.focus = Vector2(12.8, 12.8)
	streamer.view_radius = 30.0
	add_child_autofree(streamer)
	await _settle(streamer)
	var total := 0
	for frame in per_frame:
		assert_lte(per_frame[frame], 2, "frame %d" % frame)
		total += per_frame[frame]
	assert_eq(total, 16)


func _generator(params: OverworldParams) -> WorldGenerator:
	var generator := WorldGenerator.new()
	generator.params = params
	generator.use_cache = false
	generator.asset_cache_root = ASSET_CACHE
	generator.obsolete_cache_roots = []
	return generator


func _oak_tiles(streamer: WorldStreamer) -> Array[MultiMeshInstance3D]:
	var found: Array[MultiMeshInstance3D] = []
	for region in streamer.get_children():
		for layer in ["Near", "Shadows", "Far"]:
			for tile in region.get_node(layer).get_children():
				if String(tile.get_meta(SeasonalAssets.ASSET_META, &"")).begins_with("oak_"):
					found.append(tile)
	return found


## A streaming world has no global chunk or asset layers; the generator hands everything to
## the streamer, keeps the palette and the water's current, and still plans the agents' world.
func test_streaming_generator_starts_a_streamer() -> void:
	var params := _params()
	params.view_radius = 30.0
	var generator := _generator(params)
	add_child_autofree(generator)
	var streamer: WorldStreamer = generator.get_node("WorldStreamer")
	await _settle(streamer)
	assert_null(generator.get_node_or_null("Chunks"))
	assert_null(generator.get_node_or_null("Assets"))
	assert_not_null(generator.last_plan)
	assert_eq(streamer.loaded_regions().size(), 16)
	var water := 0
	for region in streamer.get_children():
		var terrain := region.get_node("Terrain") as MeshInstance3D
		for surface in terrain.mesh.get_surface_count():
			if terrain.mesh.surface_get_name(surface) == "water":
				var material := terrain.get_surface_override_material(surface) as ShaderMaterial
				assert_not_null(material.get_shader_parameter(&"flow_map"))
				water += 1
	assert_gt(water, 0, "the river crosses some regions")


## The overworld places only oaks, bushes and three buildings; meshing the pines, birches and
## the factory hall as well cost hundreds of MB of video memory.
func test_streaming_generator_meshes_only_placeable_assets() -> void:
	var params := _params()
	params.view_radius = 30.0
	var generator := _generator(params)
	add_child_autofree(generator)
	var streamer: WorldStreamer = generator.get_node("WorldStreamer")
	var names := streamer.tiles.full.keys()
	assert_does_not_have(names, &"factory_hall")
	assert_does_not_have(names, &"pine_1")
	assert_has(names, &"cabin")
	assert_has(names, &"oak_1_bare")
	assert_does_not_have(streamer.tiles.half.keys(), &"factory_hall")


## Winter must reach regions already shown and regions that appear later.
func test_leafless_reaches_loaded_and_new_regions() -> void:
	var generator := _generator(_params())
	add_child_autofree(generator)
	var streamer: WorldStreamer = generator.get_node("WorldStreamer")
	streamer.view_radius = 9.0
	await _settle(streamer)
	var leafy := _oak_tiles(streamer).size()
	generator.set_leafless(true)
	streamer.view_radius = 30.0
	await _settle(streamer)
	assert_eq(streamer.loaded_regions().size(), 16)
	var oaks := _oak_tiles(streamer)
	assert_gt(leafy, 0, "some oaks were shown in summer")
	assert_gt(oaks.size(), leafy, "more oaks appeared in winter")
	for tile in oaks:
		var asset: StringName = tile.get_meta(SeasonalAssets.ASSET_META)
		var bare := SeasonalAssets.VARIANTS[asset]
		var meshes := (
			streamer.tiles.full if tile.get_parent().name == "Near" else streamer.tiles.half
		)
		assert_same(tile.multimesh.mesh, meshes[bare], str(tile.get_path()))


## The plan's decoded voxel assets are only needed to start the agents; the streamer and the
## season swap must run on the meshes they already hold.
func test_streamer_keeps_working_after_assets_are_released() -> void:
	var generator := _generator(_params())
	add_child_autofree(generator)
	var streamer: WorldStreamer = generator.get_node("WorldStreamer")
	streamer.view_radius = 3.0
	streamer.focus = Vector2(1.0, 1.0)
	await _settle(streamer)
	assert_false(streamer.loaded_regions().has(Vector2i(3, 3)))
	generator.release_voxel_assets()
	assert_true(generator.last_plan.assets.is_empty())
	generator.set_leafless(true)
	streamer.focus = Vector2(25.0, 25.0)
	await _settle(streamer)
	assert_true(streamer.loaded_regions().has(Vector2i(3, 3)), "a new corner loads")
	streamer.view_radius = 30.0
	await _settle(streamer)
	var oaks := _oak_tiles(streamer)
	assert_gt(oaks.size(), 0, "oak tiles are loaded to check the swap on")
	for tile in oaks:
		var bare := SeasonalAssets.VARIANTS[tile.get_meta(SeasonalAssets.ASSET_META)]
		var meshes := (
			streamer.tiles.full if tile.get_parent().name == "Near" else streamer.tiles.half
		)
		assert_same(tile.multimesh.mesh, meshes[bare], str(tile.get_path()))


func test_visible_regions_are_built_before_prefetch_regions() -> void:
	var streamer := _streamer()
	streamer.max_tasks = 1
	streamer.focus = Vector2(1.0, 1.0)
	streamer.visible_area = Rect2(22, 22, 1, 1)
	var shown: Array[Vector2i] = []
	streamer.region_shown.connect(func(region: Vector2i) -> void: shown.append(region))
	add_child_autofree(streamer)
	await _settle(streamer)
	assert_eq(shown, [Vector2i(3, 3), Vector2i(0, 0)])


## Terrain shadows are only worth their cost near the camera; far terrain must not cast.
func test_region_terrain_casts_shadow_only_through_its_ranged_copy() -> void:
	var materials := {
		"opaque": ShaderMaterial.new(),
		"emissive": ShaderMaterial.new(),
		"water": ShaderMaterial.new()
	}
	var streamer := _streamer(2, 20.0, materials)
	streamer.focus = Vector2(6.4, 6.4)
	add_child_autofree(streamer)
	await _settle(streamer)
	var terrain := streamer.get_node("region_1_1/Terrain") as MeshInstance3D
	var shadow := streamer.get_node("region_1_1/TerrainShadow") as MeshInstance3D
	assert_eq(terrain.cast_shadow, AssetTiles.NO_SHADOW)
	assert_eq(shadow.cast_shadow, AssetTiles.SHADOWS_ONLY)
	assert_same(shadow.mesh, terrain.mesh)
	assert_eq(shadow.position, terrain.position)
	assert_eq(shadow.visibility_range_end, 20.0)
	assert_eq(shadow.visibility_range_end_margin, 0.0)
	assert_gt(shadow.mesh.get_surface_count(), 0)
	for surface in shadow.mesh.get_surface_count():
		var override := shadow.get_surface_override_material(surface)
		assert_not_null(override)
		assert_same(override, terrain.get_surface_override_material(surface))
		assert_same(override, materials[shadow.mesh.surface_get_name(surface)])


func test_zero_terrain_shadow_distance_adds_no_shadow_copy() -> void:
	var streamer := _streamer(2, 0.0)
	streamer.focus = Vector2(6.4, 6.4)
	add_child_autofree(streamer)
	await _settle(streamer)
	assert_null(streamer.get_node_or_null("region_1_1/TerrainShadow"))
	var terrain := streamer.get_node("region_1_1/Terrain") as MeshInstance3D
	assert_eq(terrain.cast_shadow, AssetTiles.NO_SHADOW)


func test_metrics_are_delivered_once_per_spawn() -> void:
	var streamer := _streamer()
	streamer.measure = true
	streamer.focus = Vector2(6.4, 6.4)
	streamer.visible_area = Rect2(1, 1, 2, 2)
	add_child_autofree(streamer)
	await _settle(streamer)
	var records := streamer.take_metrics()
	assert_eq(records.size(), 4)
	assert_true(streamer.take_metrics().is_empty())
	assert_eq(streamer.region_counts().visible_requested, 1)
	assert_eq(streamer.region_counts().pending, 0)
	var report := RegionMetrics.summarize(records)
	assert_gt(report.quad_count, 0)
	assert_eq(report.spawned, 4)
	for record in records:
		assert_gte(record.spawn_ms, record.mesh_ms)
		assert_gte(record.spawn_ms, record.assets_ms)


## Lights and the height field see the terrain from elsewhere, so a camera mask never applies there.
func test_perf_19_4() -> void:
	assert_eq(DirectionalTerrain.shadow_mask(), FaceVisibility.ALL)


func test_perf_19_5() -> void:
	assert_eq(DirectionalTerrain.main_mask(null, null), FaceVisibility.ALL)


func test_rejection_counts_dropped_rectangles_and_extra_surface_calls() -> void:
	var counts := [10, 10, 100, 5, 10, 10]
	var all := DirectionalTerrain.rejection(counts, FaceVisibility.ALL)
	assert_eq([all.culled, all.extra_draws], [0, 5], "six surfaces instead of one")
	var mask := FaceVisibility.ALL & ~(1 << 0) & ~(1 << 3)
	var some := DirectionalTerrain.rejection(counts, mask)
	assert_eq([some.culled, some.extra_draws], [15, 3])
	var empty := DirectionalTerrain.rejection([0, 0, 0, 0, 0, 0], FaceVisibility.ALL)
	assert_eq([empty.culled, empty.extra_draws], [0, 0], "no faces, no extra calls")


## A camera far to one side faces away from some directions of every region in view.
func test_face_cull_count_mode_reports_dropped_rectangles() -> void:
	var streamer := _streamer()
	streamer.measure = true
	streamer.face_cull = DirectionalTerrain.MODE_COUNT
	streamer.focus = Vector2(6.4, 6.4)
	streamer.visible_area = Rect2(0.5, 0.5, 11.0, 11.0)
	add_child_autofree(streamer)
	await _settle(streamer)
	var camera := Camera3D.new()
	add_child_autofree(camera)
	camera.global_position = Vector3(60.0, 20.0, 6.0)
	var stats := streamer.face_cull_stats(camera)
	assert_eq(stats.regions, 4)
	assert_gt(stats.rects, 0)
	assert_gt(stats.culled, 0, "a camera far to +x drops the -x faces")
	assert_lt(stats.culled, stats.rects)
	assert_eq(String(stats.mode), "count")
	var endpoint := PerfEndpoint.capture(streamer, null, camera)
	streamer.visible_area = Rect2(0.5, 0.5, 1.0, 1.0)
	assert_eq(streamer.face_cull_stats(camera).regions, 1)
	assert_eq(endpoint.face_counts, stats)


## One expensive region must not starve the queue: the first spawn of a frame is always allowed.
func test_perf_20_1() -> void:
	assert_true(SpawnBudget.allows(0, 1800, 1000, 2))


func test_perf_20_2() -> void:
	assert_false(SpawnBudget.allows(1, 1000, 1000, 2))


func test_perf_20_3() -> void:
	assert_false(SpawnBudget.allows(2, 0, 0, 2))


## A limit of 0 is the old behaviour: only the per-frame cap counts.
func test_budget_zero_keeps_the_per_frame_cap() -> void:
	assert_true(SpawnBudget.allows(1, 999999, 0, 2))
	assert_false(SpawnBudget.allows(0, 0, 0, 0), "a cap of 0 spawns nothing")


## With a tiny budget every frame still spawns one region, so regions arrive one by one and none
## is lost: this is what keeps the spike of a frame at one region's cost.
func test_tiny_budget_spawns_one_region_per_frame_and_loses_none() -> void:
	var streamer := _streamer(4)
	streamer.spawn_budget_us = 1
	streamer.focus = Vector2(6.4, 6.4)
	add_child_autofree(streamer)
	var most := 0
	for frame in MAX_FRAMES:
		await get_tree().process_frame
		most = maxi(most, streamer.last_spawned)
		if streamer.pending_in_view() == 0 and not streamer.busy():
			break
	assert_eq(most, 1, "never more than one region in a frame")
	assert_eq(streamer.pending_in_view(), 0, "everything in view arrived")
	assert_false(streamer.busy())


## Jumping the focus must still end with the new view complete and no finished result left behind.
func test_budgeted_streamer_settles_after_a_jump() -> void:
	var streamer := _streamer(2)
	streamer.spawn_budget_us = 1000
	streamer.focus = Vector2(6.4, 6.4)
	add_child_autofree(streamer)
	await _settle(streamer)
	streamer.focus = Vector2(20.0, 20.0)
	await _settle(streamer)
	assert_eq(streamer.pending_visible(), 0)
	assert_false(streamer.busy(), "no finished region waits in the queue")


func test_rings_require_regions_that_match_the_quadtree_base() -> void:
	var params := _params()
	params.terrain_rings = 3
	var streamer := autofree(WorldStreamer.new()) as WorldStreamer
	streamer.setup(params, AssetTiles.new(), {}, SeasonalAssets.new())
	assert_push_warning("ignoring terrain rings")
	assert_null(streamer.rings)


## A scene edit back to the default heightfield mask must not let the coarse ring tiles in.
func test_ring_view_keeps_the_visual_layer_out_of_the_heightfield() -> void:
	var params := _params()
	params.terrain_region_chunks = 8
	params.terrain_rings = 1
	var streamer := WorldStreamer.new()
	streamer.setup(params, AssetTiles.new(), {}, SeasonalAssets.new())
	add_child_autofree(streamer)
	var field := GPUParticlesCollisionHeightField3D.new()
	field.heightfield_mask = 0xFFFFF
	autofree(field)
	var camera := Camera3D.new()
	autofree(camera)
	TerrainRingView.configure(streamer, camera, null)
	assert_null(streamer.height_field)
	assert_eq(camera.cull_mask & TerrainRingStream.COLLISION_LAYER, 0)
	TerrainRingView.configure(streamer, camera, field)
	assert_eq(streamer.height_field, field)
	assert_eq(field.heightfield_mask & TerrainRingStream.VISUAL_LAYER, 0)
	assert_ne(field.heightfield_mask & TerrainRingStream.COLLISION_LAYER, 0)


func test_rings_use_fine_terrain_for_precipitation_only() -> void:
	var params := _params()
	params.terrain_region_chunks = 8
	params.terrain_rings = 1
	var field := GPUParticlesCollisionHeightField3D.new()
	field.size = Vector3(6, 6, 6)
	field.position = Vector3(5, 0, 5)
	add_child_autofree(field)
	var streamer := WorldStreamer.new()
	streamer.setup(params, AssetTiles.new(), {}, SeasonalAssets.new())
	streamer.focus = Vector2(5, 5)
	streamer.height_field = field
	add_child_autofree(streamer)
	await _settle(streamer)
	var region := Vector2i.ZERO
	var fine := streamer.get_node_or_null("region_0_0/Terrain") as MeshInstance3D
	assert_not_null(fine)
	if fine == null:
		return
	assert_eq(fine.layers, TerrainRingStream.COLLISION_LAYER)
	assert_eq(fine.cast_shadow, AssetTiles.NO_SHADOW)
	var visual := streamer.rings._visible[Vector3i.ZERO].get_node("Terrain") as MeshInstance3D
	assert_eq(visual.layers, TerrainRingStream.VISUAL_LAYER)
	var expected := RegionBuild.build(params, DefaultPalette.build(), {}, {}, region)
	var mesh := VoxelMeshArrays.build_mesh(expected.terrain, null, null)
	assert_eq(fine.mesh.surface_get_arrays(0), mesh.surface_get_arrays(0))
	field.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_null(streamer.get_node_or_null("region_0_0/Terrain"))
	assert_true(visual.is_visible_in_tree())


## A camera ride keeps streaming after the sampling stops; the report must hold only what the ride built.
func test_endpoint_capture_keeps_only_records_up_to_the_endpoint() -> void:
	var streamer := _streamer()
	streamer.measure = true
	streamer.focus = Vector2(6.4, 6.4)
	streamer.visible_area = Rect2(1, 1, 2, 2)
	add_child_autofree(streamer)
	await _settle(streamer)
	var endpoint := PerfEndpoint.capture(streamer, null)
	assert_eq(endpoint.records.size(), 4)
	streamer.focus = Vector2(0.0, 0.0)
	streamer.visible_area = Rect2(0, 0, 1, 1)
	await _settle(streamer)
	assert_eq(endpoint.records.size(), 4, "records after the endpoint do not join the snapshot")
	assert_eq(endpoint.sim, 0.0)
