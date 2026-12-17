@tool
class_name TerrainBuilder
## The meadow the overworld's ground is made of: a yellow-green top in patches over a dark layer,
## with grass tufts and flowers growing out of it.

const TUFT_MAX_HEIGHT := 4
## Between these forest strengths meadow and forest floor mix, so the edge is not a line.
const EDGE_BAND := Vector2(0.3, 0.5)
## WorldHash salts, one per random decision, so the decisions never correlate. 1 to 4 belonged to
## the removed island and stay free.
const SALT_PLANT := 5
const SALT_FLOWER := 6
const SALT_TUFT := 7
const FLOWERS: Array[StringName] = [
	&"flower_white", &"flower_yellow", &"flower_red", &"flower_purple"
]


class TerrainContext:
	var grid: VoxelGrid
	var params: WorldParams
	var patches := FastNoiseLite.new()
	var speckle := FastNoiseLite.new()
	var ids: Dictionary[StringName, int] = {}


static func make_context(
	grid: VoxelGrid, palette: VoxelPalette, params: WorldParams
) -> TerrainContext:
	var context := TerrainContext.new()
	context.grid = grid
	context.params = params
	_configure_noise(context.patches, params.world_seed, 0.004)
	_configure_noise(context.speckle, params.world_seed + 1, 0.06)
	for material in palette.materials:
		context.ids[material.name] = palette.id_of(material.name)
	return context


## The column's random number in [0, 1) for one decision.
static func roll(context: TerrainContext, x: int, z: int, salt: int) -> float:
	return WorldHash.unit(context.params.world_seed, x, z, salt)


static func _configure_noise(noise: FastNoiseLite, noise_seed: int, frequency: float) -> void:
	noise.seed = noise_seed
	noise.frequency = frequency
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH


static func write_meadow_column(context: TerrainContext, x: int, z: int, material: int) -> void:
	var top := context.params.ground_y - 1
	context.grid.set_voxel(Vector3i(x, top, z), material)
	context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"meadow_dark"])
	_maybe_add_plant(context, Vector3i(x, top + 1, z))


static func meadow_id(context: TerrainContext, x: int, z: int) -> int:
	var value := context.patches.get_noise_2d(x, z) + context.speckle.get_noise_2d(x, z) * 0.15
	if value < -0.15:
		return context.ids[&"meadow_dark"]
	if value > 0.2:
		return context.ids[&"meadow_light"]
	return context.ids[&"meadow_mid"]


static func _maybe_add_plant(context: TerrainContext, base: Vector3i) -> void:
	var chance := roll(context, base.x, base.z, SALT_PLANT)
	var params := context.params
	if chance < params.flower_density:
		context.grid.fill_box(base, base + Vector3i(0, 1, 0), context.ids[&"grass_tuft"])
		var pick := WorldHash.range_int(
			params.world_seed, base.x, base.z, SALT_FLOWER, 0, FLOWERS.size() - 1
		)
		var flower: StringName = FLOWERS[pick]
		context.grid.set_voxel(base + Vector3i(0, 2, 0), context.ids[flower])
	elif chance < params.flower_density + params.grass_tuft_density:
		var height := WorldHash.range_int(
			params.world_seed, base.x, base.z, SALT_TUFT, 1, TUFT_MAX_HEIGHT
		)
		context.grid.fill_box(base, base + Vector3i(0, height - 1, 0), context.ids[&"grass_tuft"])
