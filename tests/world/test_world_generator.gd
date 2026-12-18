extends GutTest

const TERRAIN_CACHE := "user://voxel_cache_test"
const ASSET_CACHE := "user://voxel_cache_test_assets"
const GroveParams := preload("res://tests/world/grove_params.gd")
const SLAB_PARAMS := preload("res://tests/world/test_world_blueprint.gd").SlabParams


func after_all() -> void:
	MeshCache.clear_all(TERRAIN_CACHE)
	MeshCache.clear_all(ASSET_CACHE)
	MeshCache.clear_all(ASSET_CACHE + AssetLibrary.LOD_CACHE_SUFFIX)


func test_generate_removes_obsolete_roots() -> void:
	var stale := "user://test_obsolete_generate"
	DirAccess.make_dir_recursive_absolute(stale.path_join("key"))
	FileAccess.open(stale.path_join("key/x.res"), FileAccess.WRITE).close()
	var generator := _generator(_small(), false)
	generator.obsolete_cache_roots = [stale]
	add_child_autofree(generator)
	assert_false(DirAccess.dir_exists_absolute(stale))


func _small() -> GroveParams:
	return GroveParams.new()


func _generator(params: GroveParams, use_cache: bool) -> WorldGenerator:
	var generator := WorldGenerator.new()
	generator.params = params
	generator.use_cache = use_cache
	generator.asset_cache_root = ASSET_CACHE
	generator.obsolete_cache_roots = []
	generator.terrain_cache_base = TERRAIN_CACHE
	return generator


func generator_key(params: GroveParams) -> String:
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
	var assets := AssetLibrary.load_folders(folders, params.palette())
	var asset_key := AssetLibrary.cache_key(folders, params.voxel_size, assets)
	return WorldGenerator.cache_key_for(params, asset_key, params.palette())


func _instance_count(generator: WorldGenerator) -> int:
	var total := 0
	for child in generator.get_node("Assets").get_children():
		total += (child as MultiMeshInstance3D).multimesh.instance_count
	return total


func test_generate_creates_terrain_and_asset_instances() -> void:
	var generator := _generator(_small(), false)
	watch_signals(generator)
	add_child_autofree(generator)
	assert_gt(generator.get_node("Chunks").get_child_count(), 3)
	assert_gt(generator.get_node("Assets").get_child_count(), 0)
	assert_null(generator.get_node_or_null("Lights"), "the grove has no lanterns")
	var stats: Dictionary = get_signal_parameters(generator, "generated")[0]
	assert_gt(stats.placements, 10)
	assert_gte(_instance_count(generator), stats.placements)


func test_streaming_start_writes_no_terrain_cache() -> void:
	var generator := WorldGenerator.new()
	var params := OverworldParams.new()
	params.map_size = 128
	generator.params = params
	generator.asset_cache_root = ASSET_CACHE
	generator.obsolete_cache_roots = []
	generator.terrain_cache_base = TERRAIN_CACHE
	add_child_autofree(generator)
	assert_true(generator.has_node("WorldStreamer"))
	var terrain_root := TERRAIN_CACHE + params.cache_suffix()
	assert_false(DirAccess.dir_exists_absolute(terrain_root), "streaming builds no terrain cache")


func test_regenerate_with_empty_placement_clears_asset_layers() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var layers := ["Assets", "AssetShadows", "AssetsFar"]
	for layer in layers:
		assert_gt(generator.get_node(layer).get_child_count(), 0, layer)
	generator.params = SLAB_PARAMS.new()
	generator.regenerate()
	for layer in layers:
		assert_eq(generator.get_node(layer).get_child_count(), 0, layer)


## The overlay shows every drawn cube in the world: terrain plus each placed asset instance,
## without the hidden filler that seals hollow assets.
func test_stats_count_terrain_and_asset_cubes() -> void:
	var params := _small()
	var generator := _generator(params, false)
	watch_signals(generator)
	add_child_autofree(generator)
	var stats: Dictionary = get_signal_parameters(generator, "generated")[0]
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
	var plan := WorldGenerator.plan_world(params, folders)
	assert_eq(stats.voxels, WorldGenerator.build_grid(plan).voxel_count())
	var asset_voxels := 0
	for placement in plan.placements:
		var asset: VoxelAsset = plan.assets[placement.asset]
		asset_voxels += asset.grid.drawn_voxel_count(asset.palette)
	assert_eq(stats.asset_voxels, asset_voxels)
	assert_eq(stats.cubes, stats.voxels + stats.asset_voxels)
	assert_eq(generator.last_stats, stats, "main reads the stats after the signal has fired")


