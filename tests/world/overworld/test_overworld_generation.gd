extends GutTest
## The whole overworld through the generator, on a small map: the river must reach the water
## shader together with its current. The overworld streams, so everything lives in the
## WorldStreamer's region nodes.

const ASSET_CACHE := "user://voxel_cache_test_assets"

var generator: WorldGenerator


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"
	MeshCache.obsolete_roots = []
	var params := OverworldParams.new()
	params.map_size = 320
	params.forest_band = 40
	params.river_width = 24
	params.river_meander = 12
	params.bush_count = 20
	params.view_radius = 40.0
	generator = WorldGenerator.new()
	generator.params = params
	generator.use_cache = false
	generator.asset_cache_root = ASSET_CACHE
	add_child(generator)


func after_all() -> void:
	generator.free()
	MeshCache.clear_all()
	MeshCache.root = MeshCache.DEFAULT_ROOT
	MeshCache.obsolete_roots = MeshCache.OBSOLETE_ROOTS.duplicate()


func _settled() -> WorldStreamer:
	var streamer: WorldStreamer = generator.get_node("WorldStreamer")
	for frame in 900:
		if streamer.pending_in_view() == 0 and not streamer.busy():
			break
		await get_tree().process_frame
	return streamer


func _terrains(streamer: WorldStreamer) -> Array[MeshInstance3D]:
	var terrains: Array[MeshInstance3D] = []
	for region in streamer.get_children():
		terrains.append(region.get_node("Terrain"))
	return terrains


func _water_materials(streamer: WorldStreamer) -> Array[ShaderMaterial]:
	var materials: Array[ShaderMaterial] = []
	for chunk in _terrains(streamer):
		for surface in chunk.mesh.get_surface_count():
			if chunk.mesh.surface_get_name(surface) == "water":
				materials.append(chunk.get_surface_override_material(surface) as ShaderMaterial)
	return materials


func test_water_surface_gets_the_water_material() -> void:
	var materials := _water_materials(await _settled())
	assert_gt(materials.size(), 0, "the river reaches some chunks")
	for material in materials:
		assert_eq(material.shader, WorldMaterials.color8_shader(WorldMaterials.WATER_SHADER))
		assert_not_null(
			material.get_shader_parameter(&"flow_map"), "the current reaches the shader"
		)
		assert_almost_eq(material.get_shader_parameter(&"map_size_m"), 320 * 0.05, 0.0001)


static func _sway_of(instance: GeometryInstance3D) -> float:
	var mesh: Mesh = (
		(instance as MultiMeshInstance3D).multimesh.mesh
		if instance is MultiMeshInstance3D
		else (instance as MeshInstance3D).mesh
	)
	var material: Material = mesh.surface_get_material(0)
	if instance is MeshInstance3D:
		material = (instance as MeshInstance3D).get_surface_override_material(0)
	return (material as ShaderMaterial).get_shader_parameter(&"wind_sway")


## Trees sway, but a swaying cabin or ground would look like an earthquake.
func test_trees_sway_but_cabin_and_terrain_do_not() -> void:
	var streamer := await _settled()
	var swaying := 0
	for layer in _layers(streamer):
		for child: GeometryInstance3D in layer.get_children():
			var sway := _sway_of(child)
			if String(child.name).begins_with("cabin"):
				assert_eq(sway, 0.0, "the cabin stands still")
			else:
				assert_gt(sway, 0.0, str(child.get_path()))
				swaying += 1
	assert_gt(swaying, 0)
	assert_eq(_sway_of(_terrains(streamer)[0]), 0.0, "the ground stands still")


func _layers(streamer: WorldStreamer) -> Array[Node]:
	var layers: Array[Node] = []
	for region in streamer.get_children():
		for layer_name in ["Near", "Shadows", "Far"]:
			layers.append(region.get_node(layer_name))
	return layers
