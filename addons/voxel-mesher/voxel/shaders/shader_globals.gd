@tool
class_name ShaderGlobals
extends RefCounted
## The global shader parameters the addon's shaders declare (voxel_common.gdshaderinc and
## weather_surface.gdshaderinc). ensure() registers the ones the host project does not declare
## in its project.godot, so a host needs no [shader_globals] block; WorldGenerator._ready and
## the editor plugin both call it.

## name → default, matching the playground's project.godot [shader_globals] block.
const FLOAT_GLOBALS: Dictionary = {
	&"season": 1.0,
	&"snow_cover": 0.0,
	&"wind_strength": 1.0,
	&"wetness": 0.0,
	&"cloud_cover": 0.0,
	&"weather_wind_offset": 0.0,
}
## The samplers the shaders sample; voxel_palette gets the default palette, cloud_noise a 1×1.
const SAMPLER_GLOBALS: Array[StringName] = [&"voxel_palette", &"cloud_noise"]

static var _ensured := false


## Registers every global the project's [shader_globals] block does not declare yet; later calls
## do nothing. Adding an already registered name is an engine error, so the project settings are
## checked first (get_list would be editor-only at runtime).
static func ensure() -> void:
	if _ensured:
		return
	_ensured = true
	for global_name in FLOAT_GLOBALS:
		if not _project_declares(global_name):
			RenderingServer.global_shader_parameter_add(
				global_name, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, FLOAT_GLOBALS[global_name]
			)
	for global_name in SAMPLER_GLOBALS:
		if not _project_declares(global_name):
			RenderingServer.global_shader_parameter_add(
				global_name,
				RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D,
				_default_sampler(global_name)
			)
	RenderingServer.global_shader_parameter_set(&"voxel_palette", _palette_texture())


## Whether project.godot's [shader_globals] block declares the global; the engine registers
## those itself at startup.
static func _project_declares(global_name: StringName) -> bool:
	return ProjectSettings.has_setting("shader_globals/" + String(global_name))


static func _default_sampler(global_name: StringName) -> Texture2D:
	if global_name == &"voxel_palette":
		return _palette_texture()
	return ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))


## The palette texture generate() sets through WorldMaterials.apply_palette as well; setting it
## here gives the editor preview the right colours before the first build.
static func _palette_texture() -> ImageTexture:
	return ImageTexture.create_from_image(SeasonPalette.build_image(VoxelPalette.build_default()))