## Assets turn in 90° steps about their pivot, so every instance must stay on the grid.
func test_instances_stay_on_voxel_grid() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	for child in generator.get_node("Assets").get_children():
		var multimesh := (child as MultiMeshInstance3D).multimesh
		for index in multimesh.instance_count:
			var origin := multimesh.get_instance_transform(index).origin / 0.05
			assert_almost_eq(origin, origin.round(), Vector3.ONE * 0.0001, child.name)


## The editor button calls regenerate() on a live node; old chunks must not pile up.
func test_regenerate_does_not_duplicate_children() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var chunk_count := generator.get_node("Chunks").get_child_count()
	var asset_count := generator.get_node("Assets").get_child_count()
	generator.regenerate()
	assert_eq(generator.get_node("Chunks").get_child_count(), chunk_count)
	assert_eq(generator.get_node("Assets").get_child_count(), asset_count)


func test_region_positions_scale_with_voxel_size() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var region: MeshInstance3D = generator.get_node("Chunks").get_child(0)
	var parts := region.name.split("_")
	var key := Vector3(int(parts[1]), int(parts[2]), int(parts[3]))
	assert_almost_eq(region.position, key * 8 * 32 * 0.05, Vector3.ONE * 0.0001)


## Thousands of 1.6 m chunk nodes cost draw calls and culling; the terrain is drawn per region.
func test_terrain_is_merged_into_regions() -> void:
	var params := _small()
	var generator := _generator(params, false)
	add_child_autofree(generator)
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
	var plan := WorldGenerator.plan_world(params, folders)
	var regions := {}
	for key in WorldGenerator.build_grid(plan).chunk_keys():
		regions[RegionMeshing.region_of(key, params.terrain_region_chunks)] = true
	assert_eq(generator.get_node("Chunks").get_child_count(), regions.size())
	assert_eq(generator.last_stats.terrain_meshes, regions.size())


func test_regions_keep_every_triangle() -> void:
	var single := _small()
	single.terrain_region_chunks = 1
	var merged := _small()
	var first := _generator(single, false)
	add_child_autofree(first)
	var second := _generator(merged, false)
	add_child_autofree(second)
	assert_gt(first.last_stats.terrain_meshes, second.last_stats.terrain_meshes)
	assert_eq(second.last_stats.triangles, first.last_stats.triangles)
	assert_eq(second.last_stats.voxels, first.last_stats.voxels)


## voxel.gdshader finds each cube from the instance origin, so regions must sit on the grid
## and keep their vertices inside their own square.
func test_region_sits_at_its_origin() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var side := 8 * 32 * 0.05
	for region: MeshInstance3D in generator.get_node("Chunks").get_children():
		var cells := region.position / side
		assert_almost_eq(
			Vector2(cells.x, cells.z), Vector2(cells.x, cells.z).round(), Vector2.ONE * 0.0001
		)
		var bounds := region.mesh.get_aabb()
		assert_true(bounds.position.x >= -0.0001 and bounds.end.x <= side + 0.0001, region.name)
		assert_true(bounds.position.z >= -0.0001 and bounds.end.z <= side + 0.0001, region.name)


func test_cache_roundtrip() -> void:
	MeshCache.clear_all(TERRAIN_CACHE)
	var params := _small()
	var first := _generator(params, true)
	watch_signals(first)
	add_child_autofree(first)
	assert_false(get_signal_parameters(first, "generated")[0].from_cache)
	var second := _generator(params, true)
	watch_signals(second)
	add_child_autofree(second)
	var stats: Dictionary = get_signal_parameters(second, "generated")[0]
	assert_true(stats.from_cache)
	assert_eq(
		stats.voxels,
		get_signal_parameters(first, "generated")[0].voxels,
		"the overlay's cube count must not drop to the asset cubes on a cached start"
	)
	assert_eq(
		second.get_node("Chunks").get_child_count(), first.get_node("Chunks").get_child_count()
	)
	assert_eq(
		second.get_node("Assets").get_child_count(),
		first.get_node("Assets").get_child_count(),
		"asset instances come from placement, not from the terrain cache"
	)
	MeshCache.clear_all(TERRAIN_CACHE)


