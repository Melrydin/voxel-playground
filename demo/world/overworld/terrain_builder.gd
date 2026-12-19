@tool
class_name TerrainBuilder
## Noise and material lookups shared by terrain columns.


class TerrainContext:
	var grid: VoxelGrid
	var params: PlaygroundParams
	var patches := FastNoiseLite.new()
	var speckle := FastNoiseLite.new()
	var ids: Dictionary[StringName, int] = {}


static func make_context(
	grid: VoxelGrid, palette: VoxelPalette, params: PlaygroundParams
) -> TerrainContext:
	var context := TerrainContext.new()
	context.grid = grid
	context.params = params
	_configure_noise(context.patches, params.world_seed, 0.004)
	_configure_noise(context.speckle, params.world_seed + 1, 0.06)
	for material in palette.materials:
		context.ids[material.name] = palette.id_of(material.name)
	return context


static func _configure_noise(noise: FastNoiseLite, noise_seed: int, frequency: float) -> void:
	noise.seed = noise_seed
	noise.frequency = frequency
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
