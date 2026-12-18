extends GutTest
## The addon registers its shader globals at runtime, so a host project needs no
## [shader_globals] block in its project.godot. The playground's own block declares the same
## names, which ensure() must not re-add: adding an existing name is an engine error.

const FLOATS: Array[StringName] = [
	&"season", &"snow_cover", &"wind_strength", &"wetness", &"cloud_cover", &"weather_wind_offset"
]
const SAMPLERS: Array[StringName] = [&"voxel_palette", &"cloud_noise"]


func test_ensure_registers_every_global_once() -> void:
	ShaderGlobals.ensure()
	ShaderGlobals.ensure()
	var registered := RenderingServer.global_shader_parameter_get_list()
	for global_name in FLOATS:
		assert_true(registered.has(global_name), str(global_name))
		assert_eq(
			RenderingServer.global_shader_parameter_get_type(global_name),
			RenderingServer.GLOBAL_VAR_TYPE_FLOAT,
			str(global_name)
		)
	for global_name in SAMPLERS:
		assert_true(registered.has(global_name), str(global_name))
		assert_eq(
			RenderingServer.global_shader_parameter_get_type(global_name),
			RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
			str(global_name)
		)


## A host without a [shader_globals] block gets the globals from ensure() alone; the add path
## itself is exercised by the host simulation, since here project.godot declares all eight
## names and ensure() must skip them instead of re-adding (an engine error).
func test_ensure_skips_globals_the_project_declares() -> void:
	for global_name in FLOATS + SAMPLERS:
		assert_true(ShaderGlobals._project_declares(global_name), str(global_name))