func test_cache_ignored_after_param_change() -> void:
	MeshCache.clear_all(TERRAIN_CACHE)
	var params := _small()
	add_child_autofree(_generator(params, true))
	var changed := _small()
	changed.world_seed = 99
	var second := _generator(changed, true)
	watch_signals(second)
	add_child_autofree(second)
	assert_false(get_signal_parameters(second, "generated")[0].from_cache)
	MeshCache.clear_all(TERRAIN_CACHE)


## Editing a builder must invalidate cached meshes, not only changing parameters.
func test_cache_key_covers_builder_code() -> void:
	var params := _small()
	var key := WorldGenerator.cache_key_for(params, "assets", params.palette())
	assert_ne(key, params.cache_key())
	assert_string_starts_with(key, params.cache_key())
	assert_eq(key, WorldGenerator.cache_key_for(params, "assets", params.palette()))
	assert_ne(
		key,
		WorldGenerator.cache_key_for(params, "other assets", params.palette()),
		"placement follows the assets"
	)
	assert_has(WorldGenerator.code_sources(), AddonPaths.WORLD.path_join("assets/asset_placer.gd"))


## Every script that can change a mesh must be in the key; a hand-kept list missed some.
## The host's own map code is covered per world by host_code_sources(), see test_host_cache_key.
func test_code_sources_cover_all_voxel_and_world_scripts() -> void:
	var sources := WorldGenerator.code_sources()
	for source in AssetLibrary.code_sources():
		assert_has(sources, source)
	var folders: Array[String] = []
	for section in ["assets", "generation", "streaming"]:
		folders.append(AddonPaths.WORLD.path_join(section))
	for folder in folders:
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gd") and file != "mesh_cache.gd":
				assert_has(sources, folder.path_join(file))


## Agents walk on the terrain but never shape it; their edits must not cost a 25 s rebuild.
func test_code_sources_skip_agent_scripts() -> void:
	for source in WorldGenerator.code_sources():
		assert_false(source.begins_with(AddonPaths.WORLD + "/agents/"), source)


## Each world keeps its own cache root: MeshCache keeps only the newest key per root, so a
## shared root would rebuild one world after every start of the other.
func test_two_worlds_keep_their_own_terrain_cache() -> void:
	MeshCache.clear_all(TERRAIN_CACHE)
	var params := _small()
	add_child_autofree(_generator(params, true))
	var other: WorldParams = SLAB_PARAMS.new()
	var slab := WorldGenerator.new()
	slab.params = other
	slab.asset_cache_root = ASSET_CACHE
	slab.terrain_cache_base = TERRAIN_CACHE
	slab.obsolete_cache_roots = []
	add_child_autofree(slab)
	var again := _generator(params, true)
	watch_signals(again)
	add_child_autofree(again)
	assert_true(get_signal_parameters(again, "generated")[0].from_cache)
	MeshCache.clear_all(TERRAIN_CACHE)
	MeshCache.clear_all(TERRAIN_CACHE + other.cache_suffix())


## A cache folder with a chunk missing must rebuild, not show a hole forever.
func test_incomplete_cache_rebuilds() -> void:
	var params := _small()
	add_child_autofree(_generator(params, true))
	var folder := TERRAIN_CACHE.path_join(generator_key(params))
	DirAccess.remove_absolute(folder.path_join(MeshCache.chunk_name(Vector3i.ZERO) + ".res"))
	var second := _generator(params, true)
	watch_signals(second)
	add_child_autofree(second)
	assert_false(get_signal_parameters(second, "generated")[0].from_cache)


## The factory hall asset is built but not placed; it must cost nothing at runtime.
func test_unplaced_assets_get_no_instances() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	for child in generator.get_node("Assets").get_children():
		assert_false(String(child.name).begins_with("factory_hall"), child.name)
		assert_gt((child as MultiMeshInstance3D).multimesh.instance_count, 0, child.name)


