@tool
class_name WorldMaterials
extends RefCounted
## The shader materials of one world: opaque and glowing surfaces at full and half resolution,
## with and without wind, and the water. Built per generate, as the shader needs the voxel size.

const SHADER := preload("res://addons/voxel_playground/voxel/shaders/voxel.gdshader")
const WATER_SHADER := preload("res://addons/voxel_playground/voxel/shaders/water.gdshader")
## Shared shader energy for all emissive voxel surfaces, including windows and lanterns.
const WINDOW_EMISSION := 3.0

static var _color8_shaders: Dictionary[Shader, Shader] = {}

var opaque: ShaderMaterial
var emissive: ShaderMaterial
var sway_opaque: ShaderMaterial
var sway_emissive: ShaderMaterial
var lod_opaque: ShaderMaterial
var lod_emissive: ShaderMaterial
## Replaced once the flow map of the plan is known.
var water: ShaderMaterial


func _init(world: WorldParams) -> void:
	opaque = make_material(0.0, world.voxel_size)
	emissive = make_material(WINDOW_EMISSION, world.voxel_size)
	sway_opaque = make_material(0.0, world.voxel_size, world.wind_sway)
	sway_emissive = make_material(WINDOW_EMISSION, world.voxel_size, world.wind_sway)
	lod_opaque = make_material(0.0, world.voxel_size * 2.0, world.wind_sway)
	lod_emissive = make_material(WINDOW_EMISSION, world.voxel_size * 2.0, world.wind_sway)
	water = make_water_material(null, world)


func surface_material(surface_name: String) -> ShaderMaterial:
	match surface_name:
		"emissive":
			return emissive
		"water":
			return water
	return opaque


func make_streamed_materials(voxel_size: float) -> Dictionary:
	return {
		"opaque": make_material(0.0, voxel_size, 0.0, true),
		"emissive": make_material(WINDOW_EMISSION, voxel_size, 0.0, true),
		"water": water,
	}


## The same shader source with TERRAIN_COLOR8 defined; built once, as a Shader compiles per source.
static func color8_shader(source: Shader) -> Shader:
	if not _color8_shaders.has(source):
		var variant := Shader.new()
		variant.code = "#define TERRAIN_COLOR8\n" + source.code
		_color8_shaders[source] = variant
	return _color8_shaders[source]


static func make_material(
	emission_energy: float, voxel_size: float, wind_sway: float = 0.0, color8: bool = false
) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = color8_shader(SHADER) if color8 else SHADER
	material.set_shader_parameter(&"voxel_size", voxel_size)
	material.set_shader_parameter(&"wind_sway", wind_sway)
	if emission_energy > 0.0:
		material.set_shader_parameter(&"emission_energy", emission_energy)
	return material


## The shaders read every material colour from this global texture, the asset preview too.
static func apply_palette(palette: VoxelPalette) -> void:
	ShaderGlobals.ensure()
	var texture := ImageTexture.create_from_image(SeasonPalette.build_image(palette))
	RenderingServer.global_shader_parameter_set(&"voxel_palette", texture)


## A world without water still gets a material, so a stray water voxel shows instead of failing.
static func make_water_material(flow: Image, world: WorldParams) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = color8_shader(WATER_SHADER) if world.streaming else WATER_SHADER
	material.set_shader_parameter(&"voxel_size", world.voxel_size)
	material.set_shader_parameter(&"map_size_m", world.world_size() * world.voxel_size)
	if flow != null:
		material.set_shader_parameter(&"flow_map", ImageTexture.create_from_image(flow))
	return material
