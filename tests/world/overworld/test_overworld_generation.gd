extends GutTest
## The whole overworld through the generator, on a small map: the river must reach the water
## shader together with its current.

const ASSET_CACHE := "user://voxel_cache_test_assets"

var generator: DioramaGenerator


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"
	var params := OverworldParams.new()
	params.map_size = 320
	params.forest_band = 40
	params.river_width = 24
	params.river_meander = 12
	params.bush_count = 20
	generator = DioramaGenerator.new()
	generator.params = params
	generator.use_cache = false
	generator.asset_cache_root = ASSET_CACHE
	add_child(generator)


func after_all() -> void:
	generator.free()
	MeshCache.clear_all()
	MeshCache.root = MeshCache.DEFAULT_ROOT


func _water_materials() -> Array[ShaderMaterial]:
	var materials: Array[ShaderMaterial] = []
	for chunk: MeshInstance3D in generator.get_node("Chunks").get_children():
		for surface in chunk.mesh.get_surface_count():
			if chunk.mesh.surface_get_name(surface) == "water":
				materials.append(chunk.get_surface_override_material(surface) as ShaderMaterial)
	return materials


func test_water_surface_gets_the_water_material() -> void:
	var materials := _water_materials()
	assert_gt(materials.size(), 0, "the river reaches some chunks")
	for material in materials:
		assert_eq(material.shader, DioramaGenerator.WATER_SHADER)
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
	var swaying := 0
	for layer in ["Assets", "AssetShadows", "AssetsFar"]:
		for child: GeometryInstance3D in generator.get_node(layer).get_children():
			var sway := _sway_of(child)
			if String(child.name).begins_with("cabin"):
				assert_eq(sway, 0.0, "the cabin stands still")
			else:
				assert_gt(sway, 0.0, "%s/%s" % [layer, child.name])
				swaying += 1
	assert_gt(swaying, 0)
	var chunk: MeshInstance3D = generator.get_node("Chunks").get_child(0)
	assert_eq(_sway_of(chunk), 0.0, "the ground stands still")
