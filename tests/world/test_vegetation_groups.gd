extends GutTest
## The opt-in `--vegetation=shadows` experiment on a small diorama: group lookup, exactly one
## shadow caster per tile and distance, both layers drawn at exactly the lod boundary (continuity over
## exclusivity), wind bounds, winter swap, and an untouched default layout.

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


func test_policy_keeps_other_widths_and_limits() -> void:
	assert_eq(
		VegetationPolicy.tile_width(&"large_tree", 64), 64, "the region stays the upper limit"
	)
	assert_eq(VegetationPolicy.tile_width(&"anything_else", 256), 256)
	assert_eq(VegetationPolicy.shadow_distance(&"bush", 90.0), 30.0)
	assert_eq(VegetationPolicy.shadow_distance(&"large_tree", 90.0), 60.0)


func test_policy_groups_every_placed_asset_and_twin() -> void:
	for asset_name in [&"oak_1", &"oak_3_bare", &"pine_4", &"birch_2"]:
		assert_eq(VegetationPolicy.group_of(asset_name), &"large_tree", asset_name)
	assert_eq(VegetationPolicy.group_of(&"bush_2"), &"bush")
	for asset_name in WorldGenerator.STILL_ASSETS:
		assert_eq(VegetationPolicy.group_of(asset_name), &"building", asset_name)
	assert_eq(VegetationPolicy.group_of(&"unknown"), &"other")


func _layers(generator: WorldGenerator) -> Array[MultiMeshInstance3D]:
	var all: Array[MultiMeshInstance3D] = []
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		for child in generator.get_node(layer).get_children():
			all.append(child as MultiMeshInstance3D)
	return all


## The dummy renderer of headless runs keeps no instance buffer, so tests read transforms here.
func _placed_by_label(tiles: AssetTiles, placements: Array[AssetPlacement]) -> Dictionary:
	var by_label := {}
	var grouped := tiles.transforms_by_tile(placements)
	for asset_name in grouped:
		for tile: Vector2i in grouped[asset_name]:
			var list: Array[Transform3D] = []
			list.assign(grouped[asset_name][tile])
			list.sort_custom(
				func(a: Transform3D, b: Transform3D) -> bool: return _before(a.origin, b.origin)
			)
			by_label["%s_%d_%d" % [asset_name, tile.x, tile.y]] = list
	return by_label


func _before(a: Vector3, b: Vector3) -> bool:
	return a.x < b.x or (a.x == b.x and (a.y < b.y or (a.y == b.y and a.z < b.z)))


## Godot's range test: the distance goes to the centre of the instance's bounds and both ends
## count as inside.
func _visible_at(instance: MultiMeshInstance3D, metres: float) -> bool:
	var begins := (
		instance.visibility_range_begin <= 0.0 or metres >= instance.visibility_range_begin
	)
	var ends := instance.visibility_range_end <= 0.0 or metres <= instance.visibility_range_end
	return begins and ends


## Casters and drawn layers expected at a distance (both range ends inclusive, so at exactly a
## shared boundary two layers may overlap, but never zero): the shadow copy owns bushes (30 m) and
## large trees (60 m) and nothing casts beyond; other assets keep a caster at every distance; the
## cabin keeps its own full shadow.
func _expected_casters(asset_name: StringName, metres: float, lod: float) -> int:
	if WorldGenerator.OWN_SHADOW_ASSETS.has(asset_name):
		return 1
	var reach := VegetationPolicy.shadow_distance(VegetationPolicy.group_of(asset_name), -1.0)
	if reach >= 0.0:
		return 1 if metres <= reach else 0
	return 2 if metres == lod else 1


func _distances(lod: float) -> Array[float]:
	var samples: Array[float] = [5.0, 150.0]
	for boundary in [30.0, 60.0, lod]:
		for offset in [-0.1, -0.00001, 0.0, 0.00001, 0.1]:
			samples.append(boundary + offset)
	return samples


