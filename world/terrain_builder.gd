@tool
class_name TerrainBuilder
## The island: a hollow square of meadow with dirt side walls, a frayed path, grass tufts
## and flowers. Colour patches follow ref3_draufsicht.png.

const PATH_FRAY := 3
const TUFT_MAX_HEIGHT := 4
const FLOWERS: Array[StringName] = [
	&"flower_white", &"flower_yellow", &"flower_red", &"flower_purple"
]


class TerrainContext:
	var grid: VoxelGrid
	var params: DioramaParams
	var path_rect: Rect2i
	var rng := RandomNumberGenerator.new()
	var patches := FastNoiseLite.new()
	var speckle := FastNoiseLite.new()
	var fray := FastNoiseLite.new()
	var ids: Dictionary[StringName, int] = {}


static func build(
	grid: VoxelGrid, palette: VoxelPalette, params: DioramaParams, path_rect: Rect2i
) -> void:
	var context := _make_context(grid, palette, params, path_rect)
	for z in params.island_size:
		for x in params.island_size:
			_build_column(context, x, z)
	_build_side_walls(context)


static func _make_context(
	grid: VoxelGrid, palette: VoxelPalette, params: DioramaParams, path_rect: Rect2i
) -> TerrainContext:
	var context := TerrainContext.new()
	context.grid = grid
	context.params = params
	context.path_rect = path_rect
	context.rng.seed = params.world_seed
	_configure_noise(context.patches, params.world_seed, 0.004)
	_configure_noise(context.speckle, params.world_seed + 1, 0.06)
	_configure_noise(context.fray, params.world_seed + 2, 0.05)
	for material in palette.materials:
		context.ids[material.name] = palette.id_of(material.name)
	return context


static func _configure_noise(noise: FastNoiseLite, noise_seed: int, frequency: float) -> void:
	noise.seed = noise_seed
	noise.frequency = frequency
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH


static func _build_column(context: TerrainContext, x: int, z: int) -> void:
	var top := context.params.ground_y - 1
	if _is_on_path(context, x, z):
		var stone := context.rng.randf() < 0.15
		var path_id := context.ids[&"path_stone"] if stone else context.ids[&"path"]
		context.grid.set_voxel(Vector3i(x, top, z), path_id)
		context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"path"])
		return
	var grass_id := _grass_id(context, x, z)
	context.grid.set_voxel(Vector3i(x, top, z), grass_id)
	context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"grass_dark"])
	_maybe_add_plant(context, Vector3i(x, top + 1, z))


static func _is_on_path(context: TerrainContext, x: int, z: int) -> bool:
	var rect := context.path_rect
	if z < rect.position.y or z >= rect.end.y:
		return false
	var left := rect.position.x + roundi(context.fray.get_noise_1d(z) * PATH_FRAY)
	var right := rect.end.x + roundi(context.fray.get_noise_1d(z + 5000) * PATH_FRAY)
	return x >= left and x < right


static func _grass_id(context: TerrainContext, x: int, z: int) -> int:
	var value := context.patches.get_noise_2d(x, z) + context.speckle.get_noise_2d(x, z) * 0.15
	if value < -0.15:
		return context.ids[&"grass_dark"]
	if value > 0.2:
		return context.ids[&"grass_light"]
	return context.ids[&"grass_mid"]


static func _maybe_add_plant(context: TerrainContext, base: Vector3i) -> void:
	var roll := context.rng.randf()
	var params := context.params
	if roll < params.flower_density:
		context.grid.fill_box(base, base + Vector3i(0, 1, 0), context.ids[&"grass_tuft"])
		var flower: StringName = FLOWERS[context.rng.randi_range(0, FLOWERS.size() - 1)]
		context.grid.set_voxel(base + Vector3i(0, 2, 0), context.ids[flower])
	elif roll < params.flower_density + params.grass_tuft_density:
		var height := context.rng.randi_range(1, TUFT_MAX_HEIGHT)
		context.grid.fill_box(base, base + Vector3i(0, height - 1, 0), context.ids[&"grass_tuft"])


static func _build_side_walls(context: TerrainContext) -> void:
	var size := context.params.island_size
	var thickness := context.params.edge_thickness
	for depth in thickness:
		for along in size:
			_build_wall_column(context, along, depth)
			_build_wall_column(context, along, size - 1 - depth)
			_build_wall_column(context, depth, along)
			_build_wall_column(context, size - 1 - depth, along)


static func _build_wall_column(context: TerrainContext, x: int, z: int) -> void:
	var wall_top := context.params.ground_y - 3
	var overhang := 2 + roundi((context.speckle.get_noise_2d(x * 3, z * 3) + 1.0) * 1.5)
	for y in range(0, wall_top + 1):
		var id := context.ids[&"dirt"]
		if y > wall_top - overhang:
			id = context.ids[&"grass_dark"]
		elif context.speckle.get_noise_3d(x, y * 2, z) > 0.1:
			id = context.ids[&"dirt_dark"]
		context.grid.set_voxel(Vector3i(x, y, z), id)