## Shadows come from the half-resolution copies; the full meshes must not cast a second one.
## Only the cabin keeps its own: its window frames are one voxel thin, a copy loses them.
func test_assets_cast_shadows_through_lod() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var shadow_instances := 0
	for child in generator.get_node("AssetShadows").get_children():
		var shadow := child as MultiMeshInstance3D
		assert_eq(shadow.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
		shadow_instances += shadow.multimesh.instance_count
	assert_gt(shadow_instances, 0)
	for child in generator.get_node("Assets").get_children():
		var full := child as MultiMeshInstance3D
		var own_shadow := String(child.name).begins_with("cabin")
		var expected := (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if own_shadow
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		assert_eq(full.cast_shadow, expected, child.name)
	for child in generator.get_node("AssetShadows").get_children():
		assert_false(String(child.name).begins_with("cabin"), "the cabin needs no copy")


## Tiles let the camera skip instances outside the view; each tile holds exactly the
## placements whose position falls into it.
func test_instances_are_split_into_tiles() -> void:
	var params := _small()
	var generator := _generator(params, false)
	add_child_autofree(generator)
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
	var plan := WorldGenerator.plan_world(params, folders)
	var expected := {}
	for placement in plan.placements:
		var tile := Vector2i(placement.position.x, placement.position.z) / params.asset_tile_size
		var label := "%s_%d_%d" % [placement.asset, tile.x, tile.y]
		expected[label] = expected.get(label, 0) + 1
	var found := {}
	for child in generator.get_node("Assets").get_children():
		found[String(child.name)] = (child as MultiMeshInstance3D).multimesh.instance_count
		var tile: Vector2i = child.get_meta(&"tile")
		assert_true(String(child.name).ends_with("_%d_%d" % [tile.x, tile.y]), child.name)
	assert_eq(found, expected)
	var asset_names := {}
	for placement in plan.placements:
		asset_names[placement.asset] = true
	assert_gt(found.size(), asset_names.size(), "some asset spreads over several tiles")


## Near the camera the full mesh shows and the copy casts the shadow; beyond lod_distance the
## copy does both. The ranges must meet, or trees blink out or double up.
func test_fine_and_lod_ranges_meet_at_lod_distance() -> void:
	var params := _small()
	var generator := _generator(params, false)
	add_child_autofree(generator)
	var far_count := 0
	for child in generator.get_node("Assets").get_children():
		var near := child as MultiMeshInstance3D
		var expected := 0.0 if String(child.name).begins_with("cabin") else params.lod_distance
		assert_eq(near.visibility_range_end, expected, child.name)
	for child in generator.get_node("AssetShadows").get_children():
		assert_eq((child as MultiMeshInstance3D).visibility_range_end, params.lod_distance)
	for child in generator.get_node("AssetsFar").get_children():
		var far := child as MultiMeshInstance3D
		assert_eq(far.visibility_range_begin, params.lod_distance)
		assert_eq(far.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
		far_count += far.multimesh.instance_count
	assert_eq(far_count, _instance_count(generator) - 1, "every asset but the cabin")


## Visibility fade is off, so a margin would leave a band round lod_distance where a tile's Near
## and Far layers both stay hidden until the camera leaves it.
func test_lod_layers_have_no_range_margins() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var checked := 0
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		for child in generator.get_node(layer).get_children():
			var instance := child as MultiMeshInstance3D
			assert_eq(instance.visibility_range_begin_margin, 0.0, "%s begin" % child.name)
			assert_eq(instance.visibility_range_end_margin, 0.0, "%s end" % child.name)
			checked += 1
	assert_gt(checked, 0)


## A world without wind_sway keeps every asset still; only the overworld has wind.
func test_world_without_wind_sway_stays_still() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	for child: MultiMeshInstance3D in generator.get_node("Assets").get_children():
		var material := child.multimesh.mesh.surface_get_material(0) as ShaderMaterial
		var sway: Variant = material.get_shader_parameter(&"wind_sway")
		assert_true(sway == null or is_zero_approx(float(sway)), child.name)


func _tile_meshes(generator: WorldGenerator) -> Dictionary[String, Mesh]:
	var meshes: Dictionary[String, Mesh] = {}
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		for child in generator.get_node(layer).get_children():
			meshes["%s/%s" % [layer, child.name]] = (child as MultiMeshInstance3D).multimesh.mesh
	return meshes


## Winter must cost one mesh assignment per oak tile, never a rebuild; bushes and pines keep
## their leaves and needles, and spring brings the very same leafy meshes back.
func test_set_leafless_swaps_oak_tiles_only() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var summer := _tile_meshes(generator)
	generator.set_leafless(true)
	var winter := _tile_meshes(generator)
	var oaks := 0
	for path in summer:
		if path.get_file().begins_with("oak_"):
			oaks += 1
			assert_ne(winter[path], summer[path], path)
			var leafy: int = summer[path].surface_get_array_len(0)
			assert_lt(winter[path].surface_get_array_len(0), leafy, path + " is bare")
		else:
			assert_same(winter[path], summer[path], path)
	assert_gt(oaks, 2, "the grove places oaks in all three layers")
	generator.set_leafless(false)
	var spring := _tile_meshes(generator)
	for path in summer:
		assert_same(spring[path], summer[path], path)


# Hütte behält eigene Schatten
func test_cabin_keeps_its_own_shadow() -> void:
	assert_true(WorldGenerator.OWN_SHADOW_ASSETS.has(&"cabin"))


## An empty palette_path builds the default palette; a .tres path loads that resource into the
## plan; a path that is no VoxelPalette falls back to the default with an error.
func test_palette_path_resolves_per_world() -> void:
	var params := _small()
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
	var plan := WorldGenerator.plan_world(params, folders)
	var default_variation: float = plan.palette.get_def(plan.palette.id_of(&"brick")).variation
	assert_almost_eq(default_variation, 0.10, 0.0001, "empty palette_path keeps the default")

	var custom := DefaultPalette.build()
	custom.get_def(custom.id_of(&"brick")).variation = 0.42
	var path := "user://test_world_palette.tres"
	assert_eq(ResourceSaver.save(custom, path), OK)
	params.palette_path = path
	plan = WorldGenerator.plan_world(params, folders)
	assert_almost_eq(
		plan.palette.get_def(plan.palette.id_of(&"brick")).variation,
		0.42,
		0.0001,
		"the .tres palette reaches the plan"
	)

	var not_a_palette := VoxelMaterialDef.new()
	not_a_palette.name = &"brick"
	var bad_path := "user://test_world_not_a_palette.tres"
	assert_eq(ResourceSaver.save(not_a_palette, bad_path), OK)
	params.palette_path = bad_path
	plan = WorldGenerator.plan_world(params, folders)
	assert_push_error("palette_path is not a VoxelPalette")
	assert_almost_eq(
		plan.palette.get_def(plan.palette.id_of(&"brick")).variation,
		default_variation,
		0.0001,
		"a broken path falls back to the default"
	)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(bad_path)


## The terrain cache key must cover the palette the terrain is built with: the variation sits
## in the mesh (UV.x), while colours are read by the shader at runtime and must not rebuild.
func test_terrain_cache_key_covers_palette_but_not_colours() -> void:
	var params := _small()
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
	var assets := AssetLibrary.load_folders(folders, params.palette())
	var asset_key := AssetLibrary.cache_key(folders, params.voxel_size, assets)
	var key := WorldGenerator.cache_key_for(params, asset_key, params.palette())
	var recoloured := DefaultPalette.build()
	recoloured.get_def(recoloured.id_of(&"brick")).color = Color.WHITE
	assert_eq(WorldGenerator.cache_key_for(params, asset_key, recoloured), key)
	var jittered := DefaultPalette.build()
	jittered.get_def(jittered.id_of(&"brick")).variation = 0.5
	assert_ne(WorldGenerator.cache_key_for(params, asset_key, jittered), key)


## Several packs merge into the plan; the plan remembers all of them for the mesh keys.
func test_plan_world_merges_asset_packs() -> void:
	var params := _small()
	var folders: Array[String] = [AssetLibrary.ASSET_FOLDER, "user://no_such_second_pack"]
	var plan := WorldGenerator.plan_world(params, folders)
	assert_eq(plan.asset_folders, folders)
	assert_true(plan.assets.has(&"cabin"), "the real pack's assets load")
	assert_false(plan.assets.is_empty())
