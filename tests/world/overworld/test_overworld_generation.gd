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
