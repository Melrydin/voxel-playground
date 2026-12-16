extends GutTest
## Opt-in vegetation experiments (`--vegetation=tiles|shadows`): policy values, regrouped tiles
## and shadow ranges on a small diorama.

const ASSET_CACHE := "user://voxel_cache_test_assets"


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"
	MeshCache.obsolete_roots = []


func after_all() -> void:
	MeshCache.clear_all()
	MeshCache.clear_all(ASSET_CACHE)
	MeshCache.clear_all(ASSET_CACHE + AssetLibrary.LOD_CACHE_SUFFIX)
	MeshCache.root = MeshCache.DEFAULT_ROOT
	MeshCache.obsolete_roots = MeshCache.OBSOLETE_ROOTS.duplicate()


func _small() -> DioramaParams:
	var params := DioramaParams.new()
	params.island_size = 700
	params.pine_spacing = 90
	params.bush_count = 2
	return params


func _generator(params: DioramaParams, use_cache: bool) -> WorldGenerator:
	var generator := WorldGenerator.new()
	generator.params = params
	generator.use_cache = use_cache
	generator.asset_cache_root = ASSET_CACHE
	return generator


func test_vegetation_policy_gives_large_trees_narrow_tiles() -> void:
	assert_eq(VegetationPolicy.tile_width(&"large_tree", 256), 128)
	assert_eq(
		VegetationPolicy.tile_width(&"large_tree", 64), 64, "the region stays the upper limit"
	)


func test_vegetation_policy_keeps_bushes_in_their_region() -> void:
	assert_eq(VegetationPolicy.tile_width(&"bush", 256), 256)
	assert_eq(VegetationPolicy.tile_width(&"anything_else", 256), 256)


func test_vegetation_policy_buildings_keep_their_shadow_distance() -> void:
	assert_eq(VegetationPolicy.shadow_distance(&"building", 90.0), 90.0)
	assert_eq(VegetationPolicy.shadow_distance(&"bush", 90.0), 30.0)
	assert_eq(VegetationPolicy.shadow_distance(&"large_tree", 90.0), 60.0)


func test_vegetation_policy_groups_every_placed_asset_and_twin() -> void:
	for asset_name in [&"oak_1", &"oak_3_bare", &"pine_4", &"birch_2"]:
		assert_eq(VegetationPolicy.group_of(asset_name), &"large_tree", asset_name)
	assert_eq(VegetationPolicy.group_of(&"bush_2"), &"bush")
	for asset_name in WorldGenerator.STILL_ASSETS:
		assert_eq(VegetationPolicy.group_of(asset_name), &"building", asset_name)
	assert_eq(VegetationPolicy.group_of(&"unknown"), &"other")


## Narrower tiles may only regroup: the same placements, found again sorted by transform.
func test_grouped_tiles_hold_the_same_placements() -> void:
	var plan := WorldGenerator.plan_world(_small(), AssetLibrary.ASSET_FOLDER)
	var reference := AssetTiles.new().transforms_by_tile(plan.placements)
	var grouped_tiles := AssetTiles.new()
	grouped_tiles.group_tiles = true
	var grouped := grouped_tiles.transforms_by_tile(plan.placements)
	assert_eq(_flatten(grouped), _flatten(reference))
	var split := 0
	for asset_name in grouped:
		split += grouped[asset_name].size() - reference[asset_name].size()
		if VegetationPolicy.group_of(asset_name) != VegetationPolicy.LARGE_TREE:
			assert_eq(grouped[asset_name].keys(), reference[asset_name].keys(), asset_name)
	assert_gt(split, 0, "large trees spread over more tiles")