func _assert_tile_coverage(layers: Array[Node3D], lod: float) -> void:
	var tiles := {}
	for layer in layers:
		for child in layer.get_children():
			tiles.get_or_add(String(child.name), []).append(child)
	assert_gt(tiles.size(), 3)
	for metres in _distances(lod):
		for tile_key in tiles:
			var casters := 0
			var drawn := 0
			var asset_name: StringName = tiles[tile_key][0].get_meta(SeasonalAssets.ASSET_META)
			for instance: MultiMeshInstance3D in tiles[tile_key]:
				if not _visible_at(instance, metres):
					continue
				casters += int(instance.cast_shadow != AssetTiles.NO_SHADOW)
				drawn += int(instance.cast_shadow != AssetTiles.SHADOWS_ONLY)
			var message := "%s at %s m" % [tile_key, metres]
			assert_eq(casters, _expected_casters(asset_name, metres, lod), message)
			assert_eq(drawn, 2 if metres == lod and tiles[tile_key].size() > 1 else 1, message)


func test_shadows_have_exactly_the_expected_casters_per_tile() -> void:
	var params := _small()
	var generator := _generator(params, false)
	generator.vegetation_shadows = true
	add_child_autofree(generator)
	var layers: Array[Node3D] = []
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		layers.append(generator.get_node(layer))
	_assert_tile_coverage(layers, params.lod_distance)


## The start scene's own assets, workshop and sheep pen (fallback policy) among them.
func test_shadows_cover_the_overworld_start_scene_assets() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var world := OverworldParams.new()
	world.factory_hall_offset = Vector2i(-145, -98)
	world.sheep_pen_offset = Vector2i(145, 0)
	var plan := WorldGenerator.plan_world(world, AssetLibrary.ASSET_FOLDER)
	var tiles := generator.load_asset_tiles(plan, {})
	tiles.group_shadows = true
	var layers: Array[Node3D] = [Node3D.new(), Node3D.new(), Node3D.new()]
	for layer in layers:
		add_child_autofree(layer)
	tiles.spawn(layers[0], layers[1], layers[2], plan.placements)
	var names := {}
	for child in layers[0].get_children():
		names[child.get_meta(SeasonalAssets.ASSET_META)] = true
	for asset_name in [&"workshop", &"sheep_pen", &"cabin"]:
		assert_true(names.has(asset_name), "%s is placed" % asset_name)
	_assert_tile_coverage(layers, world.lod_distance)


func test_layers_of_a_tile_share_their_distance_reference() -> void:
	var generator := _generator(_small(), false)
	generator.vegetation_shadows = true
	add_child_autofree(generator)
	var near := {}
	for child in generator.get_node("Assets").get_children():
		near[child.name] = (child as MultiMeshInstance3D).custom_aabb
	for layer in ["AssetShadows", "AssetsFar"]:
		for child in generator.get_node(layer).get_children():
			assert_eq((child as MultiMeshInstance3D).custom_aabb, near[child.name], child.name)
			assert_gt((child as MultiMeshInstance3D).custom_aabb.size.x, 0.0)
	for child in generator.get_node("AssetsFar").get_children():
		var far := child as MultiMeshInstance3D
		var reach := VegetationPolicy.shadow_distance(
			VegetationPolicy.group_of(far.get_meta(SeasonalAssets.ASSET_META)), -1.0
		)
		assert_eq(far.visibility_range_begin, 70.0, "Far begins where Near ends")
		assert_eq(far.cast_shadow, AssetTiles.NO_SHADOW if reach >= 0.0 else AssetTiles.SHADOW_ON)


## The base layout, copied from before the experiment: the default must not notice it exists.
func test_default_layout_is_the_reference() -> void:
	var params := _small()
	var generator := _generator(params, false)
	add_child_autofree(generator)
	for instance in _layers(generator):
		var layer := String(instance.get_parent().name)
		assert_eq(instance.custom_aabb, AABB(), instance.name)
		assert_eq(instance.extra_cull_margin, 0.0, instance.name)
		var cabin := String(instance.name).begins_with("cabin")
		match layer:
			"Assets":
				assert_eq(instance.visibility_range_end, 0.0 if cabin else params.lod_distance)
				assert_eq(
					instance.cast_shadow, AssetTiles.SHADOW_ON if cabin else AssetTiles.NO_SHADOW
				)
			"AssetShadows":
				assert_eq(instance.visibility_range_end, params.lod_distance)
				assert_eq(instance.cast_shadow, AssetTiles.SHADOWS_ONLY)
			"AssetsFar":
				assert_eq(instance.visibility_range_begin, params.lod_distance)
				assert_eq(instance.cast_shadow, AssetTiles.SHADOW_ON)


## The experiment only changes ranges and bounds: every tile of the 256-voxel overworld reference
## keeps its transforms (typed, sorted) and its instance count in every layer.
func test_shadows_variant_keeps_every_tile_of_the_overworld_reference() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var plan := WorldGenerator.plan_world(OverworldParams.new(), AssetLibrary.ASSET_FOLDER)
	var counts := {}
	var reference_labels := {}
	for shadows in [false, true]:
		var tiles := generator.load_asset_tiles(plan, {})
		tiles.tile_size = 256
		tiles.group_shadows = shadows
		var layers: Array[Node3D] = [Node3D.new(), Node3D.new(), Node3D.new()]
		for layer in layers:
			add_child_autofree(layer)
		tiles.spawn(layers[0], layers[1], layers[2], plan.placements)
		var seen := {}
		for position in layers.size():
			for child in layers[position].get_children():
				seen["%s/%s" % [position, child.name]] = (
					(child as MultiMeshInstance3D).multimesh.instance_count
				)
		counts[shadows] = seen
		var placed := _placed_by_label(tiles, plan.placements)
		reference_labels[shadows] = placed
		for label in placed:
			assert_eq(seen["0/%s" % label], placed[label].size(), label)
	assert_gt(counts[false].size(), 20)
	assert_eq(counts[true], counts[false])
	assert_eq(reference_labels[true], reference_labels[false])


func _spawned(generator: WorldGenerator, wind: float) -> Dictionary:
	var plan := WorldGenerator.plan_world(_small(), AssetLibrary.ASSET_FOLDER)
	var tiles := generator.load_asset_tiles(plan, {})
	tiles.group_shadows = true
	tiles.wind_sway = wind
	var layers: Array[Node3D] = [Node3D.new(), Node3D.new(), Node3D.new()]
	for layer in layers:
		add_child_autofree(layer)
	tiles.spawn(layers[0], layers[1], layers[2], plan.placements)
	return {"tiles": tiles, "layers": layers, "placed": _placed_by_label(tiles, plan.placements)}


## Under the strongest wind (strength 2) a vertex moves sway · (height / 5 m)² away from its mesh;
## each tile's bounds must hold every mesh the tile can show: full, half and the leafless twins.
func test_bounds_hold_every_mesh_swayed_by_the_strongest_wind() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var spawned := _spawned(generator, 0.07)
	var tiles: AssetTiles = spawned.tiles
	var checked := 0
	for layer: Node3D in spawned.layers:
		for child in layer.get_children():
			var instance := child as MultiMeshInstance3D
			var asset_name: StringName = instance.get_meta(SeasonalAssets.ASSET_META)
			var still := VegetationPolicy.group_of(asset_name) == VegetationPolicy.BUILDING
			assert_gt(instance.custom_aabb.size.x, 0.0, "%s has bounds" % instance.name)
			var names := [asset_name, SeasonalAssets.VARIANTS.get(asset_name, &"")]
			for name in names:
				for source in [tiles.full, tiles.half]:
					if not source.has(name):
						continue
					var mesh: ArrayMesh = source[name]
					var ratio := mesh.get_aabb().end.y / 5.0
					var pad := 0.0 if still else 2.0 * 0.07 * ratio * ratio
					for transform: Transform3D in spawned.placed[String(child.name)]:
						var box := transform * mesh.get_aabb()
						assert_true(
							instance.custom_aabb.grow(0.0001).encloses(box.grow(pad)),
							"%s %s" % [child.name, name]
						)
						checked += 1
	assert_gt(checked, 50)