func _flatten(tiles: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for asset_name in tiles:
		for tile in tiles[asset_name]:
			for transform: Transform3D in tiles[asset_name][tile]:
				lines.append("%s %s" % [asset_name, transform])
	lines.sort()
	return lines


func _visible_at(instance: MultiMeshInstance3D, metres: float) -> bool:
	var begins := (
		instance.visibility_range_begin <= 0.0 or metres >= instance.visibility_range_begin
	)
	var ends := instance.visibility_range_end <= 0.0 or metres < instance.visibility_range_end
	return begins and ends


## Per tile and distance: the full or copy mesh must be drawn exactly once (no gap, no double at
## the lod seam), and a caster exists only inside the group's shadow range or beyond lod_distance.
func _assert_coverage(
	generator: WorldGenerator, params: DioramaParams, metres: float, ranged: bool
) -> void:
	var drawn := {}
	var casters := {}
	var reach := {}
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		for child in generator.get_node(layer).get_children():
			var instance := child as MultiMeshInstance3D
			if not _visible_at(instance, metres):
				continue
			if instance.cast_shadow != AssetTiles.SHADOWS_ONLY:
				drawn[child.name] = drawn.get(child.name, 0) + 1
			if instance.cast_shadow != AssetTiles.NO_SHADOW:
				casters[child.name] = casters.get(child.name, 0) + 1
				var group := VegetationPolicy.group_of(instance.get_meta(SeasonalAssets.ASSET_META))
				reach[child.name] = (
					VegetationPolicy.shadow_distance(group, params.lod_distance)
					if ranged
					else params.lod_distance
				)
	for tile_name in generator.get_node("Assets").get_children().map(
		func(node: Node) -> String: return node.name
	):
		assert_eq(drawn.get(tile_name, 0), 1, "%s drawn once at %s m" % [tile_name, metres])
	for tile_name in casters:
		assert_eq(casters[tile_name], 1, "%s has one caster at %s m" % [tile_name, metres])
		var inside: bool = metres < minf(reach[tile_name], params.lod_distance)
		assert_true(
			inside or metres >= params.lod_distance or tile_name.begins_with("cabin"), tile_name
		)


func test_shadow_ranges_leave_one_caster_and_no_gap() -> void:
	var params := _small()
	var generator := _generator(params, false)
	generator.vegetation_shadows = true
	add_child_autofree(generator)
	for child in generator.get_node("AssetShadows").get_children():
		var group := VegetationPolicy.group_of((child as Node).get_meta(SeasonalAssets.ASSET_META))
		var expected := minf(
			VegetationPolicy.shadow_distance(group, params.lod_distance), params.lod_distance
		)
		assert_eq((child as MultiMeshInstance3D).visibility_range_end, expected, child.name)
	for metres in [5.0, 29.9, 30.1, 59.9, 60.1, 69.9, 70.0, 70.1, 150.0]:
		_assert_coverage(generator, params, metres, true)


func test_reference_layers_are_unchanged_without_a_flag() -> void:
	var params := _small()
	var generator := _generator(params, false)
	add_child_autofree(generator)
	for child in generator.get_node("AssetsFar").get_children():
		assert_eq((child as MultiMeshInstance3D).cast_shadow, AssetTiles.SHADOW_ON)
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		for child in generator.get_node(layer).get_children():
			assert_eq((child as MultiMeshInstance3D).extra_cull_margin, 0.0, child.name)
	for metres in [29.9, 69.9, 70.0, 70.1]:
		_assert_coverage(generator, params, metres, false)


## The shader sways a crown beyond its mesh bounds; narrow tiles must keep that reach in their bounds.
func test_grouped_tiles_pad_their_bounds_for_wind() -> void:
	var params := _small()
	params.wind_sway = 0.07
	var generator := _generator(params, false)
	generator.vegetation_tiles = true
	add_child_autofree(generator)
	var padded := 0
	for child in generator.get_node("Assets").get_children():
		var instance := child as MultiMeshInstance3D
		var group := VegetationPolicy.group_of(instance.get_meta(SeasonalAssets.ASSET_META))
		var height := instance.multimesh.mesh.get_aabb().end.y / 5.0
		if group == VegetationPolicy.BUILDING:
			assert_eq(instance.extra_cull_margin, 0.0, child.name)
		else:
			assert_almost_eq(instance.extra_cull_margin, 0.14 * height * height, 0.0001, child.name)
			padded += 1
	assert_gt(padded, 0)


## The season swap walks tiles by their asset meta, so it must find tiles of any width.
func test_bare_twins_replace_every_grouped_oak_tile() -> void:
	var generator := _generator(_small(), false)
	generator.vegetation_tiles = true
	add_child_autofree(generator)
	var before := {}
	for child in generator.get_node("Assets").get_children():
		before[child.name] = (child as MultiMeshInstance3D).multimesh.mesh
	generator.set_leafless(true)
	var swapped := 0
	for child in generator.get_node("Assets").get_children():
		var changed: bool = (child as MultiMeshInstance3D).multimesh.mesh != before[child.name]
		assert_eq(
			changed,
			SeasonalAssets.VARIANTS.has(child.get_meta(SeasonalAssets.ASSET_META)),
			child.name
		)
		swapped += int(changed)
	assert_gt(swapped, 0)