## The season swap walks tiles by their asset meta in every layer: the full bare twin goes into
## Near, the half-resolution bare twin into Shadows and Far, and spring brings the oaks back.
func test_bare_twins_replace_oaks_in_all_layers_and_back() -> void:
	var generator := _generator(_small(), false)
	generator.vegetation_shadows = true
	add_child_autofree(generator)
	var before := {}
	for instance in _layers(generator):
		before[instance.get_instance_id()] = instance.multimesh.mesh
	generator.set_leafless(true)
	var full: Dictionary = generator._seasonal._full
	var half: Dictionary = generator._seasonal._half
	var swapped := {}
	for instance in _layers(generator):
		var asset_name: StringName = instance.get_meta(SeasonalAssets.ASSET_META)
		var layer := String(instance.get_parent().name)
		var label := "%s %s" % [layer, instance.name]
		if not SeasonalAssets.VARIANTS.has(asset_name):
			assert_eq(instance.multimesh.mesh, before[instance.get_instance_id()], label)
			continue
		var source: Dictionary = full if layer == "Assets" else half
		assert_eq(instance.multimesh.mesh, source[SeasonalAssets.VARIANTS[asset_name]], label)
		swapped[layer] = true
	assert_eq(swapped.keys().size(), 3, "oaks changed in Near, AssetShadows and AssetsFar")
	generator.set_leafless(false)
	for instance in _layers(generator):
		assert_eq(instance.multimesh.mesh, before[instance.get_instance_id()])


## A tree that comes without a half-resolution copy shows its full mesh alone; it sways all the same.
func test_full_only_tree_keeps_the_wind_padding() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(1.0, 10.0, 1.0)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, box.get_mesh_arrays())
	var tiles := AssetTiles.new()
	tiles.full = {&"moving_tree": mesh}
	tiles.group_shadows = true
	tiles.wind_sway = 0.07
	var layers: Array[Node3D] = [Node3D.new(), Node3D.new(), Node3D.new()]
	for layer in layers:
		add_child_autofree(layer)
	var placements: Array[AssetPlacement] = [
		AssetPlacement.new(&"moving_tree", Vector3i(100, 0, 100), 1)
	]
	tiles.spawn(layers[0], layers[1], layers[2], placements)
	assert_eq(layers[1].get_child_count() + layers[2].get_child_count(), 0, "no copies")
	var near := layers[0].get_child(0) as MultiMeshInstance3D
	var transform: Transform3D = tiles.transforms_by_tile(placements)[&"moving_tree"].values()[0][0]
	var ratio := mesh.get_aabb().end.y / 5.0
	var swayed := (transform * mesh.get_aabb()).grow(2.0 * 0.07 * ratio * ratio)
	assert_true(near.custom_aabb.grow(0.0001).encloses(swayed))
	assert_eq(near.cast_shadow, AssetTiles.SHADOW_ON)


## The proxy shader is the default one patched by literal replacement; a changed voxel.gdshader
## must fail here instead of silently swaying the proxy around the identity origin.
func test_proxy_shader_patch_finds_both_anchors_in_the_default_shader() -> void:
	var source: String = WorldMaterials.SHADER.code
	for anchor: String in ForestProxy.SHADER_PATCHES:
		assert_true(source.contains(anchor), anchor)
	var patched := ForestProxy.patch_shader(source)
	assert_ne(patched, source)
	assert_true(patched.contains("CUSTOM0.xyz"))
	assert_true(patched.contains("VERTEX.y - CUSTOM0.y"))
